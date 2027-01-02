# own_line_smoke.gd — lay out a bottling line the way a player does (clicks), run it on real
# pallets and beer, tune it, save it, take it apart.
#   Godot --headless --path . -s res://scripts/tests/own_line_smoke.gd
extends SceneTree

class Beer extends Node:
	var pints := 100000.0
	var beer := "Test Ale"
	func pkg_ready() -> bool: return pints > 0.0
	func pkg_pints() -> float: return pints
	func pkg_draw_pints(p: float) -> float:
		var got := minf(p, pints)
		pints -= got
		return got
	func pkg_batch() -> Dictionary: return {"recipe_name": beer}
	func pkg_display() -> String: return beer

var fail := 0
var PL = null
var OLB = null

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[OWN] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _line(node_name: String, kind: int):
	var pl = PL.new()
	pl.name = node_name
	pl.line_name = node_name
	pl.line_type_export = kind
	for n: Array in [[ColorRect.new(), "Visual"], [CollisionShape2D.new(), "Col"], [Label.new(), "Label"]]:
		n[0].name = n[1]
		pl.add_child(n[0])
	(pl.get_node("Col") as CollisionShape2D).shape = RectangleShape2D.new()
	return pl

func _pallet(host: Node, at: Vector2, cargo := ""):
	var p = load("res://scripts/logistics/pallet.gd").new()
	host.add_child(p)
	p.global_position = at
	if cargo != "":
		p.load_cargo(cargo, 99999)
	return p

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

## Click on the floor point `at`, measured from the filler, as it's drawn.
func _click(b, at: Vector2, on_belt := true) -> bool:
	b.point_to(b.line.global_position + at - Vector2(0, OwnLineArt.BELT * 0.5 if on_belt else 0.0))
	return b.click()

## A filler running down the screen, a labeler running up it, and the end back by the start.
## Then people fetch the pallets.
func _upright(host: Node, can, beer: Beer) -> void:
	var b = OLB.start(can)
	await _wait(2)
	b.point_to(can.global_position)
	b.turn_it()
	_check(_click(b, Vector2.ZERO, false) and int(b.draft["face"]) == 1, "the filler turned to run down the screen")
	_check(_click(b, Vector2(-360, -150), false), "unload table: %s" % b.why)
	_check(_click(b, Vector2(-216, -150)) and _click(b, Vector2.ZERO), "the belt comes in at the top: %s" % [b.draft["belts"][0]["pts"]])
	_check(not _click(b, Vector2(168, 50)), "and goes out at the bottom: %s" % b.why)
	_check(_click(b, Vector2(0, 122)) and _click(b, Vector2(168, 122)) and _click(b, Vector2(168, 26)) and b.put_machine(), "a labeler running up: %s" % b.why)
	_check(int(b.draft["labeler"][2]) == 3, "...it knows which way")
	_check(_click(b, Vector2(168, -246)) and _click(b, Vector2(-100, -246)) and b.put_machine(), "packing next to unloading: %s" % b.why)
	await _wait(3)
	_check(can.is_own() and can._half_size() == Vector2(50, 50), "laid out")
	var menu = host.get_node("OwnLineMenu")
	var sim: LineSim = can._run.sim
	_check(not sim.too_far(1, "filler"), "a new line's people can reach their jobs")
	_check(sim.stand("unload").distance_to(sim.stand("packer")) < 300.0, "the two ends are %d apart" % sim.stand("unload").distance_to(sim.stand("packer")))
	menu.pick("labeler")
	var side := sim.stand("labeler")
	menu._swap_side("labeler")
	_check(can._run.sim.stand("labeler") != side, "worked from the other side")
	menu.pick("crew")
	_check(can.own["crew"].size() == 3, "three people to start with")
	menu._crew_size(-1)
	menu._give_job("packer", 0)
	menu._give_job("cases", 0)
	menu._give_job("empties", 1)
	menu._give_job("empties", 0)              # whoever unloads has it on a new line
	menu._give_job("unload", 1)
	_check(can._run.sim.jobs_of(0) == ["unload", "packer", "cases"] and can._run.sim.who_does("unload") == [0, 1], "jobs shared out by the player")
	var staff := Employee.new()
	staff.id = "emp_test"
	staff.employee_name = "Robin"
	root.get_node("StaffRoster").employees["emp_test"] = staff
	menu._next_hand(0)
	_check(can.own["crew"][0] == "emp_test" and menu._hand_name(0) == "Robin" and can._run.hired_hands() == 1, "one of your own staff works on it")
	menu._close()
	var room: Rect2 = root.get_node("SiteGrid").cold_box_rect()
	var spare = _pallet(host, can.global_position + Vector2(-500, 260), "empty_cans_bulk")
	can._run.bbt = beer
	var first = _pallet(host, can.global_position + can._in_pad_offsets()[0], "empty_cans_bulk")
	var out = _pallet(host, can.global_position + can._out_pad_offsets()[0])
	await _wait(4)
	can._try_start()
	_check(can._run.is_running, "running")
	first.unload_cargo(first.cargo_qty - 48)
	out.load_cargo("can_cases_full", 99)
	for i in 5000:                           # about 2100, more when they fetch something else first
		can._run.tick_second(4.0)
		await physics_frame
		if can._seated_slot(spare) != null and room.has_point(out.global_position) and not out.is_being_moved:
			break
	_check(can._seated_slot(spare) != null and can._magazine > 0, "someone fetched the next pallet of empties")
	_check(room.has_point(out.global_position) and out.is_full(), "...and the full one's in the cold room")
	for i in 2000:
		await physics_frame
		if can._runners.is_empty():
			break
	var fresh: Variant = can.slot_at(true)["pallet"]
	_check(fresh != null and fresh != out, "a bare pallet in its place")
	_check(can._runners.is_empty() and can.own["live"]["people"].all(func(p: Dictionary) -> bool: return p["away"] == ""), "both back at work")
	# the shift lead takes a sample to the lab
	sim = can._run.sim
	var was_pay: float = can._run.pay_rate()
	sim.add_person()
	sim.toggle_lead(2)
	_check(can._run.pay_rate() == was_pay + LineSim.LEAD_PAY, "a hired shift lead costs $%d an hour" % LineSim.LEAD_PAY)
	sim.live["drift"] = LineSim.SAMPLE_EVERY
	var door := Node2D.new()
	door.name = "QALabDoor"
	host.add_child(door)
	door.global_position = can.global_position + Vector2(-420, 260)
	can.trip_problem.clear()
	for i in 40:
		can._run.tick_second(4.0)
		if not can._runners.is_empty():
			break
	_check(can._runners.any(func(r: Node2D) -> bool: return r.trip == "samples"), "off to the lab: %s" % [can.trip_problem])
	for i in 4000:
		await physics_frame
		if not can._runners.any(func(r: Node2D) -> bool: return r.trip == "samples"):
			break
	_check(int(sim.live["drift"]) < LineSim.SAMPLE_EVERY and sim.person(2)["away"] != "samples", "...and back, with the fill heads set right")
	sim.toggle_lead(2)
	var storage := Node2D.new()
	host.add_child(storage)
	storage.global_position = can.global_position + Vector2(-420, 400)
	storage.name = "KegsStorage"
	root.get_node("FixtureMover").supplies["labels"] = 1
	# labels have run out: whoever labels walks to the storage for a box of rolls
	sim.live["stock"]["rolls"] = 0
	sim.live["roll"] = 0
	for i in 200:
		can._run.tick_second(1.0)
		if can._runners.any(func(r: Node2D) -> bool: return r.trip == "labels"):
			break
	_check(can._runners.any(func(r: Node2D) -> bool: return r.trip == "labels"), "off for more labels: %s" % [can.trip_problem])
	for i in 4000:
		await physics_frame
		if not can._runners.any(func(r: Node2D) -> bool: return r.trip == "labels"):
			break
	_check(int(sim.live["stock"]["rolls"]) > 0, "...and back with %d rolls" % int(sim.live["stock"]["rolls"]))
	# a forklift driver brings the next pallet
	sim.toggle_driver(2)
	_check(can._run.pay_rate() == was_pay + LineSim.DRIVER_PAY, "a hired driver costs $%d an hour" % LineSim.DRIVER_PAY)
	var old = can.slot_at(false)["pallet"] if can.slot_at(false).get("pallet") != null else spare
	var next = _pallet(host, can.global_position + Vector2(-500, 260), "empty_cans_bulk")
	old.unload_cargo(old.cargo_qty)
	var on_forks := false
	for i in 4000:
		if i % 10 == 0:
			can._run.tick_second(1.0)
		await physics_frame
		for r: Node2D in can._runners:
			if r.drives() and r.carried == next:
				on_forks = on_forks or next.global_position.distance_to(r.global_position) > 60.0
		if can._seated_slot(next) != null:
			break
	await _wait(60)
	var off: float = next.global_position.distance_to(can.global_position + can._in_pad_offsets()[0])
	_check(on_forks and can._seated_slot(next) != null and not next.is_being_moved and off < 3.0, "the driver set the next pallet down in its place: %.0f off %s" % [off, can.trip_problem])
	sim.toggle_driver(2)
	sim.drop_person()
	can._run.stop("test")
	root.get_node("StaffRoster").employees.erase("emp_test")
	can._run.meet_crew()
	_check(can.own["crew"][0] == "", "someone who's left is replaced by a hired hand")

func _run() -> void:
	await process_frame
	PL = load("res://scripts/brewing/packaging_line.gd")
	OLB = load("res://scripts/brewing/own_line_builder.gd")
	var em = root.get_node("EconomyManager")
	var fm = root.get_node("FixtureMover")
	var vmm = root.get_node("VesselMoveManager")
	var stack = root.get_node("MenuStack")
	fm.packaging_lines = {}
	vmm.brewery_bounds_override = Rect2(0, 0, 3000, 2000)
	var host := Node2D.new()
	host.name = "Floor"
	root.add_child(host)
	current_scene = host
	var bot = _line("Bottler", 1)
	bot.position = Vector2(1000, 700)
	host.add_child(bot)
	var other = _line("CanLine", 0)
	other.position = Vector2(1000, 1600)
	host.add_child(other)
	await _wait(3)

	# ── Laying it ──
	var money: float = em.money
	var b = OLB.start(bot)
	await _wait(2)
	_check(b.stage() == "filler" and bot._slots.is_empty(), "starts with the filler, pallets out of the way")
	_check(not _click(b, Vector2(0, 900), false), "the filler can't go on the other line: %s" % b.why)
	_check(_click(b, Vector2(96, 24), false) and bot.global_position == Vector2(1096, 724), "the filler stands where you click")
	_check(_click(b, Vector2(-360, -120), false) and b.stage() == "join", "then the unload table")
	_check(not _click(b, Vector2(-460, -120)), "the belt can't go through the pallet: %s" % b.why)
	_check(_click(b, Vector2(-216, -120)), "a first stretch of belt")
	b.undo()
	b.undo()
	_check(b.stage() == "unload", "undo takes back a step at a time")
	_click(b, Vector2(-360, -120), false)
	_click(b, Vector2(-216, -120))
	_check(_click(b, Vector2(0, 0)) and b.stage() == "labeler", "clicking the filler joins the belt up: %s" % [b.draft["belts"][0]["pts"]])
	_check(not _click(b, Vector2(-200, 0)), "the next belt can't go back through the filler: %s" % b.why)
	_check(_click(b, Vector2(134, 0)), "out of the filler")
	_check(b.put_table(), "a round table at the corner: %s" % b.table_problem())
	_check(_click(b, Vector2(134, 144)), "round the corner")
	_check(b.machine_problem() == "", "a labeler can stand on a stretch going down too")
	_check(_click(b, Vector2(230, 144)) and b.put_machine() and b.stage() == "packer", "the labeler at its end")
	b.stop()
	await _wait(3)
	_check(not bot.is_own() and bot._slots.size() == 3 and bot.global_position == Vector2(1000, 700) and em.money == money, "stopping half way puts the old line back")
	b = OLB.start(bot)
	await _wait(2)
	_check(b.stage() == "packer" and bot.global_position == Vector2(1096, 724), "...and it picks up where it was")
	_check(_click(b, b._end() + Vector2(96, 0)), "last belt")
	_check(b.put_machine(), "packing table: %s" % b.why)
	await _wait(3)
	var panel = host.get_node_or_null("OwnLineMenu")
	_check(bot.is_own() and panel != null and stack.is_open(), "done: the set-up screen opens")
	_check(money - em.money == OLB.price(bot.own) and em.money < money, "paid for it: $%d" % (money - em.money))
	_check(bot._slots.size() == 2 and bot._pieces.size() > 8, "pallet places and floor taken")
	var r: Array = load("res://scripts/taproom/release_line.gd").obstacles(self).filter(func(o: Rect2) -> bool: return o.has_point(bot.global_position + OwnLineArt.spot(bot.own["labeler"])))
	_check(r.size() == 1, "nothing else can be put on the labeler")

	# ── Tuning it ──
	panel.pick("belt0")
	panel._set_across(0, 2)
	_check(bot.own["belts"][0]["across"] == 2, "railings two wide")
	panel._speeds[0].value = 90
	panel._speeds[2].value = 60
	_check(bot.own["belts"][1]["speed"] == 70.0 and bot.own["belts"][2]["speed"] == 60.0, "every belt has its own speed")
	(panel._side.find_children("*", "HSlider", true, false)[0] as HSlider).value = 12
	_check(bot.own["belts"][0]["speed"] == 90.0 and bot.own["belts"][0]["rail"] == 12.0, "belt speed and railings")
	var before: float = em.money
	panel._show_ways(true)
	_check(panel._side.find_children("*", "Button", true, false).size() == LineSim.DROPS.size() + 1, "a list of ways down")
	for key: String in LineSim.DROPS:
		panel._set_drop(key)
		await _wait(2)
		_check(bot.own["belts"][0]["drop"] == key and before - em.money == LineSim.DROPS[key]["price"], "%s fitted and paid for" % key)
	panel._set_drop("ramp")
	panel._show_ways(false)
	_check(em.money == before, "...and its money back")
	panel._toggle_eye(1)
	_check(bot.own["belts"][1]["eye"] and before - em.money == LineSim.EYE_PRICE, "a queue sensor on the second belt")
	panel._toggle_eye(1)
	# the picture up top is the same line, pulled out straight
	for i in 3:
		_check(is_equal_approx(panel._strip_art.sim.length(i), bot.own_art().sim.length(i)) and panel._strip_art.sim.live == bot.own["live"], "belt %d is as long on the screen" % i)
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	for p: String in panel.PARTS:
		tap.position = Vector2(panel._strip_art.position.x + panel._span(p).get_center().x * panel._strip_art.scale.x, 90)
		panel._on_strip_input(tap)
		await _wait(2)
		_check(panel.picked == p, "clicking the %s picks it" % p)
	panel.pick("filler")
	panel._set_heads("cap", 1)
	_check(bot.own_art().sim.heads("cap") == 2 and before - em.money == LineSim.HEADS["cap"]["price"], "another crowner")
	panel._set_heads("cap", -1)
	panel._set_heads("fill", -1)
	_check(bot.own_art().sim.heads("fill") == 5 and em.money == before, "fewer fill heads than it came with, no money back")
	panel._set_heads("fill", 1)
	panel._set_kind("labeler", 3)
	_check(before - em.money == LineSim.LEVELS["labeler"][3]["price"], "a sleeve labeler")
	panel._set_kind("labeler", 1)
	_check(int(bot.own["levels"]["labeler"]) == 1 and before - em.money == LineSim.LEVELS["labeler"][1]["price"], "...or a wrap-around, for the difference")
	before = em.money
	em.money = 10.0
	panel._set_heads("fill", 1)
	_check(bot.own_art().sim.heads("fill") == 6 and em.money == 10.0 and panel._msg.text != "", "can't afford: %s" % panel._msg.text)
	em.money = before
	panel._close()
	await _wait(2)
	_check(not stack.is_open(), "panel closed")

	# ── Running it ──
	var beer := Beer.new()
	host.add_child(beer)
	bot.own["jobs"]["empties"] = []           # this time the player brings every pallet
	var empties = _pallet(host, bot.global_position + bot._in_pad_offsets()[0], "empty_bottles_bulk")
	var had: int = empties.cargo_qty
	bot._run.bbt = beer
	var gates: Dictionary = bot.own["align"]           # no miscounts yet: this counts every case
	bot.own["align"] = {}
	await _wait(4)
	_check(bot._input_pallet == empties, "empties on their place")
	bot._try_start()
	_check(not bot._run.is_running, "needs a pallet for the cases")
	var out = _pallet(host, bot.global_position + bot._out_pad_offsets()[0])
	await _wait(4)
	bot._try_start()
	_check(bot._run.is_running, "running")
	for i in 400:
		bot._run.tick_second(48.0)
		if out.cargo_qty > 0:
			break
	_check(out.cargo_qty > 0 and out.cargo_var == "bottle_cases_full", "cases on the pallet: %d" % out.cargo_qty)
	var used: float = (100000.0 - beer.pints) / 18.0
	_check(is_equal_approx(used, roundf(used)) and used > out.cargo_qty, "%d cases of beer drawn, the rest still on the line" % roundi(used))
	_check((had - empties.cargo_qty) % 12 == 0 and (had - empties.cargo_qty) / 12.0 > used, "and more empties than that taken")

	# another beer has to wait until this one is off the line
	bot._run.stop("test")
	beer.beer = "Other Ale"
	bot._try_start()
	_check(bot._run.is_running and bot.own["live"]["dry"], "a new beer: the line runs itself empty first")
	for i in 400:
		bot._run.tick_second(48.0)
	_check(not bot._run.is_running and not bot.own_art().sim.has_beer() and out.cargo_qty + int(bot.own["live"].get("rejects", 0)) == roundi(used), "every case of it packed (%d) or thrown out (%d)" % [out.cargo_qty, bot.own["live"].get("rejects", 0)])
	bot._try_start()
	for i in 1500:
		bot._run.tick_second(48.0)
	_check(bot._run.is_running and out.cargo_qty == 50, "a full pallet stops it packing, not the line (%d)" % out.cargo_qty)
	out.global_position += Vector2(0, 600)
	bot._release_slot(bot._seated_slot(out))
	var out2 = _pallet(host, bot.global_position + bot._out_pad_offsets()[0])
	await _wait(4)
	for i in 100:
		bot._run.tick_second(48.0)
	_check(out2.cargo_qty > 0, "a fresh pallet and it carries on: %d" % out2.cargo_qty)
	bot._run.stop("test")
	bot.own["align"] = gates

	# ── Inside the filler, in 3D ──
	load("res://scripts/brewing/own_line_menu.gd").open(bot)
	await _wait(2)
	panel = host.get_node("OwnLineMenu")
	panel.pick("filler")
	load("res://scripts/brewing/filler_close_up.gd").open(bot, panel)
	await _wait(2)
	var inside = host.get_node("FillerCloseUp")
	inside.set_process(false)                          # only the steps below move it
	inside.test.rng.seed = 5
	var real: int = bot.own["live"].get("rejects", 0)
	var purse: float = em.money
	inside._buy("gate", 2)
	inside._buy("eyes", 1)
	inside._process(0.05)
	_check(["purge", "fill"].all(func(h: String) -> bool: return inside._heads[h].back().has("led") and inside._heads[h].filter(func(p: Dictionary) -> bool: return p.has("led")).size() == 1), "one sensor a row, on the last one")
	inside._buy("eyes", 2)
	_check(is_equal_approx(purse - em.money, 1300.0), "a counter and sensors are paid for: $%d" % (purse - em.money))
	inside._buy("eyes", 0)
	_check(is_equal_approx(purse - em.money, 700.0), "and sensors given back")
	var rich: float = em.money
	em.money = 0.0
	inside._buy("guides", true)
	_check(not bot.own["align"]["guides"] and "afford" in inside._msg.text, "can't afford guides")
	em.money = rich
	inside._controls["side"].value = 0.0
	inside._controls["settle"].value = 0.6
	inside._controls["pitch"].value = 64.0          # 3 mm too far apart
	var red := 0
	var missed := 0
	for i in 500:
		inside._process(0.05)
		var filling: Dictionary = inside.test.row("fill")
		if int(filling["work"]) > 0:
			red = inside._heads["fill"].filter(func(p): return p["ring"].material_override.albedo_color == inside.BAD).size()
			missed = filling["miss"].count(true)
	_check(red == missed and red >= 3, "%d of 6 heads show red: %s" % [red, inside._hint.text])
	_check(int(inside.test.live["rejects"]) > 0 and int(bot.own["live"].get("rejects", 0)) == real, "only spare ones thrown out (%d)" % inside.test.live["rejects"])
	_check(inside._ones.size() == inside._held(inside.test), "every bottle in it is shown (%d)" % inside._ones.size())
	inside._controls["pitch"].value = 61.0
	inside._buy("jet", true)
	for i in 200:
		inside._process(0.05)
	_check(inside._hint.text.begins_with("All lined up"), "put right: %s" % inside._hint.text)
	purse = em.money
	inside._buy("jet", false)
	inside._controls["foam"].value = 0.4
	purse = em.money
	inside._show_page("Motors")
	inside._set_kind(2, 2)
	inside._set_motor("purge", 1)
	_check(is_equal_approx(purse - em.money, 2600.0), "a big motor is paid for: $%d" % (purse - em.money))
	inside._process(0.05)
	_check(inside._drives.size() == 2 and inside._drives[0]["rows"].size() == 2, "purging and filling hang on one motor now")
	purse = em.money
	em.money = 0.0
	inside._set_kind(1, 1)
	_check(int(inside.sim.drive()["kinds"][1]) == 0, "can't afford another")
	em.money = purse
	for i in 5:
		inside._set_heads("cap", 1)
	for i in 200:
		inside._process(0.05)
	_check(is_equal_approx(purse - em.money, 9000.0) and inside._heads["cap"].size() == 6 and inside.test.heads("cap") == 6, "six crowners, tried out at once: %s" % inside._hint.text)
	for i in 5:
		inside._set_heads("cap", -1)
	_check(is_equal_approx(purse, em.money), "and given back")
	inside._buy("jet", false)
	inside._close()
	await _wait(2)
	_check(panel.visible and is_equal_approx(bot.own_art().sim.align()["pitch"], 61.0), "back at the line, lined up")

	# ── A packing table the player builds ──
	var cash: float = em.money
	panel.pick("packer")
	panel._set_kind("packer", LineSim.CELL)
	panel._build_table()
	await _wait(2)
	var table = host.get_node("PackCellMenu")
	table._process(0.5)             # however short the frames are
	_check(not panel.visible and "carrier" in table._hint.text, "an empty table: %s" % table._hint.text)
	table._example()
	_check(is_equal_approx(cash - em.money, float(PackCell.price(table.cell().cell))), "the parts are paid for: $%d" % (cash - em.money))
	for i in 600:
		table._process(0.1)
	_check(int(table.test.live["sixes"]) > 10 and int(table.cell().live["sixes"]) == 0, "tried out with spare ones: %d sixes" % table.test.live["sixes"])
	table.press(Vector2i(5, 5))
	table.move(table.picked, Vector2i(1, 0))
	_check(PackCell.at(table.cell().part(table.picked)) == Vector2i(6, 5) and table.cell().cell["rules"].size() == 3, "a part moved, the rules kept")
	table.put("plate", Vector2i(6, 5))
	_check("already" in table._msg.text, "no room: %s" % table._msg.text)
	var left: float = em.money
	em.money = 0.0
	table.put("pusher", Vector2i(5, 0))
	_check(table.cell().parts("pusher").size() == 1 and "afford" in table._msg.text, "can't afford another pusher")
	em.money = left
	table._board.grab_focus()
	for key in [KEY_RIGHT, KEY_DOWN, KEY_ENTER]:
		var e := InputEventKey.new()
		e.physical_keycode = key
		e.pressed = true
		table._board.gui_input.emit(e)
	_check(table.cursor == Vector2i(1, 4) and table.cell().part(table.picked)["k"] == "pusher", "the table works without a mouse: at %s, %s" % [table.cursor, table.cell().name_of(table.picked)])
	table._close()
	await _wait(2)
	_check(panel.visible, "back at the line")
	panel._close()
	await _wait(2)
	bot._run.stop("test")
	out2.global_position += Vector2(0, 700)
	bot._release_slot(bot._seated_slot(out2))
	empties.cargo_var = "empty_bottles_bulk"
	empties.cargo_qty = 600
	var out3 = _pallet(host, bot.global_position + bot._out_pad_offsets()[0])
	await _wait(4)
	bot._sync_pallets_to_run()
	_check(bot._run.start() == "", "running again")
	for i in 60:
		bot._run.tick_second(48.0)
	_check(out3.cargo_qty > 0 and int(bot.own["cell"]["live"]["sixes"]) > 0, "real cases off the player's own table: %d (%s)" % [out3.cargo_qty, bot.own_art().sim.hint()])
	bot._run.stop("test")

	# ── One belt again ──
	var was_len: float = bot.own_art().sim.length(0)
	b = OLB.start(bot, 0)
	await _wait(2)
	_click(b, Vector2(-360, -216))
	_click(b, Vector2(-168, -216))
	_check(_click(b, Vector2(0, 0)), "a longer first belt: %s" % b.why)
	await _wait(3)
	_check(bot.own_art().sim.length(0) > was_len and bot.is_own() and bot.own.has("packer"), "just that one changed")
	host.get_node("OwnLineMenu")._close()
	b = OLB.start(bot, 1)
	await _wait(2)
	b.stop()
	await _wait(3)
	_check(int(bot.own["belts"][1]["table"]) == 1 and bot._slots.size() == 2, "never mind: it stays as it was")

	# ── Saved ──
	var saved: Dictionary = JSON.parse_string(JSON.stringify(fm.get_save_data()))
	host.remove_child(bot)
	bot.free()
	fm.packaging_lines = saved["packaging_lines"]
	bot = _line("Bottler", 1)
	host.add_child(bot)
	await _wait(3)
	_check(bot.is_own() and bot.global_position == Vector2(1096, 724) and bot._run.sim != null, "it's still there after loading")
	_check(int(bot.own["levels"]["labeler"]) == 1 and bot._slots.size() == 2, "...as it was tuned")
	bot._run.sim.step(1.0)
	_check(PL.owned_tiers(self)[1] == 0 and bot.upgrade_block_reason(1) != "", "a bigger ready-made line has to wait: %s" % bot.upgrade_block_reason(1))

	# ── A ring filler instead ──
	bot._run.stop("test")
	bot.own["live"] = LineSim.blank_live()
	bot.own["cell"].erase("live")
	bot.show_own(bot.own)
	load("res://scripts/brewing/own_line_menu.gd").open(bot)
	await _wait(2)
	panel = host.get_node("OwnLineMenu")
	panel.pick("filler")
	var in_rows: int = OLB.price(bot.own)
	before = em.money
	panel._set_ring(true)
	var ring_costs: int = OLB.price(bot.own)
	_check(RingFiller.is_on(bot.own) and is_equal_approx(before - em.money, ring_costs - in_rows), "a ring filler, and money back for the old one: $%d %s" % [before - em.money, panel._msg.text])
	load("res://scripts/brewing/filler_close_up.gd").open(bot, panel)
	await _wait(2)
	var round_ = host.get_node("FillerCloseUp")
	round_.set_process(false)
	round_._more("valves", 6)
	round_._more("caps", 1)
	round_.test.rng.seed = 5
	_check(int(bot.own["ring"]["valves"]) == 18 and OLB.price(bot.own) - ring_costs == 7200, "more valves and a capper")
	for i in 300:
		round_._process(0.05)
	_check(round_._by_id.size() == round_._held(round_.test) and round_._held(round_.test) > 12, "%d of them going round" % round_._by_id.size())
	round_._controls["speed"].value = 40.0
	for i in 300:
		round_._process(0.05)
	_check("before they're full" in round_._hint.text and int(round_.test.live["rejects"]) > 0, "too fast: %s" % round_._hint.text)
	round_._controls["speed"].value = 13.0
	round_._close()
	await _wait(2)
	panel._set_ring(false)
	_check(OLB.price(bot.own) == in_rows and is_equal_approx(em.money, before), "back to rows, as they were")
	panel._set_ring(true)
	_check(int(bot.own["ring"]["valves"]) == 18, "the ring's settings are kept too")
	panel._close()
	await _wait(2)

	# ── Apart ──
	bot.own["live"] = LineSim.blank_live()
	bot.show_own(bot.own)
	before = em.money
	var paid: int = bot.own["paid"]
	bot.take_apart()
	await _wait(3)
	_check(not bot.is_own() and em.money - before == paid and paid > 0, "taken apart, all the money back ($%d of $%d)" % [em.money - before, paid])
	_check(bot._run.sim == null and bot._pieces.is_empty() and not fm.packaging_lines.values()[0].has("own"), "the ready-made line again")
	if vmm.is_moving:
		vmm.cancel_move()
	await _upright(host, other, beer)
	vmm.brewery_bounds_override = Rect2()
	print("[OWN] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)
