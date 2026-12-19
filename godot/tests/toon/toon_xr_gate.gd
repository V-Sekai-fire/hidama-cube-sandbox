# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The toon look in stereo: Godot's MobileVRInterface (no headset needed, lens distortion off) renders both eyes
## through multiview, the way a headset does. The line pass, the depth rim and the inverted hull must show in each
## eye, about equally, and the line pass must go when switched off. Needs a real renderer. Run, in godot/:
##   godot --path . --resolution 1280x480 --script res://tests/toon/toon_xr_gate.gd -- [--save=PATH]

const SURFACE := preload("res://addons/toon/toon.gdshader")
const LINES := preload("res://addons/toon/toon_lines.gdshader")

var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _initialize() -> void:
	_run.call_deferred()


## Both eyes side by side: the XR render target is a two-layer texture, one layer per eye.
func _render() -> Image:
	for frame in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var target := RenderingServer.viewport_get_texture(root.get_viewport_rid())
	var left := RenderingServer.texture_2d_layer_get(target, 0)
	var right := RenderingServer.texture_2d_layer_get(target, 1)
	var both := Image.create(left.get_width() * 2, left.get_height(), false, left.get_format())
	both.blit_rect(left, Rect2i(Vector2i.ZERO, left.get_size()), Vector2i.ZERO)
	both.blit_rect(right, Rect2i(Vector2i.ZERO, right.get_size()), Vector2i(left.get_width(), 0))
	return both


## Pixels whose luminance p_after changed from p_before, in the left and the right eye.
static func _touched_halves(p_before: Image, p_after: Image) -> Vector2i:
	var counts := Vector2i.ZERO
	var half := p_before.get_width() / 2
	for y in p_before.get_height():
		for x in p_before.get_width():
			if absf(p_before.get_pixel(x, y).get_luminance() - p_after.get_pixel(x, y).get_luminance()) > 0.08:
				if x < half:
					counts.x += 1
				else:
					counts.y += 1
	return counts


func _run() -> void:
	var xr := XRServer.find_interface("Native mobile") as MobileVRInterface
	if xr == null:
		_expect(false, "the MobileVRInterface is in this engine build")
		_finish()
		return
	xr.k1 = 0.0
	xr.k2 = 0.0
	xr.oversample = 1.0
	xr.eye_height = 0.0
	_expect(xr.initialize(), "the MobileVRInterface starts")
	root.use_xr = true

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
	root.add_child(sun)
	sun.look_at_from_position(Vector3(2.0, 3.0, 2.0), Vector3.ZERO)
	var origin := XROrigin3D.new()
	origin.position = Vector3(0.0, 0.0, 3.0)
	root.add_child(origin)
	var camera := XRCamera3D.new()
	origin.add_child(camera)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.flip_faces = true
	var lines := ShaderMaterial.new()
	lines.shader = LINES
	lines.set_shader_parameter("line_width_arcminutes", 30.0)
	lines.set_shader_parameter("rim_enabled", false)
	lines.set_shader_parameter("lines_enabled", false)
	var screen_pass := MeshInstance3D.new()
	screen_pass.mesh = quad
	screen_pass.material_override = lines
	screen_pass.extra_cull_margin = 16384.0
	camera.add_child(screen_pass)
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("base_color", Color(0.8, 0.7, 0.6))
	var cube := MeshInstance3D.new()
	cube.mesh = BoxMesh.new()
	cube.material_override = material
	cube.rotation_degrees = Vector3(20.0, 30.0, 0.0)
	cube.position = Vector3(-0.5, 0.0, 0.0)
	root.add_child(cube)
	var sphere := MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	sphere.material_override = material.duplicate()
	sphere.position = Vector3(0.7, 0.0, -0.5)
	root.add_child(sphere)

	var bare := await _render()
	_expect(bare.get_width() >= 2 * 300, "the stereo frame is two eyes, %dx%d" % [bare.get_width(), bare.get_height()])
	lines.set_shader_parameter("lines_enabled", true)
	var inked := _touched_halves(bare, await _render())
	_expect(inked.x > 200 and inked.y > 200, "lines: %d pixels inked in the left eye, %d in the right" % [inked.x, inked.y])
	_expect(absf(inked.x - inked.y) <= 0.35 * maxf(inked.x, inked.y), "lines: the eyes agree within 35%% (%d against %d)" % [inked.x, inked.y])
	lines.set_shader_parameter("lines_enabled", false)
	lines.set_shader_parameter("rim_enabled", true)
	lines.set_shader_parameter("rim_strength", 1.0)
	var rimmed := _touched_halves(bare, await _render())
	_expect(rimmed.x > 50 and rimmed.y > 50, "rim: %d pixels lit in the left eye, %d in the right" % [rimmed.x, rimmed.y])
	lines.set_shader_parameter("rim_enabled", false)
	var hull := ToonMeshBake.new()
	hull.hull = true
	hull.hull_width_arcminutes = 30.0
	cube.add_child(hull)
	var hulled := _touched_halves(bare, await _render())
	_expect(hulled.x > 100 and hulled.y > 100, "hull: %d pixels in the left eye, %d in the right" % [hulled.x, hulled.y])
	hull.hull = false
	hull.attach_passes()
	var off := _touched_halves(bare, await _render())
	_expect(off == Vector2i.ZERO, "control: with the lines, the rim and the hull off, %s pixels change" % off)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--save="):
			lines.set_shader_parameter("lines_enabled", true)
			lines.set_shader_parameter("rim_enabled", true)
			hull.hull = true
			hull.attach_passes()
			(await _render()).save_png(argument.trim_prefix("--save="))
	_finish()


func _finish() -> void:
	print("toon xr gate: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
