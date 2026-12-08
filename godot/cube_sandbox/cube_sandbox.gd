# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The cube sandbox: hidama's two-browser cube demo as a Godot client. Reads the server from the page
## address, pins the server's certificate from discovery, opens a WebTransport session, and draws every
## cube of the STATE feed at its authoritative pose. A left-button drag holds a cube (cube_hold.gd).

const EntityPacket := preload("entity_packet.gd")
const Config := preload("cube_sandbox_config.gd")
const Transport := preload("cube_sandbox_transport.gd")
const CubeFeed := preload("cube_feed.gd")
const CubeHold := preload("cube_hold.gd")
const Discovery := preload("cube_sandbox_discovery.gd")

const CUBE_SIZE_METRES := 0.18
const RECONNECT_INTERVAL_SECONDS := 0.5
## A hung discovery endpoint must not hold the connect on "connecting" for ever.
const DISCOVERY_TIMEOUT_SECONDS := 2.5
const CUBE_HUES := 12
## The page's opening view and light, in the canonical frame (the page's Babylon values with Z negated).
const CAMERA_POSITION := Vector3(1.03, 3.01, 3.84)
const CAMERA_TARGET := Vector3(0, 0.9, 0)
const SUN_DIRECTION := Vector3(-0.5, -1.0, 0.4)

enum Phase { IDLE, DISCOVERING, CONNECTING, UP, WAITING }

## False in tests, which hand over their own transport with start_with_transport().
@export var autostart := true

var configuration := {}
var transport: Object
## The certificate-hash fetch over HTTP/3; tests swap in a fake with the same methods.
var discovery: Object = Discovery.new()
var _discovery_seconds := 0.0
var feed := CubeFeed.new()
var _phase := Phase.IDLE
## This client's 24-bit player id, the owner of its pushes.
var player := randi() & 0xffffff
## The cube the pointer holds, or null.
var held: RefCounted
var _push_tick := -1
var _hand_at_last_push := Vector3.ZERO
## Holds let go whose RELEASE is not yet answered: gid -> [zone, retries left, seconds to the next].
var _releasing := {}
var _retry_seconds := 0.0
var _cubes := {}
var _cube_mesh := BoxMesh.new()

@onready var _cube_parent: Node3D = $Cubes
@onready var _status: Label = $Interface/Status


func _ready() -> void:
	_cube_mesh.size = Vector3.ONE * CUBE_SIZE_METRES
	$Camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	$Sun.look_at_from_position(Vector3.ZERO, SUN_DIRECTION)
	if not autostart:
		return
	configuration = Config.from_page()
	transport = Transport.new()
	if configuration.url.is_empty():
		_show(Config.SERVER_MISSING_MESSAGE)
		return
	if not transport.is_supported():
		_show("This build has no WebTransport.")
		return
	_begin_attempt()


## Starts on a given transport, skipping discovery.
func start_with_transport(p_transport: Object, p_url: String, p_certificate_hashes: PackedStringArray) -> void:
	if not is_node_ready():
		await ready
	transport = p_transport
	configuration = Config.from_query("", "")
	configuration.url = p_url
	_open_session(p_certificate_hashes)


## "zone:gid" -> the cube's node.
func cube_nodes() -> Dictionary:
	return _cubes


func _show(p_text: String) -> void:
	_status.text = p_text
	if not p_text.is_empty():
		print("cube sandbox: ", p_text)


# A manual ?cert= pin wins; otherwise the leaf hash is fetched every attempt, since a redeploy rotates it.
func _begin_attempt() -> void:
	if not configuration.certificate_hash.is_empty():
		_open_session(PackedStringArray([configuration.certificate_hash]))
	elif configuration.discovery_url.is_empty():
		_open_session(PackedStringArray())
	else:
		_phase = Phase.DISCOVERING
		_show("Asking discovery for the certificate…")
		_discovery_seconds = DISCOVERY_TIMEOUT_SECONDS
		if discovery.start(configuration.discovery_url) != OK:
			_finish_discovery()


## The discovery fetch is done, failed or out of time: connect, pinned to the hashes it gave, if any.
func _finish_discovery() -> void:
	var hashes := PackedStringArray()
	if discovery.state == Discovery.State.DONE and discovery.response_code == 200:
		hashes = Config.certificate_hashes_from_discovery(discovery.body.get_string_from_utf8())
	discovery.close()
	# Discovery unreachable: connect unpinned and let the handshake decide, as the page does.
	_open_session(hashes)


func _poll_discovery(p_delta: float) -> void:
	_discovery_seconds -= p_delta
	if discovery.poll() or _discovery_seconds <= 0.0:
		_finish_discovery()


func _open_session(p_certificate_hashes: PackedStringArray) -> void:
	_phase = Phase.CONNECTING
	_show("Connecting…")
	if transport.connect_to_url(configuration.url, p_certificate_hashes) != OK:
		_wait_and_retry()


func _wait_and_retry() -> void:
	transport.close()
	_phase = Phase.WAITING
	_retry_seconds = RECONNECT_INTERVAL_SECONDS * (1.0 + randf() * 0.25)
	_show("Reconnecting…")


func _process(p_delta: float) -> void:
	match _phase:
		Phase.DISCOVERING:
			_poll_discovery(p_delta)
		Phase.CONNECTING, Phase.UP:
			_poll_session()
		Phase.WAITING:
			_retry_seconds -= p_delta
			if _retry_seconds <= 0.0:
				if autostart:
					_begin_attempt()
				else:
					_open_session(PackedStringArray())
	_retry_releases(p_delta)
	_draw_cubes()


func _unhandled_input(p_event: InputEvent) -> void:
	var button := p_event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_grab_at(button.position)
		else:
			_release()
	elif p_event is InputEventMouseMotion and held != null:
		var camera: Camera3D = $Camera
		var motion := p_event as InputEventMouseMotion
		held.hand = held.hand_for(camera.project_ray_origin(motion.position), camera.project_ray_normal(motion.position))


## Grabs the nearest cube under the screen point: GRAB goes out, the hand starts at the cube.
func _grab_at(p_screen: Vector2) -> void:
	if _phase != Phase.UP or held != null:
		return
	var camera: Camera3D = $Camera
	var origin := camera.project_ray_origin(p_screen)
	var direction := camera.project_ray_normal(p_screen)
	var best_key := ""
	var best_distance := INF
	for cube_key: String in _cubes:
		var node: Node3D = _cubes[cube_key]
		var local := node.global_transform.affine_inverse()
		var box := AABB(Vector3.ONE * -CUBE_SIZE_METRES / 2.0, Vector3.ONE * CUBE_SIZE_METRES)
		var hit: Variant = box.intersects_ray(local * origin, local.basis * direction)
		if hit != null:
			var distance := origin.distance_to(node.global_transform * (hit as Vector3))
			if distance < best_distance:
				best_distance = distance
				best_key = cube_key
	if best_key.is_empty():
		return
	var cube: Dictionary = feed.cubes[best_key]
	var node: Node3D = _cubes[best_key]
	held = CubeHold.new().setup(cube.zone, cube.gid, node.global_position, origin + direction * best_distance,
			-camera.global_basis.z, cube.rotation_codes)
	_releasing.erase(cube.gid)
	_hand_at_last_push = held.hand
	_push_tick = -1
	transport.send_datagram(CubeHold.request(CubeHold.OP_GRAB, held.zone, held.gid, player))


## Lets go: the last pose and throw velocity, then RELEASE, sent again until the authority answers.
func _release() -> void:
	if held == null:
		return
	if held.committed and _phase == Phase.UP:
		transport.send_datagram(held.push(player, _tick_now() + 1))
	transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, held.zone, held.gid, player))
	_releasing[held.gid] = [held.zone, CubeHold.RELEASE_RETRIES, CubeHold.RELEASE_RETRY_SECONDS]
	held = null


func _receive_reply(p_reply: Dictionary) -> void:
	if p_reply.is_empty():
		return
	if held != null and p_reply.gid == held.gid and _releasing.get(p_reply.gid) == null:
		if p_reply.outcome == CubeHold.OUTCOME_COMMITTED:
			held.committed = true
		else:
			held = null # the authority did not give us the cube: back to the feed
	elif _releasing.has(p_reply.gid):
		_releasing.erase(p_reply.gid)


func _retry_releases(p_delta: float) -> void:
	for gid: int in _releasing.keys():
		var entry: Array = _releasing[gid]
		entry[2] -= p_delta
		if entry[2] > 0.0:
			continue
		if entry[1] <= 0 or _phase != Phase.UP:
			_releasing.erase(gid)
			continue
		entry[1] -= 1
		entry[2] = CubeHold.RELEASE_RETRY_SECONDS
		transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, entry[0], gid, player))


static func _tick_now() -> int:
	return Time.get_ticks_msec() * CubeHold.TICK_HZ / 1000


## One push a tick while the authority holds the cube for us, with the hand's velocity over that tick.
func _push_held() -> void:
	if held == null or not held.committed:
		return
	var tick := _tick_now()
	if tick == _push_tick:
		return
	var ticks := 1 if _push_tick < 0 else tick - _push_tick
	held.velocity = (held.hand - _hand_at_last_push) * CubeHold.TICK_HZ / ticks
	_hand_at_last_push = held.hand
	_push_tick = tick
	transport.send_datagram(held.push(player, tick + 1))


func _poll_session() -> void:
	transport.poll()
	match transport.get_status():
		Transport.Status.UP:
			if _phase != Phase.UP:
				_phase = Phase.UP
				feed.forget_ticks()
				_show("")
			for datagram in transport.take_datagrams():
				if datagram.size() == EntityPacket.REPLY_SIZE:
					_receive_reply(CubeHold.reply(datagram))
				else:
					feed.receive_datagram(datagram)
			_push_held()
		Transport.Status.CONNECTING:
			pass
		_:
			_wait_and_retry()


func _draw_cubes() -> void:
	for cube_key: String in feed.cubes:
		var cube: Dictionary = feed.cubes[cube_key]
		var node: MeshInstance3D = _cubes.get(cube_key)
		if node == null:
			node = _new_cube(cube)
			_cubes[cube_key] = node
		var position := EntityPacket.position_metres(cube.position_micrometres)
		if held != null and held.gid == cube.gid and held.zone == cube.zone:
			position = held.hand
		node.transform = Transform3D(EntityPacket.rotation_basis(cube.rotation_codes), position)


func _new_cube(p_cube: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Cube_%d_%d" % [p_cube.zone, p_cube.gid]
	node.mesh = _cube_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(float((p_cube.gid - 1) % CUBE_HUES) / CUBE_HUES, 0.6, 0.9)
	node.material_override = material
	_cube_parent.add_child(node)
	return node
