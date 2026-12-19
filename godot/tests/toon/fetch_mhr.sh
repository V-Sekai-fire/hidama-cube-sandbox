#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Fetches Meta's Momentum Human Rig (MHR) v1.2.2 rig and LOD 2, Apache-2.0, for the toon character gate. The
# assets stay outside the tree; their licence travels inside each zip. Usage: fetch_mhr.sh DIR
set -euo pipefail
dir="${1:?usage: fetch_mhr.sh DIR}"
base=https://github.com/facebookresearch/MHR/releases/download/v1.2.2
mkdir -p "$dir"
cd "$dir"
while read -r sum file; do
	[ -f "$file" ] || curl -sfL -o "$file" "$base/$file"
	echo "$sum  $file" | sha256sum -c --quiet -
	unzip -oq "$file"
done <<'SUMS'
e8fa874ccdaa12a87ee830d5aac84581c68bde6dceb919836d75c39671c05724 mhr-assets-v1-common.zip
2a5558857474709532884a5915dafef7f3bbc5eb6931e6b7bd82c50ee1ececc9 mhr-assets-v1-lod2.zip
SUMS
ls rig.npz lod2.npz LICENSE.txt
