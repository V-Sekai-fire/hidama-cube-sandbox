// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Hidden lines, pass 2 of 3: the hull ring outside this mesh's silhouette, drawn only where something opaque is
// nearer than the ring, so it shows the outline of what is hidden.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, cull_back;
stencil_mode read, compare_not_equal, 1;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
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
	// Drawn only where the ring lies behind the opaque scene. Forward+ and Mobile use reversed z (a smaller depth is
	// farther); Compatibility keeps OpenGL's (a larger depth is farther).
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	if (FRAGCOORD.z <= texture(depth_texture, SCREEN_UV).r) {
		discard;
	}
#else
	if (FRAGCOORD.z >= texture(depth_texture, SCREEN_UV).r) {
		discard;
	}
#endif
	ALBEDO = line_color.rgb;
	ALPHA = line_color.a;
}
