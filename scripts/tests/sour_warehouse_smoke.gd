# sour_warehouse_smoke.gd — the Sour Warehouse end to end on wild cave yeast
# (user 12-07): the real scene loads with its Blender art, a cave cavern's air is
# blown in on a cave battery (mist + motes + blower running), hot wort comes in
# on the sour transfer line → coolship steams the first night and is bubbling the
# next morning (warm nights need two; overstaying turns it to vinegar) → foeder
# walks the SourTimeline stages (waking → wild → souring → sick → funk) → two
# barrels in opposite spots (hot dry sun-wall stack vs a cool damp floor spot by
# the cave air) age for months and come out tasting different → bottling stamps
# cave note + tart + funk, and bottling while sick costs quality.
# Run:  Godot --headless --path . -s res://scripts/tests/sour_warehouse_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
var fail := 0
var tm
var al
var note := ""
var tier := 1
# Game classes that use autoloads (SkillTreeProgress), loaded at run time:
# naming them at compile time breaks the whole test in -s mode.
var SBT   # SourBlendTank
var BQC   # BeerQualityCalculator
var BC    # BottleConditioning
var PalletScript   # Pallet
var vents_off := false   # the warm-night checks run with the vents off (they'd cool it)

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[SOUR] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _set_day(total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

## One night passes: the calendar ticks, the airline's battery drains, and a
## fresh cave battery goes in whenever it runs out (like the bot does).
func _advance(nights: int) -> void:
	for i in nights:
		_set_day(tm.total_day_count() + 1)
		al._on_day_changed()
		if not al.is_active() and not vents_off:
			al.activate(note, tier)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find(method: String) -> Array:
	var out: Array = []
	var stack: Array = [current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.has_method(method):
			out.append(n)
		stack.append_array(n.get_children())
	return out

func _art_on(body: Node) -> Node:
	for ch in body.get_children():
		if ch is SourEquipmentArt:
			return ch
	if body.get_parent():
		for ch in body.get_parent().get_children():
			if ch is SourEquipmentArt:
				return ch
	return null

func _wort(bbl: float) -> Dictionary:
	return {"name": "Cave Lambic", "style": "Barrel-Aged Sour", "bbl": bbl,
		"flavor_profile": {"bready": 0.3, "honey": 0.15},
		"og": 1.056, "abv": 6.5, "ibu": 8, "srm": 6.0}

func _run() -> void:
	SBT = load("res://scripts/brewing/sour_blend_tank.gd")
	BQC = load("res://scripts/beer/beer_quality_calculator.gd")
	BC = load("res://scripts/brewing/bottle_conditioning.gd")
	PalletScript = load("res://scripts/logistics/pallet.gd")
	tm = root.get_node("/root/TimeManager")
	al = root.get_node("/root/CaveAirline")
	var cs = root.get_node("/root/CaveState")
	var ci = root.get_node("/root/CraftingInventory")
	var st = root.get_node("/root/SourTransfer")
	cs.load_save_data({"seed": 424242, "layout": cs.LAYOUT_VERSION})
	al.load_save_data({})
	var defs: Array = cs._cavern_defs()
	_check(not defs.is_empty(), "cave has Wild Yeast Caverns")
	# a cavern whose note isn't one the souring / oak makes on its own
	var own := ["tart", "barnyard", "leather", "funky_peach", "vinegar", "yogurt", "wood", "toffee", "coconut"]
	var cav: Dictionary = defs[0]
	for c in defs:
		if not own.has(String(c.note_key)):
			cav = c
			break
	cs._cavern_discovered[int(cav.id)] = true
	note = String(cav.note_key)
	tier = int(cav.tier)
	_check(note != "" and FlavorProfile.from_dict({note: 0.5}).to_dict().has(note), "cavern note '%s' is a real flavor note" % note)

	# ── a mild spring day; load the real warehouse ─────────────────────────────
	_set_day(3 * 28 + 10)
	change_scene_to_file(SCENE)
	await _frames(8)
	_check(current_scene != null and current_scene.scene_file_path == SCENE, "Sour Warehouse scene loaded")
	var coolship = _find("is_cooled")
	var foeders = _find("sour_maturity")
	var racks: Array = get_nodes_in_group("barrel_pallets")
	var manifold = current_scene.find_child("AirIntakeManifold", true, false)
	_check(coolship.size() == 1 and foeders.size() >= 2 and racks.size() >= 2 and manifold != null,
		"warehouse has a coolship, %d foeders, %d barrel racks and the air intake" % [foeders.size(), racks.size()])
	var cool = coolship[0]

	# ── art is on, placeholders hidden ─────────────────────────────────────────
	_check(SourEquipmentArt.has_art(),
		"Blender art exists for coolship, foeder and air intake")
	var cart = _art_on(cool)
	var fart = _art_on(foeders[0])
	var mart = _art_on(manifold)
	_check(cart != null and fart != null and mart != null, "coolship, foeder and manifold wear their Blender art")
	_check(current_scene.find_child("FloorTile", true, false) != null, "the sour floor tile is laid")

	# ── walk behind a foeder / a barrel stack: it draws over you, see-through ──
	var pl0 := current_scene.find_child("Player", true, false) as Node2D
	for pair in [["foeder", foeders[0]], ["barrel rack", racks[0]]]:
		var host: Node2D = pair[1]
		var wf: WalkBehindFade = host.get_node_or_null("WalkBehindFade")
		if not _check(wf != null and pl0 != null, "the %s has a walk-behind fade" % pair[0]):
			continue
		var z0 := host.z_index
		var r0: Rect2 = wf.rect_fn.call()
		pl0.global_position = Vector2(host.global_position.x, host.global_position.y - WalkBehindFade.FEET - 12.0)   # feet just behind its base
		wf._player = pl0
		wf.settle()
		var a_behind: float = wf.target.modulate.a if wf.target != host else host.self_modulate.a
		_check(wf.behind and wf.faded and host.z_index > z0 and a_behind < 0.5,
			"behind the %s: drawn over the player at %.0f%% (z %d → %d)" % [pair[0], a_behind * 100.0, z0, host.z_index])
		pl0.global_position = Vector2(host.global_position.x, r0.end.y + 60.0)
		wf.settle()
		var a_front: float = wf.target.modulate.a if wf.target != host else host.self_modulate.a
		_check(not wf.behind and not wf.faded and host.z_index == z0 and a_front > 0.99,
			"in front of the %s: solid again, player drawn over it" % pair[0])
		pl0.global_position = Vector2(host.global_position.x + r0.size.x + 120.0, r0.position.y + 10.0)
		wf.settle()
		_check(not wf.faded, "off to the side (behind its line but not overlapping): the %s stays solid" % pair[0])
	pl0.global_position = Vector2(800, 915)
	var flow: CaveAirFlow = null
	for ch in manifold.get_children():
		if ch is CaveAirFlow:
			flow = ch
	_check(flow != null, "the manifold has the cave-air flow visual")

	# ── cave air: off, then blowing on a cave battery ──────────────────────────
	if flow:
		flow._refresh()
		_check(not flow.is_blowing() and not flow._mist.emitting, "no mist while the air line is off")
	_check(mart == null or mart.current_state() == "idle", "blower art idle when off")
	ci.add("cave_battery", 200)
	_check(al.activate(note, tier), "air line blowing '%s' on a cave battery" % note)
	if flow:
		flow._refresh()
		_check(flow.is_blowing() and flow._mist.emitting and flow._motes.emitting, "cold mist + %s motes roll out of the diffuser" % note)
		_check(flow.label_text != "", "mist label reads '%s'" % flow.label_text)
	_check(mart == null or mart.current_state() == "run", "blower art spinning when on")

	# ── coolship: warm night first (two nights, then vinegar if it stays) ───────
	# With the vents OFF: the cave air would cool the room (user 12-21).
	var sea = root.get_node("/root/CaveSeasons")
	var warm_day := -1
	for d in range(1, 364):
		if cool.outside_night_f(d) > SourTimeline.COOLSHIP_WARM_F + 2.0:
			warm_day = d
			break
	var cool_day := -1
	for d in range(warm_day + 8, warm_day + 364):
		if cool.night_temp_f(d) <= SourTimeline.COOLSHIP_WARM_F - 4.0 and float(sea.note_activity(note, d)[0]) > 0.4:
			cool_day = d
			break
	_check(warm_day > 0 and cool_day > 0, "calendar has a warm night (day %d) and a cool night with '%s' awake (day %d)" % [warm_day, note, cool_day])

	_set_day(warm_day)
	al._on_day_changed()
	al.deactivate()
	vents_off = true
	st.receive_batch(_wort(2.0))
	cool._pull()
	_check(cool.visual_state() == "hot" and cool.nights_needed() == 2, "warm night (%.0f °F): the pan needs two nights" % cool.night_temp_f(warm_day))
	_advance(1)
	_check(not cool.is_cooled() and cool.visual_state() == "hot", "after one warm night it's still steaming")
	_advance(1)
	_check(cool.is_cooled() and cool.visual_state() == "bubbling", "after the second night it's bubbling")
	_advance(2)
	var vin: float = cool.coolship_vinegar()
	_check(vin > 0.0, "left 4 warm nights in the open pan → vinegar %.2f" % vin)
	var fb = null
	for f in foeders:
		if not f.has_beer():
			fb = f
			break
	cool._transfer_to(fb)
	_check(fb != null and float(fb.batch_data.get("sour_notes_prior", {}).get("vinegar", 0.0)) > 0.0 and int(fb.batch_data.get("coolship_nights", 0)) == 4,
		"the overstayed batch carries its vinegar into %s" % (fb.get_display_name() if fb else "?"))
	vents_off = false

	# ── coolship: a cool night → bubbling the next morning ─────────────────────
	_set_day(cool_day)
	al._on_day_changed()
	if not al.is_active():
		al.activate(note, tier)
	st.receive_batch(_wort(5.0))
	_check(st.has_pending(), "hot wort waiting on the sour transfer line")
	cool._pull()
	_check(not cool.current_batch.is_empty() and not st.has_pending(), "coolship pulled the wort")
	_check(cool.visual_state() == "hot" and (cart == null or cart.current_state() == "hot"), "knock-out night: the pan steams (hot)")
	_check(cool.nights_needed() == 1, "a cool night (%.0f °F) needs one night" % cool.night_temp_f(cool_day))
	_advance(1)
	_check(cool.is_cooled() and cool.visual_state() == "bubbling", "next morning the coolship is bubbling")
	_check(cart == null or cart.current_state() == "run", "coolship art shows the foam + bubbles")
	var cs_notes: Dictionary = cool.cave_notes()
	_check(float(cs_notes.get(note, 0.0)) > 0.0, "one night under the air line picked up '%s' %.2f" % [note, float(cs_notes.get(note, 0.0))])
	_check(cool.coolship_vinegar() == 0.0, "one cool night leaves no vinegar")

	# ── foeder: through the stages ─────────────────────────────────────────────
	var fd = foeders[0]
	for f in foeders:
		if not f.has_beer() and f.batch_data.is_empty():
			fd = f
			break
	cool._transfer_to(fd)
	_check(fd.has_beer() and cool.current_batch.is_empty(), "wort racked into %s" % fd.get_display_name())
	_check(int(fd.batch_data.get("coolship_nights", 0)) == 1, "the foeder remembers 1 coolship night")
	_check(String(fd.sour_stage().key) == "waking" and fd.visual_state() == "active", "day 0: '%s', foeder art active" % fd.sour_stage().name)
	_advance(5)
	_check(String(fd.sour_stage().key) == "wild", "day 5: '%s'" % fd.sour_stage().name)
	_advance(28 - 5)
	_check(String(fd.sour_stage().key) == "souring", "day 28: '%s'" % fd.sour_stage().name)
	# the sick spell lands on the calendar: a warm run after day 56, else ~day 240
	var start_day: int = fd.sour_start_day()
	var sw: Vector2i = SourTimeline.sick_window(start_day)
	_check(start_day > 0 and sw.x >= start_day + SourTimeline.SICK_EARLIEST and sw.x <= start_day + SourTimeline.SICK_LATEST and sw.y - sw.x == SourTimeline.SICK_DAYS,
		"sick spell for this batch: days %d-%d of souring" % [sw.x - start_day, sw.y - start_day])
	var sick_at: int = sw.x - start_day
	var at_ready: bool = sick_at <= SourTimeline.FOEDER_READY_DAYS
	if at_ready:
		_advance(sick_at - fd.days_souring())
		_check(String(fd.sour_stage().key) == "sick" and SourTimeline.is_sick_on(start_day, tm.total_day_count()), "day %d: '%s' (ropy)" % [fd.days_souring(), fd.sour_stage().name])
		var sick_batch: Dictionary = fd.pkg_batch()
		var sm: Dictionary = SourTimeline.package_mult(sick_batch)
		_check(float(sm.mult) < 0.7, "bottling while sick costs quality (x%.2f: %s)" % [float(sm.mult), ", ".join(sm.reasons)])
		_check(not fd.is_sour_ready(), "not ready at day %d" % fd.days_souring())
	_advance(SourTimeline.FOEDER_READY_DAYS - fd.days_souring())
	_check(fd.is_sour_ready(), "ready at %d days (%d weeks)" % [fd.days_souring(), fd.days_souring() / 7])
	var fnotes: Dictionary = fd.sour_notes()
	_check(float(fnotes.get("tart", 0.0)) > 0.35 and float(fnotes.get("barnyard", 0.0)) < 0.02,
		"foeder at %d days: tart %.2f, no barnyard yet (%.2f) — Brett is still slow" % [fd.days_souring(), float(fnotes.get("tart", 0)), float(fnotes.get("barnyard", 0))])
	_check(float(fnotes.get("vinegar", 0.0)) < 0.02, "sealed foeder: no vinegar (%.3f)" % float(fnotes.get("vinegar", 0.0)))
	_check(float(fd.cave_notes().get(note, 0.0)) > float(cs_notes.get(note, 0.0)), "foeder kept drinking in '%s' (%.2f)" % [note, float(fd.cave_notes().get(note, 0.0))])
	var fkey := String(fd.sour_stage().key)
	_check(fkey == "sick" or absf(SourTimeline.quality_mult_for_key(fkey) - 0.95) < 0.001,
		"a 6-month foeder bottles straight at x%.2f ('%s': drink it young, or age it on)" % [SourTimeline.quality_mult_for_key(fkey), fd.sour_stage().name])

	# ── barrels: same beer, opposite spots ─────────────────────────────────────
	var hot_rack = racks[0]
	var cold_rack = racks[1]
	hot_rack.global_position = Vector2(200, 920)      # SW corner: both sun walls
	hot_rack.stack_count = 4                           # top of a 4-high stack
	cold_rack.global_position = manifold.global_position + Vector2(0, 130)   # by the cave air
	cold_rack.stack_count = 1
	for r in racks:
		if r != hot_rack and r != cold_rack:
			r.global_position = Vector2(1350, 700)
	for i in 3:
		await physics_frame
	var hs: Dictionary = hot_rack.spot()
	var cs2: Dictionary = cold_rack.spot()
	print("[SOUR] hot spot  %s  → %s" % [hot_rack.describe_spot(), hot_rack.spot_feel()])
	print("[SOUR] cold spot %s  → %s" % [cold_rack.describe_spot(), cold_rack.spot_feel()])
	_check(float(hs.sun) > 0.4 and float(hs.warm_f) > 5.0 and float(hs.dryness) > 0.55, "sun-wall stack reads warm + dry (%s)" % hot_rack.spot_feel())
	_check(float(cs2.intake) > 0.5 and float(cs2.warm_f) < 0.0 and float(cs2.dryness) < 0.2, "floor by the intake reads cool + damp (%s)" % cold_rack.spot_feel())
	_check(hot_rack.fill_barrel_from(fd) and cold_rack.fill_barrel_from(fd), "filled one barrel in each spot from %s" % fd.get_display_name())
	_check(not hot_rack.pkg_ready() and hot_rack.pkg_pints() == 0.0 and hot_rack.days_to_ready() >= SourTimeline.BARREL_MIN_OAK_DAYS, "a fresh barrel can't be bottled yet (%s)" % hot_rack.pkg_display())
	_check(float(hot_rack.barrels[0].batch_data.get("sour_age_prior", 0)) >= SourTimeline.FOEDER_READY_DAYS, "the barrel carries the foeder's sour age")

	# a year in oak at least, then on until both barrels are ready
	_advance(SourTimeline.BARREL_READY_AGE)
	var waited := SourTimeline.BARREL_READY_AGE
	while not (hot_rack.barrel_ready(0) and cold_rack.barrel_ready(0)) and waited < 900:
		_advance(14)
		waited += 14
	_check(hot_rack.barrel_ready(0) and cold_rack.barrel_ready(0), "both barrels ready after %d days in oak (age %.0f / %.0f)" % [waited, hot_rack.sour_age(0), cold_rack.sour_age(0)])
	var hi := hot_rack.barrel_aging_info(0) as Dictionary
	var ci2 := cold_rack.barrel_aging_info(0) as Dictionary
	for pair in [["hot ", hot_rack, hi], ["cold", cold_rack, ci2]]:
		var inf: Dictionary = pair[2]
		var fl: Dictionary = pair[1].barrel_aging_profile(0)
		print("[SOUR] %s barrel %d d · %.1f °F · rate x%.2f · age %.0f · %s · O2 %.2f · oak %.0f%% · angels %.1f%% · %s %.2f · tart %.2f · vinegar %.2f · barnyard %.2f" % [
			pair[0], inf.days, inf.mean_temp_f, inf.sour_rate, inf.sour_age, inf.sour_stage, inf.o2,
			inf.oak_extraction * 100.0, inf.angels_share * 100.0, note, float(fl.get(note, 0.0)),
			float(fl.get("tart", 0.0)), float(fl.get("vinegar", 0.0)), float(fl.get("barnyard", 0.0))])
	var hf: Dictionary = hot_rack.barrel_aging_profile(0)
	var cf: Dictionary = cold_rack.barrel_aging_profile(0)
	_check(float(hi.mean_temp_f) > float(ci2.mean_temp_f) + 5.0, "warm spot sat %.1f °F vs %.1f °F" % [hi.mean_temp_f, ci2.mean_temp_f])
	_check(float(hi.sour_rate) > float(ci2.sour_rate) and float(hi.sour_age) > float(ci2.sour_age), "warm spot soured faster (age %.0f vs %.0f)" % [hi.sour_age, ci2.sour_age])
	_check(float(hi.oak_extraction) > float(ci2.oak_extraction), "swinging stack pulled more oak (%.0f%% vs %.0f%%)" % [hi.oak_extraction * 100.0, ci2.oak_extraction * 100.0])
	_check(float(hf.get("vinegar", 0.0)) > float(cf.get("vinegar", 0.0)) + 0.03, "dry spot let air in: more vinegar (%.2f vs %.2f)" % [float(hf.get("vinegar", 0.0)), float(cf.get("vinegar", 0.0))])
	_check(float(hi.angels_share) > float(ci2.angels_share), "dry spot lost more to the angels (%.1f%% vs %.1f%%)" % [hi.angels_share * 100.0, ci2.angels_share * 100.0])
	_check(float(cf.get(note, 0.0)) > float(hf.get(note, 0.0)), "rack by the intake breathed more '%s' (%.2f vs %.2f)" % [note, float(cf.get(note, 0.0)), float(hf.get(note, 0.0))])
	_check(hot_rack.spot_feel() != cold_rack.spot_feel(), "rack labels tell the spots apart ('%s' vs '%s')" % [hot_rack.spot_feel(), cold_rack.spot_feel()])
	_check(hot_rack.available_gal(0) < cold_rack.available_gal(0), "less beer left in the dry barrel (%.1f vs %.1f gal)" % [hot_rack.available_gal(0), cold_rack.available_gal(0)])

	# ── bottling stamps the sour's flavor ──────────────────────────────────────
	for r in [hot_rack, cold_rack]:
		var b: Dictionary = r.pkg_batch()
		var final := FlavorProfile.merged(b.get("flavor_profile", {}), [r.pkg_cave_notes(), b.get("barrel_notes", {}), b.get("sour_notes", {})])
		_check(final.has(note) and final.has("tart") and final.has("barnyard") and final.has("wood"),
			"bottled from %s: %s" % [r.describe_spot(), str(final)])
		var pm: Dictionary = SourTimeline.package_mult(b)
		_check(float(pm.mult) >= 0.9, "barrel-aged sour bottles at x%.2f ('%s', sugar %.2f %s)" % [float(pm.mult), String(b.get("sour_stage", "")), float(b.get("residual_sugar", 0)), ", ".join(pm.reasons)])
		var got: float = r.pkg_draw_pints(16.0)
		_check(got > 15.9, "drew %.1f pints for the bottler" % got)

	# ── the Blending Tank ──────────────────────────────────────────────────────
	var tanks: Array = get_nodes_in_group("sour_blend_tanks")
	_check(tanks.size() == 1, "the warehouse has one Blending Tank")
	var bt = tanks[0] if not tanks.is_empty() else null
	if bt:
		_check(_art_on(bt) != null, "the Blending Tank wears its Blender art")
		# the math on its own: faults dilute, sugar averages, the youngest sets the age
		var young := {"flavor": {"tart": 0.3, "yogurt": 0.2}, "gal": 100.0, "age": 380.0, "stage": "young", "sugar": 0.3}
		var old := {"flavor": {"tart": 0.6, "barnyard": 0.4, "leather": 0.2, "vinegar": 0.3}, "gal": 100.0, "age": 800.0, "stage": "old", "sugar": 0.02}
		var m: Dictionary = SBT.mix([young, old])
		_check(absf(float(m.flavor.vinegar) - 0.15) < 0.001 and absf(float(m.sugar) - 0.16) < 0.001 and int(m.age) == 380,
			"50/50 young+old: vinegar halves (%.2f), sugar %.2f, age %d" % [float(m.flavor.vinegar), float(m.sugar), int(m.age)])
		_check(bool(m.young_old) and float(m.bonus) >= SBT.BONUS_YOUNG_OLD and String(m.carbonation) == "lively",
			"young+old together: bonus +%.2f, %s in the bottle" % [float(m.bonus), String(m.carbonation)])
		_check(SBT.mix_mult(m) > SourTimeline.quality_mult_for_key("old") * SourTimeline.carbonation(0.02)[1],
			"the blend beats the old barrel alone (x%.2f vs x%.2f)" % [SBT.mix_mult(m), SourTimeline.quality_mult_for_key("old") * float(SourTimeline.carbonation(0.02)[1])])
		var sick := young.duplicate(); sick["stage"] = "sick"
		_check(String(SBT.mix([sick, old]).stage) == "sick", "one sick beer makes the whole blend sick")
		# the real path: bench trial from a foeder + a barrel, pump in, marry, bottle
		var srcs: Array = bt.sources()
		var s_f = null
		var s_b = null
		for sx in srcs:
			if sx.node == fd: s_f = sx
			if sx.node == cold_rack and int(sx.idx) == 0: s_b = sx
		_check(s_f != null and s_b != null, "bench trial sees %d beers (incl. %s and the cold barrel)" % [srcs.size(), fd.get_display_name()])
		if s_f and s_b:
			var f0: float = fd.fill_bbl * 31.0
			var b0: float = cold_rack.available_gal(0)
			var take_f: float = floorf(minf(20.0, f0 - 1.0))
			var take_b: float = floorf(minf(20.0, b0 - 1.0))
			var picks := [{"src": s_f, "gal": take_f}, {"src": s_b, "gal": take_b}]
			var t0: int = tm.total_day_count()
			var trial: Dictionary = bt.bench_trial(picks)
			_check(not trial.is_empty() and absf(float(trial.gal) - take_f - take_b) < 0.01 and bt.trials == 1,
				"tasted a %.0f + %.0f gal blend: %s" % [take_f, take_b, bt.describe_mix(trial).replace("\n", " | ")])
			_check(fd.fill_bbl * 31.0 < f0 and cold_rack.available_gal(0) < b0, "tasting cost a pint of each")
			var f1: float = fd.fill_bbl * 31.0
			var b1: float = cold_rack.available_gal(0)
			_check(bt.pump_in(picks) == "", "pumped the blend into the tank")
			_check(absf(bt.fill_gal() - take_f - take_b) < 0.2 and absf(f1 - fd.fill_bbl * 31.0 - take_f) < 0.2 and absf(b1 - cold_rack.available_gal(0) - take_b) < 0.2,
				"%.1f gal in the tank, and the foeder + barrel dropped by what went in" % bt.fill_gal())
			_check(bt.pump_in([{"src": s_f, "gal": bt.capacity_gal()}]) != "", "won't overfill the tank")
			_check(not bt.is_settled() and bt.visual_state() == "active" and bt.pkg_ready(), "settling: agitator turning (%s)" % bt.pkg_display())
			var rough: Dictionary = bt.pkg_batch()
			_check(absf(float(rough.blend_score_mult) - SBT.UNSETTLED_MULT) < 0.001 and is_equal_approx(float(rough.blend_bonus), float(bt.blend().bonus)), "bottled right away it's a touch cloudy (x%.2f)" % float(rough.blend_score_mult))
			_advance(SBT.SETTLE_DAYS)
			_check(bt.is_settled() and bt.visual_state() == "still", "settled after %d days" % bt.days_in_tank())
			var bb: Dictionary = bt.pkg_batch()
			var bm: Dictionary = SourTimeline.package_mult(bb)
			_check(bool(bb.get("blended", false)) and (bb.blend_parts as Array).size() == 2 and not bb.has("sour_notes") and bt.pkg_cave_notes().is_empty(),
				"'%s' bottles as a blend of 2 (x%.2f %s)" % [String(bb.name), float(bm.mult), ", ".join(bm.reasons)])
			var fp: Dictionary = bb.flavor_profile
			_check(fp.has("tart") and fp.has(note), "the blend tastes of tart + the cave's '%s'" % note)
			var save_bt: Dictionary = bt.get_save_data()
			_check(root.get_node("/root/SaveSystem")._gather_sour_data().has("sour_blend_tank"), "the save gathers the Blending Tank")
			var pints: float = bt.pkg_pints()
			_check(absf(bt.pkg_draw_pints(64.0) - 64.0) < 0.01 and absf(bt.pkg_pints() - (pints - 64.0)) < 0.01, "the bottler drew 64 pints from the tank")
			bt.load_save_data(save_bt)
			_check(absf(bt.pkg_pints() - pints) < 0.01 and bt.is_settled(), "the tank's blend survives save + load")
			print("[SOUR] blend took %d day(s) of the calendar for trial + pump" % (tm.total_day_count() - t0 - SBT.SETTLE_DAYS))
			# the panel opens with a spider chart per beer on shared note spokes
			bt.open_blend_panel()
			await _frames(2)
			var bp := current_scene.find_child("BlendPanel", true, false)
			var charts: Array = bp.find_children("*", "NoteSpiderChart", true, false) if bp else []
			var ax: Array = charts[0].axes if not charts.is_empty() else []
			var same := charts.size() >= 2 and charts.all(func(c): return c.axes == ax)
			_check(bp != null and charts.size() == bt.sources().size() + 2 and same and ax.size() >= 3,
				"bench trial: %d spider charts lined up on the same %d note spokes (%s)" % [charts.size(), ax.size(), ", ".join(ax)])
			if bp:
				# the blend chart follows the sliders, scored 0-10
				var big: NoteSpiderChart = null
				for c in charts:
					if c.custom_minimum_size.x > 250.0:
						big = c
				var sls: Array = bp.find_children("*", "HSlider", true, false)
				var t_before := float(big.score_values.get("tart", 0.0)) if big else -1.0
				if sls.size() >= 2:
					sls[0].value = 30.0
					sls[1].value = 10.0
				var t_after := float(big.score_values.get("tart", 0.0)) if big else -1.0
				_check(big != null and absf(t_after - t_before) > 0.0001,
					"setting shares moves the blend chart right away (tart %.1f → %.1f, no tasting needed)" % [NoteSpiderChart.score(t_before), NoteSpiderChart.score(t_after)])
				bp.queue_free()
			# the user's example: 75 % low-tart + 25 % high-tart lands between, nearer the low one
			var lowt := {"flavor": {"tart": 0.2}, "gal": 75.0, "age": 400.0, "stage": "young", "sugar": 0.2}
			var hight := {"flavor": {"tart": 0.8}, "gal": 25.0, "age": 400.0, "stage": "young", "sugar": 0.2}
			var t75: float = NoteSpiderChart.score(float(SBT.mix([lowt, hight]).flavor.tart))
			lowt["gal"] = 50.0; hight["gal"] = 50.0
			var t50: float = NoteSpiderChart.score(float(SBT.mix([lowt, hight]).flavor.tart))
			lowt["gal"] = 25.0; hight["gal"] = 75.0
			var t25: float = NoteSpiderChart.score(float(SBT.mix([lowt, hight]).flavor.tart))
			_check(absf(t75 - 3.5) < 0.01 and absf(t50 - 5.0) < 0.01 and absf(t25 - 6.5) < 0.01,
				"tart 2.0 + tart 8.0: 75/25 → %.1f, 50/50 → %.1f, 25/75 → %.1f" % [t75, t50, t25])

			# ── bottle conditioning: the blend is bottled still and referments ──────
			var bottler = current_scene.find_child("Bottling", true, false)
			var cases: Node2D = PalletScript.new()
			cases.name = "TestGueuzeCases"
			current_scene.add_child(cases)
			cases.sync_to_physics = false     # placed like the bottler / forklift place them
			cases.global_position = Vector2(1100, 760)
			cases.cargo_var = "bottle750_cases_full"
			cases.cargo_qty = 40
			bottler._run.bbt = bt
			var day_b: int = tm.total_day_count()
			bottler._stamp_beer_data(cases)
			var cd: Dictionary = cases.get_meta("packaged_beer_data", {})
			var sugar_b := float(cd.get("conditioning", {}).get("sugar", -1.0))
			_check(cd.has("conditioning") and not bool(cd.get("conditioned", true)) and cases.is_conditioning() and sugar_b > 0.0,
				"bottled still: '%s' starts conditioning (sugar %.2f → %s)" % [String(cd.get("recipe_name", "")), sugar_b, SourTimeline.carbonation(sugar_b)[0]])
			_check(cd.get("target_style", "") == "Barrel-Aged Sour" and float(cd.get("total_score", 0.0)) > 80.0 and float(cd.get("finish_max", 0.0)) > 0.0,
				"the blend scores as a Barrel-Aged Sour: %.1f, %.1f of it from the barrels" % [float(cd.get("total_score", 0.0)), float(cd.get("finish_max", 0.0))])
			cases._refresh_label()
			var lbl := cases.get_node_or_null("PalletLabel") as Label
			_check(lbl != null and lbl.text.contains("Conditioning") and lbl.text.length() < 60, "the pallet label tracks it: %s" % (lbl.text.replace("
", " | ") if lbl else "?"))
			var hatch_rect: Rect2 = current_scene._hatch_rect
			_check(hatch_rect.size.x > 0.0 and current_scene.find_child("SealedBottlesHatch", true, false) != null, "the Sealed Bottles hatch is by the door")
			cases.global_position = hatch_rect.get_center()
			_check(current_scene.tend_hatch() == 0 and is_instance_valid(cases) and not cases.is_queued_for_deletion(), "the hatch refuses bottles still conditioning")
			var gath: Dictionary = root.get_node("/root/SaveSystem")._gather_sour_data()
			var saved_case := false
			for d in gath.get("sour_case_pallets", []):
				if String(d.get("name", "")) == "TestGueuzeCases" and d.get("packaged_beer_data", {}).has("conditioning"):
					saved_case = true
			_check(saved_case, "conditioning cases are saved with the warehouse")
			var est_c := int(BC.state(cd, tm.total_day_count()).days_left)
			var waited_c := 0
			while cases.is_conditioning() and waited_c < 500:
				_advance(7)
				waited_c += 7
			var st_c: Dictionary = BC.state(cd, tm.total_day_count())
			# within 14 days of the "~" label: the wait goes in 7-day steps, and the
			# room follows the (random) weather the estimate can't know ahead
			_check(not cases.is_conditioning() and waited_c >= 120 and waited_c <= 320 and absf(float(waited_c - est_c)) <= 14.0,
				"conditioned after %d days at %.0f °F (room) — the label said ~%d" % [tm.total_day_count() - day_b, float(st_c.room_f), est_c])
			var base_c := float(cd.get("total_score", 0.0))
			var barn0 := float(cd.get("flavor_profile", {}).get("barnyard", 0.0))
			var ss2 = root.get_node("/root/SaveSystem")
			var before_n: int = (ss2._pending_scene_data.get("pallets", []) as Array).size()
			_check(current_scene.tend_hatch() == 1, "the hatch takes the conditioned pallet")
			var shipped: Dictionary = {}
			for d in ss2._pending_scene_data.get("pallets", []):
				if String(d.get("name", "")).begins_with("SourBottles_"):
					shipped = d
			var sd2: Dictionary = shipped.get("packaged_beer_data", {})
			_check((ss2._pending_scene_data.get("pallets", []) as Array).size() == before_n + 1 and bool(sd2.get("conditioned", false)) and int(shipped.get("cargo_qty", 0)) == 40,
				"…and it's waiting in the brewery: %d cases, %s, score %.1f → %.1f (%s)" % [int(shipped.get("cargo_qty", 0)), String(sd2.get("bottle_fizz", "")), base_c, float(sd2.get("total_score", 0)), String(sd2.get("grade", ""))])
			_check(float(sd2.get("flavor_profile", {}).get("barnyard", 0.0)) > barn0, "Brett kept working in the bottle (barnyard %.2f → %.2f)" % [barn0, float(sd2.get("flavor_profile", {}).get("barnyard", 0.0))])
			# too much sugar → gushers; none → flat
			var gush := {"total_score": 80.0, "flavor_profile": {"tart": 0.5}, "conditioning": {"start_day": 1, "sugar": 0.9, "base_score": 80.0}}
			BC.finish(gush, 50)
			var flat := {"total_score": 80.0, "flavor_profile": {"tart": 0.5}, "conditioning": {"start_day": 1, "sugar": 0.01, "base_score": 80.0}}
			BC.finish(flat, 50)
			_check(int(gush.cases_lost_gushing) == 4 and absf(float(gush.total_score) - 73.6) < 0.01 and String(flat.bottle_fizz) == "flat" and absf(float(flat.total_score) - 72.0) < 0.01,
				"too much sugar: %d of 50 cases blew, the rest score %.1f · no sugar: %s, %.1f" % [int(gush.cases_lost_gushing), float(gush.total_score), String(flat.bottle_fizz), float(flat.total_score)])

	# ── past the peak: Old slips, but never more than one grade ────────────────
	_check(SourTimeline.stage_key(5000.0) == "old", "no 'past it' stage: a very old sour is still 'Old'")
	_check(absf(SourTimeline.old_mult(728.0) - 1.0) < 0.001 and absf(SourTimeline.old_mult(5000.0) - (1.0 - SourTimeline.OLD_SLIP)) < 0.001,
		"Old slips slowly: x%.2f at 2 years → x%.2f at its worst" % [SourTimeline.old_mult(728.0), SourTimeline.old_mult(5000.0)])
	for base in [91.0, 84.0, 70.5, 55.0]:
		var pm_old: Dictionary = SourTimeline.package_mult({"sour_age": 5000.0, "sour_stage": "old", "blend_score_mult": 0.5})
		var got_s := SourTimeline.packaged_score(base, pm_old)
		var peak_s := minf(100.0, base * 0.5)
		var peak_g: String = BQC._grade_from_score(peak_s)
		_check(got_s <= peak_s and got_s >= SourTimeline.one_grade_floor(peak_s),
			"peak %.1f (%s) → old %.1f (%s): at most one grade down" % [peak_s, peak_g, got_s, BQC._grade_from_score(got_s)])
		var pm2: Dictionary = SourTimeline.package_mult({"sour_age": 5000.0, "sour_stage": "old"})
		var g2 := SourTimeline.packaged_score(base, pm2)
		var drop := ["Poor", "Below Standard", "Acceptable", "Good", "Very Good", "Excellent", "World Class"]
		_check(drop.find(BQC._grade_from_score(base)) - drop.find(BQC._grade_from_score(g2)) <= 1,
			"%.1f %s at peak → %.1f %s when old" % [base, BQC._grade_from_score(base), g2, BQC._grade_from_score(g2)])

	# ── sour stays in sour ─────────────────────────────────────────────────────
	_check(hot_rack.is_sour_oak() and bool(hot_rack.barrels[0].get("sour_oak", false)), "a barrel that held sour is sour oak for good")
	hot_rack.drain_barrel_gal(999.0, 0)
	_check(not hot_rack.barrel_has_beer(0) and bool(hot_rack.barrels[0].get("sour_oak", false)), "draining it doesn't make it clean again")
	var world := current_scene.get_node("World")
	var gate := world.get_node_or_null("SourForkliftGate")
	_check(gate != null, "a forklift-only gate sits across the warehouse door")
	var fl: CharacterBody2D = null
	for n in world.get_children():
		if n is CharacterBody2D and n.has_method("interact_fork"):
			fl = n
	if _check(fl != null and (fl.collision_mask & 512) != 0, "the warehouse forklift hits the gate"):
		var door: Node2D = world.get_node("DoorToOutside")
		var who = current_scene.find_child("Player", true, false)
		if who:
			who.global_position = Vector2(300, 700)   # out of the forklift's way
		fl.global_position = door.global_position + Vector2(0, -300)
		fl.rotation = PI
		for i in 3:
			await physics_frame
		var y0 := fl.global_position.y
		var hit := fl.move_and_collide(Vector2(0, 420))
		_check(hit != null and hit.get_collider() == gate and fl.global_position.y > y0 + 20.0 and fl.global_position.y < door.global_position.y - 10.0,
			"driving the forklift out the door: the gate stops it (%s, from y %.0f to %.0f, door %.0f)" % [hit.get_collider().name if hit else "nothing", y0, fl.global_position.y, door.global_position.y])
		_check(current_scene.scene_file_path == SCENE, "…and nobody left the warehouse")
	var pl = current_scene.find_child("Player", true, false)
	_check(pl == null or (int(pl.collision_mask) & 512) == 0, "the player on foot still walks out the door")

	# ── save / load keeps the clocks ───────────────────────────────────────────
	var age0: float = hot_rack.sour_age(0)
	var sd: Dictionary = hot_rack.get_save_data()
	var fage: float = fd.sour_age()
	var fsd: Dictionary = fd.get_save_data()
	hot_rack.load_save_data(sd)
	fd.load_save_data(fsd)
	_check(absf(hot_rack.sour_age(0) - age0) < 0.01 and absf(fd.sour_age() - fage) < 0.01, "sour ages survive save + load")

	print("[SOUR] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
