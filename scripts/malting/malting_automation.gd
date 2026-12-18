# malting_automation.gd — Autoload "MaltingAutomation".
#
# Runs the malt house on its own, once a day, off a priority list the player
# writes ONCE instead of picking a malt every single morning (see
# MaltingPriority) — the "set and forget" cousin of the Workshop's
# day-by-day CraftingAutomation. Two jobs each morning:
#   1. Auto-collect: a finished batch is picked up on its own — into a silo
#      that already takes it if there's room, bagged otherwise — so the line
#      doesn't sit full waiting on a click.
#   2. Auto-start: with the line idle and a "farm"-focused employee on duty,
#      walk MaltingPriority top to bottom and malt the first entry that's
#      below its minimum AND has raw grain on hand to make it — using the
#      exact same start_batch()/collect_to_bags()/collect_to_silo() the
#      Malting Line panel itself uses.
#
# Raw grain is already flowing in on its own: FarmState's auto-farm (see
# FarmState._try_auto_farm()) harvests ready barley/wheat/rye/oats straight
# into IngredientInventory.raw_grain_lbs — this just spends it.
extends Node

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_collect_ready_batch()
	_try_auto_malt()


## Picks up a finished batch on its own: tops off a silo that already takes
## this malt if there's room, bags whatever's left over.
func _collect_ready_batch() -> void:
	var mh = get_node_or_null("/root/MaltHouseState")
	if mh == null or not mh.is_ready():
		return
	var malt_var := String(mh.batch.get("malt_var", ""))
	var sm = get_node_or_null("/root/SiloManager")
	if sm and malt_var != "":
		var accepting: Array = sm.silos_accepting(malt_var)
		if not accepting.is_empty():
			mh.collect_to_silo(int(accepting[0]["id"]))
			return
	mh.collect_to_bags()


## Checked once each morning: with the line free and a farm-focused employee
## on duty, malt whatever the priority list needs most that there's actually
## raw grain for.
func _try_auto_malt() -> void:
	var mh = get_node_or_null("/root/MaltHouseState")
	var mp = get_node_or_null("/root/MaltingPriority")
	var inv = get_node_or_null("/root/IngredientInventory")
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if mh == null or mp == null or inv == null or wp == null or sr == null:
		return
	if mh.is_busy():
		return
	if _find_auto_maltster(sr, wp) == "":
		return
	for t in mp.targets():
		var malt_var: String = String(t.get("malt_var", ""))
		var min_lbs: float = float(t.get("min_lbs", 0.0))
		if malt_var == "" or min_lbs <= 0.0:
			continue
		var have: float = _current_stock(inv, malt_var)
		if have >= min_lbs:
			continue
		if _start_batch_for(mh, inv, malt_var, min_lbs - have):
			return   # the line only runs one batch at a time


## The farm-focused employee today's malting time is credited to (lead
## preferred, same tie-break as FarmState's own _find_auto_farmer()). "" if
## nobody's on farm duty this week.
func _find_auto_maltster(sr, wp) -> String:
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


## Farm malt on hand, plus any purchased stock of the same variety, plus
## whatever's already banked in a silo — the full "brewable" picture, since
## the goal is never running short at the mash tun, not just a full silo.
func _current_stock(inv, malt_var: String) -> float:
	var purchased = inv.get(malt_var)
	var total: float = inv.farm_malt(malt_var) + (float(purchased) if purchased != null else 0.0)
	var sm = get_node_or_null("/root/SiloManager")
	if sm:
		total += sm.total_lbs_of(malt_var)
	return total


## Starts a batch of `malt_var` sized to cover `shortfall_lbs` (never under
## the line's minimum batch), from whichever star band of its raw grain has
## enough on hand alone. Returns true if a batch actually got started.
func _start_batch_for(mh, inv, malt_var: String, shortfall_lbs: float) -> bool:
	var source_key := _source_key_for_malt(malt_var)
	var grain = _grain_for(mh, source_key, malt_var)
	if grain == null:
		return false
	var band := _best_raw_band(inv, source_key)
	if int(band.get("star", -1)) < 0:
		return false
	var yield_frac: float = MaltHouseState.yield_for(grain)
	var raw_needed: float = shortfall_lbs / yield_frac if yield_frac > 0.0 else shortfall_lbs
	raw_needed = maxf(raw_needed, MaltHouseState.MIN_BATCH_LBS)
	var raw_lbs: float = minf(raw_needed, float(band.get("lbs", 0.0)))
	raw_lbs = minf(raw_lbs, mh.capacity_lbs)
	var err: String = mh.start_batch(source_key, int(band.get("star", 0)), raw_lbs, malt_var)
	return err == ""


## The raw grain a finished malt is made from — barley, for anything not
## explicitly one of the other grains' single malt (see
## MaltHouseState.NON_BARLEY_MALTS).
func _source_key_for_malt(malt_var: String) -> String:
	for key in MaltHouseState.NON_BARLEY_MALTS.keys():
		if String(MaltHouseState.NON_BARLEY_MALTS[key]) == malt_var:
			return key
	return "barley"


func _grain_for(mh, source_key: String, malt_var: String):
	for g in mh.producible_malts(source_key):
		if g.inventory_var == malt_var:
			return g
	return null


## The best-quality star band of `source_key` raw grain with enough lbs to
## run at least a minimum batch on its own — bands can't be blended together.
func _best_raw_band(inv, source_key: String) -> Dictionary:
	var bands: Dictionary = inv.raw_grain_band(source_key)
	var best_star := -1
	var best_lbs := 0.0
	for sk in bands.keys():
		var lbs := float(bands[sk])
		if lbs < MaltHouseState.MIN_BATCH_LBS:
			continue
		var star := int(sk)
		if star > best_star:
			best_star = star
			best_lbs = lbs
	return {"star": best_star, "lbs": best_lbs}
