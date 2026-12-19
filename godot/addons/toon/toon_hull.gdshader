// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The inverted hull: the back faces pushed out, drawn in the line colour, an outline that follows the mesh (the
// way miHoYo draws characters' lines). Chained after the toon surface by ToonMeshBake.
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, fog_disabled;

uniform float width_arcminutes : hint_range(0.0, 30.0) = 3.0;
uniform vec4 line_color : source_color = vec4(0.10, 0.08, 0.12, 1.0);
uniform bool use_smoothed_normals = true;

// Pushes the vertex out along its (smoothed) normal by an angle as seen from this eye, so the width holds in VR.
void expand(inout vec4 r_position, vec3 p_vertex, vec3 p_normal, vec3 p_tangent, vec3 p_binormal, vec4 p_custom3, mat4 p_modelview, mat4 p_projection) {
	vec3 normal = p_normal;
	if (use_smoothed_normals && dot(p_custom3.xyz, p_custom3.xyz) > 0.0) {
		normal = normalize(p_tangent * p_custom3.x + p_binormal * p_custom3.y + p_normal * p_custom3.z);
	}
	vec4 at = p_modelview * vec4(p_vertex, 1.0);
	vec3 out_normal = normalize(mat3(p_modelview) * normal);
	at.xyz += out_normal * length(at.xyz) * radians(width_arcminutes / 60.0);
	r_position = p_projection * at;
}

void vertex() {
	expand(POSITION, VERTEX, NORMAL, TANGENT, BINORMAL, CUSTOM3, MODELVIEW_MATRIX, PROJECTION_MATRIX);
}

void fragment() {
	ALBEDO = line_color.rgb;
}
