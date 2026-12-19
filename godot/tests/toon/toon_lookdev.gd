# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Look development on the judging characters, Marocchino and Mille "Mire" Feuille by cafemohka (Apache-2.0,
## fetched by fetch_characters.sh, never committed): one outfit each in the toon look with lines, on contact sheets
## of views from Pixal3D's sphere_hammersley_sequence (TRELLIS, offset 0), each panned and dollied until the
## subject fills about 94% of its tile: a row with the meshes' own normals over a row through the per-joint tapered
## capsules, one sheet for the body and one for the head, with each view's camera in a JSON sidecar. A ColorChecker
## Classic stands beside the subject in every view, facing it, lit by the same light (it takes no cast shadow, as a
## reference card is placed out of the subject's shadow), and is scored in Oklab: a
## per-channel gain fitted on its six neutral patches, then ΔE_OK on all 24, so a hue or chroma shift shows.
## Asserts only what is mechanical (each loads, the capsules take effect, no shader or script error); the look is
## for a person to judge. Needs a real renderer. Run, in godot/:
##   tests/toon/fetch_characters.sh /tmp/characters
##   godot --path . --resolution 512x512 --script res://tests/toon/toon_lookdev.gd -- --characters=/tmp/characters --out=/tmp

const Oklab := preload("oklab.gd")
const Patches := preload("chart_patches.gd")
const NEUTRALS := [18, 19, 20, 21, 22, 23]
const SURFACE := preload("res://addons/toon/toon.gdshader")
const LINES := preload("res://addons/toon/toon_lines.gdshader")
const BACKGROUND := Color(0.86, 0.88, 0.92)
const VIEWS := 8
const FILL := 0.94
const PRIMES := [2, 3, 5, 7]

const MAROCCHINO_SWEATER := ["Body", "Maro.Ms.Body.VRC", "Maro.Ms.Hair.VRC", "Maro.Ms.HairShadow.VRC", "Maro.Ms.Sweater.VRC",
		"Maro.Ms.Shoes.VRC", "Maro.Ms.Stockings.VRC"]
const MAROCCHINO_BIKINI := ["Body", "Maro.Ms.Body.VRC", "Maro.Ms.Hair.VRC", "Maro.Ms.HairShadow.VRC", "Maro.Ms.Bikini.VRC",
		"Maro.Ms.Shoes.VRC", "Maro.Ms.Stockings.VRC"]
const MIRE_PARTS := ["Body", "Mire.Ms.Arms", "Mire.Ms.Body.Butt", "Mire.Ms.Body.Hands", "Mire.Ms.Body.Legs",
		"Mire.Ms.Body.Shoulders", "Mire.Ms.Body.Thighs", "Mire.Ms.Body.Torso", "Mire.Ms.Hair", "Mire.Ms.Shoes"]

## Marocchino's textures by material: her .blend links none, so these follow the bindings her repository's
## CITATION.cff records, swapped per colour set (there is no Espresso accessory, so that set goes without it).
static func _marocchino(p_colour: String, p_face: int, p_body: int, p_bikini := "") -> Dictionary:
	var faces := ["", "Freckles", "Tan", "Clean"]
	var textures := {"Maro.Mt.Face": "Maro.Tx.Face.%d.%s.png" % [p_face, faces[p_face]], "Maro.Mt.Eyes": "Maro.Tx.Eyes.%s.png" % p_colour,
			"Maro.Mt.Body": "Maro.Tx.Body.%d.png" % p_body, "Maro.Mt.Hair": "Maro.Tx.Hair.%s.png" % p_colour,
			"Maro.Mt.Sweater": "Maro.Tx.Sweater.%s.png" % p_colour, "Maro.Tx.Shoes": "Maro.Tx.Shoes.png",
			"Maro.Mt.Stockings": "Maro.Tx.Stockings.png"}
	var keep: Array = (MAROCCHINO_SWEATER if p_bikini.is_empty() else MAROCCHINO_BIKINI).duplicate()
	if p_colour != "Espresso":
		textures["Mar.Mt.CowAcc"] = "Maro.Tx.Acc.Cow.%s.png" % p_colour if p_colour != "Lavender" else "Maro.Tx.AccCow.Lavender.png"
		keep.append("Maro.Ms.Cow.VRC")
	if not p_bikini.is_empty():
		textures["Maro.Tx.Bikini"] = "Maro.Tx.Bikini.%s.png" % p_bikini
	return {keep = keep, textures = textures}


## Every variant judged: [character, variant, outfit and textures, whether the head changes (a head sheet)].
static func variants() -> Array:
	var list := []
	for colour in [["Cherry", 1, 1], ["Blanche", 3, 2], ["Espresso", 2, 3], ["Lavender", 1, 4]]:
		list.append(["character-marocchino", colour[0].to_lower(), _marocchino(colour[0], colour[1], colour[2]), true])
	for bikini in [["1.Cow", "Cherry"], ["2.Black", "Espresso"], ["3.Stripes", "Blanche"]]:
		list.append(["character-marocchino", "bikini-" + bikini[0].get_slice(".", 1).to_lower(), _marocchino(bikini[1], 1, 1, bikini[0]), false])
	list.append(["character-mille-mire-feuille", "shirt", {keep = MIRE_PARTS + ["Mire.Ms.Shirt", "Mire.Ms.Spats"], textures = {}}, true])
	for combined in ["A", "B", "C"]:
		list.append(["character-mille-mire-feuille", "outfit-" + combined.to_lower(), {keep = ["Body", "Mire.Ms.Body." + combined, "Mire.Ms.Body.Hands", "Mire.Ms.Hair"], textures = {}}, false])
	for piece in [["dress", "Mire.Ms.Fleur.Dress"], ["dress-alt", "Mire.Ms.Fleur.Dress.Alt"], ["sweater", "Mire.Ms.Sweater"]]:
		list.append(["character-mille-mire-feuille", piece[0], {keep = MIRE_PARTS + [piece[1]], textures = {}}, false])
	return list


var _problems := PackedStringArray()
var _checks := 0
var _errors := ErrorLogger.new()
var _camera: Camera3D
var _caption: Label
var _chart: Node3D


class ErrorLogger extends Logger:
	var errors := PackedStringArray()
	var _mutex := Mutex.new()

	func _log_error(_function: String, p_file: String, p_line: int, p_code: String, p_rationale: String,
			_editor_notify: bool, p_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if p_error_type == ERROR_TYPE_SHADER or p_error_type == ERROR_TYPE_SCRIPT:
			_mutex.lock()
			errors.append("%s %s (%s:%d)" % [p_code, p_rationale, p_file, p_line])
			_mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize() -> void:
	OS.add_logger(_errors)
	_run.call_deferred()


func _argument(p_prefix: String, p_default: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(p_prefix):
			return argument.trim_prefix(p_prefix)
	return p_default


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _render() -> Image:
	for frame in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _meshes_under(p_node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if p_node is MeshInstance3D:
		found.append(p_node)
	for child in p_node.get_children():
		found.append_array(_meshes_under(child))
	return found


## A toon material standing in for a glTF material: its colour, its texture (or the named file), its cut-out.
func _toon_from(p_source: Material, p_texture_file: String) -> ShaderMaterial:
	var toon := ShaderMaterial.new()
	toon.shader = SURFACE
	var standard := p_source as BaseMaterial3D
	if standard != null:
		toon.set_shader_parameter("base_color", standard.albedo_color)
		if standard.albedo_texture != null:
			toon.set_shader_parameter("base_texture", standard.albedo_texture)
		if standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			toon.set_shader_parameter("alpha_scissor", 0.5)
	if not p_texture_file.is_empty():
		var image := Image.load_from_file(p_texture_file)
		if image != null:
			image.generate_mipmaps()
			toon.set_shader_parameter("base_texture", ImageTexture.create_from_image(image))
	return toon


var _textures := {}


func _texture(p_path: String) -> Texture2D:
	if not _textures.has(p_path):
		var image := Image.load_from_file(p_path)
		image.generate_mipmaps()
		_textures[p_path] = ImageTexture.create_from_image(image)
	return _textures[p_path]


func _set_capsule_weight(p_meshes: Array[MeshInstance3D], p_weight: float) -> void:
	for mesh in p_meshes:
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_surface_override_material(surface) as ShaderMaterial
			if material != null:
				material.set_shader_parameter("capsule_weight", p_weight)


static func _radical_inverse(p_base: int, p_n: int) -> float:
	var value := 0.0
	var inverse_base := 1.0 / p_base
	var scale := inverse_base
	var n := p_n
	while n > 0:
		value += (n % p_base) * scale
		n /= p_base
		scale *= inverse_base
	return value


## [yaw, pitch] in radians of view p_index of p_count: TRELLIS's sphere_hammersley_sequence, offset (0, 0).
static func hammersley_view(p_index: int, p_count: int) -> Vector2:
	var u := float(p_index) / p_count
	var v := _radical_inverse(PRIMES[0], p_index)
	u = 2.0 * u if u < 0.25 else 2.0 / 3.0 * u + 1.0 / 3.0
	return Vector2(v * TAU, acos(1.0 - 2.0 * u) - PI / 2.0)


## The direction from the subject to the camera. TRELLIS places it in Blender's frame (Z up, -Y the front);
## Godot's is Y up with +Z the front: (x, y, z) -> (x, z, -y).
static func view_direction(p_view: Vector2) -> Vector3:
	var blender := Vector3(cos(p_view.x) * cos(p_view.y), sin(p_view.x) * cos(p_view.y), sin(p_view.y))
	return Vector3(blender.x, blender.z, -blender.y)


## Keeps the view's direction, then pans and dollies until the box fills FILL of the square frame.
func _frame(p_box: AABB, p_direction: Vector3) -> void:
	var target := p_box.get_center()
	var distance := p_box.size.length() / (2.0 * tan(deg_to_rad(_camera.fov / 2.0)))
	var up := Vector3.UP if absf(p_direction.y) < 0.99 else Vector3(0.0, 0.0, -1.0)
	var size := Vector2(root.get_visible_rect().size)
	for attempt in 6:
		_camera.look_at_from_position(target + p_direction * distance, target, up)
		var low := Vector2(INF, INF)
		var high := -low
		for corner in 8:
			var point := _camera.unproject_position(p_box.get_endpoint(corner))
			low = low.min(point)
			high = high.max(point)
		var extent := maxf((high.x - low.x) / size.x, (high.y - low.y) / size.y)
		var off_center := (low + high) / 2.0 - size / 2.0
		var metres_per_pixel := 2.0 * distance * tan(deg_to_rad(_camera.fov / 2.0)) / size.y
		target += _camera.global_basis.x * off_center.x * metres_per_pixel - _camera.global_basis.y * off_center.y * metres_per_pixel
		distance *= extent / FILL
	_camera.look_at_from_position(target + p_direction * distance, target, up)


## A 6 x 4 board of toon patches in its own XY plane, facing +Z, one unit wide.
func _build_chart() -> Node3D:
	var chart := Node3D.new()
	var board := MeshInstance3D.new()
	var board_mesh := QuadMesh.new()
	board_mesh.size = Vector2(1.0, 0.7)
	board.mesh = board_mesh
	var board_material := ShaderMaterial.new()
	board_material.shader = SURFACE
	board_material.set_shader_parameter("base_color", Color(0.05, 0.05, 0.05))
	board_material.set_shader_parameter("shadow_receive", 0.0)
	board.material_override = board_material
	board.position.z = -0.005
	chart.add_child(board)
	var patch_mesh := QuadMesh.new()
	patch_mesh.size = Vector2(0.13, 0.13)
	for i in 24:
		var patch := MeshInstance3D.new()
		patch.mesh = patch_mesh
		var material := ShaderMaterial.new()
		material.shader = SURFACE
		material.set_shader_parameter("base_color", Color8(int(Patches.SRGB[i].x), int(Patches.SRGB[i].y), int(Patches.SRGB[i].z)))
		material.set_shader_parameter("shadow_receive", 0.0)
		patch.material_override = material
		patch.position = _patch_offset(i)
		patch.name = "Patch%d" % i
		chart.add_child(patch)
	return chart


static func _patch_offset(p_index: int) -> Vector3:
	return Vector3((p_index % 6 - 2.5) * 0.16, (1.5 - p_index / 6) * 0.16, 0.0)


## Stands the chart at the front of the subject's box, toward the camera and off to its right, facing the view and
## sized to the subject: nearer the camera than the subject, so the subject cannot hide it.
func _place_chart(p_box: AABB, p_direction: Vector3, p_up: Vector3) -> AABB:
	var right := p_up.cross(p_direction).normalized()
	var width := clampf(p_box.size.y * 0.32, 0.08, 0.6)
	var half := p_box.size / 2.0
	var across := absf(right.x) * half.x + absf(right.y) * half.y + absf(right.z) * half.z
	var toward := absf(p_direction.x) * half.x + absf(p_direction.y) * half.y + absf(p_direction.z) * half.z
	_chart.scale = Vector3.ONE * width
	_chart.global_position = p_box.get_center() + right * (across + width * 0.3) + p_direction * (toward + width * 0.1)
	_chart.look_at(_chart.global_position - p_direction, p_up)
	return AABB(_chart.global_position, Vector3.ZERO).grow(width * 0.55)


## [mean ΔE_OK of the 24 patches, the same scored against the next patch (the control)] after a per-channel gain
## fitted on the neutral patches.
func _score_chart(p_image: Image) -> Array[float]:
	var measured: Array[Vector3] = []
	for i in 24:
		var center := _camera.unproject_position(_chart.to_global(_patch_offset(i)))
		var edge := _camera.unproject_position(_chart.to_global(_patch_offset(i) + Vector3(0.03, 0.0, 0.0)))
		var half := maxi(1, int(center.distance_to(edge)))
		var sum := Vector3.ZERO
		var count := 0
		for y in range(int(center.y) - half, int(center.y) + half + 1):
			for x in range(int(center.x) - half, int(center.x) + half + 1):
				if x < 0 or y < 0 or x >= p_image.get_width() or y >= p_image.get_height():
					continue
				var c := p_image.get_pixel(x, y)
				sum += Vector3(Oklab.linear_from_srgb(c.r), Oklab.linear_from_srgb(c.g), Oklab.linear_from_srgb(c.b))
				count += 1
		measured.append(sum / maxi(count, 1))
	var albedo := func(p_index: int) -> Vector3:
		var srgb: Vector3 = Patches.SRGB[p_index] / 255.0
		return Vector3(Oklab.linear_from_srgb(srgb.x), Oklab.linear_from_srgb(srgb.y), Oklab.linear_from_srgb(srgb.z))
	var numerator := Vector3.ZERO
	var denominator := Vector3.ZERO
	for i: int in NEUTRALS:
		var a: Vector3 = albedo.call(i)
		numerator += measured[i] * a
		denominator += a * a
	var gain := numerator / denominator
	var scores: Array[float] = []
	for shift in [0, 1]:
		var total := 0.0
		for i in 24:
			total += Oklab.difference(Oklab.from_linear(measured[i]), Oklab.from_linear(albedo.call((i + shift) % 24) * gain))
		scores.append(total / 24.0)
	return scores


## One row per capsule weight, VIEWS tiles each; returns [sheet, cameras, changed pixels between the rows,
## chart scores per tile as [ΔE_OK, control]].
func _contact_sheet(p_meshes: Array[MeshInstance3D], p_box: AABB, p_what: String) -> Array:
	var tiles: Array[Image] = []
	var cameras: Array = []
	var charts: Array = []
	for weight in [0.0, 1.0]:
		_set_capsule_weight(p_meshes, weight)
		for i in VIEWS:
			var view := hammersley_view(i, VIEWS)
			var direction := view_direction(view)
			var chart_box := _place_chart(p_box, direction, Vector3.UP if absf(direction.y) < 0.99 else Vector3(0.0, 0.0, -1.0))
			_frame(p_box.merge(chart_box), direction)
			# Cut away whatever lies between the camera and the chart: the torso under a head seen from below.
			_camera.near = maxf(0.02, (_camera.global_position - _chart.global_position).dot(direction) - chart_box.size.x)
			_caption.text = ""
			var clean := await _render()
			var chart := _score_chart(clean)
			charts.append(chart)
			_caption.text = "%s  view %d  yaw %.0f  pitch %.0f  %s  chart dE_OK %.2f" % [p_what, i, rad_to_deg(view.x), rad_to_deg(view.y), "capsules" if weight > 0.0 else "mesh normals", chart[0]]
			tiles.append(await _render())
			if weight == 0.0:
				cameras.append({view = i, yaw_degrees = rad_to_deg(view.x), pitch_degrees = rad_to_deg(view.y),
						position = var_to_str(_camera.global_position), basis = var_to_str(_camera.global_basis),
						fov_degrees = _camera.fov, up_axis = "Y", units = "metres"})
	var width := tiles[0].get_width()
	var height := tiles[0].get_height()
	var sheet := Image.create(width * VIEWS, height * 2, false, tiles[0].get_format())
	var changed := 0
	for i in tiles.size():
		sheet.blit_rect(tiles[i], Rect2i(0, 0, width, height), Vector2i((i % VIEWS) * width, (i / VIEWS) * height))
	for i in VIEWS:
		for y in height:
			for x in width:
				if tiles[i].get_pixel(x, y) != tiles[i + VIEWS].get_pixel(x, y) and y > 24:
					changed += 1
	return [sheet, cameras, changed / float(VIEWS * width * height), charts]


## Around the head bone of the skeleton the shown meshes are skinned to (a scene can hold more than one).
static func _head_box(p_meshes: Array[MeshInstance3D], p_fallback: AABB) -> AABB:
	for mesh in p_meshes:
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D if mesh.skin != null else null
		if skeleton == null:
			continue
		for bone in skeleton.get_bone_count():
			if skeleton.get_bone_name(bone).to_lower() == "head":
				var at := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
				return AABB(at + Vector3(0.0, 0.08, 0.0), Vector3.ZERO).grow(0.13)
	return AABB(Vector3(p_fallback.get_center().x, p_fallback.end.y - 0.13, p_fallback.get_center().z), Vector3.ZERO).grow(0.13)


## A pose that moves every limb off its rest: arms down and bent, head turned, a leg forward. Rotations are in
## the skeleton's frame (the body faces +Z, its left is +X), applied parent first.
const POSE := [["Upper_arm.L", Vector3.BACK, -65.0], ["Lower_arm.L", Vector3.BACK, -40.0], ["Upper_arm.R", Vector3.BACK, 65.0],
		["Lower_arm.R", Vector3.BACK, 40.0], ["Head", Vector3.UP, 25.0], ["Upper_leg.L", Vector3.RIGHT, -30.0], ["Lower_leg.L", Vector3.RIGHT, 35.0]]
const POSE_MARGIN := 0.3


static func _find_bone(p_skeleton: Skeleton3D, p_name: String) -> int:
	var bone := p_skeleton.find_bone(p_name)
	return bone if bone >= 0 else p_skeleton.find_bone(p_name.replace(".", "_"))


## Poses (true) or returns to rest (false) every skeleton the shown meshes are skinned to.
static func _pose(p_meshes: Array[MeshInstance3D], p_posed: bool) -> Array[Skeleton3D]:
	var skeletons: Array[Skeleton3D] = []
	for mesh in p_meshes:
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
		if skeleton != null and not skeletons.has(skeleton):
			skeletons.append(skeleton)
	for skeleton in skeletons:
		skeleton.reset_bone_poses()
		if not p_posed:
			continue
		for step: Array in POSE:
			var bone := _find_bone(skeleton, step[0])
			if bone < 0:
				continue
			var global := skeleton.get_bone_global_pose(bone)
			var turned := Basis(step[1], deg_to_rad(step[2])) * global.basis
			var parent := skeleton.get_bone_parent(bone)
			var parent_basis := skeleton.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
			skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * turned).get_rotation_quaternion())
	return skeletons


## The box of the posed bones the shown meshes are bound to, in world space, grown by POSE_MARGIN: where the
## skin of a sound rig can reach.
static func _bone_box(p_meshes: Array[MeshInstance3D]) -> AABB:
	var box := AABB()
	var first := true
	for mesh in p_meshes:
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
		if skeleton == null or mesh.skin == null:
			continue
		for bind in mesh.skin.get_bind_count():
			var bone := mesh.skin.get_bind_bone(bind)
			if bone < 0:
				bone = skeleton.find_bone(mesh.skin.get_bind_name(bind))
			if bone < 0:
				continue
			var at := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
			box = AABB(at, Vector3.ZERO) if first else box.expand(at)
			first = false
	return box.grow(POSE_MARGIN)


## One row of VIEWS posed tiles; returns [sheet, the largest share of any tile's figure pixels outside the bone box].
func _posed_sheet(p_meshes: Array[MeshInstance3D], p_what: String) -> Array:
	_pose(p_meshes, true)
	for frame in 2:
		await process_frame
	var reach := _bone_box(p_meshes)
	_chart.visible = false
	var tiles: Array[Image] = []
	var worst := 0.0
	for i in VIEWS:
		var view := hammersley_view(i, VIEWS)
		_frame(reach, view_direction(view))
		_camera.near = 0.05
		_caption.visible = false
		var tile := await _render()
		_caption.visible = true
		var low := Vector2(INF, INF)
		var high := -low
		for corner in 8:
			var point := _camera.unproject_position(reach.get_endpoint(corner))
			low = low.min(point)
			high = high.max(point)
		var figure := 0
		var outside := 0
		for y in tile.get_height():
			for x in tile.get_width():
				var c := tile.get_pixel(x, y)
				if Vector3(c.r - BACKGROUND.r, c.g - BACKGROUND.g, c.b - BACKGROUND.b).length() < 0.06:
					continue
				figure += 1
				if x < low.x or y < low.y or x > high.x or y > high.y:
					outside += 1
		worst = maxf(worst, float(outside) / maxf(figure, 1.0))
		_caption.text = "%s posed  view %d  yaw %.0f  pitch %.0f" % [p_what, i, rad_to_deg(view.x), rad_to_deg(view.y)]
		tiles.append(await _render())
	_chart.visible = true
	_pose(p_meshes, false)
	var sheet := Image.create(tiles[0].get_width() * VIEWS, tiles[0].get_height(), false, tiles[0].get_format())
	for i in VIEWS:
		sheet.blit_rect(tiles[i], Rect2i(Vector2i.ZERO, tiles[i].get_size()), Vector2i(i * tiles[i].get_width(), 0))
	return [sheet, worst]


func _run() -> void:
	var directory := _argument("--characters=", "")
	var out := _argument("--out=", "/tmp")
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.42, 0.42, 0.48)
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = environment
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	root.add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 28.0
	root.add_child(_camera)
	_camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.flip_faces = true
	var screen_pass := MeshInstance3D.new()
	screen_pass.mesh = quad
	var lines := ShaderMaterial.new()
	lines.shader = LINES
	lines.set_shader_parameter("line_width_pixels", 1.2)
	screen_pass.material_override = lines
	screen_pass.extra_cull_margin = 16384.0
	_camera.add_child(screen_pass)
	_chart = _build_chart()
	root.add_child(_chart)
	var overlay := CanvasLayer.new()
	root.add_child(overlay)
	_caption = Label.new()
	_caption.position = Vector2(6.0, 4.0)
	_caption.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	_caption.add_theme_font_size_override("font_size", 13)
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color(1.0, 1.0, 1.0, 0.8)
	backing.set_content_margin_all(3.0)
	_caption.add_theme_stylebox_override("normal", backing)
	overlay.add_child(_caption)

	var scenes := {}
	var overview_rows: Array[Image] = []
	var posed_control_done := false
	for variant: Array in variants():
		var name: String = variant[0]
		var label := "%s %s" % [name.trim_prefix("character-"), variant[1]]
		var spec: Dictionary = variant[2]
		if not scenes.has(name):
			var document := GLTFDocument.new()
			var state := GLTFState.new()
			var loaded := document.append_from_file(directory.path_join(name + ".glb"), state) == OK
			var scene: Node3D = document.generate_scene(state) if loaded else null
			if scene == null:
				_expect(false, "%s: loads from %s" % [name, directory])
				continue
			root.add_child(scene)
			scenes[name] = scene
		var scene: Node3D = scenes[name]
		for other: Node3D in scenes.values():
			other.visible = other == scene
		var keep: Array = spec.keep.map(func(p_name: String) -> String: return p_name.validate_node_name())
		var shown: Array[MeshInstance3D] = []
		var box := AABB()
		for mesh in _meshes_under(scene):
			mesh.visible = keep.has(mesh.name)
			if not mesh.visible:
				continue
			shown.append(mesh)
			if not mesh.has_meta("toon"):
				# One toon material per surface for the mesh's life, so its capsule proxy keeps feeding them.
				for surface in mesh.mesh.get_surface_count():
					var source := mesh.get_active_material(surface)
					var toon := _toon_from(source, "")
					toon.set_meta("source_name", mesh.mesh.surface_get_name(surface) if source == null else source.resource_name)
					mesh.set_surface_override_material(surface, toon)
				mesh.set_meta("toon", true)
				if mesh.skin != null:
					var proxy := ToonSkeletonProxy.new()
					proxy.mesh = mesh
					mesh.add_child(proxy)
			for surface in mesh.mesh.get_surface_count():
				var toon := mesh.get_surface_override_material(surface) as ShaderMaterial
				var file: String = spec.textures.get(toon.get_meta("source_name"), "")
				if not file.is_empty():
					toon.set_shader_parameter("base_texture", _texture(directory.path_join(name).path_join("Textures").path_join(file)))
			var mesh_box := mesh.global_transform * mesh.get_aabb()
			box = mesh_box if box.size == Vector3.ZERO else box.merge(mesh_box)
		var skinned := shown.filter(func(p_mesh: MeshInstance3D) -> bool: return p_mesh.skin != null).size()
		_expect(skinned >= 3 and skinned == shown.size(), "%s: %d outfit meshes shown, all skinned with capsules" % [label, shown.size()])
		sun.look_at_from_position(box.get_center() + Vector3(-1.5, 2.0, 2.2), box.get_center())
		var stem := out.path_join("lookdev-%s-%s" % [name.trim_prefix("character-"), variant[1]])
		var parts := [["body", box]]
		if variant[3]:
			parts.append(["head", _head_box(shown, box)])
		for part in parts:
			var result := await _contact_sheet(shown, part[1], "%s %s" % [label, part[0]])
			(result[0] as Image).save_png("%s-%s.png" % [stem, part[0]])
			var cameras := FileAccess.open("%s-%s.cameras.json" % [stem, part[0]], FileAccess.WRITE)
			cameras.store_string(JSON.stringify(result[1], "\t"))
			cameras.close()
			print("  saved %s-%s.png (top row: mesh normals, bottom row: capsules; %d Hammersley views)" % [stem, part[0], VIEWS])
			if part[0] == "body":
				var sheet: Image = result[0]
				var row := sheet.get_region(Rect2i(0, sheet.get_height() / 2, sheet.get_width(), sheet.get_height() / 2))
				row.resize(row.get_width() / 2, row.get_height() / 2, Image.INTERPOLATE_LANCZOS)
				overview_rows.append(row)
			if part[0] == "head":
				_expect(result[2] > 0.01, "%s: the capsules change %.1f%% of the head sheet's pixels (> 1%%), so they take effect" % [label, result[2] * 100.0])
			if part[0] == "body":
				var posed := await _posed_sheet(shown, label)
				(posed[0] as Image).save_png("%s-posed.png" % stem)
				_expect(posed[1] <= 0.002, "%s posed: no part leaves the posed skeleton's reach, worst tile %.2f%% of its figure outside (<= 0.2%%)" % [label, posed[1] * 100.0])
				if not posed_control_done:
					var shoved := shown[shown.size() - 1]
					shoved.position.x += 1.5
					var broken := await _posed_sheet(shown, label + " (control)")
					shoved.position.x -= 1.5
					posed_control_done = broken[1] > 0.02
			var scores: Array = (result[3] as Array).map(func(p_score: Array) -> float: return p_score[0])
			var controls: Array = (result[3] as Array).map(func(p_score: Array) -> float: return p_score[1])
			scores.sort()
			controls.sort()
			var median: float = (scores[scores.size() / 2 - 1] + scores[scores.size() / 2]) / 2.0
			var control_median: float = (controls[controls.size() / 2 - 1] + controls[controls.size() / 2]) / 2.0
			_expect(scores[-1] <= 2.0, "%s %s: the in-scene chart reads true in every tile, worst ΔE_OK %.2f, median %.2f over %d tiles (<= 2)" % [label, part[0], scores[-1], median, scores.size()])
			_expect(control_median > 5.0, "control: %s %s, the chart scored against the next patch misses by median ΔE_OK %.2f (> 5)" % [label, part[0], control_median])
	_expect(posed_control_done, "control: a garment shoved 1.5 m off the posed body breaks the reach check")
	if not overview_rows.is_empty():
		var overview := Image.create(overview_rows[0].get_width(), overview_rows[0].get_height() * overview_rows.size(), false, overview_rows[0].get_format())
		for i in overview_rows.size():
			overview.blit_rect(overview_rows[i], Rect2i(Vector2i.ZERO, overview_rows[i].get_size()), Vector2i(0, i * overview_rows[i].get_height()))
		overview.save_png(out.path_join("lookdev-variants.png"))
		print("  saved %s (one row per variant, capsules, %d Hammersley views)" % [out.path_join("lookdev-variants.png"), VIEWS])

	for error in _errors.errors:
		_problems.append("error: " + error)
	print("toon lookdev: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)
