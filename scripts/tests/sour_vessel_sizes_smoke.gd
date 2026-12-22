# sour_vessel_sizes_smoke.gd — coolships and foeders come in brewhouse sizes
# (user 12-21). A coolship batch fills one foeder; both start at 5 BBL and are
# built bigger at the computer, up to your largest brewhouse:
#   · a batch too big for the coolship waits in line (nothing lost)
#   · a foeder too small for the batch refuses it
#   · building works with the warehouse loaded (live) or not (save cache)
#   · bigger vessels draw bigger
# Run:  Godot --headless --path . -s res://scripts/tests/sour_vessel_sizes_smoke.gd
extends SceneTree

const SCENE := "res://scenes/sour_warehouse.tscn"
const OTHER := "res://scenes/pantry.tscn"
var fail := 0
var tm
var st
var ss
var loadout
# loaded at run time: a -s script compiles before the autoloads exist
var SVS
var CoolshipScript

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> bool:
	print("[SIZES] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1
	return ok

func _set_day(total_day: int) -> void:
	var doy: int = posmod(total_day - 1, 364)
	tm.year = (total_day - 1) / 364 + 1
	tm.month = doy / 28 + 1
	tm.day = doy % 28 + 1

func _find(group: String, id: int = -1) -> Node:
	for n in get_nodes_in_group(group):
		if id < 0 or int(n.get("foeder_id")) == id:
			return n
	return null

func _go(path: String) -> void:
	if ss.has_method("snapshot_scene_data"):
		ss.snapshot_scene_data()
	change_scene_to_file(path)
	for i in 8:
		await process_frame

func _batch(bbl: float) -> Dictionary:
	return {"name": "Big Lambic", "recipe_name": "Big Lambic", "style": "Lambic", "bbl": bbl,
		"flavor_profile": {"bready": 0.3}, "og": 1.048, "abv": 5.5}

func _run() -> void:
	tm = root.get_node("/root/TimeManager")
	st = root.get_node("/root/SourTransfer")
	ss = root.get_node("/root/SaveSystem")
	loadout = root.get_node("/root/BrewhouseLoadout")
	SVS = load("res://scripts/data/sour_vessel_spec.gd")
	CoolshipScript = load("res://scripts/brewing/coolship.gd")
	_set_day(40)

	# ── fresh game: everything starts at 5 BBL ───────────────────────────────
	_check(float(SVS.coolship_state(self).capacity_bbl) == 5.0, "the coolship starts at 5 BBL")
	var fs: Array = SVS.foeder_states(self)
	_check(fs.size() == 3 and fs.all(func(f): return float(f.capacity_bbl) == 5.0), "three 5 BBL foeders")
	loadout.size_bbl = 5
	_check(SVS.block_reason(self, "coolship", 15).begins_with("Needs a 15 BBL brewhouse"), "a 15 BBL coolship needs a 15 BBL brewhouse")
	_check(SVS.fits(5.4, 5.0) and not SVS.fits(6.0, 5.0), "a vessel takes a little over its size, not more")

	# ── a 15 BBL brewhouse's batch: too big for the 5 BBL coolship ───────────
	loadout.size_bbl = 15
	st.receive_batch(_batch(13.5))
	await _go(SCENE)
	var cool = _find("coolships")
	_check(cool != null and float(cool.capacity_bbl) == 5.0, "warehouse coolship is 5 BBL")
	_check(cool.current_batch.is_empty() and st.has_pending(), "the 13.5 BBL batch waits in line instead of going in")
	_check(cool._menu_status().find("Build a bigger coolship") >= 0, "the coolship says why: %s" % cool._menu_status().split("\n")[-1])
	var w0: float = (cool.get_parent().get_node("C").shape as RectangleShape2D).size.x

	# ── build a 15 BBL coolship (warehouse loaded: rebuilt live) ─────────────
	_check(SVS.build(self, "coolship", 15) == "", "build a 15 BBL coolship")
	_check(float(cool.capacity_bbl) == 15.0, "…it's 15 BBL now")
	var w1: float = (cool.get_parent().get_node("C").shape as RectangleShape2D).size.x
	_check(w1 > w0 * 1.3, "…and bigger on the floor (%.0f → %.0f px)" % [w0, w1])
	cool._pull()
	_check(not cool.current_batch.is_empty() and not st.has_pending(), "the batch goes in now")
	_check(SVS.block_reason(self, "coolship", 30) != "", "can't rebuild a full coolship / past your brewhouse: %s" % SVS.block_reason(self, "coolship", 30))

	# ── rack it: a 5 BBL foeder refuses, a 15 BBL one takes it ───────────────
	cool.cool_start_day = tm.total_day_count() - 2
	var f1 = _find("foeders", 1)
	var f2 = _find("foeders", 2)
	cool._transfer_to(f2)
	_check(not f2.has_beer() and not cool.current_batch.is_empty(), "a 5 BBL foeder refuses a 13.5 BBL batch")
	_check(SVS.build(self, "foeder", 15) == "", "build a 15 BBL foeder")
	_check(float(f1.capacity_bbl) == 15.0 and float(f2.capacity_bbl) == 5.0, "…it rebuilt the first smallest empty one (Foeder 1)")
	var art1 = f1.get_node_or_null("SourArt")
	var art2 = f2.get_node_or_null("SourArt")
	var r1: float = (f1.get_node("Col").shape as CircleShape2D).radius
	var r2: float = (f2.get_node("Col").shape as CircleShape2D).radius
	_check(absf(r1 * 2.0 - 4.2 * SVS.PX_PER_FT) < 0.5 and absf(r2 * 2.0 - 3.0 * SVS.PX_PER_FT) < 0.5,
		"…real size on the floor: 15 BBL is 4.2 ft across, 5 BBL is 3.0 ft (%.0f vs %.0f px)" % [r1 * 2.0, r2 * 2.0])
	_check(art1 != null and art2 != null and String(art1.kind) == "foeder_15" and String(art2.kind) == "foeder_5", "…each with its own Blender art (%s, %s)" % [art1.kind if art1 else "-", art2.kind if art2 else "-"])
	_check(String(cool.get_parent().get_node("SourArt").kind) == "coolship_15", "the coolship draws as the 15 BBL pan")
	cool._transfer_to(f1)
	_check(f1.has_beer() and absf(f1.fill_bbl - 13.5) < 0.01 and cool.current_batch.is_empty(), "the batch racks into the 15 BBL foeder (%.1f BBL)" % f1.fill_bbl)
	_check(f1.fill_bbl <= f1.capacity_bbl, "…within its size")

	# ── catalog ──────────────────────────────────────────────────────────────
	var rows: Array = SVS.get_catalog(self)
	var c15: Array = rows.filter(func(r): return r.kind == "coolship" and r.size_bbl == 15)
	var c30: Array = rows.filter(func(r): return r.kind == "coolship" and r.size_bbl == 30)
	_check(c15.size() == 1 and bool(c15[0].owned), "catalog: the 15 BBL coolship shows as yours")
	_check(c30.size() == 1 and not bool(c30[0].available) and String(c30[0].lock_tooltip).find("30 BBL brewhouse") >= 0, "catalog: 30 BBL waits on a 30 BBL brewhouse")
	# the blending tank (user 12-21: "will need bigger blending tank")
	var bt = _find("sour_blend_tanks")
	_check(bt != null and float(bt.capacity_bbl) == 15.0 and absf(bt.capacity_gal() - 465.0) < 0.01, "the blending tank starts at 15 BBL (465 gal)")
	var t30: Array = rows.filter(func(r): return r.kind == "blend_tank" and r.size_bbl == 30)
	_check(t30.size() == 1 and not bool(t30[0].available) and rows.filter(func(r): return r.kind == "blend_tank" and r.size_bbl <= 15).is_empty(),
		"catalog: a 30 BBL blending tank (waits on a 30 BBL brewhouse); no 5 or 15 BBL rows")

	# ── away from the warehouse: build from the save cache ───────────────────
	await _go(OTHER)
	_check(get_nodes_in_group("foeders").is_empty(), "(warehouse unloaded)")
	_check(SVS.build(self, "foeder", 15) == "", "build another 15 BBL foeder from the brewery")
	var loadout = root.get_node("/root/BrewhouseLoadout")
	var bh0 = loadout.size_bbl
	loadout.size_bbl = 30
	_check(SVS.build(self, "blend_tank", 30) == "", "with a 30 BBL brewhouse: build a 30 BBL blending tank from the brewery")
	loadout.size_bbl = bh0
	await _go(SCENE)
	f1 = _find("foeders", 1)
	f2 = _find("foeders", 2)
	var f3 = _find("foeders", 3)
	_check(float(f1.capacity_bbl) == 15.0 and f1.has_beer(), "Foeder 1 kept its size and beer")
	_check(float(f2.capacity_bbl) == 15.0 and float(f3.capacity_bbl) == 5.0, "Foeder 2 came back 15 BBL (Foeder 3 still 5)")
	_check(float(_find("coolships").capacity_bbl) == 15.0, "the coolship kept its 15 BBL")
	bt = _find("sour_blend_tanks")
	_check(float(bt.capacity_bbl) == 30.0 and absf(bt.capacity_gal() - 930.0) < 0.01, "the blending tank came back 30 BBL (930 gal)")
	var bart = bt.get_node_or_null("SourArt")
	_check(bart != null and String(bart.kind) == "blend_tank_30", "…drawn as the 30 BBL tank (%s)" % (bart.kind if bart else "-"))
	var bcol := bt.get_node("CollisionShape2D") as CollisionShape2D
	_check(absf((bcol.shape as RectangleShape2D).size.x - 4.6 * SVS.PX_PER_FT) < 0.5, "…on a 4.6 ft footprint")
	var bsave: Dictionary = bt.get_save_data()
	_check(float(bsave.get("capacity_bbl", 0)) == 30.0 and load("res://scripts/brewing/sour_blend_tank.gd").saved_capacity({}) == 15.0, "its size saves; older saves get the 15 BBL tank")

	# old saves (before sizes): the coolship gets the old foeders' 10 BBL
	_check(CoolshipScript.saved_capacity({"cool_start_day": 0, "position_x": 1.0, "position_y": 1.0}) == 10.0 and CoolshipScript.saved_capacity({}) == 5.0, "old saves get a 10 BBL coolship, new games 5")

	print("[SIZES] %s — %d failure(s)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
