# forest_map_view.gd — your hand-drawn forest map (ForestMapState), opened with M /
# pad D-pad ▲ anywhere in the forest (forest_scene_controller). From a scenic
# lookout the newly charted trails / water ink in with a sketching cue.
#
# Ink on parchment: watercolour washes for the ground you've sketched (woods, meadow,
# tall grass, brambles, rock, mud), the creeks + pond + springs in blue ink, the trails
# dashed, the mountain range hachured, every tree a little inked crown tinted by its
# species and sized by its age, wild plants as stars in their rarity colour (rare ones
# stay "?" until you've dug one), fruit and herbs, wild hops and the bee trees. What
# you haven't seen from up high is blank paper.
#
# Side panel: filters (Everything / Water / Oak / Cherry / Cork / Rubber / Wild plants /
# Fruit & herbs — the rest fades back so you can see where that one grows), a close-up
# toggle, Close. Zoom goes where you point:
#   Mouse: wheel zooms in / out at the pointer, drag moves the map, a click looks
#          closer there (click again for the whole forest). M or Esc closes.
#   Pad:   right stick aims the pointer, RT / LT zoom in / out there, and pushing the
#          pointer against the map's edge moves the map. D-pad + A on the buttons,
#          B closes (MenuStack + a Close button, PadUI picks both up).
class_name ForestMapView
extends CanvasLayer

const PAPER := Color(0.93, 0.87, 0.71)
const PAPER_DARK := Color(0.86, 0.78, 0.6)
const INK := Color(0.27, 0.19, 0.11)
const WATER := Color(0.2, 0.42, 0.68)
const VIEW := Rect2(0, 0, 9800, 6000)
const CLOSE_UP := 2.6           # what a click / the "Look closer" button zooms to
const MAX_ZOOM := 7.0
const WHEEL_STEP := 1.25
const PAD_ZOOM_RATE := 1.6      # e-folds per second at full trigger
const PAD_PAN_SPEED := 700.0    # map px per second at full stick
const PAD_EDGE := 60.0          # pointer this close to the map's edge pans it
const DRAG_START := 6.0         # px of travel that turns a click into a drag
const MAP_SIZE := Vector2(920, 600)
const _FP = preload("res://scripts/forest/forest_plants.gd")
const _FS = preload("res://scripts/forest/forest_state.gd")

const FILTERS: Array = [
	["all", "Everything"], ["water", "Water"], ["Oak", "Oak"], ["Cherry", "Cherry"], ["Cork", "Cork"],
	["Rubber", "Rubber trees"], ["plants", "Wild plants"], ["fruit", "Fruit & herbs"],
]
## Watercolour wash per ForestGround.G kind (litter, meadow, tall, thicket, rock, mud).
const GROUND_WASH: Array = [
	Color(0.55, 0.66, 0.42, 0.28), Color(0.82, 0.84, 0.5, 0.32), Color(0.6, 0.72, 0.4, 0.34),
	Color(0.42, 0.45, 0.3, 0.36), Color(0.6, 0.58, 0.54, 0.34), Color(0.58, 0.46, 0.3, 0.32),
]

var world: Node = null
var here := Vector2.ZERO
var from_name: String = ""
var from_height: int = 1
var filter: String = "all"
var zoom := 1.0                # 1 = the whole forest
var close_up: bool:
	get: return zoom > 1.0
var markers: Array = []

var _canvas: Control = null
var _info: Label = null
var _zoom_btn: Button = null
var _focus_at := Vector2.INF   # centre of a zoomed-in view; INF = on you
var _pressed_at := Vector2.INF # left button went down here (INF = it's up)
var _dragging := false
var _pushed := false
var sketching := false         # scenic-view map-drawing cue
var _sketch_t := 0.0

static func open(p_world: Node, p_here: Vector2, lookout: Dictionary) -> ForestMapView:
	var v := ForestMapView.new()
	v.name = "ForestMapView"
	v.world = p_world
	v.here = p_here
	v.from_name = str(lookout.get("name", "the forest floor"))
	v.from_height = int(lookout.get("height", 0))
	v.sketching = bool(lookout.get("scenic", int(lookout.get("height", 0)) > 0))
	var host: Node = p_world.get_tree().current_scene if p_world.get_tree().current_scene else p_world
	host.add_child(v)
	return v

func _st():
	return get_node_or_null("/root/ForestMapState")

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
		_pushed = true
	var st = _st()
	markers = st.markers_in(world) if st else []
	_build()
	_refresh_info()
	set_process(true)

func _process(delta: float) -> void:
	_pad_zoom(delta)
	if not sketching:
		return
	_sketch_t += delta
	if _canvas:
		_canvas.queue_redraw()
	if _sketch_t > 2.4:
		sketching = false
		var st = _st()
		if st and st.has_method("end_scenic_sketch"):
			st.end_scenic_sketch()

func _exit_tree() -> void:
	if _pushed:
		_pushed = false
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()

func close() -> void:
	if is_queued_for_deletion():
		return
	if _pushed:
		_pushed = false
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.is_action_pressed("forest_map")):
		get_viewport().set_input_as_handled()
		close()

# ── the frame ────────────────────────────────────────────────────────────────
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "MapPanel"
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -615; panel.offset_right = 615; panel.offset_top = -318; panel.offset_bottom = 318
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.22, 0.16, 0.1)
	sb.border_color = Color(0.45, 0.33, 0.2)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	_canvas = Control.new()
	_canvas.name = "MapCanvas"
	_canvas.custom_minimum_size = MAP_SIZE
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.clip_contents = true
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_on_canvas_input)
	row.add_child(_canvas)
	var side := VBoxContainer.new()
	side.name = "Side"
	side.custom_minimum_size = Vector2(250, 0)
	side.add_theme_constant_override("separation", 5)
	row.add_child(side)
	side.add_child(_lbl("Your forest map", 20, Color(0.95, 0.82, 0.55)))
	var st = _st()
	var share: int = int(round((st.revealed_share() if st else 0.0) * 100.0))
	side.add_child(_lbl("Sketched from %s (%s)\n%d%% of the forest on paper" % [from_name,
			ForestMap.HEIGHT_WORDS[clampi(from_height, 0, 3)], share], 11, Color(0.8, 0.74, 0.62)))
	var group := ButtonGroup.new()
	var first: Button = null
	for f in FILTERS:
		var b := Button.new()
		b.name = "Filter_" + str(f[0])
		b.text = str(f[1])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = str(f[0]) == filter
		b.custom_minimum_size = Vector2(0, 30)
		var key: String = str(f[0])
		b.pressed.connect(func(): set_filter(key))
		side.add_child(b)
		if first == null:
			first = b
	_info = _lbl("", 11, Color(0.88, 0.84, 0.72))
	_info.custom_minimum_size = Vector2(250, 96)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	side.add_child(_info)
	_zoom_btn = Button.new()
	_zoom_btn.name = "CloseUp"
	_zoom_btn.text = "Look closer (around you)"
	_zoom_btn.custom_minimum_size = Vector2(0, 30)
	_zoom_btn.pressed.connect(func():
		_focus_at = Vector2.INF
		set_close_up(not close_up))
	side.add_child(_zoom_btn)
	var close_btn := Button.new()
	close_btn.name = "Close"
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 32)
	close_btn.pressed.connect(close)
	side.add_child(close_btn)
	var hint := _lbl("Wheel: zoom where you point · Drag: move\nM / Esc closes", 10, Color(0.65, 0.6, 0.5))
	hint.set_meta("pad_prompts", {"Wheel: zoom where you point · Drag: move\nM / Esc closes": "pad: right stick aim · RT / LT zoom\nPush the map edge to move · B closes"})
	side.add_child(hint)
	if first:
		first.call_deferred("grab_focus")

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func set_filter(f: String) -> void:
	filter = f
	var b := find_child("Filter_" + f, true, false) as Button
	if b and not b.button_pressed:
		b.button_pressed = true   # (the group lets the others go; `pressed` only fires on a click)
	_refresh_info()
	if _canvas:
		_canvas.queue_redraw()

func set_close_up(on: bool) -> void:
	_set_zoom(CLOSE_UP if on else 1.0)

func _set_zoom(z: float) -> void:
	zoom = clampf(z, 1.0, MAX_ZOOM)
	if not close_up:
		_focus_at = Vector2.INF
	if _zoom_btn:
		_zoom_btn.text = "Whole forest" if close_up else "Look closer (around you)"
	if _canvas:
		_canvas.queue_redraw()

## Zoom by `factor`, keeping the spot under `at` (map px) where it is.
func zoom_at(at: Vector2, factor: float) -> void:
	var spot := _m2w(at)
	_set_zoom(zoom * factor)
	if close_up:
		_look_at(spot + (MAP_SIZE * 0.5 - at) / _scale())

## Slide the zoomed-in map by `px` (map px).
func pan(px: Vector2) -> void:
	if close_up:
		_look_at(view_rect().get_center() - px / _scale())

func _look_at(centre: Vector2) -> void:
	_focus_at = centre
	_focus_at = view_rect().get_center()   # stay on the paper
	if _canvas:
		_canvas.queue_redraw()

func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					zoom_at(event.position, WHEEL_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_at(event.position, 1.0 / WHEEL_STEP)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_pressed_at = event.position
					_dragging = false
				elif _pressed_at != Vector2.INF:
					_pressed_at = Vector2.INF
					if not _dragging:
						_click_map(event.position)
			_:
				return
		_canvas.accept_event()
	elif event is InputEventMouseMotion and _pressed_at != Vector2.INF:
		if not _dragging and event.position.distance_to(_pressed_at) > DRAG_START:
			_dragging = true
			pan(event.position - _pressed_at)
		elif _dragging:
			pan(event.relative)
		_canvas.accept_event()

func _click_map(at: Vector2) -> void:
	if close_up:
		set_close_up(false)
	else:
		var spot := _m2w(at)
		set_close_up(true)
		_look_at(spot)

## RT / LT zoom at the pointer (PadUI's right-stick cursor), or at the middle of the
## view while the pointer is off the map; the stick pans when it pushes the map's edge.
func _pad_zoom(delta: float) -> void:
	if _canvas == null:
		return
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var trig := 0.0
	for d in pads:
		trig += Input.get_joy_axis(d, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(d, JOY_AXIS_TRIGGER_LEFT)
	var at := _canvas.get_local_mouse_position()
	var on_map := Rect2(Vector2.ZERO, MAP_SIZE).has_point(at)
	if absf(trig) > 0.15:
		zoom_at(at if on_map else _w2m(view_rect().get_center()), exp(clampf(trig, -1.0, 1.0) * PAD_ZOOM_RATE * delta))
	var pui = get_node_or_null("/root/PadUI")
	if on_map and pui and pui.using_pad:
		_edge_pan(at, pui.stick(true), delta)

func _edge_pan(at: Vector2, stick: Vector2, delta: float) -> void:
	var push := Vector2.ZERO
	if (stick.x < 0.0 and at.x < PAD_EDGE) or (stick.x > 0.0 and at.x > MAP_SIZE.x - PAD_EDGE):
		push.x = stick.x
	if (stick.y < 0.0 and at.y < PAD_EDGE) or (stick.y > 0.0 and at.y > MAP_SIZE.y - PAD_EDGE):
		push.y = stick.y
	if push != Vector2.ZERO:
		pan(-push * PAD_PAN_SPEED * delta)

# ── what the filter shows ────────────────────────────────────────────────────
func matches(m: Dictionary) -> bool:
	var k := str(m.kind)
	match filter:
		"all":
			return true
		"water":
			return k in ["spring", "pond", "shallows", "creek", "dam"]
		"plants":
			return k in ["plant", "hop"]
		"fruit":
			return k in ["fruit", "herb", "bees"]
	return k == "tree" and str(m.get("species", "")) == filter

func _refresh_info() -> void:
	if _info == null:
		return
	var st = _st()
	var counts: Dictionary = st.tree_counts(markers) if st else {}
	var lines: Array = []
	match filter:
		"all":
			var tl: Array = []
			for sp in ["Oak", "Cherry", "Cork", "Rubber"]:
				if int(counts.get(sp, 0)) > 0:
					tl.append("%s %d" % [sp, int(counts[sp])])
			lines.append("Trees: " + (", ".join(tl) if not tl.is_empty() else "none sketched yet"))
			lines.append("Water marked: %d" % _count(["spring", "pond", "shallows", "creek", "dam"]))
			lines.append("Wild plants: %d · fruit & herbs: %d" % [_count(["plant", "hop"]), _count(["fruit", "herb", "bees"])])
		"water":
			for m in markers:
				if matches(m) and str(m.kind) != "creek":
					lines.append("• " + str(m.name))
			for m in markers:
				if str(m.kind) == "creek":
					lines.append("~ " + str(m.name))
		"plants", "fruit":
			var names: Dictionary = {}
			for m in markers:
				if matches(m):
					names[str(m.name)] = int(names.get(str(m.name), 0)) + 1
			for n in names:
				lines.append("%s ×%d" % [n, int(names[n])])
		_:
			var old := 0
			var young := 0
			for m in markers:
				if matches(m) and not bool(m.get("stump", false)):
					if int(m.stage) == _FS.Stage.OLD:
						old += 1
					elif int(m.stage) <= _FS.Stage.YOUNG:
						young += 1
			lines.append("%s: %d standing on your map" % [filter, int(counts.get(filter, 0))])
			lines.append("%d old (big crowns) · %d young / saplings" % [old, young])
	if lines.is_empty():
		lines.append("Nothing of that sketched yet — climb somewhere new.")
	_info.text = "\n".join(lines.slice(0, 7))

func _count(kinds: Array) -> int:
	var n := 0
	for m in markers:
		if str(m.kind) in kinds:
			n += 1
	return n

# ── world ↔ map ──────────────────────────────────────────────────────────────
func view_rect() -> Rect2:
	if not close_up:
		return VIEW
	var sz: Vector2 = VIEW.size / zoom
	var c: Vector2 = here if _focus_at == Vector2.INF else _focus_at
	var pos: Vector2 = (c - sz * 0.5).clamp(VIEW.position, VIEW.end - sz)
	return Rect2(pos, sz)

func _scale() -> float:
	var v := view_rect()
	return minf(MAP_SIZE.x / v.size.x, MAP_SIZE.y / v.size.y)

func _off() -> Vector2:
	return (MAP_SIZE - view_rect().size * _scale()) * 0.5

func _w2m(p: Vector2) -> Vector2:
	return _off() + (p - view_rect().position) * _scale()

func _m2w(p: Vector2) -> Vector2:
	return view_rect().position + (p - _off()) / _scale()

static func _h(i: int, salt: int) -> float:
	return float(abs(hash([i, salt])) % 10000) / 10000.0

# ── drawing ──────────────────────────────────────────────────────────────────
const WASH_CELL := 60.0
static var _wash: ImageTexture = null

## The ground kinds as a tiny image (one pixel per 60 px of forest), built once.
static func _wash_texture() -> ImageTexture:
	if _wash != null:
		return _wash
	ForestGround.ensure_built()
	var w: int = int(VIEW.size.x / WASH_CELL)
	var h: int = int(VIEW.size.y / WASH_CELL)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var wp := (Vector2(x, y) + Vector2(0.5, 0.5)) * WASH_CELL
			var col: Color = GROUND_WASH[clampi(ForestGround.ground_at(wp, false), 0, GROUND_WASH.size() - 1)]
			if ForestGround.is_special(wp):
				col = Color(0.6, 0.58, 0.54, 0.3)
			img.set_pixel(x, y, col)
	_wash = ImageTexture.create_from_image(img)
	return _wash

func _draw_map() -> void:
	var c := _canvas
	var st = _st()
	var s := _scale()
	var gz := minf(1.0 + (zoom - 1.0) * 0.375, 2.4)     # glyph size
	c.draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), PAPER)
	for i in 260:   # paper grain
		c.draw_circle(Vector2(_h(i, 1) * MAP_SIZE.x, _h(i, 2) * MAP_SIZE.y), 0.6 + _h(i, 3) * 1.6,
				Color(PAPER_DARK, 0.35 + _h(i, 4) * 0.3))
	# ground washes: one small image of the ground kinds, stretched with linear
	# filtering so the colours bleed into each other like watercolour (the fog
	# below covers what you haven't seen)
	var cs: float = ForestMap.CELL * s
	c.draw_texture_rect(_wash_texture(), Rect2(_w2m(VIEW.position), VIEW.size * s), false)
	if st:
		for y in ForestMap.ROWS:
			for x in ForestMap.COLS:
				var cell := Vector2i(x, y)
				if not st.cell_revealed(cell):
					continue
				var wp: Vector2 = ForestMap.cell_center(cell)
				if ForestGround.ground_at(wp, false) == ForestGround.G.THICKET:   # brambles: scribble hatch
					var o := _w2m(wp)
					c.draw_line(o + Vector2(-cs, cs) * 0.25, o + Vector2(cs, -cs) * 0.25, Color(INK, 0.22), 1.0)
					c.draw_line(o + Vector2(-cs, cs) * 0.25 + Vector2(3, 0), o + Vector2(cs, -cs) * 0.25 + Vector2(3, 0), Color(INK, 0.18), 1.0)
	_draw_range(c, s)
	_draw_water(c, s)
	_draw_trails(c)
	_draw_fog(c, st, cs)
	_draw_markers(c, gz)
	_draw_lookouts(c, st)
	if sketching:
		_draw_sketch_cue(c, st)
	# you are here
	var yp := _w2m(here)
	c.draw_line(yp + Vector2(-6, -6), yp + Vector2(6, 6), Color(0.75, 0.12, 0.1), 2.5)
	c.draw_line(yp + Vector2(-6, 6), yp + Vector2(6, -6), Color(0.75, 0.12, 0.1), 2.5)
	_text(c, yp + Vector2(9, 4), "you", Color(0.75, 0.12, 0.1), 11)
	_draw_compass(c)
	# a hand-ruled border
	for k in 3:
		c.draw_rect(Rect2(Vector2(3 + k * 3, 3 + k * 3), MAP_SIZE - Vector2(6 + k * 6, 6 + k * 6)), Color(INK, 0.5 - k * 0.15), false, 1.0)
	_text(c, Vector2(16, MAP_SIZE.y - 16), "The Woods — drawn from up high", Color(INK, 0.8), 13)

func _text(c: Control, at: Vector2, t: String, col: Color, size: int = 11) -> void:
	var f := ThemeDB.fallback_font
	c.draw_string_outline(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color(PAPER, 0.85))
	c.draw_string(f, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _faded(col: Color, m: Dictionary) -> Color:
	return col if matches(m) else Color(col, col.a * 0.18)

func _draw_range(c: Control, s: float) -> void:
	var mtn = load("res://scripts/forest/forest_mountains.gd")
	var poly := PackedVector2Array()
	for p in mtn.OUTLINE:
		poly.append(_w2m(p))
	c.draw_colored_polygon(poly, Color(0.55, 0.52, 0.46, 0.35))
	var closed := poly.duplicate()
	closed.append(poly[0])
	c.draw_polyline(closed, Color(INK, 0.7), 1.2)
	# hachures: short strokes down-slope from the ridge
	var ridge: Array = [Vector2(1080, 4420), Vector2(1060, 4800), Vector2(1030, 5200), Vector2(1060, 5600), Vector2(1080, 5860)]
	for i in ridge.size() - 1:
		var a: Vector2 = ridge[i]
		var b: Vector2 = ridge[i + 1]
		for k in 8:
			var q: Vector2 = a.lerp(b, (k + 0.5) / 8.0)
			for side in [-1.0, 1.0]:
				c.draw_line(_w2m(q + Vector2(side * 30.0, 0)), _w2m(q + Vector2(side * 150.0, 18.0)), Color(INK, 0.45), 1.0)
	c.draw_polyline(PackedVector2Array(ridge.map(func(p): return _w2m(p))), Color(INK, 0.8), 1.6)
	for k in mtn.TRAILS:
		c.draw_polyline(PackedVector2Array((mtn.TRAILS[k]["path"] as Array).map(func(p): return _w2m(p))), Color(0.5, 0.36, 0.2, 0.8), maxf(1.0, 40.0 * s))

func _draw_water(c: Control, s: float) -> void:
	for l in ForestGround.lines():
		var pts := PackedVector2Array()
		for p in (l.pts as PackedVector2Array):
			pts.append(_w2m(p))
		var w: float = maxf(1.5, float(l.hw) * 2.0 * s)
		c.draw_polyline(pts, Color(WATER, 0.9), w + 1.5)
		c.draw_polyline(pts, Color(0.62, 0.78, 0.9, 0.9), maxf(0.8, w - 1.5))
	var pond: Dictionary = ForestGround.POND
	var e := PackedVector2Array()
	for i in 28:
		var a := TAU * i / 28.0
		e.append(_w2m(pond.c + Vector2(cos(a) * pond.rx, sin(a) * pond.ry)))
	c.draw_colored_polygon(e, Color(0.62, 0.78, 0.9, 0.95))
	e.append(e[0])
	c.draw_polyline(e, Color(WATER, 0.9), 1.5)

func _draw_trails(c: Control) -> void:
	for t in Trails.TRAILS:
		_dashed(c, Trails.TRAILS[t].path, Color(0.45, 0.3, 0.16, 0.85), 1.6, 7.0, 5.0)
	for f in Trails.FUTURE_TRAILS:
		_dashed(c, Trails.FUTURE_TRAILS[f].path, Color(0.45, 0.3, 0.16, 0.4), 1.0, 2.0, 5.0)

func _dashed(c: Control, path: Array, col: Color, w: float, on: float, off: float) -> void:
	for i in path.size() - 1:
		var a := _w2m(path[i])
		var b := _w2m(path[i + 1])
		var L := a.distance_to(b)
		var d := 0.0
		while d < L:
			c.draw_line(a.lerp(b, d / L), a.lerp(b, minf(d + on, L) / L), col, w)
			d += on + off

## Unsketched paper over everything you haven't seen, with a ragged edge.
func _draw_fog(c: Control, st, cs: float) -> void:
	# paper over anything that runs off the forest's edge (a creek mouth past the wall)
	var vr := Rect2(_w2m(VIEW.position), _w2m(VIEW.end) - _w2m(VIEW.position))
	c.draw_rect(Rect2(0, 0, MAP_SIZE.x, maxf(vr.position.y, 0.0)), PAPER)
	c.draw_rect(Rect2(0, vr.end.y, MAP_SIZE.x, maxf(MAP_SIZE.y - vr.end.y, 0.0)), PAPER)
	c.draw_rect(Rect2(0, 0, maxf(vr.position.x, 0.0), MAP_SIZE.y), PAPER)
	c.draw_rect(Rect2(vr.end.x, 0, maxf(MAP_SIZE.x - vr.end.x, 0.0), MAP_SIZE.y), PAPER)
	if st == null:
		return
	for y in ForestMap.ROWS:
		for x in ForestMap.COLS:
			var cell := Vector2i(x, y)
			if st.cell_revealed(cell):
				continue
			var o := _w2m(ForestMap.cell_center(cell))
			c.draw_rect(Rect2(o - Vector2(cs, cs) * 0.5 - Vector2(0.5, 0.5), Vector2(cs, cs) + Vector2(1, 1)), PAPER)
			var edge := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if st.cell_revealed(cell + d):
					edge = true
					c.draw_circle(o + Vector2(d) * cs * (0.35 + 0.2 * _h(x * 131 + y, d.x * 3 + d.y)), cs * (0.35 + 0.25 * _h(x + y * 977, 5 + d.y)), PAPER)
			if not edge and (x + y) % 3 == 0:   # faint hatching: unexplored
				c.draw_line(o + Vector2(-cs, cs) * 0.25, o + Vector2(cs, -cs) * 0.25, Color(PAPER_DARK, 0.7), 1.0)

func _draw_markers(c: Control, gz: float) -> void:
	var label_kinds := ["spring", "pond", "shallows", "creek", "dam", "hop", "bees", "taproom", "place"]
	for m in markers:
		var p := _w2m(m.pos)
		if p.x < -10 or p.y < -10 or p.x > MAP_SIZE.x + 10 or p.y > MAP_SIZE.y + 10:
			continue
		match str(m.kind):
			"tree":
				var tint: Color = ForestMap.TREE_TINT.get(str(m.species), Color(0.4, 0.55, 0.3))
				if bool(m.get("stump", false)):
					c.draw_line(p + Vector2(-2, -2) * gz, p + Vector2(2, 2) * gz, _faded(Color(INK, 0.6), m), 1.0)
					c.draw_line(p + Vector2(-2, 2) * gz, p + Vector2(2, -2) * gz, _faded(Color(INK, 0.6), m), 1.0)
					continue
				var r: float = [1.4, 2.0, 2.8, 3.6][clampi(int(m.stage), 0, 3)] * gz
				c.draw_circle(p, r, _faded(Color(tint, 0.85), m))
				c.draw_arc(p, r, 0.0, TAU, 10, _faded(Color(INK, 0.75), m), 0.8)
				if int(m.stage) == _FS.Stage.OLD:
					c.draw_arc(p, r + 1.6 * gz, 0.0, TAU, 12, _faded(Color(INK, 0.45), m), 0.8)
			"plant":
				var pc: Color = _FP.rarity_color(str(m.pid)) if bool(m.known) else Color(0.55, 0.45, 0.6)
				_star(c, p, 4.0 * gz, _faded(pc, m))
				if not bool(m.known):
					_text(c, p + Vector2(4, -3), "?", _faded(INK, m), 11)
				elif matches(m) and (close_up or int(m.rarity) >= 2):
					_text(c, p + Vector2(5, 3), str(m.name), Color(INK, 0.85), 9)
			"fruit", "herb":
				var fc := Color(0.82, 0.22, 0.18) if str(m.kind) == "fruit" else Color(0.32, 0.55, 0.22)
				for k in 3:
					c.draw_circle(p + Vector2(cos(k * 2.1), sin(k * 2.1)) * 2.2 * gz, 1.3 * gz, _faded(fc, m))
				if close_up and matches(m) and filter != "all":
					_text(c, p + Vector2(5, 3), str(m.name), Color(INK, 0.8), 9)
			"hop":
				c.draw_circle(p, 3.2 * gz, _faded(Color(0.5, 0.72, 0.3), m))
				c.draw_arc(p, 3.2 * gz, 0.0, TAU, 10, _faded(INK, m), 1.0)
				c.draw_line(p + Vector2(0, -3.2) * gz, p + Vector2(0, -6) * gz, _faded(INK, m), 1.0)
			"bees":
				c.draw_circle(p, 3.2 * gz, _faded(Color(0.95, 0.75, 0.2), m))
				c.draw_line(p + Vector2(-3, 0) * gz, p + Vector2(3, 0) * gz, _faded(INK, m), 1.0)
			"spring":
				c.draw_circle(p, 4.0 * gz, _faded(Color(0.62, 0.78, 0.9), m))
				c.draw_arc(p, 4.0 * gz, 0.0, TAU, 12, _faded(WATER, m), 1.5)
				c.draw_arc(p, 7.0 * gz, -0.8, 0.8, 6, _faded(WATER, m), 1.0)
				c.draw_arc(p, 7.0 * gz, PI - 0.8, PI + 0.8, 6, _faded(WATER, m), 1.0)
			"dam":
				c.draw_line(p + Vector2(-5, 0) * gz, p + Vector2(5, 0) * gz, _faded(Color(0.4, 0.28, 0.15), m), 3.0)
			"taproom":   # a little mug: filled once there's a fridge
				var mug := Rect2(p + Vector2(-4, -4), Vector2(7, 9))
				c.draw_arc(p + Vector2(4, 1), 2.6, -PI / 2.0, PI / 2.0, 8, _faded(INK, m), 1.4)
				c.draw_rect(mug, _faded(Color(0.93, 0.66, 0.18) if bool(m.open) else PAPER, m))
				c.draw_rect(Rect2(p + Vector2(-5, -6), Vector2(9, 3)), _faded(Color(1.0, 0.98, 0.9), m))
				c.draw_rect(mug, _faded(INK, m), false, 1.2)
			"place":   # a landmark: a little pennant
				c.draw_line(p + Vector2(0, 5) * gz, p + Vector2(0, -7) * gz, _faded(INK, m), 1.4)
				c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7) * gz, p + Vector2(8, -4.5) * gz, p + Vector2(0, -2) * gz]), _faded(Color(0.75, 0.28, 0.2), m))
			"shallows":
				for k in 3:
					c.draw_line(p + Vector2(-4 + k * 4, -3), p + Vector2(-2 + k * 4, 3), _faded(WATER, m), 1.0)
		if str(m.kind) in label_kinds and matches(m):
			var lc: Color = WATER if str(m.kind) in ["spring", "pond", "shallows", "creek", "dam"] else INK
			_text(c, p + Vector2(7, -5), str(m.name), Color(lc, 0.95), 11 if str(m.kind) == "spring" else 10)

func _star(c: Control, p: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var a := -PI / 2.0 + TAU * i / 8.0
		pts.append(p + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.4))
	c.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	c.draw_polyline(pts, Color(INK, col.a * 0.8), 0.8)

func _draw_lookouts(c: Control, st) -> void:
	for l in ForestMap.lookouts():
		if st and not st.is_revealed(l.pos):
			continue
		var p := _w2m(l.pos)
		var sz: float = 3.0 + 1.5 * float(l.height)
		var tri := PackedVector2Array([p + Vector2(0, -sz), p + Vector2(sz, sz * 0.7), p + Vector2(-sz, sz * 0.7)])
		var been: bool = st != null and st.seen.has(str(l.id))
		c.draw_colored_polygon(tri, Color(0.45, 0.4, 0.33) if been else Color(PAPER_DARK))
		tri.append(tri[0])
		c.draw_polyline(tri, INK, 1.0)
		_text(c, p + Vector2(sz + 3, -sz), str(l.name), Color(INK, 0.85), 10)

func _draw_compass(c: Control) -> void:
	var o := Vector2(MAP_SIZE.x - 40, 44)
	c.draw_circle(o, 20.0, Color(PAPER_DARK, 0.6))
	c.draw_arc(o, 20.0, 0.0, TAU, 24, Color(INK, 0.7), 1.0)
	c.draw_colored_polygon(PackedVector2Array([o + Vector2(0, -18), o + Vector2(5, 0), o + Vector2(-5, 0)]), Color(INK, 0.85))
	c.draw_colored_polygon(PackedVector2Array([o + Vector2(0, 18), o + Vector2(5, 0), o + Vector2(-5, 0)]), Color(INK, 0.3))
	_text(c, o + Vector2(-4, -23), "N", INK, 11)

## Scenic-view cue: a pencil inks newly charted trails and water onto the paper.
func _draw_sketch_cue(c: Control, st) -> void:
	var progress := clampf(_sketch_t / 2.2, 0.0, 1.0)
	# pencil glyph following the newest ink
	var pencil := Vector2(28.0 + progress * 160.0, MAP_SIZE.y - 36.0 - sin(_sketch_t * 9.0) * 3.0)
	c.draw_line(pencil, pencil + Vector2(18, -10), Color(0.85, 0.7, 0.28), 3.0)
	c.draw_colored_polygon(PackedVector2Array([
		pencil + Vector2(18, -10), pencil + Vector2(22, -14), pencil + Vector2(16, -6)
	]), Color(0.25, 0.2, 0.14))
	_text(c, Vector2(16, MAP_SIZE.y - 34), "Sketching the view…", Color(INK, 0.55 + 0.4 * progress), 12)
	if st == null:
		return
	var cells: Array = st.last_new_cells if st.get("last_new_cells") != null else []
	var n: int = int(ceil(float(cells.size()) * progress))
	for i in mini(n, cells.size()):
		var cell: Vector2i = cells[i]
		var wp: Vector2 = ForestMap.cell_center(cell)
		var o := _w2m(wp)
		c.draw_line(o + Vector2(-5, 3), o + Vector2(5, -3), Color(INK, 0.35), 1.2)
	# newly charted water sources wink in as the pencil reaches them
	for m in markers:
		if str(m.kind) in ["spring", "pond", "shallows", "creek", "dam"] and progress > 0.35:
			var p := _w2m(m.pos)
			c.draw_arc(p, 9.0 + 3.0 * sin(_sketch_t * 6.0), 0.0, TAU, 14, Color(WATER, 0.55), 1.4)
	# trail dashes redrawn as a sketch stroke
	for t in Trails.TRAIL_ORDER:
		var path: Array = Trails.TRAILS[t].path
		var segs: int = maxi(path.size() - 1, 1)
		var drawn: int = int(ceil(float(segs) * progress))
		for i in drawn:
			if i + 1 >= path.size():
				break
			if st.is_revealed(path[i]) or st.is_revealed(path[i + 1]):
				c.draw_line(_w2m(path[i]), _w2m(path[i + 1]), Color(0.45, 0.28, 0.12, 0.7), 1.6)
