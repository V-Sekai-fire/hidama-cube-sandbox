# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
@tool
extends EditorPlugin

const Inspector := preload("inspector_toon.gd")

var _inspector: EditorInspectorPlugin


func _enter_tree() -> void:
	_inspector = Inspector.new()
	add_inspector_plugin(_inspector)


func _exit_tree() -> void:
	remove_inspector_plugin(_inspector)
	_inspector = null
