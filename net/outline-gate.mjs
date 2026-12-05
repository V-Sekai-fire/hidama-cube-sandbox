// Gates for the held-cube outline (net/jump-flood-outline.mjs): a jump flood from the held cubes' mask, then a
// band of fixed screen width around it. The module's flood and coverage run its own shader text, so these
// check what the GPU runs. The expected distances come from a brute-force search over every seed.
// Run: node net/outline-gate.mjs

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { suite } from "./check.mjs";
import { standInSession } from "./xr-stand-in.mjs";

const { test, run } = suite("outline gate");

// Loaded in each test, so a missing module fails every test by name.
const outline = () => import("./jump-flood-outline.mjs");
const pageSource = () => readFileSync(new URL("../index.html", import.meta.url), "utf8");

const OWNER_OUTLINE_CSS_PIXELS = 3; // the width the owner asked for, in CSS pixels at any distance

function grid(width, height, inside) {
	const mask = new Uint8Array(width * height);
	for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) mask[y * width + x] = inside(x, y) ? 1 : 0;
	return { width, height, mask };
}
const SHAPES = {
	box: grid(40, 32, (x, y) => x >= 14 && x < 24 && y >= 11 && y < 19),
	"L shape": grid(40, 32, (x, y) => (x >= 8 && x < 13 && y >= 5 && y < 27) || (x >= 8 && x < 30 && y >= 22 && y < 27)),
	"two blobs": grid(40, 32, (x, y) => (x - 9) ** 2 + (y - 9) ** 2 <= 16 || (x - 30) ** 2 + (y - 22) ** 2 <= 9),
};

function bruteForceDistances({ width, height, mask }) {
	const seeds = [];
	for (let index = 0; index < mask.length; index++) if (mask[index]) seeds.push([index % width, Math.floor(index / width)]);
	const distance = new Float64Array(width * height);
	for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
		let best = Infinity;
		for (const [seedX, seedY] of seeds) best = Math.min(best, Math.hypot(seedX - x, seedY - y));
		distance[y * width + x] = best;
	}
	return distance;
}

function assertDistancesMatch(name, shape, flooded, expected, within) {
	for (let index = 0; index < expected.length; index++) {
		if (!(expected[index] <= within)) continue;
		const x = index % shape.width, y = Math.floor(index / shape.width);
		assert.ok(Math.abs(flooded[index] - expected[index]) < 1e-9, `${name}: pixel (${x}, ${y}) floods to ${flooded[index]}, its nearest seed is ${expected[index]} away`);
	}
}

test("a flood over the whole grid finds every pixel's nearest seed, for a box, an L shape and two blobs", async () => {
	const { jumpFlood, jumpFloodSteps } = await outline();
	for (const [name, shape] of Object.entries(SHAPES)) {
		const { distance } = jumpFlood(shape, jumpFloodSteps(Math.max(shape.width, shape.height)));
		assertDistancesMatch(name, shape, distance, bruteForceDistances(shape), Infinity);
	}
});

test("a flood of the outline's own steps finds the nearest seed for every pixel the outline can cover", async () => {
	const { jumpFlood, jumpFloodSteps } = await outline();
	for (const width of [1, 2, 3, 4, 4.5, 6, 7.5, 9]) {
		for (const [name, shape] of Object.entries(SHAPES)) {
			const { distance } = jumpFlood(shape, jumpFloodSteps(width));
			assertDistancesMatch(`${name} at width ${width}`, shape, distance, bruteForceDistances(shape), width + 1);
		}
	}
});

test("the flood takes only the passes its width needs, each half the last, ending at one pixel", async () => {
	const { jumpFloodSteps } = await outline();
	assert.deepEqual(jumpFloodSteps(4), [4, 2, 1, 1]);
	assert.deepEqual(jumpFloodSteps(3), [2, 1, 1]);
	assert.deepEqual(jumpFloodSteps(1), [1, 1]);
	for (const width of [1, 2, 3, 5, 6, 9, 17, 3840]) {
		const steps = jumpFloodSteps(width);
		assert.ok(steps[0] <= width && 2 * steps[0] > width, `width ${width}: the first step ${steps[0]} is the largest power of two within it`);
		for (let pass = 1; pass < steps.length - 1; pass++) assert.equal(steps[pass], steps[pass - 1] / 2, `width ${width}: pass ${pass} halves the step`);
		assert.deepEqual(steps.slice(-2), [1, 1], `width ${width}: the flood ends with one pixel, twice`);
	}
});

test("each pass looks at the pixel itself and its eight neighbours at the step", async () => {
	const { JUMP_FLOOD_OFFSETS, floodFragmentSource } = await outline();
	const offsets = new Set(JUMP_FLOOD_OFFSETS.map(([x, y]) => `${x},${y}`));
	assert.equal(offsets.size, 9);
	for (const x of [-1, 0, 1]) for (const y of [-1, 0, 1]) assert.ok(offsets.has(`${x},${y}`), `the offset (${x}, ${y}) is sampled`);
	assert.equal(floodFragmentSource(false).match(/floodSample\(/g).length - 1, 9, "the shader samples each offset once");
});

test("across a straight edge the outline covers exactly its width, constant in CSS pixels", async () => {
	const { outlineCoverage, outlineWidthPixels } = await outline();
	for (const renderPixelsPerCssPixel of [1, 1.5, 2]) {
		const width = outlineWidthPixels(renderPixelsPerCssPixel);
		assert.equal(width, OWNER_OUTLINE_CSS_PIXELS * renderPixelsPerCssPixel);
		const shape = grid(48, 40, (x, y) => x >= 16 && x < 32 && y >= 12 && y < 28);
		const coverage = outlineCoverage(shape, width);
		const row = 20, column = 24;
		let right = 0, below = 0;
		for (let x = 32; x < 48; x++) right += coverage[row * 48 + x];
		for (let y = 28; y < 40; y++) below += coverage[y * 48 + column];
		assert.ok(Math.abs(right - width) < 1e-9, `the outline right of the box is ${right} pixels wide, not ${width}`);
		assert.ok(Math.abs(below - width) < 1e-9, `the outline under the box is ${below} pixels wide, not ${width}`);
	}
});

test("the outline is solid inside its width, fades over one pixel, and never covers the mask", async () => {
	const { outlineCoverage } = await outline();
	for (const [name, shape] of Object.entries(SHAPES)) {
		const width = 3, coverage = outlineCoverage(shape, width), distance = bruteForceDistances(shape);
		for (let index = 0; index < coverage.length; index++) {
			const edge = distance[index] - 0.5; // a pixel centre's distance to the mask's edge
			if (shape.mask[index]) assert.equal(coverage[index], 0, `${name}: the outline covers the cube's own pixel ${index}`);
			else if (edge <= width - 0.5) assert.equal(coverage[index], 1, `${name}: pixel ${index}, ${edge} from the edge, is not solid`);
			else if (edge >= width + 0.5) assert.equal(coverage[index], 0, `${name}: pixel ${index}, ${edge} from the edge, is covered`);
			else assert.ok(Math.abs(coverage[index] - (width + 0.5 - edge)) < 1e-9, `${name}: pixel ${index} on the fade`);
		}
	}
});

test("the page outlines held cubes with the jump flood, not with edge lines", () => {
	const page = pageSource();
	assert.match(page, /from "\.\/net\/jump-flood-outline\.mjs"/);
	assert.doesNotMatch(page.slice(page.indexOf("function placeHolderMark"), page.indexOf("function placeHolderMark") + 800), /enableEdgesRendering|edgesWidth/,
		"the holder mark draws no edge lines in the flat view");
});

// Immersive VR, without a headset: the page's Babylon build under its NullEngine, two eyes from a stand-in
// session. The null engine has no GL, so the scissor calls are recorded instead.
async function immersiveOutline() {
	assert.ok(process.env.SCENE_LIBRARY_SCRIPT, "SCENE_LIBRARY_SCRIPT names the Babylon build the page loads");
	const BABYLON = createRequire(import.meta.url)(process.env.SCENE_LIBRARY_SCRIPT);
	const { jumpFloodOutlineRenderer } = await outline();
	const engine = new BABYLON.NullEngine({ renderWidth: 1600, renderHeight: 900, textureSize: 512, deterministicLockstep: false, lockstepMaxSteps: 1 });
	const scissors = [];
	engine.enableScissor = (x, y, width, height) => scissors.push({ x, y, width, height });
	engine.disableScissor = () => {};
	const scene = new BABYLON.Scene(engine);
	new BABYLON.ArcRotateCamera("page", -Math.PI / 2.4, Math.PI / 2.9, 4.5, new BABYLON.Vector3(0, 0.9, 0), scene);
	const box = BABYLON.MeshBuilder.CreateBox("held", { size: 0.18 }, scene);
	box.position.set(0.1, 0.9, 0.4);
	const outlines = jumpFloodOutlineRenderer(BABYLON, scene, { renderPixelsPerCssPixel: () => 1 });
	const session = standInSession(BABYLON);
	const headset = new BABYLON.WebXRCamera("headset", scene, session);
	scene.activeCamera = headset;
	const frames = async (count) => {
		for (let frame = 0; frame < count; frame++) { session.onXRFrameObservable.notifyObservers({}); scene.render(); await new Promise((resolve) => setTimeout(resolve, 20)); }
	};
	return { BABYLON, engine, scene, box, outlines, headset, frames, scissors };
}

test("in immersive VR each eye floods its own targets, at its own size, with no edge lines", async () => {
	const { BABYLON, engine, box, outlines, headset, frames } = await immersiveOutline();
	outlines.mark(box, new BABYLON.Color3(1, 0.5, 0.25));
	await frames(6);
	const eyes = headset.rigCameras;
	assert.equal(eyes.length, 2, "two eyes");
	const views = eyes.map((eye) => outlines.viewOf(eye));
	assert.ok(views[0] && views[1], "each eye has outline targets");
	assert.notEqual(views[0].mask, views[1].mask, "the eyes share a mask");
	for (const target of views[0].seedTargets) assert.ok(!views[1].seedTargets.includes(target), "the eyes share a flood target");
	assert.equal(outlines.viewOf(headset), null, "the camera with eyes draws no outline itself");
	eyes.forEach((eye, index) => {
		const view = views[index], name = eye.isLeftCamera ? "left" : "right";
		assert.equal(view.mask.activeCamera, eye, `the ${name} mask draws from the ${name} eye`);
		assert.deepEqual([view.mask.getRenderWidth(), view.mask.getRenderHeight()], [800, 900], `the ${name} mask is the ${name} eye's size`);
		for (const target of view.seedTargets) assert.deepEqual([target.width, target.height], [800, 900], `the ${name} flood targets are the ${name} eye's size`);
		assert.equal(view.widthPixels, OWNER_OUTLINE_CSS_PIXELS, `the ${name} outline is ${OWNER_OUTLINE_CSS_PIXELS} of the eye's pixels wide`);
	});
	assert.ok(!box.edgesRenderer, "the held cube draws edge lines in immersive VR");
	engine.dispose();
});

test("in immersive VR each eye's region holds the held cube as that eye projects it", async () => {
	const { BABYLON, engine, box, outlines, headset, frames } = await immersiveOutline();
	outlines.mark(box, new BABYLON.Color3(1, 0.5, 0.25));
	await frames(6);
	const regions = headset.rigCameras.map((eye) => {
		const transform = eye.getViewMatrix().multiply(eye.getProjectionMatrix()), viewport = new BABYLON.Viewport(0, 0, 800, 900);
		const corners = box.getBoundingInfo().boundingBox.vectorsWorld.map((point) => BABYLON.Vector3.Project(point, BABYLON.Matrix.IdentityReadOnly, transform, viewport));
		const bounds = { left: Math.min(...corners.map((c) => c.x)), right: Math.max(...corners.map((c) => c.x)), bottom: 900 - Math.max(...corners.map((c) => c.y)), top: 900 - Math.min(...corners.map((c) => c.y)) };
		const region = outlines.viewOf(eye).region, reach = OWNER_OUTLINE_CSS_PIXELS + 4;
		assert.ok(region, "the eye drew a region");
		const name = eye.isLeftCamera ? "left" : "right";
		assert.ok(region.x <= bounds.left - OWNER_OUTLINE_CSS_PIXELS && region.x >= bounds.left - reach, `the ${name} region starts at ${region.x}, the cube at ${bounds.left}`);
		assert.ok(region.y <= bounds.bottom - OWNER_OUTLINE_CSS_PIXELS && region.y >= bounds.bottom - reach, `the ${name} region's bottom is ${region.y}, the cube's ${bounds.bottom}`);
		assert.ok(region.x + region.width >= bounds.right + OWNER_OUTLINE_CSS_PIXELS && region.x + region.width <= bounds.right + reach, `the ${name} region ends at ${region.x + region.width}, the cube at ${bounds.right}`);
		assert.ok(region.y + region.height >= bounds.top + OWNER_OUTLINE_CSS_PIXELS && region.y + region.height <= bounds.top + reach, `the ${name} region's top is ${region.y + region.height}, the cube's ${bounds.top}`);
		return region;
	});
	assert.notDeepEqual(regions[0], regions[1], "the eyes see the cube in the same place");
	engine.dispose();
});

test("in immersive VR nothing is drawn when no cube is held", async () => {
	const { BABYLON, engine, box, outlines, frames, scissors } = await immersiveOutline();
	outlines.mark(box, new BABYLON.Color3(1, 0.5, 0.25));
	await frames(3);
	assert.ok(scissors.length > 0, "the held cube's outline was drawn");
	outlines.unmark(box);
	scissors.length = 0;
	await frames(3);
	assert.deepEqual(scissors, [], "a pass ran with no cube held");
	engine.dispose();
});

await run();
