# route_order_overlay.gd — plan today's drop-off order on a map of the borough.
#
# Opens at the parking-lot car after reading the orders, before picking a car. Every shop
# with an open ticket is a pin; press the shops in the order you want to drive them
# (A on the list, or click a pin) and they get 1, 2, 3… Press a numbered one again
# to take it off. "Set route" hands the order back; the tickets are renumbered to
# match (DeliveryRoutes.set_route_order). Planning is free — no game time passes.
#
#   open(stops, nh, planned)   stops = DeliveryRoutes.plan_stops() (ticket order);
#                      planned = already picked: show that order, all numbered
#   finished(order)    order = the same stop dictionaries, first drop-off first
#   skipped            Back, or B with nothing numbered: one step back, order unchanged
#
# Runs while the game is paused (the car's menu pauses it).
class_name RouteOrderOverlay
extends CanvasLayer

signal finished(order: Array)
signal skipped

const MAP_SIZE := Vector2(460, 560)
const PIN_R := 13.0
const PIN_GAP := 30.0                    # pins closer than this on screen get nudged apart
const MAP_PATH := "res://data/heights_map.json"   # baked by tools/_bake_heights_map.gd
const GROUND := Color(0.80, 0.86, 0.74)  # the delivery phone's map colours
const BUILDING := Color(0.66, 0.64, 0.62)
const ROAD := Color(0.42, 0.43, 0.47)
const SIDEWALK := Color(0.88, 0.87, 0.84)
const STREET_HALF_M := 7.0               # district street half-width around each block

static var _map_data: Dictionary = {}    # roads / blocks / start, loaded once
static var _nh_data: Dictionary = {}     # map -> the same, built from the map a daily route is driven on
var _nh: bool = false                    # planning a daily route
var _md: Dictionary = {}                 # the map being drawn (_map_data or one of _nh_data)

var _start := Vector2.ZERO               # where the drive starts (world xz)
var _sc: float = 1.0                     # world metres → map px
var _off := Vector2.ZERO
var _road_px: Dictionary = {}            # px width → PackedVector2Array of segment pairs, already on the map
var _block_px: Array = []                # building footprints on the map
var _area_px: Array = []                 # district streets (road bands around the sidewalks)
var _slab_px: Array = []                 # district sidewalks
var _stops: Array = []
var _order: Array = []                   # indices into _stops, first drop-off first
var _true_px: Array = []                 # each stop's real spot on the map (px)
var _pin_px: Array = []                  # where its pin is drawn (nudged off its neighbours)
var _start_px := Vector2.ZERO
var _hi: int = -1                        # stop under the cursor / pad focus
var _map: Control = null
var _btns: Array = []
var _done_btn: Button = null
var _info: Label = null

func open(stops: Array, nh: bool = false, planned: bool = false) -> void:
	_nh = nh
	layer = 61   # above outside-map HUDs (watershed buttons sit at 55)
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_stops = stops
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)

	var frame := Control.new()               # clips the map: roads run on past the edge
	frame.custom_minimum_size = MAP_SIZE
	frame.clip_contents = true
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN     # don't stretch to the list's height
	row.add_child(frame)
	_map = Control.new()
	_map.size = MAP_SIZE
	_map.mouse_filter = Control.MOUSE_FILTER_STOP
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_map_input)
	frame.add_child(_map)

	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(420, 0)
	side.add_theme_constant_override("separation", 8)
	row.add_child(side)
	var title := Label.new()
	title.text = "PLAN THE ROUTE — " + (str(DeliveryRoutes.DAILY_MAPS[DeliveryRoutes.map_of(str(stops[0]["name"]))]["name"]) if _nh and not stops.is_empty() else "The Heights")
	title.add_theme_font_size_override("font_size", 24)
	side.add_child(title)
	var how := Label.new()
	how.text = "Pick the shops in the order you'll drive them: 1, 2, 3…\nThe tickets get put in that order. Planning takes no time."
	how.add_theme_font_size_override("font_size", 14)
	how.modulate = Color(0.85, 0.85, 0.85)
	side.add_child(how)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(420, 330)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for i in _stops.size():
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(400, 36)
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(_toggle.bind(i))
		b.focus_entered.connect(_set_hi.bind(i))
		b.mouse_entered.connect(_set_hi.bind(i))
		list.add_child(b)
		_btns.append(b)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 14)
	_info.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	side.add_child(_info)
	var fill := Button.new()
	fill.text = "Number the rest in ticket order"
	fill.custom_minimum_size = Vector2(400, 34)
	fill.pressed.connect(_fill_rest)
	side.add_child(fill)
	var reset := Button.new()
	reset.text = "Start over"
	reset.custom_minimum_size = Vector2(0, 34)
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(func(): _order.clear(); _refresh())
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(0, 34)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(_back)
	var pair := HBoxContainer.new()
	pair.add_child(back)
	pair.add_child(reset)
	side.add_child(pair)
	_done_btn = Button.new()
	_done_btn.custom_minimum_size = Vector2(400, 40)
	_done_btn.add_theme_font_size_override("font_size", 18)
	_done_btn.pressed.connect(_finish)
	side.add_child(_done_btn)
	var hint := Label.new()
	hint.text = "A: number / un-number   ·   B: undo last, then back"
	hint.add_theme_font_size_override("font_size", 13)
	hint.modulate = Color(0.75, 0.75, 0.75)
	side.add_child(hint)

	_layout_pins()
	_refresh()
	if not _btns.is_empty():
		(_btns[0] as Button).grab_focus()
	if planned:
		_fill_rest()                         # the tickets are already in the order you picked

## Fit the shops + the start onto the map, then nudge pins that would sit on top
## of each other (a short leader line points back to the real spot).
func _layout_pins() -> void:
	_load_map()
	_md = _nh_map(DeliveryRoutes.map_of(str(_stops[0]["name"]))) if _nh and not _stops.is_empty() else _map_data
	var st: Array = _md.get("start", [])
	if st.size() == 2:
		_start = Vector2(float(st[0]), float(st[1]))
	var world: Array = []
	for s in _stops:
		world.append(_pos(s))
	var lo := _start
	var hi := _start
	for p in world:
		lo = lo.min(p)
		hi = hi.max(p)
	var pad := 46.0
	var span := (hi - lo).max(Vector2(200, 200))
	var sc: float = minf((MAP_SIZE.x - pad * 2.0) / span.x, (MAP_SIZE.y - pad * 2.0) / span.y)
	var off := (MAP_SIZE - span * sc) * 0.5 - lo * sc
	_sc = sc
	_off = off
	_project_map()
	_start_px = _start * sc + off
	for p in world:
		_true_px.append((p as Vector2) * sc + off)
	_pin_px = _true_px.duplicate()
	for _it in 80:
		for i in _pin_px.size():
			for j in range(i + 1, _pin_px.size()):
				var d: Vector2 = _pin_px[j] - _pin_px[i]
				var l := d.length()
				if l < PIN_GAP:
					var push := (d / l if l > 0.01 else Vector2.RIGHT.rotated(float(j))) * (PIN_GAP - l) * 0.5
					_pin_px[i] -= push
					_pin_px[j] += push
			var away: Vector2 = _pin_px[i] - _start_px
			if away.length() < PIN_GAP:          # keep clear of the start marker
				_pin_px[i] = _start_px + (away.normalized() if away.length() > 0.01 else Vector2.UP) * PIN_GAP
			_pin_px[i] = (_pin_px[i] as Vector2).clamp(Vector2(PIN_R + 2, PIN_R + 2), MAP_SIZE - Vector2(PIN_R + 2, PIN_R + 2))

static func _load_map() -> void:
	if not _map_data.is_empty() or not FileAccess.file_exists(MAP_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
	if parsed is Dictionary:
		_map_data = parsed

## Put the baked roads + buildings onto the map once (only what's on screen),
## roads grouped by drawn width so each width is one draw_multiline.
func _project_map() -> void:
	var view := Rect2(Vector2(-20, -20), MAP_SIZE + Vector2(40, 40))
	for r in _md.get("roads", []):
		var a := Vector2(float(r[0]), float(r[1])) * _sc + _off
		var b := Vector2(float(r[2]), float(r[3])) * _sc + _off
		if not view.intersects(Rect2(a, Vector2.ZERO).expand(b)):
			continue
		var w: float = maxf(1.5, snappedf(float(r[4]) * 2.0 * _sc, 0.5))
		if not _road_px.has(w):
			_road_px[w] = PackedVector2Array()
		_road_px[w].append_array([a, b])
	for pair in [["slabs", _slab_px], ["blocks", _block_px]]:
		for flat in _md.get(pair[0], []):
			var poly := PackedVector2Array()
			var box := Rect2()
			for k in range(0, (flat as Array).size(), 2):
				var v := Vector2(float(flat[k]), float(flat[k + 1])) * _sc + _off
				poly.append(v)
				box = Rect2(v, Vector2.ZERO) if k == 0 else box.expand(v)
			if poly.size() >= 3 and view.intersects(box):
				(pair[1] as Array).append(poly)
	# the district streets run between the sidewalk blocks: a road band around each
	for poly in _slab_px:
		for grown in Geometry2D.offset_polygon(poly, maxf(2.0, STREET_HALF_M * _sc)):
			_area_px.append(grown)

func _area(s: Dictionary) -> String:
	if _nh:
		return str(DeliveryRoutes.nh_stop_info(str(s["name"])).get("area", ""))
	return str(DeliveryRoutes.HEIGHTS_AREAS.get(str(s["name"]), "The Heights")).trim_prefix("The Heights · ")

func _toggle(i: int) -> void:
	if _order.has(i):
		_order.erase(i)          # later stops move up one
	else:
		_order.append(i)
	_refresh()

func _fill_rest() -> void:
	for i in _stops.size():
		if not _order.has(i):
			_order.append(i)
	_refresh()
	_done_btn.grab_focus()

func _set_hi(i: int) -> void:
	_hi = i
	_map.queue_redraw()

func _refresh() -> void:
	for i in _btns.size():
		var s: Dictionary = _stops[i]
		var n := _order.find(i)
		(_btns[i] as Button).text = "%s   %s   ·  %s" % [(" %d " % (n + 1)) if n >= 0 else " — ", s["name"], _area(s)]
		(_btns[i] as Button).modulate = Color(1, 0.92, 0.55) if n >= 0 else Color(1, 1, 1)
	var all := _order.size() == _stops.size()
	_done_btn.disabled = not all
	_done_btn.text = "Next: pick your car" if all \
		else "Set route  (%d of %d numbered)" % [_order.size(), _stops.size()]
	var metres := 0.0
	var at := _start
	for i in _order:
		var p: Vector2 = _pos(_stops[i])
		metres += at.distance_to(p)
		at = p
	_info.text = "Route so far: %d stop%s  ·  ≈ %.1f mi as the crow flies" % [_order.size(),
		"" if _order.size() == 1 else "s", metres / 1609.34] if not _order.is_empty() else "No stops numbered yet."
	_map.queue_redraw()

func _finish() -> void:
	if _order.size() != _stops.size():
		return
	var out: Array = _order.map(func(i): return _stops[i])
	queue_free()
	finished.emit(out)

func _on_map_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var h := _pin_at((e as InputEventMouseMotion).position)
		if h != _hi and h >= 0:
			_set_hi(h)
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var i := _pin_at((e as InputEventMouseButton).position)
		if i >= 0:
			_toggle(i)
			(_btns[i] as Button).grab_focus()
			_map.accept_event()

func _pin_at(pos: Vector2) -> int:
	var best := -1
	var best_d := PIN_R + 6.0
	for i in _pin_px.size():
		var d := pos.distance_to(_pin_px[i])
		if d < best_d:
			best_d = d
			best = i
	return best

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if not _order.is_empty():
			_order.pop_back()
			_refresh()
		else:
			_back()

func _back() -> void:
	queue_free()
	skipped.emit()

func _draw_map() -> void:
	var font := ThemeDB.fallback_font
	# the borough, drawn like the delivery phone: ground, buildings, white-edged roads
	_map.draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), GROUND)
	for poly in _area_px:
		_map.draw_colored_polygon(poly, ROAD)
	for poly in _slab_px:
		_map.draw_colored_polygon(poly, SIDEWALK)
	for poly in _block_px:
		_map.draw_colored_polygon(poly, BUILDING)
	for w in _road_px:
		_map.draw_multiline(_road_px[w], Color(1, 1, 1), w + 2.0)
	for w in _road_px:
		_map.draw_multiline(_road_px[w], ROAD, w)
	_map.draw_rect(Rect2(Vector2.ZERO, MAP_SIZE), Color(0.2, 0.24, 0.2), false, 2.0)
	_map.draw_circle(Vector2(MAP_SIZE.x - 22, 22), 15.0, Color(1, 1, 1, 0.85))
	_map.draw_string(font, Vector2(MAP_SIZE.x - 37, 28), "N", HORIZONTAL_ALIGNMENT_CENTER, 30, 15, Color(0.8, 0.1, 0.1))
	# district labels, beside their shops (left of the pins, or right if there's no room)
	for dist in ["Mill District", "Main Street"]:
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for i in _stops.size():
			if _area(_stops[i]).begins_with(dist):
				lo = lo.min(_pin_px[i])
				hi = hi.max(_pin_px[i])
		if lo.x == INF:
			continue
		var label: String = dist.to_upper()
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var x := lo.x - PIN_R - 12.0 - w
		if x < 6.0:
			x = hi.x + PIN_R + 12.0
		_label(font, Vector2(x, (lo.y + hi.y) * 0.5 + 5.0), label, 14, Color(0.2, 0.3, 0.2))
	# the start (where the drive drops you in)
	_map.draw_circle(_start_px, 10.0, Color(1, 1, 1))
	_map.draw_circle(_start_px, 8.0, Color(0.15, 0.45, 1.0))
	_label(font, _start_px + Vector2(14, 5), "Start", 13, Color(0.1, 0.3, 0.75))
	# the route so far
	var at := _start_px
	for i in _order:
		var p: Vector2 = _pin_px[i]
		_map.draw_line(at, p, Color(1, 1, 1, 0.9), 6.0, true)
		_map.draw_line(at, p, Color(0.95, 0.45, 0.05), 3.5, true)
		at = p
	# pins
	for i in _stops.size():
		var t: Vector2 = _true_px[i]
		var p: Vector2 = _pin_px[i]
		if t.distance_to(p) > 3.0:
			_map.draw_line(t, p, Color(0, 0, 0, 0.45), 1.0)
			_map.draw_circle(t, 2.5, Color(0, 0, 0, 0.6))
		var n := _order.find(i)
		var fill := Color(1.0, 0.82, 0.25) if n >= 0 else Color(1, 1, 1)
		if i == _hi:
			_map.draw_circle(p, PIN_R + 4.0, Color(0.15, 0.45, 1.0))
		_map.draw_circle(p, PIN_R, fill)
		_map.draw_arc(p, PIN_R, 0.0, TAU, 24, Color(0, 0, 0, 0.7), 2.0)
		var txt := str(n + 1) if n >= 0 else "•"
		_map.draw_string(font, p + Vector2(-PIN_R, 6), txt, HORIZONTAL_ALIGNMENT_CENTER, PIN_R * 2.0, 16, Color(0.1, 0.1, 0.1))
	# the highlighted shop's name
	if _hi >= 0 and _hi < _stops.size():
		var p: Vector2 = _pin_px[_hi]
		var name := str(_stops[_hi]["name"])
		var w := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var lp := Vector2(p.x + PIN_R + 6.0, p.y + 5.0)
		if lp.x + w > MAP_SIZE.x - 4.0:
			lp.x = p.x - PIN_R - 6.0 - w
		_map.draw_rect(Rect2(lp + Vector2(-4, -15), Vector2(w + 8, 20)), Color(0, 0, 0, 0.75))
		_map.draw_string(font, lp, name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1))

## Map text with a light halo so it reads over roads and buildings.
func _label(font: Font, pos: Vector2, text: String, size: int, col: Color) -> void:
	_map.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(1, 1, 1, 0.85))
	_map.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## Where a stop is on the map (world xz).
func _pos(s: Dictionary) -> Vector2:
	if _nh:
		return DeliveryRoutes.nh_stop_info(str(s["name"])).get("pos", _start)
	return DeliveryRoutes.HEIGHTS_MAP_POS.get(str(s["name"]), _start)

## A daily route's map in the same shape as heights_map.json: roads as flat
## [x1, z1, x2, z2, half-width] segments from its road polylines, and
## the start = where the drive puts the van (the ring road's first point).
static func _nh_map(map: String) -> Dictionary:
	if _nh_data.has(map):
		return _nh_data[map]
	var d: Dictionary = DeliveryRoutes.nh_map_data(map)
	var roads: Array = []
	var hw := { "main": 9.0, "local": 6.0, "shortcut": 4.0, "gravel": 4.0 }
	for kind in d.get("roads", {}):
		for line in d["roads"][kind]:
			for k in range((line as Array).size() - 1):
				roads.append([float(line[k][0]), float(line[k][1]), float(line[k + 1][0]), float(line[k + 1][1]), float(hw.get(kind, 6.0))])
	var ring: Array = d.get("ring", [])
	for k in ring.size():
		var a = ring[k]
		var b = ring[(k + 1) % ring.size()]
		roads.append([float(a[0]), float(a[1]), float(b[0]), float(b[1]), 8.0])
	_nh_data[map] = { "roads": roads, "start": [float(ring[0][0]), float(ring[0][1])] if not ring.is_empty() else [0.0, 0.0] }
	return _nh_data[map]
