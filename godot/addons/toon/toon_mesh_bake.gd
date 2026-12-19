# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
class_name ToonMeshBake
extends Node
## Bakes what the toon's mesh-side lines need into its parent MeshInstance3D and attaches their passes:
## barycentric corners and marked edges in CUSTOM2 (the surface shader's wireframe and selected edges), smoothed
## normals in CUSTOM3 in tangent space so they follow a skinned pose (the inverted hull), the inverted-hull pass,
## and the hidden-line passes (lines of this mesh where something opaque hides it).

@export var mesh: MeshInstance3D
@export_group("Edges")
## Bake barycentrics so the surface can draw its wireframe or selected edges. Splits every triangle corner into
## its own vertex.
@export var bake_edges := false
## Mark an edge as selected when its two faces turn more than this many degrees (0 marks none by angle).
@export_range(0.0, 180.0) var mark_angle_degrees := 0.0
## Mark an edge as selected when both its ends are painted red in the vertex colours.
@export var mark_painted_edges := false
## Mark open edges (an edge with one face) as selected.
@export var mark_open_edges := true
@export_group("Inverted hull")
@export var hull := false
## Hull line width as an angle, so it holds in each eye of a headset at any distance.
@export_range(0.0, 30.0) var hull_width_arcminutes := 3.0
@export var hull_color := Color(0.10, 0.08, 0.12)
## Expand along normals averaged over the vertices sharing a position, so hard edges do not split the hull.
@export var smoothed_normals := true
@export_group("Hidden lines")
@export var hidden_lines := false
@export_range(0.0, 30.0) var hidden_width_arcminutes := 3.0
@export var hidden_color := Color(0.10, 0.08, 0.12, 0.5)

const HULL := preload("toon_hull.gdshader")
const HIDDEN_MASK := preload("toon_hidden_mask.gdshader")
const HIDDEN_LINES := preload("toon_hidden_lines.gdshader")
const HIDDEN_CLEAR := preload("toon_hidden_clear.gdshader")


func _ready() -> void:
	if mesh == null:
		mesh = get_parent() as MeshInstance3D
	bake()


func bake() -> void:
	if (hull or hidden_lines) and smoothed_normals:
		ToonBake.rebuild(mesh, _bake_smoothed_normals)
	if bake_edges:
		ToonBake.rebuild(mesh, _bake_edges)
	attach_passes()


## Chains the hull and hidden-line passes after each surface's material (replacing any chained before).
func attach_passes() -> void:
	var passes: Array[ShaderMaterial] = []
	if hull:
		var material := ShaderMaterial.new()
		material.shader = HULL
		material.set_shader_parameter("width_arcminutes", hull_width_arcminutes)
		material.set_shader_parameter("line_color", hull_color)
		material.set_shader_parameter("use_smoothed_normals", smoothed_normals)
		passes.append(material)
	if hidden_lines:
		for shader: Shader in [HIDDEN_MASK, HIDDEN_LINES, HIDDEN_CLEAR]:
			var material := ShaderMaterial.new()
			material.shader = shader
			material.set_shader_parameter("width_arcminutes", hidden_width_arcminutes)
			material.set_shader_parameter("line_color", hidden_color)
			material.set_shader_parameter("use_smoothed_normals", smoothed_normals)
			passes.append(material)
	for i in passes.size() - 1:
		passes[i].next_pass = passes[i + 1]
	for i in passes.size():
		passes[i].render_priority = i + 1
	for surface in mesh.mesh.get_surface_count():
		var material := mesh.get_active_material(surface)
		if material != null:
			material.next_pass = passes[0] if not passes.is_empty() else null


static func _position_key(p_position: Vector3) -> Vector3i:
	return Vector3i((p_position * 100000.0).round())


func _bake_smoothed_normals(p_arrays: Array, p_blends: Array, _surface: int) -> Array:
	var positions: PackedVector3Array = p_arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = p_arrays[Mesh.ARRAY_NORMAL]
	var sums := {}
	for v in positions.size():
		var key := _position_key(positions[v])
		sums[key] = sums.get(key, Vector3.ZERO) + normals[v]
	var tangents: PackedFloat32Array = p_arrays[Mesh.ARRAY_TANGENT] if p_arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	if tangents.size() != positions.size() * 4:
		# Any tangent perpendicular to the normal: skinning turns it with the normal, which is all the hull needs.
		tangents.resize(positions.size() * 4)
		for v in positions.size():
			var helper := Vector3.UP if absf(normals[v].y) < 0.9 else Vector3.RIGHT
			var t := helper.cross(normals[v]).normalized()
			tangents[v * 4] = t.x
			tangents[v * 4 + 1] = t.y
			tangents[v * 4 + 2] = t.z
			tangents[v * 4 + 3] = 1.0
		p_arrays[Mesh.ARRAY_TANGENT] = tangents
	var custom := PackedFloat32Array()
	custom.resize(positions.size() * 4)
	for v in positions.size():
		var smooth: Vector3 = (sums[_position_key(positions[v])] as Vector3).normalized()
		var n := normals[v]
		var t := Vector3(tangents[v * 4], tangents[v * 4 + 1], tangents[v * 4 + 2])
		var b := n.cross(t) * tangents[v * 4 + 3]
		custom[v * 4] = smooth.dot(t)
		custom[v * 4 + 1] = smooth.dot(b)
		custom[v * 4 + 2] = smooth.dot(n)
		custom[v * 4 + 3] = 1.0
	p_arrays[Mesh.ARRAY_CUSTOM3] = custom
	return [p_arrays, p_blends, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT]


func _bake_edges(p_arrays: Array, p_blends: Array, _surface: int) -> Array:
	var positions: PackedVector3Array = p_arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = p_arrays[Mesh.ARRAY_INDEX] if p_arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if index.is_empty():
		index.resize(positions.size())
		for i in index.size():
			index[i] = i
	var colors: PackedColorArray = p_arrays[Mesh.ARRAY_COLOR] if p_arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var triangle_count := index.size() / 3
	# Each edge, keyed by its two welded ends, with the normals of the faces that share it.
	var edge_faces := {}
	var face_normals: Array[Vector3] = []
	for f in triangle_count:
		var a := positions[index[f * 3]]
		var face := (positions[index[f * 3 + 2]] - a).cross(positions[index[f * 3 + 1]] - a).normalized()
		face_normals.append(face)
		for k in 3:
			var key := _edge_key(positions[index[f * 3 + (k + 1) % 3]], positions[index[f * 3 + (k + 2) % 3]])
			if not edge_faces.has(key):
				edge_faces[key] = []
			edge_faces[key].append(f)
	var marks := PackedInt32Array()
	marks.resize(triangle_count)
	var limit := cos(deg_to_rad(mark_angle_degrees))
	for f in triangle_count:
		var mask := 0
		for k in 3:
			# Bit k: the edge opposite corner k.
			var i1 := index[f * 3 + (k + 1) % 3]
			var i2 := index[f * 3 + (k + 2) % 3]
			var faces: Array = edge_faces[_edge_key(positions[i1], positions[i2])]
			var marked := mark_open_edges and faces.size() == 1
			if mark_angle_degrees > 0.0:
				for other: int in faces:
					if other != f and face_normals[f].dot(face_normals[other]) < limit:
						marked = true
			if mark_painted_edges and not colors.is_empty() and colors[i1].r > 0.5 and colors[i2].r > 0.5:
				marked = true
			if marked:
				mask |= 1 << k
		marks[f] = mask
	var expanded := ToonBake.unindex(p_arrays, p_blends)
	var arrays: Array = expanded[0]
	var corners := PackedFloat32Array()
	corners.resize(triangle_count * 3 * 4)
	for f in triangle_count:
		for k in 3:
			var at := (f * 3 + k) * 4
			corners[at + k] = 1.0
			corners[at + 3] = float(marks[f])
	arrays[Mesh.ARRAY_CUSTOM2] = corners
	return [arrays, expanded[1], Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT]


static func _edge_key(p_a: Vector3, p_b: Vector3) -> Array:
	var a := _position_key(p_a)
	var b := _position_key(p_b)
	return [a, b] if a < b else [b, a]
