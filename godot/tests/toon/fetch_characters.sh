#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Fetches the two judging characters for the toon look, by cafemohka, Apache-2.0 (each repository carries the
# author's licence and notice), at pinned commits, and exports each .blend to GLB with Blender (visible objects
# only); the look-development script attaches Marocchino's textures, which its .blend links to no material.
# The assets stay outside the tree. Usage: fetch_characters.sh DIR
set -euo pipefail
dir="${1:?usage: fetch_characters.sh DIR}"
mkdir -p "$dir"
cd "$dir"
while read -r name commit blend; do
	if [ ! -d "$name/.git" ]; then
		git clone -q --no-checkout "https://github.com/chibifire-stages/$name.git" "$name"
	fi
	git -C "$name" -c advice.detachedHead=false checkout -q "$commit"
	[ "$(git -C "$name" rev-parse HEAD)" = "$commit" ]
	out="$PWD/$name.glb"
	# Mire's .blend stands six outfit pieces 1 to 3 m beside the figure (a display layout; the rows marked off in
	# Mire.wardrobe.tsv); put them back on the figure so the variants can be worn and judged.
	[ -f "$out" ] || blender -b "$name/$blend" --python-expr "import bpy
for piece in ['Mire.Ms.Body.A', 'Mire.Ms.Body.B', 'Mire.Ms.Body.C', 'Mire.Ms.Fleur.Dress', 'Mire.Ms.Fleur.Dress.Alt', 'Mire.Ms.Sweater']:
	if piece in bpy.data.objects:
		bpy.data.objects[piece].location = (0.0, 0.0, 0.0)
bpy.ops.export_scene.gltf(filepath='$out', export_format='GLB', use_visible=True, export_animations=False)" > "$name.export.log" 2>&1
	ls -la "$out"
done <<'PINS'
character-marocchino dcd38ff7f6f2ea10a584dca383a6b7c3fab27d36 Marocchino.blend
character-mille-mire-feuille ee77c5b1198b441bf261fe27e85dd2f86e1781ff Mire.blend
PINS
