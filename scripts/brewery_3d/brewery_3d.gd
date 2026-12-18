# brewery_3d.gd
# 3D BREWERY PROTOTYPE — the first slice of moving the brewery floor to native 3D.
# Builds (in code) a lit brewery room, places the real Blender models (5 BBL
# brewhouse + four 5 BBL fermentors), a walk-up catwalk behind the fermentors,
# the HD-2D player (pixel sprite in 3D) and an orbit camera. Gameplay systems
# (brewing, menus, saves) are not wired here yet — this slice is about feel:
# walking, climbing, the camera, and how the art reads in 3D.
#
# Run: open scenes/brewery_3d.tscn in Godot and press F6 (Run Current Scene).
extends Node3D

const BREWHOUSE_GLB := "res://assets/brewery3d/brewhouse_5bbl.glb"
const FV_GLB := "res://assets/brewery3d/fv_5bbl.glb"

const ROOM := Vector3(16.0, 4.2, 12.0)       # width (x), wall height, depth (z) in metres
const WALL_T := 0.2

# Layout (metres; -z = back wall). Brewhouse back-left, fermentor row back-right
# with the catwalk between the fermentors and the back wall.
const BREWHOUSE_POS := Vector3(-3.6, 0.0, -3.8)
const FV_XS := [0.3, 1.7, 3.1, 4.5]
const FV_Z := -3.9
const DECK_H := 1.45                         # catwalk height (manways ≈ chest height)
const DECK_Z := Vector2(-5.85, -4.45)        # deck back/front edge
const DECK_X := Vector2(-0.4, 5.4)           # deck left/right end
const STAIR_RUN := 1.9                       # horizontal length of the flight

var _walls: Array[MeshInstance3D] = []
var _wall_out: Array[Vector3] = []           # outward normal per wall (for cutaway)
var _rig: Node3D = null

func _ready() -> void:
	_build_environment()
	_build_room()
	_place_equipment()
	_build_catwalk()
	var player := CharacterBody3D.new()
	player.name = "Player3D"
	player.set_script(load("res://scripts/brewery_3d/player_3d.gd"))
	add_child(player)
	player.global_position = Vector3(-1.0, 0.05, 1.5)
	_rig = Node3D.new()
	_rig.name = "CameraRig"
	_rig.set_script(load("res://scripts/brewery_3d/orbit_camera_3d.gd"))
	add_child(_rig)
	_rig.set("target", player)
	player.set("camera_rig", _rig)
	_setup_pixel_view()
	_build_hint()
	_apply_gouache()

# ── Storybook-gouache look ([G]) ─────────────────────────────────────────────
# Paints the room, equipment and the 3D brewer with the gouache toon shader. The
# pixel-art filter fights the painted bands, so it switches off while gouache is on.
func _apply_gouache() -> void:
	if GouacheLook.enabled:
		GouacheLook.apply(_sv)
		_pixel_i = 0
	else:
		GouacheLook.revert(_sv)
		_pixel_i = 1
	_apply_pixel_size()

# ── 3D pixel-art view ────────────────────────────────────────────────────────
# The whole 3D world renders inside a SubViewport at 1/N of the window size and is
# upscaled with NEAREST filtering (hard square pixels), then posterized to a reduced
# palette with a 4×4 ordered (Bayer) dither — the "3D pixel art" look that matches the
# game's pixel sprites + UI. The dither is aligned to the BIG pixels (FRAGCOORD / pix),
# so smooth gradients (lights on the glossy floor) step in a checker, not hard rings.
# [P] cycles the pixel size (off / ×3 / ×4 / ×6).
const PIXEL_SIZES := [1, 3, 4, 6]
const POSTERIZE_SHADER := """
shader_type canvas_item;
uniform float levels = 20.0;
uniform float pix = 3.0;
uniform bool enabled = true;
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
                               3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (enabled) {
		ivec2 p = ivec2(mod(floor(FRAGCOORD.xy / pix), 4.0));
		float t = (BAYER[p.y * 4 + p.x] + 0.5) / 16.0 - 0.5;
		c.rgb = floor(c.rgb * levels + 0.5 + t) / levels;
	}
	COLOR = c;
}
"""
var _pixel_i := 1
var _svc: SubViewportContainer = null
var _sv: SubViewport = null
var _pixel_mat: ShaderMaterial = null

func _setup_pixel_view() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PixelView"
	layer.layer = -1
	add_child(layer)
	_svc = SubViewportContainer.new()
	_svc.stretch = true
	_svc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_svc)
	_sv = SubViewport.new()
	_sv.msaa_3d = Viewport.MSAA_DISABLED
	_sv.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_sv.audio_listener_enable_3d = true
	_svc.add_child(_sv)
	var sh := Shader.new()
	sh.code = POSTERIZE_SHADER
	_pixel_mat = ShaderMaterial.new()
	_pixel_mat.shader = sh
	_svc.material = _pixel_mat
	# Move the whole built 3D world into the low-res viewport (keeps transforms).
	var world := Node3D.new()
	world.name = "World"
	_sv.add_child(world)
	for c in get_children():
		if c is Node3D:
			c.reparent(world)
	_apply_pixel_size()

func _apply_pixel_size() -> void:
	var n: int = PIXEL_SIZES[_pixel_i]
	_svc.stretch_shrink = n
	_pixel_mat.set_shader_parameter("enabled", n > 1)
	_pixel_mat.set_shader_parameter("pix", float(n))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_P:
			_pixel_i = (_pixel_i + 1) % PIXEL_SIZES.size()
			_apply_pixel_size()
		elif k == KEY_G:
			GouacheLook.enabled = not GouacheLook.enabled
			_apply_gouache()
		elif k == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://scenes/title_screen.tscn")

# ── Dollhouse cutaway: hide any wall that sits between the camera and the room ──
func _process(_delta: float) -> void:
	var cam := _sv.get_camera_3d() if _sv else get_viewport().get_camera_3d()
	if cam == null:
		return
	for i in _walls.size():
		var w := _walls[i]
		var to_cam := cam.global_position - w.global_position
		w.visible = _wall_out[i].dot(to_cam) < 0.0

# ── Lighting / environment ───────────────────────────────────────────────────
func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.30, 0.24)
	sky_mat.sky_horizon_color = Color(0.55, 0.47, 0.38)
	sky_mat.ground_bottom_color = Color(0.12, 0.10, 0.08)
	sky_mat.ground_horizon_color = Color(0.40, 0.34, 0.27)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.045, 0.04)
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssr_enabled = true
	env.ssao_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.35
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, 28.0, 0.0)
	sun.light_energy = 0.55
	sun.light_color = Color(1.0, 0.92, 0.80)
	sun.shadow_enabled = true
	add_child(sun)

	# Ceiling LED strips: an emissive bar + a warm point light each.
	var strip_mat := StandardMaterial3D.new()
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(1.0, 0.9, 0.75)
	strip_mat.emission_energy_multiplier = 4.0
	strip_mat.albedo_color = Color(1, 1, 1)
	for z in [-4.0, -0.5, 3.0]:
		for x in [-4.5, 0.5, 5.0]:
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(2.4, 0.05, 0.14)
			bar.mesh = bm
			bar.material_override = strip_mat
			bar.position = Vector3(x, ROOM.y - 0.1, z)
			add_child(bar)
			var l := OmniLight3D.new()
			l.position = Vector3(x, ROOM.y - 0.35, z)
			l.light_color = Color(1.0, 0.88, 0.72)
			l.light_energy = 1.1
			l.omni_range = 7.5
			l.shadow_enabled = (x == 0.5 and z == -0.5)
			add_child(l)

	# One room-sized reflection probe so the polished steel reflects the room.
	var probe := ReflectionProbe.new()
	probe.size = Vector3(ROOM.x, ROOM.y, ROOM.z)
	probe.position = Vector3(0.0, ROOM.y * 0.5, 0.0)
	probe.box_projection = true
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	add_child(probe)

# ── Room: epoxy floor + four walls (with collision) ──────────────────────────
func _build_room() -> void:
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.30, 0.25, 0.18)
	floor_mat.roughness = 0.28
	floor_mat.metallic_specular = 0.6
	_add_box("Floor", Vector3(0, -0.1, 0), Vector3(ROOM.x, 0.2, ROOM.z), floor_mat, true)

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.62, 0.57, 0.50)
	wall_mat.roughness = 0.85
	var hx := ROOM.x * 0.5
	var hz := ROOM.z * 0.5
	var y := ROOM.y * 0.5
	var specs := [
		[Vector3(0, y, -hz - WALL_T * 0.5), Vector3(ROOM.x + WALL_T * 2, ROOM.y, WALL_T), Vector3(0, 0, -1)],
		[Vector3(0, y, hz + WALL_T * 0.5), Vector3(ROOM.x + WALL_T * 2, ROOM.y, WALL_T), Vector3(0, 0, 1)],
		[Vector3(-hx - WALL_T * 0.5, y, 0), Vector3(WALL_T, ROOM.y, ROOM.z), Vector3(-1, 0, 0)],
		[Vector3(hx + WALL_T * 0.5, y, 0), Vector3(WALL_T, ROOM.y, ROOM.z), Vector3(1, 0, 0)],
	]
	for s in specs:
		var mi := _add_box("Wall", s[0], s[1], wall_mat, true)
		_walls.append(mi)
		_wall_out.append(s[2])

## Box mesh (+ optional static collision). Returns the mesh instance.
func _add_box(nm: String, pos: Vector3, size: Vector3, mat: Material, solid: bool, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	if solid:
		var body := StaticBody3D.new()
		body.name = nm + "Body"
		body.position = pos
		body.rotation_degrees = rot_deg
		add_child(body)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		body.add_child(cs)
		body.add_child(mi)
	else:
		mi.position = pos
		mi.rotation_degrees = rot_deg
		add_child(mi)
	return mi

# ── Equipment (real Blender models) ──────────────────────────────────────────
func _place_equipment() -> void:
	var bh := _spawn_model(BREWHOUSE_GLB, BREWHOUSE_POS, "Brewhouse5BBL")
	if bh:
		_add_collider(bh, Vector3(0, 1.0, 0), BoxShape3D.new(), Vector3(3.1, 2.0, 1.0))
		_add_label(bh, "Mash/Lauter", Vector3(-1.02, 2.35, 0))
		_add_label(bh, "Boil/Whirl", Vector3(1.02, 2.35, 0))
	var i := 1
	for x in FV_XS:
		var fv := _spawn_model(FV_GLB, Vector3(x, 0.0, FV_Z), "FV%d" % i)
		if fv:
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.44
			cyl.height = 2.5
			_add_collider(fv, Vector3(0, 1.25, 0), cyl, Vector3.ZERO)
			_add_label(fv, "FV %d" % i, Vector3(0, 2.85, 0))
		i += 1

func _spawn_model(path: String, pos: Vector3, nm: String) -> Node3D:
	if not ResourceLoader.exists(path):
		push_warning("[Brewery3D] missing model " + path)
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate() as Node3D
	inst.name = nm
	add_child(inst)
	inst.global_position = pos
	return inst

func _add_collider(parent: Node3D, offset: Vector3, shape: Shape3D, box_size: Vector3) -> void:
	if shape is BoxShape3D:
		(shape as BoxShape3D).size = box_size
	var body := StaticBody3D.new()
	body.position = offset
	parent.add_child(body)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)

func _add_label(parent: Node3D, text: String, offset: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.position = offset
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 48
	l.pixel_size = 0.004
	l.outline_size = 10
	l.modulate = Color(1, 0.96, 0.88)
	l.no_depth_test = false
	parent.add_child(l)

# ── Catwalk: grated deck behind the fermentors + stair flight + railings ─────
func _build_catwalk() -> void:
	var grate := StandardMaterial3D.new()
	grate.albedo_color = Color(0.42, 0.43, 0.44)
	grate.metallic = 0.8
	grate.roughness = 0.45
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.75, 0.76, 0.77)
	steel.metallic = 1.0
	steel.roughness = 0.25
	var safety := StandardMaterial3D.new()
	safety.albedo_color = Color(0.95, 0.72, 0.08)
	safety.roughness = 0.5

	var dx := DECK_X.y - DECK_X.x
	var dz := DECK_Z.y - DECK_Z.x
	var cx := (DECK_X.x + DECK_X.y) * 0.5
	var cz := (DECK_Z.x + DECK_Z.y) * 0.5
	# deck plate (walkable)
	_add_box("CatwalkDeck", Vector3(cx, DECK_H - 0.04, cz), Vector3(dx, 0.08, dz), grate, true)
	# yellow nosing strip along the front edge
	_add_box("CatwalkNosing", Vector3(cx, DECK_H + 0.002, DECK_Z.y - 0.03), Vector3(dx, 0.01, 0.05), safety, false)
	# support posts
	for x in [DECK_X.x + 0.05, cx, DECK_X.y - 0.05]:
		for z in [DECK_Z.x + 0.05, DECK_Z.y - 0.05]:
			_add_box("CatwalkPost", Vector3(x, DECK_H * 0.5, z), Vector3(0.07, DECK_H, 0.07), steel, false)

	# stair flight going DOWN toward +x from the right end of the deck
	var rise := DECK_H
	var run := STAIR_RUN
	var steps := 8
	for s in steps:
		var t := float(s) / float(steps)
		var x := DECK_X.y + run * (t + 0.5 / steps)
		var h := rise * (1.0 - t) - rise / steps * 0.5
		_add_box("Step", Vector3(x, h, cz), Vector3(run / steps + 0.02, 0.05, dz - 0.1), grate, false)
	# invisible ramp collision under the treads (smooth climb)
	var slope := atan2(rise, run)
	var ramp_len := sqrt(rise * rise + run * run)
	var ramp := StaticBody3D.new()
	ramp.name = "StairRamp"
	ramp.position = Vector3(DECK_X.y + run * 0.5, rise * 0.5 - 0.05, cz)
	ramp.rotation = Vector3(0, 0, -slope)
	add_child(ramp)
	var rcs := CollisionShape3D.new()
	var rsh := BoxShape3D.new()
	rsh.size = Vector3(ramp_len, 0.1, dz - 0.1)
	rcs.shape = rsh
	ramp.add_child(rcs)

	# railings: front edge (toward the tanks) + left end; stair handrails both sides
	_rail_run(Vector3(DECK_X.x, DECK_H, DECK_Z.y), Vector3(DECK_X.y, DECK_H, DECK_Z.y), steel)
	_rail_run(Vector3(DECK_X.x, DECK_H, DECK_Z.x), Vector3(DECK_X.x, DECK_H, DECK_Z.y), steel)
	for z in [DECK_Z.x + 0.03, DECK_Z.y - 0.03]:
		_rail_run(Vector3(DECK_X.y, DECK_H, z), Vector3(DECK_X.y + run, 0.0, z), steel)

## A guard rail from a → b (both at walking-surface height): posts, mid + top rail,
## and a thin invisible wall so the player can't step off.
func _rail_run(a: Vector3, b: Vector3, mat: Material) -> void:
	var seg := b - a
	var n := maxi(1, int(ceil(Vector2(seg.x, seg.z).length() / 1.2)))
	for i in n + 1:
		var p := a + seg * (float(i) / float(n))
		_add_box("RailPost", p + Vector3(0, 0.53, 0), Vector3(0.045, 1.06, 0.045), mat, false)
	for hgt in [0.55, 1.05]:
		var mid := (a + b) * 0.5 + Vector3(0, hgt, 0)
		var flat := Vector2(seg.x, seg.z).length()
		var bar := _add_box("Rail", mid, Vector3(seg.length(), 0.04, 0.04), mat, false)
		bar.rotation = Vector3(0, -atan2(seg.z, seg.x), atan2(seg.y, flat))
	# invisible stop wall along the rail
	var body := StaticBody3D.new()
	body.position = (a + b) * 0.5 + Vector3(0, 0.6, 0)
	body.rotation = Vector3(0, -atan2(seg.z, seg.x), atan2(seg.y, Vector2(seg.x, seg.z).length()))
	add_child(body)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(seg.length(), 1.2, 0.08)
	cs.shape = sh
	body.add_child(cs)

func _build_hint() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var l := Label.new()
	l.text = "3D PROTOTYPE   WASD / stick move · Shift / LB run · Right-drag or right stick orbit & tilt · Wheel / D-pad zoom · Space = side view · 1-5 = body type · G = gouache look on/off · P = pixel size · Esc = title screen"
	l.position = Vector2(12, 10)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(1, 0.95, 0.85))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 4)
	layer.add_child(l)
