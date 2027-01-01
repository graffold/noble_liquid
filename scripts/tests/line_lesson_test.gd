# line_lesson_test.gd — follow the tutorial for a first bottling / canning line in the real
# brewery: click only where the gold ring is, run what comes out, then do what each goal says to
# try first and see it met.
#   Godot --headless --path . -s res://scripts/tests/line_lesson_test.gd
extends SceneTree

class Beer extends Node:
	var pints := 1000000.0
	func pkg_ready() -> bool: return true
	func pkg_pints() -> float: return pints
	func pkg_draw_pints(p: float) -> float:
		pints -= p
		return p
	func pkg_batch() -> Dictionary: return {"recipe_name": "Test Ale"}
	func pkg_display() -> String: return "Test Ale"

var fail := 0
var LL = null

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[LESSON] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _pallet(at: Vector2, cargo := ""):
	var p = load("res://scripts/logistics/pallet.gd").new()
	current_scene.add_child(p)
	p.global_position = at
	if cargo != "":
		p.load_cargo(cargo, 99999)
	return p

## Click the ring, or put the machine when it's gone, until the line's done.
func _follow(b) -> int:
	var clicks := 0
	while is_instance_valid(b) and b.stage() != "done" and clicks < 20:
		clicks += 1
		var to: Vector2 = b.line.own_art().advice_at
		if to != Vector2.INF:
			b.point_to(b.line.global_position + to)
			if not b.click():
				_check(false, "the ring is at %s, but: %s" % [to, b.why])
				return clicks
		elif not b.put_machine():
			_check(false, "told to put the %s here, but: %s" % [b.stage(), b.machine_problem()])
			return clicks
	return clicks

## Run the line `seconds` of ours and tick off what it meets.
func _go(s: LineSim, seconds: float) -> void:
	for i in ceili(seconds):
		s.step(1.0)
		LL.watch(s)

func _first_line(line_name: String, OLB) -> void:
	var line = current_scene.find_child(line_name, true, false)
	root.get_node("LessonRunner").flags.erase("line_tips")
	_check(LL.tips_on(self), "%s: tips are on for a first line" % line_name)
	var b = OLB.start(line)
	await _wait(3)
	_check(not b._plan_for_them.is_empty() and line.own_art().advice.size() > 5, "a whole layout that fits this brewery is shown")
	var clicks := _follow(b)
	await _wait(4)
	_check(line.is_own(), "following it lays a whole line, in %d clicks" % clicks)
	if not line.is_own():
		return
	_check(line.own_art().advice.is_empty(), "the outline is gone again")
	var menu = current_scene.get_node("OwnLineMenu")
	menu._close()
	await _wait(2)
	line._teach_t = 0.0
	line._teach(0.1)
	line._guide.refresh()
	_check(line._guide._card.visible, "a card says what's left to do")
	var left: Array = LL.to_start(line)
	_check(not left[0][1] and not left[1][1] and not left[2][1], "beer, empties and a bare pallet to bring")
	var beer := Beer.new()
	current_scene.add_child(beer)
	line._run.bbt = beer
	_pallet(line.global_position + line._in_pad_offsets()[0], line._run.expected_empties_var())
	_pallet(line.global_position + line._out_pad_offsets()[0])
	await _wait(4)
	left = LL.to_start(line)
	_check(left[0][1] and left[1][1] and left[2][1] and not left[3][1], "only starting it is left")
	line._try_start()
	_check(line._run.is_running, "it starts")
	for i in 400:
		line._run.tick_second(48.0)
		if int(line.own["live"]["cases"]) >= LL.FIRST_CASES:
			break
	line._teach_t = 0.0
	line._teach(0.1)
	_check(LL.is_done(line.own, "run") and not LL.tips_on(self), "the first %d cases, with every setting left alone" % LL.FIRST_CASES)
	line._guide.refresh()
	_check(not line._guide._card.visible, "and the card's gone")
	line._run.stop("test")

	# ── What next? ──
	load("res://scripts/brewing/own_line_menu.gd").open(line)
	menu = current_scene.get_node("OwnLineMenu")
	menu._what_next()
	var next = current_scene.get_node("LineLessonMenu")
	_check(next.showing == LL.next_goal(line.own) and not menu.visible, "opens at the next goal: %s" % next.showing)
	for p: String in next._buttons:
		next.show_page(p)
		_check(next._cards.get_child_count() > 0, "a page about %s" % p)
	for where: String in ["inside", "ways", "crew", "belt0", "packer"]:
		next = current_scene.get_node_or_null("LineLessonMenu")
		if next == null:
			menu._what_next()
			next = current_scene.get_node("LineLessonMenu")
		next._leave_to(where)
		await _wait(2)
		var inside = current_scene.get_node_or_null("FillerCloseUp")
		_check((inside != null) == (where == "inside") and menu._ways == (where == "ways") and menu.picked == {"inside": "filler", "ways": "belt0"}.get(where, where), "'Show me' goes to: %s" % where)
		if inside != null:
			inside._close()
			await _wait(2)
	menu._close()
	await _wait(2)
	_better(line)
	line._run.sim.live["dry"] = true

## Do what every goal says to try first, one after the other, on a copy of the line.
func _better(line) -> void:
	var own: Dictionary = line.own.duplicate(true)
	own["live"] = LineSim.blank_live()
	own.erase("lesson")
	var s := LineSim.new(own, line._run.sim.is_bottle)
	s.rng.seed = 7
	_go(s, 100.0)
	_check(LL.is_done(own, "run") and float(LL.state(own)["start"]) > 0.0, "it starts out at %.0f a minute" % s.per_minute(LL.state(own)["start"]))
	var fixes := {
		"flow": func() -> void:
			for i in 2:
				s.belt(i)["rail"] = LineSim.SAFE_RAIL,
		"straight": func() -> void: own["align"].merge({"pitch": HeadAlign.width(s.is_bottle), "side": 0.0}, true),
		"hands": func() -> void:
			s.add_person()
			s.give_job("labeler", 3)
			s.give_job("labeler", 1),
		"foam": func() -> void:
			own["align"]["drive"]["kinds"][2] = 2
			s.set_heads("cap", s.heads("fill"))
			own["align"]["foam"] = 0.32,
		"quicker": func() -> void:
			s.set_heads("purge", 10)
			s.set_heads("fill", 10)
			s.set_heads("cap", 10)
			s.set_level("labeler", 5)
			s.set_level("unload", 1)
			s.set_level("packer", 2),
		"lean": func() -> void:
			s.drop_person()
			s.drop_person()
			for j: String in LineSim.JOBS:                  # one at each end: they only walk between neighbours
				var who := 0 if j in ["unload", "filler", "empties", "samples"] else 1
				if not who in s.who_does(j):
					s.give_job(j, who)
				if (1 - who) in s.who_does(j):
					s.give_job(j, 1 - who),
	}
	for id: String in fixes:
		fixes[id].call()
		for k: String in ["falls", "jams", "ran"]:
			s.live[k] = 0
		for k: String in ["waste", "air", "cap_air", "wait_air", "slip"]:
			s.live[k] = 0.0
		for i in 4:
			_go(s, 60.0)
			if LL.is_done(own, id):
				break
		_check(LL.is_done(own, id), "%s: %s  [%s]" % [id, LL.now(s, id), s.hint()])

func _run() -> void:
	await process_frame
	LL = load("res://scripts/brewing/line_lesson.gd")
	# every machine and way down has its good and bad sides, and every goal points at real ones
	for t: String in LL.PARTS:
		var list: Array = LL.PARTS[t]["list"]
		_check(list.size() >= LL.table(t).size(), "%s: all %d of them" % [t, list.size()])
		for i in list.size():
			var p: Dictionary = LL.part(t, i)
			if str(p["name"]) == "" or str(p["good"]) == "" or str(p["bad"]) == "" or str(p["price"]) == "":
				_check(false, "%s %d has something missing" % [t, i])
	for g: Dictionary in LL.GOALS:
		_check(g["ways"].all(func(w: Array) -> bool: return w[1] < LL.PARTS[w[0]]["list"].size()), "%s: its ways are all there" % g["id"])
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _wait(30)
	for c in root.find_children("*", "CanvasLayer", true, false):
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	root.get_node("MenuStack")._depth = 0
	paused = false
	await _wait(30)                     # the pallets get to their places
	root.get_node("EconomyManager").money = 50000.0
	var OLB = load("res://scripts/brewing/own_line_builder.gd")
	await _first_line("Bottler", OLB)
	await _first_line("CanLine", OLB)
	print("[LESSON] %s" % ("ALL PASSED" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
