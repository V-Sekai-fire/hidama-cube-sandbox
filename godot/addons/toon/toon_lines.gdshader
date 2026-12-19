// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The screen half of the toon look, on a full-screen quad under the camera: lines from the depth and normal
// buffers (silhouette and object boundary from depth jumps, creases and intersections from normal turns between
// a min and a max angle), thinned with distance, tinted from the surface they cross; and the depth-offset rim.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
// Only Forward+ renders a normal-roughness buffer; Mobile and Compatibility (WebGL 2) rebuild normals from depth
// and have no channel for line brushes (ToonMeshBake carries those on the mesh there).
uniform sampler2D normal_texture : hint_normal_roughness_texture, filter_nearest;
#endif

group_uniforms lines;
uniform bool lines_enabled = true;
/** Line width in pixels at full size. */
uniform float line_width_pixels : hint_range(0.0, 8.0) = 1.5;
/** Line width as an angle, so lines look the same on every headset and screen; 0 uses line_width_pixels. */
uniform float line_width_arcminutes : hint_range(0.0, 20.0) = 0.0;
/** 1 samples each pixel once; 4 samples it at four points and averages, for smoother lines. */
uniform int line_samples : hint_range(1, 4) = 1;

group_uniforms width_reduction;
/** View distance in metres where lines start to thin. */
uniform float reduction_start = 4.0;
/** View distance in metres where lines reach their minimum width. */
uniform float reduction_end = 30.0;
/** The fraction of full width left at reduction_end. */
uniform float minimum_width : hint_range(0.0, 1.0) = 0.4;

group_uniforms alpha_reduction;
/** View distance in metres where lines start to fade. */
uniform float alpha_reduction_start = 8.0;
/** View distance in metres where lines reach their minimum opacity. */
uniform float alpha_reduction_end = 60.0;
/** Line opacity left at alpha_reduction_end; 1 never fades. */
uniform float alpha_minimum : hint_range(0.0, 1.0) = 1.0;

group_uniforms edges;
/** A depth jump larger than this fraction of the nearer depth draws a silhouette or object-boundary line. */
uniform float depth_threshold : hint_range(0.001, 0.5) = 0.03;
/** Normals turning less than this many degrees draw no crease. */
uniform float crease_minimum : hint_range(0.0, 180.0) = 35.0;
/** Normals turning this many degrees or more draw a full crease. */
uniform float crease_maximum : hint_range(0.0, 180.0) = 60.0;

/** Draw a line where two toon materials with different line brushes meet, at any angle. */
uniform float material_lines : hint_range(0.0, 1.0) = 1.0;

group_uniforms brushes;
/** Per line brush (the toon material's line_brush, 0 to 14): the width's change from the base width, as a
fraction. 0 keeps it, 1 doubles it, -1 draws no line. */
uniform float brush_width_change[15];
/** Per line brush: a colour; alpha 0 uses line_color. */
uniform vec4 brush_color[15] : source_color;

group_uniforms ink;
uniform vec4 line_color : source_color = vec4(0.10, 0.08, 0.12, 1.0);
/** How much of the line takes the darkened colour of the surface under it instead of line_color. */
uniform float surface_tint : hint_range(0.0, 1.0) = 0.6;
/** How dark the surface colour gets inside a line. */
uniform float surface_darken : hint_range(0.0, 1.0) = 0.35;

group_uniforms rim;
uniform bool rim_enabled = true;
/** How far in pixels, along the surface normal, the rim looks for what lies behind. */
uniform float rim_offset_pixels : hint_range(0.0, 16.0) = 4.0;
/** The neighbour along the normal must lie this many metres behind for the pixel to be rim. */
uniform float rim_depth_gap = 0.25;
uniform vec4 rim_color : source_color = vec4(1.0, 0.96, 0.90, 1.0);
uniform float rim_strength : hint_range(0.0, 2.0) = 0.35;
group_uniforms;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// Compatibility (WebGL 2) keeps OpenGL's depth: far is 1 and NDC z is depth * 2 - 1. Forward+ and Mobile use
// reversed z: far is 0 and NDC z is the depth itself.
float ndc_depth(float p_raw) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return p_raw * 2.0 - 1.0;
#else
	return p_raw;
#endif
}

float view_depth(vec2 p_uv, mat4 p_inverse_projection) {
	vec4 view = p_inverse_projection * vec4(p_uv * 2.0 - 1.0, ndc_depth(texture(depth_texture, p_uv).r), 1.0);
	return -view.z / view.w;
}

vec3 view_position(vec2 p_uv, mat4 p_inverse_projection) {
	vec4 view = p_inverse_projection * vec4(p_uv * 2.0 - 1.0, ndc_depth(texture(depth_texture, p_uv).r), 1.0);
	return view.xyz / view.w;
}

vec3 view_normal(vec2 p_uv, vec2 p_pixel, mat4 p_inverse_projection) {
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	return normalize(texture(normal_texture, p_uv).xyz * 2.0 - 1.0);
#else
	// From depth: the differences toward the nearer neighbour on each axis, so an edge does not bend the normal.
	vec3 here = view_position(p_uv, p_inverse_projection);
	vec3 right = view_position(p_uv + vec2(p_pixel.x, 0.0), p_inverse_projection) - here;
	vec3 left = here - view_position(p_uv - vec2(p_pixel.x, 0.0), p_inverse_projection);
	vec3 up = view_position(p_uv + vec2(0.0, p_pixel.y), p_inverse_projection) - here;
	vec3 down = here - view_position(p_uv - vec2(0.0, p_pixel.y), p_inverse_projection);
	vec3 across = abs(right.z) < abs(left.z) ? right : left;
	vec3 along = abs(up.z) < abs(down.z) ? up : down;
	vec3 normal = normalize(cross(across, along));
	return dot(normal, here) > 0.0 ? -normal : normal;
#endif
}

bool is_sky(vec2 p_uv) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return texture(depth_texture, p_uv).r >= 1.0;
#else
	return texture(depth_texture, p_uv).r <= 0.0;
#endif
}

// The toon surface writes brush * 8 + size level into roughness, which this texture returns decoded, in the
// buffer's 128 exact steps. Anything not a toon surface reads as brush 15 (roughness 1).
ivec2 brush_at(vec2 p_uv) {
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	int index = clamp(int(round(texture(normal_texture, p_uv).w * 127.0)), 0, 127);
	return ivec2(index >> 3, index & 7);
#else
	return ivec2(15, 7);
#endif
}

// [line strength, brush] of the edge test centred at p_uv.
vec2 edge_at(vec2 p_uv, vec2 p_pixel, float p_base_width, mat4 p_inverse_projection) {
	bool here_is_sky = is_sky(p_uv);
	ivec2 brush = brush_at(p_uv);
	if (here_is_sky) {
		// The sky side of a silhouette takes the brush of the object beside it.
		vec2 around[4] = vec2[](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));
		for (int i = 0; i < 4; i++) {
			vec2 uv = p_uv + around[i] * p_base_width * p_pixel;
			if (!is_sky(uv)) {
				brush = brush_at(uv);
				break;
			}
		}
	}
	float depth = view_depth(p_uv, p_inverse_projection);
	float width = p_base_width * mix(1.0, minimum_width, smoothstep(reduction_start, reduction_end, here_is_sky ? reduction_end : depth));
	if (brush.x < 15) {
		width *= max(0.0, 1.0 + brush_width_change[brush.x]) * float(brush.y) / 7.0;
	}
	if (width <= 0.0) {
		return vec2(0.0, float(brush.x));
	}
	vec2 offsets[4] = vec2[](vec2(width, 0.0), vec2(-width, 0.0), vec2(0.0, width), vec2(0.0, -width));
	vec3 normal = view_normal(p_uv, p_pixel, p_inverse_projection);
	float line = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 uv = p_uv + offsets[i] * p_pixel;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			continue;
		}
		bool there_is_sky = is_sky(uv);
		if (here_is_sky && there_is_sky) {
			continue;
		}
		if (here_is_sky != there_is_sky) {
			line = 1.0;
			continue;
		}
		float other = view_depth(uv, p_inverse_projection);
		float jump = abs(other - depth) / max(min(other, depth), 1e-4);
		line = max(line, smoothstep(depth_threshold, depth_threshold * 2.0, jump));
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
		float turn = degrees(acos(clamp(dot(normal, view_normal(uv, p_pixel, p_inverse_projection)), -1.0, 1.0)));
#else
		// The surface's turn through this pixel along the offset: the angle between the steps toward and away
		// from the neighbour, a width apart, which averages out depth noise a one-pixel normal would not.
		vec3 here = view_position(p_uv, p_inverse_projection);
		vec3 ahead = view_position(uv, p_inverse_projection) - here;
		vec3 behind = here - view_position(p_uv - offsets[i] * p_pixel, p_inverse_projection);
		float turn = (dot(ahead, ahead) > 0.0 && dot(behind, behind) > 0.0) ? degrees(acos(clamp(dot(normalize(ahead), normalize(behind)), -1.0, 1.0))) : 0.0;
#endif
		line = max(line, smoothstep(crease_minimum, max(crease_maximum, crease_minimum + 0.01), turn));
		int other_brush = brush_at(uv).x;
		if (other_brush != brush.x && other_brush < 15 && brush.x < 15) {
			line = max(line, material_lines);
		}
	}
	return vec2(line, float(brush.x));
}

void fragment() {
	vec3 scene = texture(screen_texture, SCREEN_UV).rgb;
	bool here_is_sky = is_sky(SCREEN_UV);
	float depth = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec2 pixel = 1.0 / VIEWPORT_SIZE;
	// Pixels per radian of this view, so an angular width holds on any display and in each eye.
	float pixels_per_radian = 0.5 * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]);
	float base_width = line_width_arcminutes > 0.0 ? radians(line_width_arcminutes / 60.0) * pixels_per_radian : line_width_pixels;
	float line = 0.0;
	float brush = 15.0;
	if (base_width > 0.0) {
		vec2 jitter[4] = vec2[](vec2(-0.25, -0.25), vec2(0.25, -0.25), vec2(-0.25, 0.25), vec2(0.25, 0.25));
		int samples = line_samples >= 4 ? 4 : 1;
		for (int i = 0; i < samples; i++) {
			vec2 result = edge_at(SCREEN_UV + (samples == 1 ? vec2(0.0) : jitter[i]) * pixel, pixel, base_width, INV_PROJECTION_MATRIX);
			line += result.x / float(samples);
			brush = result.y;
		}
		line *= mix(1.0, alpha_minimum, smoothstep(alpha_reduction_start, alpha_reduction_end, here_is_sky ? alpha_reduction_end : depth));
	}

	vec3 color = scene;
	if (rim_enabled && !here_is_sky) {
		vec3 normal = view_normal(SCREEN_UV, pixel, INV_PROJECTION_MATRIX);
		vec2 rim_uv = SCREEN_UV + normalize(normal.xy + 1e-6) * rim_offset_pixels * pixel;
		float gap = is_sky(rim_uv) ? rim_depth_gap * 2.0 : view_depth(rim_uv, INV_PROJECTION_MATRIX) - depth;
		color += step(rim_depth_gap, gap) * rim_color.rgb * rim_strength;
	}
	int b = int(brush + 0.5);
	vec3 ink = b < 15 && brush_color[b].a > 0.0 ? brush_color[b].rgb : line_color.rgb;
	vec3 inked = mix(ink, scene * surface_darken, surface_tint);
	ALBEDO = mix(color, inked, lines_enabled ? line : 0.0);
}
