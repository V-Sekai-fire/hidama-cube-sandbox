# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Builds Meta's Momentum Human Rig (MHR, Apache-2.0) as a Godot skinned body straight from its release archives
## rig.npz and lodN.npz: the rest skeleton (joint offsets and pre-rotations, centimetres, Y up), the base shape,
## and eight skin weights per vertex. Converted to metres.

const CENTIMETRES := 0.01


## The arrays of one .npz (a zip of .npy files): name -> {shape: Array[int], data: PackedFloat32Array or Array}.
static func read_npz(p_path: String) -> Dictionary:
	var zip := ZIPReader.new()
	if zip.open(p_path) != OK:
		return {}
	var arrays := {}
	for file in zip.get_files():
		arrays[file.trim_suffix(".npy")] = _read_npy(zip.read_file(file))
	zip.close()
	return arrays


static func _read_npy(p_bytes: PackedByteArray) -> Dictionary:
	var major := p_bytes[6]
	var header_length := p_bytes.decode_u16(8) if major == 1 else p_bytes.decode_u32(8)
	var start := 10 if major == 1 else 12
	var header := p_bytes.slice(start, start + header_length).get_string_from_ascii()
	var descr := header.get_slice("'descr': '", 1).get_slice("'", 0)
	var shape: Array[int] = []
	for part in header.get_slice("'shape': (", 1).get_slice(")", 0).split(",", false):
		shape.append(int(part))
	var count := 1
	for size in shape:
		count *= size
	var body := p_bytes.slice(start + header_length)
	var data: Variant = null
	if descr.begins_with("<U"):
		# Fixed-width UTF-32 strings, zero-padded.
		var characters := int(descr.substr(2))
		var names := PackedStringArray()
		for i in count:
			var text := ""
			for c in characters:
				var code := body.decode_u32((i * characters + c) * 4)
				if code == 0:
					break
				text += char(code)
			names.append(text)
		return {shape = shape, descr = descr, data = names}
	match descr:
		"<f4":
			data = body.slice(0, count * 4).to_float32_array()
		"<i4":
			data = body.slice(0, count * 4).to_int32_array()
		"<i8":
			var values := PackedInt64Array()
			values.resize(count)
			for i in count:
				values[i] = body.decode_s64(i * 8)
			data = values
	return {shape = shape, descr = descr, data = data}


## A Skeleton3D holding a skinned MeshInstance3D child, at rest. p_directory holds rig.npz and lod<p_lod>.npz.
static func build(p_directory: String, p_lod: int) -> Skeleton3D:
	var rig := read_npz(p_directory.path_join("rig.npz"))
	var lod := read_npz(p_directory.path_join("lod%d.npz" % p_lod))
	if rig.is_empty() or lod.is_empty():
		return null
	var parents: PackedInt32Array = rig.joint_parents.data
	var offsets: PackedFloat32Array = rig.joint_offsets.data
	var rotations: PackedFloat32Array = rig.joint_prerotations.data
	var skeleton := Skeleton3D.new()
	skeleton.name = "MHR"
	var names: PackedStringArray = rig.joint_names.data
	for j in parents.size():
		skeleton.add_bone(names[j])
	for j in parents.size():
		if parents[j] >= 0:
			skeleton.set_bone_parent(j, parents[j])
		var rest := Transform3D(Basis(Quaternion(rotations[j * 4], rotations[j * 4 + 1], rotations[j * 4 + 2], rotations[j * 4 + 3]).normalized()),
				Vector3(offsets[j * 3], offsets[j * 3 + 1], offsets[j * 3 + 2]) * CENTIMETRES)
		skeleton.set_bone_rest(j, rest)
		skeleton.set_bone_pose(j, rest)
	var positions_raw: PackedFloat32Array = lod.base_shape.data
	var vertex_count := positions_raw.size() / 3
	var positions := PackedVector3Array()
	positions.resize(vertex_count)
	for v in vertex_count:
		positions[v] = Vector3(positions_raw[v * 3], positions_raw[v * 3 + 1], positions_raw[v * 3 + 2]) * CENTIMETRES
	var faces: PackedInt32Array = lod.faces.data
	# MHR winds front faces counter-clockwise; Godot's front faces are clockwise.
	var indices := PackedInt32Array()
	indices.resize(faces.size())
	for f in faces.size() / 3:
		indices[f * 3] = faces[f * 3]
		indices[f * 3 + 1] = faces[f * 3 + 2]
		indices[f * 3 + 2] = faces[f * 3 + 1]
	var normals := PackedVector3Array()
	normals.resize(vertex_count)
	for f in indices.size() / 3:
		var a := positions[indices[f * 3]]
		var face := (positions[indices[f * 3 + 2]] - a).cross(positions[indices[f * 3 + 1]] - a)
		for k in 3:
			normals[indices[f * 3 + k]] += face
	for v in vertex_count:
		normals[v] = normals[v].normalized()
	var influences: int = lod.skin_indices.shape[1]
	var bones: PackedInt32Array = lod.skin_indices.data
	var weights: PackedFloat32Array = lod.skin_weights.data
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	if influences == 8:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	else:
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	var skin := Skin.new()
	for j in parents.size():
		skin.add_bind(j, skeleton.get_bone_global_rest(j).affine_inverse())
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	body.skin = skin
	skeleton.add_child(body)
	body.skeleton = NodePath("..")
	return skeleton
