# brewery_exterior.gd — the brewery as seen from outside (outside.tscn).
# Builds the exterior as 3D block-out geometry (ExteriorBuilder) and renders it
# ONCE through the game's sprite projection — 30° ortho, heights ×0.739, floor 1:1
# at 54.7 px/m — in three passes that share one framing:
#   day    → Sprite2D on the building footprint (z 6, over the player). The game's
#            CanvasModulate day/night tint darkens it like everything else.
#   shadow → black ground-shadow mask (render layer 2) → soft dark Sprite2D at z 4,
#            under the player. Real-time shadows can't land on a transparent
#            ground in the Compatibility renderer, so the ground shadow is
#            projected geometry; shadows ON the building are real.
#   night  → separate world: dark, glowing windows, lit lamp bulbs, warm spill.
#            Shown ADDITIVELY on its own CanvasLayer (outside the tint) and faded
#            in by the hour, so windows glow when the yard goes dark.
# Rebuilds when the footprint (SiteGrid squares) or the style (GameManager.bar_style —
# the exterior always matches the taproom) changes. Also hides the old flat
# placeholder roof/labels and adds collision for parts that stick out past the
# footprint (taproom cross-gable, porticos, docks).
extends Node2D
class_name BreweryExterior

const PXM := 54.7
const ZSQ := 0.739
const EL := 0.5235988             # 30° camera elevation
const MAX_TEX := 4096
const BUILDING := "brewery"
const SUN_DIR := Vector3(40, -60, -60)   # keep in sync with ExteriorBuilder.SUN_OFF
const SHADOW_ALPHA := 0.34

## What this node draws: "brewery" (footprint from ExpansionDefs + SiteGrid
## squares) or an outbuilding ("malt_house" / "pelletizer" / "sour_warehouse" / "distillery") on
## `footprint`. The sour warehouse grows with its SiteGrid bays (east / west).
@export var kind: String = "brewery"
## Identity options for outbuildings (see ExteriorBuilder: roof, color, props, blade, smoke).
@export var id_flags: Dictionary = {}
## World-px footprint for outbuildings (ignored for the brewery).
@export var footprint: Rect2 = Rect2()

## Testing hook: >= 0 forces the night glow strength (0 = day, 1 = full night).
var night_override: float = -1.0
## Off when the building is a backdrop (your FEST): that place looks after its own camera.
var drive_camera := true

var _world_day: World3D
var _world_night: World3D
var _vp_day: SubViewport
var _vp_shadow: SubViewport
var _vp_night: SubViewport
var _day_root: Node3D
var _night_root: Node3D
var _cams: Array[Camera3D] = []
var _sprite: Sprite2D
var _shadow: Sprite2D
var _glow_layer: CanvasLayer
var _glow: Sprite2D
var _bodies: Node2D
var _pending := false
## Kiln smoke for farm outbuildings: soft puffs from the malt kiln vent / the oast
## cowl, only while that building has a batch in progress (not when it's done
## and waiting to be collected). `smoke_override` >= 0 forces it for testing.
var _smoke: CPUParticles2D
var smoke_override: int = -1
## Frames left to keep the 3D renders live after a rebuild. UPDATE_ONCE is NOT
## reliable here: when you walk out of the brewery the scene change swallows the
## single render and the sprites stay blank, so render a few frames, then freeze.
const RENDER_FRAMES := 6

## Outside camera: pulled well back from the indoor zoom so the yard reads like
## the exterior mock-ups (whole barn, roof name, farm buildings in one view) and
## outside feels different from inside. Wheel / D-pad up-down zoom on top, kept
## between visits. Only the brewery's Exterior node drives this.
const OUTSIDE_ZOOM := 0.42
## Look a little north of the player: buildings rise up-screen from their
## footprints, so this keeps roofs (and the painted brewery name) in view.
const OUTSIDE_LOOK_UP := 170.0
const USER_ZOOM_STEP := 1.15
const USER_ZOOM_MIN := 0.7      # → 0.35 (whole site)
const USER_ZOOM_MAX := 2.0      # → 1.0 (the old close-up)
static var user_zoom := 1.0
var _cam_snapped := false
var _render_frames := 0

func _ready() -> void:
	z_index = 6                    # over the player (z 5): the building hides you when you walk behind it
	_world_day = World3D.new()
	_world_night = World3D.new()
	_vp_day = _make_vp("ExteriorDay", _world_day)
	_vp_shadow = _make_vp("ExteriorShadow", _world_day)
	_vp_night = _make_vp("ExteriorNight", _world_night)
	_shadow = Sprite2D.new()
	_shadow.name = "ExteriorShadow"
	_shadow.z_as_relative = false
	_shadow.z_index = 4            # on the ground, under the player
	_shadow.modulate = Color(0.04, 0.06, 0.10, SHADOW_ALPHA)
	add_child(_shadow)
	_sprite = Sprite2D.new()
	_sprite.name = "ExteriorSprite"
	add_child(_sprite)
	_glow_layer = CanvasLayer.new()
	_glow_layer.name = "ExteriorGlow"
	_glow_layer.layer = 1
	_glow_layer.follow_viewport_enabled = true
	add_child(_glow_layer)
	_glow = Sprite2D.new()
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add_mat
	_glow.visible = false
	_glow_layer.add_child(_glow)
	_bodies = Node2D.new()
	_bodies.name = "ExteriorCollision"
	add_child(_bodies)
	var grid = get_node_or_null("/root/SiteGrid")
	if kind in ["brewery", "sour_warehouse"] and grid and grid.has_signal("changed"):
		grid.changed.connect(_queue_rebuild)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("bar_style_changed"):
		gm.bar_style_changed.connect(func(_s): _queue_rebuild())
	_queue_rebuild()

func _make_vp(n: String, w: World3D) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = n
	vp.transparent_bg = true
	vp.world_3d = w
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	return vp

func _queue_rebuild() -> void:
	if _pending:
		return
	_pending = true
	call_deferred("_rebuild")

func _style() -> String:
	var gm = get_node_or_null("/root/GameManager")
	var s: String = str(gm.bar_style) if gm else "rustic"
	return s if ExteriorStyles.STYLES.has(s) else "rustic"

func _brewery_name() -> String:
	var gm = get_node_or_null("/root/GameManager")
	return str(gm.brewery_name) if gm else "Liquid Bliss"

func _squares() -> Dictionary:
	var out := {}
	var grid = get_node_or_null("/root/SiteGrid")
	if grid == null or not grid.has_method("claimed_squares"):
		return out
	for c in grid.claimed_squares(BUILDING):
		out[c] = String(grid.square_wall_look(BUILDING, c))
	return out

## Floor colours of the squares with no walls yet: they have no roof, so you see in.
func _open_floors() -> Dictionary:
	var out := {}
	var grid = get_node_or_null("/root/SiteGrid")
	if grid:
		for c in grid.claimed_squares(BUILDING):
			out[c] = ExpansionDefs.floor_color(grid.square_floor(BUILDING, c))
	return out

# ── day/night ───────────────────────────────────────────────────────────────
## 0 in daylight → 1 at full night, from the same hour→tint curve the game uses.
func night_factor() -> float:
	if night_override >= 0.0:
		return night_override
	var dnc = get_node_or_null("/root/DayNightCycle")
	if dnc == null or not dnc.has_method("night_amount"):
		return 0.0
	return float(dnc.night_amount())   # 0 when the game's tint is off, so we stay in daylight with it

func _player_camera() -> Camera2D:
	var pm = get_node_or_null("/root/PlayerMover")
	var cam = pm.camera if pm else null
	if cam is Camera2D and is_instance_valid(cam) and (cam as Camera2D).is_current():
		return cam
	return null

func _drive_outside_zoom(dt: float) -> void:
	var cam := _player_camera()
	if cam == null:
		return
	# On the farm the camera leans in so the crop tiles are big enough to work
	# (user 12-13: "when player goes over to the farming area have the game zoom in").
	var on_farm := _player_on_farm(cam)
	var target := Vector2.ONE * OUTSIDE_ZOOM * user_zoom * (FARM_ZOOM_MULT if on_farm else 1.0)
	var look_up: float = FARM_LOOK_UP if on_farm else OUTSIDE_LOOK_UP
	if not _cam_snapped:
		cam.zoom = target          # arrive already pulled back, no zoom-out swoop
		cam.offset = Vector2(0.0, -look_up)
		_cam_snapped = true
	else:
		var k := clampf(dt * (3.0 if on_farm != _was_on_farm else 10.0), 0.0, 1.0)
		cam.zoom = cam.zoom.lerp(target, k)
		cam.offset = cam.offset.lerp(Vector2(0.0, -look_up), k)
		if cam.zoom.distance_to(target) < 0.005:
			_was_on_farm = on_farm

## Farm zoom: the farm tiles are flat ground, so no need to look up for roofs.
const FARM_ZOOM_MULT := 2.0
const FARM_LOOK_UP := 30.0
## How far past the outermost farm tile still counts as "on the farm" (px).
const FARM_MARGIN := 90.0
var _was_on_farm := false
var _farm_rect := Rect2()
var _farm_rect_age := 99.0

func _player_on_farm(cam: Camera2D) -> bool:
	var pm = get_node_or_null("/root/PlayerMover")
	var player: Node2D = pm.player as Node2D if pm and is_instance_valid(pm.get("player")) else cam.get_parent() as Node2D
	if player == null:
		return false
	_farm_rect_age += get_process_delta_time()
	if _farm_rect_age > 1.0:          # tiles can be added any time — refresh once a second
		_farm_rect_age = 0.0
		_farm_rect = Rect2()
		var fs = get_node_or_null("/root/FarmState")
		if fs and fs.has_method("cell_count"):
			for i in int(fs.cell_count()):
				var r: Rect2 = fs.tile_world_rect(i)
				_farm_rect = r if _farm_rect.size == Vector2.ZERO else _farm_rect.merge(r)
	if _farm_rect.size == Vector2.ZERO:
		return false
	return _farm_rect.grow(FARM_MARGIN).has_point(player.global_position)

func _unhandled_input(event: InputEvent) -> void:
	if kind != "brewery":
		return
	var dir := 0
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: dir = 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: dir = -1
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_DPAD_UP: dir = 1
		elif event.button_index == JOY_BUTTON_DPAD_DOWN: dir = -1
	if dir == 0 or get_tree().paused or get_viewport().gui_get_focus_owner() != null:
		return
	if _player_camera() == null:
		return
	user_zoom = clampf(user_zoom * pow(USER_ZOOM_STEP, dir), USER_ZOOM_MIN, USER_ZOOM_MAX)
	get_viewport().set_input_as_handled()

func _process(_dt: float) -> void:
	if kind == "brewery" and drive_camera:
		_drive_outside_zoom(_dt)
	if _render_frames > 0:
		_render_frames -= 1
		if _render_frames == 0:
			for vp in [_vp_day, _vp_shadow, _vp_night]:
				vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var f := night_factor()
	_glow.visible = f > 0.01
	_glow.modulate = Color(1, 1, 1, f)
	_shadow.modulate.a = SHADOW_ALPHA * (1.0 - f)
	if _smoke:
		if kind == "sour_warehouse":
			_apply_plume()
		else:
			_smoke.emitting = _batch_running()

## Sour warehouse: what's coming out of the coolship loft's louvres.
##   "steam" — hot wort just knocked out into the coolship (its first night)
##   "cave"  — the cave air line is blowing: cool damp mist spills out the slats
##   ""      — nothing
func sour_plume() -> String:
	if smoke_override >= 0:
		return "steam" if smoke_override == 1 else ""
	var ss = get_node_or_null("/root/SaveSystem")
	var d: Dictionary = ss.get_pending_coolship_data() if ss and ss.has_method("get_pending_coolship_data") else {}
	var tm = get_node_or_null("/root/TimeManager")
	if not (d.get("current_batch", {}) as Dictionary).is_empty() and tm:
		if tm.total_day_count() - int(d.get("cool_start_day", 0)) < 1:
			return "steam"
	var al = get_node_or_null("/root/CaveAirline")
	if al and al.has_method("is_active") and al.is_active():
		return "cave"
	return ""

var _plume_mode := "-"
func _apply_plume() -> void:
	var mode := sour_plume()
	if mode == _plume_mode or _smoke == null:
		return
	_plume_mode = mode
	_smoke.emitting = mode != ""
	if mode == "":
		return
	var base := Color.html("#f4f4f2") if mode == "steam" else Color.html("#b9cbd8")
	var a := 0.62 if mode == "steam" else 0.32
	var ramp := Gradient.new()
	ramp.set_color(0, Color(base.r, base.g, base.b, 0.0))
	ramp.set_color(1, Color(base.r, base.g, base.b, 0.0))
	ramp.add_point(0.12, Color(base.r, base.g, base.b, a))
	ramp.add_point(0.55, Color(base.r, base.g, base.b, a * 0.55))
	_smoke.color_ramp = ramp
	# steam billows up; cave air is heavy and rolls off the roof
	_smoke.amount = 26 if mode == "steam" else 14
	_smoke.lifetime = 4.5
	_smoke.scale_amount_min = 1.4 if mode == "steam" else 1.1
	_smoke.scale_amount_max = 2.1 if mode == "steam" else 1.6
	_smoke.direction = Vector2(0.15, -1.0) if mode == "steam" else Vector2(0.5, 0.6)
	_smoke.gravity = Vector2(6.0, -6.0) if mode == "steam" else Vector2(4.0, 10.0)
	_smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_smoke.emission_rect_extents = Vector2(60.0, 4.0)

## True while this outbuilding has a batch working (busy and not yet ready).
func _batch_running() -> bool:
	if smoke_override >= 0:
		return smoke_override == 1
	if kind == "distillery":                 # a wisp of steam on the day it's been run
		var ds = get_node_or_null("/root/DistilleryState")
		return ds != null and ds.last_run_day == ds.today()
	var names: Array = ["MaltHouseState"] if kind == "malt_house" else ["PelletizerState", "PelletPressState"]
	for n in names:
		var s = get_node_or_null("/root/" + n)
		if s and s.has_method("is_busy") and s.is_busy() and not (s.has_method("is_ready") and s.is_ready()):
			return true
	return false

func _ensure_smoke(at: Vector2) -> void:
	if _smoke == null:
		_smoke = CPUParticles2D.new()
		_smoke.name = "KilnSmoke"
		_smoke.z_index = 1                       # just over the building sprite
		_smoke.amount = 16
		_smoke.lifetime = 3.6
		_smoke.preprocess = 3.6
		_smoke.texture = _puff_texture()
		_smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		_smoke.emission_sphere_radius = 5.0
		_smoke.direction = Vector2(0.25, -1.0)
		_smoke.spread = 14.0
		_smoke.initial_velocity_min = 20.0
		_smoke.initial_velocity_max = 32.0
		_smoke.gravity = Vector2(9.0, -4.0)        # drifts east on the breeze
		_smoke.damping_min = 2.0
		_smoke.damping_max = 4.0
		_smoke.angle_min = -180.0
		_smoke.angle_max = 180.0
		_smoke.angular_velocity_min = -12.0
		_smoke.angular_velocity_max = 12.0
		_smoke.scale_amount_min = 0.55
		_smoke.scale_amount_max = 0.85
		var sc := Curve.new()
		sc.add_point(Vector2(0.0, 0.35)); sc.add_point(Vector2(1.0, 1.7))
		_smoke.scale_amount_curve = sc
		var base := Color.html("#dfe3d6") if kind == "pelletizer" else Color.html("#eee3cb")   # hop kiln greyer-green, malt kiln toasty
		var ramp := Gradient.new()
		ramp.set_color(0, Color(base.r, base.g, base.b, 0.0))
		ramp.set_color(1, Color(base.r, base.g, base.b, 0.0))
		ramp.add_point(0.12, Color(base.r, base.g, base.b, 0.6))
		ramp.add_point(0.55, Color(base.r, base.g, base.b, 0.35))
		_smoke.color_ramp = ramp
		_smoke.emitting = false
		add_child(_smoke)
	_smoke.global_position = at

static var _puff_tex: GradientTexture2D
static func _puff_texture() -> GradientTexture2D:
	if _puff_tex:
		return _puff_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.7))
	_puff_tex = GradientTexture2D.new()
	_puff_tex.gradient = g
	_puff_tex.fill = GradientTexture2D.FILL_RADIAL
	_puff_tex.fill_from = Vector2(0.5, 0.5)
	_puff_tex.fill_to = Vector2(1.0, 0.5)
	_puff_tex.width = 64
	_puff_tex.height = 64
	return _puff_tex

# ── build + render ──────────────────────────────────────────────────────────
func _rebuild() -> void:
	_pending = false
	_hide_placeholders()
	for r in [_day_root, _night_root]:
		if r:
			r.queue_free()
	for c in _cams:
		c.queue_free()
	_cams.clear()

	var outbuilding := kind != "brewery"
	var base: Rect2 = footprint if outbuilding else ExpansionDefs.outside_base(BUILDING)
	if kind == "sour_warehouse":
		var grid = get_node_or_null("/root/SiteGrid")
		if grid and grid.has_method("outside_building_footprint"):
			var fp: Rect2 = grid.outside_building_footprint("sour")
			if fp.has_area():
				base = fp
		_plume_mode = "-"
	var style := _style(); var nm := _brewery_name()
	var sq := {} if outbuilding else _squares()

	# day world: building + ground-shadow mask (layer 2)
	_day_root = Node3D.new()
	_day_root.name = "ExteriorDayWorld"
	_vp_day.add_child(_day_root)
	var day_geo := _scaled_root(_day_root)
	var b := ExteriorBuilder.new()
	if outbuilding:
		b.build_outbuilding(day_geo, style, kind, base, false, id_flags)
	else:
		b.open_floors = _open_floors()
		b.build(day_geo, style, nm, base, sq, false)
	if BreweryVenue.snow_today(self) > 0.0:
		_snow_on_roofs(day_geo)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color.html("#fff1dc")
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.6
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 400.0
	sun.basis = Basis.looking_at(SUN_DIR.normalized(), Vector3.UP)
	_day_root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color.html("#cfdcea")
	fill.light_energy = 0.15
	fill.basis = Basis.looking_at(Vector3(-40, -30, -60).normalized(), Vector3.UP)
	_day_root.add_child(fill)
	_day_root.add_child(_env(Color.html("#dfeaf5"), 0.38))

	# night world: same building, dark, with glowing glass + lamps
	_night_root = Node3D.new()
	_night_root.name = "ExteriorNightWorld"
	_vp_night.add_child(_night_root)
	var night_geo := _scaled_root(_night_root)
	if outbuilding:
		ExteriorBuilder.new().build_outbuilding(night_geo, style, kind, base, true, id_flags)
	else:
		var nb := ExteriorBuilder.new()
		nb.open_floors = _open_floors()
		nb.build(night_geo, style, nm, base, sq, true)
	_night_root.add_child(_env(Color.html("#141826"), 0.05))

	# framing (in "screen metres": x, and ground-z shifted north by projected height)
	var lift := b.max_h * ZSQ * cos(EL)
	var left := minf(b.min_x, b.min_x) - 1.5
	var right := b.max_x + 1.5 + b.max_h * ExteriorBuilder.SUN_OFF.x   # room for the shadow to the east
	var top := b.min_z - lift - 1.0
	var bottom := b.max_z + 1.0
	var w_m := right - left; var h_m := bottom - top
	var k := minf(1.0, float(MAX_TEX) / (maxf(w_m, h_m) * PXM))
	var size := Vector2i(ceili(w_m * PXM * k), ceili(h_m * PXM * k))
	var cx := (left + right) / 2.0; var cz := (top + bottom) / 2.0
	_frame_cam(_vp_day, cx, cz, h_m, 1)
	_frame_cam(_vp_shadow, cx, cz, h_m, 2)
	_frame_cam(_vp_night, cx, cz, h_m, 1)
	var pos := base.position + Vector2(cx, cz) * PXM
	for pair in [[_vp_day, _sprite], [_vp_shadow, _shadow], [_vp_night, _glow]]:
		var vp: SubViewport = pair[0]; var spr: Sprite2D = pair[1]
		vp.size = size
		spr.texture = vp.get_texture()
		spr.scale = Vector2.ONE / k
		spr.global_position = pos
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_render_frames = RENDER_FRAMES   # see _process: UPDATE_ONCE gets used up during a scene change
	_glow.position = pos             # glow layer follows the viewport: world coords
	if outbuilding:
		# vent/cowl top projected the game's way: ground z shifted north by height × 0.739 × cos30
		var v: Vector3 = b._vent
		_ensure_smoke(base.position + Vector2(v.x, v.z - v.y * ZSQ * cos(EL)) * PXM)

	if not outbuilding:
		_stand_roof_tanks(b, base)

	for c in _bodies.get_children():
		c.queue_free()
	for r in b.collisions:
		var body := StaticBody2D.new()
		var cs := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = r.size
		cs.shape = shape
		body.add_child(cs)
		_bodies.add_child(body)
		body.global_position = r.get_center()

## The steel decks on the reinforced roof squares, and the big tanks standing on them (RoofTank).
func _stand_roof_tanks(b: ExteriorBuilder, base: Rect2) -> void:
	var old := get_node_or_null("RoofTanks")
	if old:
		remove_child(old)
		old.queue_free()
	var grid = get_node_or_null("/root/SiteGrid")
	if grid == null or grid.tank_roofs.get(BUILDING, {}).is_empty():
		return
	var all := Node2D.new()
	all.name = "RoofTanks"
	add_child(all)
	var spots := {}
	for c in grid.building_squares(BUILDING):
		if grid.is_tank_roof(BUILDING, c):
			var r: Rect2 = grid.out_cell_rect(c)
			spots[c] = r.get_center() - Vector2(0, b.roof_over(c) * ZSQ * cos(EL) * PXM)
	var order: Array = spots.keys()
	order.sort_custom(func(p, q): return p.y < q.y)
	for c in order:
		var deck := Sprite2D.new()
		deck.texture = load("res://assets/tanks/outdoor/deck.png")
		deck.scale = Vector2(0.5, 0.5)
		all.add_child(deck)
		deck.global_position = spots[c]
	var tanks: Array = RoofTank.on_roof(self).filter(func(t): return spots.has(t["square"]))
	tanks.sort_custom(func(p, q): return p["square"].y < q["square"].y)
	for t in tanks:
		var s := RoofTank.top(t["kind"], RoofTank.height_of(t["bbl"]), t["k"])
		all.add_child(s)
		s.global_position = spots[t["square"]]

## A snow day: white on everything that faces up (roofs, sills, porch tops, shrubs).
func _snow_on_roofs(geo: Node3D) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/roof_snow.gdshader")
	for mi in geo.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).layers & 1:      # not the ground-shadow mask
			(mi as MeshInstance3D).material_overlay = m

func _scaled_root(parent: Node3D) -> Node3D:
	var root := Node3D.new()
	root.scale = Vector3(1.0, ZSQ, 2.0)   # the game's height squash + depth stretch (floor 1:1)
	parent.add_child(root)
	return root

func _env(col: Color, energy: float) -> WorldEnvironment:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = col
	env.ambient_light_energy = energy
	var we := WorldEnvironment.new()
	we.environment = env
	return we

func _frame_cam(vp: SubViewport, cx: float, cz: float, h_m: float, mask: int) -> void:
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = h_m
	cam.near = 1.0
	cam.far = 600.0
	cam.cull_mask = mask
	vp.add_child(cam)
	var target := Vector3(cx, 0.0, cz * 2.0)       # a ground point, in the scaled world
	cam.look_at_from_position(target + Vector3(0.0, sin(EL), cos(EL)) * 200.0, target, Vector3.UP)
	cam.current = true
	_cams.append(cam)

## The flat stand-ins this replaces: the brown roof, its labels, and the coloured
## wall/floor rects BuildingSync draws for expansion squares (their collision stays).
func _hide_placeholders() -> void:
	var bld := get_parent()
	if bld == null:
		return
	if kind != "brewery":
		# farm outbuilding: the flat box, its labels and the old side-door marker
		for n in ["V", "L", "L2", "DoorVisual"]:
			var c = bld.get_node_or_null(n)
			if c is CanvasItem:
				(c as CanvasItem).visible = false
		return
	for n in ["Roof", "BldName", "BldBrewSide", "BldTapSide"]:
		var c = bld.get_node_or_null(n)
		if c is CanvasItem:
			(c as CanvasItem).visible = false
	var sync = bld.get_node_or_null("BuildingSync")
	if sync:
		for ch in sync.find_children("*", "ColorRect", true, false):
			(ch as CanvasItem).visible = false
