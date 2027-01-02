# own_line_menu.gd — set up a line the player laid out: its machines, their parts and every belt.
#   OwnLineMenu.open(line)
# The whole line runs along the top, pulled out straight, with a speed for each belt. Click a
# machine or a belt to see it close up and change it. The line keeps running while this is open
# (the rest of the game waits), so the player sees at once where the bottles pile up.
class_name OwnLineMenu
extends CanvasLayer

const PARTS := ["unload", "belt0", "filler", "belt1", "labeler", "belt2", "packer"]
const BELT_NAMES := ["Pallet to filler", "Filler to labeler", "Labeler to packing"]
const STATES := ["working", "waiting", "backed up", "needs a hand"]
const STRIP := Vector2(1200, 186)
const CLOSE := Vector2(590, 284)

var line: PackagingLine
var picked := "filler"
var _ways := false                 # the list of ways down, in place of the first belt's settings
var _strip: Control
var _strip_art: OwnLineArt         # the whole line, pulled out straight
var _close_view: Control
var _close_art: OwnLineArt         # what's picked, close up
var _tabs: Dictionary = {}         # part → its button
var _notes: Dictionary = {}        # part → the line of text under it
var _speeds: Array[HSlider] = []
var _side: VBoxContainer
var _side_title: Label
var _live: Array[Callable] = []    # keeps the side's words up to date
var _rate: Label
var _hint: Label
var _msg: Label
var _run_btn: Button
var _ahead_btn: Button

static func open(pl: PackagingLine) -> OwnLineMenu:
	var scene := pl.get_tree().current_scene
	if not pl.is_own() or scene == null or scene.get_node_or_null("OwnLineMenu") != null:
		return null
	var m := OwnLineMenu.new()
	m.name = "OwnLineMenu"
	m.line = pl
	scene.add_child(m)
	return m

func _sim() -> LineSim:
	return line.own_art().sim

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_node("/root/MenuStack").push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -626; panel.offset_right = 626
	panel.offset_top = -350; panel.offset_bottom = 350
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	panel.add_child(v)
	var h := _row(v)
	_label(h, "Your %s line" % ("bottling" if _sim().is_bottle else "canning"), 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_tabs["crew"] = _button(h, "", pick.bind("crew"))
	_tabs["crew"].size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_tabs["crew"].custom_minimum_size.x = 330
	_rate = _label(h, "", 15)
	_rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_strip = _view(v, STRIP, _on_strip_input)
	_strip_art = _new_art(_strip)
	_build_tabs(v)
	h = _row(v)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	_close_view = _view(h, CLOSE, Callable())
	_close_art = _new_art(_close_view)
	_build_side(h)
	_hint = _label(v, "", 14, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 40
	_build_buttons(v)
	_relay()
	pick("filler")
	(_tabs["filler"] as Button).grab_focus.call_deferred()

func _view(to: Control, size: Vector2, on_input: Callable) -> Control:
	var c := Control.new()
	c.custom_minimum_size = size
	c.clip_contents = true
	if on_input.is_valid():
		c.gui_input.connect(on_input)
	to.add_child(c)
	var back := ColorRect.new()
	back.color = Color("3b2a18")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(back)
	return c

func _new_art(to: Control) -> OwnLineArt:
	var art := OwnLineArt.new()
	to.add_child(art)
	return art

## Each machine and belt, in order: what it's doing, and the belts' speeds.
func _build_tabs(v: Control) -> void:
	var h := _row(v)
	for p: String in PARTS:
		var col := VBoxContainer.new()
		col.custom_minimum_size.x = 160
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		h.add_child(col)
		_tabs[p] = _button(col, "", pick.bind(p))
		_notes[p] = _label(col, "", 12, NLStyle.CHALK_SOFT)
		_notes[p].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if p.begins_with("belt"):
			var i := int(p.right(1))
			var s := _slider(col, LineSim.SPEED_MIN, LineSim.SPEED_MAX, 5.0, func(x: float) -> void: _sim().belt(i)["speed"] = x)
			s.tooltip_text = "This belt's speed"
			_speeds.append(s)

func _build_side(h: Control) -> void:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	h.add_child(v)
	_side_title = _label(v, "", 17, NLStyle.GOLD)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	v.add_child(scroll)
	_side = VBoxContainer.new()
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.add_theme_constant_override("separation", 4)
	scroll.add_child(_side)
	_msg = _label(v, "", 13, NLStyle.GOLD)

func _build_buttons(v: Control) -> void:
	var h := _row(v)
	_run_btn = _button(h, "", _start_stop)
	_ahead_btn = _button(h, "Fill the first belt, then start", _get_ahead)
	_button(h, "What next?", _what_next).tooltip_text = "Small steps to a better line, and what every part is good and bad at"
	_button(h, "Change layout", _edit.bind(-1))
	_button(h, "Take it apart", _take_apart)
	_button(h, "Close", _close)

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _row(to: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	to.add_child(h)
	return h

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 30)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		_msg.text = ""
		action.call()
		if not is_queued_for_deletion():
			_refresh())
	to.add_child(b)
	return b

func _slider(to: Control, from: float, upto: float, step: float, set_it: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = from
	s.max_value = upto
	s.step = step
	s.custom_minimum_size = Vector2(120, 20)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(x: float) -> void:
		set_it.call(x)
		_settled())
	to.add_child(s)
	return s

# ── What's picked ─────────────────────────────────────────────────

func pick(p: String) -> void:
	picked = p
	_ways = false
	_fill_side()
	_relay()
	_refresh()

func _belt_at() -> int:
	return int(picked.right(1)) if picked.begins_with("belt") else -1

func _fill_side() -> void:
	for c in _side.get_children():
		_side.remove_child(c)
		c.queue_free()
	_live.clear()
	if _ways:
		_side_title.text = "Ways down from the pallet"
		_ways_side()
	elif _belt_at() >= 0:
		_side_title.text = "%s belt" % BELT_NAMES[_belt_at()]
		_belt_side(_belt_at())
	elif picked == "crew":
		_side_title.text = "Who does what"
		_crew_side()
	else:
		_side_title.text = LineSim.NAMES[picked]
		if picked in ["filler", "labeler"]:
			var stock := _label(_side, "", 13, NLStyle.MINT)
			_live.append(func() -> void:
				stock.text = LineStock.words(_sim(), picked)
				stock.visible = stock.text != ""
				stock.add_theme_color_override("font_color", NLStyle.PEACH if LineStock.left(_sim(), picked) < LineStock.LOW else NLStyle.MINT))
			_supply_row(SupplyRack.kind_of(_sim(), "caps" if picked == "filler" else "labels"))
		if picked == "labeler":
			var roller := _button(_side, "", _toggle_roller)
			_label(_side, "The next roll is put on this while the labeler runs, and swapped in with hardly a stop.", 12, NLStyle.CHALK_SOFT)
			_live.append(func() -> void:
				roller.disabled = not _sim().kind("labeler").has("roll")
				roller.text = "Take off the spare roller" if line.own.get("roller", false) else "Fit a spare roller  $%d" % LineStock.ROLLER_PRICE)
		if picked == "filler":
			var r := _row(_side)
			for ring: bool in [false, true]:
				var b := _button(r, "", _set_ring.bind(ring))
				_live.append(func() -> void:
					b.text = "%s%s" % ["Ring filler" if ring else "Filler in rows", "  (fitted)" if ring == RingFiller.is_on(line.own) else ("  $%d" % RingFiller.PRICE if ring else "")]
					b.modulate.a = 1.0 if ring == RingFiller.is_on(line.own) else 0.7)
			if RingFiller.is_on(line.own):
				_button(_side, "Look inside and set it up", func() -> void: FillerCloseUp.open(line, self))
				_label(_side, "Bottles never stop: they're purged and filled going round, and a star wheel hands them to the cappers. It turns on one motor and is always lined up, but it needs a steady line around it.".replace("Bottles", _sim().thing().capitalize()), 13, NLStyle.CHALK_SOFT)
				var words := _label(_side, "", 14)
				_live.append(func() -> void:
					var own_ring: Dictionary = line.own["ring"]
					words.text = "%d valves, %d cappers, %.0f turns a minute\nup to %.0f a min" % [own_ring["valves"], own_ring["caps"], own_ring["speed"], _sim().per_minute(_sim().top_speed("filler"))])
			else:
				_button(_side, "Look inside and line them up", func() -> void: FillerCloseUp.open(line, self))
				for h: String in LineSim.HEADS:
					_heads_side(h)
		else:
			var kinds := range(LineSim.LEVELS[picked].size())
			kinds.sort_custom(func(a: int, b: int) -> bool: return LineSim.LEVELS[picked][a]["price"] < LineSim.LEVELS[picked][b]["price"])
			for n: int in kinds:
				_kind_side(picked, n)
		if picked == "packer" and _sim().own_cell():
			var build := _button(_side, "Build the packing table", _build_table)
			_side.move_child(build, 0)
		if picked == "packer":
			var arm := _button(_side, "", _toggle_stacker)
			_label(_side, "Lifts finished cases onto the pallet, twelve at a time, so nobody has to.", 12, NLStyle.CHALK_SOFT)
			_live.append(func() -> void: arm.text = "Take off the stacking arm" if line.own.get("stacker", false) else "Fit a stacking arm  $%d" % LineSim.STACKER_PRICE)
		if _stands_up(picked):
			_button(_side, "Work from the other side", _swap_side.bind(picked))

## Runs up or down the screen, so its tall side can be on the left or the right.
func _stands_up(m: String) -> bool:
	return (OwnLineArt.face(line.own) if m == "filler" else OwnLineArt.way(line.own[m])).y != 0.0 and m != "unload"

func _swap_side(m: String) -> void:
	if not line.own.has("swap"):
		line.own["swap"] = {}
	line.own["swap"][m] = not line.own["swap"].get(m, false)
	_settled()

const SHORT_JOBS := {"unload": "Unload", "filler": "Fill", "labeler": "Label", "packer": "Pack", "empties": "Empties", "cases": "Cold room", "samples": "Lab"}

## Everyone on the line: who they are, and which jobs they look after.
func _crew_side() -> void:
	var top := _label(_side, "", 13)
	for n: int in line.own["crew"].size():
		var r := _row(_side)
		var who := _button(r, "", _next_hand.bind(n))
		who.tooltip_text = "Pick someone else: a hired hand, or one of your staff"
		for st: String in ["normal", "hover", "pressed", "focus"]:
			who.add_theme_color_override("font_%scolor" % ("" if st == "normal" else st + "_"), OwnLineArt.SHIRTS[n % 4].lightened(0.45))
		var how := _label(r, "", 12, NLStyle.CHALK_SOFT)
		var helps := _button(r, "", _toggle_help.bind(n))
		helps.tooltip_text = "When their own work is quiet, they help with anything inside their ring"
		var boss := _button(r, "", _toggle_lead.bind(n))
		boss.tooltip_text = "No post of their own: goes wherever help is needed most, moves pallets and takes samples to the lab"
		var drive := _button(r, "", _toggle_driver.bind(n))
		drive.tooltip_text = "Only moves pallets, with a forklift: empties in, full cases to the cold room. Much quicker than on foot. $%d an hour" % LineSim.DRIVER_PAY
		for b: Button in [helps, boss, drive]:
			b.add_theme_font_size_override("font_size", 12)
			b.size_flags_stretch_ratio = 0.7
		r = _row(_side)
		for m: String in LineSim.JOBS:
			var b := _button(r, SHORT_JOBS[m], _give_job.bind(m, n))
			b.add_theme_font_size_override("font_size", 12)
			_live.append(func() -> void:
				var mine: bool = n in _sim().who_does(m)
				var far := mine and _sim().too_far(n, m)
				b.modulate = Color("ffb09a") if far else Color(1, 1, 1, 1.0 if mine else 0.5)
				b.text = "%s: far" % SHORT_JOBS[m] if far else ("✓ " if mine else "") + str(SHORT_JOBS[m])
				b.tooltip_text = "Too far from their main job, so they never get there" if far else "")
		_live.append(func() -> void:
			var p := _sim().person(n)
			who.text = "%d. %s" % [n + 1, _hand_name(n)]
			how.text = "%d%% busy, %d%% walking" % [roundi(float(p["did"]) * 100.0), roundi(float(p["went"]) * 100.0)]
			if str(p["away"]) != "":
				how.text = {"empties": "Bringing empties", "cases": "Off to the cold room", "samples": "Off to the lab", "caps": "Getting %s" % LineStock.cap_name(_sim()), "labels": "Getting labels"}[p["away"]]
			var home := _sim().main_job(n)
			if home != "":
				how.text += "\n%s: can go %d steps" % [SHORT_JOBS[home], LineSim.steps(_sim().ring(home))]
			var leads := _sim().lead() == n
			var drives := _sim().driver() == n
			helps.disabled = leads or drives
			drive.text = ("✓ " if drives else "") + "Forklift"
			helps.text = ("✓ " if _sim().helps(n) and not leads else "") + "Helps nearby"
			boss.text = ("✓ " if leads else "") + "Shift lead")
	var r := _row(_side)
	var more := _button(r, "Add a person", _crew_size.bind(1))
	var less := _button(r, "One fewer", _crew_size.bind(-1))
	var help := _button(r, "", _call_helper)
	help.tooltip_text = "Someone from the brewery helps wherever it's needed most"
	_label(_side, "The rings show how far each person can go from their main job. Constant work keeps them close. Checking now and then lets them roam, so a machine that does more by itself makes the ring bigger. A shift lead has no ring.", 12, NLStyle.CHALK_SOFT)
	_label(_side, "Jobs can be shared. With nobody on empties or the cold room, you bring the pallets yourself. Whoever fills gets more %s, and whoever labels gets more labels. Your own staff see it running low and get ahead first; a hired hand notices late. Samples to the lab keep the fill heads right." % LineStock.cap_name(_sim()), 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void:
		var s := _sim()
		var pay: float = line._run.pay_rate()
		top.text = "There's about %.1f people's work here at full speed, before any walking. You have %d%s." % [s.work(), line.own["crew"].size(), ", for $%d an hour while it runs" % pay if pay > 0.0 else ""]
		for what: String in line.trip_problem:
			if not what.ends_with("_again") and not s.who_does(what).is_empty():
				top.text += " " + str(line.trip_problem[what])
		more.disabled = line.own["crew"].size() >= LineSim.MOST_PEOPLE
		less.disabled = line.own["crew"].size() <= 1
		help.disabled = float(s.live["helper"]) > 0.0 or not line._run.is_running
		help.text = "Helping out now" if float(s.live["helper"]) > 0.0 else "10 min of help $%d" % int(LineSim.HELPER_PAY))

func _hand_name(n: int) -> String:
	var id := str(line.own["crew"][n])
	var e: Employee = get_node("/root/StaffRoster").get_employee(id) if id != "" else null
	return e.employee_name if e != null else "Hired hand"

## The next one who could do it: a hired hand, then each of your staff who isn't on a line already.
func _next_hand(n: int) -> void:
	var taken: Array = line.own["crew"].duplicate()
	for pl: Node in get_tree().get_nodes_in_group("packaging_lines"):
		if pl != line and pl is PackagingLine and pl.is_own():
			taken.append_array(pl.own["crew"])
	var free: Array = [""]
	for e: Employee in get_node("/root/StaffRoster").all_employees():
		if not e.id in taken or e.id == line.own["crew"][n]:
			free.append(e.id)
	if free.size() == 1:
		_msg.text = "None of your staff are free. You can hire more from the office."
	line.own["crew"][n] = free[(free.find(line.own["crew"][n]) + 1) % free.size()]
	line._run.meet_crew()

func _call_helper() -> void:
	if get_node("/root/EconomyManager").spend_money(LineSim.HELPER_PAY):
		_sim().call_helper()
	else:
		_msg.text = "You can't afford that yet."

func _toggle_stacker() -> void:
	var flip := func() -> void: line.own["stacker"] = not line.own.get("stacker", false)
	_pay(flip, flip)

## Fill the first belt while the filler waits, so whoever unloads starts well ahead.
func _get_ahead() -> void:
	_sim().live["prep"] = true
	_start_stop()

func _give_job(m: String, n: int) -> void:
	_sim().give_job(m, n)
	_settled()

func _toggle_help(n: int) -> void:
	_sim().toggle_help(n)
	_settled()

func _toggle_driver(n: int) -> void:
	_sim().toggle_driver(n)
	_settled()

## Boxes on the supply rack for this machine, and ordering more.
func _supply_row(k: String) -> void:
	var r := _row(_side)
	var n := _label(r, "", 13)
	var order := _button(r, "Order a box  $%d" % SupplyRack.KINDS[k]["price"], func() -> void: _msg.text = SupplyRack.order(k))
	var auto := _button(r, "", SupplyRack.toggle_auto.bind(k))
	_live.append(func() -> void:
		SupplyRackMenu.count_on(n, k)
		auto.text = SupplyRackMenu.auto_text(k)
		for c: Control in [n, order, auto]:
			c.visible = picked == "filler" or _sim().kind("labeler").has("roll"))

func _toggle_roller() -> void:
	var flip := func() -> void:
		line.own["roller"] = not line.own.get("roller", false)
		if not line.own["roller"]:
			LineStock.take_off(_sim())
	_pay(flip, flip)

func _toggle_lead(n: int) -> void:
	_sim().toggle_lead(n)
	_settled()

func _crew_size(by: int) -> void:
	if by > 0:
		_sim().add_person()
	else:
		_sim().drop_person()
	line._run.meet_crew()
	_fill_side()
	_settled()

## One kind of head on the filler: how many, and what they can do.
func _heads_side(h: String) -> void:
	var r := _row(_side)
	var words := _label(r, "", 14)
	var less := _button(r, "–", _set_heads.bind(h, -1))
	var count := _label(r, "", 18)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	count.custom_minimum_size.x = 34
	var more := _button(r, "", _set_heads.bind(h, 1))
	for b: Button in [less, more]:
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
	less.custom_minimum_size.x = 40
	more.custom_minimum_size.x = 96
	less.tooltip_text = "Take one off"
	var about := _label(_side, "", 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void:
		var s := _sim()
		var n := s.heads(h)
		var air := float(s.live.get("cap_air", 0.0)) if h == "cap" else 0.0
		var stale := float(s.live.get("wait_air", 0.0)) if h == "purge" else 0.0
		about.text = LineSim.HEADS[h]["about"] if air < 0.08 else "Not all are closed on foam, so about %d%% keep air in. Look inside to see it." % roundi(air * 100.0)
		if stale > 0.08:
			about.text = "Purged ones wait too long for beer, so about %d%% of the CO2 gets out again. Look inside to see it." % roundi(stale * 100.0)
		words.text = "%s\nup to %.0f a min" % [s.head_name(h), s.per_minute(s.head_speed(h))]
		words.add_theme_color_override("font_color", NLStyle.GOLD if h == s.slowest_heads() else NLStyle.CHALK)
		count.text = str(n)
		less.disabled = n <= 1
		more.disabled = n >= int(LineSim.HEADS[h]["max"])
		more.text = "+  $%d" % LineSim.HEADS[h]["price"] if n >= int(LineSim.HEADS[h]["start"]) else "+")

## The other kind of filler. What's in the old one goes with it, like when a line is taken apart.
func _set_ring(on: bool) -> void:
	if on == RingFiller.is_on(line.own):
		return
	if line._run.is_running or _sim().has_beer():
		_msg.text = "Let the line run itself empty and stop it first."
		return
	var was: Variant = line.own.get("ring")
	var ring: Dictionary = RingFiller.fresh() if was == null else was.duplicate()
	ring["on"] = on
	line.own["ring"] = ring
	if not OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		if was == null:
			line.own.erase("ring")
		else:
			line.own["ring"] = was
		_msg.text = "You can't afford that yet."
		return
	_sim().live["heads"] = {}
	_sim().live.erase("ring")
	for k: String in ["waste", "air", "cap_air", "wait_air", "slip"]:
		_sim().live[k] = 0.0
	_settled()
	_fill_side()

func _set_heads(h: String, by: int) -> void:
	var n := _sim().heads(h)
	_pay(_sim().set_heads.bind(h, n + by), _sim().set_heads.bind(h, n))

## One kind of machine that could stand here.
func _kind_side(m: String, n: int) -> void:
	var k: Dictionary = LineSim.LEVELS[m][n]
	var b := _button(_side, "", _set_kind.bind(m, n))
	_label(_side, k["about"], 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void:
		var mine := _sim().level(m) == n
		var cost: int = k["price"] + (PackCell.price(_table()) if m == "packer" and n == LineSim.CELL else 0)
		b.text = "%s  %s" % [k["name"], "(fitted)" if mine else _price(cost)]
		b.modulate.a = 1.0 if mine else 0.75)

func _table() -> Dictionary:
	return line.own.get("cell", {})

func _price(n: int) -> String:
	return "$%d" % n if n > 0 else "free"

func _set_kind(m: String, n: int) -> void:
	_pay(_sim().set_level.bind(m, n), _sim().set_level.bind(m, _sim().level(m)))
	if m == "packer":
		_fill_side()

func _what_next() -> void:
	LineLessonMenu.open(line, self)

## Back from there, with something to look at (LineLesson's `go`).
func go_to(where: String) -> void:
	match where:
		"inside":
			pick("filler")
			FillerCloseUp.open(line, self)
		"ways":
			pick("belt0")
			_show_ways(true)
		"layout":
			_edit(-1)
		_:
			pick(where)
			(_tabs[where] as Button).grab_focus()

func _build_table() -> void:
	PackCellMenu.open(line, self)

func back_from_table(part := "packer") -> void:
	_settled()
	(_tabs[part] as Button).grab_focus()

func _belt_side(i: int) -> void:
	var words := _label(_side, "", 14)
	var r := _row(_side)
	for n in range(1, LineSim.WIDE + 1):
		var b := _button(r, "%d wide" % n, _set_across.bind(i, n))
		_live.append(func() -> void: b.modulate.a = 1.0 if _sim().across(i) == n else 0.55)
	r = _row(_side)
	var angle := _label(r, "", 14)
	var rail := _slider(r, LineSim.RAIL_MIN, LineSim.RAIL_MAX, 1.0, func(x: float) -> void: _sim().belt(i)["rail"] = x)
	_label(_side, "A sharper angle leaves more room for a queue, but past %d° they can jam." % int(LineSim.SAFE_RAIL), 12, NLStyle.CHALK_SOFT)
	var eye := _button(_side, "", _toggle_eye.bind(i))
	_label(_side, "Sees the queue and slows the belt just before it, so a fast belt doesn't knock any over.", 12, NLStyle.CHALK_SOFT)
	if i == 0:
		var way := _button(_side, "", _show_ways.bind(true))
		_live.append(func() -> void: way.text = "Way down from the pallet: %s" % _sim().drop()["name"])
	_button(_side, "Lay this belt again", _edit.bind(i))
	_live.append(func() -> void:
		var s := _sim()
		words.text = "Holds up to %d %s. Speed %d." % [s.capacity(i), s.thing(), int(s.belt(i)["speed"])]
		if i == 0 and not s.has_drop():
			words.text += " Slopes %d°." % roundi(s.slope())
		angle.text = "Railings close in at %d°" % int(s.belt(i)["rail"])
		angle.modulate.a = 1.0 if s.across(i) > 1 else 0.45
		rail.editable = s.across(i) > 1
		rail.set_value_no_signal(float(s.belt(i)["rail"]))
		eye.text = "Take off the queue sensor" if s.belt(i).get("eye", false) else "Fit a queue sensor  $%d" % LineSim.EYE_PRICE)

func _set_across(i: int, n: int) -> void:
	_sim().belt(i)["across"] = n
	_settled()

func _toggle_eye(i: int) -> void:
	var flip := func() -> void: _sim().belt(i)["eye"] = not _sim().belt(i).get("eye", false)
	_pay(flip, flip)

## Every way of getting them down from the pallet, with what it's good and bad at.
func _ways_side() -> void:
	_button(_side, "Back to the belt", _show_ways.bind(false))
	for key: String in LineSim.DROPS:
		var b := _button(_side, "", _set_drop.bind(key))
		_label(_side, LineSim.DROPS[key]["about"], 12, NLStyle.CHALK_SOFT)
		_live.append(func() -> void:
			var mine := key == _sim().drop_key()
			b.text = "%s  %s" % [LineSim.DROPS[key]["name"], "(fitted)" if mine else _price(LineSim.DROPS[key]["price"])]
			b.modulate.a = 1.0 if mine else 0.75)

func _show_ways(on: bool) -> void:
	_ways = on
	_fill_side()
	_refresh()
	get_node("/root/MenuStack").focus_first_control(_side)

func _set_drop(key: String) -> void:
	if key != _sim().drop_key():
		_pay(_sim().set_drop.bind(key), _sim().set_drop.bind(_sim().drop_key()))

# ── Changing it ───────────────────────────────────────────────────

func _pay(change: Callable, undo: Callable) -> void:
	change.call()
	if OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		_settled()
	else:
		undo.call()
		_msg.text = "You can't afford that yet."

## Something changed, so what went wrong before doesn't count any more.
func _settled() -> void:
	_sim().live["falls"] = 0
	_sim().live["jams"] = 0
	_sim().live["ran"] = 0.0
	line.own_art().relay()
	_relay()
	_refresh()

func _start_stop() -> void:
	if line._run.is_running:
		line._run.stop("Player stopped.")
	else:
		line._try_start()

func _edit(belt: int) -> void:
	if line._run.is_running:
		_msg.text = "Stop the line first."
		return
	_close()
	OwnLineBuilder.start(line, belt)

func _take_apart() -> void:
	if line._run.is_running:
		_msg.text = "Stop the line first."
	elif _sim().has_beer():
		_msg.text = "There's still beer on the line. Let it run itself empty first."
	else:
		_close()
		line.take_apart()

# ── The pictures ──────────────────────────────────────────────────

## The same line pulled out straight. What's on it is shared, so it shows just what the real one does.
func _relay() -> void:
	var s := _sim()
	var own := OwnLineArt.straight(line.own, s, OwnLineArt.half_filler(line.line_type_export))
	for art: OwnLineArt in [_strip_art, _close_art]:
		art.show_line(line.line_type_export, s if art == _close_art and picked == "crew" else LineSim.new(own, s.is_bottle))
		if not line.own_art()._design.is_empty():
			art.set_beer_design(line.own_art()._design)
	var all := _span("unload").merge(_span("packer"))
	var z := minf(STRIP.x / (all.size.x + 30.0), 1.05)
	_strip_art.scale = Vector2(z, z)
	_strip_art.position = Vector2(STRIP.x * 0.5 - all.get_center().x * z, STRIP.y * 0.5 + 36.0 * z)
	_aim()

## The part of the straight line `p` takes up.
func _span(p: String) -> Rect2:
	var own := _strip_art.sim.own
	if p.begins_with("belt"):
		var pts := _strip_art.sim.points(int(p.right(1)))
		return Rect2(pts[0].x + (OwnLineArt.HALF if p == "belt0" else 0.0), -114, pts[pts.size() - 1].x - pts[0].x, 146)
	if p == "filler":
		return Rect2(-_strip_art.half, -114, _strip_art.half * 2.0, 146)
	return Rect2(OwnLineArt.spot(own[p]).x - OwnLineArt.HALF, -114, OwnLineArt.HALF * 2.0, 146)

func _aim() -> void:
	if _strip_art.sim == null:
		return
	_strip_art.show_people = false
	_close_art.show_people = picked == "crew"
	_close_art.show_rings = picked == "crew"
	_close_art.bench = picked == "filler"
	if picked == "crew":                     # the real one, from above
		var all := OwnLineArt.filler_box(line.own, _close_art.half)
		for f: Array in OwnLineArt.floor_of(line.own, 0):
			all = all.merge(f[1])
		all = all.grow_individual(10, 100, 10, 30)
		var z := minf(minf(CLOSE.x / all.size.x, CLOSE.y / all.size.y), 1.4)
		_close_art.scale = Vector2(z, z)
		_close_art.position = CLOSE * 0.5 - all.get_center() * z
		return
	if _close_art.bench:
		var z := minf(CLOSE.x / (_close_art.bench_width() + 44.0), 2.5)
		_close_art.scale = Vector2(z, z)
		_close_art.position = Vector2(CLOSE.x * 0.5, CLOSE.y * 0.5 + 58.0 * z)
		return
	var r := _span(picked)
	var z := clampf(CLOSE.x / (r.size.x + 50.0), 0.6, 2.0)
	_close_art.scale = Vector2(z, z)
	_close_art.position = Vector2(CLOSE.x * 0.5 - r.get_center().x * z, CLOSE.y * 0.5 + 36.0 * z)

func _on_strip_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var x: float = (e.position.x - _strip_art.position.x) / _strip_art.scale.x
		for p: String in PARTS:
			var r := _span(p)
			if x >= r.position.x and x < r.end.x:
				pick(p)
				(_tabs[p] as Button).grab_focus()
				return

# ── Each frame ────────────────────────────────────────────────────

func _process(_d: float) -> void:
	if is_instance_valid(line) and line.is_own():
		_refresh()

func _refresh() -> void:
	var s := _sim()
	var on: bool = line._run.is_running
	_strip_art.running = on
	_close_art.running = on
	_strip_art.glow = _belt_at()
	_strip_art.mark = _span(picked) if _belt_at() < 0 and picked != "crew" else Rect2()
	_tabs["crew"].text = "People: %d, %d%% busy" % [line.own["crew"].size(), _busy()] if on else "People: %d" % line.own["crew"].size()
	_tabs["crew"].modulate.a = 1.0 if picked == "crew" else 0.7
	_rate.text = "%.0f %s a minute lately" % [s.per_minute(s.live["rate"]), s.thing()] if on else "Stopped"
	for p: String in PARTS:
		_refresh_tab(p, s, on)
	for i in 3:
		_speeds[i].set_value_no_signal(float(s.belt(i)["speed"]))
	for c in _live:
		c.call()
	_hint.text = s.hint() if on else "Start the line and watch where %s pile up. That's just before the bottleneck." % s.thing()
	_ahead_btn.disabled = on
	if on and s.live["prep"]:
		_hint.text = "Getting ahead: the filler waits until the first belt is full. Anyone who does unloading helps."
	_run_btn.text = "Stop the line" if on else "Start the line"

func _busy() -> int:
	var all := 0.0
	for n in _sim().people():
		all += float(_sim().person(n)["did"]) + float(_sim().person(n)["went"])
	return roundi(all * 100.0 / _sim().people())

func _refresh_tab(p: String, s: LineSim, on: bool) -> void:
	var tab: Button = _tabs[p]
	var note: Label = _notes[p]
	tab.modulate.a = 1.0 if p == picked else 0.7
	var slow := false
	if p.begins_with("belt"):
		var i := int(p.right(1))
		tab.text = ["1st belt", "2nd belt", "3rd belt"][i]
		note.text = "Speed %d, %d of %d on it" % [int(s.belt(i)["speed"]), s.on_belt(i).size() + s.on_table(i), s.capacity(i)]
		slow = i == 0 and s.drop_is_slowest()
	else:
		tab.text = LineSim.NAMES[p]
		note.text = "Up to %.0f a min" % s.per_minute(s.top_speed(p))
		if on:
			note.text += "\n%s, %d%% busy" % [STATES[int(s.live.get("now_" + p, LineSim.WAITING))], roundi(s.share(p, LineSim.BUSY) * 100.0)]
		slow = p == s.slowest() and not s.drop_is_slowest()
	note.add_theme_color_override("font_color", NLStyle.GOLD if slow else NLStyle.CHALK_SOFT)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _ways:
			_show_ways(false)
		else:
			_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	line._store_tier_state()
	get_node("/root/MenuStack").pop()
	queue_free()
