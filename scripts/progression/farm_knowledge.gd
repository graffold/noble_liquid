# farm_knowledge.gd — Autoload "FarmKnowledge".
#
# The player's farming know-how. Two layers:
#   • overall  — general farming skill (all outdoor work), 0..100.
#   • per-crop — a separate score per crop (like yeast knowledge): grow lots of
#     barley and your Barley knowledge climbs, independent of Wheat.
#
# Knowledge raises the GROW quality of what you plant, and MAXING a crop's
# knowledge is what unlocks 5-star plants of that crop (the "master farmer" path;
# see [[malt-quality-system]]). Earned from harvesting for now; studying/books
# will feed it later alongside the beer-learning system.
extends Node

signal changed

const MAX := 100.0
const XP_PER_LB := 1.0 / 60.0   # ~1.7 knowledge per 100 lbs harvested (tunable)

var overall: float = 0.0
var crop_xp: Dictionary = {}     # crop_key ("barley"…) -> 0..100

func crop_knowledge(crop_key: String) -> float:
	return float(crop_xp.get(crop_key, 0.0))

func is_crop_maxed(crop_key: String) -> bool:
	return crop_knowledge(crop_key) >= MAX - 0.5

## Grow-quality bonus (0..+20) from this crop's knowledge (70%) + overall (30%).
func grow_bonus(crop_key: String) -> float:
	var c := crop_knowledge(crop_key) / MAX
	var o := overall / MAX
	return (c * 0.7 + o * 0.3) * 20.0

## Earn knowledge from a harvest — bigger harvests teach a little more.
func add_harvest_xp(crop_key: String, lbs: float) -> void:
	if crop_key == "" or lbs <= 0.0:
		return
	var gain := lbs * XP_PER_LB
	crop_xp[crop_key] = minf(MAX, crop_knowledge(crop_key) + gain)
	overall = minf(MAX, overall + gain * 0.3)
	changed.emit()

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "overall": overall, "crop_xp": crop_xp.duplicate() }

func load_save_data(data: Dictionary) -> void:
	overall = float(data.get("overall", 0.0))
	crop_xp = (data.get("crop_xp", {}) as Dictionary).duplicate()
	changed.emit()
