# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The toon surface on the 24-patch ColorChecker Classic, scored in Oklab. In the lit band a patch must come back
## as its own colour times one exposure k; in the shade band as its colour times the shade colour times k, per
## channel in linear light. k is calibrated on the six neutral patches alone, so a hue or chroma shift anywhere
## shows. Needs a real renderer. Run, in godot/:
##   godot --path . --resolution 960x640 --script res://tests/toon/toon_chart_gate.gd -- [--save=DIR]

const Oklab := preload("oklab.gd")
const Patches := preload("chart_patches.gd")
const SURFACE := preload("res://addons/toon/toon.gdshader")
const SHADE := Color(0.70, 0.62, 0.80)
const NEUTRALS := [18, 19, 20, 21, 22, 23]
const COLUMNS := 6
const SPACING := 1.2

var _problems := PackedStringArray()
var _checks := 0
var _camera: Camera3D
var _sun: DirectionalLight3D


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _render() -> Image:
	for frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _patch_center(p_index: int) -> Vector3:
	var column := p_index % COLUMNS
	var row := p_index / COLUMNS
	return Vector3((column - (COLUMNS - 1) / 2.0) * SPACING, ((4 - 1) / 2.0 - row) * SPACING, 0.0)


## The mean linear colour of the middle of each patch on screen.
func _measure(p_image: Image) -> Array[Vector3]:
	var measured: Array[Vector3] = []
	for i in 24:
		var center := _camera.unproject_position(_patch_center(i))
		var half := (_camera.unproject_position(_patch_center(i) + Vector3(0.25, 0.0, 0.0)) - center).x
		var sum := Vector3.ZERO
		var count := 0
		for y in range(int(center.y - half), int(center.y + half)):
			for x in range(int(center.x - half), int(center.x + half)):
				var c := p_image.get_pixel(x, y)
				sum += Vector3(Oklab.linear_from_srgb(c.r), Oklab.linear_from_srgb(c.g), Oklab.linear_from_srgb(c.b))
				count += 1
		measured.append(sum / count)
	return measured


static func _albedo(p_index: int) -> Vector3:
	var srgb: Vector3 = Patches.SRGB[p_index] / 255.0
	return Vector3(Oklab.linear_from_srgb(srgb.x), Oklab.linear_from_srgb(srgb.y), Oklab.linear_from_srgb(srgb.z))


## Exposure from the neutral patches only: the least-squares k with measured = k * albedo * tint.
static func _exposure(p_measured: Array[Vector3], p_tint: Vector3) -> float:
	var numerator := 0.0
	var denominator := 0.0
	for i: int in NEUTRALS:
		var expected := _albedo(i) * p_tint
		numerator += p_measured[i].dot(expected)
		denominator += expected.dot(expected)
	return numerator / denominator


## [mean, max] ΔE_OK of each measured patch against the patch p_shift places on, times tint and k.
static func _score(p_measured: Array[Vector3], p_tint: Vector3, p_k: float, p_shift: int) -> Array[float]:
	var total := 0.0
	var worst := 0.0
	for i in 24:
		var target := _albedo((i + p_shift) % 24) * p_tint * p_k
		var d := Oklab.difference(Oklab.from_linear(p_measured[i]), Oklab.from_linear(target))
		total += d
		worst = maxf(worst, d)
	return [total / 24.0, worst]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var white := Oklab.from_srgb(Vector3.ONE)
	var red := Oklab.from_srgb(Vector3(1.0, 0.0, 0.0))
	_expect(white.distance_to(Vector3(1.0, 0.0, 0.0)) < 1e-4, "Oklab: sRGB white is (1, 0, 0), got %s" % white)
	_expect(red.distance_to(Vector3(0.627955, 0.224863, 0.125846)) < 1e-4, "Oklab: sRGB red is (0.627955, 0.224863, 0.125846) as published, got %s" % red)
	_expect(red.distance_to(Vector3(0.627955, 0.124863, 0.125846)) > 1e-4, "control: a wrong published value is refused")

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.BLACK
	environment.ambient_light_energy = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = environment
	root.add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 0.8
	root.add_child(_sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 5.0
	_camera.position = Vector3(0.0, 0.0, 10.0)
	root.add_child(_camera)
	_camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for i in 24:
		var material := ShaderMaterial.new()
		material.shader = SURFACE
		material.set_shader_parameter("base_color", Color8(int(Patches.SRGB[i].x), int(Patches.SRGB[i].y), int(Patches.SRGB[i].z)))
		material.set_shader_parameter("shade_color", SHADE)
		var patch := MeshInstance3D.new()
		patch.mesh = quad
		patch.material_override = material
		patch.position = _patch_center(i)
		root.add_child(patch)

	# The sun along the view: half-Lambert 1, the lit band.
	_sun.look_at_from_position(Vector3(0.0, 0.0, 1.0), Vector3.ZERO)
	var lit_image := await _render()
	var lit := _measure(lit_image)
	var lit_k := _exposure(lit, Vector3.ONE)
	var lit_score := _score(lit, Vector3.ONE, lit_k, 0)
	_expect(lit_score[0] <= 1.0 and lit_score[1] <= 2.0, "lit band: patches come back at mean ΔE_OK %.2f, worst %.2f (mean <= 1, worst <= 2; exposure %.3f)" % [lit_score[0], lit_score[1], lit_k])
	var shifted := _score(lit, Vector3.ONE, lit_k, 1)
	_expect(shifted[0] > 5.0, "control: scored against the next patch the lit band misses by mean ΔE_OK %.2f (> 5)" % shifted[0])

	# The sun from behind: half-Lambert 0, the shade band.
	_sun.look_at_from_position(Vector3(0.0, 0.0, -1.0), Vector3.ZERO)
	var shade_image := await _render()
	var shade := _measure(shade_image)
	var tint := Vector3(Oklab.linear_from_srgb(SHADE.r), Oklab.linear_from_srgb(SHADE.g), Oklab.linear_from_srgb(SHADE.b))
	var shade_k := _exposure(shade, tint)
	var shade_score := _score(shade, tint, shade_k, 0)
	_expect(shade_score[0] <= 1.0 and shade_score[1] <= 2.0, "shade band: patches come back as patch x shade colour at mean ΔE_OK %.2f, worst %.2f (exposure %.3f)" % [shade_score[0], shade_score[1], shade_k])
	_expect(absf(shade_k - lit_k) <= 0.02 * lit_k, "shade band: one exposure for both bands, %.3f against %.3f" % [shade_k, lit_k])
	var untinted := _score(shade, Vector3.ONE, _exposure(shade, Vector3.ONE), 0)
	_expect(untinted[0] > 2.0, "control: scored as if there were no shade colour, the shade band misses by mean ΔE_OK %.2f (> 2)" % untinted[0])

	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--save="):
			var directory := argument.trim_prefix("--save=")
			lit_image.save_png(directory.path_join("chart-lit.png"))
			shade_image.save_png(directory.path_join("chart-shade.png"))
	print("toon chart gate: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
