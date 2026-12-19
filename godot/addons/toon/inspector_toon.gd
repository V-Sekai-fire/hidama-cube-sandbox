# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
@tool
extends EditorInspectorPlugin
## The toon materials in the inspector. The shaders' groups, ranges and doc comments give the sections, sliders
## and tooltips; this hides the capsule arrays ToonSkeletonProxy rewrites every frame and shows one line saying
## what drives them (inspector_rules.gd).

const Rules := preload("inspector_rules.gd")


func _can_handle(p_object: Object) -> bool:
	return Rules.handles(p_object)


func _parse_property(p_object: Object, _type: Variant.Type, p_name: String, _hint_type: PropertyHint,
		_hint_string: String, _usage_flags: int, _wide: bool) -> bool:
	if not Rules.hides(p_name):
		return false
	if p_name == Rules.SUMMARY_AT:
		var summary := Label.new()
		summary.text = Rules.proxy_summary(p_object as ShaderMaterial)
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_custom_control(summary)
	return true
