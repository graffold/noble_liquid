# crafting_station_state_base.gd
# Shared behavior for the Woodworking Bench and Metal Shop autoloads: one
# active batch at a time, load-and-wait, ready the NEXT MORNING — same
# calendar-based pattern as MaltHouseState (day_started stamped from
# TimeManager.total_day_count(), so maturity is scene-independent).
class_name CraftingStationStateBase
extends Node

signal batch_changed

const DAYS_REQUIRED: int = 1
const HOURS_PER_DAY: float = 24.0
## Floor on how fast the SPEED skill can make a batch finish — even a
## maxed-out SPEED tree still takes a little while, never truly instant.
const MIN_CRAFT_HOURS: float = 6.0

## Set by the subclass ("wood" or "metal") — picks which CraftingRecipeDatabase
## list this station offers.
var station: String = ""

## Set by the subclass — the skill tree ("Main", "Metalworking",
## "Glassblowing") whose SPEED/EFFICIENCY/QUALITY/QUANTITY branches feed this
## station, same wiring pattern as CellarCarbonation on bright_tank.gd. ""
## (Construction has no station yet) reads every bonus as 0.
var tree_key: String = ""

## Active batch. Empty dict = idle. Keys: output, display, qty, output_qty,
## day_started, hour_started, to_floor, free_batch.
var batch: Dictionary = {}

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func _this_hour() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.hour if tm else 0

func _speed_pct() -> float:
	if tree_key == "":
		return 0.0
	return SkillTreeDatabase.max_effect(tree_key, "SPEED", "percent", SkillTreeProgress.unlocked)

func _efficiency_pct() -> float:
	if tree_key == "":
		return 0.0
	return SkillTreeDatabase.max_effect(tree_key, "EFFICIENCY", "percent", SkillTreeProgress.unlocked)

func _quality_pct() -> float:
	if tree_key == "":
		return 0.0
	return SkillTreeDatabase.max_effect(tree_key, "QUALITY", "percent", SkillTreeProgress.unlocked)

func _quantity_pct() -> float:
	if tree_key == "":
		return 0.0
	return SkillTreeDatabase.max_effect(tree_key, "QUANTITY", "percent", SkillTreeProgress.unlocked)

func is_busy() -> bool:
	return not batch.is_empty()

## Hours a batch needs before it's ready, shaved down by SPEED — never below
## MIN_CRAFT_HOURS even at max SPEED.
func _required_hours() -> float:
	var base_hours: float = HOURS_PER_DAY * DAYS_REQUIRED
	return maxf(MIN_CRAFT_HOURS, base_hours * (1.0 - _speed_pct() / 100.0))

## Hours actually elapsed since the batch was started.
func _elapsed_hours() -> float:
	var today := _today()
	var d0 := int(batch.get("day_started", today))
	if d0 > today:
		d0 = today
		batch["day_started"] = today
	var h0 := int(batch.get("hour_started", 0))
	return maxf(0.0, float(today - d0) * HOURS_PER_DAY + float(_this_hour() - h0))

## Whole days left, rounded up — kept for any UI that wants a coarse readout.
func days_remaining() -> int:
	if batch.is_empty():
		return 0
	return int(ceil(maxf(0.0, _required_hours() - _elapsed_hours()) / HOURS_PER_DAY))

## Finer-grained hours-left readout (SPEED can land a batch mid-day).
func hours_remaining() -> float:
	if batch.is_empty():
		return 0.0
	return maxf(0.0, _required_hours() - _elapsed_hours())

## How long a fresh batch would take right now, at the current SPEED bonus —
## for UI previews before a batch is even started.
func estimated_craft_hours() -> float:
	return _required_hours()

func is_ready() -> bool:
	return is_busy() and _elapsed_hours() >= _required_hours()

## Every recipe this station currently offers — a recipe with a blueprint_id
## (e.g. outdoor furniture gated behind the Construction skill tree) is left
## out until that blueprint node is unlocked.
func available_recipes() -> Array:
	var out: Array = []
	for r in CraftingRecipeDatabase.recipes_for_station(station):
		if r.blueprint_id != "" and not SkillTreeProgress.is_unlocked(r.blueprint_id):
			continue
		out.append(r)
	return out

func find_recipe(output_var: String):
	return CraftingRecipeDatabase.find_recipe(station, output_var)

## Largest quantity of `output_var` craftable given current CraftingInventory
## stock of its inputs.
func max_qty_for(output_var: String) -> int:
	var r = find_recipe(output_var)
	if r == null:
		return 0
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return 0
	var max_q := 999999
	for k in r.inputs:
		var need := int(r.inputs[k])
		if need <= 0:
			continue
		max_q = mini(max_q, int(floor(float(inv.get_count(k)) / float(need))))
	return max(0, max_q)

## Begin a batch. Returns "" on success, otherwise an error message.
func start_batch(output_var: String, qty: int) -> String:
	if is_busy():
		return "The station is already running a batch."
	if qty <= 0:
		return "Pick a quantity."
	var r = find_recipe(output_var)
	if r == null:
		return "Unknown recipe."
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return "Inventory unavailable."
	for k in r.inputs:
		var need := int(r.inputs[k]) * qty
		if inv.get_count(k) < need:
			return "Not enough %s on hand." % k

	# QUALITY: chance the whole batch's materials come back untouched — a
	# skilled crafter who happens to waste nothing this time around.
	var quality_pct: float = _quality_pct()
	var free_batch: bool = quality_pct > 0.0 and randf() * 100.0 < quality_pct
	if not free_batch:
		# EFFICIENCY: steady % trim off how much of each input a batch needs
		# (mirrors CellarCarbonation EFFICIENCY on bright_tank.gd). Never below
		# 1 of an input a recipe actually calls for.
		var eff_pct: float = _efficiency_pct()
		for k in r.inputs:
			var need := int(r.inputs[k]) * qty
			var trimmed := need
			if eff_pct > 0.0:
				trimmed = maxi(1, int(round(need * (1.0 - eff_pct / 100.0))))
			inv.remove(k, trimmed)

	batch = {
		"output":       output_var,
		"display":      r.display_name,
		"qty":          qty,
		"output_qty":   r.output_qty,
		"day_started":  _today(),
		"hour_started": _this_hour(),
		# Furniture/glassware go to the placeable FloorInventory; parts go to
		# CraftingInventory. Recorded here so collect() routes to the right stock.
		"to_floor":     r.to_floor_inventory,
		"free_batch":   free_batch,
	}
	batch_changed.emit()
	return ""

## Deposit a finished batch into CraftingInventory. Returns a short summary,
## or "" if nothing was ready.
func collect() -> String:
	if not is_ready():
		return ""
	var output_var := String(batch.get("output", ""))
	var total := int(batch.get("qty", 0)) * int(batch.get("output_qty", 1))
	var display := String(batch.get("display", output_var))

	# QUANTITY: chance at one more output_qty's worth, free (mirrors
	# CellarCarbonation QUANTITY's bonus-tank proc on bright_tank.gd).
	var bonus_qty := 0
	var quantity_pct: float = _quantity_pct()
	if quantity_pct > 0.0 and randf() * 100.0 < quantity_pct:
		bonus_qty = int(batch.get("output_qty", 1))
		total += bonus_qty

	if output_var != "" and total > 0:
		if bool(batch.get("to_floor", false)):
			var fi = get_node_or_null("/root/FloorInventory")
			if fi:
				fi.add_to_storage(output_var, total)   # placeable furniture/fixtures
		else:
			var inv = get_node_or_null("/root/CraftingInventory")
			if inv:
				inv.add(output_var, total)              # milled parts

	var free_batch: bool = bool(batch.get("free_batch", false))
	batch = {}
	batch_changed.emit()

	var summary := "Collected %d x %s" % [total, display]
	if bonus_qty > 0:
		summary += "  (+%d bonus!)" % bonus_qty
	if free_batch:
		summary += "  — materials refunded!"
	return summary

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"batch": batch.duplicate(true)}

func load_save_data(data: Dictionary) -> void:
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
