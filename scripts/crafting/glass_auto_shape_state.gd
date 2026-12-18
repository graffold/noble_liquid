# glass_auto_shape_state.gd — Autoload "GlassAutoShapeState".
#
# The passive "auto-production" line for glass SHAPES — a second line at the
# Glass Blowing Station alongside GlassStationState's batch/melt prep, the
# same way FlakingState is a second line alongside MaltHouseState at the
# malt house. Once a glass type has been hand-blown successfully at least
# once (GlassblowingSkill.is_unlocked), the player can queue N of that type
# here; ready next morning, at the player's PERSONAL-BEST hand-blown quality
# for that type (GlassblowingSkill.best_score) — never re-rolled, always the
# record. Inherits the one-batch/day_started/is_ready mechanics from
# CraftingStationStateBase; only recipe lookup + collection differ (output
# goes to FloorInventory, not CraftingInventory).
extends CraftingStationStateBase

func _ready() -> void:
	station = "glass_auto"
	tree_key = "Glassblowing"   # same tree as the manual Glass Blowing Station

func find_recipe(output_var: String):
	return CraftingRecipeDatabase.find_glass_shape(output_var)

## Only glass types unlocked by at least one successful hand-blown attempt,
## still gated by the furnace tier like the manual list.
func available_recipes() -> Array:
	var skill = get_node_or_null("/root/GlassblowingSkill")
	var station_state = get_node_or_null("/root/GlassStationState")
	if skill == null or station_state == null:
		return []
	var out: Array = []
	for r in CraftingRecipeDatabase.glass_shapes_for_tier(station_state.furnace_tier):
		if skill.is_unlocked(r.output):
			out.append(r)
	return out

## Deposit a finished auto-batch into FloorInventory at the player's personal
## best quality for that glass type. Returns a summary, or "" if not ready.
func collect() -> String:
	if not is_ready():
		return ""
	var output_var := String(batch.get("output", ""))
	var total := int(batch.get("qty", 0)) * int(batch.get("output_qty", 1))
	var display := String(batch.get("display", output_var))

	# QUANTITY: chance at one more output_qty's worth, free — same proc as
	# the manual Glass Blowing Station's batch/melt line.
	var bonus_qty := 0
	var quantity_pct: float = _quantity_pct()
	if quantity_pct > 0.0 and randf() * 100.0 < quantity_pct:
		bonus_qty = int(batch.get("output_qty", 1))
		total += bonus_qty

	var fi = get_node_or_null("/root/FloorInventory")
	var skill = get_node_or_null("/root/GlassblowingSkill")
	if fi and output_var != "" and total > 0:
		# Auto-produced glasses are blown too — same "blown:" stock as hand-blown
		# ones, carrying the player's best custom outline/logo/volume.
		fi.add_to_storage("blown:" + output_var, total)
	var stars: String = skill.stars(skill.best_score_for(output_var)) if skill else ""
	var free_batch: bool = bool(batch.get("free_batch", false))
	batch = {}
	batch_changed.emit()

	var summary := "Collected %d x %s  %s" % [total, display, stars]
	if bonus_qty > 0:
		summary += "  (+%d bonus!)" % bonus_qty
	if free_batch:
		summary += "  — materials refunded!"
	return summary
