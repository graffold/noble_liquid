# crafting_automation.gd — Autoload "CraftingAutomation".
#
# Two jobs, run each morning on the sleep path (see end_day_hud.gd):
#   1. Auto-collect: any station sitting on a finished batch gets picked up
#      on its own, so parts/furniture/glassware land in inventory instead of
#      just piling up waiting for the player to click "Collect."
#   2. Auto-start: on a CRAFT-focus Planner day, if a "trades"-focused
#      employee is assigned this week AND the player picked what to build
#      (see WeeklyPlan.day_craft_item), kick off a fresh batch of it.
#
# Unlike Brewhouse/Forest/Cave automation, there's no minigame or physical
# simulation to skip here — CraftingStationStateBase is already a plain
# load-and-wait batch queue, so this just calls the exact same
# start_batch()/collect()/max_qty_for() the player's own Workshop UI calls.
# No black-box approximation needed, and nothing here holds state of its
# own worth saving — it just presses buttons on the real stations.
extends Node

## Every station this system can drive. A recipe should only ever live on
## one of these — _station_for() figures out which by asking each in turn.
const STATION_PATHS: Array = [
	"/root/WoodworkingState",
	"/root/MetalShopState",
	"/root/GlassAutoShapeState",
]

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_collect_ready_batches()
	_try_auto_craft()


## Anything sitting ready gets picked up on its own, so a full queue doesn't
## block a Planner-driven restart the next morning.
func _collect_ready_batches() -> void:
	for path in STATION_PATHS:
		var st = get_node_or_null(path)
		if st and st.has_method("is_ready") and st.is_ready():
			st.collect()


## Checked once each morning: if today's WeeklyPlan focus is CRAFT, someone's
## weekly focus is "trades", and the player picked an item to build, start a
## fresh batch of it — same "planned, not enforced" philosophy as auto-brew/
## auto-forest/auto-mine.
func _try_auto_craft() -> void:
	var wp = get_node_or_null("/root/WeeklyPlan")
	var tm = get_node_or_null("/root/TimeManager")
	var sr = get_node_or_null("/root/StaffRoster")
	if wp == null or tm == null or sr == null:
		return
	var today: int = tm.total_day_count()
	if not wp.is_craft_day(today):
		return
	var craft_var: String = wp.get_day_craft_item(today)
	if craft_var == "":
		return
	if _find_auto_crafter(sr, wp) == "":
		return
	var st = _station_for(craft_var)
	if st == null or st.is_busy():
		return
	var qty: int = st.max_qty_for(craft_var)
	if qty > 0:
		st.start_batch(craft_var, qty)


## The trades-focused employee today's workshop time is credited to (lead
## preferred, same tie-break as ForestState._find_auto_forester() /
## CaveState._find_auto_miner()). "" if nobody's on trades duty this week.
func _find_auto_crafter(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "trades":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)


## Which of the three stations actually makes `output_var`, or null if none
## of them recognize it.
func _station_for(output_var: String) -> Node:
	for path in STATION_PATHS:
		var st = get_node_or_null(path)
		if st and st.has_method("find_recipe") and st.find_recipe(output_var) != null:
			return st
	return null
