# sleep_tanks_inventory_smoke.gd — puts a batch in a real fermentor in main.tscn,
# sleeps through EndDayHud._start_sleep() (the "Save / Go to Bed" path) for a few
# nights, then does the save → cold load → re-enter-brewery round trip.
# Checks: the tank advances one fermentation day per night (and moves to D-Rest on
# schedule), packaged beer (a filled keg + a pallet of cases) ages one day per night,
# the inventories don't change from sleeping, and after loading, the
# tank, packaged-beer ages and every inventory match what was saved.
# Run (windowed, real renderer):  Godot --path . -s res://scripts/tests/sleep_tanks_inventory_smoke.gd
# Also works with --headless.
extends SceneTree

const TEST_SLOT := 9   # SaveSystem.BOT_SLOT — hidden, never a player slot
const INVENTORIES := ["IngredientInventory", "YeastInventory", "PackagedBeerInventory",
	"FloorInventory", "CraftingInventory", "PartsInventory"]
const TANK_KEYS := ["state", "recipe_name", "days_fermenting", "_total_hours_fermenting",
	"current_plato", "actual_abv", "current_bbl", "d_rest_done", "cold_crash_days",
	"conditioning_days", "overhold_days"]

# FermentorTank.FermentorState — the class name can't be referenced from a -s script.
const STATE_NAMES := ["EMPTY", "FERMENTING", "D_REST", "COLD_CRASH", "CONDITIONING", "READY", "CLEANING", "FILTERING"]

var fail := 0
var tm
var hud
var tank_id := -1
var keg_id := -1
var pallet_name := ""


func _init() -> void:
	_run.call_deferred()


func _err(msg: String) -> void:
	push_error(msg)
	print("[TANKS] !! ", msg)
	fail += 1


func _sleep_via_button() -> void:
	hud._start_sleep()
	for i in 4000:
		await process_frame
		for c in root.get_children():
			if c is DayReportScreen and not c.is_queued_for_deletion():
				c._dismiss()
		if not hud._sleeping:
			return
	_err("sleep sequence never finished")


func _tank():
	for t in get_nodes_in_group("fermentor_tanks"):
		if is_instance_valid(t) and t.tank_id == tank_id:
			return t
	return null


func _tank_snap() -> Dictionary:
	var t = _tank()
	var d := {}
	if t == null:
		return d
	for k in TANK_KEYS:
		d[k] = t.get(k)
	return d


func _keg():
	for k in get_nodes_in_group("beer_kegs"):
		if is_instance_valid(k) and k.keg_id == keg_id:
			return k
	return null


func _pallet():
	for p in get_nodes_in_group("pallets"):
		if is_instance_valid(p) and String(p.name) == pallet_name:
			return p
	return null


## Packaged-beer ages: keg days_in_keg and the case pallet's days_since_packaged
## (-1 when the object can't be found).
func _pkg_age() -> Dictionary:
	var k = _keg()
	var p = _pallet()
	var pd = p.get_meta("packaged_beer_data") if p and p.has_meta("packaged_beer_data") else {}
	return {"keg": int(k.days_in_keg) if k else -1,
		"keg_quality": float(k.quality_score) if k else -1.0,
		"pallet": int(pd.get("days_since_packaged", -1))}


func _inv_snap() -> Dictionary:
	var d := {}
	for n in INVENTORIES:
		var node = root.get_node_or_null(n)
		if node and node.has_method("get_save_data"):
			# JSON round-trip so int/float differences from the save file don't count.
			d[n] = JSON.parse_string(JSON.stringify(node.get_save_data()))
	# FloorInventory.load_save_data() deliberately folds retired glass staging
	# back into the cabinet, so compare glass totals (cabinet + staged).
	var fl: Dictionary = d.get("FloorInventory", {})
	if fl.has("glass_staging"):
		for area in fl.glass_staging:
			for gv in fl.glass_staging[area]:
				if fl.counts.has(gv):
					fl.counts[gv]["storage"] = float(fl.counts[gv]["storage"]) + float(fl.glass_staging[area][gv])
		fl.erase("glass_staging")
	d["money"] = snappedf(float(root.get_node("/root/EconomyManager").money), 0.01)
	return d


## Report the top-level keys that differ between two inventory snapshots.
func _inv_diff(a: Dictionary, b: Dictionary) -> Array:
	var out := []
	for n in a.keys():
		if JSON.stringify(a[n]) == JSON.stringify(b.get(n)):
			continue
		if a[n] is Dictionary and b.get(n) is Dictionary:
			for k in a[n].keys():
				if JSON.stringify(a[n][k]) != JSON.stringify(b[n].get(k)):
					out.append("%s.%s: %s → %s" % [n, k, str(a[n][k]).left(80), str(b[n].get(k)).left(80)])
		else:
			out.append("%s: %s → %s" % [n, str(a[n]).left(80), str(b.get(n)).left(80)])
	return out


func _date() -> String:
	return "%s %02d:00 (total day %d)" % [tm.formatted_date(), tm.hour, tm.total_day_count()]


func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	hud = root.get_node("/root/EndDayHud")
	var gm = root.get_node("/root/GameManager")
	var ss = root.get_node("/root/SaveSystem")

	var slot_path: String = ss._slot_path(TEST_SLOT)
	var backup = null
	if FileAccess.file_exists(slot_path):
		backup = FileAccess.get_file_as_bytes(slot_path)
	ss.active_slot = TEST_SLOT

	gm.is_new_game = true
	change_scene_to_file("res://scenes/main.tscn")
	for i in 60:
		await process_frame
	for c in current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free(); root.get_node("/root/MenuStack").pop()

	# ── Knock out a batch into the first empty fermentor (same call knockout makes) ──
	for t in get_nodes_in_group("fermentor_tanks"):
		if "state" in t and t.state == 0:
			tank_id = t.tank_id
			break
	if tank_id < 0:
		_err("no empty fermentor in main.tscn")
		quit(1)
		return
	tm.hour = 10
	_tank().start_fermentation({"name": "Sleep Test Pale", "style": "American Pale Ale",
		"abv": 5.2, "ibu": 35.0, "srm": 5.0, "bbl": 15.0, "knockout_temp_f": 66.0})
	print("[TANKS] %s — knocked out into FV #%d: %s" % [_date(), tank_id, str(_tank_snap())])

	# ── Packaged beer: fill a keg and stamp a pallet of cases (what the keg
	#    filler and the packaging line do), so we can watch them age. ──
	for k in get_nodes_in_group("beer_kegs"):
		if k.state == 0:   # BeerKeg.KegState.EMPTY
			keg_id = k.keg_id
			k._apply_fill({"recipe_name": "Sleep Test Pale", "style": "American Pale Ale"},
				124.0, tm.formatted_date(), 85.0, 90.0)
			break
	for p in get_nodes_in_group("pallets"):
		if not p.has_meta("packaged_beer_data") and p.get_script() \
				and String(p.get_script().resource_path).ends_with("logistics/pallet.gd"):
			pallet_name = String(p.name)
			p.set_meta("packaged_beer_data", {"recipe_name": "Sleep Test Pale",
				"package_type": "can", "days_since_packaged": 0, "total_score": 85.0})
			break
	if keg_id < 0: _err("no empty beer keg in main.tscn to fill")
	if pallet_name == "": _err("no plain pallet in main.tscn to stamp")
	print("[TANKS] packaged: keg #%d filled, pallet '%s' stamped → ages %s" % [keg_id, pallet_name, str(_pkg_age())])

	# Play out the brew day a bit so the tank has some real hourly ticks.
	for h in range(11, 22):
		tm.hour = h
		tm._day_timer = (h / 24.0) * tm.REAL_SECONDS_PER_DAY
		tm._prev_hour = h
		tm.hour_changed.emit(h)
		await process_frame

	# ── 3 nights of sleep: tank +1 day each, inventory untouched ──
	var inv0 := _inv_snap()
	for night in range(1, 4):
		var before := _tank_snap()
		var day_before: int = tm.total_day_count()
		var bed_hour: int = tm.hour
		var age_b := _pkg_age()
		await _sleep_via_button()
		var after := _tank_snap()
		var age_a := _pkg_age()
		print("[TANKS]    packaged beer: keg %d→%d days (quality %.0f→%.0f)  cases %d→%d days" % [
			age_b.keg, age_a.keg, age_b.keg_quality, age_a.keg_quality, age_b.pallet, age_a.pallet])
		if age_a.keg != age_b.keg + 1 or age_a.pallet != age_b.pallet + 1:
			_err("night %d: packaged beer didn't age exactly one day" % night)
		var ok: bool = after.days_fermenting == before.days_fermenting + 1 \
			and after._total_hours_fermenting > before._total_hours_fermenting \
			and after.current_plato < before.current_plato \
			and after._total_hours_fermenting - before._total_hours_fermenting >= 30 - bed_hour \
			and tm.total_day_count() == day_before + 1 and tm.hour == 6
		print("[TANKS] night %d (bed %02d:00) → %s | FV days %d→%d  hours %d→%d  °P %.2f→%.2f  ABV %.2f  state %s  %s" % [
			night, bed_hour, _date(), before.days_fermenting, after.days_fermenting,
			before._total_hours_fermenting, after._total_hours_fermenting,
			before.current_plato, after.current_plato, after.actual_abv,
			STATE_NAMES[after.state], "ok" if ok else "WRONG"])
		if not ok:
			_err("night %d: tank/date didn't advance exactly one day" % night)
	if _tank().state != 2:
		_err("ale should be in D-Rest after 3 fermentation days, is %s" %
			STATE_NAMES[_tank().state])

	var inv1 := _inv_snap()
	var slept_diff := _inv_diff(inv0, inv1)
	print("[TANKS] inventory changes over 3 nights: %d" % slept_diff.size())
	for line in slept_diff:
		print("[TANKS]    ", line)

	# ── Save round trip ──
	# The last sleep just saved; that morning's state is the reference.
	var saved_tank := _tank_snap()
	var saved_age := _pkg_age()
	var saved_inv := inv1
	var saved_day: int = tm.total_day_count()

	# Cold launch: wipe the in-memory state a fresh process wouldn't have.
	tm.day = 1; tm.month = 1; tm.year = 1; tm.hour = 0
	var ii = root.get_node("/root/IngredientInventory")
	ii.two_row_lbs = 0.0
	ii.citra_oz = 0.0
	root.get_node("/root/EconomyManager").money = 1.0
	ss.load_game()
	gm.is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in 90:
		await process_frame

	var loaded_tank := _tank_snap()
	print("[TANKS] after load: %s | FV #%d %s" % [_date(), tank_id, str(loaded_tank)])
	if tm.total_day_count() != saved_day:
		_err("date after load %d != saved %d" % [tm.total_day_count(), saved_day])
	for k in TANK_KEYS:
		var a = saved_tank.get(k)
		var b = loaded_tank.get(k)
		var same: bool = (absf(float(a) - float(b)) < 0.001) if (a is float or b is float) else (a == b)
		if not same:
			_err("tank %s: saved %s, loaded %s" % [k, str(a), str(b)])
	var loaded_age := _pkg_age()
	print("[TANKS] packaged beer after load: %s (saved %s)" % [str(loaded_age), str(saved_age)])
	if loaded_age.keg != saved_age.keg or loaded_age.pallet != saved_age.pallet:
		_err("packaged beer age after load doesn't match the save")
	var load_diff := _inv_diff(saved_inv, _inv_snap())
	print("[TANKS] inventory differences after load: %d" % load_diff.size())
	for line in load_diff:
		print("[TANKS]    ", line)
	if not load_diff.is_empty():
		_err("inventory after load doesn't match the save")

	# One more night after loading: the restored tank must keep fermenting.
	var before_l := _tank_snap()
	await _sleep_via_button()
	var after_l := _tank_snap()
	var age_l := _pkg_age()
	print("[TANKS] packaged beer night after load: keg %d→%d  cases %d→%d" % [
		loaded_age.keg, age_l.keg, loaded_age.pallet, age_l.pallet])
	if age_l.keg != loaded_age.keg + 1 or age_l.pallet != loaded_age.pallet + 1:
		_err("packaged beer didn't age after load")
	print("[TANKS] night after load → %s | FV days %d→%d  °P %.2f→%.2f" % [
		_date(), before_l.get("days_fermenting", -1), after_l.get("days_fermenting", -1),
		before_l.get("current_plato", 0.0), after_l.get("current_plato", 0.0)])
	if after_l.get("days_fermenting", -1) != before_l.get("days_fermenting", -1) + 1 \
			or tm.total_day_count() != saved_day + 1:
		_err("loaded tank/date didn't advance one day")

	if backup != null:
		var f := FileAccess.open(slot_path, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path))

	if fail == 0:
		print("[TANKS] PASS — tanks advance one day per sleep; inventory and tanks survive save/load")
	else:
		print("[TANKS] FAIL — %d problem(s)" % fail)
	quit(1 if fail else 0)
