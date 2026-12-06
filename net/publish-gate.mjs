// Gates for publishing the page. The page source holds no server address; every publish (the Pages site
// and the itch.io build) writes it in with one shared script, net/inject-server-host.mjs, which refuses an
// empty or malformed host. The itch.io build is pushed only from a commit whose ci run passed on main,
// with a butler download pinned by hash.
// Run: node net/publish-gate.mjs

import assert from "node:assert/strict";
import fs from "node:fs";
import { suite } from "./check.mjs";

const { test, run } = suite("publish gate");

const read = (path) => fs.readFileSync(new URL(path, import.meta.url), "utf8");
const EMPTY_META = '<meta name="hidama-server" content="" />';
const page = `<head>\n${EMPTY_META}\n</head>`;

test("the shared script writes a valid host into the page", async () => {
	const { injectServerHost } = await import("./inject-server-host.mjs");
	assert.match(injectServerHost(page, "zone.example.org:443"), /<meta name="hidama-server" content="zone\.example\.org:443" \/>/);
});

test("planted: an empty or malformed host is refused", async () => {
	const { injectServerHost } = await import("./inject-server-host.mjs");
	for (const host of ["", "-bad.example", "zone.example.org:99999x", 'zone.example" onload="x']) {
		assert.throws(() => injectServerHost(page, host), undefined, `accepted ${JSON.stringify(host)}`);
	}
});

test("a page without the empty server meta is refused", async () => {
	const { injectServerHost } = await import("./inject-server-host.mjs");
	assert.throws(() => injectServerHost("<head></head>", "zone.example.org"));
});

test("both publishes use the shared script and no copy of it", () => {
	for (const workflow of ["pages.yml", "itch.yml"]) {
		const text = read(`../.github/workflows/${workflow}`);
		assert.match(text, /node net\/inject-server-host\.mjs \S*index\.html/, `${workflow} must call the shared script`);
		assert.doesNotMatch(text, /sed -i .*hidama-server/, `${workflow} must not copy the injection`);
	}
});

test("the itch.io build is pushed only after ci passes on main, with a pinned butler", () => {
	const text = read("../.github/workflows/itch.yml");
	assert.match(text, /workflow_run:\s*\n\s*workflows: \[ci\]/);
	assert.match(text, /branches: \[main\]/);
	assert.match(text, /github\.event\.workflow_run\.conclusion == 'success'/);
	assert.match(text, /[0-9a-f]{64} {2}butler\.zip" \| sha256sum -c -/);
});

test("the Godot project ships in neither page bundle", () => {
	assert.match(read("../.github/workflows/pages.yml"), /run: rm -rf godot\n/, "pages.yml must leave godot/ out");
	assert.match(read("../.gitattributes"), /^\/godot export-ignore$/m, "the itch.io archive must leave godot/ out");
	assert.match(read("../.github/workflows/itch.yml"), /git archive HEAD/, "itch.yml must bundle with git archive");
});

run();
