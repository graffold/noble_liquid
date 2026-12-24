# track_menu.gd — T (pad: right stick click) in the forest: what can you do with
# the ground you're standing on (TrailState walk-worn tracks)?
#   • gravel this worn track (gravel per step) — fast, never muddy, never regrows
#   • boardwalk it (oak planks per step) — same, on wooden planks
#   • cover your tracks — scatter brush, back to bent grass (10 min)
#   • pull up gravel / boardwalk under you
#   • build a path from anywhere (user 12-23): to a water source or a trail, or from a
#     marker to here. Its own page, with a Back button.
class_name TrackMenu
extends CanvasLayer

var pos: Vector2 = Vector2.ZERO
var _body: VBoxContainer
var _msg: Label
var _path_page := false

const STAGE_NAMES := ["Untouched grass", "Bent grass", "Trampled grass", "A worn dirt track", "A laid path"]

func _ts():
	return get_node_or_null("/root/TrailState")

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_right = 260; panel.offset_top = -230; panel.offset_bottom = 230
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Underfoot", 20, Color(0.9, 0.75, 0.45)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	v.add_child(_btn("Close", _close))
	_refresh()

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	if _path_page:
		_fill_paths()
		return
	var ts = _ts()
	var st: int = ts.stage_at(pos)
	var label: String = STAGE_NAMES[st]
	if st == 3 and ts.is_muddy():
		label += " (muddy after the rain — slow going)"
	if st == 4:
		label = "A %s path" % str(ts.surface.get(Trails.cell_key(Trails.cell_of(pos)), "gravel"))
	_body.add_child(_lbl(label + ".", 15, Color(0.88, 0.85, 0.78)))
	_body.add_child(_btn("Build a path…", _show_paths.bind(true)))
	# what the ground is (ForestGround, 12-02)
	if ForestGround.water_code(pos) != 0:
		_body.add_child(_lbl("You're in the creek: slow wading, and the water takes your tracks.", 12, Color(0.7, 0.82, 0.92)))
	else:
		var g: int = ForestGround.ground_at(pos)
		_body.add_child(_lbl("%s: %s" % [ForestGround.NAMES[g], ForestGround.BLURBS[g]], 12, Color(0.78, 0.84, 0.66)))
	var bank: Dictionary = ForestGround.bank_info(pos)
	if not bank.is_empty() and ForestGround.crossing_near(bank.point, ForestGround.CROSSING_GAP).is_empty():
		_body.add_child(_lbl("On the bank of %s. Build a way across:" % str(bank.name), 13, Color(0.75, 0.86, 0.95)))
		for kind in ["stones", "bridge"]:
			var k: String = kind
			var why_b: String = ForestGround.build_block_reason(pos, k)
			var nm: String = "Lay stepping stones" if k == "stones" else "Build a footbridge"
			var note: String = "  (underwater when it floods)" if k == "stones" else ""
			_body.add_child(_btn("%s (%s)%s" % [nm, ForestGround.build_cost_text(k), note],
					func(): _do(ForestGround.build_crossing(pos, k), "Done. There's a way across now."), why_b != ""))
			if why_b.begins_with("Need"):
				_body.add_child(_lbl(why_b, 11, Color(0.9, 0.55, 0.45)))
	if ForestGround.thicket_in_reach(pos) != Vector2i(-1, -1):
		_body.add_child(_btn("Clear the brambles (%d min). They grow back unless the way gets walked." % int(ForestGround.CLEAR_MINUTES),
				func(): _do(ForestGround.clear_thicket(pos), "Hacked a way through the brambles.")))
	if st < 3:
		_body.add_child(_lbl("Keep walking this way and it wears into a dirt track you can gravel. Tracks are clues — they lead people to what's at the end.", 12, Color(0.72, 0.7, 0.62)))
	if st == 3:
		var cells: int = ts.track_cells(pos).size()
		for kind in ["gravel", "boardwalk"]:
			var k: String = kind
			var why: String = ts.surface_block_reason(pos, k)
			var cost: String = "%d %s" % [cells, "gravel" if k == "gravel" else "oak wood"]
			_body.add_child(_btn("%s this track (%d steps · %s · %d min)" % ["Gravel" if k == "gravel" else "Boardwalk", cells, cost,
					int(cells * Trails.SURFACE_MINUTES_PER_CELL)], func(): _do(ts.surface_track(pos, k), "Done — %s laid along your track." % k), why != ""))
		var why2: String = ts.surface_block_reason(pos, "gravel")
		if why2 != "" and why2.begins_with("Need"):
			_body.add_child(_lbl(why2, 11, Color(0.9, 0.55, 0.45)))
	if st == 4:
		_body.add_child(_btn("Pull up the path here", func(): _do(ts.remove_surface(pos), "Pulled up.")))
	if st >= 1 and st <= 3 or not ts.snow_prints.is_empty():
		_body.add_child(_btn("Cover your tracks — scatter brush (%d min)" % int(Trails.COVER_MINUTES),
				func(): _do(ts.cover_tracks(pos), "Brushed over. Nobody'd know you came this way.")))
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_body)

func _show_paths(on: bool) -> void:
	_path_page = on
	_msg.text = ""
	_refresh()

func _fill_paths() -> void:
	var ts = _ts()
	var inv = get_node_or_null("/root/CraftingInventory")
	_body.add_child(_lbl("Paths find their own way round the trees. You have %d gravel and %d oak wood." % [
			int(inv.get_count("gravel")) if inv else 0, int(inv.get_count("oak_wood")) if inv else 0], 12, Color(0.78, 0.84, 0.66)))
	if ts.path_marker == Vector2.INF:
		_body.add_child(_btn("Start a path here (put down a marker)", func():
			ts.set_path_marker(pos)
			_close()))
	else:
		_path_btn("Build the path from your marker to here", ts.plan_path_from_marker(pos))
		_body.add_child(_btn("Take up the marker", func(): ts.set_path_marker(Vector2.INF); _refresh()))
	_body.add_child(_lbl("Or straight from the brewery to:", 13, Color(0.88, 0.85, 0.78)))
	for w in Trails.SPRINGS:
		if ts.spring_linked(w):
			_body.add_child(_lbl("✓ %s" % str(Trails.SPRINGS[w].name), 12, Color(0.6, 0.9, 0.6)))
		elif not bool(ts.piped.get(w, false)):
			_path_btn("%s, %s water" % [Trails.SPRINGS[w].name, Waters.water_name(w)], ts.plan_path_to_spring(w))
	for t in Trails.TRAIL_ORDER:
		if ts.is_connected_trail(t):
			continue
		var id: String = t
		var why: String = ts.connect_block_reason(id)
		_body.add_child(_btn("%s (%s · %s)" % [Trails.trail_name(id), ts.connect_cost_text(id), Trails.minutes_text(float(Trails.TRAILS[id].connect_minutes))],
				func(): _do(ts.connect_trail(id), "Path built."), why != ""))
	if ts._path_at(pos) >= 0:
		var stays: String = ts.remove_path_block_reason(pos)
		_body.add_child(_btn("Pull up the path here (the gravel comes back)" if stays == "" else stays,
				func(): _do(ts.remove_path(pos), "Pulled up."), stays != ""))
	_body.add_child(_btn("Back", _show_paths.bind(false)))
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_body)

func _path_btn(what: String, plan: Dictionary) -> void:
	var ts = _ts()
	var priced: bool = plan.has("pts") and not plan.pts.is_empty()
	_body.add_child(_btn("%s (%s · %s)" % [what, Trails.path_cost_text(plan), Trails.minutes_text(plan.minutes)] if priced else what,
			func(): _do(ts.build_path(plan), "Path built."), str(plan.why) != ""))
	if str(plan.why) != "":
		_body.add_child(_lbl(str(plan.why), 11, Color(0.9, 0.55, 0.45)))

func _do(err: String, ok_text: String) -> void:
	_msg.text = err if err != "" else ok_text
	_refresh()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("track_menu"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 32)
	b.disabled = disabled
	b.pressed.connect(cb)
	return b
