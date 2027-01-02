# fermentor_tank.gd — Attach to a StaticBody2D fermentation vessel in the scene
extends StaticBody2D
class_name FermentorTank

signal fermentation_complete(tank)
signal d_rest_ready(tank)
signal yeast_harvested(tank)

enum FermentorState { EMPTY, FERMENTING, D_REST, COLD_CRASH, CONDITIONING, READY, CLEANING, FILTERING }

# ─── Skill Tree Bonuses (Cellar* families) ────────────────────────────────
# Same pattern as canning_run.gd's Packaging wiring.
func _skill_percent(tree_key: String, branch_name: String) -> float:
	return SkillTreeDatabase.max_effect(tree_key, branch_name, "percent", SkillTreeProgress.unlocked)

## Rolls a tree's QUALITY branch chance. Returns true on a proc.
func _roll_quality(tree_key: String) -> bool:
	var chance: float = _skill_percent(tree_key, "QUALITY") / 100.0
	return chance > 0.0 and randf() < chance

@export var tank_id: int    = 0
@export var capacity_bbl: float = 15.0   # smallest STANDARD FV is now 15 BBL
@export var is_clean: bool  = true
## CIP spray device (Sinner's mechanical axis). "static" = long floor time,
## "gammajet" = rotary, shorter floor + better coverage. Upgradeable later.
@export var cip_sprayball: String = "static"

## Tank footprint (= diameter) in tiles, total height and cone length in feet.
## These drive the shared VesselSilhouette (footprint collision + tank look + the
## walk-behind window). Bigger tanks set larger values (see spec §2–3).
@export var footprint_tiles: float = 1.33   # 15 BBL default (ø4ft)
@export var height_ft: float = 11.0
@export var cone_drop_ft: float = 3.5
## Tank-farm mode: this FV's cylinder sits on the outdoor roof deck, so in the
## cellar only its CONE hangs from the ceiling. Renders the ceiling_cone look and
## drops player collision (you walk under it). All tank BEHAVIOUR is unchanged.
@export var ceiling_mount: bool = false
## "vertical" (normal/stubby) or "horizontal" (lager tank). For horizontal,
## footprint_tiles encodes the tank LENGTH and height_ft the diameter.
@export var orientation: String = "vertical"
## "normal" | "stubby" | "horizontal" — used for labels + clarity (spec §4).
@export var tank_form: String = "normal"

## Local Y of the floor contact (feet). Set by _apply_footprint().
var _feet_local_y: float = 40.0
var _hole_mat: ShaderMaterial = null
var _cached_player: Node2D = null

## ── Horizontal-tank stacking ────────────────────────────────────────────────
## Horizontal lager tanks can be dropped ON one another to build a shared-footprint
## rack going up. `stack_below_id` = the tank_id of the tank directly beneath this
## one (-1 = sitting on the floor / not stacked). The runtime ref is relinked on load.
var stack_below_id: int = -1
var _stack_below: FermentorTank = null

func _ready() -> void:
	# Ensure this tank is in the group so sleep fast-forward can find it
	if not is_in_group("fermentor_tanks"):
		add_to_group("fermentor_tanks")
	_apply_footprint()
var custom_name: String = ""  # Player-assigned name (empty = default "FV #X")

# ─── Footprint / body / walk-behind (shared VesselSilhouette) ────────────────

## True floor rect the tank occupies (for placement/spacing).
func footprint_rect_global() -> Rect2:
	return VesselSilhouette.footprint_rect_global(self, footprint_tiles, _feet_local_y)

## Build the cylindroconical silhouette, base collider, floor pad, and window material.
## Re-callable (idempotent) after load/resize.
func _apply_footprint() -> void:
	if ceiling_mount:
		var rc := VesselSilhouette.build(self, {
			"style": "ceiling_cone",
			"footprint_tiles": footprint_tiles,
			"cone_len_ft": maxf(cone_drop_ft + 3.0, 6.0),
			"body_color": Color(0.62, 0.65, 0.70),
		})
		_feet_local_y = rc["feet_local_y"]
		_hole_mat = rc["hole_mat"]
		collision_layer = 0                     # hangs from the ceiling — walk under it
		return
	var r := VesselSilhouette.build(self, {
		"footprint_tiles": footprint_tiles,
		"height_ft": height_ft,
		"cone_drop_ft": cone_drop_ft,
		"orientation": orientation,
		"top_manway": capacity_bbl <= 5.0,   # nano 5 BBL FV → prominent top manway
		"raised_manway": capacity_bbl <= 5.0,  # …on a raised collar/neck (not flush)
		"side_manway": capacity_bbl > 5.0,   # 15 BBL+ → oval side manway (faces south)
	})
	_feet_local_y = r["feet_local_y"]
	_hole_mat = r["hole_mat"]
	if _uses_art():
		_apply_art()
	_ensure_cip_arm()
	TankFloor.fit_reach(self, get_node_or_null("FermentorInteractArea") as Area2D)

# ─── Facing (rows back to back) ──────────────────────────────────────────────

## Which side its front (manway, valves) is on: "south" shows the front, "north" the
## back. Turned with R / Y while placing it.
@export var facing: String = "south"

func set_facing(f: String) -> void:
	facing = "north" if f == "north" else "south"
	if _uses_art():
		_apply_art()

## Turn it around (VesselMoveManager calls this on R / pad Y).
func rotate_front_cw() -> void:
	set_facing("south" if facing == "north" else "north")

## The tank as E finds it: its footprint, not its tall body.
func interaction_rect() -> Rect2:
	return TankFloor.reach_rect(stack_base()) if not ceiling_mount else Rect2()

## The rendered unitank HAS its own CIP arm (left side, blue valve, spout pointing
## down) and a cone dump valve. Those are the hook-up points — no drawn arm.
## { port, outlet } in tank-local coords, from the render's meta; {} = no art.
func art_cip_ports() -> Dictionary:
	var m := _art_meta()
	if m.is_empty():
		return {}
	return { "port": _art_px_to_local(TankView.side_px(m, _v2(m.cip_port))), "outlet": _art_px_to_local(_v2(m.dump)) }

## Inside shape (metres) + projection to tank-local px, for CipTankFx ({} = no render).
func cip3d_frame() -> Dictionary:
	var c3 = _art_meta().get("cip3d", null)
	if not (c3 is Dictionary):
		return {}
	return { "geo": TankView.geo(_art_meta()), "o": _art_px_to_local(_v2(c3.o)), "s": 0.5 * _art_k() }

## Key in CipSupplies.active_cips (BBTs use their own offset range).
func cip_reg_id() -> int:
	return tank_id

## Where the tank's bottom valve (the clickable square) sits: on a rendered tank,
## the dump valve at the bottom of the cone (user 12-14: "show it's a valve").
func art_valve_local() -> Vector2:
	var m := _art_meta()
	if m.is_empty() or not m.has("dump"):
		return Vector2(0, 40)
	return _art_px_to_local(_v2(m.dump))

func _seat_front_valve() -> void:
	var v := get_node_or_null("FrontValve")
	if v and _uses_art():
		v.set("valve_offset", art_valve_local())
		v.position = art_valve_local()
		v.set("draw_marker", facing != "north")      # nothing on the back of a tank
		v.queue_redraw()

## The permanent CIP / spray-ball arm (top → down the side to brewer height),
## where the CIP supply hose clamps on. See CipArm.
func _ensure_cip_arm() -> void:
	var arm := get_node_or_null("CipArm") as CipArm
	if arm == null:
		arm = CipArm.new()
		arm.name = "CipArm"
		arm.tank = self
		add_child(arm)
	arm.material = _hole_mat
	arm.queue_redraw()

# ─── Rendered tank art (Blender model → sprite) ──────────────────────────────
# Every vertical FV draws as a Blender render in the sour-warehouse foeder house
# look (art work/fermentor 3d/build_fermentors.py → assets/fermentors/, rendered
# at 2×, anchor = footprint centre on the floor). One model per catalog size and
# style: upright (fv_<bbl>), stubby (fvs_<bbl>), horizontal lager (fvh_<bbl>); the
# nearest size is scaled to this tank's footprint (its length, for horizontals).
# Real fittings: manway, CIP arm (top centre), blow-off arm (top off-centre),
# racking arm below the manway, sample valve, jacket ring round the dome.
# Fermenting plays the run frames (blow-off bubbling into a bucket / sight jar).
# The silhouette pieces are hidden; collision, footprint, clicks, fill bar and the
# walk-behind window stay.
const ART_DIR := "res://assets/fermentors/"
const ART_SIZES := [5, 15, 30, 50, 100, 250]
const ART_SIZES_H := [5, 15, 30, 60, 120, 240]
const ART_GAME_PXM := 50.0 / 0.9144          # game px per metre (1 tile = 3 ft)
const ART_FPS := 10.0
static var _art_meta_all: Dictionary = {}
var _art_frames: Array = []                   # run frames (loaded on first ferment)
var _art_t := 0.0
var _art_running := false
# Paint (user 12-13): body / dome+seams / pipes+manway, each a colour + a can
# finish — set from the tank menu (TankPaint). _see fades the tank when the player
# walks behind it and shows the beer inside in its SRM colour.
var paint: Dictionary = TankPaint.default_paint()
var _paint_mat: ShaderMaterial = null
var _fx_mat: ShaderMaterial = null            # the blow-off overlay, once the view is tipped
var _art_fx_mode := false                     # run frames are overlays (bucket/bubbles only)
var _see := 0.0
var see_force := -1.0                         # ≥ 0 pins the see-through (review shots / tests)
const CIP_SEE := 0.42                         # shell fade while a CIP stage runs (spray shows inside)
const FILTER_SEE := 0.62                      # shell fade while a filter drains it (level shows)

static func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

static func art_meta_all() -> Dictionary:
	if _art_meta_all.is_empty():
		var f := FileAccess.open(ART_DIR + "fermentor_meta.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_art_meta_all = d
	return _art_meta_all

## Which render this tank uses ("" = none: horizontal / ceiling cone / no art).
func art_key() -> String:
	if ceiling_mount or not (orientation in ["vertical", "horizontal"]):
		return ""
	var sizes: Array = ART_SIZES_H if orientation == "horizontal" else ART_SIZES
	var best: int = sizes[0]
	for sz in sizes:
		if absf(float(sz) - capacity_bbl) < absf(float(best) - capacity_bbl):
			best = sz
	var fmt := "fvh_%d" if orientation == "horizontal" else ("fvs_%d" if tank_form == "stubby" else "fv_%d")
	var key := fmt % best
	if not art_meta_all().has(key) or not ResourceLoader.exists(ART_DIR + key + "_idle.png"):
		return ""
	return key

## The picture shown: art_key(), or its back view when it faces north.
func _view_key() -> String:
	var key := art_key()
	if facing == "north" and key != "" and art_meta_all().has(key + "_back") \
			and ResourceLoader.exists(ART_DIR + key + "_back_idle.png"):
		return key + "_back"
	return key

func _art_meta() -> Dictionary:
	var key := _view_key()
	return art_meta_all().get(key, {}) if key != "" else {}

func _uses_art() -> bool:
	return not _art_meta().is_empty()

## Uniform scale: this tank's footprint over the model's (1.0 for catalog tanks).
## footprint_tiles is the diameter, or the LENGTH for a horizontal tank.
func _art_k() -> float:
	var m := _art_meta()
	return VesselSilhouette.footprint_size_px(footprint_tiles) / (float(m.get("foot_m", 0.9144)) * ART_GAME_PXM)

func _art_px_to_local(px: Vector2) -> Vector2:
	var m := _art_meta()
	return Vector2(0, _feet_local_y) + (px - _v2(m.anchor)) * 0.5 * _art_k()

func _apply_art() -> void:
	for c in get_children():
		if (c is Polygon2D or c is Line2D) and c.name != "Footprint":
			c.visible = false
	var m := _art_meta()
	var k := _art_k()
	var art := get_node_or_null("TankArt") as Sprite2D
	if art == null:
		art = Sprite2D.new()
		art.name = "TankArt"
		art.centered = false
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(art)
	var key := _view_key()
	art.texture = load(ART_DIR + key + "_idle.png")
	art.offset = -_v2(m.anchor)
	art.scale = Vector2.ONE * 0.5 * k
	art.position = Vector2(0, _feet_local_y)
	if _paint_mat == null:
		_paint_mat = TankPaint.make_material()
	var passes := true
	for layer in ["lit", "metal", "mask", "liquid"]:
		var lp := ART_DIR + "%s_%s.png" % [key, layer]
		if ResourceLoader.exists(lp):
			_paint_mat.set_shader_parameter("tex_" + layer, load(lp))
		else:
			passes = false
	_paint_mat.set_shader_parameter("has_passes", passes)
	TankPaint.apply_meta(_paint_mat, m)
	TankPaint.apply(_paint_mat, paint)
	art.material = _paint_mat
	# fermenting overlay (blow-off bucket + bubbles) drawn over the painted tank
	_art_fx_mode = int(m.get("fx_frames", 0)) > 0
	var fx := art.get_node_or_null("TankFx") as Sprite2D
	if fx == null:
		fx = Sprite2D.new()
		fx.name = "TankFx"
		fx.centered = false
		fx.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		art.add_child(fx)
	fx.offset = art.offset
	fx.visible = false
	fx.scale.x = -1.0 if key.ends_with("_back") else 1.0     # from behind, the blow-off is on the other side
	_seat_front_valve()
	TankFloor.seat_shadow(self, art, _paint_mat)
	_art_frames = []
	_art_running = false
	_seat_view()
	# The art is drawn in the foeders' view (floor 1:1, deeper than the old 0.5
	# ellipse): the base collision + floor pad take the render's floor depth.
	if m.has("floor_depth_px"):
		var fw := VesselSilhouette.footprint_size_px(footprint_tiles)
		var fd := float(m.floor_depth_px) * 0.5 * k
		var col := get_node_or_null("Col") as CollisionShape2D
		if col:
			var rect := RectangleShape2D.new()
			rect.size = Vector2(fw, fd)
			col.shape = rect
			col.position = Vector2(0, _feet_local_y)
		var pad := get_node_or_null("Footprint") as Polygon2D
		if pad:
			pad.polygon = PackedVector2Array([Vector2(-fw / 2.0, _feet_local_y + fd / 2.0), Vector2(fw / 2.0, _feet_local_y + fd / 2.0),
				Vector2(fw / 2.0, _feet_local_y - fd / 2.0), Vector2(-fw / 2.0, _feet_local_y - fd / 2.0)])

## Does the tipped view (TankView) change how this tank looks?
func tank_leans() -> bool:
	return TankView.leans(_art_meta())

var _lean_shown := -1.0

## Everything that sits on the picture, at the angle the tanks are seen from now.
func _seat_view() -> void:
	_lean_shown = TankView.lean
	var m := _art_meta()
	var art := get_node_or_null("TankArt") as Sprite2D
	if m.is_empty() or art == null:
		return
	# the blow-off hose tips with the pipes; the drawn window material can't do that
	var fx := art.get_node("TankFx") as Sprite2D
	if TankView.leans(m) and TankView.lean < 1.0:
		if _fx_mat == null:
			_fx_mat = TankPaint.make_material()
			_fx_mat.set_shader_parameter("part", 3)
		TankPaint.apply_shape(_fx_mat, m)
		fx.material = _fx_mat
	else:
		fx.material = _hole_mat
	TankView.apply(art, m)
	# Re-seat the (now invisible) body rect on the rendered cylinder so the amber
	# fill bar and clicks line up with the art.
	var visual := get_node_or_null("Visual") as ColorRect
	if visual:
		var r := TankView.body_px(m)                # the body front, in sprite px
		var p0 := _art_px_to_local(Vector2(r[0], r[1]))
		var p1 := _art_px_to_local(Vector2(r[2], r[3]))
		visual.position = p0
		visual.size = p1 - p0
		visual.self_modulate = Color(1, 1, 1, 0)

## Actively fermenting → the blow-off bubbles in the bucket (run frames).
func art_fermenting() -> bool:
	return state == FermentorState.FERMENTING or state == FermentorState.D_REST

func _tick_art(delta: float) -> void:
	var art := get_node_or_null("TankArt") as Sprite2D
	if art == null:
		return
	var run := art_fermenting()
	if run and _art_frames.is_empty():
		var key := art_key()
		var pat := "%s_fx_%d" if _art_fx_mode else "%s_run_%d"
		for i in int(_art_meta().get("fx_frames" if _art_fx_mode else "frames", 0)):
			var p := ART_DIR + (pat % [key, i]) + ".png"
			if ResourceLoader.exists(p):
				_art_frames.append(load(p))
		if _art_frames.is_empty():
			run = false
	var fx := art.get_node_or_null("TankFx") as Sprite2D
	if run:
		_art_t += delta
		var frame: Texture2D = _art_frames[int(_art_t * ART_FPS) % _art_frames.size()]
		if _art_fx_mode and fx:
			fx.texture = frame
			fx.visible = true
		else:
			art.texture = frame
	elif _art_running:
		if fx:
			fx.visible = false
		if not _art_fx_mode:
			art.texture = load(ART_DIR + _view_key() + "_idle.png")
	_art_running = run

## Repaint this tank (TankPaint dict: body / trim / fit → {c: [r,g,b], f: finish}).
func set_paint(p: Dictionary) -> void:
	paint = TankPaint.normalized(p)
	if _paint_mat:
		TankPaint.apply(_paint_mat, paint)

## Fill of the tank as a fraction of its rated capacity (for the see-through beer).
func beer_fill_fraction() -> float:
	if state == FermentorState.EMPTY or state == FermentorState.CLEANING:
		return 0.0
	# Partial fills (and a draining filter run) must read the live volume.
	# A zero current_bbl used to fall through to "full", so a half-full FV
	# never appeared to drop while beer left for the BBT.
	if current_bbl > 0.0:
		return clampf(current_bbl / maxf(capacity_bbl, 0.001), 0.0, 1.0)
	if state == FermentorState.FILTERING:
		return 0.0
	return 1.0

## Walk-behind: fade the painted tank and show the beer inside (user 12-13).
func _tick_see(delta: float) -> void:
	if _paint_mat == null:
		return
	var art := get_node_or_null("TankArt") as Sprite2D
	var target := 0.0
	if art and art.texture and z_index == 1 and _cached_player != null and is_instance_valid(_cached_player):
		var seen := TankView.seen_rect(art)
		var r := Rect2(art.global_position + seen.position * art.scale, seen.size * art.scale).grow(6.0)
		if r.has_point(_cached_player.global_position):
			target = 1.0
	# CIP running → the shell fades a little so the spray head + jets drawn by
	# CipTankFx read as INSIDE the tank (user 12-15).
	var cip_on := cip_phase == "caustic_running" or cip_phase == "sani_running"
	if cip_on:
		target = maxf(target, CIP_SEE)
	# Filtering → the shell fades so the beer level is seen dropping from the
	# front, not only when walking behind the tank (user 12-17).
	if state == FermentorState.FILTERING:
		target = maxf(target, FILTER_SEE)
	if see_force >= 0.0:
		target = see_force
	_see = move_toward(_see, target, delta * 4.0)
	_paint_mat.set_shader_parameter("see", _see)
	if _hole_mat:
		for mat in [_paint_mat, _fx_mat]:
			if mat != null:
				mat.set_shader_parameter("hole_center", _hole_mat.get_shader_parameter("hole_center"))
				mat.set_shader_parameter("hole_radius", _hole_mat.get_shader_parameter("hole_radius"))
	if _see > 0.0:
		var lq: Dictionary = _art_meta().get("liquid", {})
		_paint_mat.set_shader_parameter("fill_h", 0.0 if cip_on else TankPaint.height_frac(lq, beer_fill_fraction()))
		var bc: Color = KoPathwayOverlay.liquid_color(batch_data, beer_srm())
		_paint_mat.set_shader_parameter("beer_col", Vector3(bc.r, bc.g, bc.b))
		_paint_mat.set_shader_parameter("krausen", 0.03 if state == FermentorState.FERMENTING else 0.0)

func _process(_delta: float) -> void:
	var base := stack_base()
	_cached_player = VesselSilhouette.update_occlusion(self, _cached_player, _feet_local_y, _hole_mat,
			base.global_position.y + base._feet_local_y)
	TankFloor.tick(self, _cached_player, _delta)
	if _lean_shown != TankView.lean:
		_seat_view()
	_tick_art(_delta)
	_tick_see(_delta)
	if cip_phase == "caustic_running" or cip_phase == "sani_running":
		resolve_cip_timer()
	_update_cip_fx()

## Show the "being cleaned" animation (spray ball + pump/hoses) while any CIP
## stage is active on this tank; remove it when idle.
func _update_cip_fx() -> void:
	var fx := get_node_or_null("CipFx")
	if cip_phase == "idle" or cip_phase == "":
		if fx:
			fx.queue_free()
		return
	if fx == null:
		var n := CipTankFx.new()
		n.name = "CipFx"
		n.tank = self
		n.material = _hole_mat     # same walk-behind see-through window as the tank
		add_child(n)

## Returns the display name for this tank (custom name or default).
func get_display_name() -> String:
	if custom_name != "":
		return custom_name
	return "FV %d" % tank_id

# ─── Horizontal-tank stacking ────────────────────────────────────────────────

func is_horizontal() -> bool:
	return orientation == "horizontal"

## Vertical spacing between stacked tanks (px) = this tank's drawn horizontal height.
func stack_pitch_px() -> float:
	var m := _art_meta()
	if m.has("pitch_px"):                    # the rendered tank: saddles land on the one below's top
		return float(m.pitch_px) * 0.5 * _art_k()
	return VesselSilhouette.horizontal_height_px(height_ft)

## The tank directly beneath this one (null = on the floor).
func stack_below() -> FermentorTank:
	if _stack_below != null and not is_instance_valid(_stack_below):
		_stack_below = null
	return _stack_below

## The tank resting directly on this one (null = this is the top). Scans the group.
func stack_above() -> FermentorTank:
	for t in get_tree().get_nodes_in_group("fermentor_tanks"):
		if t is FermentorTank and t != self and t.stack_below() == self:
			return t
	return null

## The floor tank at the bottom of this stack (self if not stacked).
func stack_base() -> FermentorTank:
	var b: FermentorTank = self
	var guard := 0
	while b.stack_below() != null and guard < 16:
		b = b.stack_below()
		guard += 1
	return b

## The top tank of this stack (self if nothing above).
func stack_top() -> FermentorTank:
	var t: FermentorTank = self
	var guard := 0
	while true:
		var up := t.stack_above()
		if up == null or guard >= 16:
			break
		t = up
		guard += 1
	return t

## This tank's level in the stack (0 = floor/base).
func stack_level() -> int:
	var n := 0
	var b := stack_below()
	var guard := 0
	while b != null and guard < 16:
		n += 1
		b = b.stack_below()
		guard += 1
	return n

## Every tank in this stack, bottom-first (base … top). Length 1 if not stacked.
func stack_members() -> Array:
	var out: Array = []
	var t: FermentorTank = stack_base()
	var guard := 0
	while t != null and guard < 16:
		out.append(t)
		t = t.stack_above()
		guard += 1
	return out

## Attach this tank on top of `below` (drop-to-stack). Position is set by
## `restack_from_base()`, called after.
func set_stack_below(below: FermentorTank) -> void:
	_stack_below = below
	stack_below_id = below.tank_id if below != null else -1

## Pop this tank off its stack (becomes a free floor tank again).
func clear_stack_below() -> void:
	_stack_below = null
	stack_below_id = -1

## Reposition every tank above the base so each sits one pitch higher, and give
## the floor tank the only walk-blocking collision (upper tanks float in the rack).
## Call on the BASE after it moves or after a tank is stacked/removed.
func restack_from_base() -> void:
	var members := stack_members()
	var base_pos := (members[0] as FermentorTank).global_position
	for i in range(members.size()):
		var t := members[i] as FermentorTank
		t.global_position = Vector2(base_pos.x, base_pos.y - float(i) * t.stack_pitch_px())
		var col := t.get_node_or_null("Col") as CollisionShape2D
		if col:
			col.disabled = (i != 0)   # only the floor tank blocks walking
		# Upper tanks draw over the ones below them.
		t.z_index = i

## Relink the runtime stack ref from the saved `stack_below_id` once every tank
## exists (deferred from load). Then the base re-lays-out the stack.
func _relink_stack() -> void:
	if stack_below_id < 0:
		return
	for t in get_tree().get_nodes_in_group("fermentor_tanks"):
		if t is FermentorTank and t.tank_id == stack_below_id:
			_stack_below = t
			break
	# Let the base drive the layout (runs once per stack; cheap + idempotent).
	stack_base().restack_from_base()

var state: int = FermentorState.EMPTY
var recipe_name: String = ""
var target_style: String = ""
var mash_temp_f: float   = 152.0
var mash_time_min: int   = 45
var body_score: float    = 0.5
var actual_abv: float    = 0.0
var actual_ibu: float    = 0.0
var actual_srm: float    = 0.0
var days_fermenting: int = 0
var ferment_days_total: int = 14
var d_rest_done: bool    = false
var knockout_temp_f: float = 68.0
var hop_age_months: int  = 1
var yeast_generation: int = 1
var used_homegrown_hops: bool = false
var used_homegrown_malt: bool = false
var is_lager: bool = false
var overhold_days: int   = 0
var yeast_already_harvested: bool = false  # Prevents double-harvesting from same batch
var yeast_viability: float = 0.99          # Viability of the yeast pitched into this tank
var pitch_rate_status: String = "Optimal"  # "Under", "Optimal", "Over"

# ── Filtering data (travels with the beer to BBT) ─────────────────────────
var grain_bill: Array = []       # Array of { "grain_name": String, "lbs": float }
var total_hop_oz: float = 0.0    # total hop ounces across all additions
var dry_hop_oz: float = 0.0      # ounces added as dry hops
var cold_crash_days: int = 0     # days spent cooling down (target: 2 days)
var conditioning_days: int = 0   # days spent at cold maturation temp

# ── Biotransformation Dry Hopping ──────────────────────────────────────────
# Tracks dry hops added during the biotrans window (Day 2-3 ales, Day 3-4 lagers).
# These get a higher flavor multiplier but penalize yeast viability.
var biotrans_dry_hop_oz: float = 0.0    # ounces added during biotrans window
var post_harvest_dry_hop_oz: float = 0.0  # ounces added after yeast harvest
var biotrans_viability_penalty: float = 0.0  # accumulated viability penalty from biotrans hops

# ─── Batch Data (living Dictionary that travels with the beer) ──────────────
# This is the data shown in Tank Reads and logged in the Brew Log.
var batch_data: Dictionary = {}
var brew_id: int = -1

# Temperature + gravity for tank reads display
var current_temp_f: float = 68.0
var current_gravity: float = 1.050   # SG (kept for backward compat)
var current_plato: float = 12.0      # gravity in °Plato (primary display)
var og_plato: float = 12.0           # original gravity in °Plato
var fg_plato: float = 2.5            # expected final gravity in °Plato

# Off-flavor tracking (0.0 = clean, 1.0 = strong)
# Thresholds:  CLEAN < 0.05,  TRACE 0.05-0.15,  NOTICEABLE 0.15-0.35,  STRONG > 0.35
const OFF_FLAVOR_CLEAN: float = 0.05
const OFF_FLAVOR_TRACE: float = 0.15
const OFF_FLAVOR_NOTICEABLE: float = 0.35
var diacetyl_level: float = 0.0      # buttery — produced during primary, cleaned in conditioning
var acetaldehyde_level: float = 0.0  # green apple — present early, reabsorbed by day 3-4
var dms_level: float = 0.0          # cooked corn — from whirlpool time, does NOT change during fermentation

# ── Diacetyl-Gone (ALDC enzyme) ──────────────────────────────────────────
# Added WITH THE YEAST at knockout. α-acetolactate decarboxylase converts the
# acetolactate precursor straight to acetoin, so the wort never climbs in
# diacetyl. It does NOT scrub diacetyl that already formed (only the yeast does
# that) — but pitched before any exists, a full dose keeps the beer clean.
var aldc_dosed: bool = false
var aldc_strength: float = 0.0       # 0-1 production suppression (from KO pour accuracy)

# ─── CIP / infection (Sinner's-circle cleaning) ────────────────────────────
# Persistent per-tank sanitation state. A bad or skipped CIP sets a pending
# infection chance that is ROLLED when the next batch starts fermenting; a
# standing infection_load (house infection) rolls on top of that. Beer stone
# grows without an acid cycle and shields soil from the sanitizer.
var pending_infection_chance: float = 0.0   # one-shot, set by apply_cip(), consumed at pitch
var infection_load: float = 0.0             # 0–1 persistent tank contamination (house infection)
var infection_type: String = ""             # "" | "lacto" | "pedio" (tank lane, Phase 1)
var beer_stone: float = 0.0                 # 0–1 scale buildup; defeats sani, stripped by acid (Phase 2)
var days_since_acid: int = 0                # acid-cycle cadence tracker
var last_cip_band: String = ""              # "proper"/"marginal"/"poor"/"skipped" — for UI

# ── Background CIP timer (runs on GAME TIME, survives leaving the brewery) ───
# Like lautering: start a caustic/sani cycle and walk off to the cave/forest — it
# keeps counting on the clock and resolves when you return (or on the next tick).
var cip_phase: String = "idle"      # idle | caustic_running | caustic_done | sani_running
var cip_start_gm: float = 0.0       # absolute game-minute the current cycle started
var cip_end_gm: float = 0.0         # absolute game-minute it finishes
var meters: Array = []           # fitted on the tank (PipeMeters)
var cip_inputs: Dictionary = {}     # accumulated CipSession config, computed into a result at the end
var last_cip_result: Dictionary = {} # set when a CIP finishes so the popup can show the outcome once

# BBLs in this tank
var current_bbl: float = 0.0

# ── CO2 recapture (feeds the shared Co2Supply while actively fermenting) ──
var co2_produced_lbs_total: float = 0.0   # cumulative CO2 this batch has made so far
var co2_recaptured_lbs: float = 0.0       # how much of that a recovery system has drawn off

# ─── Hourly fermentation tracking ──────────────────────────────────────────
# Fermentation progresses every game hour, not just every game day.
# This means a morning tank read shows a different ABV than an afternoon read.
var _fermentation_start_hour: int = 0   # total game hours when fermentation began
var _total_hours_fermenting: int = 0    # running count of hours in fermentor

# ─── Strain-specific cleanup properties ───────────────────────────────────
var _strain_cleanup_speed: float = 1.0  # multiplier from YeastDatabase (>1 = faster cleanup)
var _strain_temp_bump_f: float = 3.0    # degrees F to raise temp during cleanup/d-rest
var _yeast_off_flavor_burden: float = 0.0  # 0.0 = clean harvest, >0 = harvested with residual off-flavors → slower cleanup

## Pitch harvested yeast into this tank's recipe before starting fermentation.
## Call this BEFORE start_fermentation() to override the default fresh-packet values.
## The recipe dict will carry the harvested yeast data into fermentation.
func pitch_harvested_yeast(recipe: Dictionary, yeast_batch) -> Dictionary:
	recipe["yeast_generation"] = yeast_batch.generation
	recipe["yeast_viability"] = yeast_batch.viability
	recipe["yeast_name"] = yeast_batch.yeast_name
	recipe["yeast_family"] = yeast_batch.yeast_family
	recipe["pitched_cell_count"] = yeast_batch.cell_count_billions
	recipe["pitch_rate_status"] = yeast_batch.pitch_rate_status
	recipe["harvest_method"] = yeast_batch.harvest_method
	recipe["harvested_yeast"] = true
	recipe["yeast_off_flavor_burden"] = yeast_batch.off_flavor_burden
	return recipe

## Beer colour (SRM) of a recipe dict: computed actual_srm → srm → est_srm →
## the style's middle (a Porter is never 0 SRM).
static func recipe_srm(recipe: Dictionary) -> float:
	for k in ["actual_srm", "srm", "est_srm"]:
		if recipe.has(k):
			var v: float = str(recipe.get(k, "0")).to_float()
			if v > 0.5:
				return v
	var st = BeerStyleDatabase.get_style(str(recipe.get("style", recipe.get("style_name", ""))))
	if st != null and st.srm_max > 0:
		return (float(st.srm_min) + float(st.srm_max)) * 0.5
	return 6.0

## What the tank shows: this batch's SRM (same fallbacks).
func beer_srm() -> float:
	if actual_srm > 0.5:
		return actual_srm
	var bd: Dictionary = batch_data.duplicate()
	if not bd.has("style"):
		bd["style"] = target_style
	return recipe_srm(bd)

func start_fermentation(recipe: Dictionary) -> void:
	recipe_name    = recipe.get("name", "Unknown")
	target_style   = recipe.get("style", "")
	# ABV: prefer parsed "abv" float, fallback to parsing "est_abv" string like "5.20 %"
	if recipe.has("abv"):
		actual_abv = recipe.get("abv", 0.0)
	else:
		var abv_str: String = str(recipe.get("est_abv", "0")).replace("%", "").strip_edges()
		actual_abv = abv_str.to_float()
	# IBU: prefer parsed "ibu" float, fallback to "target_ibu" int
	if recipe.has("ibu"):
		actual_ibu = recipe.get("ibu", 0.0)
	else:
		actual_ibu = float(recipe.get("target_ibu", 0))
	# SRM: prefer the brewhouse's computed actual_srm, then "srm", then "est_srm";
	# (12-11) a recipe with none of them used to read 0 → every FV looked pale.
	actual_srm = recipe_srm(recipe)
	mash_temp_f    = recipe.get("mash_temp_f", 152.0)
	mash_time_min  = recipe.get("mash_time_min", 45)
	body_score     = recipe.get("body_score", 0.5)
	knockout_temp_f = recipe.get("knockout_temp_f", 68.0)
	is_lager       = recipe.get("is_lager", false)
	hop_age_months = recipe.get("hop_age_months", 1)
	yeast_generation = recipe.get("yeast_generation", 1)
	yeast_viability = recipe.get("yeast_viability", 0.99)
	pitch_rate_status = recipe.get("pitch_rate_status", "Optimal")
	# Timeline: ales 10 days (3 ferment + 2 d-rest + 2 cool + 3 mature)
	#           lagers 21 days (extended ferment + longer cold crash)
	ferment_days_total = 21 if is_lager else 10
	days_fermenting = 0
	d_rest_done    = false
	overhold_days  = 0
	cold_crash_days = 0
	conditioning_days = 0
	yeast_already_harvested = false
	# Filtering-relevant data from the recipe
	grain_bill = recipe.get("grain_bill", [])
	total_hop_oz = recipe.get("total_hop_oz", 0.0)
	dry_hop_oz = recipe.get("dry_hop_oz", 0.0)
	biotrans_dry_hop_oz = 0.0
	post_harvest_dry_hop_oz = 0.0
	biotrans_viability_penalty = 0.0
	state = FermentorState.FERMENTING
	is_clean = false
	co2_produced_lbs_total = 0.0
	co2_recaptured_lbs = 0.0

	# ── Set up tank reads fields ──
	current_bbl = recipe.get("bbl", capacity_bbl)
	current_temp_f = knockout_temp_f

	# ── Gravity in Plato — the primary fermentation unit ──
	# OG estimated from target ABV + typical apparent attenuation (~75%)
	# Formula: ABV ≈ (OG_P - FG_P) * 0.516, and FG_P ≈ OG_P * (1 - attenuation)
	# Thin-It (α-amylase): liquefies starch (esp. corn/rice/flaked adjuncts) so more
	# of it converts — extra extract → higher OG/ABV. Barely helps an all-malt grist,
	# shines on adjunct-heavy bills. Applied to actual_abv before the OG derivation.
	var ti_strength: float = EnzymeDatabase.brew_strength(recipe, "thin_it")
	if ti_strength > 0.0:
		var adj: float = _adjunct_fraction(grain_bill)
		var ti_bonus: float = float(EnzymeDatabase.get_by_id("thin_it").get("effect", {}).get("extract_bonus", 0.0))
		actual_abv *= 1.0 + ti_bonus * ti_strength * (0.3 + 0.7 * adj)

	var attenuation: float = recipe.get("attenuation", 0.75)
	# Extra-Extract (glucoamylase): breaks dextrins into fermentable sugar, so the
	# beer attenuates further — drier, lower FG, a touch more ABV. Scaled by pour.
	var ee_strength: float = EnzymeDatabase.brew_strength(recipe, "extra_extract")
	if ee_strength > 0.0:
		var bonus: float = float(EnzymeDatabase.get_by_id("extra_extract").get("effect", {}).get("attenuation_bonus", 0.0))
		attenuation = clampf(attenuation + bonus * ee_strength, 0.0, 0.98)
	og_plato = actual_abv / (attenuation * 0.516)  # e.g., 5% ABV / (0.75 * 0.516) = 12.9°P
	fg_plato = og_plato * (1.0 - attenuation)      # e.g., 12.9 * 0.25 = 3.2°P
	current_plato = og_plato
	# SG from Plato for backward compat: SG ≈ 1 + P / 259
	current_gravity = 1.0 + og_plato / 259.0

	# Off-flavors start at zero (they rise during active fermentation)
	diacetyl_level = 0.0
	acetaldehyde_level = 0.0
	# ALDC (Diacetyl-Gone) — dosed with the yeast at knockout. The KO minigame
	# writes these onto the recipe: aldc_dosed = player poured it in, aldc_accuracy
	# = pour quality (0-1) → how completely it suppresses diacetyl production.
	aldc_dosed = recipe.get("aldc_dosed", false)
	aldc_strength = clampf(recipe.get("aldc_accuracy", 1.0), 0.0, 1.0) if aldc_dosed else 0.0
	# DMS is set at brew time from whirlpool — doesn't change during fermentation
	dms_level = recipe.get("dms_level", 0.0)

	# ── Yeast strain properties (cleanup speed + temp bump) ──
	# Look up the strain from YeastDatabase for strain-specific fermentation behavior
	# Recipe creation saves yeast display name as "yeast", pitching sets "yeast_name"
	var yeast_name_str: String = recipe.get("yeast_name", "")
	if yeast_name_str == "":
		yeast_name_str = recipe.get("yeast", "")
	var yeast_data = YeastDatabase.get_yeast_by_display(yeast_name_str)
	if yeast_data:
		_strain_cleanup_speed = yeast_data.cleanup_speed
		_strain_temp_bump_f = yeast_data.drest_temp_bump_f
		# Use actual attenuation from the yeast if we got it from the DB
		if recipe.get("attenuation", 0.0) == 0.0 or not recipe.has("attenuation"):
			attenuation = yeast_data.attenuation
			og_plato = actual_abv / (attenuation * 0.516)
			fg_plato = og_plato * (1.0 - attenuation)
			current_plato = og_plato
			current_gravity = 1.0 + og_plato / 259.0
	else:
		_strain_cleanup_speed = 1.0
		_strain_temp_bump_f = 3.0

	# ── Off-flavor burden from repitched yeast ──
	# If the yeast was harvested while diacetyl was above trace, cleanup is slower
	_yeast_off_flavor_burden = recipe.get("yeast_off_flavor_burden", 0.0)

	# ── Hourly fermentation — connect to TimeManager ──
	_total_hours_fermenting = 0
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		_fermentation_start_hour = tm.total_day_count() * 24 + tm.hour
		# Connect hour signal so fermentation ticks every game hour
		if not tm.hour_changed.is_connected(_on_hour_changed):
			tm.hour_changed.connect(_on_hour_changed)

	# ── Add brew milestones to calendar ──
	var cal = get_node_or_null("/root/CalendarEvents")
	if cal and tm:
		var brew_day_total: int = tm.total_day_count()
		var yeast_display: String = recipe.get("yeast_name", recipe.get("yeast", ""))
		var active_ferm_d: int = 5 if is_lager else 3
		var harvest_offset: int = active_ferm_d + 2  # after d-rest
		var filter_offset: int = ferment_days_total   # when READY

		# Brew Day (today)
		cal.add_event(CalendarEvents.EventType.BREW_DAY,
			"%s — %s" % [recipe_name, yeast_display],
			tm.month, tm.day, tm.year)

		# Harvest Day
		var harvest_date: Dictionary = _date_from_total_day(brew_day_total + harvest_offset)
		cal.add_event(CalendarEvents.EventType.YEAST_HARVEST,
			"Harvest: %s (FV #%d)" % [recipe_name, tank_id],
			harvest_date["month"], harvest_date["day"], harvest_date["year"])

		# Earliest Filter Day
		var filter_date: Dictionary = _date_from_total_day(brew_day_total + filter_offset)
		cal.add_event(CalendarEvents.EventType.FILTER,
			"Filter: %s (FV #%d)" % [recipe_name, tank_id],
			filter_date["month"], filter_date["day"], filter_date["year"])

	# ── Register with BrewLog and create batch_data ──
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		var log_data = recipe.duplicate()
		log_data["fmt_id"] = tank_id
		log_data["ferment_days_total"] = ferment_days_total
		# Two-phase fermentation: ales finish primary by day 2, lagers by day 4
		log_data["primary_end_day"] = 4 if is_lager else 2
		log_data["cleanup_days"] = 10 if is_lager else 3
		log_data["og_plato"] = og_plato
		log_data["fg_plato"] = fg_plato
		batch_data = brew_log.register_brew(log_data)
		brew_id = batch_data.get("brew_id", -1)
		batch_data["current_vessel"] = "FMT #%d" % tank_id
		batch_data["recipe_name"] = recipe_name
		batch_data["style"] = target_style
		# Brand color travels with the batch — shown on FMT reads, kegs, taps, cases.
		batch_data["label_color"] = recipe.get("label_color", "")
		# Store yeast harvest data so it travels with the batch
		# Use the resolved yeast_name_str which checks both "yeast_name" and "yeast" keys
		batch_data["yeast_name"] = yeast_name_str
		# Resolve yeast_family from recipe or from YeastDatabase
		var resolved_family: int = recipe.get("yeast_family", -1)
		if resolved_family < 0 and yeast_data:
			resolved_family = yeast_data.family
		batch_data["yeast_family"] = max(resolved_family, 0)
		batch_data["yeast_generation"] = yeast_generation
		batch_data["yeast_viability"] = yeast_viability
		batch_data["pitch_rate_status"] = pitch_rate_status
		batch_data["pitched_cell_count"] = recipe.get("pitched_cell_count", 200.0)
		batch_data["harvested_yeast"] = recipe.get("harvested_yeast", false)
		batch_data["yeast_substitution_penalty"] = recipe.get("yeast_substitution_penalty", 0.0)
		# Grade of the malt that was weighed (supplier stars / farm malt) → beer score.
		batch_data["malt_quality"] = float(recipe.get("malt_quality", MaltQuality.PURCHASED))
		batch_data["hop_quality"] = float(recipe.get("hop_quality", MaltQuality.PURCHASED))
		# The water it was brewed with (WaterState) → water match in the beer score.
		batch_data["water"] = str(recipe.get("water", "city"))
		batch_data["water_ppm"] = float(recipe.get("water_ppm", -1.0))
		batch_data["water_read"] = bool(recipe.get("water_read", false))
		batch_data["salts"] = BrewSalts.doses(recipe.get("salts", {})).duplicate()   # salt → ppm
		used_homegrown_hops = bool(recipe.get("used_homegrown_hops", used_homegrown_hops))
		used_homegrown_malt = bool(recipe.get("used_homegrown_malt", used_homegrown_malt))
		# Gravity and off-flavor data stored in batch_data
		batch_data["og_plato"] = og_plato
		batch_data["fg_plato"] = fg_plato
		batch_data["current_plato"] = current_plato
		batch_data["diacetyl"] = 0.0
		batch_data["acetaldehyde"] = 0.0
		# Diacetyl-Gone (ALDC) record for the brew log
		batch_data["aldc_called_for"] = recipe.get("use_aldc", false)
		batch_data["aldc_dosed"] = aldc_dosed
		batch_data["aldc_accuracy"] = aldc_strength
		# Tank reads array — player-collected data points for fermentation curve
		batch_data["tank_reads"] = []
	else:
		# Fallback if BrewLog not loaded
		batch_data = {
			"brew_id": -1,
			"recipe_name": recipe_name,
			"style": target_style,
			"label_color": recipe.get("label_color", ""),
			"current_abv": 0.0,
			"target_abv": actual_abv,
			"og_plato": og_plato,
			"fg_plato": fg_plato,
			"current_plato": og_plato,
			"diacetyl": 0.0,
			"acetaldehyde": 0.0,
			"ibus": actual_ibu,
			"srm": actual_srm,
			"current_bbl": current_bbl,
			"true_to_brand": recipe.get("true_to_brand", 0.0),
			"aldc_called_for": recipe.get("use_aldc", false),
			"aldc_dosed": aldc_dosed,
			"aldc_accuracy": aldc_strength,
			"status": "Fermenting",
			"fermentation_phase": "Filling",
			"tank_reads": [],
		}
		brew_id = -1

	# Target flavor profile (resolved at recipe time) travels with the batch so
	# the tank read shows an evolving flavor chart, and kegs/taps the finished
	# one. Empty for beers brewed before this feature existed.
	batch_data["flavor_profile"] = recipe.get("flavor_profile", {})
	batch_data["flavor_ibu"] = recipe.get("flavor_ibu", -1.0)
	batch_data["flavor_body"] = recipe.get("flavor_body", -1.0)
	# Whirlpool honey (user 12-03) rode on the brew — it lands in the tank with the wort.
	var _wp_honey: float = float(recipe.get("honey_whirlpool_lbs", 0.0))
	if _wp_honey > 0.0:
		_apply_honey(_wp_honey, "whirlpool")
	_apply_sour_kettle(recipe)

	# ── Carry every additive's dose flags onto batch_data so Tank Reads, the brew
	# log, and the transfer all see them. Mash + whirlpool doses live on the recipe;
	# fermentor/bright-tank doses get added later straight into batch_data. ──
	for _e in EnzymeDatabase.all_enzymes():
		var _id: String = _e["id"]
		var _rk: String = EnzymeDatabase.recipe_key(_id)
		if recipe.has(_rk):
			batch_data[_rk] = recipe[_rk]
		if recipe.get(EnzymeDatabase.dosed_key(_id), false):
			batch_data[EnzymeDatabase.dosed_key(_id)] = true
			batch_data[EnzymeDatabase.strength_key(_id)] = recipe.get(EnzymeDatabase.strength_key(_id), 0.0)
	# ALDC stores its own aldc_accuracy — mirror it to the generic dosed/strength keys.
	if aldc_dosed:
		batch_data[EnzymeDatabase.dosed_key("aldc")] = true
		batch_data[EnzymeDatabase.strength_key("aldc")] = aldc_strength

	# ── Roll CIP / infection seeding for this batch (tank lane) ──
	_roll_batch_infection(recipe)

func tick_day() -> void:
	# Acid-cycle cadence: days since this tank last had an acid clean. Beer-stone
	# growth off this counter arrives with the acid cycle (Phase 2).
	days_since_acid += 1

	# ── Hourly catch-up ──────────────────────────────────────────────────
	# _total_hours_fermenting should be days_fermenting * 24 by end of day.
	# If hourly ticks were missed (sleep fast-forward didn't find this tank),
	# catch up now. This guarantees fermentation chemistry (diacetyl, gravity,
	# temperature) advances even if the signal-based hourly system fails.
	var expected_hours: int = days_fermenting * 24
	var missed_hours: int = expected_hours - _total_hours_fermenting
	if missed_hours > 0:
		for _h in range(missed_hours):
			_total_hours_fermenting += 1
			_tick_fermentation_hourly()

	# Ale timeline: 3d ferment → 2d d-rest → 2d yeast cool → 3d cold mature = 10 days
	# D-rest triggers after active_ferment_days (ales: 3, lagers: 5)
	var active_ferment_days: int = 5 if is_lager else 3
	var cold_mature_target_days: int = 5 if is_lager else 3

	match state:
		FermentorState.FERMENTING:
			days_fermenting += 1
			_tick_fermentation()
			if days_fermenting >= active_ferment_days and not d_rest_done:
				state = FermentorState.D_REST
				batch_data["fermentation_phase"] = "D-Rest"
				d_rest_ready.emit(self)
		FermentorState.D_REST:
			days_fermenting += 1
			_tick_fermentation()
		FermentorState.COLD_CRASH:
			# Yeast cool / harvest phase — yeast flocculates, player harvests
			# Does NOT auto-transition. Player must click "Start Cold Crash"
			# after harvesting (or choose to skip harvest).
			days_fermenting += 1
			cold_crash_days += 1
			_tick_fermentation()
		FermentorState.CONDITIONING:
			days_fermenting += 1
			conditioning_days += 1
			_tick_fermentation()
			if conditioning_days >= cold_mature_target_days:
				state = FermentorState.READY
				batch_data["fermentation_phase"] = "Ready"
				batch_data["status"] = "Ready"
				fermentation_complete.emit(self)
		FermentorState.READY:
			overhold_days += 1

	# Update batch_data status for BrewLog
	if batch_data.size() > 0:
		var brew_log = get_node_or_null("/root/BrewLog")
		if brew_log:
			brew_log.update_batch(batch_data)


## Called every game hour by TimeManager. This is how fermentation progresses
## in real time — checking the tank at 8 AM gives a different ABV than at 3 PM.
func _on_hour_changed(_hour: int) -> void:
	if state in [FermentorState.EMPTY, FermentorState.CLEANING]:
		return
	if state in [FermentorState.FERMENTING, FermentorState.D_REST, FermentorState.COLD_CRASH, FermentorState.CONDITIONING]:
		_total_hours_fermenting += 1
		_tick_fermentation_hourly()


## Tick fermentation using a realistic two-phase model (hour-level resolution).
## Phase 1 (Active/Primary): steep gravity drop, ~90% attenuation in 2 days (ales)
## Phase 2 (Cleanup/Conditioning): slow gravity creep, off-flavors reabsorbed
## Gravity in Plato is the primary value; ABV is derived from gravity drop.
func _tick_fermentation_hourly() -> void:
	if batch_data.size() == 0:
		return

	var fractional_day: float = _total_hours_fermenting / 24.0
	batch_data["fermentation_day"] = int(fractional_day)
	batch_data["fermentation_hour"] = _total_hours_fermenting

	# ── Two-Phase Gravity Model ──────────────────────────────────────────
	# Phase 1 (Primary): steep exponential, 90-92% of attenuation by primary_end
	# Phase 2 (Cleanup): slow exponential, remaining 8-10% over cleanup period
	#
	# Ales:   primary_end = 2 days, phase1_ratio = 0.92
	# Lagers: primary_end = 4 days, phase1_ratio = 0.88
	var primary_end: float = 4.0 if is_lager else 2.0
	var phase1_ratio: float = 0.88 if is_lager else 0.92

	# ── Cleanup speed: strain, yeast health, and player knowledge all help ──
	var health_factor: float = _get_yeast_health_factor()
	var knowledge_bonus: float = 1.0
	var yk = get_node_or_null("/root/YeastKnowledge")
	if yk:
		var yeast_name_str: String = batch_data.get("yeast_name", "")
		var level: float = yk.get_brand_level(yeast_name_str)
		knowledge_bonus = 1.0 + (level / 100.0) * 0.3  # up to 30% faster at max knowledge
	var base_cleanup_k: float = 0.35 if is_lager else 0.50
	var cleanup_k: float = base_cleanup_k * _strain_cleanup_speed * health_factor * knowledge_bonus

	# k1 chosen so that (1 - e^(-k1 * primary_end)) ≈ 0.97 of phase1
	# k1 = 3.5 / primary_end
	var k1: float = 3.5 / primary_end

	var attenuation_frac: float = 0.0
	if fractional_day <= primary_end:
		# Phase 1: rapid fermentation
		attenuation_frac = phase1_ratio * (1.0 - exp(-k1 * fractional_day))
	else:
		# Phase 2: slow cleanup — pick up where phase 1 ended
		var phase1_final: float = phase1_ratio * (1.0 - exp(-k1 * primary_end))
		var remaining: float = 1.0 - phase1_final
		var cleanup_elapsed: float = fractional_day - primary_end
		attenuation_frac = phase1_final + remaining * (1.0 - exp(-cleanup_k * cleanup_elapsed))

	attenuation_frac = clampf(attenuation_frac, 0.0, 1.0)

	# ── Apply attenuation to gravity ──
	var total_drop: float = og_plato - fg_plato  # total Plato points to drop
	current_plato = og_plato - (total_drop * attenuation_frac)
	batch_data["current_plato"] = current_plato

	# ── Derive ABV from gravity drop ──
	# ABV ≈ (OG_P - Current_P) * 0.516 (simplified Balling formula)
	var current_abv_val: float = (og_plato - current_plato) * 0.516
	batch_data["current_abv"] = current_abv_val

	# CO2 produced so far this batch — fermentation makes CO2 in direct proportion
	# to the alcohol it's made. ~4-5 lb CO2 per barrel for a 5% ABV batch is a common
	# craft CO2-recovery figure → roughly 0.9 lb per barrel per %ABV fermented.
	co2_produced_lbs_total = current_abv_val * current_bbl * 0.9

	# ── Update SG from Plato (for backward compat) ──
	current_gravity = 1.0 + current_plato / 259.0

	# ── Off-Flavor Curves ────────────────────────────────────────────────
	# Diacetyl: produced during primary (peaks early), cleaned by active yeast
	# Acetaldehyde: present early, clears faster than diacetyl
	#
	# During warm phases (FERMENTING, D_REST): recalculate from the curve.
	# During cold phases (COLD_CRASH, CONDITIONING, READY): yeast is dormant,
	# off-flavors are frozen at whatever level they reached before cold crash.
	# This prevents the curve formula from spiking when the multiplier changes.
	# ── Always recalculate off-flavors from the curve ──
	# The curve uses fractional_day (total hours / 24) so it advances with every
	# hourly tick — including sleep fast-forward ticks.
	# During cold phases, apply a cold multiplier so cleanup is much slower
	# but not completely frozen (yeast is sluggish at 34°F, not dead).
	var burden_penalty: float = 1.0 - clampf(_yeast_off_flavor_burden * 0.4, 0.0, 0.4)
	var cold_multiplier: float = 1.0
	if state in [FermentorState.COLD_CRASH, FermentorState.CONDITIONING, FermentorState.READY]:
		# Yeast is mostly dormant but not dead — cleanup at ~10% speed
		cold_multiplier = 0.1
	var off_flavor_multiplier: float = health_factor * _strain_cleanup_speed * knowledge_bonus * burden_penalty * cold_multiplier

	# Diacetyl: peaks around day 0.9 for ales, day 2.0 for lagers
	# Clean by day 5 for ales (before cold crash) with good yeast
	var diacetyl_peak_day: float = 2.0 if is_lager else 0.9
	var diacetyl_decay: float = (1.0 / diacetyl_peak_day) * off_flavor_multiplier
	if fractional_day > 0.0:
		var diacetyl_raw: float = fractional_day * exp(-diacetyl_decay * fractional_day)
		var peak_val: float = 1.0 / (diacetyl_decay * exp(1.0))
		var new_dia: float = clampf((diacetyl_raw / peak_val) * 0.7, 0.0, 1.0)
		# ── Diacetyl-Gone (ALDC): suppress the production curve ──
		# Pitched with the yeast at knockout, the enzyme routes the acetolactate
		# precursor to acetoin, so less (or no) diacetyl is ever produced. Scaled by
		# pour quality: a clean 5 oz/bbl dose → ~0, a weak pour → partial. Folded in
		# here so the "never rise after peak" logic stays consistent tick to tick.
		if aldc_dosed:
			new_dia *= (1.0 - clampf(aldc_strength, 0.0, 1.0))
		# Never let diacetyl rise after peak — only allow it to decrease
		# This prevents the cold_multiplier from shifting the peak forward
		if fractional_day > diacetyl_peak_day * 2.0:
			diacetyl_level = minf(diacetyl_level, new_dia)
		else:
			diacetyl_level = new_dia
	else:
		diacetyl_level = 0.0

	# Acetaldehyde: peaks earlier than diacetyl, clears faster
	var acet_peak_day: float = 1.0 if is_lager else 0.5
	var acet_decay: float = (1.0 / acet_peak_day) * off_flavor_multiplier
	if fractional_day > 0.0:
		var acet_raw: float = fractional_day * exp(-acet_decay * fractional_day)
		var acet_peak_val: float = 1.0 / (acet_decay * exp(1.0))
		var new_acet: float = clampf((acet_raw / acet_peak_val) * 0.6, 0.0, 1.0)
		if fractional_day > acet_peak_day * 2.0:
			acetaldehyde_level = minf(acetaldehyde_level, new_acet)
		else:
			acetaldehyde_level = new_acet
	else:
		acetaldehyde_level = 0.0

	# ── Hop Creep: dry hops cause diacetyl to rise slightly during cold phases ──
	# Hop enzymes restart minor fermentation, producing fresh diacetyl.
	# Light/medium loads: rises within current tier (won't cross into next)
	# Heavy loads (2+ lb/bbl): can push from Clean into Trace, but no further
	if dry_hop_oz > 0.0 and state in [FermentorState.COLD_CRASH, FermentorState.CONDITIONING]:
		var hop_load_lb_bbl: float = (dry_hop_oz / 16.0) / maxf(current_bbl, 0.1)
		var creep_rate: float = hop_load_lb_bbl * 0.003 / 24.0  # very slow creep
		# ALDC keeps clearing the precursor, so it blunts hop creep too.
		if aldc_dosed:
			creep_rate *= (1.0 - clampf(aldc_strength, 0.0, 1.0))
		var new_dia: float = clampf(diacetyl_level + creep_rate, 0.0, 1.0)
		# Cap based on hop load tier:
		#   Light (<1.0 lb/bbl): cap at 0.049 (stays Clean)
		#   Medium (1.0-2.0 lb/bbl): cap at 0.049 (stays Clean)
		#   Heavy (2.0+ lb/bbl): cap at 0.14 (can reach Trace, not Noticeable)
		var creep_cap: float = 0.049  # Clean ceiling
		if hop_load_lb_bbl >= 2.0:
			creep_cap = 0.14  # Trace ceiling
		diacetyl_level = minf(new_dia, creep_cap)

	# ── Yeast Autolysis: acetaldehyde rises if yeast not harvested ──────
	# Yeast sitting on the cone too long starts breaking down (autolysis)
	if state == FermentorState.COLD_CRASH and not yeast_already_harvested and cold_crash_days >= 3:
		var autolysis_days: float = float(cold_crash_days - 3) + (_total_hours_fermenting % 24) / 24.0
		var autolysis_rate: float = 0.025 / 24.0 * (1.0 + autolysis_days * 0.5)
		acetaldehyde_level = clampf(acetaldehyde_level + autolysis_rate, 0.0, 1.0)

	batch_data["diacetyl"] = diacetyl_level
	batch_data["acetaldehyde"] = acetaldehyde_level

	# ── Infection souring: once seeded, the bug grows over the batch, faster as
	# it establishes. Surfaces on tank reads and travels with the beer. ──
	if batch_data.get("infected", false):
		var sev: float = float(batch_data.get("infection_severity", 0.0))
		var grow: float = (0.015 / 24.0) * (1.0 + fractional_day * 0.35)
		batch_data["infection_severity"] = clampf(sev + grow, 0.0, 1.0)

	# ── Update temperature based on phase (gradual per hour) ──
	var target_temp: float = 68.0
	match state:
		FermentorState.FERMENTING:
			if fractional_day <= primary_end:
				target_temp = 50.0 if is_lager else 68.0
				batch_data["fermentation_phase"] = "Active"
			else:
				# Cleanup phase: raise temp to help yeast clean up off-flavors (d-rest bump)
				target_temp = (50.0 if is_lager else 68.0) + _strain_temp_bump_f
				batch_data["fermentation_phase"] = "Cleanup"
		FermentorState.D_REST:
			target_temp = 65.0 if is_lager else 72.0
			batch_data["fermentation_phase"] = "D-Rest"
		FermentorState.COLD_CRASH:
			# Yeast cool: drop temp so yeast flocculates for harvest
			# Dry-hopped beers stay warmer (55°F) to preserve hop oils
			# Non-dry-hopped beers go colder (34°F) for tighter floc
			var _is_dry_hopped: bool = dry_hop_oz > 0.0
			target_temp = 55.0 if _is_dry_hopped else (32.0 if is_lager else 34.0)
			batch_data["fermentation_phase"] = "Yeast Cool"
		FermentorState.CONDITIONING:
			# Cold maturation: hold at crash temp
			target_temp = 32.0 if is_lager else 34.0
			batch_data["fermentation_phase"] = "Cold Mature"
		FermentorState.READY:
			target_temp = 32.0
			batch_data["fermentation_phase"] = "Ready"
	# Temperature moves ~1.5°F/hr during cold crash (glycol cranked), ~0.5°F/hr otherwise
	var temp_rate: float = 1.5 if state == FermentorState.COLD_CRASH else 0.5
	current_temp_f = move_toward(current_temp_f, target_temp, temp_rate)

	# ── Sync batch_data fields ──
	batch_data["current_bbl"] = current_bbl


## How vigorously this tank is fermenting right now (0 = dormant, 1 = peak
## krausen). Mirrors the same phase-1/phase-2 gravity curve used above — krausen
## is most violent right after pitching and tapers off as attenuation finishes.
## Used by MessManager to scale blow-off mess size/frequency.
func fermentation_activity() -> float:
	if state in [FermentorState.EMPTY, FermentorState.CLEANING, FermentorState.FILTERING,
			FermentorState.COLD_CRASH, FermentorState.CONDITIONING, FermentorState.READY]:
		return 0.0
	if batch_data.size() == 0:
		return 0.0
	var fractional_day: float = _total_hours_fermenting / 24.0
	var primary_end: float = 4.0 if is_lager else 2.0
	var k1: float = 3.5 / primary_end
	if fractional_day <= primary_end:
		return clampf(exp(-k1 * fractional_day), 0.08, 1.0)
	# D-Rest / cleanup tail: krausen has mostly dropped, small residual off-gassing.
	var tail_day: float = fractional_day - primary_end
	return clampf(0.18 * exp(-0.6 * tail_day), 0.0, 0.18)


## How healthy the yeast is — affects how fast off-flavors are cleaned up.
## Returns a multiplier for off-flavor decay rate (higher = cleans faster).
## Healthy yeast: 1.0-1.3, stressed yeast: 0.5-0.8
func _get_yeast_health_factor() -> float:
	var factor: float = 1.0

	# Viability: fresh yeast (0.95+) cleans well, old yeast (0.7) is sluggish
	factor *= lerpf(0.6, 1.1, clampf((yeast_viability - 0.7) / 0.25, 0.0, 1.0))

	# Pitch rate: underpitching stresses yeast, overpitching is slightly better
	match pitch_rate_status:
		"Under":
			factor *= 0.7
		"Optimal":
			factor *= 1.0
		"Over":
			factor *= 1.1

	# Generation: repitched yeast is experienced but degrades past gen 6
	if yeast_generation <= 4:
		factor *= 1.0 + (yeast_generation - 1) * 0.05  # gen 2-4 slightly better
	else:
		factor *= maxf(0.6, 1.15 - (yeast_generation - 4) * 0.1)  # degrades past gen 4

	return factor


## Convert a total day count back to { "day": int, "month": int, "year": int }.
## Uses 28 days/month, 13 months/year (same as TimeManager).
static func _date_from_total_day(total: int) -> Dictionary:
	var days_per_month: int = 28
	var months_per_year: int = 13
	var days_per_year: int = days_per_month * months_per_year  # 364
	var y: int = ((total - 1) / days_per_year) + 1
	var remaining: int = (total - 1) % days_per_year
	var m: int = (remaining / days_per_month) + 1
	var d: int = (remaining % days_per_month) + 1
	return { "day": d, "month": m, "year": y }


## Returns how ready the yeast is for harvest based on cooling days.
## 0 days = not ready (yeast still in suspension), 1 day = early (less yeast),
## 2+ days = optimal. Returns a multiplier for cell count (0.4 to 1.0).
func get_harvest_readiness() -> Dictionary:
	if state != FermentorState.COLD_CRASH:
		return { "ready": false, "label": "Not cooling", "cell_mult": 0.0, "days": 0 }
	if cold_crash_days < 1:
		return { "ready": true, "label": "Very early — low yield", "cell_mult": 0.4, "days": cold_crash_days }
	elif cold_crash_days == 1:
		return { "ready": true, "label": "Early — moderate yield", "cell_mult": 0.7, "days": cold_crash_days }
	elif cold_crash_days <= 3:
		return { "ready": true, "label": "Optimal", "cell_mult": 1.0, "days": cold_crash_days }
	else:
		return { "ready": true, "label": "Overdue — autolysis risk", "cell_mult": 0.9, "days": cold_crash_days }


## Returns a human-readable off-flavor tier for a given level.
static func off_flavor_tier(level: float) -> String:
	if level < OFF_FLAVOR_CLEAN:
		return "Clean"
	elif level < OFF_FLAVOR_TRACE:
		return "Trace"
	elif level < OFF_FLAVOR_NOTICEABLE:
		return "Noticeable"
	else:
		return "Strong"


## Legacy daily tick — still called by tick_day() for day-boundary events
## (d-rest triggers, overhold counting, etc). ABV/gravity/temp are now
## handled by _tick_fermentation_hourly() so this just syncs the day counter.
func _tick_fermentation() -> void:
	if batch_data.size() == 0:
		return
	# Day counter stays in sync for UI and phase-transition logic
	batch_data["fermentation_day"] = days_fermenting
	batch_data["current_bbl"] = current_bbl

## Player confirms D-Rest is done → begin cooling for yeast harvest.
func complete_d_rest() -> void:
	if state != FermentorState.D_REST:
		return
	d_rest_done = true
	state = FermentorState.COLD_CRASH
	cold_crash_days = 0
	batch_data["fermentation_phase"] = "Yeast Cool"

## Player has harvested (or skipped harvest) → begin cold crash to maturation temp.
func complete_yeast_cool() -> void:
	if state != FermentorState.COLD_CRASH:
		return
	state = FermentorState.CONDITIONING
	batch_data["fermentation_phase"] = "Cold Mature"

## Everything the beer takes with it when it leaves this tank, `bbl` of it.
func _beer_facts(bbl: float, hop_yield_pct: float, hop_load_lb_bbl: float) -> Dictionary:
	var batch = {
		"recipe_name":       recipe_name,
		"target_style":      target_style,
		"actual_abv":        actual_abv,
		"actual_ibu":        actual_ibu,
		"actual_srm":        actual_srm,
		"mash_temp_f":       mash_temp_f,
		"mash_time_min":     mash_time_min,
		"body_score":        body_score,
		"knockout_temp_f":   knockout_temp_f,
		"missed_d_rest":     not d_rest_done,
		"overhold_days":     overhold_days,
		"tank_was_clean":    is_clean,
		"is_lager":          is_lager,
		"hop_age_months":    hop_age_months,
		"yeast_generation":  yeast_generation,
		"used_homegrown_hops": used_homegrown_hops,
		"used_homegrown_malt": used_homegrown_malt,
		"malt_quality":      float(batch_data.get("malt_quality", MaltQuality.PURCHASED)),
		"hop_quality":       float(batch_data.get("hop_quality", MaltQuality.PURCHASED)),
		"label_color":       batch_data.get("label_color", ""),
		"brew_id":           brew_id,
		"current_bbl":       bbl,
		"pre_loss_bbl":      current_bbl,
		"hop_yield_percent": hop_yield_pct,
		"hop_load_lb_per_bbl": hop_load_lb_bbl,
		"yeast_viability":   yeast_viability,
		"pitch_rate_status": pitch_rate_status,
		# Filtering data — used by FilteringSystem to calculate turbidity
		"grain_bill":        grain_bill,
		"total_hop_oz":      total_hop_oz,
		"dry_hop_oz":        dry_hop_oz,
		"biotrans_dry_hop_oz": biotrans_dry_hop_oz,
		"post_harvest_dry_hop_oz": post_harvest_dry_hop_oz,
		"biotrans_viability_penalty": biotrans_viability_penalty,
		"yeast_family":      batch_data.get("yeast_family", 0),
		"conditioning_days": conditioning_days,
		# Off-flavor levels at time of transfer — affects quality scoring.
		"diacetyl_at_transfer": diacetyl_level,
		"acetaldehyde_at_transfer": acetaldehyde_level,
		"dms_level": dms_level,
		"final_plato": current_plato,
		"og_plato": og_plato,
		# Infection travels with the beer (dirty/skipped CIP → seeded batch).
		"infected": batch_data.get("infected", false),
		"infection_type": batch_data.get("infection_type", ""),
		"infection_severity": batch_data.get("infection_severity", 0.0),
	}

	SourBeer.carry(batch_data, batch)
	# Carry additive dose flags (e.g. Chill-Guard dosed in the FV) forward so they
	# still reach quality scoring after this transfer/filter rebuilds the dict.
	for _e in EnzymeDatabase.all_enzymes():
		var _dk: String = EnzymeDatabase.dosed_key(_e["id"])
		if batch_data.get(_dk, false):
			batch[_dk] = true
			batch[EnzymeDatabase.strength_key(_e["id"])] = batch_data.get(EnzymeDatabase.strength_key(_e["id"]), 0.0)
	return batch

# ── Barrels (BeerBarrels) ────────────────────────────────────────────────────

## Done fermenting: the beer can be racked off into barrels, chilled or not.
func done_fermenting() -> bool:
	return state in [FermentorState.COLD_CRASH, FermentorState.CONDITIONING, FermentorState.READY]

func _hop_load() -> float:
	return HopYield.calculate_hop_load_lb_per_bbl(total_hop_oz, current_bbl)

## The beer that can be racked off (what the hops soaked up stays behind).
func rackable_gal() -> float:
	return current_bbl * HopYield.calculate_yield(_hop_load(), false) * 31.0

## Rack beer off into barrels; the rest stays in the tank. Returns the beer's facts.
func rack_off(gal: float) -> Dictionary:
	if not done_fermenting():
		return {}
	var hops := _hop_load()
	var keep := HopYield.calculate_yield(hops, false)
	var batch := _beer_facts(gal / 31.0, keep, hops)
	var _ls = get_node_or_null("/root/LearningSystem")
	if _ls:
		_ls.add_bbl_practice("cellar", gal / 31.0, _ls.PLAYER, clampf(1.0 - maxf(diacetyl_level, maxf(acetaldehyde_level, dms_level)), 0.0, 1.0) * (0.5 if batch["infected"] else 1.0))
	# The hops leave with the beer they were in, so what's left is no hoppier.
	var left := clampf(1.0 - gal / maxf(rackable_gal(), 0.01), 0.0, 1.0)
	total_hop_oz *= left
	dry_hop_oz *= left
	biotrans_dry_hop_oz *= left
	post_harvest_dry_hop_oz *= left
	current_bbl *= left
	if current_bbl * 31.0 < 1.0:
		current_bbl = 0.0
		state = FermentorState.CLEANING
		batch_data["status"] = "In Barrels"
		batch_data["fermentation_phase"] = "In Barrels"
		batch_data["current_vessel"] = "Barrels"
	batch_data["current_bbl"] = current_bbl
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		brew_log.update_batch(batch_data)
	return batch

func transfer_to_bright_tank(bbt = null) -> Dictionary:
	if state != FermentorState.READY:
		return {}

	# ── Hop Yield Loss ──
	# Hops absorb beer — heavier hop loads mean less liquid reaches the BBT.
	# This is the primary cost/flavor trade-off for heavily dry-hopped beers.
	# CellarTransfers Quality skill tree: chance of transferring as if the hop
	# load were 5% lighter — less beer soaked up by the hops on the way to the
	# BBT, but the batch's actual total_hop_oz/character is untouched, so the
	# beer tastes exactly the same. (Not an oxidation roll — this game doesn't
	# track O2 pickup until the beer is packaged.)
	var _tr_hop_oz_for_loss: float = total_hop_oz
	if _roll_quality("CellarTransfers"):
		_tr_hop_oz_for_loss *= 0.95
		print("[FermentorTank] CellarTransfers Quality proc: transferring as if hops were 5%% lighter")
	var hop_load_lb_bbl := HopYield.calculate_hop_load_lb_per_bbl(_tr_hop_oz_for_loss, current_bbl)
	var hop_yield_pct := HopYield.calculate_yield(hop_load_lb_bbl, true)
	var volume_after_hop_loss_bbl := current_bbl * hop_yield_pct
	var hop_loss_bbl := current_bbl - volume_after_hop_loss_bbl
	print("[FermentorTank] Hop yield: %.1f lb/bbl load → %.1f%% yield (lost %.1f bbl of %.1f bbl)" % [
		hop_load_lb_bbl, hop_yield_pct * 100.0, hop_loss_bbl, current_bbl])

	# ── Dead-leg loss ── beer left in header pipe that doesn't lead to the BBT.
	# Close the isolation valve past the BBT to avoid it. Same rule as knockout.
	# CellarTransfers Efficiency skill tree: less beer lost in transfer (a
	# guaranteed % cut, every transfer).
	var _dead_leg_gal: float = PipeAutoRouter.network_transfer_loss(self, bbt)
	var _tr_eff_pct: float = _skill_percent("CellarTransfers", "EFFICIENCY")
	if _tr_eff_pct > 0.0:
		_dead_leg_gal *= (1.0 - _tr_eff_pct / 100.0)
	# CellarTransfers Quantity skill tree: chance to save the REST of the
	# dead-leg loss too. Same idea as BrewKnockout — you can't transfer more
	# beer than the tank actually holds, so "bonus volume" just means an
	# occasional bigger save on top of Efficiency's guaranteed small one.
	var _tr_qty_pct: float = _skill_percent("CellarTransfers", "QUANTITY")
	if _dead_leg_gal > 0.05 and _tr_qty_pct > 0.0 and randf() < _tr_qty_pct / 100.0:
		print("[FermentorTank] CellarTransfers Quantity proc: saved the rest of the dead-leg loss (%.1f gal)" % _dead_leg_gal)
		_dead_leg_gal = 0.0
	if _dead_leg_gal > 0.05:
		volume_after_hop_loss_bbl = maxf(0.1, volume_after_hop_loss_bbl - _dead_leg_gal / 31.0)
		print("[FermentorTank] Dead-leg loss on transfer: %.1f gal" % _dead_leg_gal)
		var _gm = get_node_or_null("/root/GameManager")
		if _gm and _gm.has_method("show_toast"):
			_gm.show_toast("Lost %.1f gal to the header dead-leg on transfer — isolate the run past the tank." % _dead_leg_gal, 4.0)

	if HardPipe.beer_from(self, bbt, volume_after_hop_loss_bbl * 31.0):
		_catch_from_pipe()
	var batch := _beer_facts(volume_after_hop_loss_bbl, hop_yield_pct, hop_load_lb_bbl)

	# Report real cellar volume + a rough off-flavor-based quality proxy to
	# LearningSystem — drives the player's Cellar skill/Level.
	var _ls = get_node_or_null("/root/LearningSystem")
	if _ls:
		var _off_flavor: float = maxf(diacetyl_level, maxf(acetaldehyde_level, dms_level))
		var _cellar_q: float = clampf(1.0 - _off_flavor, 0.0, 1.0)
		if batch_data.get("infected", false):
			_cellar_q *= 0.5
		_ls.add_bbl_practice("cellar", volume_after_hop_loss_bbl, _ls.PLAYER, _cellar_q)

	# ── Update BrewLog status ──
	if batch_data.size() > 0:
		batch_data["status"] = "Conditioning"
		batch_data["fermentation_phase"] = "Transferred to BBT"
		if bbt and bbt.has_method("get"):
			batch_data["current_vessel"] = "BT #%d" % bbt.get("tank_id")
		var brew_log = get_node_or_null("/root/BrewLog")
		if brew_log:
			brew_log.update_batch(batch_data)

	# Pass batch_data to BBT if it can accept it
	if bbt and bbt.has_method("receive_batch"):
		bbt.receive_batch(batch)

	state = FermentorState.CLEANING
	return batch

## Prepare beer data for filtering. Does NOT empty the FV — beer stays in the tank
## and drains gradually as the filter pulls it out each hour.
## Returns { "batch_data": Dictionary, "turbidity_factors": TurbidityFactors } or empty.
## A control panel's run (`by_panel`) moves the beer through the pipe itself, and can stop and go
## on later: the hops take their share only once.
func transfer_to_filter(by_panel := false) -> Dictionary:
	if state != FermentorState.READY:
		return {}

	# ── Hop Yield Loss ──
	var hop_load_lb_bbl := HopYield.calculate_hop_load_lb_per_bbl(total_hop_oz, current_bbl)
	var hop_yield_pct := 1.0 if batch_data.get("filter_begun", false) else HopYield.calculate_yield(hop_load_lb_bbl, true)
	if by_panel:
		batch_data["filter_begun"] = true
	var volume_after_hop_loss_bbl := current_bbl * hop_yield_pct
	# Apply hop loss to the FV immediately (trub stays behind)
	current_bbl = volume_after_hop_loss_bbl
	print("[FermentorTank] Starting filter — Hop yield: %.1f lb/bbl → %.1f%% yield (%.1f BBL available)" % [
		hop_load_lb_bbl, hop_yield_pct * 100.0, current_bbl])

	if not by_panel and HardPipe.beer_from(self, null, volume_after_hop_loss_bbl * 31.0):
		_catch_from_pipe()
	var batch := _beer_facts(volume_after_hop_loss_bbl, hop_yield_pct, hop_load_lb_bbl)

	var turbidity = FilteringSystem.calculate_incoming_turbidity(
		grain_bill, total_hop_oz, dry_hop_oz,
		batch_data.get("yeast_family", 0),
		conditioning_days, is_lager)

	if batch_data.size() > 0:
		batch_data["status"] = "Filtering"
		batch_data["fermentation_phase"] = "Filtering"
		var brew_log = get_node_or_null("/root/BrewLog")
		if brew_log:
			brew_log.update_batch(batch_data)

	# FV stays in FILTERING state — beer drains gradually
	state = FermentorState.FILTERING
	return { "batch_data": batch, "turbidity_factors": turbidity }

## How cloudy the beer is, 0 … 1 (a turbidity meter's reading). While it ferments the yeast
## is all through it.
func cloudiness() -> float:
	if state == FermentorState.FERMENTING:
		return 0.95
	return FilteringSystem.calculate_incoming_turbidity(grain_bill, total_hop_oz, dry_hop_oz,
			batch_data.get("yeast_family", 0), conditioning_days, is_lager).incoming_turbidity

## Called by the filter each hour to drain beer from this FV.
## Returns the actual BBL drained (may be less than requested if tank is nearly empty).
func drain_bbl(amount: float) -> float:
	if state != FermentorState.FILTERING:
		return 0.0
	var actual = minf(amount, current_bbl)
	current_bbl -= actual
	if batch_data.size() > 0:
		batch_data["current_bbl"] = current_bbl
	if current_bbl <= 0.0:
		current_bbl = 0.0
		state = FermentorState.CLEANING
		batch_data["fermentation_phase"] = "Transferred"
		print("[FermentorTank] FV #%d fully drained — now cleaning" % tank_id)
	return actual

# ─── Background CIP timer ────────────────────────────────────────────────────

## Absolute game-minute clock (monotonic across days) the CIP timer runs on.
## Shared CipSupplies clock = world time + game-minutes spent on brew-day steps.
func _now_gm() -> float:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs != null and cs.has_method("now_gm"):
		return float(cs.now_gm())
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	return float(tm.total_day_count()) * 1440.0 + tm.minute_of_day

## Mirror this tank's CIP state into the global registry so the CIP hub can show
## it from any scene (brewing or outside). Cleared when idle.
func _sync_cip_registry() -> void:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs == null:
		return
	if cip_phase == "idle":
		if cs.has_method("clear_cip_status"):
			cs.clear_cip_status(tank_id)
	elif cs.has_method("set_cip_status"):
		cs.set_cip_status(tank_id, get_display_name(), cip_phase, cip_start_gm, cip_end_gm, int(cip_inputs.get("path", 0)), CipSession.spray_flow_gpm(self, String(cip_inputs.get("sprayball", "static"))) * float(cip_inputs.get("flow_share", 1.0)), cip_warm_minutes() if cip_phase == "caustic_running" else 0.0, cip_inputs.get("one_way", false))

## Start the caustic cycle running in the background for `minutes` game-minutes.
func start_cip_caustic(minutes: int, inputs: Dictionary) -> void:
	cip_inputs = inputs.duplicate(true)
	cip_phase = "caustic_running"
	cip_start_gm = _now_gm()
	cip_end_gm = cip_start_gm + float(minutes)
	_sync_cip_registry()

## Player stopped the caustic cycle early → credit only the elapsed minutes.
func stop_cip_caustic_early() -> void:
	if cip_phase != "caustic_running":
		return
	var req: float = float(cip_inputs.get("required_minutes", 1))
	var ran: float = clampf(_now_gm() - cip_start_gm - cip_warm_minutes(), 0.0, req)
	cip_inputs["caustic_run_minutes"] = int(round(ran))
	cip_inputs["did_caustic"] = true
	cip_phase = "caustic_done"
	_sync_cip_registry()

## Start the sani cycle in the background (rinse choice folded into inputs).
func start_cip_sani(minutes: int, did_rinse: bool) -> void:
	cip_inputs["did_rinse"] = did_rinse
	cip_phase = "sani_running"
	cip_start_gm = _now_gm()
	cip_end_gm = cip_start_gm + float(minutes)
	_sync_cip_registry()

## Minutes the wash spends warming up before its own clock starts (CipHeat).
func cip_warm_minutes() -> float:
	return float((cip_inputs.get("heat", {}) as Dictionary).get("warm", 0.0))

func cip_is_running() -> bool:
	return cip_phase == "caustic_running" or cip_phase == "sani_running"

func cip_minutes_left() -> int:
	return int(ceil(maxf(cip_end_gm - _now_gm(), 0.0)))

func cip_progress() -> float:
	var span: float = maxf(cip_end_gm - cip_start_gm, 0.01)
	return clampf((_now_gm() - cip_start_gm) / span, 0.0, 1.0)

## Advance the CIP timer if the current cycle's game-time has elapsed. Called from
## _process (in the brewery) and after load (catch-up when you return / wake).
func resolve_cip_timer() -> void:
	if cip_phase == "caustic_running" and _now_gm() >= cip_end_gm:
		cip_inputs["caustic_run_minutes"] = int(cip_inputs.get("required_minutes", 0))
		cip_inputs["did_caustic"] = true
		cip_phase = "caustic_done"
		_sync_cip_registry()
	elif cip_phase == "sani_running" and _now_gm() >= cip_end_gm:
		cip_inputs["did_sani"] = true
		_finish_cip()

## Sani finished → compute the Sinner's-circle result and apply it to the tank.
func _finish_cip() -> void:
	var result: Dictionary = CipSession.from_inputs(cip_inputs).compute()
	last_cip_result = result
	HardPipe.washed(cip_inputs.get("pipes", []), result)
	cip_phase = "idle"
	cip_inputs = {}
	cip_start_gm = 0.0
	cip_end_gm = 0.0
	_sync_cip_registry()
	apply_cip(result)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("%s: CIP finished — %s." % [get_display_name(), String(result.get("band", "done")).capitalize()], 3.0)

## Apply the outcome of a Clean-In-Place run (from CipSession.compute()).
## Empties + resets the tank like clean() does, then records the sanitation
## result: a good run knocks down any standing house infection, a bad/skipped
## run leaves a pending infection chance for the NEXT batch to roll against.
func apply_cip(result: Dictionary) -> void:
	var cleanliness: float = float(result.get("cleanliness", 0.0))
	# clean() resets the vessel to EMPTY/clean and clears batch data. It does NOT
	# touch the sanitation fields below, so set them afterward.
	if not is_clean:
		beer_stone = minf(beer_stone + CipSession.BEER_STONE_PER_BATCH, 1.0)   # acid takes it off
	clean()
	pending_infection_chance = float(result.get("infection_chance", 0.5))
	last_cip_band = String(result.get("band", ""))
	# A clean surface + working sanitizer beats back a lingering house infection.
	infection_load = clampf(infection_load - cleanliness * 0.8, 0.0, 1.0)
	if infection_load <= 0.05:
		infection_load = 0.0
		infection_type = ""
	print("[FermentorTank] CIP applied to FV #%d — band=%s, cleanliness=%.2f, pending infection=%.0f%%, house load=%.2f" % [
		tank_id, last_cip_band, cleanliness, pending_infection_chance * 100.0, infection_load])

## Roll whether THIS batch gets seeded with an infection, from the pending CIP
## chance (tank lane), the standing house infection_load, and — forward-compat —
## an infected repitched yeast flag (yeast lane, Phase 3). Writes the result onto
## batch_data so tank reads + the transfer batch carry it.
func _roll_batch_infection(recipe: Dictionary = {}) -> void:
	var infected: bool = false
	var itype: String = ""

	# 1) Pending chance from the last CIP.
	if pending_infection_chance > 0.0 and randf() < pending_infection_chance:
		infected = true
		itype = "pedio" if beer_stone > 0.4 else "lacto"

	# 2) Standing house infection (a neglected tank keeps re-infecting).
	if not infected and infection_load > 0.0 and randf() < infection_load:
		infected = true
		itype = infection_type if infection_type != "" else ("pedio" if beer_stone > 0.4 else "lacto")

	# 3) Yeast lane (Phase 3): repitched infected yeast carries the bug.
	if not infected and recipe.get("yeast_infected", false):
		infected = true
		itype = String(recipe.get("yeast_infection_type", "lacto"))

	if infected:
		infection_type = itype
		infection_load = maxf(infection_load, 0.5)  # the tank now harbours it (house infection)
		batch_data["infected"] = true
		batch_data["infection_type"] = itype
		batch_data["infection_severity"] = 0.0
		print("[FermentorTank] ⚠ FV #%d batch SEEDED with %s infection." % [tank_id, itype])
	else:
		batch_data["infected"] = false
		batch_data["infection_type"] = ""
		batch_data["infection_severity"] = 0.0

	# 4) Wort that came through a dirty welded line.
	if not batch_data["infected"] and recipe.get("dirty_pipe", false):
		_catch_from_pipe()

	# The pending chance is a one-shot — consumed whether or not it fired.
	pending_infection_chance = 0.0

## Beer that went through dirty welded pipe may have picked something up.
func _catch_from_pipe() -> void:
	if batch_data.get("infected", false) or randf() >= HardPipe.DIRTY_RISK:
		return
	batch_data["infected"] = true
	batch_data["infection_type"] = "lacto"
	batch_data["infection_severity"] = 0.0

func clean() -> void:
	# Disconnect hourly tick when tank is cleaned
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.hour_changed.is_connected(_on_hour_changed):
		tm.hour_changed.disconnect(_on_hour_changed)

	state    = FermentorState.EMPTY
	is_clean = true
	recipe_name = ""
	target_style = ""
	actual_abv = 0.0
	actual_ibu = 0.0
	actual_srm = 0.0
	days_fermenting = 0
	overhold_days   = 0
	cold_crash_days = 0
	d_rest_done = false
	is_lager = false
	yeast_already_harvested = false
	yeast_viability = 0.99
	pitch_rate_status = "Optimal"
	grain_bill = []
	total_hop_oz = 0.0
	dry_hop_oz = 0.0
	biotrans_dry_hop_oz = 0.0
	post_harvest_dry_hop_oz = 0.0
	biotrans_viability_penalty = 0.0
	conditioning_days = 0
	batch_data = {}
	brew_id = -1
	current_temp_f = 68.0
	current_gravity = 1.050
	current_plato = 12.0
	og_plato = 12.0
	fg_plato = 2.5
	diacetyl_level = 0.0
	acetaldehyde_level = 0.0
	dms_level = 0.0
	current_bbl = 0.0
	co2_produced_lbs_total = 0.0
	co2_recaptured_lbs = 0.0
	_total_hours_fermenting = 0
	_fermentation_start_hour = 0


## How much CO2 (lbs) this batch has made so far that a recovery system hasn't
## drawn off yet.
func get_recapturable_co2_lbs() -> float:
	return maxf(0.0, co2_produced_lbs_total - co2_recaptured_lbs)

## Draw off up to max_lbs of this tank's un-recaptured CO2. Returns the amount
## actually taken (less than requested if the tank hasn't made that much yet).
func draw_co2_lbs(max_lbs: float) -> float:
	var take: float = minf(maxf(max_lbs, 0.0), get_recapturable_co2_lbs())
	co2_recaptured_lbs += take
	return take

## Get the current real-time ABV. This value changes every game hour.
func get_current_abv() -> float:
	return batch_data.get("current_abv", 0.0)


## Returns true if the tank is currently in the biotransformation dry hop window.
## Ales: Day 2-3 of fermentation. Lagers: Day 3-4.
## Must be in FERMENTING state during active primary fermentation.
func is_in_biotrans_window() -> bool:
	if state != FermentorState.FERMENTING:
		return false
	if is_lager:
		return days_fermenting >= 3 and days_fermenting <= 4
	else:
		return days_fermenting >= 2 and days_fermenting <= 3


## Fraction (0-1) of the grain bill, by weight, that is cereal adjunct (flaked
## corn/rice/wheat/oats) — the starch high-temp α-amylase (Thin-It) helps liquefy.
func _adjunct_fraction(bill: Array) -> float:
	var total: float = 0.0
	var adjunct: float = 0.0
	for g in bill:
		if not (g is Dictionary):
			continue
		var lbs: float = float(g.get("lbs", 0.0))
		total += lbs
		var name: String = String(g.get("grain_name", "")).to_lower()
		if name.contains("flaked") or name.contains("rice") or name.contains("corn"):
			adjunct += lbs
	return (adjunct / total) if total > 0.0 else 0.0


## Returns true if dry hopping is available post-harvest (yeast already out).
func can_post_harvest_dry_hop() -> bool:
	# Only one post-harvest dry hop allowed per batch
	if post_harvest_dry_hop_oz > 0.0:
		return false
	return yeast_already_harvested and state in [
		FermentorState.COLD_CRASH, FermentorState.CONDITIONING, FermentorState.READY]


## Add dry hops to this fermentor. Called when the player dry-hops.
## hop_oz: total ounces of hops being added in this dry-hop addition.
## hop_names: Array of hop display names (for logging/display).
## is_biotrans: true if added during the biotransformation window.
## A weighed dry-hop lot is going in: blend its grade + crop age into the batch's
## hop score, oz-weighted against the hops already in (boil + earlier dry hops).
## Call BEFORE add_dry_hops() so total_hop_oz is still the "already in" amount.
func note_dry_hop_grade(oz: float, quality: float, age_months: int, homegrown: bool) -> void:
	if oz <= 0.0:
		return
	var prior: float = maxf(total_hop_oz, 0.0)
	var q0: float = float(batch_data.get("hop_quality", MaltQuality.PURCHASED))
	batch_data["hop_quality"] = (q0 * prior + quality * oz) / (prior + oz)
	hop_age_months = int(round((float(hop_age_months) * prior + float(age_months) * oz) / (prior + oz)))
	if homegrown:
		used_homegrown_hops = true

func add_dry_hops(hop_oz: float, hop_names: Array = [], is_biotrans: bool = false) -> void:
	# CellarDryHop Efficiency skill tree: less hops needed for the same character.
	var _dh_eff_pct: float = _skill_percent("CellarDryHop", "EFFICIENCY")
	if _dh_eff_pct > 0.0:
		hop_oz *= (1.0 - _dh_eff_pct / 100.0)
	# CellarDryHop Quantity skill tree: chance of +1 bonus hop character (a
	# little extra aroma oz doesn't cost the player anything extra).
	var _dh_bonus_oz: float = 0.0
	var _dh_qty_pct: float = _skill_percent("CellarDryHop", "QUANTITY")
	if _dh_qty_pct > 0.0 and randf() < _dh_qty_pct / 100.0:
		_dh_bonus_oz = maxf(0.1, hop_oz * 0.05)
		hop_oz += _dh_bonus_oz
		print("[FermentorTank] CellarDryHop Quantity bonus: +%.2f oz hop character" % _dh_bonus_oz)
	dry_hop_oz += hop_oz
	total_hop_oz += hop_oz
	var new_load := HopYield.calculate_hop_load_lb_per_bbl(total_hop_oz, current_bbl)

	var dry_hop_type: String = "standard"
	if is_biotrans:
		biotrans_dry_hop_oz += hop_oz
		dry_hop_type = "biotrans"
		# ── Apply yeast viability penalty ──
		# Calculate penalty based on TOTAL biotrans hop load (cumulative)
		var biotrans_lb_bbl := (biotrans_dry_hop_oz / 16.0) / maxf(current_bbl, 0.1)
		biotrans_viability_penalty = HopDatabase.biotrans_viability_penalty(biotrans_lb_bbl, yeast_generation)
		# Apply penalty to the yeast currently in the tank
		yeast_viability = clampf(yeast_viability - biotrans_viability_penalty, 0.0, 1.0)
		print("[FermentorTank] BIOTRANS dry hop: viability penalty %.1f%% → viability now %.1f%%" % [
			biotrans_viability_penalty * 100.0, yeast_viability * 100.0])
		# ── Unlock Brewer's Notebook entry ──
		var nb = get_node_or_null("/root/BrewersNotebook")
		if nb:
			nb.unlock_entry("biotrans_dry_hop")
	elif yeast_already_harvested:
		post_harvest_dry_hop_oz += hop_oz
		dry_hop_type = "post-harvest"
		# ── Unlock Brewer's Notebook entry ──
		var nb2 = get_node_or_null("/root/BrewersNotebook")
		if nb2:
			nb2.unlock_entry("post_harvest_dry_hop")

	# ── Hop Creep — dry hops contain enzymes that restart minor fermentation,
	# producing diacetyl as a byproduct. Only happens when yeast is still in
	# the tank (biotrans). Post-harvest = no yeast = no hop creep.
	if not yeast_already_harvested:
		var dry_hop_lb_bbl := (dry_hop_oz / 16.0) / maxf(current_bbl, 0.1)
		var hop_creep_bump: float = 0.05 if dry_hop_lb_bbl <= 2.0 else 0.10
		# CellarDryHop Quality skill tree: chance of a premium, clean aroma —
		# no hop-creep diacetyl bump this time.
		if _roll_quality("CellarDryHop"):
			hop_creep_bump = 0.0
			print("[FermentorTank] CellarDryHop Quality proc: premium aroma, no hop creep")
		diacetyl_level = clampf(diacetyl_level + hop_creep_bump, 0.0, 1.0)
		print("[FermentorTank] Hop creep: +%.0f%% diacetyl (dry hop load %.1f lb/bbl) → diacetyl now %.2f" % [
			hop_creep_bump * 100.0, dry_hop_lb_bbl, diacetyl_level])
		if batch_data.size() > 0:
			batch_data["diacetyl"] = diacetyl_level

	print("[FermentorTank] Dry hop (%s): +%.1f oz (%s) → total hops %.1f oz, load %.2f lb/bbl" % [
		dry_hop_type, hop_oz, ", ".join(hop_names) if hop_names.size() > 0 else "mixed", total_hop_oz, new_load])
	# Store in batch_data for brew log
	if not batch_data.has("dry_hop_additions"):
		batch_data["dry_hop_additions"] = []
	var tm = get_node_or_null("/root/TimeManager")
	batch_data["dry_hop_additions"].append({
		"oz": hop_oz,
		"hops": hop_names,
		"day": tm.total_day_count() if tm else 0,
		"hop_load_after": snapped(new_load, 0.01),
		"type": dry_hop_type,
		"is_biotrans": is_biotrans,
	})
	# Sync biotrans data to batch_data
	batch_data["biotrans_dry_hop_oz"] = biotrans_dry_hop_oz
	batch_data["post_harvest_dry_hop_oz"] = post_harvest_dry_hop_oz
	batch_data["biotrans_viability_penalty"] = biotrans_viability_penalty
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		brew_log.update_batch(batch_data)


# ── Honey (user 12-03) ────────────────────────────────────────────────────────
# Wild honey (ForestLife bee trees → CraftingInventory "honey", lb) goes in like
# hops: in the WHIRLPOOL (rides on the brew → applied at KO) or the FERMENTER
# (like a dry hop, while it's fermenting). It's 82 °Bx (FruitDB), ~95% fermentable:
# it lifts the OG in real Plato terms, barely moves the FG (more ABV, drier), and
# adds a honey note (+ a floral edge). Like hops, the later it goes in the more
# aroma survives — the whirlpool's heat drives some off.
#   wort lb   = bbl × 31 gal × 8.34 × SG
#   new OG °P = (wort extract + honey sugar) ÷ (wort lb + honey lb)
const HONEY_ITEM := "honey"
const HONEY_FERMENTABLE := 0.95
const HONEY_AROMA := {"whirlpool": 0.6, "fermenter": 1.0}
const HONEY_FULL_SHARE := 0.15   # honey at 15% of the extract = a full-strength honey note
const HONEY_NOTE_MAX := 1.2

## Blend `lbs` of honey into `bbl` of wort at og/fg °P → {og, fg, abv, d_plato, sugar_lbs, share}.
static func honey_blend(bbl: float, og: float, fg: float, lbs: float) -> Dictionary:
	var brix: float = FruitDB.brix("honey") / 100.0
	var wort_lb: float = maxf(bbl, 0.1) * 31.0 * 8.34 * (1.0 + og / 259.0)
	var sugar: float = lbs * brix
	var total: float = wort_lb + lbs
	var extract: float = wort_lb * og / 100.0 + sugar
	var og2: float = extract * 100.0 / total
	var fg2: float = (wort_lb * fg / 100.0 + sugar * (1.0 - HONEY_FERMENTABLE)) * 100.0 / total
	return {"og": og2, "fg": fg2, "abv": (og2 - fg2) * 0.516, "d_plato": og2 - og, "sugar_lbs": sugar,
			"share": sugar / maxf(extract, 0.01)}

## The honey note an addition gives: {note: intensity} (stage = whirlpool / fermenter).
static func honey_notes(share: float, stage: String) -> Dictionary:
	var h: float = minf(share / HONEY_FULL_SHARE, HONEY_NOTE_MAX) * float(HONEY_AROMA.get(stage, 1.0))
	return {"honey": h, "floral": h * 0.3}

## What adding `lbs` of honey to this tank would do (see honey_blend).
func honey_preview(lbs: float) -> Dictionary:
	return honey_blend(current_bbl, og_plato, fg_plato, lbs)

## "" if honey can go in now, else why not.
func honey_block_reason() -> String:
	if state != FermentorState.FERMENTING:
		return "Honey goes in while the yeast is still working (fermenting)."
	if current_bbl <= 0.0:
		return "The tank's empty."
	return ""

## Fermenter honey (already taken from inventory by the caller).
func add_honey(lbs: float) -> void:
	if lbs <= 0.0 or honey_block_reason() != "":
		return
	_apply_honey(lbs, "fermenter")

## Raises OG / FG / ABV, adds the honey note to the batch flavor, thins the body a touch.
func _apply_honey(lbs: float, stage: String) -> void:
	var p := honey_preview(lbs)
	var og_before := og_plato
	og_plato = float(p.og)
	fg_plato = float(p.fg)
	actual_abv = float(p.abv)
	if _total_hours_fermenting <= 0:
		current_plato = og_plato
		current_gravity = 1.0 + og_plato / 259.0
		batch_data["current_plato"] = current_plato
	batch_data["og_plato"] = og_plato
	batch_data["fg_plato"] = fg_plato
	batch_data["target_abv"] = actual_abv
	var notes := honey_notes(float(p.share), stage)
	batch_data["flavor_profile"] = FlavorProfile.merged(batch_data.get("flavor_profile", {}), [notes])
	var body: float = float(batch_data.get("flavor_body", -1.0))
	if body > 0.0:
		batch_data["flavor_body"] = body * (1.0 - 0.5 * float(p.share))   # honey ferments out — a lighter body
	if not batch_data.has("honey_additions"):
		batch_data["honey_additions"] = []
	var tm = get_node_or_null("/root/TimeManager")
	batch_data["honey_additions"].append({
		"lbs": lbs,
		"stage": stage,
		"day": tm.total_day_count() if tm else 0,
		"plato_added": snapped(og_plato - og_before, 0.01),
		"og_after": snapped(og_plato, 0.01),
		"abv_after": snapped(actual_abv, 0.01),
		"honey_note": snapped(float(notes.honey), 0.01),
	})
	batch_data["honey_lbs"] = float(batch_data.get("honey_lbs", 0.0)) + lbs
	print("[FermentorTank] Honey (%s): +%.0f lb → OG %.1f → %.1f °P, ABV now %.1f%%, honey note %.2f" % [stage, lbs, og_before, og_plato, actual_abv, float(notes.honey)])
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		brew_log.update_batch(batch_data)


# ── Sours and fruit (SourBeer) ────────────────────────────────────────────────

## The kettle's part, at knockout: sourness (mash or lactic acid) and lactose.
func _apply_sour_kettle(recipe: Dictionary) -> void:
	for k in ["beer_ph", "kettle_share", "lactic_oz", "sour_hours"]:
		if recipe.has(k):
			batch_data[k] = recipe[k]
	var notes: Array = []
	if SourBeer.is_soured(recipe):
		notes.append(SourBeer.sour_notes(float(recipe["beer_ph"]), float(recipe["kettle_share"]),
			SourBeer.vinegar_after_hours(float(recipe.get("sour_hours", 0.0)))))
	var lactose: float = float(recipe.get("lactose_added_lbs", 0.0))
	if lactose > 0.0:
		_set_gravity(SourBeer.lactose_blend(current_bbl, og_plato, fg_plato, lactose))
		batch_data["lactose_added_lbs"] = lactose
		notes.append(SourBeer.lactose_notes(lactose, current_bbl))
	if not notes.is_empty():
		batch_data["flavor_profile"] = FlavorProfile.merged(batch_data.get("flavor_profile", {}), notes)

## New OG / FG / ABV after something sugary went in; keeps how far along the ferment is.
func _set_gravity(g: Dictionary) -> void:
	var done: float = (og_plato - current_plato) / maxf(og_plato - fg_plato, 0.01)
	og_plato = float(g.og)
	fg_plato = float(g.fg)
	actual_abv = float(g.abv)
	current_plato = og_plato - (og_plato - fg_plato) * done
	current_gravity = 1.0 + current_plato / 259.0
	batch_data["og_plato"] = og_plato
	batch_data["fg_plato"] = fg_plato
	batch_data["target_abv"] = actual_abv
	batch_data["current_plato"] = current_plato
	batch_data["current_abv"] = (og_plato - current_plato) * 0.516

## Is the yeast still warm and working (so it'll eat the fruit's sugar)?
func yeast_working() -> bool:
	return state == FermentorState.FERMENTING or state == FermentorState.D_REST

## "" if fruit can go in now, else why not.
func fruit_block_reason() -> String:
	if not (state in [FermentorState.FERMENTING, FermentorState.D_REST, FermentorState.COLD_CRASH,
			FermentorState.CONDITIONING, FermentorState.READY]) or current_bbl <= 0.0:
		return "Fruit goes into a tank with beer in it."
	return ""

func fruit_preview(key: String, lbs: float) -> Dictionary:
	return SourBeer.fruit_blend(current_bbl, og_plato, fg_plato, key, lbs, yeast_working())

## The batch's fruit totals if `lbs` more went in (fruit_aim() reads them).
func fruit_totals(key: String, lbs: float) -> Dictionary:
	var juice: float = lbs * float(FruitDB.def(key).get("juice", 0.0))
	return {
		"fruit_lbs": float(batch_data.get("fruit_lbs", 0.0)) + lbs,
		"fruit_rate": float(batch_data.get("fruit_rate", 0.0)) + lbs / maxf(current_bbl, 0.1),
		"fruit_juice_lbs": float(batch_data.get("fruit_juice_lbs", 0.0)) + juice,
		"fruit_aim_lbs": float(batch_data.get("fruit_aim_lbs", 0.0)) + juice * SourBeer.aim_for(key) / 100.0,
	}

## Fruit into the fermenter (already taken from cold storage by the caller).
func add_fruit(key: String, lbs: float) -> void:
	if lbs <= 0.0 or fruit_block_reason() != "":
		return
	var working := yeast_working()
	batch_data.merge(fruit_totals(key, lbs), true)
	_set_gravity(fruit_preview(key, lbs))
	var note: float = lbs / maxf(current_bbl, 0.1) / SourBeer.FRUIT_FULL_RATE * (SourBeer.FRUIT_AROMA_FERMENTING if working else 1.0)
	batch_data["flavor_profile"] = FlavorProfile.merged(batch_data.get("flavor_profile", {}),
		[{str(SourBeer.FRUIT_NOTE.get(key, "fruit")): minf(note, 1.2)}])
	if not batch_data.has("fruit_additions"):
		batch_data["fruit_additions"] = []
	var tm = get_node_or_null("/root/TimeManager")
	batch_data["fruit_additions"].append({"fruit": key, "lbs": lbs, "day": tm.total_day_count() if tm else 0,
		"fermented": working, "fg_after": snapped(fg_plato, 0.01)})
	print("[FermentorTank] Fruit: +%.0f lb %s → FG %.1f °P, ABV %.1f%%" % [lbs, key, fg_plato, actual_abv])
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		brew_log.update_batch(batch_data)


## Record a tank read — returns the read data, or an empty dict if on cooldown.
## Only one read per game hour counts. Each read is a data point for the
## fermentation curve and grants yeast knowledge.
func take_tank_read() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return {}

	var current_game_hour: int = tm.total_day_count() * 24 + tm.hour
	var reads: Array = batch_data.get("tank_reads", [])

	# ── Enforce 1 read per game hour ──
	if not reads.is_empty():
		var last_read: Dictionary = reads[reads.size() - 1]
		if last_read.get("game_hour_stamp", -1) == current_game_hour:
			return {}  # Already took a read this hour

	# ── Build the read data point ──
	var hop_load := HopYield.calculate_hop_load_lb_per_bbl(total_hop_oz, current_bbl)
	var read_data: Dictionary = {
		"game_hour_stamp": current_game_hour,
		"game_day": tm.total_day_count(),
		"hour": tm.hour,
		"date_string": tm.formatted_date(),
		"fermentation_hour": _total_hours_fermenting,
		"plato": current_plato,
		"abv": batch_data.get("current_abv", 0.0),
		"gravity": current_gravity,
		"temp_f": current_temp_f,
		"diacetyl": diacetyl_level,
		"acetaldehyde": acetaldehyde_level,
		"phase": batch_data.get("fermentation_phase", "Unknown"),
		"hop_load_lb_per_bbl": snapped(hop_load, 0.01),
		"total_hop_oz": total_hop_oz,
		"dry_hop_oz": dry_hop_oz,
	}

	reads.append(read_data)
	batch_data["tank_reads"] = reads

	# Update BrewLog
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log:
		brew_log.update_batch(batch_data)

	print("[FermentorTank] Tank read #%d on FMT #%d: %.1f°P, ABV %.2f%%, %.1f°F, diacetyl=%.2f, hops=%.2f lb/bbl" % [
		reads.size(), tank_id, read_data["plato"], read_data["abv"], read_data["temp_f"], read_data["diacetyl"], hop_load])
	return read_data


# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"tank_id": tank_id,
		"state": state,
		"is_clean": is_clean,
		"cip_sprayball": cip_sprayball,
		"capacity_bbl": capacity_bbl,
		"footprint_tiles": footprint_tiles,
		"height_ft": height_ft,
		"cone_drop_ft": cone_drop_ft,
		"orientation": orientation,
		"tank_form": tank_form,
		"recipe_name": recipe_name,
		"target_style": target_style,
		"mash_temp_f": mash_temp_f,
		"mash_time_min": mash_time_min,
		"body_score": body_score,
		"actual_abv": actual_abv,
		"actual_ibu": actual_ibu,
		"actual_srm": actual_srm,
		"days_fermenting": days_fermenting,
		"ferment_days_total": ferment_days_total,
		"d_rest_done": d_rest_done,
		"knockout_temp_f": knockout_temp_f,
		"hop_age_months": hop_age_months,
		"yeast_generation": yeast_generation,
		"used_homegrown_hops": used_homegrown_hops,
		"used_homegrown_malt": used_homegrown_malt,
		"malt_quality":      float(batch_data.get("malt_quality", MaltQuality.PURCHASED)),
		"hop_quality":       float(batch_data.get("hop_quality", MaltQuality.PURCHASED)),
		"is_lager": is_lager,
		"overhold_days": overhold_days,
		"yeast_already_harvested": yeast_already_harvested,
		"yeast_viability": yeast_viability,
		"pitch_rate_status": pitch_rate_status,
		"grain_bill": grain_bill.duplicate(true),
		"total_hop_oz": total_hop_oz,
		"dry_hop_oz": dry_hop_oz,
		"biotrans_dry_hop_oz": biotrans_dry_hop_oz,
		"post_harvest_dry_hop_oz": post_harvest_dry_hop_oz,
		"biotrans_viability_penalty": biotrans_viability_penalty,
		"cold_crash_days": cold_crash_days,
		"conditioning_days": conditioning_days,
		"batch_data": batch_data.duplicate(true),
		"brew_id": brew_id,
		"current_temp_f": current_temp_f,
		"current_gravity": current_gravity,
		"current_plato": current_plato,
		"og_plato": og_plato,
		"fg_plato": fg_plato,
		"diacetyl_level": diacetyl_level,
		"acetaldehyde_level": acetaldehyde_level,
		"dms_level": dms_level,
		"aldc_dosed": aldc_dosed,
		"aldc_strength": aldc_strength,
		"current_bbl": current_bbl,
		"pending_infection_chance": pending_infection_chance,
		"infection_load": infection_load,
		"infection_type": infection_type,
		"beer_stone": beer_stone,
		"days_since_acid": days_since_acid,
		"last_cip_band": last_cip_band,
		"cip_phase": cip_phase,
		"cip_start_gm": cip_start_gm,
		"cip_end_gm": cip_end_gm,
		"cip_inputs": cip_inputs.duplicate(true),
		"meters": meters.duplicate(true),
		"_fermentation_start_hour": _fermentation_start_hour,
		"_total_hours_fermenting": _total_hours_fermenting,
		"_yeast_off_flavor_burden": _yeast_off_flavor_burden,
		"position_x": global_position.x,
		"position_y": global_position.y,
		"is_dynamic": get_meta("is_dynamic", false),
		"custom_name": custom_name,
		"paint": paint.duplicate(true),
		"stack_below_id": stack_below_id,
		"facing": facing,
		"co2_produced_lbs_total": co2_produced_lbs_total,
		"co2_recaptured_lbs": co2_recaptured_lbs,
	}

func load_save_data(data: Dictionary) -> void:
	state               = int(data.get("state", FermentorState.EMPTY))
	is_clean            = data.get("is_clean", true)
	cip_sprayball       = data.get("cip_sprayball", "static")
	recipe_name         = data.get("recipe_name", "")
	target_style        = data.get("target_style", "")
	mash_temp_f         = data.get("mash_temp_f", 152.0)
	mash_time_min       = int(data.get("mash_time_min", 45))
	body_score          = data.get("body_score", 0.5)
	actual_abv          = data.get("actual_abv", 0.0)
	actual_ibu          = data.get("actual_ibu", 0.0)
	actual_srm          = data.get("actual_srm", 0.0)
	days_fermenting     = int(data.get("days_fermenting", 0))
	ferment_days_total  = int(data.get("ferment_days_total", 14))
	d_rest_done         = data.get("d_rest_done", false)
	knockout_temp_f     = data.get("knockout_temp_f", 68.0)
	hop_age_months      = int(data.get("hop_age_months", 1))
	yeast_generation    = int(data.get("yeast_generation", 1))
	used_homegrown_hops = data.get("used_homegrown_hops", false)
	used_homegrown_malt = data.get("used_homegrown_malt", false)
	is_lager            = data.get("is_lager", false)
	overhold_days       = int(data.get("overhold_days", 0))
	yeast_already_harvested = data.get("yeast_already_harvested", false)
	yeast_viability     = data.get("yeast_viability", 0.99)
	pitch_rate_status   = data.get("pitch_rate_status", "Optimal")
	grain_bill          = data.get("grain_bill", [])
	total_hop_oz        = data.get("total_hop_oz", 0.0)
	dry_hop_oz          = data.get("dry_hop_oz", 0.0)
	biotrans_dry_hop_oz = data.get("biotrans_dry_hop_oz", 0.0)
	post_harvest_dry_hop_oz = data.get("post_harvest_dry_hop_oz", 0.0)
	biotrans_viability_penalty = data.get("biotrans_viability_penalty", 0.0)
	cold_crash_days     = int(data.get("cold_crash_days", 0))
	conditioning_days   = int(data.get("conditioning_days", 0))
	batch_data          = data.get("batch_data", {})
	brew_id             = int(data.get("brew_id", -1))
	current_temp_f      = data.get("current_temp_f", 68.0)
	current_gravity     = data.get("current_gravity", 1.050)
	current_plato       = data.get("current_plato", 12.0)
	og_plato            = data.get("og_plato", 12.0)
	fg_plato            = data.get("fg_plato", 2.5)
	diacetyl_level      = data.get("diacetyl_level", 0.0)
	acetaldehyde_level  = data.get("acetaldehyde_level", 0.0)
	dms_level           = data.get("dms_level", 0.0)
	aldc_dosed          = data.get("aldc_dosed", false)
	aldc_strength       = data.get("aldc_strength", 0.0)
	current_bbl         = data.get("current_bbl", 0.0)
	# A filter run lives only in the filter's scene and is never saved, so a tank
	# restored mid-filter would sit in FILTERING forever with beer still in it
	# (12-13 "filter not working"). Hand the rest back as READY so it can be
	# filtered again (the run tops up the same bright tank).
	if state == FermentorState.FILTERING:
		state = FermentorState.READY if current_bbl > 0.01 else FermentorState.CLEANING
		if state == FermentorState.READY and batch_data.size() > 0:
			batch_data["status"] = "Ready"
			batch_data["fermentation_phase"] = "Ready"
	pending_infection_chance = data.get("pending_infection_chance", 0.0)
	infection_load      = data.get("infection_load", 0.0)
	infection_type      = data.get("infection_type", "")
	beer_stone          = data.get("beer_stone", 0.0)
	days_since_acid     = int(data.get("days_since_acid", 0))
	last_cip_band       = data.get("last_cip_band", "")
	cip_phase           = data.get("cip_phase", "idle")
	cip_start_gm        = float(data.get("cip_start_gm", 0.0))
	cip_end_gm          = float(data.get("cip_end_gm", 0.0))
	cip_inputs          = data.get("cip_inputs", {})
	meters = PipeMeters.from_save(data.get("meters", []))
	PipeMeters.show_on.call_deferred(self)
	# Catch up a background CIP that finished while this tank's scene was unloaded
	# (player was in the cave/forest, or slept). Deferred so autoloads are ready.
	if cip_phase == "caustic_running" or cip_phase == "sani_running":
		resolve_cip_timer.call_deferred()
	_sync_cip_registry.call_deferred()   # keep the hub registry in step with this tank
	_fermentation_start_hour = int(data.get("_fermentation_start_hour", 0))
	_total_hours_fermenting  = int(data.get("_total_hours_fermenting", 0))
	_yeast_off_flavor_burden = data.get("_yeast_off_flavor_burden", 0.0)
	co2_produced_lbs_total = data.get("co2_produced_lbs_total", 0.0)
	co2_recaptured_lbs = data.get("co2_recaptured_lbs", 0.0)
	custom_name = data.get("custom_name", "")
	# Restore position if saved
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(data["position_x"], data["position_y"])
	# Restore capacity (may differ from default if dynamically created)
	capacity_bbl = data.get("capacity_bbl", capacity_bbl)
	# Restore size and re-apply the visual + base collision + floor pad (a restored
	# tank may be a different size than the scene default).
	footprint_tiles = data.get("footprint_tiles", footprint_tiles)
	height_ft = data.get("height_ft", height_ft)
	cone_drop_ft = data.get("cone_drop_ft", cone_drop_ft)
	orientation = data.get("orientation", orientation)
	tank_form = data.get("tank_form", tank_form)
	# A tank bought from the old fat catalog grows into the new tall-slim one (12-11).
	if orientation == "vertical" and not ceiling_mount:
		var up := VesselFactory.upgraded_fv_dims(capacity_bbl, tank_form, footprint_tiles)
		if not up.is_empty():
			footprint_tiles = float(up["footprint_tiles"])
			height_ft = float(up["height_ft"])
			cone_drop_ft = float(up["cone_drop_ft"])
	paint = TankPaint.normalized(data.get("paint", {}))
	facing = "north" if data.get("facing", "south") == "north" else "south"
	_apply_footprint()
	# Restore the stack link once ALL tanks are loaded (relink by tank_id, then the
	# base re-lays-out the stack heights + collision).
	stack_below_id = int(data.get("stack_below_id", -1))
	if stack_below_id >= 0:
		_relink_stack.call_deferred()

	# Reconnect the hourly fermentation tick. start_fermentation() wires this up for
	# a fresh brew, but a tank restored from a save would otherwise NEVER tick in
	# real time — gravity stays frozen at OG and the phase is stuck on "Filling"
	# until the next sleep. This was the "FV stuck in Filling" bug.
	if state in [FermentorState.FERMENTING, FermentorState.D_REST, FermentorState.COLD_CRASH, FermentorState.CONDITIONING]:
		var tm = get_node_or_null("/root/TimeManager")
		if tm and tm.has_signal("hour_changed") and not tm.hour_changed.is_connected(_on_hour_changed):
			tm.hour_changed.connect(_on_hour_changed)
