# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What the toon inspector does, apart from the editor so it can be tested headless.

const SURFACE := preload("toon.gdshader")
const LINES := preload("toon_lines.gdshader")
## Rewritten every frame by ToonSkeletonProxy: not for hand editing.
const POSE_DRIVEN: Array[String] = [
	"shader_parameter/proxy_capsule_count",
	"shader_parameter/proxy_start",
	"shader_parameter/proxy_end",
	"shader_parameter/proxy_radii",
	"shader_parameter/face_forward",
	"shader_parameter/face_right",
]
## The property the summary line replaces.
const SUMMARY_AT := "shader_parameter/proxy_capsule_count"


static func handles(p_object: Object) -> bool:
	var material := p_object as ShaderMaterial
	return material != null and (material.shader == SURFACE or material.shader == LINES)


static func hides(p_property: String) -> bool:
	return POSE_DRIVEN.has(p_property)


static func proxy_summary(p_material: ShaderMaterial) -> String:
	var count: Variant = p_material.get_shader_parameter("proxy_capsule_count")
	if count == null or int(count) <= 0:
		return "No capsules: add a ToonSkeletonProxy to the skinned mesh to shade through its joints."
	return "%d capsules, one per skin joint, set every frame by ToonSkeletonProxy." % int(count)
