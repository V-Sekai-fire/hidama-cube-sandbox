# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The toon inspector's rules and the shaders' inspector layout, headless. Run, in godot/:
##   godot --headless --path . --script res://tests/toon/toon_inspector_test.gd

const Rules := preload("res://addons/toon/inspector_rules.gd")
const SURFACE := preload("res://addons/toon/toon.gdshader")
const LINES := preload("res://addons/toon/toon_lines.gdshader")

var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)


## uniform name -> the group it sits under ("" before any group).
static func _groups_of(p_shader: Shader) -> Dictionary:
	var placed := {}
	var group := ""
	for entry: Dictionary in p_shader.get_shader_uniform_list(true):
		if entry.usage & PROPERTY_USAGE_GROUP:
			group = entry.name
		else:
			placed[entry.name] = group
	return placed


func _initialize() -> void:
	var surface := ShaderMaterial.new()
	surface.shader = SURFACE
	var lines := ShaderMaterial.new()
	lines.shader = LINES
	var other := ShaderMaterial.new()
	other.shader = Shader.new()
	other.shader.code = "shader_type spatial; uniform int proxy_capsule_count = 3;"
	_expect(Rules.handles(surface), "the inspector takes the toon surface material")
	_expect(Rules.handles(lines), "the inspector takes the line pass material")
	_expect(not Rules.handles(StandardMaterial3D.new()), "control: the inspector leaves a StandardMaterial3D alone")
	_expect(not Rules.handles(other), "control: the inspector leaves another shader's material alone, even one with the same uniform")
	for hidden in Rules.POSE_DRIVEN:
		_expect(Rules.hides(hidden), "%s is hidden" % hidden)
	for shown in ["shader_parameter/base_color", "shader_parameter/capsule_weight", "shader_parameter/shade_threshold"]:
		_expect(not Rules.hides(shown), "control: %s stays in the inspector" % shown)
	_expect(Rules.proxy_summary(surface).begins_with("No capsules"), "a material with no capsules says how to add them")
	surface.set_shader_parameter("proxy_capsule_count", 51)
	_expect(Rules.proxy_summary(surface).begins_with("51 capsules"), "a driven material says how many capsules drive it")

	var surface_groups := _groups_of(SURFACE)
	var expected_surface := {base_color = "surface", emission_color = "surface", shade_color = "shading", shade_threshold = "shading",
			use_ramp = "shading", ramp = "shading", specular_size = "highlight", capsule_weight = "skeleton_proxy", proxy_start = "skeleton_proxy"}
	for uniform: String in expected_surface:
		_expect(surface_groups.get(uniform, "<missing>") == expected_surface[uniform], "surface: %s sits under %s, found %s" % [uniform, expected_surface[uniform], surface_groups.get(uniform, "<missing>")])
	var added_surface := {ramp_rows = "shading", shadow_receive = "shading", lightmap_texture = "lightmap", use_face_map = "face",
			face_shadow_map = "face", matcap_texture = "matcap", matcap_mask = "matcap", line_brush = "line_brush",
			line_size_map = "line_brush", wire_width = "wireframe", wire_all_edges = "wireframe"}
	for uniform: String in added_surface:
		_expect(surface_groups.get(uniform, "<missing>") == added_surface[uniform], "surface: %s sits under %s, found %s" % [uniform, added_surface[uniform], surface_groups.get(uniform, "<missing>")])
	for hidden in ["shader_parameter/face_forward", "shader_parameter/face_right"]:
		_expect(Rules.hides(hidden), "%s, set by the proxy every frame, is hidden" % hidden)
	var lines_groups := _groups_of(LINES)
	var expected_lines := {lines_enabled = "lines", reduction_start = "width_reduction", depth_threshold = "edges", crease_maximum = "edges",
			line_color = "ink", rim_enabled = "rim", rim_strength = "rim"}
	expected_lines.merge({line_width_arcminutes = "lines", line_samples = "lines", alpha_minimum = "alpha_reduction",
			material_lines = "edges", brush_width_change = "brushes", brush_color = "brushes"})
	for uniform: String in expected_lines:
		_expect(lines_groups.get(uniform, "<missing>") == expected_lines[uniform], "lines: %s sits under %s, found %s" % [uniform, expected_lines[uniform], lines_groups.get(uniform, "<missing>")])
	_expect(not lines_groups.has("screen_texture"), "lines: the screen, depth and normal buffers are not editable parameters")

	print("toon inspector: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
