# cave_seasons_smoke.gd — the cave's seasons (user 12-01): wild yeast strains
# wake + sleep on the 13-month calendar (+ weather), peak-week air gives a
# stronger note and a rare bonus note, settle plates (develop 2-3 days, plain vs
# Lin's copper agar, dry-out), spring floods channels + softens mud seams, winter
# freezes the waterfall into an ice climb to a sealed grotto. Save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_seasons_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SEASONS] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _set_day(tm, total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _run() -> void:
	var cs = root.get_node("/root/CaveState")
	var sea = root.get_node("/root/CaveSeasons")
	var al = root.get_node("/root/CaveAirline")
	var ci = root.get_node("/root/CraftingInventory")
	var tm = root.get_node("/root/TimeManager")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	sea.reset()
	var defs: Array = cs._cavern_defs()

	# ── strains ─────────────────────────────────────────────────────────────
	var all_ok := true
	var tastes := {}
	for c in defs:
		var s: Dictionary = sea.strain(int(c.id))
		if s.is_empty() or int(s.window) < 7 or int(s.window) > 21:
			all_ok = false
		tastes[String(s.get("taste", ""))] = true
	_check(all_ok and tastes.size() >= 3, "every cavern's strain has a peak + a 1-3 week window (tastes: %s)" % str(tastes.keys()))
	var steady := -1
	var rainy := -1
	for c in defs:
		var t := String(sea.strain(int(c.id)).taste)
		if t == "steady" and steady < 0:
			steady = int(c.id)
		if t == "rain" and rainy < 0:
			rainy = int(c.id)
	var sp: Dictionary = sea.strain(steady)
	var peak_a: float = sea.activity(steady, int(sp.peak_day))
	var off_a: float = sea.activity(steady, int(sp.peak_day) + 182)
	_check(peak_a >= 0.85 and off_a < 0.2, "a strain peaks in its weeks (%.2f) and sleeps half a year away (%.2f)" % [peak_a, off_a])
	_check(sea.activity_word(peak_a) == "PEAK" and sea.activity_word(off_a) == "Dormant", "the walls read PEAK / Dormant")
	# a damp-lover is livelier on rainy days than dry ones, same time of year
	var rp: Dictionary = sea.strain(rainy)
	# activity ÷ its calendar curve = the weather's push, averaged over rainy vs hot days
	var wet_sum := 0.0
	var wet_n := 0
	var dry_sum := 0.0
	var dry_n := 0
	for dd in range(-60, 60):
		var day: int = int(rp.peak_day) + dd
		var x: float = float(mini(absi(dd), 364 - absi(dd))) / float(rp.window)
		var curve: float = 0.08 + 0.92 * exp(-x * x)
		var push: float = sea.activity(rainy, day) / curve
		var w: int = sea.weather_on(day)
		if w == 0:
			wet_sum += push; wet_n += 1
		elif w == 2 or w == 3:
			dry_sum += push; dry_n += 1
	var wet_a: float = wet_sum / maxf(1.0, float(wet_n))
	var dry_a: float = dry_sum / maxf(1.0, float(dry_n))
	_check(wet_n > 0 and dry_n > 0 and wet_a > dry_a * 1.3, "a damp-loving strain wakes after rain and sulks in heat (x%.2f on %d rainy days vs x%.2f on %d hot days)" % [wet_a, wet_n, dry_a, dry_n])
	_check(String(sea.strain(rainy).taste) == "rain" and sea.month_of(int(rp.peak_day)) >= 6 and sea.month_of(int(rp.peak_day)) <= 9,
			"damp-lovers peak in summer humidity (%s)" % TimeManager.MONTH_NAMES[sea.month_of(int(rp.peak_day)) - 1])

	# ── the beer: peak air = stronger note + a bonus note ───────────────────
	cs._cavern_discovered[steady] = true
	var note := String(defs[steady].note_key)
	al._log = [{"note_key": note, "tier": 1, "day_started": int(sp.peak_day) - 5, "day_ended": int(sp.peak_day) + 5}]
	var at_peak: Dictionary = al.weighted_exposure_between(int(sp.peak_day) - 5, int(sp.peak_day) + 5)
	var dorm0: int = int(sp.peak_day) + 177
	al._log = [{"note_key": note, "tier": 1, "day_started": dorm0, "day_ended": dorm0 + 10}]
	var dormant: Dictionary = al.weighted_exposure_between(dorm0, dorm0 + 10)
	_check(float(at_peak[note].weighted) > 3.0 * float(dormant[note].weighted),
			"10 days of peak air count for far more than 10 dormant days (%.1f vs %.1f)" % [at_peak[note].weighted, dormant[note].weighted])
	_check(float(at_peak[note].peak) > 0.0 and String(at_peak[note].bonus) != "" and float(dormant[note].peak) == 0.0,
			"peak days carry the strain's bonus note ('%s'); dormant days don't" % String(at_peak[note].bonus))
	_set_day(tm, int(sp.peak_day) + 5)
	al._log = [{"note_key": note, "tier": 1, "day_started": int(sp.peak_day) - 5, "day_ended": -1}]
	var beer: Dictionary = al.compute_notes({}, int(sp.peak_day) - 5, 1.0)
	_check(beer.has(note) and beer.has(String(at_peak[note].bonus)), "a sour on peak air gets the note + the bonus: %s" % str(beer))
	al._log = []

	# ── settle plates ───────────────────────────────────────────────────────
	var outs: Array = CraftingRecipeDatabase.recipes_for_station("glass").map(func(r): return String(r.output))
	_check(outs.has("agar_plate") and outs.has("lcsm_plate"), "plates are made at the glass station")
	ci.remove("agar_plate", ci.get_count("agar_plate"))
	_check(sea.set_plate(steady, "agar_plate", 30) != "", "no plate in your pack, no sample")
	ci.add("agar_plate", 4)
	ci.add("lcsm_plate", 2)
	var summer_day: int = 7 * 28 + 10    # Sol
	var winter_day: int = 1 * 28 + 10    # February
	_set_day(tm, summer_day)
	_check(sea.set_plate(steady, "agar_plate", 30) == "", "set a plain plate out for 30 min (summer)")
	var p_summer: Dictionary = sea.plates[-1]
	_check(int(p_summer.ready_day) == summer_day + 3 and not sea.plate_ready(p_summer), "it develops for 3 days before you can read it")
	sea.set_plate(steady, "agar_plate", 120)
	var p_dry: Dictionary = sea.plates[-1]
	_check(int(p_dry.yeast) + int(p_dry.bacteria) < int(p_summer.yeast) + int(p_summer.bacteria) and sea.plate_reading(p_dry).text.contains("dried"),
			"left out 2 hours the agar dries and reads LOW (%d vs %d)" % [int(p_dry.yeast) + int(p_dry.bacteria), int(p_summer.yeast) + int(p_summer.bacteria)])
	sea.set_plate(steady, "lcsm_plate", 30)
	var p_clean: Dictionary = sea.plates[-1]
	var rc: Dictionary = sea.plate_reading(p_clean)
	_check(int(p_clean.ready_day) == summer_day + 2 and int(rc.bacteria) == 0 and int(rc.mold) == 0 and String(rc.text).contains("wild-yeast"),
			"Lin's copper agar: 2 days, only wild yeast shows (%s)" % rc.text)
	_set_day(tm, winter_day)
	sea.set_plate(steady, "agar_plate", 30)
	var p_winter: Dictionary = sea.plates[-1]
	var cs_frac: float = float(p_summer.bacteria + p_summer.mold) / maxf(1.0, float(p_summer.yeast + p_summer.bacteria + p_summer.mold))
	var cw_frac: float = float(p_winter.bacteria + p_winter.mold) / maxf(1.0, float(p_winter.yeast + p_winter.bacteria + p_winter.mold))
	_check(cs_frac > cw_frac, "summer air is far dirtier than winter air on a plate (%.0f%% vs %.0f%% junk)" % [cs_frac * 100, cw_frac * 100])
	_set_day(tm, summer_day + 3)
	_check(sea.plate_ready(p_summer), "three days on, the summer plate is ready")
	sea.mark_read(int(p_summer.id))
	_check(bool(sea.plates[0].read), "…read and logged")
	sea.note_seen(steady)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(sea.get_save_data()))
	sea.reset()
	sea.load_save_data(saved)
	_check(sea.plates.size() == 4 and sea.sightings.has(steady), "plates + sightings survive save/load")

	# ── trend: fresh plates every few days show it waking up / settling ──
	sea.plates = []
	ci.add("lcsm_plate", 20)
	var pk: int = int(sp.peak_day) + 364
	for dd in [-21, -14, -7]:
		_set_day(tm, pk + dd)
		sea.set_plate(steady, "lcsm_plate", 30)
		sea.mark_read(int(sea.plates[-1].id))
	var t_up: Dictionary = sea.trend(steady)
	_check(t_up.points.size() == 3 and String(t_up.arrow) == "up", "plates set every week before the peak read RISING (%s)" % str(t_up.points.map(func(p): return int(p.value))))
	for dd in [14, 21]:
		_set_day(tm, pk + dd)
		sea.set_plate(steady, "lcsm_plate", 30)
		sea.mark_read(int(sea.plates[-1].id))
	_check(String(sea.trend(steady).arrow) == "down", "…and FALLING after it")
	_check(is_equal_approx(sea.normalized_count({"minutes": 15, "yeast": 5}), 10.0) and is_equal_approx(sea.normalized_count({"minutes": 120, "yeast": 4}), 4.0),
			"counts are scaled to 30 min (a dried plate still reads low)")

	# ── spring: floods + mud seams ─────────────────────────────────────────
	_check(not cs._channels.is_empty() and not cs._mud_seams.is_empty(), "the cave has natural channels (%d squares) + mud seams (%d)" % [cs._channels.size(), cs._mud_seams.size()])
	var wet_day := -1
	var dry_spring := -1
	for d in range(3 * 28 + 8, 6 * 28):
		if wet_day < 0 and sea.is_wet(d):
			wet_day = d
		if dry_spring < 0 and not sea.is_wet(d):
			dry_spring = d
	_check(wet_day > 0, "a rainy spell in spring makes it wet")
	var ch: Vector3i = cs._channels.keys()[0]
	var seam: Vector3i = cs._mud_seams.keys()[0]
	_set_day(tm, wet_day)
	_check(cs.is_flooded(ch.x, ch.y, ch.z), "…the channel floods")
	_check(int(cs.get_cell(seam.x, seam.y, seam.z).get("hardness", 3)) == cs.RockHardness.SOFT, "…and the mud seam into a cavern goes soft")
	_set_day(tm, 8 * 28 + 5)   # summer
	_check(not cs.is_flooded(ch.x, ch.y, ch.z) and cs.is_hollow(ch.x, ch.y, ch.z), "in summer the channel is a dry passage")
	_check(int(cs.get_cell(seam.x, seam.y, seam.z).get("hardness", 0)) == cs.RockHardness.UNBREAKABLE, "…and the mud seam is hard rock again")

	# ── winter: the waterfall + ice grotto ────────────────────────────────
	var top: Vector3i = cs.waterfall_top
	var foot: Vector3i = cs.waterfall_bottom
	_check(cs.grotto_id >= 0 and top != cs.NO_CELL and foot == top + Vector3i(0, 1, 0), "there's a waterfall down to an ice grotto (%s)" % cs.floor_name(foot.y))
	var g: Dictionary = defs[cs.grotto_id] if cs.grotto_id < defs.size() else cs._cavern_defs()[cs.grotto_id]
	_check(bool(g.get("grotto", false)) and String(sea.strain(cs.grotto_id).taste) == "cold" and sea.month_of(int(sea.strain(cs.grotto_id).peak_day)) <= 3,
			"its strain is a winter one")
	var sealed := true
	for b in g["boundary"]:
		if b == foot:
			continue
		if int(cs.get_cell(b.x, b.y, b.z).get("hardness", 0)) != cs.RockHardness.UNBREAKABLE:
			sealed = false
	for o in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0)]:
		var n: Vector3i = foot + o
		if (g["cells"] as Array).has(n):
			continue
		if int(cs.get_cell(n.x, n.y, n.z).get("hardness", 0)) != cs.RockHardness.UNBREAKABLE:
			sealed = false
	_check(sealed and cs.is_hollow(top.x, top.y, top.z) and cs.is_hollow(foot.x, foot.y, foot.z), "the grotto is sealed — the waterfall is the only way in")
	_set_day(tm, 8 * 28 + 5)
	_check(cs.waterfall_blocks(top, foot) and not cs.waterfall_blocks(foot, top), "out of winter you can't climb down the falling water (but can always climb out)")
	_set_day(tm, 1 * 28 + 2)
	_check(not cs.waterfall_blocks(top, foot), "in winter it's frozen — an ice climb down")

	sea.reset()
	print("[SEASONS] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
