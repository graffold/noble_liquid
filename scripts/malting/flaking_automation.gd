# flaking_automation.gd — Autoload "FlakingAutomation".
#
# The flaking line's version of MaltingAutomation, one station over. Same
# set-and-forget shape: the player writes a priority list ONCE
# (FlakingPriority — "keep at least N lbs of flaked oats on hand") and a
# farm-focused employee tops it up on their own each morning. Even simpler
# than malting: each raw grain flakes into exactly ONE product (see
# FlakingState.FLAKE_MAP — wheat, oats and corn each have a single flaked
# form, no "which malt" choice), so there's no picking a target output for
# a given source grain. Two jobs each morning:
#   1. Auto-collect: a finished batch is picked up on its own (into a silo
#      that takes it if there's room, bagged otherwise).
#   2. Auto-start: with the line idle and a farm-focused employee on duty,
#      walk FlakingPriority top to bottom and flake the first entry that's
#      below its minimum AND has raw grain on hand to make it — using the
#      exact same start_batch()/collect_to_bags()/collect_to_silo() the
#      Flaking Line panel itself uses.
#
# Raw grain is already flowing in on its own: FarmState's auto-farm (see
# FarmState._try_auto_farm()) harvests ready wheat/oats/corn straight into
# IngredientInventory.raw_grain_lbs, earlier the same morning — so grain
# picked today can be flaked that same day.
extends Node

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_collect_ready_batch()
	_try_auto_flake()


## Picks up a finished batch on its own: tops off a silo that already takes
## this flake if there's room, bags whatever's left over.
func _collect_ready_batch() -> void:
	var fl = get_node_or_null("/root/FlakingState")
	if fl == null or not fl.is_ready():
		return
	var flake_var := String(fl.batch.get("flake_var", ""))
	var sm = get_node_or_null("/root/SiloManager")
	if sm and flake_var != "":
		var accepting: Array = sm.silos_accepting(flake_var)
		if not accepting.is_empty():
			fl.collect_to_silo(int(accepting[0]["id"]))
			return
	fl.collect_to_bags()


## Checked once each morning: with the line free and a farm-focused employee
## on duty, flake whatever the priority list needs most that there's
## actually raw grain for.
func _try_auto_flake() -> void:
	var fl = get_node_or_null("/root/FlakingState")
	var fp = get_node_or_null("/root/FlakingPriority")
	var inv = get_node_or_null("/root/IngredientInventory")
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if fl == null or fp == null or inv == null or wp == null or sr == null:
		return
	if fl.is_busy():
		return
	if _find_auto_flaker(sr, wp) == "":
		return
	for t in fp.targets():
		var flake_var: String = String(t.get("flake_var", ""))
		var min_lbs: float = float(t.get("min_lbs", 0.0))
		if flake_var == "" or min_lbs <= 0.0:
			continue
		var have: float = _current_stock(inv, flake_var)
		if have >= min_lbs:
			continue
		if _start_batch_for(fl, inv, flake_var, min_lbs - have):
			return   # the line only runs one batch at a time


## The farm-focused employee today's flaking time is credited to (lead
## preferred, same tie-break as FarmState's own _find_auto_farmer()). "" if
## nobody's on farm duty this week.
func _find_auto_flaker(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "farm":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)


## Farm-flaked stock on hand (it rides the same farm-malt bands as malt),
## plus any purchased stock of the same variety, plus whatever's already
## banked in a silo.
func _current_stock(inv, flake_var: String) -> float:
	var purchased = inv.get(flake_var)
	var total: float = inv.farm_malt(flake_var) + (float(purchased) if purchased != null else 0.0)
	var sm = get_node_or_null("/root/SiloManager")
	if sm:
		total += sm.total_lbs_of(flake_var)
	return total


## Starts a batch of `flake_var` sized to cover `shortfall_lbs` (never under
## the line's minimum batch), from whichever star band of its raw grain has
## enough on hand alone. Returns true if a batch actually started.
func _start_batch_for(fl, inv, flake_var: String, shortfall_lbs: float) -> bool:
	var source_key := _source_key_for_flake(flake_var)
	if source_key == "":
		return false
	var band := _best_raw_band(inv, source_key, fl.MIN_BATCH_LBS)
	if int(band.get("star", -1)) < 0:
		return false
	var yield_frac: float = fl.FLAKE_YIELD
	var raw_needed: float = shortfall_lbs / yield_frac if yield_frac > 0.0 else shortfall_lbs
	raw_needed = maxf(raw_needed, fl.MIN_BATCH_LBS)
	var raw_lbs: float = minf(raw_needed, float(band.get("lbs", 0.0)))
	raw_lbs = minf(raw_lbs, fl.capacity_lbs)
	var err: String = fl.start_batch(source_key, int(band.get("star", 0)), raw_lbs)
	return err == ""


## The raw grain a flaked product is made from (reverse of FlakingState.FLAKE_MAP).
func _source_key_for_flake(flake_var: String) -> String:
	for key in FlakingState.FLAKE_MAP.keys():
		if String(FlakingState.FLAKE_MAP[key]) == flake_var:
			return key
	return ""


## The best-quality star band of `source_key` raw grain with enough lbs to
## run at least a minimum batch on its own — bands can't be blended together.
func _best_raw_band(inv, source_key: String, min_batch_lbs: float) -> Dictionary:
	var bands: Dictionary = inv.raw_grain_band(source_key)
	var best_star := -1
	var best_lbs := 0.0
	for sk in bands.keys():
		var lbs := float(bands[sk])
		if lbs < min_batch_lbs:
			continue
		var star := int(sk)
		if star > best_star:
			best_star = star
			best_lbs = lbs
	return {"star": best_star, "lbs": best_lbs}
