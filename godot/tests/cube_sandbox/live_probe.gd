# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Against a live netphysd: does the real scene, connecting as a desktop run does, draw cubes from STATE?
## Run, in godot/: godot --headless --path . --script res://tests/cube_sandbox/live_probe.gd --
##   --gw=https://127.0.0.1:7443/zone --disc=http://127.0.0.1:7444/cert-hash --zone=7777 [--probe-seconds=20]
## Prints LIVE_PROBE_PASS once a cube is drawn, or LIVE_PROBE_FAIL with the last banner at the deadline.
## Run windowed (no --headless) with --save=PATH to also save a frame once the cubes are drawn.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"

var _scene: Node
var _deadline_ms := 0
var _save_path := ""
var _frames_since_drawn := -1


func _initialize() -> void:
	var seconds := 20.0
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--probe-seconds="):
			seconds = argument.trim_prefix("--probe-seconds=").to_float()
		elif argument.begins_with("--save="):
			_save_path = argument.trim_prefix("--save=")
	_deadline_ms = Time.get_ticks_msec() + int(seconds * 1000.0)
	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	var cubes: Dictionary = _scene.cube_nodes()
	if not cubes.is_empty() and not _save_path.is_empty() and _frames_since_drawn < 30:
		# Let the feed settle the poses and the renderer catch up before the frame is kept.
		_frames_since_drawn += 1
		if _frames_since_drawn == 30:
			root.get_texture().get_image().save_png(_save_path)
		return false
	if not cubes.is_empty():
		var first: String = cubes.keys()[0]
		print("LIVE_PROBE_PASS cubes=%d first=%s at %s url=%s" % [cubes.size(), first,
				cubes[first].transform.origin, _scene.configuration.url])
		quit(0)
	elif Time.get_ticks_msec() >= _deadline_ms:
		print("LIVE_PROBE_FAIL cubes=0 status=\"%s\" url=%s" % [_scene.get_node("Interface/Hud").banner_text(),
				_scene.configuration.url])
		quit(1)
	return false
