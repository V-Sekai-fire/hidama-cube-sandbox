# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The toon look on a character: Meta's MHR body (Apache-2.0, fetched by fetch_mhr.sh, never committed) with one
## tapered capsule per skin joint. Needs a real renderer. Run, in godot/:
##   tests/toon/fetch_mhr.sh /tmp/mhr
##   godot --path . --resolution 640x360 --script res://tests/toon/toon_character_gate.gd -- --mhr=/tmp/mhr

const MhrBody := preload("mhr_body.gd")
const SURFACE := preload("res://addons/toon/toon.gdshader")
const BACKGROUND := Color(0.55, 0.65, 0.80)

var _problems := PackedStringArray()
var _checks := 0
var _proxy: ToonSkeletonProxy
var _material: ShaderMaterial


func _initialize() -> void:
	_run.call_deferred()


func _argument(p_prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(p_prefix):
			return argument.trim_prefix(p_prefix)
	return ""


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _render() -> Image:
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


## [regions, length]: how many separate patches of either tone the body breaks into (4-connected, at least 4
## pixels), and the terminator's length in pixels. Blotches from small surface detail add patches, lit holes in
## the shade among them; a clean split keeps both down.
static func _tone_regions(p_image: Image, p_within := Rect2i()) -> Array:
	var image := p_image if p_within.size == Vector2i.ZERO else p_image.get_region(p_within)
	var width := image.get_width()
	var height := image.get_height()
	# Body against background by colour, not luminance: the shade colour is nearly as bright as the sky.
	var tone := PackedByteArray() # 0 background, 1 shade, 2 lit
	tone.resize(width * height)
	var histogram := {}
	for y in height:
		for x in width:
			var color := image.get_pixel(x, y)
			if Vector3(color.r - BACKGROUND.r, color.g - BACKGROUND.g, color.b - BACKGROUND.b).length() > 0.06:
				tone[y * width + x] = 1
				var level := int(round(color.get_luminance() * 255.0))
				histogram[level] = histogram.get(level, 0) + 1
	var levels: Array = histogram.keys()
	levels.sort_custom(func(a: int, b: int) -> bool: return histogram[a] > histogram[b])
	var threshold: float = (levels[0] + levels[1]) / 2.0 / 255.0 if levels.size() > 1 else 0.5
	for y in height:
		for x in width:
			if tone[y * width + x] != 0 and image.get_pixel(x, y).get_luminance() >= threshold:
				tone[y * width + x] = 2
	var length := 0
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var here := tone[y * width + x]
			if here == 0:
				continue
			for next in [y * width + x - 1, y * width + x + 1, (y - 1) * width + x, (y + 1) * width + x]:
				if tone[next] != 0 and tone[next] != here:
					length += 1
					break
	var regions := 0
	var seen := PackedByteArray()
	seen.resize(tone.size())
	for start in tone.size():
		if tone[start] == 0 or seen[start] == 1:
			continue
		var stack := PackedInt32Array([start])
		seen[start] = 1
		var size := 0
		while not stack.is_empty():
			var at := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			size += 1
			var x := at % width
			var y := at / width
			for next in [at - 1 if x > 0 else -1, at + 1 if x < width - 1 else -1, at - width if y > 0 else -1, at + width if y < height - 1 else -1]:
				if next >= 0 and seen[next] == 0 and tone[next] == tone[start]:
					seen[next] = 1
					stack.append(next)
		if size >= 4:
			regions += 1
	return [regions, length]


func _run() -> void:
	var directory := _argument("--mhr=")
	var skeleton := MhrBody.build(directory, 2) if not directory.is_empty() else null
	if skeleton == null:
		_problems.append("no MHR body: run tests/toon/fetch_mhr.sh DIR and pass --mhr=DIR")
		_finish()
		return
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.30, 0.30, 0.36)
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = environment
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	# A low light from the side and a little in front: the terminator runs down the face and torso.
	sun.look_at_from_position(Vector3(3.0, 1.2, 1.2), Vector3(0.0, 1.0, 0.0))
	var camera := Camera3D.new()
	camera.fov = 30.0
	root.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 0.95, 3.6), Vector3(0.0, 0.9, 0.0))
	camera.current = true
	root.add_child(skeleton)
	var body: MeshInstance3D = skeleton.get_node("Body")
	_material = ShaderMaterial.new()
	_material.shader = SURFACE
	_material.set_shader_parameter("base_color", Color(0.98, 0.80, 0.70))
	body.material_override = _material
	_proxy = ToonSkeletonProxy.new()
	_proxy.mesh = body
	body.add_child(_proxy)

	var fitted_error := _proxy.surface_error()
	var owners := {}
	for capsule: Dictionary in _proxy.capsules:
		owners[capsule.owner] = true
	var arrays := body.mesh.surface_get_arrays(0)
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var shuffled := PackedInt32Array()
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for v in bones.size() / 8:
		shuffled.append(bones[random.randi_range(0, bones.size() / 8 - 1) * 8])
	_proxy.fit(shuffled)
	var shuffled_error := _proxy.surface_error()
	_proxy.fit()
	var face_forward: Vector3 = _material.get_shader_parameter("face_forward")
	var face_right: Vector3 = _material.get_shader_parameter("face_right")
	_expect(face_forward.dot(Vector3(0.0, 0.0, 1.0)) > 0.9 and face_right.dot(Vector3(-1.0, 0.0, 0.0)) > 0.9,
			"face frame: the head bone gives the face map forward %s and right %s (the body faces +Z, its right is -X)" % [face_forward, face_right])
	_expect(fitted_error <= shuffled_error * 0.5, "fit: %d capsules sit %.1f mm from the surface on average; fitted to shuffled joints, %.1f mm (fit <= half)" % [owners.size(), fitted_error * 1000.0, shuffled_error * 1000.0])

	# The face, close: where small surface detail (eyes, nose, lips) breaks a toon terminator into blotches.
	camera.look_at_from_position(Vector3(0.0, 1.58, 0.95), Vector3(0.0, 1.58, 0.0))
	_material.set_shader_parameter("capsule_weight", 0.0)
	var raw := await _render()
	var bone_at := func(p_name: String) -> Vector3:
		return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(p_name)).origin
	var eyes: Vector3 = (bone_at.call("l_eye") + bone_at.call("r_eye")) / 2.0
	var corner_a := camera.unproject_position(eyes + Vector3(-0.075, 0.06, 0.0))
	var corner_b := camera.unproject_position(Vector3(eyes.x + 0.075, bone_at.call("c_jaw_null").y, eyes.z))
	var face := Rect2i(Vector2i(corner_a.min(corner_b)), Vector2i((corner_b - corner_a).abs()))
	var raw_tones := _tone_regions(raw, face)
	_material.set_shader_parameter("capsule_weight", 1.0)
	var proxied := await _render()
	var proxied_tones := _tone_regions(proxied, face)
	# The target is a two-tone face: one patch of shade and one of light, nothing breaking either.
	var clean := func(p_regions: int) -> bool: return p_regions <= 2
	_expect(clean.call(proxied_tones[0]), "face (%dx%d px): %d tone patches through the capsules (<= 2), %d on the mesh's own normals; terminator %d px against %d" % [face.size.x, face.size.y, proxied_tones[0], raw_tones[0], proxied_tones[1], raw_tones[1]])
	_proxy.set_process(false)
	_material.set_shader_parameter("proxy_capsule_count", 0)
	var off_tones := _tone_regions(await _render(), face)
	_proxy.set_process(true)
	_proxy.update_pose()
	_expect(not clean.call(off_tones[0]), "control: with no capsules the face breaks into %d tone patches and fails the face check" % off_tones[0])
	camera.look_at_from_position(Vector3(0.0, 0.95, 3.6), Vector3(0.0, 0.9, 0.0))
	_material.set_shader_parameter("capsule_weight", 0.0)
	var body_raw: Array = _tone_regions(await _render())
	_material.set_shader_parameter("capsule_weight", 1.0)
	var body_proxied: Array = _tone_regions(await _render())
	print("  info  whole body: %d tone patches and a %d px terminator through the capsules; %d and %d px on the mesh's own normals" % [body_proxied[0], body_proxied[1], body_raw[0], body_raw[1]])
	var save_to := _argument("--save=")
	if not save_to.is_empty():
		raw.save_png(save_to.get_basename() + "-raw.png")
		proxied.save_png(save_to.get_basename() + "-proxy.png")
		print("  saved ", save_to.get_basename(), "-{raw,proxy}.png")
	_finish()


func _finish() -> void:
	print("toon character gate: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
