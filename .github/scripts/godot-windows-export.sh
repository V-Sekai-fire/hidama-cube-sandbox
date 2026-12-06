#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Exports the Godot cube sandbox for Windows 64-bit into the directory $1, with the server host
# $SERVER_HOST written into the project. The template and fdb_c.dll (which the template links) come from
# the engine release the editor came from, checked against its SHA256SUMS. Run after godot-editor.sh,
# in a throwaway checkout: it edits godot/project.godot and godot/export_presets.cfg.
set -euo pipefail
out=$1
template=godot.windows.template_release.double.x86_64.llvm.exe
base="https://github.com/V-Sekai-fire/entities-zone/releases/download/$ENGINE_RELEASE"
(cd "$RUNNER_TEMP" && curl -sSfL -O "$base/$template" -O "$base/fdb_c.dll" \
	&& grep -E "  ($template|fdb_c\.dll)\$" SHA256SUMS | sha256sum -c -)
sed -i "s|^custom_template/release=\"\"|custom_template/release=\"$RUNNER_TEMP/$template\"|" godot/export_presets.cfg
grep -q "^custom_template/release=\"$RUNNER_TEMP/$template\"" godot/export_presets.cfg
node net/inject-server-host.mjs godot/project.godot
mkdir -p "$out"
"$GODOT" --headless --path godot --export-release Windows "$out/hidama.exe"
cp "$RUNNER_TEMP/fdb_c.dll" "$out/"
# The export must hold the cube sandbox and the host; Godot can report an export error and still exit 0.
for file in hidama.exe hidama.pck fdb_c.dll; do
	[ -s "$out/$file" ] || { echo "::error::the Windows export has no $file"; exit 1; }
done
grep -aq 'cube_sandbox.gd' "$out/hidama.pck" || { echo "::error::the pack has no cube sandbox"; exit 1; }
grep -aqF "$SERVER_HOST" "$out/hidama.pck" || { echo "::error::the pack does not carry the server host"; exit 1; }
ls -l "$out"
