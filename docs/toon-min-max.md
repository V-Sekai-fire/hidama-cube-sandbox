# The toon look

Our own toon shader, held against two references: miHoYo's character shading (Genshin Impact,
Honkai: Star Rail, as publicly analysed) for the surface, and PSOFT's Pencil+ 4 Line for the lines.
Pencil+ 4 Line for Blender is GPL-2.0 around a closed engine; it is a feature reference only, and no
code comes from it. Every feature of both is covered below, built for VR.

`godot/addons/toon/toon.gdshader` is the surface; `godot/addons/toon/toon_lines.gdshader` is a full-screen pass
under the camera that draws the lines and the rim from the depth and normal buffers.

It ships as the `addons/toon` editor plugin, like godot-vrm's MToon addon. The shaders' `group_uniforms`,
ranges and doc comments give the inspector its sections, sliders and tooltips; the plugin hides the capsule
arrays `ToonSkeletonProxy` rewrites every frame and shows one line saying what drives them
(`tests/toon/toon_inspector_test.gd` checks both, headless).

## Surface (reference: miHoYo)

| Feature | How |
| --- | --- |
| Half-Lambert into a two-tone band with a shade colour | Four numbers. |
| Ramp texture in place of the two tones, one row per material | `ramp` with `ramp_rows`; the lightmap's alpha picks the row. |
| Received shadow pushed into the shade band, at a rate | `shadow_receive` (MToon's); a reference card takes none. |
| Lightmap (ILM) channels | `lightmap_texture`: R masks the highlight, G multiplies the light term (baked occlusion), B scales the highlight, A picks the ramp row. White is neutral. |
| Hard-edged toon highlight | `specular_size`, `specular_energy`. |
| SDF face shadow map | `use_face_map`, `face_shadow_map`: shade by the light's angle about the head, mirrored for the other side; `ToonSkeletonProxy` sets the head frame from the head bone each frame. |
| Metal matcap | `matcap_texture` times the base colour, added where `matcap_mask` allows. |
| A clean two-tone face and body | One tapered capsule per skin joint (`ToonSkeletonProxy`); each vertex shades with its top four joints' capsule normals. |
| Depth-offset rim | In the line pass. |
| Bloom and tonemap | `addons/toon/toon_environment.tres`: AgX tonemapping and glow. |

## Lines (reference: Pencil+ 4 Line)

| Line type or control | How |
| --- | --- |
| Outline (silhouette) and object boundary | Line pass: a depth jump larger than a fraction of the nearer depth. |
| Normal angle with a min and a max | Line pass: a normal turn between the two angles fades the line in. |
| Intersection and smoothing boundary | Line pass: normal turns at a continuous depth. |
| Material boundary | Line pass: the surface writes its `line_brush` into the normal-roughness buffer (a toon surface has no specular, so its roughness shows nowhere), and two brushes meeting draw a line. |
| Brush settings per line set | Line pass: up to 15 brushes, each a `brush_width_change` and a `brush_color`; the surface picks its brush. |
| Size map | The surface's `line_size_map`, carried in the same buffer as eight levels. |
| Brush colour | `line_color`, per brush `brush_color`, mixed with the darkened surface by `surface_tint`. |
| Size reduction and alpha reduction by distance | `reduction_*` thins lines, `alpha_reduction_*` fades them. |
| Over-sampling | `line_samples` 4 averages four samples a pixel. |
| Wireframe and selected edges | `ToonMeshBake` bakes barycentric corners and marked edges (by angle, by vertex colour painted red, open edges) into CUSTOM2; the surface draws `wire_width` pixels of every edge or of the marked ones. |
| Inverted hull with smoothed normals | `ToonMeshBake` bakes normals averaged over shared positions into CUSTOM3, in tangent space so they turn with a skinned pose, and chains `toon_hull.gdshader`. |
| Hidden lines | `ToonMeshBake` chains three stencil passes: mark the mesh's silhouette, draw the hull ring outside it only where the opaque scene is nearer, clear. |
| Colour maps per texel | Not carried: the screen pass has one spare channel (roughness), spent on the brush and the size map. A brush's colour per material, and the surface tint, cover it. |

## VR

Every line width can be an angle (`line_width_arcminutes`, `width_arcminutes` on the hull and hidden lines), so
a line looks the same on every headset and screen, in each eye, at any distance. The line pass and the passes
`ToonMeshBake` chains run per view under multiview; `project.godot` turns on `xr/shaders/enabled`, without which
Godot compiles no multiview variants. `tests/toon/toon_xr_gate.gd` renders through `MobileVRInterface` (no
headset) and reads both eyes.

## The gate

`godot/tests/toon/toon_gate.gd` renders on the GPU (not `--headless`) and measures each feature with
a planted control that must fail it: banding against a `StandardMaterial3D` sphere, lines against
the bare frame, creases against a silhouette-only pass, distance reduction against none, the rim
against zero strength, and two identical frames that must not differ. A shader that fails to
compile fails the gate.

`godot/tests/toon/toon_character_gate.gd` runs the capsules on Meta's MHR body (Apache-2.0), fetched at a
pinned v1.2.2 by `tests/toon/fetch_mhr.sh` and never committed. The capsule fit must sit at most half as
far from the surface as a fit to shuffled joints; the face must shade as two tone patches through the
capsules, and must not with the capsules off.

Godot 4 skins in a compute pass, so `BONE_INDICES` and `BONE_WEIGHTS` read as zero in `vertex()`.
`ToonSkeletonProxy` bakes each vertex's top four joints and weights into `CUSTOM0` and `CUSTOM1` instead.

```bash
cd godot && godot --path . --resolution 640x360 --script res://tests/toon/toon_gate.gd
tests/toon/fetch_mhr.sh /tmp/mhr
godot --path . --resolution 640x360 --script res://tests/toon/toon_character_gate.gd -- --mhr=/tmp/mhr
```

### Colour: the ColorChecker in Oklab

`godot/tests/toon/toon_chart_gate.gd` renders the 24-patch ColorChecker Classic through the surface shader and
scores it in Oklab (ΔE_OK, times 100; about 2 is just noticeable). In the lit band each patch must come back as
itself times one exposure, in the shade band as itself times the shade colour, per channel in linear light; the
exposure is fitted on the six neutral patches alone, so any hue or chroma shift shows. Controls: Oklab against
Ottosson's published values, the lit band scored against the next patch, and the shade band scored as if there
were no shade colour, each of which must fail.

### Characters: Hammersley contact sheets

The look is judged on two clothed characters by cafemohka, Marocchino and Mille "Mire" Feuille (Apache-2.0;
the author's summary also asks that they not be used for slander or in offensive contexts), fetched at pinned
commits by `tests/toon/fetch_characters.sh` and never committed. `tests/toon/toon_lookdev.gd` draws one outfit of
each on contact sheets of eight views from Pixal3D's `sphere_hammersley_sequence` (TRELLIS's, offset 0), each
panned and dollied until the subject fills about 94% of its tile: mesh normals over capsules, body and head, with
each view's camera in a JSON sidecar. A ColorChecker stands in every view, at the front of the subject toward the
camera and off to its side, facing the view and lit by the same light (it takes no cast shadow, and the near plane
cuts away anything between it and the camera); a per-channel gain fitted on its neutral patches must bring all 24
within ΔE_OK 2 in every tile, and the same chart scored against the next patch must not. It also asserts that each
character loads and that the capsules take effect; the look itself is for a person to judge.

It draws every variant the two authors ship: Marocchino's four colour sets (Cherry, Blanche, Espresso, Lavender,
with her faces and skin tones spread across them) and her three bikinis, and Mire's shirt and spats, her three
combined outfits, both Fleur dresses and her sweater. Mire's .blend stands six of those pieces 1 to 3 m beside
the figure as a display layout; the fetch puts them back on the figure. Each variant is also posed (arms down and bent, head turned, a leg forward) on its own contact sheet, and no
part of it may leave the box of its posed bones grown by 0.3 m in any view; a garment shoved 1.5 m off the
posed body must fail that. `lookdev-variants.png` puts one row per
variant, capsules on, over the eight views. Dark cloth is the open question the sheets raise: shade times
near-black is black, and lines tinted from the surface vanish on it.

`tests/toon/toon_features_gate.gd` checks every feature above beyond the core, each against a control that must
fail: lightmap channels and ramp rows, the highlight mask, the matcap, the face map against the face's own
normals, material lines against one brush, brush width and colour, the size map, alpha reduction,
over-sampling, angular against pixel width at two resolutions, wireframe against selected edges, the hull with
and without smoothed normals, hidden lines with and without something in front, and bloom.

```bash
godot --path . --resolution 640x360 --script res://tests/toon/toon_features_gate.gd
godot --path . --resolution 1280x480 --script res://tests/toon/toon_xr_gate.gd
tests/toon/fetch_characters.sh /tmp/characters
godot --path . --resolution 960x640 --script res://tests/toon/toon_chart_gate.gd
godot --path . --resolution 512x512 --script res://tests/toon/toon_lookdev.gd -- --characters=/tmp/characters --out=/tmp
```

