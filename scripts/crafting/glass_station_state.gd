# glass_station_state.gd — Autoload "GlassStationState".
#
# Passive prep side of the Glass Blowing Station (batch + melt, and the two
# utility GLASS_PARTs) — extends CraftingStationStateBase exactly like
# WoodworkingState/MetalShopState. The ACTIVE "shape a pint glass" step lives
# in glass_blowing_minigame.gd and reads `furnace_tier` from here to decide
# which of CraftingRecipeDatabase.glass_shape_recipes() are attemptable.
extends CraftingStationStateBase

signal furnace_upgraded

const MAX_FURNACE_TIER := 3

# Parts consumed to build the furnace up a tier (Tier 1 is the starter,
# already built — no cost). Balancing is a placeholder, not final.
const UPGRADE_COST := {
	2: {"fire_brick": 4, "steel_sheet": 1, "heating_coil": 1},
	3: {"fire_brick": 6, "steel_sheet": 2, "valve": 1},
}

var furnace_tier: int = 1

func _ready() -> void:
	station = "glass"
	tree_key = "Glassblowing"

## Glass shapes attemptable right now: unlocked by furnace tier AND, for
## shapes that need an owned mold (Growler/Crowler), only shown once that
## mold has been crafted at the Metal Shop (the mold is a TOOL — owning one
## is enough, it isn't consumed per glass).
func available_glass_shapes() -> Array:
	# ── EVERY glass is unlocked right now (furnace-tier + mold gating disabled). ──
	# To restore gating later, return the filtered list below instead:
	#   var inv = get_node_or_null("/root/CraftingInventory")
	#   var out: Array = []
	#   for r in CraftingRecipeDatabase.glass_shapes_for_tier(furnace_tier):
	#       if r.requires_tool != "" and (inv == null or inv.get_count(r.requires_tool) <= 0):
	#           continue
	#       out.append(r)
	#   return out
	return CraftingRecipeDatabase.glass_shape_recipes()

func molten_glass_available() -> int:
	var inv = get_node_or_null("/root/CraftingInventory")
	return inv.get_count("molten_glass") if inv else 0

func can_upgrade_furnace() -> bool:
	return furnace_tier < MAX_FURNACE_TIER

func upgrade_cost() -> Dictionary:
	return UPGRADE_COST.get(furnace_tier + 1, {})

## Returns "" on success, otherwise an error message.
func upgrade_furnace() -> String:
	if not can_upgrade_furnace():
		return "Furnace is already at its top tier."
	var cost: Dictionary = upgrade_cost()
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return "Inventory unavailable."
	for k in cost:
		if inv.get_count(k) < int(cost[k]):
			return "Not enough %s on hand." % k
	for k in cost:
		inv.remove(k, int(cost[k]))
	furnace_tier += 1
	furnace_upgraded.emit()
	return ""

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var d := super.get_save_data()
	d["furnace_tier"] = furnace_tier
	return d

func load_save_data(data: Dictionary) -> void:
	super.load_save_data(data)
	furnace_tier = int(data.get("furnace_tier", 1))
