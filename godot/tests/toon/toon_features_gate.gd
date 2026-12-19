# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Every toon feature beyond the core, rendered on the GPU and measured, each against a planted control that must
## fail its check. Needs a real renderer. Run, in godot/:
##   godot --path . --resolution 640x360 --script res://tests/toon/toon_features_gate.gd

const SURFACE := preload("res://addons/toon/toon.gdshader")
const LINES := preload("res://addons/toon/toon_lines.gdshader")
const BACKGROUND := Color(0.55, 0.65, 0.80)
const TOUCHED := 0.08

var _problems := PackedStringArray()
var _checks := 0
var _logger := ShaderErrorLogger.new()
var _stage: Node3D
var _camera: Camera3D
var _lines: ShaderMaterial
var _sun: DirectionalLight3D
var _world: WorldEnvironment


class ShaderErrorLogger extends Logger:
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
	OS.add_logger(_logger)
	_run.call_deferred()


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	print(("  ok    " if p_condition else "  FAIL  ") + p_what)
	if not p_condition:
		_problems.append(p_what)


func _render(p_viewport: Viewport = null) -> Image:
	for frame in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	return (p_viewport if p_viewport != null else root).get_texture().get_image()


static func _touched(p_a: Image, p_b: Image, p_within := Rect2i()) -> int:
	var area := p_within if p_within.size != Vector2i.ZERO else Rect2i(Vector2i.ZERO, p_a.get_size())
	var count := 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if absf(p_a.get_pixel(x, y).get_luminance() - p_b.get_pixel(x, y).get_luminance()) > TOUCHED:
				count += 1
	return count


func _toon(p_color: Color, p_parameters := {}) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("base_color", p_color)
	for name: String in p_parameters:
		material.set_shader_parameter(name, p_parameters[name])
	return material


func _add(p_mesh: Mesh, p_material: Material, p_position: Vector3, p_rotation := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = p_mesh
	node.material_override = p_material
	node.position = p_position
	node.rotation_degrees = p_rotation
	_stage.add_child(node)
	return node


func _new_stage() -> void:
	if _stage != null:
		_stage.queue_free()
	_stage = Node3D.new()
	root.add_child(_stage)
	_set_lines({line_width_pixels = 0.0, rim_enabled = false})
	_camera.look_at_from_position(Vector3(0.0, 0.0, 4.0), Vector3.ZERO)
	_sun.look_at_from_position(Vector3(0.0, 0.0, 1.0), Vector3.ZERO)
	_world.environment = _flat_environment()


func _set_lines(p_parameters: Dictionary) -> void:
	var defaults := {lines_enabled = true, rim_enabled = true, line_width_pixels = 1.5, line_width_arcminutes = 0.0,
			line_samples = 1, reduction_start = 4.0, reduction_end = 30.0, minimum_width = 0.4, alpha_reduction_start = 8.0,
			alpha_reduction_end = 60.0, alpha_minimum = 1.0, crease_minimum = 35.0, crease_maximum = 60.0,
			material_lines = 1.0, surface_tint = 0.0, rim_strength = 0.35}
	defaults.merge(p_parameters, true)
	for name: String in defaults:
		_lines.set_shader_parameter(name, defaults[name])
	_lines.set_shader_parameter("brush_width_change", p_parameters.get("brush_width_change", PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])))
	var colors := PackedColorArray()
	colors.resize(15)
	_lines.set_shader_parameter("brush_color", p_parameters.get("brush_color", colors))


static func _flat_environment() -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = BACKGROUND
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.30, 0.30, 0.36)
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	return environment


static func _solid(p_color: Color, p_width := 4, p_height := 4) -> ImageTexture:
	var image := Image.create(p_width, p_height, false, Image.FORMAT_RGBA8)
	image.fill(p_color)
	return ImageTexture.create_from_image(image)


func _center(p_image: Image, p_world: Vector3) -> Color:
	var at := Vector2i(_camera.unproject_position(p_world))
	return p_image.get_pixel(at.x, at.y)


func _run() -> void:
	_world = WorldEnvironment.new()
	root.add_child(_world)
	_sun = DirectionalLight3D.new()
	root.add_child(_sun)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.current = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.flip_faces = true
	_lines = ShaderMaterial.new()
	_lines.shader = LINES
	var screen_pass := MeshInstance3D.new()
	screen_pass.mesh = quad
	screen_pass.material_override = _lines
	screen_pass.extra_cull_margin = 16384.0
	_camera.add_child(screen_pass)
	var plane := QuadMesh.new()
	plane.size = Vector2(1.2, 1.2)

	# Lightmap G pushes into shade; lightmap A picks the ramp row; lightmap R masks the highlight.
	_new_stage()
	var ramp_image := Image.create(16, 2, false, Image.FORMAT_RGBA8)
	for x in 16:
		ramp_image.set_pixel(x, 0, Color(1.0, 0.4, 0.4))
		ramp_image.set_pixel(x, 1, Color(0.4, 0.4, 1.0))
	var ramp := ImageTexture.create_from_image(ramp_image)
	var shaded := _add(plane, _toon(Color.WHITE, {lightmap_texture = _solid(Color(1.0, 0.2, 1.0, 1.0))}), Vector3(-0.7, 0.0, 0.0))
	var open := _add(plane, _toon(Color.WHITE), Vector3(0.7, 0.0, 0.0))
	var image := await _render()
	_expect(_center(image, shaded.position).get_luminance() < _center(image, open.position).get_luminance() - 0.05,
			"lightmap G: a dark G shades a lit quad (luminance %.2f against %.2f)" % [_center(image, shaded.position).get_luminance(), _center(image, open.position).get_luminance()])
	shaded.material_override = _toon(Color.WHITE)
	image = await _render()
	_expect(absf(_center(image, shaded.position).get_luminance() - _center(image, open.position).get_luminance()) < 0.02, "control: with a white lightmap both quads match")
	shaded.material_override = _toon(Color.WHITE, {use_ramp = true, ramp = ramp, ramp_rows = 2, lightmap_texture = _solid(Color(1, 1, 1, 0.0))})
	open.material_override = _toon(Color.WHITE, {use_ramp = true, ramp = ramp, ramp_rows = 2, lightmap_texture = _solid(Color(1, 1, 1, 1.0))})
	image = await _render()
	var row_one := _center(image, shaded.position)
	var row_zero := _center(image, open.position)
	_expect(row_one.b > row_one.r + 0.1 and row_zero.r > row_zero.b + 0.1, "ramp rows: lightmap A picks row 1 (blue %s) and row 0 (red %s)" % [row_one, row_zero])
	shaded.material_override = _toon(Color.WHITE, {use_ramp = true, ramp = ramp, ramp_rows = 2, lightmap_texture = _solid(Color(1, 1, 1, 1.0))})
	image = await _render()
	_expect(_center(image, shaded.position).r > _center(image, shaded.position).b + 0.1, "control: the same lightmap A picks the same row")

	var sphere := SphereMesh.new()
	_new_stage()
	_sun.look_at_from_position(Vector3(0.0, 0.0, 1.0), Vector3.ZERO)
	var shiny := _add(sphere, _toon(Color(0.5, 0.5, 0.5), {specular_size = 0.3, specular_energy = 2.0}), Vector3.ZERO)
	var bright := 0.0
	image = await _render()
	for y in image.get_height():
		for x in image.get_width():
			bright = maxf(bright, image.get_pixel(x, y).get_luminance())
	shiny.material_override = _toon(Color(0.5, 0.5, 0.5), {specular_size = 0.3, specular_energy = 2.0, lightmap_texture = _solid(Color(0.0, 1.0, 1.0, 1.0))})
	var masked := 0.0
	image = await _render()
	for y in image.get_height():
		for x in image.get_width():
			masked = maxf(masked, image.get_pixel(x, y).get_luminance())
	_expect(bright > masked + 0.1, "lightmap R: masks the highlight (peak luminance %.2f unmasked, %.2f masked)" % [bright, masked])

	# Matcap: a red sphere map lifts red, and energy 0 does not.
	shiny.material_override = _toon(Color(0.6, 0.6, 0.6), {matcap_texture = _solid(Color(1.0, 0.0, 0.0)), matcap_energy = 1.0})
	image = await _render()
	var with_matcap := _center(image, Vector3.ZERO)
	shiny.material_override = _toon(Color(0.6, 0.6, 0.6), {matcap_texture = _solid(Color(1.0, 0.0, 0.0)), matcap_energy = 0.0})
	image = await _render()
	var without := _center(image, Vector3.ZERO)
	_expect(with_matcap.r > without.r + 0.1 and absf(with_matcap.g - without.g) < 0.02, "matcap: adds red (%.2f against %.2f), leaves green" % [with_matcap.r, without.r])

	# Face map: a lumpy face shades by the light's angle about the head, one tone at a time.
	_new_stage()
	var lumpy := SphereMesh.new()
	lumpy.radial_segments = 24
	lumpy.rings = 12
	var face_mesh := _lumpy(lumpy)
	var face := _add(face_mesh, _toon(Color(0.95, 0.8, 0.7), {use_face_map = true, face_shadow_map = _solid(Color(0.5, 0.5, 0.5)),
			face_forward = Vector3(0.0, 0.0, 1.0), face_right = Vector3(1.0, 0.0, 0.0), shade_color = Color(0.4, 0.3, 0.6)}), Vector3.ZERO)
	_sun.look_at_from_position(Vector3(1.0, 0.0, 1.0), Vector3.ZERO)
	var front_lit := _tone_share(await _render())
	_sun.look_at_from_position(Vector3(1.0, 0.0, -1.0), Vector3.ZERO)
	var back_lit := _tone_share(await _render())
	_expect(front_lit > 0.95 and back_lit < 0.05, "face map: a light 45 degrees round lights %.0f%% of the face; 135 degrees round, %.0f%%" % [front_lit * 100.0, back_lit * 100.0])
	face.material_override.set_shader_parameter("use_face_map", false)
	_sun.look_at_from_position(Vector3(1.0, 0.0, 1.0), Vector3.ZERO)
	var normals_lit := _tone_share(await _render())
	_expect(normals_lit < 0.95 and normals_lit > 0.05, "control: by its own normals the lumpy face is split, %.0f%% lit" % (normals_lit * 100.0))

	# Material-boundary lines, per-brush width and colour, the size map.
	_new_stage()
	var left := _add(plane, _toon(Color(0.8, 0.8, 0.8), {line_brush = 1}), Vector3(-0.6, 0.0, 0.0))
	var right := _add(plane, _toon(Color(0.8, 0.8, 0.8), {line_brush = 2}), Vector3(0.6, 0.0, 0.0))
	var seam := Rect2i(Vector2i(_camera.unproject_position(Vector3(-0.2, -0.3, 0.0))), Vector2i.ZERO).expand(Vector2i(_camera.unproject_position(Vector3(0.2, 0.3, 0.0))))
	var bare := await _render()
	_set_lines({rim_enabled = false})
	var boundary := _touched(bare, await _render(), seam)
	right.material_override = _toon(Color(0.8, 0.8, 0.8), {line_brush = 1})
	var same := _touched(bare, await _render(), seam)
	_expect(boundary > 20 and same == 0, "material lines: %d pixels where two brushes meet on one plane, %d where one brush continues (0)" % [boundary, same])
	var silhouette := Rect2i(Vector2i.ZERO, bare.get_size())
	var plain := _touched(bare, await _render(), silhouette)
	_set_lines({rim_enabled = false, brush_width_change = PackedFloat32Array([0, 2.0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])})
	var wider := _touched(bare, await _render(), silhouette)
	_expect(wider > plain * 1.5, "brush width: brush 1 at +200%% inks %d pixels against %d" % [wider, plain])
	var green := PackedColorArray()
	green.resize(15)
	green[1] = Color(0.0, 1.0, 0.0, 1.0)
	_set_lines({rim_enabled = false, line_width_pixels = 2.0, brush_color = green})
	image = await _render()
	var greens := 0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.g > 0.8 and c.r < 0.2 and c.b < 0.2:
				greens += 1
	_set_lines({rim_enabled = false, line_width_pixels = 2.0})
	image = await _render()
	var greens_off := 0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.g > 0.8 and c.r < 0.2 and c.b < 0.2:
				greens_off += 1
	_expect(greens > 100 and greens_off == 0, "brush colour: brush 1 inks %d pixels green; with no brush colour, %d" % [greens, greens_off])
	left.material_override = _toon(Color(0.8, 0.8, 0.8), {line_brush = 1, line_size_map = _solid(Color.BLACK)})
	right.material_override = _toon(Color(0.8, 0.8, 0.8), {line_brush = 1, line_size_map = _solid(Color.BLACK)})
	_set_lines({rim_enabled = false})
	var unsized := _touched(bare, await _render(), silhouette)
	_expect(unsized < plain / 10, "size map: a black size map leaves %d inked pixels of %d" % [unsized, plain])

	# Alpha reduction and oversampling.
	_new_stage()
	var far := _add(BoxMesh.new(), _toon(Color(0.8, 0.8, 0.8)), Vector3(0.0, 0.0, -6.0), Vector3(20.0, 30.0, 0.0))
	bare = await _render()
	_set_lines({rim_enabled = false})
	var opaque := _touched(bare, await _render())
	_set_lines({rim_enabled = false, alpha_reduction_start = 1.0, alpha_reduction_end = 5.0, alpha_minimum = 0.0})
	var faded := _touched(bare, await _render())
	_expect(opaque > 50 and faded < opaque / 10, "alpha reduction: lines 10 m away fade from %d inked pixels to %d" % [opaque, faded])
	_set_lines({rim_enabled = false, line_width_pixels = 1.0})
	var single := _partial(bare, await _render())
	_set_lines({rim_enabled = false, line_width_pixels = 1.0, line_samples = 4})
	var four := _partial(bare, await _render())
	_expect(four > single * 1.5, "oversampling: four samples give %d partly inked pixels against %d" % [four, single])
	far.queue_free()

	# Angular width: the same angle covers more pixels on a sharper display; a pixel width does not.
	_new_stage()
	_add(BoxMesh.new(), _toon(Color(0.8, 0.8, 0.8)), Vector3.ZERO, Vector3(20.0, 30.0, 0.0))
	var ratios := {}
	for mode in ["pixels", "arcminutes"]:
		var counts: Array[int] = []
		for size in [Vector2i(320, 180), Vector2i(640, 360)]:
			var viewport := SubViewport.new()
			viewport.size = size
			viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(viewport)
			var camera := Camera3D.new()
			viewport.add_child(camera)
			camera.look_at_from_position(Vector3(0.0, 0.0, 4.0), Vector3.ZERO)
			camera.current = true
			var lines := _lines.duplicate() as ShaderMaterial
			var pass_quad := MeshInstance3D.new()
			pass_quad.mesh = quad
			pass_quad.material_override = lines
			pass_quad.extra_cull_margin = 16384.0
			camera.add_child(pass_quad)
			lines.set_shader_parameter("rim_enabled", false)
			lines.set_shader_parameter("line_width_pixels", 0.0)
			lines.set_shader_parameter("line_width_arcminutes", 0.0)
			var plain_view := await _render(viewport)
			lines.set_shader_parameter("line_width_pixels", 2.0 if mode == "pixels" else 0.0)
			lines.set_shader_parameter("line_width_arcminutes", 60.0 if mode == "arcminutes" else 0.0)
			counts.append(_touched(plain_view, await _render(viewport)))
			viewport.queue_free()
		ratios[mode] = float(counts[1]) / maxf(counts[0], 1.0)
	_expect(ratios.arcminutes > 3.0 and ratios.pixels < 2.8, "angular width: doubling the resolution inks %.1fx the pixels at a fixed angle, %.1fx at a fixed pixel width" % [ratios.arcminutes, ratios.pixels])

	# Wireframe and selected edges (ToonMeshBake).
	_new_stage()
	var wired := _add(BoxMesh.new(), _toon(Color(0.8, 0.8, 0.8)), Vector3.ZERO, Vector3(20.0, 30.0, 0.0))
	var bake := ToonMeshBake.new()
	bake.bake_edges = true
	bake.mark_angle_degrees = 30.0
	bake.mark_open_edges = false
	wired.add_child(bake)
	bare = await _render()
	wired.material_override.set_shader_parameter("wire_width", 1.5)
	var all_edges := _touched(bare, await _render())
	wired.material_override.set_shader_parameter("wire_all_edges", false)
	var selected := _touched(bare, await _render())
	_expect(all_edges > selected * 1.15 and selected > 100, "wireframe: every edge inks %d pixels, the 30-degree edges alone %d (the face diagonals are not selected)" % [all_edges, selected])
	wired.material_override.set_shader_parameter("wire_width", 0.0)
	_expect(_touched(bare, await _render()) == 0, "control: wire width 0 inks nothing")

	# Inverted hull: a closed ring with smoothed normals; split along the cube's hard edges without them.
	_new_stage()
	var hulled := _add(BoxMesh.new(), _toon(Color(0.8, 0.8, 0.8)), Vector3.ZERO, Vector3(20.0, 30.0, 0.0))
	bare = await _render()
	var hull_bake := ToonMeshBake.new()
	hull_bake.hull = true
	hull_bake.hull_width_arcminutes = 60.0
	hulled.add_child(hull_bake)
	var smooth_hull := await _render()
	hull_bake.smoothed_normals = false
	hull_bake.attach_passes()
	var flat_hull := await _render()
	var smooth_parts := _parts(bare, smooth_hull)
	var flat_parts := _parts(bare, flat_hull)
	_expect(smooth_parts == 1 and flat_parts > 1, "hull: with smoothed normals the outline is %d piece; with the cube's own normals it splits into %d" % [smooth_parts, flat_parts])

	# Hidden lines: the outline of a cube behind a wall shows on the wall; with nothing in front, nothing shows.
	_new_stage()
	var hidden_cube := _add(BoxMesh.new(), _toon(Color(0.8, 0.8, 0.8)), Vector3(0.0, 0.0, -1.0), Vector3(20.0, 30.0, 0.0))
	var wall := _add(plane, _toon(Color(0.9, 0.9, 0.9)), Vector3(0.0, 0.0, 1.0))
	wall.scale = Vector3(3.0, 3.0, 1.0)
	bare = await _render()
	var hidden_bake := ToonMeshBake.new()
	hidden_bake.hidden_lines = true
	hidden_bake.hidden_width_arcminutes = 60.0
	hidden_bake.hidden_color = Color(0.1, 0.1, 0.1, 1.0)
	hidden_cube.add_child(hidden_bake)
	var behind := _touched(bare, await _render())
	wall.visible = false
	var exposed_bare_material := hidden_cube.material_override
	exposed_bare_material.next_pass = null
	var exposed := await _render()
	hidden_bake.attach_passes()
	var exposed_lines := _touched(exposed, await _render())
	_expect(behind > 100, "hidden lines: the cube's outline shows on the wall in front of it, %d pixels" % behind)
	_expect(exposed_lines == 0, "control: with nothing in front the hidden-line passes draw %d pixels (0)" % exposed_lines)

	# Bloom and tonemap: the environment preset spreads an emissive glow; the flat environment does not.
	_new_stage()
	_add(SphereMesh.new(), _toon(Color(0.2, 0.2, 0.2), {emission_color = Color(4.0, 3.0, 2.0)}), Vector3.ZERO)
	var flat := await _render()
	_world.environment = load("res://addons/toon/toon_environment.tres")
	var bloomed := await _render()
	var ring := 0
	var center := _camera.unproject_position(Vector3.ZERO)
	var radius := center.distance_to(_camera.unproject_position(Vector3(0.5, 0.0, 0.0)))
	for y in flat.get_height():
		for x in flat.get_width():
			var d := center.distance_to(Vector2(x, y))
			if d > radius * 1.15 and d < radius * 1.6 and bloomed.get_pixel(x, y).get_luminance() > flat.get_pixel(x, y).get_luminance() + 0.05:
				ring += 1
	_expect(ring > 200, "bloom: the toon environment lights %d pixels around an emissive sphere" % ring)
	_world.environment = _flat_environment()

	for error in _logger.errors:
		_problems.append("error: " + error)
	print("toon features gate: %d checks, %d problems" % [_checks, _problems.size()])
	for problem in _problems:
		printerr("  ", problem)
	quit(0 if _problems.is_empty() else 1)


## A sphere with every vertex pushed in or out, so its normals tell a ragged story.
static func _lumpy(p_sphere: SphereMesh) -> ArrayMesh:
	var arrays := p_sphere.get_mesh_arrays()
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.frequency = 3.0
	for v in positions.size():
		positions[v] *= 1.0 + 0.15 * noise.get_noise_3dv(positions[v] * 2.0)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = null
	arrays[Mesh.ARRAY_TANGENT] = null
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.generate_normals()
	return tool.commit()


## The share of face pixels in the brighter of the two tones.
func _tone_share(p_image: Image) -> float:
	var lit := 0
	var total := 0
	for y in p_image.get_height():
		for x in p_image.get_width():
			var c := p_image.get_pixel(x, y)
			if Vector3(c.r - BACKGROUND.r, c.g - BACKGROUND.g, c.b - BACKGROUND.b).length() < 0.06:
				continue
			total += 1
			if c.get_luminance() > 0.5:
				lit += 1
	return float(lit) / maxf(total, 1.0)


## Pixels inked part way: changed by the pass, but by less than a full line would.
static func _partial(p_bare: Image, p_inked: Image) -> int:
	var count := 0
	for y in p_bare.get_height():
		for x in p_bare.get_width():
			var change := absf(p_bare.get_pixel(x, y).get_luminance() - p_inked.get_pixel(x, y).get_luminance())
			if change > 0.03 and change < 0.25:
				count += 1
	return count


## Separate pieces (4-connected, at least 6 pixels) of what p_after added to p_before.
static func _parts(p_before: Image, p_after: Image) -> int:
	var width := p_before.get_width()
	var height := p_before.get_height()
	var mask := PackedByteArray()
	mask.resize(width * height)
	for y in height:
		for x in width:
			if absf(p_before.get_pixel(x, y).get_luminance() - p_after.get_pixel(x, y).get_luminance()) > TOUCHED:
				mask[y * width + x] = 1
	var parts := 0
	for start in mask.size():
		if mask[start] != 1:
			continue
		var stack := PackedInt32Array([start])
		mask[start] = 2
		var size := 0
		while not stack.is_empty():
			var at := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			size += 1
			var x := at % width
			var y := at / width
			for next in [at - 1 if x > 0 else -1, at + 1 if x < width - 1 else -1, at - width if y > 0 else -1, at + width if y < height - 1 else -1]:
				if next >= 0 and mask[next] == 1:
					mask[next] = 2
					stack.append(next)
		if size >= 6:
			parts += 1
	return parts
