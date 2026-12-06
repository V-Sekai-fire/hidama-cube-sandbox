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

const godotProject = '[application]\n\nconfig/name="hidama"\n\n[hidama]\n\nserver_host=""\n';

test("the shared script writes a valid host into the Godot project", async () => {
	const { injectGodotServerHost } = await import("./inject-server-host.mjs");
	assert.match(injectGodotServerHost(godotProject, "zone.example.org:443"), /^\[hidama\]\n\nserver_host="zone\.example\.org:443"$/m);
});

test("planted: a bad host, or a project without the empty setting, is refused for Godot", async () => {
	const { injectGodotServerHost } = await import("./inject-server-host.mjs");
	for (const host of ["", "-bad.example", 'zone.example" x="']) {
		assert.throws(() => injectGodotServerHost(godotProject, host), undefined, `accepted ${JSON.stringify(host)}`);
	}
	assert.throws(() => injectGodotServerHost(godotProject.replace('server_host=""', 'server_host="old.example"'), "zone.example.org"));
	assert.throws(() => injectGodotServerHost(read("../godot/project.godot").replace("[hidama]", "[other]"), "zone.example.org"));
	assert.doesNotThrow(() => injectGodotServerHost(read("../godot/project.godot"), "zone.example.org"));
});

test("itch.io gets the Windows export from the flake, beside the html build", () => {
	const text = read("../.github/workflows/itch.yml");
	assert.match(text, /SERVER_HOST: \$\{\{ vars\.CUBE_SANDBOX_SERVER_HOST \}\}\n\s*run: \|\n\s*nix build --impure -L '\.#windows'/);
	assert.match(text, /butler" push "\$RUNNER_TEMP\/windows" ifiregames\/hidama:windows/);
	const flake = read("../flake.nix");
	assert.match(flake, /node net\/inject-server-host\.mjs godot\/project\.godot/, "the flake must use the shared script");
	assert.match(flake, /windows = mkWindowsExport \(builtins\.getEnv "SERVER_HOST"\)/);
	assert.match(flake, /windows-export = mkWindowsExport "zone\.example\.org"/, "ci's check must be the same export");
	assert.match(read("../.github/workflows/ci.yml"), /nix build -L '\.#checks\.x86_64-linux\.windows-export'/, "ci must run it");
	assert.doesNotMatch(text + read("../.github/workflows/ci.yml"), /godot-windows-export\.sh/, "the export runs only in the flake");
});

test("the Godot project ships in neither page bundle", () => {
	assert.match(read("../.github/workflows/pages.yml"), /run: rm -rf godot flake.nix flake.lock nix\n/, "pages.yml must leave godot/ and the flake out");
	assert.match(read("../.gitattributes"), /^\/godot export-ignore$/m, "the itch.io archive must leave godot/ out");
	assert.match(read("../.github/workflows/itch.yml"), /git archive HEAD/, "itch.yml must bundle with git archive");
});

run();
