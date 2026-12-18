# packaging_tiers_smoke.gd — bottling / canning line upgrade tiers.
# Checks PackagingLineSpec data (speeds, footprints, brewhouse gating, shop rows),
# then builds a real PackagingLine (bottler + can line) and upgrades it:
# footprint, collision, pallet slots, line speed, art, and FixtureMover persistence.
# Run:  Godot --headless --path . -s res://scripts/tests/packaging_tiers_smoke.gd
extends SceneTree

var fail := 0
var PL = null   # PackagingLine script, loaded at runtime (it uses autoloads)


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[PKG] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1


func _seated_has(line, pallet) -> bool:
	return is_instance_valid(pallet) and line._seated_slot(pallet) != null


func _make_line(node_name: String, lt: int):
	var pl = PL.new()
	pl.name = node_name
	pl.line_name = "Bottler" if lt == 1 else "Can Line"
	pl.line_type_export = lt
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.position = Vector2(-85, -50)
	vis.size = Vector2(170, 100)
	pl.add_child(vis)
	var col := CollisionShape2D.new()
	col.name = "Col"
	var rs := RectangleShape2D.new()
	rs.size = Vector2(170, 100)
	col.shape = rs
	pl.add_child(col)
	var lbl := Label.new()
	lbl.name = "Label"
	pl.add_child(lbl)
	return pl


func _run() -> void:
	PL = load("res://scripts/brewing/packaging_line.gd")
	var S := PackagingLineSpec
	# ── Data ──
	for lt in [S.CAN, S.BOTTLE]:
		_check(S.tier_count(lt) == 5, "5 tiers for line %d" % lt)
		var last_len := 0.0
		for i in S.tier_count(lt):
			var hrs := S.hours_per_batch(lt, i)
			_check(hrs > 3.0 and hrs < 5.5, "line %d tier %d packs its batch in %.1f h" % [lt, i, hrs])
			_check(S.length_tiles(lt, i) > last_len, "line %d tier %d is longer than the last" % [lt, i])
			last_len = S.length_tiles(lt, i)
			var has_labeler := false
			for st in S.get_tier(lt, i)["stations"]:
				if st[2] == "l":
					has_labeler = true
			if lt == S.BOTTLE:
				_check(has_labeler, "bottling tier %d has a labeler" % i)
			else:
				_check(not has_labeler, "can tier %d has no labeler (cans come pre-printed)" % i)
	_check(is_equal_approx(S.cases_per_minute(S.CAN, 0), 1.0), "starter can line keeps 1 case/min")
	for i in S.tier_count(S.CAN):
		_check(int(S.get_tier(S.CAN, i)["units_per_min"]) > int(S.get_tier(S.BOTTLE, i)["units_per_min"]), "tier %d: cans run faster than bottles" % i)
	_check(S.get_tier(S.BOTTLE, 0)["heads"] == 6 and S.get_tier(S.CAN, 0)["heads"] == 4, "starter heads: 6 bottle / 4 can")
	_check(S.max_tier_for_brewhouse(S.CAN, 5) == 0, "5 BBL pilot → starter line only")
	_check(S.max_tier_for_brewhouse(S.CAN, 30) == 1, "30 BBL → tier 1")
	_check(S.max_tier_for_brewhouse(S.BOTTLE, 250) == 4, "250 BBL → top tier")
	var cat := S.get_upgrade_catalog({S.CAN: 0, S.BOTTLE: 0}, 15)
	_check(cat.size() == 2 and not cat[0]["available"] and not cat[1]["available"], "15 BBL: next upgrades locked")
	cat = S.get_upgrade_catalog({S.CAN: 0, S.BOTTLE: 4}, 30)
	_check(cat[0].get("owned", false), "maxed bottling shows as owned")
	_check(cat[1]["available"] and cat[1]["tier"] == 1, "30 BBL: can upgrade to tier 1 available")

	# ── Real line node ──
	var fm = root.get_node("/root/FixtureMover")
	fm.packaging_lines = {}
	var host := Node2D.new()
	root.add_child(host)
	var bot = _make_line("Bottler", 1)
	var can = _make_line("CanLine", 0)
	can.position = Vector2(2000, 0)   # apart, so their pads don't overlap
	host.add_child(bot)
	host.add_child(can)
	for i in 3:
		await process_frame
	var bsz := S.size_px(1, 0)
	_check((bot.get_node("Col").shape as RectangleShape2D).size == bsz, "bottler collision = tier-0 footprint %s" % bsz)
	_check(bot.get_node("Col").shape != can.get_node("Col").shape, "lines no longer share one collision shape")
	_check(bot.get_node("Visual").size == bsz, "bottler Visual resized")
	_check(bot._input_slot_offset().x < -bsz.x * 0.5 and is_zero_approx(bot._input_slot_offset().y), "empties pallet at the START of the line, in line with the belt")
	_check(bot._output_slot_offset().x > bsz.x * 0.5 and is_zero_approx(bot._output_slot_offset().y), "cases pallet at the END of the line, in line with the belt")
	_check(bot.get_node_or_null("LineArt") is PackagingLineArt, "line art spawned")
	_check(is_equal_approx(bot._run.cases_per_minute, S.cases_per_minute(1, 0)), "bottler speed from tier 0")
	_check(PL.owned_tiers(self)[1] == 0, "owned tiers read from the tree")

	# ── Load / unload pads ──
	for lt in [S.CAN, S.BOTTLE]:
		for i in S.tier_count(lt):
			var pc := S.pad_counts(lt, i)
			var half := S.size_px(lt, i) * 0.5
			var ins := S.in_pad_offsets(half, pc.x)
			var outs := S.out_pad_offsets(half, pc.y)
			var fits := true
			for o in ins:
				if o.x + S.PAD_W * 0.5 > -half.x:
					fits = false
			for o in outs:
				if o.x - S.PAD_W * 0.5 < half.x:
					fits = false   # case pads must sit past the machine's end
			_check(fits, "line %d tier %d: empties pads before the start, %d cases pads past the end" % [lt, i, pc.y])
			var stations: Array = S.get_tier(lt, i)["stations"]
			var last_art: String = str(stations[stations.size() - 1][3])
			_check(last_art == ("palletizer" if S.is_automated(lt, i) else "pack"),
				"line %d tier %d ends in a %s that loads the pallet" % [lt, i, last_art])
	_check(S.size_px(1, 0).x <= 230.0 and S.size_px(0, 0).x <= 210.0, "starter cells stay compact (fit the original room)")
	_check(bot._slots.size() == 3, "starter bottler: 1 empties + 2 cases pads (%d)" % bot._slots.size())
	_check(can._slots.size() == 2, "starter can line: 1 empties + 1 cases pad")
	var rr: Rect2 = bot.reserved_rect()
	_check(rr.position.x < -bsz.x * 0.5 - S.PAD_W and rr.end.x > bsz.x * 0.5 + S.PAD_W, "reserved floor covers machine + start + end pads")
	var vmm = root.get_node("/root/VesselMoveManager")
	var fr: Rect2 = vmm._object_floor_rect(bot)
	_check(fr.size == rr.size, "move manager treats the pads as occupied floor")
	for s in bot._slots:
		_check(rr.encloses(Rect2(s.offset - Vector2(S.PAD_W, S.PAD_D) * 0.5, Vector2(S.PAD_W, S.PAD_D))), "pad at %s inside the reserved floor" % s.offset)

	# Roll-over: two empty pallets on the two cases pads, empties on the input pad.
	var PalletScript = load("res://scripts/logistics/pallet.gd")
	var src := Node.new()
	src.set_script(load("res://scripts/tests/_pkg_fake_source.gd"))
	host.add_child(src)
	var p_in = PalletScript.new()
	var p_o1 = PalletScript.new()
	var p_o2 = PalletScript.new()
	for p in [p_in, p_o1, p_o2]:
		host.add_child(p)
	p_in.load_cargo("empty_bottles_bulk", 2280)
	# Pad rule (user): empties pallets go on the START pads, bare pallets on the END pads.
	_check(bot._pallet_fits_slot(p_in, false) and not bot._pallet_fits_slot(p_in, true), "pallet of empty bottles: START pad only")
	_check(bot._pallet_fits_slot(p_o1, true) and not bot._pallet_fits_slot(p_o1, false), "bare pallet: END pad only")
	var outs_slots: Array = bot._slots.filter(func(s): return s.is_output)
	# A pallet of empties left mostly OFF the free start pad must not snap.
	var stray = PalletScript.new()
	host.add_child(stray)
	stray.load_cargo("empty_bottles_bulk", 2280)
	stray.global_position = bot.global_position + bot._slots[0].offset + Vector2(-50, 0)   # ~28% on
	for i in 3:
		await physics_frame
	_check(bot._seated_slot(stray) == null, "a pallet mostly OFF the pad does not snap")
	host.remove_child(stray)
	stray.free()
	# Dropped only about HALF on their pads (forklift drop, user 11-10): must still snap.
	p_in.global_position = bot.global_position + bot._slots[0].offset + Vector2(-32, 10)
	p_o1.global_position = bot.global_position + outs_slots[0].offset + Vector2(0, 40)
	p_o2.global_position = bot.global_position + outs_slots[1].offset + Vector2(32, 0)
	for i in 4:
		await physics_frame
	_check(bot._seated(true).size() == 2 and bot._seated(false).size() == 1, "half-on drops snap onto all three pads")
	var centred := true
	var pads := [bot._slots[0].offset, outs_slots[0].offset, outs_slots[1].offset]
	var pals := [p_in, p_o1, p_o2]
	for k in 3:
		if pals[k].global_position.distance_to(bot.global_position + pads[k]) > 0.6:
			centred = false
	_check(centred, "snapped pallets are pulled to the pad centre")
	_check(bot._run.reserve_output_pallets.size() == 1, "second cases pallet is staged")
	bot._run.bbt = src
	var err: String = bot._run.start()
	_check(err == "", "line starts with pads loaded (%s)" % err)
	bot._run.tick_second(60.0 * 60.0 / bot._run.effective_cases_per_minute())   # ~60 cases
	await physics_frame
	_check(p_o1.cargo_qty == 50 and p_o2.cargo_qty > 0, "first pallet filled (%d), line rolled onto the staged one (%d)" % [p_o1.cargo_qty, p_o2.cargo_qty])
	_check(bot._run.is_running, "line kept running through the pallet change")
	var art_q = bot.get_node("LineArt")
	_check(art_q.pending_cases + art_q._place_carry > 0, "packed cases reach the end-of-line queue the packer loads (%d waiting, %d in hand)" % [art_q.pending_cases, art_q._place_carry])
	_check(bot._output_pallet == p_o2, "line's active cases pallet follows the run")
	bot._run.stop("test")
	for p in [p_in, p_o1, p_o2]:
		p.queue_free()
	src.queue_free()
	await process_frame

	_check(bot.upgrade_block_reason(1) == "", "bottler upgradable when stopped")
	bot.apply_upgrade(2)
	await process_frame
	var bsz2 := S.size_px(1, 2)
	_check((bot.get_node("Col").shape as RectangleShape2D).size == bsz2, "upgraded collision = tier-2 footprint %s" % bsz2)
	await process_frame
	_check(bot._input_marker.position == bot._input_slot_offset(), "input slot marker moved to the new end")
	_check(bot._slots.size() == 1 + S.pad_counts(1, 2).y, "tier-2 bottler rebuilt with %d cases pads" % S.pad_counts(1, 2).y)
	_check(is_equal_approx(bot._run.cases_per_minute, S.cases_per_minute(1, 2)), "upgraded speed %.2f cases/min" % bot._run.cases_per_minute)
	_check(bot.get_node("LineArt").tier == 2, "art redrawn for tier 2")
	var key: String = bot._tier_key()
	_check(fm.packaging_lines.has(key) and int(fm.packaging_lines[key]["tier"]) == 2, "tier saved in FixtureMover (%s)" % key)
	_check(fm.get_save_data().has("packaging_lines"), "FixtureMover save includes packaging_lines")
	_check(PL.owned_tiers(self)[1] == 2, "owned bottling tier = 2")

	# Art draws while running without errors
	bot.get_node("LineArt").running = true
	can.get_node("LineArt").running = true
	for i in 10:
		await process_frame

	# Restore: a fresh line with the same key picks the saved tier back up
	host.remove_child(bot)
	bot.free()
	var bot2 = _make_line("Bottler", 1)
	host.add_child(bot2)
	await process_frame
	_check(bot2.tier == 2, "re-created bottler restores tier 2")

	# ── Auto pallet cell (50 BBL+) ──
	_check(not S.is_automated(1, 1) and S.is_automated(1, 2) and S.is_automated(0, 2), "auto pallet cell from the 50 BBL tier up")
	var auto = _make_line("AutoBottler", 1)
	auto.position = Vector2(0, 3000)
	host.add_child(auto)
	await process_frame
	auto.apply_upgrade(2)
	for i in 3:
		await process_frame
	_check(auto.is_automated() and auto._lanes.size() == S.lane_counts(1, 2).x + S.lane_counts(1, 2).y, "auto bottler has its conveyor lanes")
	_check(auto.reserved_rect().size.y > S.reserved_rect(S.size_px(1, 2) * 0.5).size.y, "lanes widen the reserved floor")
	var em = root.get_node_or_null("/root/EconomyManager")
	if em and "money" in em:
		em.money = maxf(float(em.money), 10000.0)
	var P2 = load("res://scripts/logistics/pallet.gd")
	var src2 := Node.new()
	src2.set_script(load("res://scripts/tests/_pkg_fake_source.gd"))
	host.add_child(src2)
	var a_in = P2.new()
	var a_stage = P2.new()
	for p in [a_in, a_stage]:
		get_root().add_child(p)
	a_in.load_cargo("empty_bottles_bulk", 12 * 55)      # enough for 55 cases, then empty
	a_stage.load_cargo("empty_bottles_bulk", 2280)
	var in_lane_l: Dictionary = auto._lanes.filter(func(l): return not l.is_output)[0]
	a_in.global_position = auto.global_position + auto._slots[0].offset
	a_stage.global_position = auto.global_position + in_lane_l.offset
	for i in 150:   # dispenser fills the 3 cases pads (one action every AUTO_STEP_S)
		await physics_frame
	_check(auto._seated(true).size() == S.pad_counts(1, 2).y, "dispenser put an empty pallet on every cases pad (%d)" % auto._seated(true).size())
	_check(in_lane_l.pallet == a_stage, "staged empties pallet sits on the infeed conveyor")
	auto._run.bbt = src2
	_check(auto._run.start() == "", "auto line starts")
	auto._run.tick_second(60.0 * 60.0 / auto._run.effective_cases_per_minute())   # ~60 cases: 1 full pallet + a bit
	for i in 150:
		await physics_frame
	var outs_full: Array = auto._lanes.filter(func(l): return l.is_output and l.pallet != null)
	_check(outs_full.size() == 1, "full cases pallet rode onto the outfeed conveyor")
	if outs_full.size() == 1:
		_check(outs_full[0].pallet.is_full() and outs_full[0].pallet.has_meta("packaged_beer_data"), "it carries 50 cases + the beer's data (counts as stock)")
	_check(auto._seated(true).size() == S.pad_counts(1, 2).y, "dispenser refilled the freed cases pad")
	_check(a_in == null or not is_instance_valid(a_in) or a_in.is_queued_for_deletion() or _seated_has(auto, a_stage), "depalletizer took the emptied pallet")
	_check(_seated_has(auto, a_stage), "infeed fed the staged empties pallet onto the pad")
	_check(auto._run.is_running, "auto line kept / resumed running through the empties change")
	_check(auto.automation_status() != "", "menu shows the auto cell status: %s" % auto.automation_status())
	auto._run.stop("test")
	src2.queue_free()

	# 750ml sour bottler stays untiered
	var sour = _make_line("SourBottler", 1)
	sour.bottle_750ml = true
	host.add_child(sour)
	await process_frame
	_check(not sour.is_tiered() and sour.get_node_or_null("LineArt") == null, "750ml sour bottler keeps its old machine")
	_check(sour._input_slot_offset() == Vector2(0, -100), "sour bottler slots unchanged")

	print("[PKG] %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
