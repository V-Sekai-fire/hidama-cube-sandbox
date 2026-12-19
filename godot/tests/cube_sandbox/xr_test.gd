# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The cube sandbox in a headset's view: MobileVRInterface (no headset needed, lens distortion off) runs before the
## scene, as OpenXR does under --xr-mode on. The scene must build its XR rig, and both eyes must show the cubes
## and the toon lines. Needs a real renderer. Run, in godot/:
##   godot --path . --resolution 1280x480 --script res://tests/cube_sandbox/xr_test.gd -- [--save=PATH]

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const PACKET_PATH := "res://cube_sandbox/entity_packet.gd"
const FakeTransport := preload("fake_transport.gd")
const ZONE := 7777

var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _initialize() -> void:
	_run.call_deferred()


func _eyes() -> Array[Image]:
	for frame in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var target := RenderingServer.viewport_get_texture(root.get_viewport_rid())
	return [RenderingServer.texture_2d_layer_get(target, 0), RenderingServer.texture_2d_layer_get(target, 1)]


static func _changed(p_a: Image, p_b: Image) -> int:
	var count := 0
	for y in p_a.get_height():
		for x in p_a.get_width():
			if absf(p_a.get_pixel(x, y).get_luminance() - p_b.get_pixel(x, y).get_luminance()) > 0.08:
				count += 1
	return count


func _run() -> void:
	var xr := XRServer.find_interface("Native mobile") as MobileVRInterface
	xr.k1 = 0.0
	xr.k2 = 0.0
	xr.oversample = 1.0
	xr.eye_height = 1.5
	_expect(xr.initialize(), "the MobileVRInterface starts")
	var packet: Script = load(PACKET_PATH)
	var sandbox: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	sandbox.set("autostart", false)
	root.add_child(sandbox)
	var camera: XRCamera3D = sandbox.get("xr_camera")
	_expect(root.use_xr and camera != null and camera.current, "the scene builds its XR rig and looks through the XR camera")
	_expect(camera != null and camera.get_node_or_null("Lines") != null, "the line pass rides on the XR camera")
	var transport := FakeTransport.new()
	sandbox.call("start_with_transport", transport, "https://lab.test/zone", PackedStringArray())
	var empty := await _eyes()
	for gid in range(1, 17):
		transport.pending_datagrams.append(packet.encode({gid = gid, position_micrometres = [(gid % 4 - 1.5) * 300000, 90000, -(gid / 4) * 300000 - 600000],
				velocity_codes = [0, 0, 0], acceleration_codes = [0, 0, 0], hlc = gid, class_owner = 4 << 24, sub_index = ZONE,
				rotation_codes = [0, 0, 0], payload = PackedByteArray()}))
	var cubes := await _eyes()
	_expect((sandbox.call("cube_nodes") as Dictionary).size() == 16, "16 cubes drawn")
	var left := _changed(empty[0], cubes[0])
	var right := _changed(empty[1], cubes[1])
	_expect(left > 500 and right > 500, "both eyes show the cubes: %d pixels in the left, %d in the right" % [left, right])
	var lines: ShaderMaterial = camera.get_node("Lines").material_override
	lines.set_shader_parameter("lines_enabled", false)
	var unlined := await _eyes()
	lines.set_shader_parameter("lines_enabled", true)
	var lined := await _eyes()
	var left_lines := _changed(unlined[0], lined[0])
	var right_lines := _changed(unlined[1], lined[1])
	_expect(left_lines > 100 and right_lines > 100, "both eyes draw the toon lines: %d pixels in the left, %d in the right" % [left_lines, right_lines])
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--save="):
			var both := Image.create(lined[0].get_width() * 2, lined[0].get_height(), false, lined[0].get_format())
			both.blit_rect(lined[0], Rect2i(Vector2i.ZERO, lined[0].get_size()), Vector2i.ZERO)
			both.blit_rect(lined[1], Rect2i(Vector2i.ZERO, lined[1].get_size()), Vector2i(lined[0].get_width(), 0))
			both.save_png(argument.trim_prefix("--save="))
	print("cube sandbox xr: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
