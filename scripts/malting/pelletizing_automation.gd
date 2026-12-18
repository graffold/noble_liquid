# pelletizing_automation.gd — Autoload "PelletizingAutomation".
#
# The hops counterpart to MaltingAutomation, one door down in the Kiln. Same
# set-and-forget shape: the player writes a priority list ONCE
# (HopPelletizingPriority — "keep at least N oz of Citra pellets on hand")
# and a farm-focused employee tops it up on their own each morning. Unlike
# the malt house's raw-grain-into-many-possible-malts choice, pelletizing is
# a single decision at intake — pellet, not whole cone (see
# PelletizerState.start_batch()'s `form` argument) — so this is the simplest
# of the processing lines: two jobs each morning:
#   1. Auto-collect: a finished batch is picked up on its own.
#   2. Auto-start: with the kiln idle and a farm-focused employee on duty,
#      walk HopPelletizingPriority top to bottom and kiln-and-pelletize the
#      first entry that's short, straight from wet cones — using the exact
#      same start_batch(hop_var, star, "pellet", wet_oz) the Pelletizer
#      panel itself uses.
#
# Wet cones are already flowing in on their own: FarmState's auto-farm (see
# FarmState._try_auto_farm()) picks ready hop bines straight into
# IngredientInventory.wet_hops_oz, earlier the same morning — so a hop
# picked today can be kilned into pellets that same day.
extends Node

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_collect_ready_batch()
	_try_auto_pelletize()


## Picks up a finished batch of pellets on its own.
func _collect_ready_batch() -> void:
	var pz = get_node_or_null("/root/PelletizerState")
	if pz and pz.is_ready():
		pz.collect()


## Checked once each morning: with the kiln free and a farm-focused employee
## on duty, pelletize whatever the priority list needs most that there's
## actually wet cones for.
func _try_auto_pelletize() -> void:
	var pz = get_node_or_null("/root/PelletizerState")
	var pp = get_node_or_null("/root/HopPelletizingPriority")
	var inv = get_node_or_null("/root/IngredientInventory")
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if pz == null or pp == null or inv == null or wp == null or sr == null:
		return
	if pz.is_busy():
		return
	if _find_auto_kilner(sr, wp) == "":
		return
	for t in pp.targets():
		var hop_var: String = String(t.get("hop_var", ""))
		var min_oz: float = float(t.get("min_oz", 0.0))
		if hop_var == "" or min_oz <= 0.0:
			continue
		var have: float = _current_stock(inv, hop_var)
		if have >= min_oz:
			continue
		if _start_batch_for(pz, inv, hop_var, min_oz - have):
			return   # the kiln only runs one batch at a time


## The farm-focused employee today's kiln time is credited to (lead
## preferred, same tie-break as FarmState's own _find_auto_farmer()). "" if
## nobody's on farm duty this week.
func _find_auto_kilner(sr, wp) -> String:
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


## Home-processed pellets (all star grades) plus purchased T90 pellet stock
## of the same variety — the full "brewable pellets" picture, since the goal
## is never running short at the kettle, not just a full jar.
func _current_stock(inv, hop_var: String) -> float:
	var purchased = inv.get(hop_var)
	var total: float = (float(purchased) if purchased != null else 0.0)
	for star in [1, 2, 3, 4, 5]:
		total += inv.home_hops_oz(hop_var, "pellet", star)
	return total


## Starts a pellet batch of `hop_var` sized to cover `shortfall_oz` (never
## under the kiln's minimum batch), from whichever star band of its wet
## cones has enough on hand alone. Returns true if a batch actually started.
func _start_batch_for(pz, inv, hop_var: String, shortfall_oz: float) -> bool:
	var band := _best_wet_band(inv, hop_var, pz.MIN_BATCH_OZ)
	if int(band.get("star", -1)) < 0:
		return false
	var yield_frac: float = pz.estimate_output(1.0, "pellet")
	var wet_needed: float = shortfall_oz / yield_frac if yield_frac > 0.0 else shortfall_oz
	wet_needed = maxf(wet_needed, pz.MIN_BATCH_OZ)
	var wet_oz: float = minf(wet_needed, float(band.get("oz", 0.0)))
	wet_oz = minf(wet_oz, pz.capacity_oz)
	var err: String = pz.start_batch(hop_var, int(band.get("star", 0)), "pellet", wet_oz)
	return err == ""


## The best-quality star band of wet cones for `hop_var` with enough oz to
## run at least a minimum batch on its own — bands can't be blended together.
func _best_wet_band(inv, hop_var: String, min_batch_oz: float) -> Dictionary:
	var bands: Dictionary = inv.wet_hops_band(hop_var)
	var best_star := -1
	var best_oz := 0.0
	for sk in bands.keys():
		var oz := float(bands[sk])
		if oz < min_batch_oz:
			continue
		var star := int(sk)
		if star > best_star:
			best_star = star
			best_oz = oz
	return {"star": best_star, "oz": best_oz}
