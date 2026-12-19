// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Hidden lines, pass 3 of 3: clears the stencil this mesh's silhouette was marked with, so the next mesh starts
// clean.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, cull_back;
stencil_mode write, compare_always, 0;

uniform float width_arcminutes = 3.0;
uniform vec4 line_color : source_color;
uniform bool use_smoothed_normals = true;

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
