# water_station.gd — the brewery's Water Station (movable fixture "WaterStation").
#
# One skid by the brewhouse with:
#   • the INCOMING WATER MANIFOLD — an inlet per water type (WaterState.TYPES).
#     Town tap is always piped in; spring / well / cave waters light up once the
#     player builds a pipe pathway back from the source (WaterState.connect_source).
#     A selector valve picks which inlet feeds the tanks.
#   • the HOT LIQUOR TANK (HLT) — brewing water, kept at 175°F
#   • the COLD LIQUOR TANK (CLT) — knockout cooling water at ground-water temp
# E → Use / Move / Close (FixtureMover). Use → the water menu: pick the inlet,
# fill or drain each tank. Spawned in code by main_scene._spawn_water_station().
class_name WaterStation
extends Node2D

const SIZE := Vector2(150.0, 70.0)   # floor footprint (centred on the node)
## The art (at 5 BBL) spans x ±75, y −104 (dome tops) … +4 (skid).
const ART_RECT := Rect2(-75.0, -104.0, 150.0, 108.0)

var _menu: CanvasLayer = null
var _body: VBoxContainer = null
var _msg: Label = null

func _ws():
	return get_node_or_null("/root/WaterState")

## Bigger brewhouse = bigger HLT + CLT (capacity in WaterState, art here).
static func size_scale() -> float:
	var bl = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/BrewhouseLoadout")
	var bbl: float = float(bl.size_bbl) if bl else 5.0
	return clampf(sqrt(bbl / 5.0), 1.0, 2.2)

## The whole station in local space, scaled — VesselMoveManager uses this for
## placement (and the wall-only rule: it must sit flush against a wall).
func reserved_rect() -> Rect2:
	var k := scale.x
	return Rect2(ART_RECT.position * k, ART_RECT.size * k)

## Default spot: the brewery's top-left corner, flush against both walls.
static func default_position() -> Vector2:
	var k := size_scale()
	return Vector2(40.0 - ART_RECT.position.x * k, 30.0 - ART_RECT.position.y * k)

## Find the first clear spot as near the top-left corner as possible, always
## flush against a wall: the corner, then down the LEFT wall, then along the TOP
## wall. (A bigger brewhouse can fill the corner.) Returns the corner if nothing's free.
func find_default_spot() -> Vector2:
	var corner := default_position()
	var k := scale.x
	var cands: Array = [corner]
	var y := corner.y + 20.0
	while y + ART_RECT.end.y * k < 1180.0:
		cands.append(Vector2(corner.x, y))
		y += 20.0
	var x := corner.x + 20.0
	while x + ART_RECT.end.x * k < 1980.0:
		cands.append(Vector2(x, corner.y))
		x += 20.0
	for c in cands:
		if _spot_clear(c):
			return c
	return corner

func _spot_clear(pos: Vector2) -> bool:
	var me := Rect2(pos + reserved_rect().position, reserved_rect().size).grow(10.0)
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("cold_box_rect") and me.intersects(sg.cold_box_rect()):
		return false
	var vmm = get_node_or_null("/root/VesselMoveManager")
	var tree := get_tree()
	for g in ["vessels", "fermentor_tanks", "bright_tanks", "swing_panels", "packaging_lines",
			"movable_fixtures", "filters", "brewhouse_site", CellarGear.SOLID_GROUP]:
		for o in tree.get_nodes_in_group(g):
			if o == self or not (o is Node2D) or not (o as Node2D).is_visible_in_tree():
				continue
			var r: Rect2 = vmm._object_floor_rect(o) if vmm and vmm.has_method("_object_floor_rect") else Rect2()
			if r.size == Vector2.ZERO:
				continue
			if me.intersects(r):
				return false
	return true

func _apply_size() -> void:
	var k := size_scale()
	scale = Vector2(k, k)
	queue_redraw()

func _ready() -> void:
	add_to_group("water_station")
	add_to_group("movable_fixtures")
	z_index = 1
	# Invisible footprint the mover's ghost / checks can read.
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.color = Color(0, 0, 0, 0)
	vis.position = ART_RECT.position
	vis.size = ART_RECT.size
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vis)
	_apply_size()
	var bl = get_node_or_null("/root/BrewhouseLoadout")
	if bl and bl.has_signal("changed"):
		bl.changed.connect(_apply_size)
	var body := StaticBody2D.new()
	body.name = "Col"
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(SIZE.x, 30.0)
	cs.shape = rs
	cs.position = Vector2(0, -12)
	body.add_child(cs)
	add_child(body)
	var area := Area2D.new()
	area.name = "Interact"
	area.set_script(load("res://scripts/brewing/water_station_interact.gd"))
	var acs := CollisionShape2D.new()
	var ars := RectangleShape2D.new()
	ars.size = SIZE + Vector2(40, 50)
	acs.shape = ars
	area.add_child(acs)
	add_child(area)
	area.body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(area, self, "Water Station"))
	area.body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(area))
	var ws = _ws()
	if ws:
		ws.changed.connect(queue_redraw)

# ── Art: manifold on the left, HLT (red band) + CLT (blue band) with sight glasses ──
func _draw() -> void:
	var ws = _ws()
	var steel := Color(0.78, 0.80, 0.84)
	var steel_d := Color(0.50, 0.53, 0.57)
	draw_rect(Rect2(-SIZE.x * 0.5, -6, SIZE.x, 10), Color(0.25, 0.26, 0.28))        # skid
	# manifold: a header pipe with one valve per inlet
	var mx := -SIZE.x * 0.5 + 8.0
	draw_rect(Rect2(mx, -58, 6, 54), steel_d)
	if ws:
		for i in Waters.TYPE_ORDER.size():
			var w: String = str(Waters.TYPE_ORDER[i])
			var y: float = -54.0 + i * 10.0
			var on: bool = ws.is_piped(w)
			var col: Color = Color(Trails.PIPE_PAINT.get(w, (Waters.TYPES[w] as Dictionary).color)) if on else Color(0.3, 0.3, 0.3)
			draw_line(Vector2(mx - 10, y), Vector2(mx, y), steel_d if on else Color(0.25, 0.25, 0.25), 3.0)
			draw_circle(Vector2(mx + 3, y), 3.5, col)
			if ws.selected == w:
				draw_rect(Rect2(mx - 2, y - 5, 10, 10), Color.WHITE, false, 1.5)
	# tanks
	for t in [["hlt", -14.0, Color(0.85, 0.30, 0.22), "HLT"], ["clt", 40.0, Color(0.25, 0.55, 0.90), "CLT"]]:
		var cx: float = t[1]
		var body := Rect2(cx - 22, -82, 44, 76)
		draw_rect(body, steel)
		draw_circle(Vector2(cx, -82), 22.0, steel)                                  # dome
		draw_rect(Rect2(cx - 22, -60, 44, 6), t[2])                                 # hot / cold band
		draw_line(Vector2(cx - 20, -78), Vector2(cx - 20, -10), Color(1, 1, 1, 0.35), 2.0)
		# sight glass = level
		var glass := Rect2(cx + 12, -50, 5, 40)
		draw_rect(glass, Color(0.1, 0.1, 0.12))
		if ws:
			var tk: Dictionary = ws.tank(str(t[0]))
			var frac: float = clampf(float(tk.gal) / maxf(ws.capacity_gal(), 1.0), 0.0, 1.0)
			var wc: Color = (Waters.TYPES.get(str(tk.water), Waters.TYPES["city"]) as Dictionary).color
			draw_rect(Rect2(glass.position.x, glass.end.y - glass.size.y * frac, glass.size.x, glass.size.y * frac), wc)
		draw_string(ThemeDB.fallback_font, Vector2(cx - 22, -64), str(t[3]), HORIZONTAL_ALIGNMENT_CENTER, 44, 10, Color(0.15, 0.15, 0.18))
		draw_line(Vector2(cx - 22, -20), Vector2(mx + 6, -20 if t[0] == "hlt" else -16), steel_d, 2.0)   # fill line from the header

# ── Menu ─────────────────────────────────────────────────────────────────────

func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm and fm.has_method("open_menu"):
		fm.open_menu(self, "Water Station", Callable(self, "open_water_menu"))
	else:
		open_water_menu()

func open_water_menu() -> void:
	if _menu != null and is_instance_valid(_menu):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_menu = CanvasLayer.new()
	_menu.layer = 90
	_menu.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	_menu.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -310; panel.offset_right = 310; panel.offset_top = -300; panel.offset_bottom = 300
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	panel.add_child(v)
	v.add_child(_lbl("Water Station", 20, Color(0.75, 0.88, 1.0)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)
	get_tree().current_scene.add_child(_menu)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh()

func _close() -> void:
	if _menu == null or not is_instance_valid(_menu):
		return
	_menu.queue_free()
	_menu = null
	process_mode = Node.PROCESS_MODE_INHERIT
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _unhandled_input(event: InputEvent) -> void:
	if _menu != null and is_instance_valid(_menu) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _refresh() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()
	var ws = _ws()
	_body.add_child(_lbl("Incoming water manifold — pick which water fills the tanks", 13, Color(0.85, 0.85, 0.8)))
	for w in Waters.TYPE_ORDER:
		var key: String = str(w)
		var t: Dictionary = Waters.TYPES[key]
		var on: bool = ws.is_piped(key)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = ws.selected == key
		b.text = ("● " if ws.selected == key else "○ ") + str(t.name)
		b.custom_minimum_size = Vector2(200, 30)
		b.disabled = not on
		b.add_theme_color_override("font_color", t.color)
		b.pressed.connect(func():
			_msg.text = ws.select_inlet(key)
			_refresh())
		h.add_child(b)
		var pump_note := ""
		var trs = get_node_or_null("/root/TrailState")
		if on and trs and bool(trs.piped.get(key, false)):
			pump_note = "  Pump: %s." % trs.pump_status_text(key)
		var info := _lbl(("From the %s. %s%s" % [t.source, t.blurb, pump_note]) if on else "From the %s — not piped in yet. Find it and build a pipe back to the brewery." % t.source,
				11, Color(0.75, 0.75, 0.7) if on else Color(0.5, 0.5, 0.48), HORIZONTAL_ALIGNMENT_LEFT)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info)
		_body.add_child(h)
	_body.add_child(HSeparator.new())
	for which in ["hlt", "clt"]:
		var tk: Dictionary = ws.tank(which)
		var title := "Hot Liquor Tank (HLT) — brewing water" if which == "hlt" else "Cold Liquor Tank (CLT) — knockout cooling"
		_body.add_child(_lbl(title, 13, Color(1.0, 0.6, 0.5) if which == "hlt" else Color(0.55, 0.75, 1.0)))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 10)
		var lvl := Label.new()
		lvl.text = "%d / %d gal · %s · %d°F" % [int(tk.gal), int(ws.capacity_gal()), Waters.water_name(str(tk.water)) if float(tk.gal) > 0.5 else "empty", int(ws.tank_temp_f(which))]
		lvl.custom_minimum_size = Vector2(300, 0)
		row.add_child(lvl)
		var tank_key: String = which
		var fill := Button.new()
		fill.text = "Fill with %s" % Waters.water_name(ws.selected)
		fill.pressed.connect(func():
			var err: String = ws.fill(tank_key)
			_msg.text = err if err != "" else "Filled."
			_refresh())
		row.add_child(fill)
		var drain := Button.new()
		drain.text = "Drain"
		drain.disabled = float(tk.gal) <= 0.5
		drain.pressed.connect(func():
			ws.drain(tank_key)
			_msg.text = "Drained."
			_refresh())
		row.add_child(drain)
		_body.add_child(row)
		if which == "hlt" and ws.reading_text() != "":
			var mr := HBoxContainer.new()
			mr.alignment = BoxContainer.ALIGNMENT_CENTER
			mr.add_theme_constant_override("separation", 10)
			var rd := Label.new()
			rd.text = ws.reading_text()
			rd.add_theme_font_size_override("font_size", 13)
			mr.add_child(rd)
			if ws.can_measure():
				var mb := Button.new()
				mb.text = "Measure (%d min)" % int(Waters.MEASURE_MINUTES)
				mb.pressed.connect(func():
					ws.measure()
					_msg.text = "It goes in the brew log when you brew with it."
					_refresh())
				mr.add_child(mb)
			_body.add_child(mr)
		if str(tk.water) == "mixed" and float(tk.gal) > 0.5:
			_body.add_child(_lbl("Mixed water brews like town tap. Drain it to switch cleanly.", 11, Color(0.85, 0.7, 0.5)))
	_body.add_child(_lbl("A brew uses %d gal from the HLT (or town water if it's short). Knockout uses %d gal from the CLT." % [
			int(ws.brewhouse_bbl() * Waters.BREW_GAL_PER_BBL), int(ws.brewhouse_bbl() * Waters.KO_GAL_PER_BBL)], 11, Color(0.65, 0.65, 0.6)))
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)

## On first spawn: move from the corner to the nearest clear wall spot (unless the
## player has already placed it — FixtureMover restores that afterwards).
func _settle_default() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm and (fm.get("_positions") as Dictionary).has("WaterStation"):
		return
	global_position = find_default_spot()
