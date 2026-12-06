# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The cube sandbox: hidama's two-browser cube demo as a Godot client. Reads the server from the page
## address, pins the server's certificate from discovery, opens a WebTransport session, and draws every
## cube of the STATE feed at its authoritative pose. Grab and drag are not here yet.

const EntityPacket := preload("entity_packet.gd")
const Config := preload("cube_sandbox_config.gd")
const Transport := preload("cube_sandbox_transport.gd")
const CubeFeed := preload("cube_feed.gd")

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
var feed := CubeFeed.new()
var _phase := Phase.IDLE
var _retry_seconds := 0.0
var _cubes := {}
var _cube_mesh := BoxMesh.new()

@onready var _cube_parent: Node3D = $Cubes
@onready var _status: Label = $Interface/Status
@onready var _discovery: HTTPRequest = $Discovery


func _ready() -> void:
	_cube_mesh.size = Vector3.ONE * CUBE_SIZE_METRES
	$Camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	$Sun.look_at_from_position(Vector3.ZERO, SUN_DIRECTION)
	_discovery.timeout = DISCOVERY_TIMEOUT_SECONDS
	_discovery.request_completed.connect(_on_discovery_completed)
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
		if _discovery.request(configuration.discovery_url) != OK:
			_open_session(PackedStringArray())


func _on_discovery_completed(p_result: int, p_code: int, _headers: PackedStringArray, p_body: PackedByteArray) -> void:
	var hashes := PackedStringArray()
	if p_result == HTTPRequest.RESULT_SUCCESS and p_code == 200:
		hashes = Config.certificate_hashes_from_discovery(p_body.get_string_from_utf8())
	# Discovery unreachable: connect unpinned and let the handshake decide, as the page does.
	_open_session(hashes)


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
		Phase.CONNECTING, Phase.UP:
			_poll_session()
		Phase.WAITING:
			_retry_seconds -= p_delta
			if _retry_seconds <= 0.0:
				if autostart:
					_begin_attempt()
				else:
					_open_session(PackedStringArray())
	_draw_cubes()


func _poll_session() -> void:
	transport.poll()
	match transport.get_status():
		Transport.Status.UP:
			if _phase != Phase.UP:
				_phase = Phase.UP
				feed.forget_ticks()
				_show("")
			for datagram in transport.take_datagrams():
				feed.receive_datagram(datagram)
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
		node.transform = Transform3D(EntityPacket.rotation_basis(cube.rotation_codes),
				EntityPacket.position_metres(cube.position_micrometres))


func _new_cube(p_cube: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Cube_%d_%d" % [p_cube.zone, p_cube.gid]
	node.mesh = _cube_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(float((p_cube.gid - 1) % CUBE_HUES) / CUBE_HUES, 0.6, 0.9)
	node.material_override = material
	_cube_parent.add_child(node)
	return node
