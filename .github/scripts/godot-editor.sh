#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Downloads the double-precision editor of $ENGINE_RELEASE and the libfdb_c.so it links, checks both against SHA256SUMS,
# and sets GODOT and LD_LIBRARY_PATH for the steps after it.
set -euo pipefail
cd "$RUNNER_TEMP"
base="https://github.com/V-Sekai-fire/entities-zone/releases/download/$ENGINE_RELEASE"
curl -sSfL -O "$base/$GODOT_BIN" -O "$base/libfdb_c.so" -O "$base/SHA256SUMS"
grep -E "  ($GODOT_BIN|libfdb_c\.so)\$" SHA256SUMS | sha256sum -c -
chmod +x "$GODOT_BIN"
echo "GODOT=$RUNNER_TEMP/$GODOT_BIN" >> "$GITHUB_ENV"
echo "LD_LIBRARY_PATH=$RUNNER_TEMP" >> "$GITHUB_ENV"
