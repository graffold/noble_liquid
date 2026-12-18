# hop_extract_automation.gd — Autoload "HopExtractAutomation".
#
# The extraction tank's version of the same set-and-forget shape as
# MaltingAutomation / PelletizingAutomation / FlakingAutomation, with one
# difference: a CO₂ run is INSTANT (see HopExtractState.run()), not an
# overnight batch — so there's no "collect a finished batch" step, just a
# same-morning run. It still only does one run a day, the same "a day's
# work" pacing every other station uses.
#
# A farm-focused employee, once a day:
#   1. Tops off the tank's onboard CO₂ cylinder from the shared supply (see
#      HopExtractState.refill_co2() — a partial top-up if the shared tank is
#      low, never more than it actually has).
#   2. Walks HopExtractPriority top to bottom and runs the first entry
#      that's short, spending that SAME hop variety's pellets — home-grown
#      pellets first (any star band), then bought pellets if there's no
#      home stock — never a different variety's pellets, exactly like
#      PelletizingAutomation never crosses varieties.
extends Node

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_try_auto_extract()


## Checked once each morning: with a farm-focused employee on duty, tops off
## the CO₂ tank, then runs whichever priority target is short — as long as
## there's both pellets and CO₂ enough for at least a minimum run.
func _try_auto_extract() -> void:
	var he = get_node_or_null("/root/HopExtractState")
	var ep = get_node_or_null("/root/HopExtractPriority")
	var inv = get_node_or_null("/root/IngredientInventory")
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if he == null or ep == null or inv == null or wp == null or sr == null:
		return
	if _find_auto_extractor(sr, wp) == "":
		return
	he.refill_co2()
	for t in ep.targets():
		var hop_var: String = String(t.get("hop_var", ""))
		var min_oz: float = float(t.get("min_oz", 0.0))
		if hop_var == "" or min_oz <= 0.0:
			continue
		var have: float = inv.extract_total_oz(hop_var)
		if have >= min_oz:
			continue
		if _run_extract_for(he, inv, hop_var, min_oz - have):
			return   # one run a day


## The farm-focused employee today's extraction run is credited to (lead
## preferred, same tie-break as FarmState's own _find_auto_farmer()). "" if
## nobody's on farm duty this week.
func _find_auto_extractor(sr, wp) -> String:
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


## Runs an extraction sized to cover `shortfall_oz` of extract (never under
## the tank's minimum run), spending `hop_var`'s own pellets and clamped by
## however much CO₂ is actually in the tank. Returns true if a run happened.
func _run_extract_for(he, inv, hop_var: String, shortfall_oz: float) -> bool:
	var src := _best_pellet_source(he, inv, hop_var)
	if src.is_empty():
		return false
	var raw_lbs: float = shortfall_oz * he.LBS_PER_OZ_EXTRACT
	raw_lbs = maxf(raw_lbs, he.MIN_LBS)
	raw_lbs = minf(raw_lbs, he.max_lbs_for(src))
	# Clamp to what the tank's CO₂ can actually run right now.
	var max_lbs_by_co2: float = he.co2_level * he.LBS_PER_OZ_EXTRACT / he.CO2_PER_OZ_EXTRACT
	raw_lbs = minf(raw_lbs, max_lbs_by_co2)
	if raw_lbs < he.MIN_LBS:
		return false
	var err: String = he.run(src, raw_lbs)
	return err == ""


## `hop_var`'s own pellets, home-grown stock preferred (any star band, best
## first) over bought stock — the same "use what the farm grew first" order
## malting keeps between farm_malt and purchased. Never a different variety.
func _best_pellet_source(he, inv, hop_var: String) -> Dictionary:
	var best_star := -1
	var best_oz := 0.0
	for star in [5, 4, 3, 2, 1]:
		var oz: float = inv.home_hops_oz(hop_var, "pellet", star)
		if oz > 0.5:
			best_star = star
			best_oz = oz
			break
	if best_star >= 0:
		return {
			"kind": "home", "hop_var": hop_var, "star": best_star, "oz": best_oz,
			"base_aa": he.base_aa_of(hop_var),
		}
	var purchased: float = float(inv.get(hop_var))
	if purchased > 0.5:
		return {
			"kind": "purchased", "hop_var": hop_var, "star": -1, "oz": purchased,
			"base_aa": he.base_aa_of(hop_var),
		}
	return {}
