# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
class_name ToonBake
extends RefCounted
## Rebuilds a MeshInstance3D's mesh surface by surface, keeping every surface's material and name, the blend
## shapes, the override materials and the custom channel formats already baked, so bakes can stack.

const CUSTOM_FORMATS := (7 << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (7 << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
		| (7 << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) | (7 << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)


## p_modify(arrays, blend shape arrays, surface) returns [arrays, blend shape arrays, extra format flags].
static func rebuild(p_mesh: MeshInstance3D, p_modify: Callable) -> void:
	var source := p_mesh.mesh
	var array_source := source as ArrayMesh
	var baked := ArrayMesh.new()
	if array_source != null:
		baked.blend_shape_mode = array_source.blend_shape_mode
		for shape in array_source.get_blend_shape_count():
			baked.add_blend_shape(array_source.get_blend_shape_name(shape))
	var overrides: Array[Material] = []
	for surface in source.get_surface_count():
		overrides.append(p_mesh.get_surface_override_material(surface))
		# A primitive mesh (BoxMesh, SphereMesh) has no stored format: nothing custom baked yet.
		var format := array_source.surface_get_format(surface) if array_source != null else 0
		var flags := (format & CUSTOM_FORMATS) | (format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		var result: Array = p_modify.call(source.surface_get_arrays(surface), source.surface_get_blend_shape_arrays(surface), surface)
		baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result[0], result[1], {}, flags | result[2])
		baked.surface_set_material(surface, source.surface_get_material(surface))
		if array_source != null:
			baked.surface_set_name(surface, array_source.surface_get_name(surface))
	p_mesh.mesh = baked
	for surface in overrides.size():
		p_mesh.set_surface_override_material(surface, overrides[surface])


## Every per-vertex array (and each blend shape's) expanded so each triangle corner is its own vertex.
static func unindex(p_arrays: Array, p_blends: Array) -> Array:
	var index: PackedInt32Array = p_arrays[Mesh.ARRAY_INDEX] if p_arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var vertex_count: int = (p_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	if index.is_empty():
		return [p_arrays, p_blends]
	var expanded := p_arrays.duplicate()
	for channel in Mesh.ARRAY_MAX:
		if channel != Mesh.ARRAY_INDEX and p_arrays[channel] != null:
			expanded[channel] = _expand(p_arrays[channel], index, vertex_count)
	expanded[Mesh.ARRAY_INDEX] = null
	var blends := []
	for shape: Array in p_blends:
		var expanded_shape := shape.duplicate()
		for channel in shape.size():
			if shape[channel] != null and channel != Mesh.ARRAY_INDEX:
				expanded_shape[channel] = _expand(shape[channel], index, vertex_count)
		blends.append(expanded_shape)
	return [expanded, blends]


static func _expand(p_values: Variant, p_index: PackedInt32Array, p_vertex_count: int) -> Variant:
	var size: int = p_values.size()
	if size == 0:
		return p_values
	var per := size / p_vertex_count
	var out: Variant = p_values.duplicate()
	out.resize(p_index.size() * per)
	for corner in p_index.size():
		var from := p_index[corner] * per
		for k in per:
			out[corner * per + k] = p_values[from + k]
	return out
