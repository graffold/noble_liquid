# _header_ko_check.gd — a REAL knockout through a plumbing-mode header (needs a
# window). KO-test slot (never saved):
#   1. Connect FV 1-3 with plumbing's HeaderRouter — must take its Ts / valves /
#      pipe out of the PartsInventory (stocked first; short stock is refused).
#   2. Shut FV 2's + FV 3's drop valves, hose the kettle onto the header's LEFT
#      line-end valve and open it → the only way in is FV 1.
#   3. mode=iso: also cut a valve into the header just past FV 1 and SHUT it.
#   4. Run the real in-world knockout (real launch path), finish it, Skip the
#      wort-reserve prompt → _finish_brew fills the tank.
# Checks: the beer lands in FV 1 (the tank actually filled, not "first
# reachable"), the dead-leg past FV 1 is charged in open mode and ~0 when
# isolated, and the batch in FV 1 is short by exactly that.
#   Godot --path . -s res://tools/_header_ko_check.gd -- mode=open|iso out=<dir>
extends SceneTree

var OUT := "user://"
var MODE := "open"
var _fails := 0

func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	print("SAVE %s -> %s" % [name, "OK" if img and img.save_png(OUT + name) == OK else "ERR"])

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): OUT = a.substr(4)
		if a.begins_with("mode="): MODE = a.substr(5)
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var ss = root.get_node("SaveSystem")
	ss.active_slot = int(ss.MAX_SLOTS) - 1
	ss.load_game()
	root.get_node("GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(100)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	var ms = root.get_node_or_null("MenuStack")
	if ms: ms._depth = 0
	paused = false
	print("── mode: %s ──" % MODE)

	var R = load("res://scripts/brewing/header_router.gd")
	var PE = load("res://scripts/brewing/pipe_editor.gd")
	var inv = root.get_node("PartsInventory")
	var fvs: Array = []
	for e in R.pickable_equipment(self):
		var v = R.default_valve(e)
		if v != null and not R.valve_in_use(v) and e.is_in_group("fermentor_tanks") \
				and int(e.state) == 0 and e.is_clean:
			fvs.append(e)
	fvs.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
	fvs = fvs.slice(0, 3)
	_ok(fvs.size() == 3, "3 empty clean FVs to plumb")
	var plan: Dictionary = R.plan(fvs.map(func(e): return R.default_valve(e)))
	_ok(plan.get("ok", false), "plan: %s" % plan.get("msg", ""))

	# ── 1. inventory: refused when short, taken out when stocked ──
	for k in plan["cost"]:
		inv.counts[k] = 0
	for k in ["pipe_3ft", "pipe_6ft", "pipe_9ft"]:
		inv.counts[k] = 0
	var short: String = R.missing(self, plan)
	_ok(short != "" and R.build(plan, current_scene).is_empty(), "empty shelf → nothing built: %s" % short)
	for k in plan["cost"]:
		inv.add(k, int(plan["cost"][k]) + 1)          # +1 valve for the iso cut
	inv.add("pipe_3ft", int(plan["pipe_sections"]))
	var before: Dictionary = {}
	for k in plan["cost"]:
		before[k] = inv.get_count(k)
	var built: Array = R.build(plan, current_scene)
	await _frames(8)
	var took := true
	for k in plan["cost"]:
		if inv.get_count(k) != before[k] - int(plan["cost"][k]):
			took = false
	_ok(not built.is_empty() and took and inv.get_count("pipe_3ft") == 0,
		"header built and took %s + %d ft pipe out of inventory" % [str(plan["cost"]), int(plan["pipe_sections"]) * 3])

	# ── 2. valves: only FV 1 open; kettle hose onto the LEFT line-end valve ──
	var drop: Dictionary = {}
	for p in get_nodes_in_group("connectable_parts"):
		if p.part_key == "butterfly_valve" and p.has_meta("attached_to"):
			drop[p.get_meta("attached_to")] = p
	drop[fvs[1]].is_open = MODE == "split"      # split: FV 2's drop left open too
	drop[fvs[2]].is_open = false
	var ends: Array = built.filter(func(p): return p.part_key == "butterfly_valve" and not p.is_open)
	ends = ends.filter(func(p): return not p.has_meta("attached_to"))
	ends.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
	var left_end = ends[0]
	left_end.is_open = true
	var free_port := -1
	for i in range(left_end.ports.size()):
		if not left_end.ports[i]["is_occupied"] and left_end.ports[i].get("connected_to_part") == null:
			free_port = i
	if MODE == "iso":
		var ts: Array = built.filter(func(p): return p.part_key == "t_fitting")
		ts.sort_custom(func(x, y): return x.global_position.x < y.global_position.x)
		var run = null
		for q in ts[0].ports:
			var c = q.get("connected_to_part")
			if c != null and c.part_key == "pipe_3ft" and c.global_position.x > ts[0].global_position.x:
				run = c
		var r: Dictionary = PE.insert_on_pipe(run, run.global_position, "butterfly_valve")
		_ok(r["ok"], "cut a valve in just past FV 1: %s" % r["msg"])
		await _frames(4)
		r["part"].is_open = false
	var kettle = null
	for v in get_nodes_in_group("vessels"):
		if str(v.vessel_key) == "boil_kettle":
			kettle = v
	var drag = load("res://scripts/brewing/hose_drag.gd").new()
	drag.source_valve = kettle.get_node("OutputValve")
	drag.source_owner = kettle
	current_scene.add_child(drag)
	await process_frame
	drag._is_dragging = true
	drag.waypoints = [drag.source_valve.global_position]
	left_end._connect_hose_to_port(drag, free_port)
	await _frames(6)

	# ── 3. real knockout ──
	var bm = get_first_node_in_group("brewhouse_manager")
	# KO-test stages at WHIRLPOOL — finish that step like the player would, so
	# the knockout's complete_step() really ends the brew (_finish_brew).
	if int(bm.current_step) == int(bm.BrewStep.WHIRLPOOL):
		bm.complete_step()
	_ok(int(bm.current_step) == int(bm.BrewStep.KNOCKOUT), "brew day at Knock Out")
	var player = current_scene.find_child("Player", true, false)
	player.global_position = kettle.global_position + Vector2(60, 90)
	await _frames(10)
	var vi = null
	for c in kettle.get_children():
		if c.has_method("_launch_knockout_minigame"):
			vi = c
	vi._launch_knockout_minigame(bm, kettle)
	await _frames(10)
	var ko = root.get_node_or_null("KnockoutMinigame")
	_ok(ko != null, "knockout running")
	var link_names: Array = ko._fv_links.map(func(l): return str(l["fmt"].name))
	_ok(ko._fv_links.size() == 3, "KO sees all 3 header tanks %s" % str(link_names))
	ko._on_start_pressed()
	var ov = kettle.get_node("OutputValve")
	if not ov.is_open:
		ov.toggle_open()
	ko._on_pump_wheel_turned(0.8)
	await create_timer(2.5).timeout
	var act: Array = ko.active_fvs.map(func(f): return str(f.name))
	if MODE == "split":
		_ok(ko.active_fvs.size() == 2, "FV 1 + FV 2 both filling (split) %s" % str(act))
		await create_timer(3.0).timeout       # let some wort go the wrong way
	else:
		_ok(ko.active_fvs.size() == 1 and ko.active_fvs[0] == fvs[0], "only %s filling %s" % [fvs[0].name, str(act)])
	await _shot("header_ko_%s.png" % MODE)
	ko._complete_knockout()
	await _frames(10)
	# What the game will charge (same call _finish_ko makes, same tank) — read
	# now, because _finish_brew clears the recipe.
	var pw: Dictionary = vi._analyze_ko_pathway(kettle)
	var dl: float = PipeNetworkSolver.transfer_dead_leg_gal(pw["all_parts"], pw["source_parts"], fvs[0])
	var lost: float = float(bm.active_recipe.get("ko_lost_gal", 0.0))
	for c in root.find_children("WortReservePrompt", "CanvasLayer", true, false):
		for b in c.find_children("*", "Button", true, false):
			if b.text == "Skip":
				b.pressed.emit()
	await _frames(20)
	print("dead-leg %.2f gal · drain/split %.2f gal · FV1 %.4f bbl" % [dl, lost, float(fvs[0].current_bbl)])
	# Machine-readable for comparing the open vs iso runs (same brew both times,
	# so the FV 1 volumes must differ by exactly the dead-leg difference).
	print("KO_RESULT mode=%s dl_gal=%.4f fv1_bbl=%.5f" % [MODE, dl, float(fvs[0].current_bbl)])
	if MODE == "split":
		_ok(lost > 0.05, "split flow: wort into the 2nd tank counted as lost (%.2f gal)" % lost)
	else:
		_ok(float(fvs[0].current_bbl) > 0.5, "the batch went into %s (the tank the open path filled)" % fvs[0].name)
		_ok(float(fvs[1].current_bbl) == 0.0 and float(fvs[2].current_bbl) == 0.0, "FV 2 / FV 3 stayed empty")
	print("KO_LOST mode=%s lost_gal=%.4f" % [MODE, lost])
	var filled: Array = fvs.filter(func(f): return float(f.current_bbl) > 0.0)
	if not filled.is_empty():
		print("KO_FILLED mode=%s tank=%s bbl=%.5f" % [MODE, filled[0].name, float(filled[0].current_bbl)])
	if MODE == "open":
		_ok(dl > 0.6, "open header: dead-leg past FV 1 charged (%.2f gal)" % dl)
	elif MODE == "iso":
		_ok(dl < 0.3, "shut valve past FV 1: only the short stub is lost (%.2f gal)" % dl)
	print("RESULT: %s (%d fail)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails else 0)
