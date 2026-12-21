# cave_taproom_decor.gd — cave-sourced taproom decorations.
#
# Crafted from cave slate, marble, quartz, and copper. Each piece contributes
# taproom beauty / prestige and can be placed from the cave-stone catalog.
class_name CaveTaproomDecor

const CATALOG := [
	{
		"id": "hammered_copper_bar_top",
		"name": "Hammered Copper Bar Top",
		"blurb": "Warm patinated copper with riveted brass trim.",
		"slot": "bar_top",
		"beauty": 12.0,
		"prestige": 8.0,
		"cost": {"copper": 8, "limestone": 2},
		"colors": [Color(0.72, 0.42, 0.22), Color(0.86, 0.62, 0.28), Color(0.55, 0.32, 0.16)],
	},
	{
		"id": "slate_copper_inlay_bar_top",
		"name": "Slate & Copper-Inlay Bar Top",
		"blurb": "Dark cleft slate slabs with flush Kintsugi-style copper channel strips.",
		"slot": "bar_top",
		"beauty": 14.0,
		"prestige": 10.0,
		"cost": {"slate": 6, "copper": 4},
		"colors": [Color(0.18, 0.20, 0.22), Color(0.78, 0.48, 0.26), Color(0.28, 0.30, 0.32)],
	},
	{
		"id": "veined_cave_marble_flight_rail",
		"name": "Veined Cave Marble Flight Rail",
		"blurb": "Polished cave marble bar top with a recessed copper drip tray.",
		"slot": "bar_top",
		"beauty": 16.0,
		"prestige": 12.0,
		"cost": {"marble": 6, "copper": 3},
		"colors": [Color(0.90, 0.88, 0.84), Color(0.62, 0.58, 0.54), Color(0.76, 0.46, 0.24)],
	},
	{
		"id": "cave_rock_mosaic",
		"name": "Cave Rock Mosaic",
		"blurb": "Bar top of geometric slate / marble / quartz diamonds with copper accents.",
		"slot": "bar_top",
		"beauty": 10.0,
		"prestige": 7.0,
		"cost": {"slate": 4, "marble": 3, "quartz": 2, "copper": 2},
		"colors": [Color(0.22, 0.24, 0.26), Color(0.88, 0.86, 0.82), Color(0.86, 0.90, 0.94), Color(0.74, 0.46, 0.24)],
	},
	{
		"id": "raw_quartz_copper_accents",
		"name": "Raw Quartz & Copper Accents",
		"blurb": "Backlit quartz sconce and a hammered copper draft tower.",
		"slot": "accent",
		"beauty": 11.0,
		"prestige": 9.0,
		"cost": {"quartz": 4, "quartz_crystal": 1, "copper": 3},
		"colors": [Color(0.90, 0.95, 0.98), Color(0.70, 0.84, 0.92), Color(0.76, 0.46, 0.24)],
	},
]


static func item(item_id: String) -> Dictionary:
	for entry in CATALOG:
		if String(entry["id"]) == item_id:
			return entry
	return {}


static func catalog_ids() -> Array:
	var ids: Array = []
	for entry in CATALOG:
		ids.append(String(entry["id"]))
	return ids


static func crafting_cost(item_id: String) -> Dictionary:
	return (item(item_id).get("cost", {}) as Dictionary).duplicate()


static func beauty_of(item_id: String) -> float:
	return float(item(item_id).get("beauty", 0.0))


static func prestige_of(item_id: String) -> float:
	return float(item(item_id).get("prestige", 0.0))


static func placed_ids() -> Array:
	var gm = _gm()
	if gm == null:
		return []
	var placed = gm.get("taproom_cave_decor")
	return placed if placed is Array else []


static func is_placed(item_id: String) -> bool:
	return item_id in placed_ids()


## The placed piece filling a slot ("bar_top", "accent"), or "" — the bar has
## room for ONE top at a time.
static func placed_in_slot(slot: String) -> String:
	for item_id in placed_ids():
		if String(item(String(item_id)).get("slot", "")) == slot:
			return String(item_id)
	return ""


static func taproom_beauty_score() -> float:
	var total := 0.0
	for item_id in placed_ids():
		total += beauty_of(String(item_id))
	return total


static func taproom_prestige_score() -> float:
	var total := 0.0
	for item_id in placed_ids():
		total += prestige_of(String(item_id))
	return total


static func can_craft(item_id: String) -> bool:
	var inv = _inv()
	if inv == null:
		return false
	var cost := crafting_cost(item_id)
	for mat in cost.keys():
		if int(inv.get_count(String(mat))) < int(cost[mat]):
			return false
	return item_id != ""


static func craft_and_place(item_id: String) -> String:
	var spec := item(item_id)
	if spec.is_empty():
		return "Unknown decoration."
	if is_placed(item_id):
		return "Already placed in the taproom."
	var slot := String(spec.get("slot", ""))
	var current := placed_in_slot(slot)
	if slot == "bar_top" and current != "":
		return "The bar has one top — take down the %s first." % String(item(current).get("name", ""))
	if not can_craft(item_id):
		return "Need cave stone and copper for that piece."
	var inv = _inv()
	var cost := crafting_cost(item_id)
	for mat in cost.keys():
		inv.remove(String(mat), int(cost[mat]))
	var gm = _gm()
	if gm:
		var placed: Array = placed_ids().duplicate()
		placed.append(item_id)
		gm.taproom_cave_decor = placed
		if gm.has_signal("cave_decor_changed"):
			gm.cave_decor_changed.emit()
	return ""


static func take_down(item_id: String) -> void:
	var gm = _gm()
	if gm == null:
		return
	var placed: Array = placed_ids().duplicate()
	placed.erase(item_id)
	gm.taproom_cave_decor = placed
	if gm.has_signal("cave_decor_changed"):
		gm.cave_decor_changed.emit()


static func _gm() -> Node:
	var ml := Engine.get_main_loop()
	return (ml as SceneTree).root.get_node_or_null("GameManager") if ml is SceneTree else null


static func _inv() -> Node:
	var ml := Engine.get_main_loop()
	return (ml as SceneTree).root.get_node_or_null("CraftingInventory") if ml is SceneTree else null
