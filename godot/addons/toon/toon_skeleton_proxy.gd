# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
class_name ToonSkeletonProxy
extends Node
## Fits one tapered capsule per skin joint of a skinned mesh at rest, then keeps the capsules on the pose every
## frame in the proxy uniforms of every toon material on the mesh. Capsule i belongs to skin bind i, which is
## what the mesh's joint indices name. A joint dominating too few vertices to fit borrows its parent's capsule.

const MAX_CAPSULES := 128
const MINIMUM_VERTICES := 24

@export var mesh: MeshInstance3D

## Per bind: {bone, tail_bone (-1: none), start_radius, end_radius, owner (the bind whose capsule it uses)}.
## The direction the character faces at rest, in skeleton space (glTF and VRM face +Z). The face map's frame is
## the head bone's turn applied to it.
@export var facing_at_rest := Vector3(0.0, 0.0, 1.0)

var capsules: Array[Dictionary] = []
var _head := -1
var _head_forward_local := Vector3.ZERO
var _head_right_local := Vector3.ZERO
var _materials: Array[ShaderMaterial] = []


func _ready() -> void:
	if mesh == null:
		mesh = get_parent() as MeshInstance3D
	_bake_joint_channels()
	_find_materials()
	_find_head()
	fit()


## The toon materials the capsules go to: the override, or each surface's override or own material.
func _find_materials() -> void:
	_materials.clear()
	var candidates: Array[Material] = [mesh.material_override]
	for surface in mesh.mesh.get_surface_count():
		candidates.append(mesh.get_surface_override_material(surface))
		candidates.append(mesh.mesh.surface_get_material(surface))
	for candidate in candidates:
		var material := candidate as ShaderMaterial
		if material != null and not _materials.has(material) and material.shader != null and material.shader.get_shader_uniform_list().any(
				func(p_uniform: Dictionary) -> bool: return p_uniform.name == "proxy_capsule_count"):
			_materials.append(material)


## Copies each vertex's top four skin joints into CUSTOM0 and their renormalised weights into CUSTOM1, where the
## vertex shader can still read them after compute skinning.
func _bake_joint_channels() -> void:
	ToonBake.rebuild(mesh, _bake_surface_joints)


func _bake_surface_joints(p_arrays: Array, p_blends: Array, _surface: int) -> Array:
	var bones: PackedInt32Array = p_arrays[Mesh.ARRAY_BONES] if p_arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	var weights: PackedFloat32Array = p_arrays[Mesh.ARRAY_WEIGHTS] if p_arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	var vertex_count: int = (p_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var per_vertex := bones.size() / vertex_count if vertex_count > 0 else 0
	var joints := PackedFloat32Array()
	var shares := PackedFloat32Array()
	joints.resize(vertex_count * 4)
	shares.resize(vertex_count * 4)
	for v in vertex_count:
		if per_vertex == 0:
			break
		var order: Array[int] = []
		for k in per_vertex:
			order.append(k)
		order.sort_custom(func(a: int, b: int) -> bool: return weights[v * per_vertex + a] > weights[v * per_vertex + b])
		var total := 0.0
		for k in mini(4, per_vertex):
			total += weights[v * per_vertex + order[k]]
		for k in mini(4, per_vertex):
			joints[v * 4 + k] = bones[v * per_vertex + order[k]]
			shares[v * 4 + k] = weights[v * per_vertex + order[k]] / total if total > 0.0 else 0.0
	p_arrays[Mesh.ARRAY_CUSTOM0] = joints
	p_arrays[Mesh.ARRAY_CUSTOM1] = shares
	return [p_arrays, p_blends, (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)]


func _skeleton() -> Skeleton3D:
	return mesh.get_node(mesh.skeleton) as Skeleton3D


## Rest-pose vertices of every surface, in mesh space, with each one's dominant bind.
func _rest_vertices() -> Array:
	var positions := PackedVector3Array()
	var dominant := PackedInt32Array()
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var surface_positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_BONES] == null or surface_positions.is_empty():
			continue
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per_vertex := bones.size() / surface_positions.size()
		for v in surface_positions.size():
			var best := 0
			for k in per_vertex:
				if weights[v * per_vertex + k] > weights[v * per_vertex + best]:
					best = k
			positions.append(surface_positions[v])
			dominant.append(bones[v * per_vertex + best])
	return [positions, dominant]


## Each bind's start and end in mesh space at rest: the joint and its first child joint that is also bound.
func _rest_axes() -> Array:
	var skin := mesh.skin
	var skeleton := _skeleton()
	var starts := PackedVector3Array()
	var tails := PackedInt32Array()
	var bind_of_bone := {}
	for bind in skin.get_bind_count():
		bind_of_bone[_bind_bone(bind)] = bind
	for bind in skin.get_bind_count():
		starts.append(skin.get_bind_pose(bind).affine_inverse().origin)
		var tail := -1
		for child in skeleton.get_bone_children(_bind_bone(bind)):
			if bind_of_bone.has(child):
				tail = bind_of_bone[child]
				break
		tails.append(tail)
	return [starts, tails]


func _bind_bone(p_bind: int) -> int:
	var bone := mesh.skin.get_bind_bone(p_bind)
	return bone if bone >= 0 else _skeleton().find_bone(mesh.skin.get_bind_name(p_bind))


## Fits the radii: per bind, the line r(t) = start + (end - start) t through the dominated vertices' distances to
## the axis, by least squares. p_assignment overrides which bind each vertex belongs to (the shuffled control).
func fit(p_assignment: PackedInt32Array = PackedInt32Array()) -> void:
	var rest := _rest_vertices()
	var positions: PackedVector3Array = rest[0]
	var dominant: PackedInt32Array = p_assignment if not p_assignment.is_empty() else rest[1]
	var axes := _rest_axes()
	var starts: PackedVector3Array = axes[0]
	var tails: PackedInt32Array = axes[1]
	var bind_count := mini(mesh.skin.get_bind_count(), MAX_CAPSULES)
	var members: Array[PackedInt32Array] = []
	members.resize(bind_count)
	for v in positions.size():
		if dominant[v] < bind_count:
			members[dominant[v]].append(v)
	capsules.clear()
	for bind in bind_count:
		var capsule := {bone = _bind_bone(bind), tail_bind = tails[bind], start_radius = 0.0, end_radius = 0.0, owner = bind}
		if tails[bind] < 0 or members[bind].size() < MINIMUM_VERTICES:
			capsule.owner = -1
		else:
			var a := starts[bind]
			var axis := starts[tails[bind]] - a
			var sums := [0.0, 0.0, 0.0, 0.0, 0.0] # n, t, t², d, t·d
			for v in members[bind]:
				var t := clampf((positions[v] - a).dot(axis) / axis.length_squared(), 0.0, 1.0)
				var d := (positions[v] - (a + axis * t)).length()
				sums[0] += 1.0
				sums[1] += t
				sums[2] += t * t
				sums[3] += d
				sums[4] += t * d
			var denominator: float = sums[0] * sums[2] - sums[1] * sums[1]
			var slope: float = 0.0 if absf(denominator) < 1e-12 else (sums[0] * sums[4] - sums[1] * sums[3]) / denominator
			var intercept: float = (sums[3] - slope * sums[1]) / sums[0]
			capsule.start_radius = maxf(intercept, 0.0)
			capsule.end_radius = maxf(intercept + slope, 0.0)
		capsules.append(capsule)
	# A joint without its own capsule uses its nearest fitted ancestor's.
	var skeleton := _skeleton()
	var bind_of_bone := {}
	for bind in bind_count:
		bind_of_bone[capsules[bind].bone] = bind
	for bind in bind_count:
		if capsules[bind].owner >= 0:
			continue
		var bone: int = skeleton.get_bone_parent(capsules[bind].bone)
		while bone >= 0 and not (bind_of_bone.has(bone) and capsules[bind_of_bone[bone]].owner == bind_of_bone[bone]):
			bone = skeleton.get_bone_parent(bone)
		capsules[bind].owner = bind_of_bone[bone] if bone >= 0 else bind
	update_pose()


## Mean distance of each rest vertex to the surface of its dominant bind's capsule: how well the fit holds.
func surface_error() -> float:
	var rest := _rest_vertices()
	var positions: PackedVector3Array = rest[0]
	var dominant: PackedInt32Array = rest[1]
	var starts: PackedVector3Array = _rest_axes()[0]
	var total := 0.0
	for v in positions.size():
		var capsule: Dictionary = capsules[capsules[mini(dominant[v], capsules.size() - 1)].owner]
		var a := starts[capsules.find(capsule)]
		var b := starts[capsule.tail_bind] if capsule.tail_bind >= 0 else a
		var axis := b - a
		var t := 0.0 if axis.length_squared() < 1e-12 else clampf((positions[v] - a).dot(axis) / axis.length_squared(), 0.0, 1.0)
		var radius := lerpf(capsule.start_radius, capsule.end_radius, t)
		total += absf((positions[v] - (a + axis * t)).length() - radius)
	return total / positions.size()


func _process(_delta: float) -> void:
	update_pose()


## The head bone (named head, or ending in _head) and the facing and right directions in its own frame at rest.
func _find_head() -> void:
	var skeleton := _skeleton()
	_head = -1
	for bone in skeleton.get_bone_count():
		var name := skeleton.get_bone_name(bone).to_lower()
		if name == "head" or name.ends_with("_head") or name.ends_with(".head"):
			_head = bone
			break
	if _head < 0:
		return
	var rest := skeleton.get_bone_global_rest(_head).basis.orthonormalized()
	var right := Vector3.UP.cross(facing_at_rest).normalized() * -1.0
	_head_forward_local = rest.inverse() * facing_at_rest.normalized()
	_head_right_local = rest.inverse() * right


## Moves every capsule onto the current pose and uploads them.
func update_pose() -> void:
	if _materials.is_empty() or capsules.is_empty():
		return
	var skeleton := _skeleton()
	var mesh_from_skeleton := mesh.global_transform.affine_inverse() * skeleton.global_transform
	var joint := PackedVector3Array()
	for bind in capsules.size():
		joint.append(mesh_from_skeleton * skeleton.get_bone_global_pose(capsules[bind].bone).origin)
	var starts := PackedVector3Array()
	var ends := PackedVector3Array()
	var radii := PackedVector2Array()
	for bind in capsules.size():
		var capsule: Dictionary = capsules[capsules[bind].owner]
		var owner: int = capsules[bind].owner
		starts.append(joint[owner])
		ends.append(joint[capsule.tail_bind] if capsule.tail_bind >= 0 else joint[owner])
		radii.append(Vector2(capsule.start_radius, capsule.end_radius))
	var face_forward := Vector3.ZERO
	var face_right := Vector3.ZERO
	if _head >= 0:
		var head_basis := (skeleton.global_transform * skeleton.get_bone_global_pose(_head)).basis.orthonormalized()
		face_forward = (head_basis * _head_forward_local).normalized()
		face_right = (head_basis * _head_right_local).normalized()
	for material in _materials:
		if _head >= 0:
			material.set_shader_parameter("face_forward", face_forward)
			material.set_shader_parameter("face_right", face_right)
		material.set_shader_parameter("proxy_start", starts)
		material.set_shader_parameter("proxy_end", ends)
		material.set_shader_parameter("proxy_radii", radii)
		material.set_shader_parameter("proxy_capsule_count", capsules.size())
