# charring_automation.gd — Autoload "CharringAutomation".
#
# The charring pit's version of "set and forget": the player writes ONE
# number — the minimum charred wood to keep in stock (0 = off, the default,
# so nothing burns until the player actually asks for some) — and a
# trades-focused employee keeps the pit fed on their own. There's no
# priority LIST here like malting or pelletizing: the pit only ever makes
# one thing (8 charred wood + 3 soda ash per load, always that ratio — see
# CharringPitState), so the only real decision left to automate is WHICH
# logs to burn, and the simplest "don't think about it" answer is whichever
# species there's the most spare of.
extends Node

## 0 = automation off. Set from the Priorities tab.
var min_charred_wood: float = 0.0

func set_min_charred_wood(v: float) -> void:
	min_charred_wood = maxf(0.0, v)

func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	_collect_ready_batch()
	_try_auto_char()


## Picks up a finished load on its own.
func _collect_ready_batch() -> void:
	var pit = get_node_or_null("/root/CharringPitState")
	if pit and pit.is_ready():
		pit.collect()


## Checked once each morning: with the pit idle, a target actually set, and a
## trades-focused employee on duty, burns whichever log species there's the
## most of — as long as charred wood stock is still under the target.
func _try_auto_char() -> void:
	if min_charred_wood <= 0.0:
		return
	var pit = get_node_or_null("/root/CharringPitState")
	var inv = get_node_or_null("/root/CraftingInventory")
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if pit == null or inv == null or wp == null or sr == null:
		return
	if pit.is_busy():
		return
	if float(inv.get_count("charred_wood")) >= min_charred_wood:
		return
	if _find_auto_charrer(sr, wp) == "":
		return
	var log_var := _most_stocked_log(inv, pit)
	if log_var == "":
		return
	pit.start_batch(log_var)


## Whichever valid log species has the most on hand — enough to fill a
## load — or "" if none of them do.
func _most_stocked_log(inv, pit) -> String:
	var best_var := ""
	var best_count := 0
	for log_var in pit.VALID_LOG_VARS:
		var count: int = inv.get_count(log_var)
		if count >= pit.LOGS_PER_BATCH and count > best_count:
			best_var = log_var
			best_count = count
	return best_var


## The trades-focused employee today's charring is credited to (lead
## preferred, same tie-break as ForestState's own _find_auto_forester()).
## "" if nobody's on trades duty this week.
func _find_auto_charrer(sr, wp) -> String:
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

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {"min_charred_wood": min_charred_wood}

func load_save_data(data: Dictionary) -> void:
	min_charred_wood = float(data.get("min_charred_wood", 0.0))
