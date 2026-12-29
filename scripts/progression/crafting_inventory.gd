# crafting_inventory.gd — Autoload singleton. Register as "CraftingInventory".
# Stores counts of every raw material and crafted-but-unused part.
# See CraftingDatabase for the full list.
extends Node

signal changed

var counts: Dictionary = {}   # inventory_var -> int

func _ready() -> void:
	# Seed the inventory with zero entries for every item.
	for it in CraftingDatabase.all_items():
		if not counts.has(it.inventory_var):
			counts[it.inventory_var] = 0
	# A few cozy starter items
	counts["iron_ore"]   = 6
	counts["nickel_ore"] = 3   # otherwise stainless_bar (needed for pipe/valve/
	                           # fittings) is uncraftable until a mid-tier dig
	counts["oak_wood"]   = 10  # enough plank/beam stock to start shoring up the cave
	counts["iron_bar"]   = 2
	counts["stainless_bar"] = 2
	counts["plank"]      = 6
	counts["beam"]       = 25  # a beam+pipe per cell adds up fast once laying a run
	counts["pipe"]       = 25
	counts["cave_valve"]      = 10  # butterfly valves — local gates on a cave pipe run
	counts["cave_t_fitting"]  = 10  # T-junctions — 3-way branches
	counts["cave_elbow"]      = 10  # elbows — turn a run around a corner
	counts["cave_pipe_3"]     = 4   # pre-assembled bulk straight runs, cheaper than singles
	counts["cave_pipe_5"]     = 2
	counts["gasket"]     = 2
	# Glassmaking starter stock — enough to blow ~10 glasses from a fresh game
	# (each pint glass = 1 quartz + 1 soda ash + 1 limestone).
	counts["quartz"]     = 10
	counts["soda_ash"]   = 10
	counts["limestone"]  = 10
	counts["slate"]      = 8
	counts["marble"]     = 6
	counts["copper"]     = 8
	_give_run_kit()
	_give_water_test_kit()
	_give_automation_kit()

func get_count(inv_var: String) -> int:
	return counts.get(inv_var, 0)

func add(inv_var: String, amount: int = 1) -> void:
	counts[inv_var] = get_count(inv_var) + amount
	changed.emit()

func remove(inv_var: String, amount: int = 1) -> bool:
	if get_count(inv_var) < amount: return false
	counts[inv_var] -= amount
	changed.emit()
	return true

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "counts": counts.duplicate(), "starter_run_kit": starter_run_kit, "starter_water_kit": starter_water_kit, "starter_automation_kit": starter_automation_kit }

func load_save_data(data: Dictionary) -> void:
	var saved = data.get("counts", {})
	for key in saved:
		counts[key] = saved[key]
	# older saves get the 12-11 run kit once (on top of what the save had)
	starter_run_kit = bool(data.get("starter_run_kit", false))
	if not starter_run_kit:
		for k in STARTER_RUN_KIT:
			if not (saved as Dictionary).has(k):
				counts[k] = 0
	_give_run_kit()
	starter_water_kit = bool(data.get("starter_water_kit", false))
	_give_water_test_kit()
	starter_automation_kit = bool(data.get("starter_automation_kit", false))
	_give_automation_kit()

# ─── (12-11) Starter run kit ─────────────────────────────────────────────────
# user: "give the player air pumps and air pipes to pump two caves of air to the
# sour warehouse" + "enough pipes and pumps to pump the farthest water back to
# the brewery". Cave-air: the two nearest Wild Yeast Caverns are ~5–35 pipe
# cells from the entrance (tools/_cavern_path_probe.gd), so ~60 cells of run
# plus fittings, beams to shore it, and blower batteries (the air pumps'
# power, 3 days each). Water: the farthest spring (Crag gypsum, 70 ft — or
# 80 ft up through the cave) + battery-pump kits (Trails.PUMP_KIT_ITEM).
const STARTER_RUN_KIT := {
	"pipe": 140,             # 60 cave-air cells + 80 ft spring line
	"cave_pipe_5": 6, "cave_pipe_3": 6,
	"cave_elbow": 12, "cave_t_fitting": 6, "cave_valve": 6,
	"beam": 40,
	"cave_battery": 8,       # blower (air pump) power — ~24 days of cave air
	"water_pump_kit": 2,     # free battery pumps at a spring
}
var starter_run_kit: bool = false

func _give_run_kit() -> void:
	if starter_run_kit:
		return
	for k in STARTER_RUN_KIT:
		counts[k] = get_count(k) + int(STARTER_RUN_KIT[k])
	starter_run_kit = true

# ─── (Phase 2C) Playtest-ready starting water infrastructure ────────────────
# Working pump kit + enough stone / wood / pipes to lay a pathway and a pipe
# run to the farthest forest spring. Amounts come from Trails.starting_water_kit()
# which measures the tile/segment distance and adds headroom.
var starter_water_kit: bool = false

func _give_water_test_kit() -> void:
	if starter_water_kit:
		return
	var kit: Dictionary = Trails.starting_water_kit()
	for k in ["water_pump_kit", "pipe", "gravel", "oak_wood", "large_stone"]:
		counts[k] = maxi(get_count(k), int(kit.get(k, 0)))
	starter_water_kit = true

# ─── Starter automation kit ──────────────────────────────────────────────────
# The parts for one self-filling hot water tank (LevelControl), so the first one can be
# built straight away. After that they're made at the metal shop or bought.
const STARTER_AUTOMATION_KIT := {"contact_level_sensor": 2, "auto_valve": 1, "control_box": 1}
var starter_automation_kit: bool = false

func _give_automation_kit() -> void:
	if starter_automation_kit:
		return
	for k in STARTER_AUTOMATION_KIT:
		counts[k] = get_count(k) + int(STARTER_AUTOMATION_KIT[k])
	starter_automation_kit = true
