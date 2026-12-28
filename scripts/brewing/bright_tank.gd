# bright_tank.gd — Bright/Serving tank
extends StaticBody2D
class_name BrightTank

signal tapped(tank)
signal kicked(tank)

enum BrightTankState { EMPTY, CONDITIONING, SERVING, KICKED }

@export var tank_id: int = 0
@export var capacity_bbl: float = 15.0   # smallest STANDARD BBT is now 15 BBL
@export var is_clean: bool = true

## Which way the tank "faces" — the side its single keg loading zone is welded to.
## One of "south" (default), "west", "north", "east". Rotating the tank cycles this
## clockwise; the KegPalletStation re-seats itself to the matching side every frame.
@export var front_dir: String = "south"

## The four facings in clockwise (screen-space) order, used by rotate_front_cw().
const FRONT_ORDER := ["south", "west", "north", "east"]

## Bright tanks are SHORTER than fermentors and have almost no cone (a slightly
## dished bottom), so a bigger share of the height is straight-sided cylinder.
## These drive the shared VesselSilhouette (footprint + look + walk-behind window).
@export var footprint_tiles: float = 1.44   # 15 BBL BBT default
@export var height_ft: float = 8.58
@export var cone_drop_ft: float = 0.4
## Tank-farm mode: BBT on the outdoor roof deck; in the cellar only its cone hangs.
@export var ceiling_mount: bool = false

## Local Y of the floor contact (feet). Set by _apply_footprint().
var _feet_local_y: float = 40.0
var _hole_mat: ShaderMaterial = null
var _cached_player: Node2D = null
## Paint (user 12-13/14, like the FVs): body / dome+seams / pipes+manway, each a
## colour + a can finish (TankPaint). Drawn by the Blender art (TankArtRig).
var paint: Dictionary = TankPaint.default_paint()
var _rig: TankArtRig = null

func _ready() -> void:
	if not is_in_group("bright_tanks"):
		add_to_group("bright_tanks")
	_apply_footprint()
	# Guarantee this tank owns exactly one keg loading zone, welded to its front.
	# Deferred so the tank is fully in the tree (and its Visual sized) first.
	KegPalletStation.ensure_for.call_deferred(self)
var custom_name: String = ""  # Player-assigned name (empty = default "BBT #X")

## Rotate the tank's facing 90° clockwise (south → west → north → east → south).
## The keg loading zone follows to the new front side on the next frame.
func rotate_front_cw() -> void:
	var i: int = FRONT_ORDER.find(front_dir)
	if i < 0:
		i = 0
	set_facing(FRONT_ORDER[(i + 1) % FRONT_ORDER.size()])

## Same as front_dir, under the name VesselMoveManager restores when a move is cancelled.
var facing: String:
	get:
		return front_dir

## Turn it to face `f`. From the front the art is the same for south / east / west; a
## tank facing north shows its back (rows back to back).
func set_facing(f: String) -> void:
	front_dir = f if f in FRONT_ORDER else "south"
	if not ceiling_mount and is_node_ready():
		_apply_art(get_node_or_null("CipArm") as Node2D)

## The tank as E finds it: its footprint, not its tall body.
func interaction_rect() -> Rect2:
	return TankFloor.reach_rect(self) if not ceiling_mount else Rect2()

# ─── Footprint / body / walk-behind (shared VesselSilhouette) ────────────────

## True floor rect the tank occupies (for placement/spacing).
func footprint_rect_global() -> Rect2:
	return VesselSilhouette.footprint_rect_global(self, footprint_tiles, _feet_local_y)

## Build the shorter bright-tank silhouette, base collider, floor pad, window material.
func _apply_footprint() -> void:
	if ceiling_mount:
		var rc := VesselSilhouette.build(self, {
			"style": "ceiling_cone",
			"footprint_tiles": footprint_tiles,
			"cone_len_ft": maxf(cone_drop_ft + 1.8, 2.2),   # SHALLOW dish bottom (not a cone)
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
		"top_manway": capacity_bbl <= 5.0,   # nano 5 BBL BBT → prominent top manway
		"side_manway": capacity_bbl > 5.0,   # 15 BBL+ → oval side manway (faces south)
	})
	_feet_local_y = r["feet_local_y"]
	_hole_mat = r["hole_mat"]
	var visual := get_node_or_null("Visual") as ColorRect
	if visual:
		_body_full = Rect2(visual.position, visual.size)
	# Permanent CIP / spray-ball arm down to brewer height (see CipArm).
	var arm := get_node_or_null("CipArm") as CipArm
	if arm == null:
		arm = CipArm.new()
		arm.name = "CipArm"
		arm.tank = self
		add_child(arm)
	arm.material = _hole_mat
	arm.queue_redraw()
	_apply_art(arm)
	TankFloor.fit_reach(self, get_node_or_null("BrightTankInteractArea") as Area2D)

## The Blender render (assets/tanks/bbt_<bbl>) in the FVs' house look: hides the
## drawn silhouette; collision + floor pad take the render's floor depth.
func _apply_art(arm: Node2D) -> void:
	var key := TankArtRig.bbt_key(capacity_bbl)
	if key == "":
		if _rig and _rig.art:
			_rig.art.visible = false
		return
	if front_dir == "north" and TankArtRig.has_art(key + "_back"):
		key += "_back"
	for c in get_children():
		if (c is Polygon2D or c is Line2D) and c.name != "Footprint":
			c.visible = false
	if arm:
		arm.visible = false                  # the render has its own CIP arm
	var visual := get_node_or_null("Visual") as ColorRect
	if visual:
		visual.self_modulate = Color(1, 1, 1, 0)
	if _rig == null:
		_rig = TankArtRig.new()
	var fw := VesselSilhouette.footprint_size_px(footprint_tiles)
	_rig.setup(self, key, fw, _feet_local_y, paint)
	var fd := _rig.floor_depth()
	if fd > 0.0:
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
	_seat_front_valve()
	TankFloor.seat_shadow(self, _rig.art, _rig.mat)
	_seat_view()

## Does the tipped view (TankView) change how this tank looks?
func tank_leans() -> bool:
	return uses_art() and TankView.leans(_rig.meta)

var _lean_shown := -1.0
var _body_full := Rect2()                     # the "Visual" body box in the full view

## Everything that sits on the picture, at the angle the tanks are seen from now.
func _seat_view() -> void:
	_lean_shown = TankView.lean
	if not uses_art():
		return
	TankView.apply(_rig.art, _rig.meta)
	var visual := get_node_or_null("Visual") as ColorRect
	if visual:
		var body := _rig.body_rect() if TankView.lean < 1.0 else _body_full
		visual.position = body.position
		visual.size = body.size

func uses_art() -> bool:
	return _rig != null and _rig.art != null and _rig.art.visible

## The bottom valve square sits on the render's own outlet valve.
func _seat_front_valve() -> void:
	var v := get_node_or_null("FrontValve")
	if v and uses_art():
		v.set("valve_offset", _rig.outlet_local())
		v.position = _rig.outlet_local()
		v.set("draw_marker", front_dir != "north")   # nothing on the back of a tank
		v.queue_redraw()

func set_paint(p: Dictionary) -> void:
	paint = TankPaint.normalized(p)
	if _rig:
		_rig.set_paint(paint)

## Beer in the tank as a fraction of its capacity (several batches can stack up).
func beer_fill_fraction() -> float:
	# Beer promised to kegs that are still filling hasn't physically left the
	# tank yet — count it, so the level runs down WITH the kegs (user 12-17).
	var pending: float = _keg_pending_pints
	if (state == BrightTankState.EMPTY or state == BrightTankState.KICKED) and pending <= 0.0:
		return 0.0
	return clampf((pints_remaining + pending) / maxf(capacity_bbl * PINTS_PER_BBL, 1.0), 0.0, 1.0)

func beer_srm() -> float:
	var srm := float(batch_data.get("actual_srm", batch_data.get("srm", 6.0)))
	return srm if srm > 0.0 else 6.0

# ─── Level visible while beer moves (user 12-17) ──────────────────────────────
# The painted tank is solid steel, so a filter run filling it (or kegs drawing it
# down) showed nothing from the front. While beer is moving the shell fades to
# FILL_SEE so the level reads without walking behind the tank.
const FILL_SEE := 0.62
var _keg_pending_pints: float = 0.0
var _filling_from_filter: bool = false
var _draining_to_kegs: bool = false
var _flow_scan_t: float = 0.0

func _scan_flow() -> void:
	_filling_from_filter = false
	for f in get_tree().get_nodes_in_group("filters"):
		if is_instance_valid(f) and int(f.get("state")) == 1 and f.get("_target_bbt") == self:
			_filling_from_filter = true     # state 1 = RUNNING on all three filter types
			break
	var pending: float = 0.0
	for k in get_tree().get_nodes_in_group("beer_kegs"):
		if is_instance_valid(k) and k.has_method("pending_pints_from"):
			pending += float(k.pending_pints_from(self))
	_keg_pending_pints = pending
	_draining_to_kegs = pending > 0.0

## True while beer flows in (a filter run) or out (kegs filling).
func is_beer_moving() -> bool:
	return _filling_from_filter or _draining_to_kegs

func is_filling_from_filter() -> bool:
	return _filling_from_filter

func is_draining_to_kegs() -> bool:
	return _draining_to_kegs

func _process(delta: float) -> void:
	_cached_player = VesselSilhouette.update_occlusion(self, _cached_player, _feet_local_y, _hole_mat)
	TankFloor.tick(self, _cached_player, delta)
	if _lean_shown != TankView.lean:
		_seat_view()
	var cip_on := cip_is_running()
	_flow_scan_t -= delta
	if _flow_scan_t <= 0.0:
		_flow_scan_t = 0.2
		_scan_flow()
	if _rig and uses_art():
		var floor_see: float = CIP_SEE if cip_on else 0.0     # shell fades so the spray reads INSIDE
		if not cip_on and is_beer_moving():
			floor_see = FILL_SEE                              # filter / keg flow: show the level
		_rig.min_see = floor_see
		_rig.tick(delta, _cached_player, z_index == 1, 0.0 if cip_on else beer_fill_fraction(),
			KoPathwayOverlay._srm_color(beer_srm()), 0.0, _hole_mat)
	if cip_on:
		resolve_cip_timer()
	_update_cip_fx()
	if carb_active:
		_carb_elapsed_sec += delta
		var frac: float = _carb_elapsed_sec / maxf(_carb_target_sec, 0.1)
		carb_level = clampf(carb_target * frac, 0.0, carb_target)
		if _carb_elapsed_sec >= _carb_target_sec:
			_finish_carbonation()

# ─── CIP (same guided flow + background timer as the FVs: CipPopup) ──────────
# BBTs run the full Sinner's-circle CIP in game time (caustic → rinse → sani),
# with the pump cart hooked up and the spray head animating inside (CipTankFx).
const CIP_REG_BASE := 1000                    # registry ids: BBTs sit apart from FV ids
const CIP_SEE := 0.42                         # shell fade while a stage runs
@export var cip_sprayball: String = "static"  # static | rotary | gammajet (upgrade in the CIP popup)
var cip_phase: String = "idle"                # idle | caustic_running | caustic_done | sani_running
var cip_start_gm: float = 0.0
var cip_end_gm: float = 0.0
var cip_inputs: Dictionary = {}
var last_cip_result: Dictionary = {}
var last_cip_band: String = ""
var pending_infection_chance: float = 0.0
var beer_stone: float = 0.0                   # read by the CIP popup (no acid lane on BBTs yet)

## Key in CipSupplies.active_cips (FV ids are their tank_id; BBTs are offset).
func cip_reg_id() -> int:
	return CIP_REG_BASE + tank_id

## The render's own CIP arm port + bottom outlet (hose hook-up points).
func art_cip_ports() -> Dictionary:
	if not uses_art() or not _rig.meta.has("cip_port"):
		return {}
	return { "port": _rig.px_to_local(TankView.side_px(_rig.meta, TankArtRig._v2(_rig.meta.cip_port))), "outlet": _rig.outlet_local() }

## Inside shape (metres) + projection to tank-local px, for CipTankFx.
func cip3d_frame() -> Dictionary:
	if not uses_art():
		return {}
	var c3 = _rig.meta.get("cip3d", null)
	if not (c3 is Dictionary):
		return {}
	return { "geo": TankView.geo(_rig.meta), "o": _rig.px_to_local(TankArtRig._v2(c3.o)), "s": 0.5 * _rig.k }

func _now_gm() -> float:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs != null and cs.has_method("now_gm"):
		return float(cs.now_gm())
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	return float(tm.total_day_count()) * 1440.0 + tm.minute_of_day

func _sync_cip_registry() -> void:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs == null:
		return
	if cip_phase == "idle":
		if cs.has_method("clear_cip_status"):
			cs.clear_cip_status(cip_reg_id())
	elif cs.has_method("set_cip_status"):
		cs.set_cip_status(cip_reg_id(), get_display_name(), cip_phase, cip_start_gm, cip_end_gm)

func start_cip_caustic(minutes: int, inputs: Dictionary) -> void:
	cip_inputs = inputs.duplicate(true)
	cip_phase = "caustic_running"
	cip_start_gm = _now_gm()
	cip_end_gm = cip_start_gm + float(minutes)
	_sync_cip_registry()

func stop_cip_caustic_early() -> void:
	if cip_phase != "caustic_running":
		return
	var req: float = float(cip_inputs.get("required_minutes", 1))
	var ran: float = clampf(_now_gm() - cip_start_gm, 0.0, req)
	cip_inputs["caustic_run_minutes"] = int(round(ran))
	cip_inputs["did_caustic"] = true
	cip_phase = "caustic_done"
	_sync_cip_registry()

func start_cip_sani(minutes: int, did_rinse: bool) -> void:
	cip_inputs["did_rinse"] = did_rinse
	cip_phase = "sani_running"
	cip_start_gm = _now_gm()
	cip_end_gm = cip_start_gm + float(minutes)
	_sync_cip_registry()

func cip_is_running() -> bool:
	return cip_phase == "caustic_running" or cip_phase == "sani_running"

func cip_minutes_left() -> int:
	return int(ceil(maxf(cip_end_gm - _now_gm(), 0.0)))

func cip_progress() -> float:
	var span: float = maxf(cip_end_gm - cip_start_gm, 0.01)
	return clampf((_now_gm() - cip_start_gm) / span, 0.0, 1.0)

func resolve_cip_timer() -> void:
	if cip_phase == "caustic_running" and _now_gm() >= cip_end_gm:
		cip_inputs["caustic_run_minutes"] = int(cip_inputs.get("required_minutes", 0))
		cip_inputs["did_caustic"] = true
		cip_phase = "caustic_done"
		_sync_cip_registry()
	elif cip_phase == "sani_running" and _now_gm() >= cip_end_gm:
		cip_inputs["did_sani"] = true
		_finish_cip()

func _finish_cip() -> void:
	var result: Dictionary = CipSession.from_inputs(cip_inputs).compute()
	last_cip_result = result
	cip_phase = "idle"
	cip_inputs = {}
	cip_start_gm = 0.0
	cip_end_gm = 0.0
	_sync_cip_registry()
	apply_cip(result)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("%s: CIP finished — %s." % [get_display_name(), String(result.get("band", "done")).capitalize()], 3.0)

## Outcome of a CIP: empties + resets the tank (what the old one-click CIP did)
## and records the sanitation band. A skipped step still leaves it dirty.
func apply_cip(result: Dictionary) -> void:
	state = BrightTankState.EMPTY
	batch_data = {}
	pints_remaining = 0.0
	pints_total = 0.0
	quality_result = null
	filter_result = null
	was_filtered = false
	carb_active = false
	is_carbonated = false
	carb_level = 0.0
	last_cip_band = String(result.get("band", ""))
	pending_infection_chance = float(result.get("infection_chance", 0.0))
	is_clean = last_cip_band != "skipped"
	print("[BrightTank] CIP applied to BT #%d — band=%s, cleanliness=%.2f" % [
		tank_id, last_cip_band, float(result.get("cleanliness", 0.0))])

## The "being cleaned" animation (pump hoses + spray head inside) while a CIP is on.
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
		n.material = _hole_mat
		add_child(n)

## Returns the display name for this tank (custom name or default).
func get_display_name() -> String:
	if custom_name != "":
		return custom_name
	return "BBT %d" % tank_id

var state: int = BrightTankState.EMPTY
var batch_data: Dictionary = {}
var quality_result = null
var days_since_packaged: int = 0
var pints_remaining: float   = 0.0
var pints_total: float       = 0.0
const PINTS_PER_BBL: float   = 248.0

# ── Filtering results (set during receive_batch) ─────────────────────────
var filter_result = null        # FilteringSystem.FilterResult
var was_filtered: bool = false  # true once filtering step is complete

# ── Carbonation (CellarCarbonation skill tree) ──────────────────
# Real force-carbonation without agitation takes several days to fully dissolve
# and equilibrate at serving pressure. Compressed to a real-time wait here, the
# same pattern as the boil kettle timer (BrewhouseManager.start_boil()).
signal carbonation_started(target_seconds: float)
signal carbonation_complete()

var carb_active: bool = false
var is_carbonated: bool = false
var carb_level: float = 0.0        # current volumes of CO2 (0 = flat)
var carb_target: float = 2.4       # target volumes of CO2 for this batch's style
var carb_range_min: float = 2.2    # bottom of the style's true-to-brand carb range
var carb_range_max: float = 2.5    # top of the style's true-to-brand carb range
var co2_lbs_used: float = 0.0      # CO2 spent carbonating this batch (informational)
var _carb_elapsed_sec: float = 0.0
var _carb_target_sec: float = 150.0
const BASE_CARB_SECONDS: float = 150.0   # baseline real-time wait (a multi-day soak, compressed)

## True if this tank already holds part of the same brew (an interrupted filter
## run), still uncarbonated, so a resumed run can top it up.
func holds_partial_of(data: Dictionary) -> bool:
	if state != BrightTankState.CONDITIONING or is_carbonated or carb_active:
		return false
	var bid = data.get("brew_id", null)
	return bid != null and int(bid) >= 0 and batch_data.get("brew_id", null) != null \
			and int(batch_data.get("brew_id", -1)) == int(bid)

## Can a filter run start pouring this batch into the tank? Empty, or topping up
## the same brew left half-filtered.
func can_take_filter_run(data: Dictionary) -> bool:
	if cip_phase != "idle" and cip_phase != "":
		return false                         # mid-CIP: hooked to the pump, full of chemical
	return state == BrightTankState.EMPTY or holds_partial_of(data)

## Get the tank ready for a flow-through filter run of `batch_bbl`: a fresh tank
## starts empty and fills; a half-filled one (same brew) keeps its beer and the
## run adds the rest on top.
func begin_filter_run(data: Dictionary, filter_type: int, batch_bbl: float) -> void:
	if holds_partial_of(data):
		pints_total = minf(pints_remaining + batch_bbl * PINTS_PER_BBL, capacity_bbl * PINTS_PER_BBL)
		return
	receive_batch(data, filter_type, {})
	pints_remaining = 0.0
	# pints_total = BATCH size (not tank capacity) so the fill bar reads correctly
	pints_total = batch_bbl * PINTS_PER_BBL

## Receive beer from the fermentor after filtering.
##
## filter_type: FilterEquipmentDatabase.FilterType enum (default NONE = skip)
## run_data: results from the filter minigame (DE pressure/dosing, centrifuge RPM, etc.)
##   Passed straight through to FilteringSystem.apply_filter().
##   If empty, defaults are used (useful for cross flow which needs no player input).
func receive_batch(data: Dictionary, filter_type: int = 0, run_data: Dictionary = {}) -> void:
	batch_data = data
	days_since_packaged = 0
	pints_total         = capacity_bbl * PINTS_PER_BBL
	pints_remaining     = pints_total
	state = BrightTankState.CONDITIONING
	is_clean = false
	carb_active = false
	is_carbonated = false
	carb_level = 0.0
	carb_target = 0.0
	carb_range_min = 0.0
	carb_range_max = 0.0
	co2_lbs_used = 0.0
	_carb_elapsed_sec = 0.0
	_carb_target_sec = BASE_CARB_SECONDS

	# ── Calculate incoming turbidity ──
	var grain_bill: Array = data.get("grain_bill", [])
	var total_hop_oz: float = data.get("total_hop_oz", 0.0)
	var dry_hop_oz: float = data.get("dry_hop_oz", 0.0)
	var yeast_family: int = data.get("yeast_family", 0)
	var cond_days: int = data.get("conditioning_days", 0)
	var is_lager: bool = data.get("is_lager", false)

	var turbidity = FilteringSystem.calculate_incoming_turbidity(
		grain_bill, total_hop_oz, dry_hop_oz, yeast_family, cond_days, is_lager)

	# ── Apply filter with player's run data ──
	filter_result = FilteringSystem.apply_filter(turbidity, filter_type, run_data)
	was_filtered = true

	# Subtract beer lost during filtering (DE blowouts)
	var beer_lost = filter_result.beer_lost_bbl
	if beer_lost > 0.0:
		var current_bbl = data.get("current_bbl", capacity_bbl)
		var adjusted_bbl = max(0.0, current_bbl - beer_lost)
		pints_total = (adjusted_bbl / max(capacity_bbl, 0.01)) * capacity_bbl * PINTS_PER_BBL
		pints_remaining = pints_total
		batch_data["beer_lost_filtering_bbl"] = beer_lost

	# Store filtering data in batch_data for BrewLog / UI
	batch_data["incoming_turbidity"] = filter_result.incoming_turbidity
	batch_data["post_filter_turbidity"] = filter_result.post_filter_turbidity
	batch_data["filter_name"] = filter_result.filter_name
	batch_data["clarity_power_used"] = filter_result.clarity_power_used
	batch_data["turbidity_description"] = FilteringSystem.turbidity_description(
		filter_result.post_filter_turbidity)

	_calculate_quality()

# ── Barrels (BeerBarrels) ────────────────────────────────────────────────────

## How this beer was filtered, to go with it into the barrel.
func filter_facts() -> Dictionary:
	if filter_result == null:
		return {}
	return {"turbidity": filter_result.post_filter_turbidity, "type": filter_result.filter_type, "name": filter_result.filter_name}

## Draw flat beer off into a barrel.
func take_pints(pints: float) -> void:
	pints_remaining = maxf(0.0, pints_remaining - pints)
	if pints_remaining <= 0.5:
		pints_remaining = 0.0
		state = BrightTankState.KICKED
		kicked.emit(self)

## Beer back from the barrel: flat, and as clear as it went in.
func receive_barrels(data: Dictionary, filter: Dictionary, pints: float) -> void:
	data["salts_noted"] = true
	receive_batch(data)
	pints_total = pints
	pints_remaining = pints
	if not filter.is_empty():
		filter_result.post_filter_turbidity = float(filter["turbidity"])
		filter_result.filter_type = int(filter["type"])
		filter_result.filter_name = str(filter["name"])
		batch_data["post_filter_turbidity"] = filter_result.post_filter_turbidity
		batch_data["filter_name"] = filter_result.filter_name
		batch_data["turbidity_description"] = FilteringSystem.turbidity_description(filter_result.post_filter_turbidity)
	batch_data["salts_noted"] = false      # it's a new beer: taste it again
	_calculate_quality()

## Start force-carbonating this tank's beer. Returns "" on success or a reason
## string on failure (surfaced to the player via a toast).
func start_carbonation() -> String:
	if state != BrightTankState.CONDITIONING:
		return "This tank isn't holding conditioning beer."
	if carb_active:
		return "Already carbonating."
	if is_carbonated:
		return "Already carbonated — ready to tap."

	var target: float = _target_carb_volumes_for_batch()

	# CO2 usage: 1 volume of CO2 per barrel weighs ~0.508 lb (117.3 L/bbl at
	# 1.96 g of CO2 per liter per volume — the real definition of "volumes of
	# CO2"), less with CellarCarbonation EFFICIENCY.
	var eff_pct: float = SkillTreeDatabase.max_effect(
		"CellarCarbonation", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	var bbl: float = pints_remaining / PINTS_PER_BBL
	var needed_lbs: float = target * bbl * 0.508 * (1.0 - eff_pct / 100.0)

	var supply = get_node_or_null("/root/Co2Supply")
	if supply != null and not supply.has(needed_lbs):
		return "Not enough CO2 in the brewery supply (need %.1f lb, have %.1f lb)." % [
			needed_lbs, supply.co2_lbs]

	carb_target = target
	carb_level = 0.0
	co2_lbs_used = needed_lbs
	if supply != null:
		supply.consume(needed_lbs)

	var speed_pct: float = SkillTreeDatabase.max_effect(
		"CellarCarbonation", "SPEED", "percent", SkillTreeProgress.unlocked)
	_carb_target_sec = maxf(20.0, BASE_CARB_SECONDS * (1.0 - speed_pct / 100.0))
	_carb_elapsed_sec = 0.0
	carb_active = true
	carbonation_started.emit(_carb_target_sec)
	return ""

## 0-1 progress through the current carbonation soak (1.0 once carbonated).
func get_carb_progress() -> float:
	if not carb_active:
		return 1.0 if is_carbonated else 0.0
	return clampf(_carb_elapsed_sec / maxf(_carb_target_sec, 0.1), 0.0, 1.0)

func _finish_carbonation() -> void:
	carb_active = false
	is_carbonated = true

	# QUALITY: chance of dead-on carbonation (locks exactly to style target)
	var quality_pct: float = SkillTreeDatabase.max_effect(
		"CellarCarbonation", "QUALITY", "percent", SkillTreeProgress.unlocked)
	if quality_pct > 0.0 and randf() * 100.0 < quality_pct:
		carb_level = carb_target
	else:
		carb_level = maxf(0.0, carb_target + randf_range(-0.3, 0.3))
	batch_data["carb_level"] = carb_level
	batch_data["carb_target"] = carb_target
	batch_data["carb_range_min"] = carb_range_min
	batch_data["carb_range_max"] = carb_range_max
	batch_data["co2_lbs_used"] = co2_lbs_used
	_calculate_quality()  # refresh quality_result now that carbonation accuracy is known
	carbonation_complete.emit()
	print("[BrightTank] BT #%d carbonation complete: %.2f / %.2f volumes (CO2 used %.1f lb)" % [
		tank_id, carb_level, carb_target, co2_lbs_used])

	# QUANTITY: chance to also carbonate a second flat, conditioning BBT for free
	var qty_pct: float = SkillTreeDatabase.max_effect(
		"CellarCarbonation", "QUANTITY", "percent", SkillTreeProgress.unlocked)
	if qty_pct > 0.0 and randf() * 100.0 < qty_pct:
		_try_bonus_carbonate_another_tank()

## CellarCarbonation Quantity proc: also carbonate another flat, conditioning
## bright tank for free — the same CO2 delivery run covers a second tank.
func _try_bonus_carbonate_another_tank() -> void:
	for node in get_tree().get_nodes_in_group("bright_tanks"):
		if node == self or not (node is BrightTank):
			continue
		var bt: BrightTank = node
		if bt.state == BrightTankState.CONDITIONING and not bt.is_carbonated and not bt.carb_active:
			bt.carb_target = bt._target_carb_volumes_for_batch()
			bt.carb_level = bt.carb_target
			bt.is_carbonated = true
			bt.batch_data["carb_level"] = bt.carb_level
			bt.batch_data["carb_target"] = bt.carb_target
			bt.batch_data["carb_range_min"] = bt.carb_range_min
			bt.batch_data["carb_range_max"] = bt.carb_range_max
			bt.batch_data["co2_lbs_used"] = 0.0
			bt._calculate_quality()
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				var msg: String = "Bonus! CellarCarbonation Quantity also carbonated %s for free." % \
					bt.get_display_name()
				gm.show_toast(msg, 3.0)
			print("[BrightTank] CellarCarbonation Quantity proc: bonus-carbonated %s" %
				bt.get_display_name())
			return

## Target volumes of CO2 for this tank's batch, from its style's true-to-brand
## carbonation range (BeerStyleDatabase.carb_min/carb_max — see that file for
## the full per-style table). Also records the range itself on the tank so the
## brand-score and pour-foam systems can check "inside the range", not just
## distance from one point. Falls back to a yeast-family-level guess if the
## batch has no recognized style_name (e.g. a very old save).
func _target_carb_volumes_for_batch() -> float:
	# Fermentors hand the style over as "target_style"; "style_name" is the older key.
	var style_key: String = String(batch_data.get("style_name", batch_data.get("target_style", "")))
	var style = BeerStyleDatabase.get_style(style_key)
	if style != null:
		carb_range_min = style.carb_min
		carb_range_max = style.carb_max
		return (style.carb_min + style.carb_max) / 2.0
	var yeast_family: int = int(batch_data.get("yeast_family", 0))
	var fallback: float = _target_carb_volumes_for_yeast_fallback(yeast_family)
	carb_range_min = maxf(2.0, fallback - 0.15)
	carb_range_max = fallback + 0.15
	return fallback

## Last-resort target when a batch has no recognized style_name — a rough
## proxy by yeast family alone (English soft; German wheat/Belgian bright;
## everything else the common American range). Superseded by real per-style
## ranges above whenever style_name is known.
func _target_carb_volumes_for_yeast_fallback(yeast_family: int) -> float:
	match yeast_family:
		BeerStyleDatabase.YeastFamily.BAVARIAN_WHEAT:
			return 3.2
		BeerStyleDatabase.YeastFamily.ABBEY_GOLD:
			return 3.0
		BeerStyleDatabase.YeastFamily.PUB_CLASSIC:
			return 2.1
		BeerStyleDatabase.YeastFamily.OLD_COUNTRY:
			return 2.6
		_:
			return 2.4

## Legacy "Tap (Start Serving)" step. The button is gone (user 12-17: "why?") —
## carbonated beer kegs / cans / bottles straight from CONDITIONING. Kept so old
## saves and scripts that still call it don't break.
func tap() -> void:
	if state == BrightTankState.CONDITIONING and is_carbonated:
		state = BrightTankState.SERVING
		tapped.emit(self)

## Carbonated beer in the tank, ready to leave it (keg, can, bottle).
func is_ready_to_package() -> bool:
	return (state == BrightTankState.CONDITIONING or state == BrightTankState.SERVING) \
			and is_carbonated and not carb_active and pints_remaining > 0.0

func pour_pint(pints: float = 1.0) -> float:
	if not is_ready_to_package():
		return 0.0
	var poured   = min(pints, pints_remaining)
	pints_remaining -= poured
	if pints_remaining <= 0:
		state = BrightTankState.KICKED
		kicked.emit(self)
	return poured

# ─── Packaging source interface (used by CanningRun/PackagingLine) ────────────
# A uniform API so the bottler/can line can pull from a BBT, foeder, or barrel
# rack interchangeably. 1 US gallon = 8 US pints.
func pkg_ready() -> bool:
	return is_ready_to_package()
func pkg_pints() -> float:
	return pints_remaining
func pkg_draw_pints(p: float) -> float:
	return pour_pint(p)
func pkg_batch() -> Dictionary:
	return batch_data
func pkg_display() -> String:
	return get_display_name()

func tick_day() -> void:
	if state in [BrightTankState.CONDITIONING, BrightTankState.SERVING]:
		days_since_packaged += 1
		batch_data["cellar_days"] = days_since_packaged
		if quality_result != null:
			quality_result.total_score = BeerQualityCalculator.aged(quality_result.total_score, batch_data, 0.0)

func get_quality_score() -> float:
	if quality_result == null:
		return 0.0
	return quality_result.total_score

func _calculate_quality() -> void:
	var batch = BeerQualityCalculator.batch_from_data(batch_data)
	# Fresh-Lock is added here at the BBT (Chill-Guard rides in from the FV).
	batch.fresh_lock_strength  = EnzymeDatabase.brew_strength(batch_data, "fresh_lock")
	batch.days_since_packaged = days_since_packaged
	var fk = get_node_or_null("/root/FlavorKnowledge")
	if fk:
		batch.mastery_bridges = fk.bridge_set()
	# ── Filtering data ──
	if was_filtered and filter_result != null:
		batch.was_filtered = true
		batch.post_filter_turbidity = filter_result.post_filter_turbidity
		batch.filter_type = filter_result.filter_type
	quality_result = BeerQualityCalculator.score(batch)
	# Ride along on batch_data so kegs / packaged cases (which copy it) know how
	# much of their quality is flavor — CUP judging swaps in the judge's palate.
	BeerQualityCalculator.stamp(batch_data, quality_result)
	batch_data["cellar_days"] = days_since_packaged
	_note_salts()

## First taste of a batch: what the salts (or a sour's sourness) did goes in the Brewer's Notebook, once.
func _note_salts() -> void:
	if batch_data.get("salts_noted", false):
		return
	batch_data["salts_noted"] = true
	var style := str(batch_data.get("target_style", ""))
	var srm := float(batch_data.get("actual_srm", 0.0))
	var c := BrewSalts.check(batch_data.get("salts", {}), style, str(batch_data.get("water", "city")), srm, float(batch_data.get("water_ppm", -1.0)))
	if SourFinish.applies(style):      # salts do nothing for a sour or a barrel stout
		c = {"say": "", "clue": SourFinish.clue(SourFinish.check(batch_data))}
	var nb = get_node_or_null("/root/BrewersNotebook")
	if nb:
		nb.unlock_entry("peak_freshness")
		nb.note_salts(style, srm, c, str(batch_data.get("water", "city")), bool(batch_data.get("water_read", false)))
	var bl = get_node_or_null("/root/BrewLog")
	if bl:
		bl.note_first_taste(int(batch_data.get("brew_id", -1)), quality_result.total_score, srm, c)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast") and BrewSalts.clue(c) != "":
		gm.show_toast("First taste of %s: %s" % [str(batch_data.get("recipe_name", style)), BrewSalts.clue(c)], 5.0)

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var data := {
		"tank_id": tank_id,
		"state": state,
		"is_clean": is_clean,
		"capacity_bbl": capacity_bbl,
		"footprint_tiles": footprint_tiles,
		"height_ft": height_ft,
		"cone_drop_ft": cone_drop_ft,
		"batch_data": batch_data.duplicate(true),
		"days_since_packaged": days_since_packaged,
		"pints_remaining": pints_remaining,
		"pints_total": pints_total,
		"was_filtered": was_filtered,
		"custom_name": custom_name,
		"paint": paint.duplicate(true),
		"front_dir": front_dir,
		"carb_active": carb_active,
		"is_carbonated": is_carbonated,
		"carb_level": carb_level,
		"carb_target": carb_target,
		"carb_range_min": carb_range_min,
		"carb_range_max": carb_range_max,
		"co2_lbs_used": co2_lbs_used,
		"_carb_elapsed_sec": _carb_elapsed_sec,
		"_carb_target_sec": _carb_target_sec,
		"cip_sprayball": cip_sprayball,
		"cip_phase": cip_phase,
		"cip_start_gm": cip_start_gm,
		"cip_end_gm": cip_end_gm,
		"cip_inputs": cip_inputs.duplicate(true),
		"last_cip_result": last_cip_result.duplicate(true),
		"last_cip_band": last_cip_band,
		"pending_infection_chance": pending_infection_chance,
	}
	# Serialize filter_result if present
	if filter_result != null:
		data["filter_result"] = {
			"incoming_turbidity": filter_result.incoming_turbidity,
			"post_filter_turbidity": filter_result.post_filter_turbidity,
			"filter_name": filter_result.filter_name,
			"filter_type": filter_result.filter_type,
			"clarity_power_used": filter_result.clarity_power_used,
			"beer_lost_bbl": filter_result.beer_lost_bbl,
		}
	# Serialize quality_result if present
	if quality_result != null:
		data["quality_score"] = quality_result.total_score
	# Position and dynamic flag for vessel moving / buying
	data["position_x"] = global_position.x
	data["position_y"] = global_position.y
	data["is_dynamic"] = get_meta("is_dynamic", false)
	return data

func load_save_data(data: Dictionary) -> void:
	# int() casts needed because JSON parses numbers as float
	state               = int(data.get("state", BrightTankState.EMPTY))
	is_clean            = data.get("is_clean", true)
	batch_data          = data.get("batch_data", {})
	days_since_packaged = int(data.get("days_since_packaged", 0))
	pints_remaining     = data.get("pints_remaining", 0.0)
	pints_total         = data.get("pints_total", 0.0)
	was_filtered        = data.get("was_filtered", false)
	custom_name         = data.get("custom_name", "")
	front_dir           = data.get("front_dir", "south")
	carb_active         = data.get("carb_active", false)
	is_carbonated       = data.get("is_carbonated", true)
	carb_level          = data.get("carb_level", 0.0)
	carb_target         = data.get("carb_target", 2.4)
	carb_range_min      = data.get("carb_range_min", 2.2)
	carb_range_max      = data.get("carb_range_max", 2.5)
	co2_lbs_used        = data.get("co2_lbs_used", 0.0)
	_carb_elapsed_sec   = data.get("_carb_elapsed_sec", 0.0)
	_carb_target_sec    = data.get("_carb_target_sec", BASE_CARB_SECONDS)
	cip_sprayball       = str(data.get("cip_sprayball", "static"))
	cip_phase           = str(data.get("cip_phase", "idle"))
	cip_start_gm        = float(data.get("cip_start_gm", 0.0))
	cip_end_gm          = float(data.get("cip_end_gm", 0.0))
	cip_inputs          = data.get("cip_inputs", {})
	last_cip_result     = data.get("last_cip_result", {})
	last_cip_band       = str(data.get("last_cip_band", ""))
	pending_infection_chance = float(data.get("pending_infection_chance", 0.0))
	if cip_phase == "caustic_running" or cip_phase == "sani_running":
		resolve_cip_timer.call_deferred()        # catch up time spent away / asleep
	_sync_cip_registry.call_deferred()           # keep the CIP hub registry in step
	# Restore filter_result as a simple reference object
	if data.has("filter_result"):
		var fr_data = data["filter_result"]
		filter_result = FilteringSystem.FilterResult.new()
		filter_result.incoming_turbidity   = fr_data.get("incoming_turbidity", 0.0)
		filter_result.post_filter_turbidity = fr_data.get("post_filter_turbidity", 0.0)
		filter_result.filter_name          = fr_data.get("filter_name", "None")
		filter_result.filter_type          = int(fr_data.get("filter_type", 0))
		filter_result.clarity_power_used   = fr_data.get("clarity_power_used", 0.0)
		filter_result.beer_lost_bbl        = fr_data.get("beer_lost_bbl", 0.0)
	# Restore quality score
	if data.has("quality_score"):
		quality_result = BeerQualityCalculator.BeerQualityResult.new()
		quality_result.total_score = data.get("quality_score", 0.0)
	# Restore position if saved
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(data["position_x"], data["position_y"])
	# Restore capacity (may differ from default if dynamically created)
	capacity_bbl = data.get("capacity_bbl", capacity_bbl)
	# Restore size and rebuild the visual + base collision + floor pad.
	footprint_tiles = data.get("footprint_tiles", footprint_tiles)
	height_ft = data.get("height_ft", height_ft)
	cone_drop_ft = data.get("cone_drop_ft", cone_drop_ft)
	if not ceiling_mount:
		var up := VesselFactory.upgraded_bbt_dims(capacity_bbl, footprint_tiles)
		if not up.is_empty():                # old fat catalog → the new BBT look (12-14)
			footprint_tiles = float(up["footprint_tiles"])
			height_ft = float(up["height_ft"])
			cone_drop_ft = float(up["cone_drop_ft"])
	paint = TankPaint.normalized(data.get("paint", {}))
	_apply_footprint()
