# cross_flow_filter.gd — Cross Flow membrane filter on the brewery floor
#
# The premium set-and-forget filter. Player hooks it up and walks away.
# Most expensive equipment, but zero interaction needed during a run.
# No blowout risk, no beer loss, consistent clarity.
#
# The actual run logic lives in CrossFlowRun (child node).
extends StaticBody2D
class_name CrossFlowFilter

signal filter_started(filter)
signal filter_complete(filter)

enum FilterState { IDLE, RUNNING, COMPLETE, CLEANING }

@export var filter_id: int = 1
@export var brewhouse_bbl: int = 5
@export var is_clean: bool = true

var state: int = FilterState.IDLE
var filter_spec: FilterEquipmentDatabase.FilterSpec = null
var run: CrossFlowRun = null

# ── Batch data passing through this filter ──
var source_batch_data: Dictionary = {}
var incoming_turbidity_factors = null  # FilteringSystem.TurbidityFactors
var filter_run_data: Dictionary = {}
var _source_fv: Node = null
var _target_bbt: Node = null

func _ready() -> void:
	filter_spec = FilterEquipmentDatabase.get_spec(
		FilterEquipmentDatabase.FilterType.CROSS_FLOW, brewhouse_bbl)
	if filter_spec == null:
		push_warning("[CrossFlowFilter] No cross flow spec for %d BBL brewhouse" % brewhouse_bbl)

	run = CrossFlowRun.new()
	run.name = "CrossFlowRun"
	add_child(run)

	run.cross_flow_complete.connect(_on_filter_complete)

	add_to_group("cross_flow_filters")
	add_to_group("filters")
	print("[CrossFlowFilter] Ready — Cross Flow #%d (%d BBL)" % [filter_id, brewhouse_bbl])

# ─── Start Filtering ───────────────────────────────────────────────────────

func start_filtering(batch_data: Dictionary, turbidity_factors, fv: Node = null, bbt: Node = null, outlet_hose_length: float = 0.0) -> void:
	if state != FilterState.IDLE and state != FilterState.COMPLETE:
		push_warning("[CrossFlowFilter] Can't start — filter is busy (state=%d)" % state)
		return
	if filter_spec == null:
		push_warning("[CrossFlowFilter] No filter spec — can't start")
		return

	source_batch_data = batch_data
	incoming_turbidity_factors = turbidity_factors
	_source_fv = fv
	_target_bbt = bbt
	var batch_bbl = batch_data.get("current_bbl", 5.0)
	if fv != null and is_instance_valid(fv) and float(fv.get("current_bbl")) > 0.0:
		batch_bbl = float(fv.get("current_bbl"))

	# A fresh tank fills from empty; a half-filtered tank of the same brew is topped up.
	if _target_bbt != null and is_instance_valid(_target_bbt) and _target_bbt.has_method("begin_filter_run"):
		_target_bbt.begin_filter_run(batch_data, get_filter_type(), batch_bbl)

	run.setup(filter_spec, batch_bbl, turbidity_factors.incoming_turbidity, fv, bbt, outlet_hose_length)
	run.start()
	state = FilterState.RUNNING
	is_clean = false
	filter_started.emit(self)
	print("[CrossFlowFilter] Started filtering %.1f BBL | FV: %s → BBT: %s" % [
		batch_bbl, fv.name if fv else "none", bbt.name if bbt else "none"])

# ─── Signal Handlers ───────────────────────────────────────────────────────

func _on_filter_complete(_run, run_data: Dictionary) -> void:
	state = FilterState.COMPLETE
	filter_run_data = run_data

	if _target_bbt != null and is_instance_valid(_target_bbt):
		if _target_bbt.has_method("_calculate_quality"):
			var fr = FilteringSystem.apply_filter(incoming_turbidity_factors, get_filter_type(), run_data)
			_target_bbt.filter_result = fr
			_target_bbt.was_filtered = true
			_target_bbt.batch_data["incoming_turbidity"] = fr.incoming_turbidity
			_target_bbt.batch_data["post_filter_turbidity"] = fr.post_filter_turbidity
			_target_bbt.batch_data["filter_name"] = fr.filter_name
			_target_bbt.batch_data["clarity_power_used"] = fr.clarity_power_used
			_target_bbt.batch_data["turbidity_description"] = FilteringSystem.turbidity_description(fr.post_filter_turbidity)
			_target_bbt._calculate_quality()

	filter_complete.emit(self)
	print("[CrossFlowFilter] #%d — Filtering complete!" % filter_id)

# ─── Transfer to BBT ──────────────────────────────────────────────────────

func get_run_data_for_bbt() -> Dictionary:
	return filter_run_data

func get_filter_type() -> int:
	return FilterEquipmentDatabase.FilterType.CROSS_FLOW

func push_out() -> void:
	if run != null:
		run._flush_remaining_to_bbt()
	if _source_fv != null and is_instance_valid(_source_fv):
		if _source_fv.has_method("drain_bbl"):
			_source_fv.drain_bbl(999.0)
	if _target_bbt != null and is_instance_valid(_target_bbt):
		_target_bbt.pints_remaining = _target_bbt.pints_total
	state = FilterState.IDLE
	is_clean = false
	_source_fv = null
	_target_bbt = null
	print("[CrossFlowFilter] #%d — Push out complete, filter idle" % filter_id)

func transfer_to_bbt(bbt: BrightTank) -> void:
	if state != FilterState.COMPLETE:
		push_warning("[CrossFlowFilter] Can't transfer — filter not complete")
		return
	bbt.receive_batch(source_batch_data, get_filter_type(), filter_run_data)
	print("[CrossFlowFilter] #%d — Transferred to BBT #%d" % [filter_id, bbt.tank_id])

func clean() -> void:
	state = FilterState.IDLE
	is_clean = true
	source_batch_data = {}
	incoming_turbidity_factors = null
	filter_run_data = {}
	print("[CrossFlowFilter] #%d — Cleaned and ready" % filter_id)

# ─── Status Queries (for UI) ──────────────────────────────────────────────

func get_state_name() -> String:
	match state:
		FilterState.IDLE:     return "Idle"
		FilterState.RUNNING:  return "Filtering"
		FilterState.COMPLETE: return "Complete — Ready to Transfer"
		FilterState.CLEANING: return "Cleaning"
	return "Unknown"

func get_status_text() -> String:
	if run and state == FilterState.RUNNING:
		return run.get_status_text()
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
# new spot across a scene change and a save/reload (see de_filter.gd for details).
func get_save_data() -> Dictionary:
	return {
		"filter_kind": "cross_flow",
		"filter_id":   filter_id,
		"position_x":  global_position.x,
		"position_y":  global_position.y,
		"is_clean":    is_clean,
	}

func load_save_data(data: Dictionary) -> void:
	if data.has("position_x") and data.has("position_y"):
		global_position = Vector2(float(data["position_x"]), float(data["position_y"]))
	is_clean = data.get("is_clean", is_clean)
