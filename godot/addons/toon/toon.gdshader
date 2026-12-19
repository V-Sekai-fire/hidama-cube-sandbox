// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The surface half of the toon look: half-Lambert into a two-tone band (or a ramp), received shadow pushed
// into the shade band, and a hard toon highlight. Lines and the depth rim are the screen pass (toon_lines).
shader_type spatial;

group_uniforms surface;
/** The lit colour, multiplied by the base texture. */
uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D base_texture : source_color, filter_linear_mipmap, hint_default_white;
/** Emitted light, added after shading. */
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
/** Texels whose alpha (base colour alpha times texture alpha) falls below this are cut out: lashes, hair cards. 0 keeps every texel. */
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.0;

group_uniforms shading;
/** The colour the shade band multiplies the base colour by. */
uniform vec4 shade_color : source_color = vec4(0.70, 0.62, 0.80, 1.0);
/** Where the half-Lambert term crosses from shade to lit. Higher widens the shade. */
uniform float shade_threshold : hint_range(0.0, 1.0) = 0.5;
/** Half the width of the crossing. 0 is a hard edge. */
uniform float shade_softness : hint_range(0.0, 0.5) = 0.02;
/** How much cast shadow reaches the shading from directional lights. 1 takes all of it; 0 takes none, as for a reference card. */
uniform float shadow_receive : hint_range(0.0, 1.0) = 1.0;
/** Half the width of a cast shadow's edge. A shadow map's filtered edge is noisy; a hard step turns that noise into hairs. */
uniform float shadow_softness : hint_range(0.0, 0.5) = 0.2;
/** Replace the two tones with the ramp texture: u is the half-Lambert term times shadow, the texel the tone. */
uniform bool use_ramp = false;
/** One row per material: the lightmap's alpha picks the row. */
uniform sampler2D ramp : source_color, repeat_disable, filter_linear, hint_default_white;
uniform int ramp_rows : hint_range(1, 16) = 1;

group_uniforms lightmap;
/** Per-texel controls in the style of miHoYo's lightmap (ILM). R: highlight mask. G: shading, multiplied into the
light term (darker pushes toward shade, as baked occlusion). B: highlight size. A: ramp row (white is row 0).
White is neutral. */
uniform sampler2D lightmap_texture : hint_default_white, filter_linear_mipmap;

group_uniforms face;
/** A face shadow map: per texel, how far the light must come round from the front before the texel falls into
shade (white: lit until the light is behind). Shades the face by the light's angle about the head, not by the
mesh's normals. The map is drawn for a light from the face's right; the mirror image serves the left. */
uniform bool use_face_map = false;
uniform sampler2D face_shadow_map : hint_default_white, filter_linear, repeat_disable;
uniform float face_softness : hint_range(0.0, 0.2) = 0.01;
// The head's forward and right in world space, set every frame by ToonSkeletonProxy from the head bone.
uniform vec3 face_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 face_right = vec3(1.0, 0.0, 0.0);

group_uniforms matcap;
/** A matcap (sphere map), multiplied by the base colour and added, for metals. Black is none. */
uniform sampler2D matcap_texture : source_color, hint_default_black, filter_linear;
uniform float matcap_energy : hint_range(0.0, 4.0) = 1.0;
/** Where the matcap applies (R). */
uniform sampler2D matcap_mask : hint_default_white, filter_linear_mipmap;

group_uniforms highlight;
/** 0 turns the highlight off; larger values widen the hard-edged spot. */
uniform float specular_size : hint_range(0.0, 1.0) = 0.0;
uniform float specular_energy : hint_range(0.0, 4.0) = 1.0;

group_uniforms line_brush;
/** Which line-pass brush draws this material's lines (0 to 14), and where it meets a different ID a
material-boundary line is drawn. */
uniform int line_brush : hint_range(0, 14) = 0;
/** Scales the line width over the surface (R): black draws no line, white the full width. */
uniform sampler2D line_size_map : hint_default_white, filter_linear_mipmap;

group_uniforms wireframe;
/** Width in pixels of the mesh's edges drawn on the surface; 0 draws none. Needs a ToonMeshBake on the mesh. */
uniform float wire_width : hint_range(0.0, 4.0) = 0.0;
uniform vec4 wire_color : source_color = vec4(0.10, 0.08, 0.12, 1.0);
/** Draw every edge, or only the edges ToonMeshBake marked (selected edges). */
uniform bool wire_all_edges = true;

group_uniforms skeleton_proxy;
/** How far the shading follows the skin joints' tapered capsules instead of the mesh normals. Needs a ToonSkeletonProxy on the mesh. */
uniform float capsule_weight : hint_range(0.0, 1.0) = 1.0;
// Written every frame by ToonSkeletonProxy, one tapered capsule per skin joint in mesh space; the inspector
// hides them. 0 capsules: off.
uniform int proxy_capsule_count = 0;
uniform vec3 proxy_start[128];
uniform vec3 proxy_end[128];
// x: radius at proxy_start, y: radius at proxy_end.
uniform vec2 proxy_radii[128];
group_uniforms;

// The convex hull of two spheres. In the plane of the axis, with t along it and q away from it, the side is the
// line tangent to both circles: outward normal (s, c) with s = (ra - rb) / length, touching the start circle
// at u = 0 and the end circle at u = length * c, where u = t * c - q * s runs along the tangent.
float tapered_capsule(vec3 p_point, vec3 p_start, vec3 p_end, float p_start_radius, float p_end_radius) {
	vec3 axis = p_end - p_start;
	float length_ = length(axis);
	if (length_ <= abs(p_start_radius - p_end_radius) + 1e-6) {
		// One sphere holds the other, so the larger one is the whole shape.
		return p_start_radius >= p_end_radius ? length(p_point - p_start) - p_start_radius : length(p_point - p_end) - p_end_radius;
	}
	vec3 direction = axis / length_;
	vec3 from_start = p_point - p_start;
	float t = dot(from_start, direction);
	float q = length(from_start - direction * t);
	float s = (p_start_radius - p_end_radius) / length_;
	float c = sqrt(1.0 - s * s);
	float u = t * c - q * s;
	if (u < 0.0) {
		return length(from_start) - p_start_radius;
	}
	if (u > length_ * c) {
		return length(p_point - p_end) - p_end_radius;
	}
	return t * s + q * c - p_start_radius;
}

// Unnormalised; zero where the capsule gives no direction (a point on its own axis inside it).
vec3 capsule_gradient(vec3 p_point, uint p_capsule) {
	const float step_ = 0.0005;
	vec3 a = proxy_start[p_capsule];
	vec3 b = proxy_end[p_capsule];
	vec2 r = proxy_radii[p_capsule];
	return vec3(
			tapered_capsule(p_point + vec3(step_, 0.0, 0.0), a, b, r.x, r.y) - tapered_capsule(p_point - vec3(step_, 0.0, 0.0), a, b, r.x, r.y),
			tapered_capsule(p_point + vec3(0.0, step_, 0.0), a, b, r.x, r.y) - tapered_capsule(p_point - vec3(0.0, step_, 0.0), a, b, r.x, r.y),
			tapered_capsule(p_point + vec3(0.0, 0.0, step_), a, b, r.x, r.y) - tapered_capsule(p_point - vec3(0.0, 0.0, step_), a, b, r.x, r.y));
}

varying vec4 edge_corner;
varying vec4 lightmap_sample;
varying vec2 face_threshold;

void vertex() {
	edge_corner = CUSTOM2;
	if (proxy_capsule_count > 0 && capsule_weight > 0.0) {
		vec3 blended = vec3(0.0);
		// The skin's top four joints and weights ride in CUSTOM0 and CUSTOM1 (ToonSkeletonProxy bakes them):
		// compute skinning consumes BONE_INDICES and BONE_WEIGHTS before this shader runs.
		for (int i = 0; i < 4; i++) {
			uint capsule = uint(CUSTOM0[i] + 0.5);
			if (CUSTOM1[i] <= 0.0 || capsule >= uint(min(proxy_capsule_count, 128))) {
				continue;
			}
			vec3 gradient = capsule_gradient(VERTEX, capsule);
			if (dot(gradient, gradient) > 1e-14) {
				blended += normalize(gradient) * CUSTOM1[i];
			}
		}
		if (dot(blended, blended) > 1e-8) {
			NORMAL = normalize(mix(NORMAL, normalize(blended), capsule_weight));
		}
	}
}

void fragment() {
	vec4 base = base_color * texture(base_texture, UV);
	ALBEDO = base.rgb;
	// Scissor, not blend: a cut-out stays in the opaque pass, so the line pass still sees its depth and normal.
	ALPHA = base.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = emission_color.rgb;
	lightmap_sample = texture(lightmap_texture, UV);
	if (use_face_map) {
		face_threshold = vec2(texture(face_shadow_map, UV).r, texture(face_shadow_map, vec2(1.0 - UV.x, UV.y)).r);
	}
	vec3 matcap = texture(matcap_texture, NORMAL.xy * vec2(0.5, -0.5) + 0.5).rgb;
	EMISSION += matcap * base.rgb * matcap_energy * texture(matcap_mask, UV).r;
	if (wire_width > 0.0) {
		// CUSTOM2: xyz the corner's barycentric coordinate, w a bit per edge marked (bit i: the edge opposite corner i).
		int marked = int(edge_corner.w + 0.5);
		float ink = 0.0;
		for (int i = 0; i < 3; i++) {
			if (wire_all_edges || ((marked >> i) & 1) == 1) {
				ink = max(ink, 1.0 - smoothstep(0.0, fwidth(edge_corner[i]) * wire_width, edge_corner[i]));
			}
		}
		ALBEDO *= 1.0 - ink;
		EMISSION = mix(EMISSION, wire_color.rgb, ink);
	}
	// The normal-roughness buffer carries the line brush to the screen pass (a toon surface has no specular, so its
	// roughness shows nowhere): index = brush * 8 + size level, in the buffer's 128 exact steps (127 is roughness 1,
	// which every other material reads as).
	int size_level = int(round(clamp(texture(line_size_map, UV).r, 0.0, 1.0) * 7.0));
	ROUGHNESS = float(line_brush * 8 + size_level) / 127.0;
}

void light() {
	// ATTENUATION carries the shadow, so a cast shadow lands in the shade band rather than darkening it twice.
	// A directional light's ATTENUATION is its shadow alone, so shadow_receive can scale it; other lights' also
	// carries distance falloff, which stays.
	float attenuation = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, shadow_receive) : ATTENUATION;
	// The cast shadow gets its own, wider edge, so the shadow filter's noise reads as a soft edge, not as hairs.
	float shadow = LIGHT_IS_DIRECTIONAL ? smoothstep(0.5 - shadow_softness, 0.5 + shadow_softness + 1e-4, attenuation) : 1.0;
	float lit;
	if (use_face_map) {
		// The light's angle about the head, from 0 (in front) to 1 (behind), against the map's threshold for the
		// side the light comes from.
		vec3 light_world = (INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz;
		vec3 up = normalize(cross(face_right, face_forward));
		vec3 across = light_world - up * dot(light_world, up);
		float around = dot(across, across) > 1e-8 ? acos(clamp(dot(normalize(across), normalize(face_forward)), -1.0, 1.0)) / PI : 0.5;
		float threshold = dot(across, face_right) >= 0.0 ? face_threshold.x : face_threshold.y;
		lit = smoothstep(around - face_softness, around + face_softness, threshold) * (LIGHT_IS_DIRECTIONAL ? 1.0 : attenuation);
	} else {
		lit = (dot(NORMAL, LIGHT) * 0.5 + 0.5) * (LIGHT_IS_DIRECTIONAL ? 1.0 : attenuation);
	}
	lit *= lightmap_sample.g;
	vec3 tone;
	if (use_ramp) {
		float row = clamp(floor((1.0 - lightmap_sample.a) * float(ramp_rows)), 0.0, float(ramp_rows - 1));
		tone = texture(ramp, vec2(clamp(lit, 0.005, 0.995), (row + 0.5) / float(ramp_rows))).rgb;
	} else {
		tone = mix(shade_color.rgb, vec3(1.0), smoothstep(shade_threshold - shade_softness, shade_threshold + shade_softness, lit));
	}
	// A cast shadow takes the band to the shade tone (the ramp's first texel), through its own soft edge.
	vec3 shaded_tone = use_ramp ? texture(ramp, vec2(0.005, (floor(clamp((1.0 - lightmap_sample.a) * float(ramp_rows), 0.0, float(ramp_rows - 1))) + 0.5) / float(ramp_rows))).rgb : shade_color.rgb;
	tone = mix(shaded_tone, tone, shadow);
	DIFFUSE_LIGHT += tone * LIGHT_COLOR / PI;
	float size = specular_size * lightmap_sample.b;
	if (size > 0.0) {
		float facing = dot(NORMAL, normalize(VIEW + LIGHT));
		float edge = 1.0 - size * size;
		SPECULAR_LIGHT += smoothstep(edge - 0.002, edge + 0.002, facing) * shadow * specular_energy * lightmap_sample.r * LIGHT_COLOR / PI;
	}
}
