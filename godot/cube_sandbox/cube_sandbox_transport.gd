# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The one place that names the engine's WebTransport class. Every call goes through ClassDB and call(),
## so this script parses on an engine without the class, and the tests swap in a fake with the same methods.

enum Status { DOWN, CONNECTING, UP }

const ENGINE_CLASS := "WebTransportPeer"
## MultiplayerPeer.ConnectionStatus values, which get_connection_status() is expected to return.
const ENGINE_DISCONNECTED := 0
const ENGINE_CONNECTING := 1
const ENGINE_CONNECTED := 2

var _peer: Object


func is_supported() -> bool:
	return ClassDB.class_exists(ENGINE_CLASS) and ClassDB.class_has_method(ENGINE_CLASS, "connect_to_url")


func connect_to_url(p_url: String, p_certificate_hashes: PackedStringArray) -> Error:
	close()
	if not is_supported():
		return ERR_UNAVAILABLE
	_peer = ClassDB.instantiate(ENGINE_CLASS)
	return _peer.call("connect_to_url", p_url, p_certificate_hashes)


func poll() -> void:
	if _peer != null and _peer.has_method("poll"):
		_peer.call("poll")


func get_status() -> Status:
	if _peer == null:
		return Status.DOWN
	match int(_peer.call("get_connection_status")):
		ENGINE_CONNECTING:
			return Status.CONNECTING
		ENGINE_CONNECTED:
			return Status.UP
	return Status.DOWN


func take_datagrams() -> Array[PackedByteArray]:
	var taken: Array[PackedByteArray] = []
	if _peer == null:
		return taken
	while int(_peer.call("get_available_datagram_count")) > 0:
		taken.append(_peer.call("get_datagram"))
	return taken


func send_datagram(p_bytes: PackedByteArray) -> Error:
	if _peer == null:
		return ERR_UNCONFIGURED
	return _peer.call("send_datagram", p_bytes)


func close() -> void:
	if _peer != null and _peer.has_method("close"):
		_peer.call("close")
	_peer = null
