# cave_cellar_smoke.gd — barrel aging in the cave (CaveCellarState).
# Checks: near an opening swings hard, deep sealed rock is steady; a draft door
# shuts the weather out; a chimney opens a draft; damp vs dry; racking a barrel
# (barrel + char + jars); aging: oak, proof drift, angel's share, mold + wiping;
# emptying into "Barrel-aged …" jars that pay more; a chimney cap near a trail
# gets noticed (suspicion); save/load.
# Run:  Godot --headless --path . -s res://scripts/tests/cave_cellar_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[CELLAR] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _run() -> void:
	var cc = root.get_node("/root/CaveCellarState")
	var cs = root.get_node("/root/CaveState")
	var ms = root.get_node("/root/MoonshineState")
	var ci = root.get_node("/root/CraftingInventory")
	var tm = root.get_node("/root/TimeManager")
	cc.reset()
	ms.reset()

	var at_door := Vector3i(cs.ENTRANCE_COL_LO + 1, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_LO + 2)   # in the entrance pocket
	var cellar: Vector3i = cs.cellar_room_center()                # the far cellar room on Floor 1, sealed in rock
	_check(cs.is_hollow(at_door.x, at_door.y, at_door.z) and cs.is_hollow(cellar.x, cellar.y, cellar.z), "test cells are open cave")
	var ex_door: float = cc.swing_exposure(at_door)
	var ex_cellar: float = cc.swing_exposure(cellar)
	_check(ex_door > 0.4 and ex_cellar < 0.1, "by the entrance it swings (%.2f); deep sealed rock is steady (%.2f)" % [ex_door, ex_cellar])
	_check(cc.conditions(cellar).word == "very steady", "the cellar reads 'very steady'")
	_check(cc.humidity(cellar) == "damp", "the deep cellar is damp")

	# draft door
	ci.add("oak_wood", 20)
	_check(cc.build_door("entrance") == "" and not cc.is_open("entrance"), "hung a draft door on the entrance (shut)")
	_check(cc.swing_exposure(at_door) < ex_door * 0.5, "door shut: the weather stays out (%.2f)" % cc.swing_exposure(at_door))
	cc.set_door("entrance", false)

	# chimney → draft
	var chim := Vector3i(cs.ENTRANCE_COL_LO + 2, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_LO + 1)
	ci.remove("pipe", ci.get_count("pipe"))
	_check(cc.build_chimney(chim).find("pipe") >= 0, "a chimney needs pipe to reach the surface")
	ci.add("pipe", 40)
	var pipe0: int = ci.get_count("pipe")
	_check(cc.build_chimney(chim) == "" and ci.get_count("pipe") == pipe0 - cc.chimney_cost(chim), "chimney bored to the surface (%d ft)" % cc.chimney_cost(chim))
	_check(cc.in_draft(Vector3i(cs.ENTRANCE_COL_LO + 1, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_LO + 1)), "air now flows between the entrance and the chimney")

	# rack barrels
	ms.add_jars("bourbon", 3, 40)
	_check(cc.fill_barrel(at_door, "bourbon", 3).find("cask") >= 0 or cc.fill_barrel(at_door, "bourbon", 3).find("charred") >= 0, "need a cask + charred wood")
	ci.add("cask_5", 2)
	ci.add("charred_wood", 6)
	_check(cc.fill_barrel(at_door, "bourbon", 3) == "" and cc.fill_barrel(cellar, "bourbon", 3) == "", "racked a barrel by the entrance and one in the cellar")
	_check(ms.jars_of("bourbon", 3) == 0 and ci.get_count("cask_5") == 0, "each 5-gal cask took %d quarts" % CaveAging.capacity_quarts(5))
	_check(cc.fill_barrel(cellar, "vodka", 3).find("doesn't go") >= 0, "vodka doesn't go in a barrel")
	# (user 11-27) blends of stars, part-filled barrels, every fruit spirit, the angels
	_check(CaveAging.ageable("rum") and CaveAging.ageable("slivovitz") and CaveAging.ageable("agave_spirit") and not CaveAging.ageable("gin") and not CaveAging.ageable("aged_bourbon"),
			"rum, plum brandy, agave age; gin + already-aged don't")
	ms.add_jars("applejack", 4, 6)
	ms.add_jars("applejack", 2, 6)
	var plan: Dictionary = cc.fill_plan("applejack")
	_check(int(plan.n) == 12 and int(plan.star) == 3, "12 applejack jars (6×4★ + 6×2★) blend to a 3★ barrel")
	ms.add_jars("rum", 3, 3)
	var spare := Vector3i(cellar.x, cellar.y, cellar.z)
	ci.add("cask_5", 2)
	ci.add("charred_wood", 4)
	_check(cc.fill_barrel(spare, "rum").find("at least") >= 0, "3 jars isn't enough for a barrel (min %d)" % CaveAging.MIN_FILL_JARS)
	_check(cc.fill_barrel(spare, "applejack") == "" and ms.jars_of("applejack", 4) == 0 and ms.jars_of("applejack", 2) == 0, "part-fill a barrel with all 12 applejack jars")
	var pi: int = cc.rack(spare).size() - 1
	_check(int(cc.rack(spare)[pi].jars) == 12 and int(cc.rack(spare)[pi].star) == 3, "…12 jars, 3★")
	# angels: a fresh barrel drinks first, part-full + windy loses more, damp least
	var soak := CaveAging.angels_share(CaveAging.SOAK_DAYS, "normal", 0.0, 1.0)
	_check(is_equal_approx(soak, CaveAging.SOAK_SHARE), "the first %d days the new barrel drinks %d%%" % [CaveAging.SOAK_DAYS, int(soak * 100)])
	var full_n := CaveAging.angels_share(120, "normal", 0.0, 1.0)
	_check(CaveAging.angels_share(120, "normal", 0.0, 0.6) > full_n and CaveAging.angels_share(120, "normal", 0.8, 1.0) > full_n
			and CaveAging.angels_share(120, "damp", 0.0, 1.0) < full_n and CaveAging.angels_share(120, "dry", 0.0, 1.0) > full_n,
			"angels: part-full + windy + dry take more, damp less (normal 120 d: %d%%)" % int(round(full_n * 100)))
	cc.rack(spare).remove_at(pi)
	ci.add("cask_5", 1)
	# barrel sizes (user 11-30): small ages + breathes faster; racks have 4 spaces
	_check(CaveAging.size_mult(5) > CaveAging.size_mult(15) and CaveAging.size_mult(15) > CaveAging.size_mult(53), "small casks pull oak faster than big barrels")
	_check(CaveAging.angels_share(120, "normal", 0.0, 1.0, 5) > CaveAging.angels_share(120, "normal", 0.0, 1.0, 53), "…and lose more to the angels")
	_check(CaveAging.capacity_quarts(53) == 212 and CaveAging.min_fill_quarts(53) == 53, "a 53-gal barrel holds 212 qt, needs 53+ to fill")
	var room := Vector3i(cellar.x, cellar.y, cellar.z)
	ms.add_jars("rum", 4, 60)
	ci.add("wooden_barrel", 1)
	ci.add("charred_wood", 2)
	var free0: int = cc.slots_free(room)
	if free0 < 4:
		_check(cc.fill_barrel(room, "rum", -1, -1, 53).find("room") >= 0, "a 53-gal barrel needs a whole rack (%d spaces free)" % free0)
	var room2 := Vector3i(at_door.x, at_door.y, at_door.z + 1)
	if cc.slots_free(room2) >= 4 and cc._hollow(room2):
		var e53: String = cc.fill_barrel(room2, "rum", -1, -1, 53)
		_check(e53 == "" and int(cc.rack(room2)[0].size_gal) == 53 and int(cc.rack(room2)[0].jars) == 63, "part-fill a 53-gal barrel with all 63 qt of rum (60×4★ + 3×3★) %s" % e53)
		cc.rack(room2).clear()

	# age them 120 days
	var today: int = tm.total_day_count()
	cc.rack(at_door)[0]["start_day"] = today - 120
	cc.rack(cellar)[0]["start_day"] = today - 120
	cc.rack(cellar)[0]["last_wiped"] = today - 120
	var a: Dictionary = cc.barrel_state(at_door, 0)
	var b: Dictionary = cc.barrel_state(cellar, 0)
	_check(float(a.extraction) > float(b.extraction) * 2.0, "by the door pulls far more oak (%d%%) than the steady cellar (%d%%)" % [int(a.extraction * 100), int(b.extraction * 100)])
	_check(float(b.proof) < 120.0, "damp cellar: proof drifted down (%.1f)" % float(b.proof))
	_check(float(b.angels) < float(a.angels) or cc.humidity(at_door) == "damp", "damp loses less to the angels")
	_check(bool(b.musty), "unwiped barrel in the damp gets musty")
	_check(cc.wipe(cellar) == "" and not bool(cc.barrel_state(cellar, 0).musty), "wipe the heads: mold gone")
	var smp: Dictionary = cc.sample(cellar, 0)
	_check(smp.has("extraction") and int(cc.rack(cellar)[0].samples) == 1, "pull the nail: a sample")

	# empty
	var out: Dictionary = cc.empty_barrel(at_door, 0)
	_check(str(out.style) == "aged_bourbon" and int(out.jars) > 0 and int(out.jars) <= CaveAging.BARREL_JARS, "emptied into %d jars of %s %d★" % [int(out.get("jars", 0)), Moonshine.style_name(str(out.get("style", ""))), int(out.get("star", 0))])
	_check(Moonshine.style_name("aged_bourbon") == "Barrel-aged bourbon" and Moonshine.price_for(3, "aged_bourbon") > Moonshine.price_for(3, "bourbon"), "barrel-aged pays more than unaged")
	_check(ci.get_count("cask_5") >= 1 or root.get_node("/root/FloorInventory").in_storage("cask_5") >= 1, "the empty cask comes back")

	# chimney spotted near a trail
	var trail_sq: Vector2i = cs.world_to_colz(Vector2(2420, 4700) + cs.FOREST_TO_MAP)   # under the forest's farm trail (12-02: real map)
	var near_trail := CaveAging.key(Vector3i(trail_sq.x, 0, trail_sq.y))   # surfaces right by the farm trail
	_check(cc.chimney_spotted(near_trail), "a chimney cap by the farm trail would be spotted")
	cc.chimneys[near_trail] = true
	var s0: float = float(ms.suspicion)
	cc._on_day_changed()
	_check(float(ms.suspicion) >= s0 + CaveAging.CHIMNEY_SUSPICION, "someone noticed the pipe: suspicion")
	cc.chimneys.erase(near_trail)

	# save
	var d: Dictionary = JSON.parse_string(JSON.stringify(cc.get_save_data()))
	cc.reset()
	cc.load_save_data(d)
	_check(cc.rack(cellar).size() == 1 and cc.chimneys.has(CaveAging.key(chim)) and cc.has_door("entrance"), "racks, chimneys + doors survive save/load")

	cc.reset()
	ms.reset()
	print("[CELLAR] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(1 if fail > 0 else 0)
