# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Renders the toon look on the GPU and measures it; every check carries a planted control that must fail it.
## Needs a real renderer, not --headless. Run, in godot/:
##   godot --path . --resolution 640x360 --script res://tests/toon/toon_gate.gd

const SURFACE := preload("res://addons/toon/toon.gdshader")
const LINES := preload("res://addons/toon/toon_lines.gdshader")
const SPHERE_CENTER := Vector3(-0.9, 0.6, 0.0)
const SPHERE_RADIUS := 0.6
const DIFFERENT := 0.08 # a luminance change this large marks a pixel as touched by a pass

var _problems := PackedStringArray()
var _checks := 0
var _logger := ShaderErrorLogger.new()
var _camera: Camera3D
var _lines: ShaderMaterial
var _sphere: MeshInstance3D
var _main_meshes: Array[MeshInstance3D] = []
var _sun: DirectionalLight3D


class ShaderErrorLogger extends Logger:
	var errors := PackedStringArray()
	var _mutex := Mutex.new()

	func _log_error(_function: String, p_file: String, p_line: int, p_code: String, p_rationale: String,
			_editor_notify: bool, p_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if p_error_type != ERROR_TYPE_SHADER and p_error_type != ERROR_TYPE_SCRIPT:
			return
		_mutex.lock()
		errors.append("%s %s (%s:%d)" % [p_code, p_rationale, p_file, p_line])
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize() -> void:
	OS.add_logger(_logger)
	_build_scene()
	_run.call_deferred()


func _toon(p_color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("base_color", p_color)
	return material


func _add_mesh(p_mesh: Mesh, p_material: Material, p_transform: Transform3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = p_mesh
	node.material_override = p_material
	node.transform = p_transform
	root.add_child(node)
	_main_meshes.append(node)
	return node


func _build_scene() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.65, 0.80)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.30, 0.30, 0.36)
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = environment
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	root.add_child(sun)
	_sun = sun
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	sun.look_at_from_position(Vector3(4.0, 2.5, 0.5), Vector3.ZERO)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.look_at_from_position(Vector3(0.0, 1.6, 3.6), Vector3(0.1, 0.5, 0.0))
	_camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.flip_faces = true
	_lines = ShaderMaterial.new()
	_lines.shader = LINES
	var screen_pass := MeshInstance3D.new()
	screen_pass.mesh = quad
	screen_pass.material_override = _lines
	screen_pass.extra_cull_margin = 16384.0
	_camera.add_child(screen_pass)
	var sphere := SphereMesh.new()
	sphere.radius = SPHERE_RADIUS
	sphere.height = SPHERE_RADIUS * 2.0
	_sphere = _add_mesh(sphere, _toon(Color(0.95, 0.55, 0.50)), Transform3D(Basis(), SPHERE_CENTER))
	var cube := BoxMesh.new()
	_add_mesh(cube, _toon(Color(0.45, 0.70, 0.95)), Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(30.0), 0.0)), Vector3(0.8, 0.5, 0.0)))
	_add_mesh(cube, _toon(Color(0.95, 0.85, 0.40)), Transform3D(Basis.from_euler(Vector3(deg_to_rad(20.0), deg_to_rad(45.0), 0.0)).scaled(Vector3.ONE * 0.7), Vector3(1.25, 0.75, -0.35)))
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(12.0, 12.0)
	_add_mesh(floor_mesh, _toon(Color(0.80, 0.80, 0.78)), Transform3D())


func _set_lines(p_parameters: Dictionary) -> void:
	var defaults := {lines_enabled = true, rim_enabled = true, line_width_pixels = 1.5, reduction_start = 4.0,
			reduction_end = 30.0, minimum_width = 0.4, crease_minimum = 35.0, crease_maximum = 60.0,
			rim_strength = 0.35}
	defaults.merge(p_parameters, true)
	for name: String in defaults:
		_lines.set_shader_parameter(name, defaults[name])


func _render() -> Image:
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


static func _luminance(p_image: Image, p_x: int, p_y: int) -> float:
	return p_image.get_pixel(p_x, p_y).get_luminance()


static func _touched(p_a: Image, p_b: Image) -> int:
	var count := 0
	for y in p_a.get_height():
		for x in p_a.get_width():
			if absf(_luminance(p_a, x, y) - _luminance(p_b, x, y)) > DIFFERENT:
				count += 1
	return count


## [levels, share of the second level]: how many distinct 8-bit luminance levels cover 95% of the sphere's
## inner pixels, and the fraction of those pixels the second most common level holds (the shade band).
func _sphere_levels(p_image: Image) -> Array:
	var center := _camera.unproject_position(SPHERE_CENTER)
	var radius := center.distance_to(_camera.unproject_position(SPHERE_CENTER + _camera.global_basis.x * SPHERE_RADIUS))
	var histogram := {}
	var total := 0
	for y in range(int(center.y - radius), int(center.y + radius) + 1):
		for x in range(int(center.x - radius), int(center.x + radius) + 1):
			if Vector2(x, y).distance_to(center) > radius * 0.8:
				continue
			var level := int(round(_luminance(p_image, x, y) * 255.0))
			histogram[level] = histogram.get(level, 0) + 1
			total += 1
	var counts: Array = histogram.values()
	counts.sort()
	counts.reverse()
	var covered := 0
	var levels := 0
	for count: int in counts:
		covered += count
		levels += 1
		if covered >= total * 0.95:
			break
	return [levels, float(counts[1]) / total if counts.size() > 1 else 0.0]


## The floor's shadows, below the horizon: boundary pixels over the square root of the shadowed area.
func _shadow_raggedness(p_image: Image) -> float:
	var width := p_image.get_width()
	var height := p_image.get_height()
	var top := int(_camera.unproject_position(Vector3(0.0, 0.0, -5.5)).y) + 2
	var floor_level := _floor_luminance(p_image, top)
	var shadow := PackedByteArray()
	shadow.resize(width * height)
	var area := 0
	for y in range(top, height):
		for x in width:
			var lum := p_image.get_pixel(x, y).get_luminance()
			if lum < floor_level - 0.04 and lum > floor_level - 0.4:
				shadow[y * width + x] = 1
				area += 1
	var boundary := 0
	for y in range(top + 1, height - 1):
		for x in range(1, width - 1):
			var at := y * width + x
			if shadow[at] == 1 and (shadow[at - 1] == 0 or shadow[at + 1] == 0 or shadow[at - width] == 0 or shadow[at + width] == 0):
				boundary += 1
	return boundary / sqrt(maxf(area, 1.0))


## The lit floor's luminance: the most common level below the horizon.
static func _floor_luminance(p_image: Image, p_top: int) -> float:
	var histogram := {}
	for y in range(p_top, p_image.get_height()):
		for x in p_image.get_width():
			var level := int(round(p_image.get_pixel(x, y).get_luminance() * 255.0))
			histogram[level] = histogram.get(level, 0) + 1
	var best := 0
	for level: int in histogram:
		if histogram[level] > histogram.get(best, 0):
			best = level
	return best / 255.0


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _run() -> void:
	_set_lines({lines_enabled = false, rim_enabled = false})
	var bare := await _render()
	var bare_again := await _render()
	_expect(_touched(bare, bare_again) == 0, "control: two identical renders differ in 0 pixels")

	var toon_bands := _sphere_levels(bare)
	var toon_levels: int = toon_bands[0]
	var toon_material := _sphere.material_override
	var standard := StandardMaterial3D.new()
	standard.albedo_color = Color(0.95, 0.55, 0.50)
	_sphere.material_override = standard
	var standard_bands := _sphere_levels(await _render())
	var standard_levels: int = standard_bands[0]
	_sphere.material_override = toon_material
	_expect(toon_levels <= 8, "banding: toon sphere covers 95%% of its pixels in %d levels (<= 8)" % toon_levels)
	# A two-tone gives its second tone a real area; a smooth gradient spreads every level thin.
	_expect(toon_bands[1] >= 0.05, "banding: the second tone holds %.0f%% of the sphere (>= 5%%)" % (toon_bands[1] * 100.0))
	_expect(standard_bands[1] < 0.05, "control: the StandardMaterial3D sphere's second level holds %.1f%% (< 5%%)" % (standard_bands[1] * 100.0))
	_expect(standard_levels > 20, "control: a StandardMaterial3D sphere needs %d levels (> 20), so the banding check can fail" % standard_levels)

	_set_lines({rim_enabled = false})
	var inked := await _render()
	var all_lines := _touched(bare, inked)
	_expect(all_lines > bare.get_width() * bare.get_height() / 200, "lines: %d pixels inked (> 0.5%% of the frame)" % all_lines)
	_set_lines({rim_enabled = false, crease_minimum = 170.0, crease_maximum = 179.0})
	var silhouette_lines := _touched(bare, await _render())
	_expect(all_lines - silhouette_lines >= all_lines / 10, "creases: %d of %d inked pixels are crease and intersection lines (>= 10%%); silhouette only, %d" % [all_lines - silhouette_lines, all_lines, silhouette_lines])

	_set_lines({rim_enabled = false, line_width_pixels = 3.0, reduction_start = 0.5, reduction_end = 6.0, minimum_width = 1.0})
	var unreduced := _touched(bare, await _render())
	_set_lines({rim_enabled = false, line_width_pixels = 3.0, reduction_start = 0.5, reduction_end = 6.0, minimum_width = 0.2})
	var reduced := _touched(bare, await _render())
	_expect(reduced <= unreduced * 0.8, "reduction: distance thins the lines, %d inked pixels from %d (<= 80%%)" % [reduced, unreduced])

	_set_lines({lines_enabled = false})
	var rimmed := _touched(bare, await _render())
	_set_lines({lines_enabled = false, rim_strength = 0.0})
	var unrimmed := _touched(bare, await _render())
	_expect(rimmed > 50, "rim: %d pixels lit by the depth rim (> 50)" % rimmed)
	_expect(unrimmed == 0, "control: rim strength 0 lights %d pixels (0)" % unrimmed)

	# Hairs on cast shadows: a frayed shadow edge is long for its area. A sun whose shadow covers the scene closely,
	# a soft-shadow filter with enough samples and a soft toon edge keep it clean; the defaults (a 100 m shadow,
	# few samples) and a hard edge are the control.
	_set_lines({lines_enabled = false, rim_enabled = false})
	var clean_image := await _render()
	clean_image.save_png("/tmp/client-live/shadow-clean.png")
	var clean := _shadow_raggedness(clean_image)
	_sun.directional_shadow_max_distance = 100.0
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	for node in _main_meshes:
		(node.material_override as ShaderMaterial).set_shader_parameter("shadow_softness", 0.0)
	var frayed_image := await _render()
	frayed_image.save_png("/tmp/client-live/shadow-frayed.png")
	var frayed := _shadow_raggedness(frayed_image)
	_sun.directional_shadow_max_distance = 12.0
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	for node in _main_meshes:
		(node.material_override as ShaderMaterial).set_shader_parameter("shadow_softness", 0.2)
	_expect(frayed > clean * 1.25, "shadows: edge length over the root of area %.1f clean, %.1f with the default shadow and a hard edge (frayed >= 1.25x)" % [clean, frayed])

	var save_to := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--save="):
			save_to = argument.trim_prefix("--save=")
	if not save_to.is_empty():
		_set_lines({})
		(await _render()).save_png(save_to)
		print("  saved ", save_to)
	for error in _logger.errors:
		_problems.append("error: " + error)
	print("toon gate: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
