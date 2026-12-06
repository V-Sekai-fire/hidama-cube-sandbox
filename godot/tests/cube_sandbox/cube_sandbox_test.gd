# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Run, in godot/: godot --headless --path . --script res://tests/cube_sandbox/cube_sandbox_test.gd -- --golden=DIR
## DIR holds packet_golden_full.csv, prop_payload_golden.csv and heartbeat_golden.csv from
## V-Sekai-fire/contract-entity-packet; the workflow fetches them at a pinned commit.

const PACKET_PATH := "res://cube_sandbox/entity_packet.gd"
const CONFIG_PATH := "res://cube_sandbox/cube_sandbox_config.gd"
const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const FakeTransport := preload("fake_transport.gd")
const CUBE_COUNT := 16
const ZONE := 7777
const FRAMES_MAX := 120

var _problems := PackedStringArray()
var _checks := 0
var _logger := ScriptErrorLogger.new()


## A script error inside the scene fails the run even when the cubes still come out right.
class ScriptErrorLogger extends Logger:
	var errors := PackedStringArray()
	var _mutex := Mutex.new()

	func _log_error(_function: String, p_file: String, p_line: int, p_code: String, p_rationale: String,
			_editor_notify: bool, p_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if p_error_type != ERROR_TYPE_SCRIPT:
			return
		_mutex.lock()
		errors.append("script error %s %s (%s:%d)" % [p_code, p_rationale, p_file, p_line])
		_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize() -> void:
	var golden := _argument("--golden=", "")
	if golden.is_empty():
		_finish("--golden=DIR is required")
		return
	# load(), not preload(): a missing script must fail this run by name, not at parse time.
	var packet: Script = _load(PACKET_PATH)
	var config: Script = _load(CONFIG_PATH)
	var scene: PackedScene = _load(SCENE_PATH)
	if packet == null or config == null or scene == null:
		_finish("")
		return
	_check_packet_golden(packet, golden.path_join("packet_golden_full.csv"))
	_check_prop_payload_golden(packet, golden.path_join("prop_payload_golden.csv"))
	_check_heartbeat_golden(packet, golden.path_join("heartbeat_golden.csv"))
	_check_frame(packet)
	_check_config(config)
	_check_project()
	await _check_scene_draws_cubes(packet, scene)
	_finish("")


func _load(p_path: String) -> Resource:
	if not ResourceLoader.exists(p_path):
		_problems.append("%s is missing" % p_path)
		return null
	return load(p_path)


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)


func _rows(p_path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var file := FileAccess.open(p_path, FileAccess.READ)
	if file == null:
		_problems.append("cannot read %s" % p_path)
		return rows
	var header := file.get_csv_line()
	while not file.eof_reached():
		var cells := file.get_csv_line()
		if cells.size() != header.size():
			continue
		var row := {}
		for index in header.size():
			row[header[index]] = cells[index]
		rows.append(row)
	if rows.is_empty():
		_problems.append("%s has no rows" % p_path)
	return rows


func _check_packet_golden(p_packet: Script, p_path: String) -> void:
	for row in _rows(p_path):
		var bytes: PackedByteArray = row.hex.hex_decode()
		var decoded: Dictionary = p_packet.decode(bytes)
		var label: String = "packet gid %s" % row.gid
		_expect(decoded.gid == int(row.gid), label + ": gid")
		var axes := ["pumx", "pumy", "pumz"]
		for axis in 3:
			_expect(decoded.position_micrometres[axis] == int(row[axes[axis]]), label + ": position " + axes[axis])
		var velocity := ["velx", "vely", "velz"]
		var acceleration := ["accx", "accy", "accz"]
		for axis in 3:
			_expect(decoded.velocity_codes[axis] == int(row[velocity[axis]]), label + ": " + velocity[axis])
			_expect(decoded.acceleration_codes[axis] == int(row[acceleration[axis]]), label + ": " + acceleration[axis])
		_expect(p_packet.unsigned_decimal(decoded.hlc) == row.hlc, label + ": hlc")
		_expect(decoded.class_owner == int(row.class_owner), label + ": class_owner")
		_expect(decoded.sub_index == int(row.sub_index), label + ": sub_index")
		var rotation := ["swing_x", "swing_z", "twist"]
		for axis in 3:
			_expect(decoded.rotation_codes[axis] == int(row[rotation[axis]]), label + ": " + rotation[axis])
		_expect((decoded.payload as PackedByteArray).hex_encode() == row.payload, label + ": payload")
		_expect(p_packet.encode(decoded) == bytes, label + ": encode(decode(hex)) is not hex")
		var metres: Vector3 = p_packet.position_metres(decoded.position_micrometres)
		_expect(is_equal_approx(metres.x, int(row.pumx) / 1000000.0), label + ": metres x")


func _check_prop_payload_golden(p_packet: Script, p_path: String) -> void:
	for row in _rows(p_path):
		var prop: Dictionary = p_packet.decode_prop_payload(row.hex.hex_decode())
		var label: String = "prop payload tick %s" % row.tick
		_expect(not prop.is_empty(), label + ": not read as a prop")
		if prop.is_empty():
			continue
		var columns := ["ang_vel_x", "ang_vel_y", "ang_vel_z"]
		for axis in 3:
			_expect(prop.angular_velocity_codes[axis] == int(row[columns[axis]]), label + ": " + columns[axis])
		_expect(p_packet.unsigned_decimal(prop.tick) == row.tick, label + ": tick")
		var heartbeat: Dictionary = p_packet.decode_island_heartbeat(row.hex.hex_decode())
		_expect(heartbeat.is_empty(), label + ": a prop read as a heartbeat")


func _check_heartbeat_golden(p_packet: Script, p_path: String) -> void:
	for row in _rows(p_path):
		var bytes: PackedByteArray = row.hex.hex_decode()
		var heartbeat: Dictionary = p_packet.decode_island_heartbeat(bytes)
		var label: String = "heartbeat zone %s" % row.zone
		_expect(not heartbeat.is_empty(), label + ": not read as a heartbeat")
		if heartbeat.is_empty():
			continue
		_expect(heartbeat.zone == int(row.zone), label + ": zone")
		for field in ["owner", "epoch", "tick", "durable_tick"]:
			_expect(p_packet.unsigned_decimal(heartbeat[field]) == row[field], label + ": " + field)
		_expect(p_packet.decode_prop_payload(bytes).is_empty(), label + ": a heartbeat read as a prop")


# The frame is Godot's own: no handedness flip, so a quarter twist turns +X to -Z.
func _check_frame(p_packet: Script) -> void:
	_expect(p_packet.rotation_basis([0, 0, 0]).is_equal_approx(Basis.IDENTITY), "rotation: zero codes are not identity")
	var quarter_twist: Basis = p_packet.rotation_basis([0, 0, 16384])
	_expect(quarter_twist.x.is_equal_approx(Vector3(0, 0, -1)), "rotation: a quarter twist does not turn +X to -Z")
	var position: Vector3 = p_packet.position_metres([1000000, -2500000, -3000000])
	_expect(position.is_equal_approx(Vector3(1, -2.5, -3)), "position: micrometres to metres flips or scales")


func _check_config(p_config: Script) -> void:
	var given: Dictionary = p_config.from_query("?gw=https%3A%2F%2Flab.test%3A4433%2Fzone&disc=https://lab.test:8443/cert-hash&zone=12", "")
	_expect(given.url == "https://lab.test:4433/zone", "config: ?gw= not read")
	_expect(given.discovery_url == "https://lab.test:8443/cert-hash", "config: ?disc= not read")
	_expect(given.zone == 12, "config: ?zone= not read")
	var injected: Dictionary = p_config.from_query("", "host.test")
	_expect(injected.url == "https://host.test/zone", "config: injected host has no /zone url")
	_expect(injected.discovery_url == "https://host.test/cert-hash", "config: injected host has no /cert-hash url")
	_expect(injected.zone == ZONE, "config: default zone")
	var nothing: Dictionary = p_config.from_query("", "")
	_expect(nothing.url.is_empty() and nothing.discovery_url.is_empty(), "config: a server with no host and no query")
	var hashes: PackedStringArray = p_config.certificate_hashes_from_discovery(
			'{"serverCertificateHashes":[{"algorithm":"sha-256","value":"q83vEjRWeJA"},{"algorithm":"sha-256"}]}')
	_expect(hashes == PackedStringArray(["q83vEjRWeJA"]), "config: discovery hashes %s" % hashes)
	_expect(p_config.certificate_hashes_from_discovery("not json").is_empty(), "config: bad discovery json")
	# A desktop build has no page: the publish writes the host into this project setting at export.
	ProjectSettings.set_setting("hidama/server_host", "desk.test")
	var desktop: Dictionary = p_config.from_page()
	_expect(desktop.url == "https://desk.test/zone", "config: desktop host setting not read, url %s" % desktop.url)
	_expect(desktop.discovery_url == "https://desk.test/cert-hash", "config: desktop host has no /cert-hash url")
	ProjectSettings.set_setting("hidama/server_host", "")
	_expect(p_config.from_page().url.is_empty(), "config: a desktop build with no host setting has a server")


# The project opens the cube sandbox, with no autoload of another client.
func _check_project() -> void:
	var project := ConfigFile.new()
	_expect(project.load("res://project.godot") == OK, "project.godot does not load")
	_expect(project.get_value("application", "run/main_scene", "") == SCENE_PATH, "the main scene is not the cube sandbox")
	_expect(not project.has_section("autoload"), "project.godot has autoloads")


func _state_frame(p_packet: Script, p_gid: int) -> PackedByteArray:
	return p_packet.encode({
		gid = p_gid,
		position_micrometres = [p_gid * 100000, 90000, -p_gid * 50000],
		velocity_codes = [0, 0, 0],
		acceleration_codes = [0, 0, 0],
		hlc = p_gid,
		class_owner = 4 << 24,
		sub_index = ZONE,
		rotation_codes = [0, 0, 0],
		payload = PackedByteArray(),
	})


func _check_scene_draws_cubes(p_packet: Script, p_scene: PackedScene) -> void:
	OS.add_logger(_logger)
	var sandbox := p_scene.instantiate()
	sandbox.set("autostart", false)
	var transport := FakeTransport.new()
	root.add_child(sandbox)
	sandbox.call("start_with_transport", transport, "https://lab.test/zone", PackedStringArray())
	for gid in range(1, CUBE_COUNT + 1):
		transport.pending_datagrams.append(_state_frame(p_packet, gid))
	# Noise the router must drop: gid 0, a reply-sized datagram, an odd size, an unlisted class.
	var no_cube := _state_frame(p_packet, 0)
	transport.pending_datagrams.append(no_cube)
	transport.pending_datagrams.append(PackedByteArray([0, 0, 0, 0, 1]))
	transport.pending_datagrams.append(PackedByteArray([1, 2, 3]))
	var unlisted := _state_frame(p_packet, 99)
	unlisted.encode_u32(48, 9 << 24)
	transport.pending_datagrams.append(unlisted)
	for _frame in FRAMES_MAX:
		await process_frame
		if transport.pending_datagrams.is_empty():
			break
	await process_frame
	var cubes: Dictionary = sandbox.call("cube_nodes")
	_expect(cubes.size() == CUBE_COUNT, "scene: %d cubes drawn, wanted %d" % [cubes.size(), CUBE_COUNT])
	var third: Node3D = cubes.get("%d:3" % ZONE)
	_expect(third != null and third.position.is_equal_approx(Vector3(0.3, 0.09, -0.15)), "scene: cube 3 is not at its pose")
	sandbox.queue_free()
	OS.remove_logger(_logger)
	_problems.append_array(_logger.errors)


func _argument(p_prefix: String, p_default: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(p_prefix):
			return argument.trim_prefix(p_prefix)
	return p_default


func _finish(p_usage: String) -> void:
	if not p_usage.is_empty():
		_problems.append(p_usage)
	for problem in _problems:
		push_error(problem)
	print("cube sandbox: %d checks, %d problems" % [_checks, _problems.size()])
	quit(0 if _problems.is_empty() else 1)
