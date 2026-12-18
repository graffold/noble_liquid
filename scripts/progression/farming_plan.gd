# farming_plan.gd — Autoload singleton. Register as "FarmingPlan".
#
# Tracks two things:
#   1) Malt allocation plan — when the player harvests a barley field, what
#      percent gets converted into each malt type? e.g. 90% 2-Row, 5% Victory,
#      5% C-20. Wheat/Rye are NOT allowed (they come from separate crops).
#
#   2) Currently growing crops — each plot has a type (e.g. "Citra hops",
#      "Barley") and an estimated harvest day on the calendar.
extends Node

signal plan_changed
signal crops_changed

# ─── Malt allocation plan ────────────────────────────────────────────────────
# Dictionary of { grain_display_name: pct_0_to_100 }. Must sum to ~100.
var malt_allocation: Dictionary = {
	"American 2-Row": 100.0,
}

# ─── Currently growing crops ─────────────────────────────────────────────────
# Each crop = { "crop_name", "plant_count", "estimated_yield_lbs",
#               "harvest_month", "harvest_day" }
var growing_crops: Array = []


# ─── Malt allocation API ─────────────────────────────────────────────────────

## Grains that CAN receive barley conversion (per design):
##   Any Base malt (except Wheat / Rye), Crystal, Roasted, Specialty.
func allowed_malt_targets() -> Array:
	var targets := []
	for g in GrainDatabase.base_malts():
		if g.display_name != "Wheat Malt" and g.display_name != "Rye Malt":
			targets.append(g.display_name)
	for g in GrainDatabase.all_additions():
		targets.append(g.display_name)
	return targets

func set_allocation(grain_display_name: String, pct: float) -> void:
	malt_allocation[grain_display_name] = clamp(pct, 0.0, 100.0)
	plan_changed.emit()

func remove_allocation(grain_display_name: String) -> void:
	malt_allocation.erase(grain_display_name)
	plan_changed.emit()

## Normalized 0-100 sum (helpful for UI "total %" readouts).
func total_allocation_pct() -> float:
	var total = 0.0
	for pct in malt_allocation.values():
		total += pct
	return total

## Given a total barley-crop yield (lbs), return a breakdown of
## { grain_display_name: lbs } based on the current plan.
func estimated_malt_breakdown(total_barley_lbs: float) -> Dictionary:
	var out: Dictionary = {}
	var total_pct = max(total_allocation_pct(), 0.0001)
	for key in malt_allocation.keys():
		var share = malt_allocation[key] / total_pct
		out[key] = total_barley_lbs * share
	return out


# ─── Growing crops API ───────────────────────────────────────────────────────

func add_crop(crop_name: String, plant_count: int, yield_per_plant_lbs: float, harvest_month: int, harvest_day: int) -> void:
	growing_crops.append({
		"crop_name":           crop_name,
		"plant_count":         plant_count,
		"estimated_yield_lbs": plant_count * yield_per_plant_lbs,
		"harvest_month":       harvest_month,
		"harvest_day":         harvest_day,
	})
	crops_changed.emit()

func remove_crop(index: int) -> void:
	if index >= 0 and index < growing_crops.size():
		growing_crops.remove_at(index)
		crops_changed.emit()

## Convenience — seed some sample crops so the player sees something useful
## on the Farming Inventory tab at game start. Delete later if you want.
func _ready() -> void:
	if growing_crops.is_empty():
		# Hops (20 lbs per plant @ harvest, per "6 ingred CORE4" design)
		add_crop("Citra hops",   3, 20.0, 4, 10)
		add_crop("Ella hops",    1, 20.0, 4, 10)
		# Barley (100 lbs per field, grows in 7 days)
		add_crop("Barley crop",  1, 100.0, 3, 15)

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"malt_allocation": malt_allocation.duplicate(),
		"growing_crops": growing_crops.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	malt_allocation = data.get("malt_allocation", { "American 2-Row": 100.0 })
	growing_crops = data.get("growing_crops", [])
