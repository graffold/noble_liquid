# de_filter.gd — DE Filter equipment on the brewery floor
#
# This is the physical filter object in the cellar. It extends StaticBody2D
# just like FermentorTank and BrightTank so it shows up on the floor, has
# collision, and can be clicked/interacted with.
#
# The actual filtering minigame logic lives in DEFilterRun (child node).
# This script manages the equipment state and connects the run to the
# hose system for FV→Filter→BBT flow.
extends StaticBody2D
class_name DEFilter

signal filter_started(filter)
signal filter_blowout(filter, beer_lost)
signal filter_complete(filter)

enum FilterState { IDLE, RUNNING, BLOWOUT, COMPLETE, CLEANING }

@export var filter_id: int = 1
@export var brewhouse_bbl: int = 5
@export var is_clean: bool = true

var state: int = FilterState.IDLE
var filter_spec: FilterEquipmentDatabase.FilterSpec = null
var run: DEFilterRun = null

# ── Batch data passing through this filter ──
var source_batch_data: Dictionary = {}
var incoming_turbidity_factors = null  # FilteringSystem.TurbidityFactors
var filter_run_data: Dictionary = {}   # results to pass to BBT

# ── Flow-through references ──
var _source_fv: Node = null   # FermentorTank we're draining from
var _target_bbt: Node = null  # BrightTank we're filling

func _ready() -> void:
	# Look up our equipment spec based on brewhouse size
	filter_spec = FilterEquipmentDatabase.get_spec(
		FilterEquipmentDatabase.FilterType.DE_FILTER, brewhouse_bbl)
	if filter_spec == null:
		push_warning("[DEFilter] No DE filter spec for %d BBL brewhouse" % brewhouse_bbl)

	# Create the DEFilterRun node as a child
	run = DEFilterRun.new()
	run.name = "DEFilterRun"
	add_child(run)

	# Connect run signals
	run.pressure_warning.connect(_on_pressure_warning)
	run.pressure_critical.connect(_on_pressure_critical)
	run.blowout.connect(_on_blowout)
	run.filter_complete.connect(_on_filter_complete)

	add_to_group("de_filters")
	add_to_group("filters")
	add_to_group("pumps")
	if ResourceLoader.exists(ART_PATH):
		_apply_art()
	print("[DEFilter] Ready — DE Filter #%d (%d BBL)" % [filter_id, brewhouse_bbl])

# ─── Rendered filter art (Blender model → sprite) ──────────────────────────
# Skid-mounted DE filter (bell + dosing tank + controls + pump), rendered by
# art work/brewhouse 3d/def_build.py through the same 30° sprite camera as the
# FV/brewhouse. Texture is 4× game scale; drawn at 0.25 → 54.7 px/m.
const ART_PATH := "res://assets/brewhouse/de_filter_5bbl.png"
const ART_ANCHOR := Vector2(191.0, 354.8)       # floor-centre pixel in the texture
const ART_FEET_Y := 20.0                         # local y of the floor centre
const ART_FOOTPRINT := Vector2(88.0, 20.0)       # floor box (px): 1.6 m wide skid
## Bell body in texture px (x0, y0, x1, y1) — the fill bar fills this.
const ART_BELL_TEX := [60.0, 149.0, 168.0, 219.0]
## Whole machine in texture px — what a click hits.
const ART_HIT_TEX := [20.0, 51.0, 366.0, 383.0]

var _hole_mat: ShaderMaterial = null
var _cached_player: Node2D = null
var _art_click_rect := Rect2()   # local rect; empty = use Visual

func _tex_rect_local(r: Array) -> Rect2:
	var p0 := (Vector2(r[0], r[1]) - ART_ANCHOR) * 0.25 + Vector2(0, ART_FEET_Y)
	var p1 := (Vector2(r[2], r[3]) - ART_ANCHOR) * 0.25 + Vector2(0, ART_FEET_Y)
	return Rect2(p0, p1 - p0)

func _apply_art() -> void:
	_hole_mat = ShaderMaterial.new()
	_hole_mat.shader = VesselSilhouette.get_hole_shader()
	var art := get_node_or_null("FilterArt") as Sprite2D
	if art == null:
		art = Sprite2D.new()
		art.name = "FilterArt"
		art.centered = false
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(art)
		move_child(art, 0)
	art.texture = load(ART_PATH)
	art.offset = -ART_ANCHOR
	art.scale = Vector2.ONE * 0.25
	art.position = Vector2(0, ART_FEET_Y)
	art.material = _hole_mat
	# Floor box = the skid (collision, move footprint, overlap checks).
	var col := get_node_or_null("Col") as CollisionShape2D
	if col:
		var rs := RectangleShape2D.new()
		rs.size = ART_FOOTPRINT
		col.shape = rs
		col.position = Vector2(0, ART_FEET_Y)
	# Visual stays the logical body (fill bar) but sits invisibly on the bell.
	var visual := get_node_or_null("Visual") as ColorRect
	if visual:
		var bell := _tex_rect_local(ART_BELL_TEX)
		visual.position = bell.position
		visual.size = bell.size
		visual.self_modulate = Color(1, 1, 1, 0)
	_art_click_rect = _tex_rect_local(ART_HIT_TEX)

## Hose port positions (local). With the art: the two hose ends of the front
## manifold — inlet on the right end (DEF_V_In), outlet on the left (DEF_V_Out).
## Asked by DEFilterInteraction from ITS _ready (before ours), so it checks the
## file rather than whether _apply_art() has run yet.
func get_valve_offsets() -> Dictionary:
	if ResourceLoader.exists(ART_PATH):
		return {"inlet": Vector2(42.0, 5.0), "outlet": Vector2(-42.0, 5.0)}
	return {"inlet": Vector2(0, -30), "outlet": Vector2(0, 30)}

## Local rect a mouse click should hit (whole machine when art is drawn).
func get_click_rect() -> Rect2:
	if _art_click_rect.size != Vector2.ZERO:
		return _art_click_rect
	var visual := get_node_or_null("Visual") as ColorRect
	return Rect2(visual.position, visual.size) if visual else Rect2()

func _process(_delta: float) -> void:
	if _hole_mat:
		_cached_player = VesselSilhouette.update_occlusion(self, _cached_player, ART_FEET_Y, _hole_mat)

# ─── Start Filtering ───────────────────────────────────────────────────────

## Start filtering a batch with flow-through from FV to BBT.
## batch_data: the beer's data dict from FermentorTank.transfer_to_filter()
## turbidity_factors: pre-calculated from FilteringSystem.calculate_incoming_turbidity()
## fv: the source FermentorTank (optional — for flow-through draining)
## bbt: the target BrightTank (optional — for flow-through filling)
## PumpState id for the pump on this filter's skid + its service menu.
func pump_id() -> String:
	return "de_filter_%d" % filter_id

func is_running() -> bool:
	return state == FilterState.RUNNING

func open_pump_service() -> void:
	PumpServiceMenu.open(pump_id(), Callable(self, "is_running"))

func pump_failed() -> bool:
	var ps = get_node_or_null("/root/PumpState")
	return ps != null and ps.is_failed(pump_id())

func start_filtering(batch_data: Dictionary, turbidity_factors, fv: Node = null, bbt: Node = null, outlet_hose_length: float = 0.0) -> void:
	if pump_failed():
		push_warning("[DEFilter] Can't start — the filter pump has failed")
		return
	if state != FilterState.IDLE and state != FilterState.COMPLETE:
		push_warning("[DEFilter] Can't start — filter is busy (state=%d)" % state)
		return
	if filter_spec == null:
		push_warning("[DEFilter] No filter spec — can't start")
		return

	source_batch_data = batch_data
	incoming_turbidity_factors = turbidity_factors
	_source_fv = fv
	_target_bbt = bbt
	# Prefer the FV's live volume so a partially filled tank filters what is
	# actually in it, and the BBT fill target matches that same amount.
	var batch_bbl = batch_data.get("current_bbl", 5.0)
	if fv != null and is_instance_valid(fv) and float(fv.get("current_bbl")) > 0.0:
		batch_bbl = float(fv.get("current_bbl"))

	# If we have a BBT, initialize it to receive beer (empty, waiting to fill)
	# A fresh tank fills from empty; a half-filtered tank of the same brew is topped up.
	if _target_bbt != null and is_instance_valid(_target_bbt) and _target_bbt.has_method("begin_filter_run"):
		_target_bbt.begin_filter_run(batch_data, get_filter_type(), batch_bbl)

	run.setup(filter_spec, batch_bbl, turbidity_factors.incoming_turbidity, fv, bbt, outlet_hose_length)
	run.start()
	state = FilterState.RUNNING
	is_clean = false
	filter_started.emit(self)
	print("[DEFilter] Started filtering %.1f BBL | FV: %s → BBT: %s | Turbidity: %.2f" % [
		batch_bbl,
		fv.name if fv else "none",
		bbt.name if bbt else "none",
		turbidity_factors.incoming_turbidity])

# ─── Player Controls (proxied to DEFilterRun) ─────────────────────────────

func set_flow_speed(speed: float) -> void:
	if run:
		run.set_flow_speed(speed)

func add_de_dose(amount: float = 0.2) -> void:
	if run:
		run.add_de_dose(amount)

func clean_and_restart() -> void:
	if state == FilterState.BLOWOUT and run:
		run.clean_and_restart()
		state = FilterState.RUNNING

# ─── Signal Handlers ───────────────────────────────────────────────────────

func _on_pressure_warning(_run) -> void:
	print("[DEFilter] #%d — Pressure warning! %.0f%%" % [filter_id, run.get_pressure_percent() * 100.0])

func _on_pressure_critical(_run) -> void:
	print("[DEFilter] #%d — PRESSURE CRITICAL! %.0f%%" % [filter_id, run.get_pressure_percent() * 100.0])

func _on_blowout(_run, beer_lost: float) -> void:
	state = FilterState.BLOWOUT
	# the pump fought a blown-out filter: hard on its seal
	var ps_b = get_node_or_null("/root/PumpState")
	if ps_b:
		ps_b.add_seal_hit(pump_id(), ps_b.BLOWOUT_SEAL_HIT)
	filter_blowout.emit(self, beer_lost)
	print("[DEFilter] #%d — BLOWOUT! Lost %.2f BBL" % [filter_id, beer_lost])

func _on_filter_complete(_run, run_data: Dictionary) -> void:
	state = FilterState.COMPLETE
	var ps_c = get_node_or_null("/root/PumpState")
	if ps_c:
		ps_c.add_use_wear(pump_id(), 1.0, global_position)
	filter_run_data = run_data

	# In flow-through mode, finalize the BBT's filter results now that all beer has passed through
	if _target_bbt != null and is_instance_valid(_target_bbt):
		# Recalculate quality on the BBT with the final filter run data
		if _target_bbt.has_method("_calculate_quality"):
			# Store filtering data in batch_data
			var fr = FilteringSystem.apply_filter(incoming_turbidity_factors, get_filter_type(), run_data)
			_target_bbt.filter_result = fr
			_target_bbt.was_filtered = true
			_target_bbt.batch_data["incoming_turbidity"] = fr.incoming_turbidity
			_target_bbt.batch_data["post_filter_turbidity"] = fr.post_filter_turbidity
			_target_bbt.batch_data["filter_name"] = fr.filter_name
			_target_bbt.batch_data["clarity_power_used"] = fr.clarity_power_used
			_target_bbt.batch_data["turbidity_description"] = FilteringSystem.turbidity_description(fr.post_filter_turbidity)
			_target_bbt.batch_data["beer_lost_filtering_bbl"] = run_data.get("beer_lost_bbl", 0.0)
			_target_bbt._calculate_quality()
		print("[DEFilter] #%d — Finalized BBT #%d with filter results" % [filter_id, _target_bbt.tank_id])

	filter_complete.emit(self)
	print("[DEFilter] #%d — Filtering complete! Resets: %d, Beer lost: %.2f BBL" % [
		filter_id, run_data.get("resets", 0), run_data.get("beer_lost_bbl", 0.0)])

# ─── Transfer to BBT ──────────────────────────────────────────────────────

## Get the filter run data to pass into BrightTank.receive_batch().
## Call this after filter_complete signal fires.
func get_run_data_for_bbt() -> Dictionary:
	return filter_run_data

## Get the filter type enum value for BrightTank.receive_batch().
func get_filter_type() -> int:
	return FilterEquipmentDatabase.FilterType.DE_FILTER

## Push out any beer stuck in the filter line to the BBT.
## Called by the "Push Out Filter" button when filter is COMPLETE but BBT isn't full.
func push_out() -> void:
	if run != null:
		run._flush_remaining_to_bbt()
	# Ensure FV goes to CLEANING if not already
	if _source_fv != null and is_instance_valid(_source_fv):
		if _source_fv.has_method("drain_bbl"):
			_source_fv.drain_bbl(999.0)  # force drain any remnants
	# Also force BBT pints to match batch if rounding left a gap
	if _target_bbt != null and is_instance_valid(_target_bbt):
		_target_bbt.pints_remaining = _target_bbt.pints_total
	# Transition filter to idle (needs CIP before next use)
	state = FilterState.IDLE
	is_clean = false
	_source_fv = null
	_target_bbt = null
	print("[DEFilter] #%d — Push out complete, filter idle" % filter_id)

## Complete the transfer: send filtered beer to a bright tank.
func transfer_to_bbt(bbt: BrightTank) -> void:
	if state != FilterState.COMPLETE:
		push_warning("[DEFilter] Can't transfer — filter not complete")
		return
	bbt.receive_batch(source_batch_data, get_filter_type(), filter_run_data)
	print("[DEFilter] #%d — Transferred to BBT #%d" % [filter_id, bbt.tank_id])

func clean() -> void:
	state = FilterState.IDLE
	is_clean = true
	source_batch_data = {}
	incoming_turbidity_factors = null
	filter_run_data = {}
	print("[DEFilter] #%d — Cleaned and ready" % filter_id)

# ─── Status Queries (for UI) ──────────────────────────────────────────────

func get_state_name() -> String:
	match state:
		FilterState.IDLE:     return "Idle"
		FilterState.RUNNING:  return "Filtering"
		FilterState.BLOWOUT:  return "BLOWOUT — Clean Required"
		FilterState.COMPLETE: return "Complete — Ready to Transfer"
		FilterState.CLEANING: return "Cleaning"
	return "Unknown"

func get_status_text() -> String:
	if run and state == FilterState.RUNNING:
		return run.get_status_text()
	elif state == FilterState.BLOWOUT:
		return "BLOWOUT! Lost %.1f BBL. Clean filter and restart." % filter_spec.total_beer_loss_bbl
	elif state == FilterState.COMPLETE:
		return "Filtering complete — transfer to a BBT"
	elif state == FilterState.IDLE:
		if is_clean:
			return "Ready — connect a fermentor to start"
		else:
			return "Needs cleaning (CIP)"
	return get_state_name()

# ─── Save / Load ────────────────────────────────────────────────────────────
# Persists identity + floor position + clean state so a MOVED filter keeps its
# new spot across a scene change (leaving the building) and a save/reload. Mid-run
# state isn't persisted — the run lives in a child node and moving is idle-only.
func get_save_data() -> Dictionary:
	return {
		"filter_kind": "de",
		"filter_id":   filter_id,
		"position_x":  global_position.x,
		"position_y":  global_position.y,
		"is_clean":    is_clean,
	}

func load_save_data(data: Dictionary) -> void:
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(float(data["position_x"]), float(data["position_y"]))
	is_clean = data.get("is_clean", is_clean)
