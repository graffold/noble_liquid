# charring_pit_state.gd — Autoload "CharringPitState".
#
# The forest charring pit turns raw logs into charred wood (barrel charring)
# and soda ash (burnt wood ash — a byproduct that feeds glassmaking). Same
# load-and-wait shape as MaltHouseState (scripts/malting/malt_house_state.gd):
# start a batch, it's ready next morning, maturity is calendar-based via
# day_started so it survives leaving the scene / sleeping.
extends Node

signal batch_changed

const DAYS_REQUIRED: int = 1
const LOGS_PER_BATCH: int = 10
const CHARRED_WOOD_PER_BATCH: int = 8
const SODA_ASH_PER_BATCH: int = 3

# Which raw wood vars can be charred (from CraftingDatabase). Rubber isn't
# used for barrels per the design doc, so it's excluded here.
const VALID_LOG_VARS: Array = ["oak_wood", "cherry_wood", "cork_wood"]

var batch: Dictionary = {}   # { log_var, day_started }

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func is_busy() -> bool:
	return not batch.is_empty()

func days_remaining() -> int:
	if batch.is_empty():
		return 0
	var d0 := int(batch.get("day_started", _today()))
	return max(0, DAYS_REQUIRED - (_today() - d0))

func is_ready() -> bool:
	return is_busy() and days_remaining() <= 0

func start_batch(log_var: String) -> String:
	if is_busy():
		return "The charring pit is already burning a load."
	if not (log_var in VALID_LOG_VARS):
		return "That wood can't be charred."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove(log_var, LOGS_PER_BATCH):
		return "Need %d logs to fill the pit." % LOGS_PER_BATCH
	batch = { "log_var": log_var, "day_started": _today() }
	batch_changed.emit()
	return ""

func collect() -> String:
	if not is_ready():
		return ""
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add("charred_wood", CHARRED_WOOD_PER_BATCH)
		inv.add("soda_ash", SODA_ASH_PER_BATCH)
	batch = {}
	batch_changed.emit()
	return "Charring done — %d charred wood, %d soda ash." % [CHARRED_WOOD_PER_BATCH, SODA_ASH_PER_BATCH]

# ─── Day roll (driven by end_day_hud sleep path) ─────────────────────────────
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	pass

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "batch": batch.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
