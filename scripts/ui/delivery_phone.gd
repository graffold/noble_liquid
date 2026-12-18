# delivery_phone.gd — the GPS phone you can pull out on a delivery run.
#
# gps_phone (G / Back) brings it up: a north-up map of the district with every
# stop that ordered today pinned by its invoice number (the page showing in the
# invoice book is highlighted, delivered ones are greyed), and where the van is.
# Looking costs time — the world pauses while it's up and the clock jumps
# LOOK_MINUTES — unlike flipping the invoice book, which is free.
#
# The driver (DeliveryRouteDriver) feeds it: roads [[Vector2 a, Vector2 b, hw]]
# and blocks [PackedVector2Array] in world xz, and pins()/van() callables.
class_name DeliveryPhone
extends CanvasLayer

signal opened
signal closed

const LOOK_MINUTES: float = 5.0
const PHONE := Vector2(380, 670)

var roads: Array = []
var blocks: Array = []
var pins_source: Callable          # -> [{pos: Vector2, no, name, dir, current, delivered}]
var van_source: Callable           # -> [Vector2 pos, Vector2 forward] (world xz)
var is_open: bool = false

var _root: Control
var _map: Control
var _list: Label
var _title: Label

func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var body := Panel.new()
	body.set_anchors_preset(Control.PRESET_CENTER)
	body.size = PHONE
	body.position = -PHONE * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.09)
	sb.set_corner_radius_all(42)
	sb.border_color = Color(0.32, 0.33, 0.37)
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 18
	body.add_theme_stylebox_override("panel", sb)
	_root.add_child(body)
	var screen := Panel.new()
	screen.position = Vector2(16, 48)
	screen.size = Vector2(PHONE.x - 32, PHONE.y - 96)
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color(0.93, 0.94, 0.90)
	ss.set_corner_radius_all(18)
	screen.add_theme_stylebox_override("panel", ss)
	screen.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	body.add_child(screen)
	_title = Label.new()
	_title.position = Vector2(14, 8)
	_title.size = Vector2(screen.size.x - 28, 24)
	_title.add_theme_font_size_override("font_size", 15)
	_title.add_theme_color_override("font_color", Color(0.15, 0.17, 0.22))
	screen.add_child(_title)
	_map = Control.new()
	_map.position = Vector2(8, 36)
	_map.size = Vector2(screen.size.x - 16, 352)
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	screen.add_child(_map)
	_list = Label.new()
	_list.position = Vector2(14, 394)
	_list.size = Vector2(screen.size.x - 28, screen.size.y - 400)
	_list.add_theme_font_size_override("font_size", 13)
	_list.add_theme_color_override("font_color", Color(0.12, 0.13, 0.18))
	_list.clip_text = true
	screen.add_child(_list)
	var notch := ColorRect.new()
	notch.color = Color(0.02, 0.02, 0.03)
	notch.position = Vector2(PHONE.x * 0.5 - 40, 20)
	notch.size = Vector2(80, 12)
	body.add_child(notch)
	var foot := Label.new()
	foot.text = "G / Back / Esc — put the phone away"
	foot.position = Vector2(0, PHONE.y - 40)
	foot.size = Vector2(PHONE.x, 24)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	body.add_child(foot)

func _unhandled_input(e: InputEvent) -> void:
	if is_open:
		if e.is_action_pressed("gps_phone") or e.is_action_pressed("pause") or e.is_action_pressed("ui_cancel"):
			close()
			get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("gps_phone") and not get_tree().paused:
		open()
		get_viewport().set_input_as_handled()

func open() -> void:
	if is_open:
		return
	is_open = true
	get_tree().paused = true
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(LOOK_MINUTES)
	var clock := ""
	if tm and tm.get("minute_of_day") != null:
		clock = DeliveryRoutes._clock(float(tm.minute_of_day) / 60.0)
	_title.text = "Orders · The Heights    %s  (+%d min)" % [clock, int(LOOK_MINUTES)]
	var lines: Array = []
	for p in _pins():
		lines.append("%s #%05d  %s — %s" % ["✔" if p["delivered"] else ("▶" if p["current"] else "•"),
			int(p["no"]), p["name"], p["dir"]])
	_list.text = "\n".join(lines) if not lines.is_empty() else "No orders today."
	_root.visible = true
	_map.queue_redraw()
	opened.emit()

func close() -> void:
	if not is_open:
		return
	is_open = false
	_root.visible = false
	get_tree().paused = false
	closed.emit()

func _pins() -> Array:
	return pins_source.call() if pins_source.is_valid() else []

# ── the map ──────────────────────────────────────────────────────────────────

func _draw_map() -> void:
	var pins := _pins()
	var van: Array = van_source.call() if van_source.is_valid() else []
	# frame every pin + the van (+ a margin), north up
	var pts: Array = []
	for p in pins:
		pts.append(p["pos"])
	if not van.is_empty():
		pts.append(van[0])
	if pts.is_empty():
		return
	var lo: Vector2 = pts[0]
	var hi: Vector2 = pts[0]
	for p in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var span: Vector2 = (hi - lo).max(Vector2(260, 260)) * 1.25
	var mid: Vector2 = (lo + hi) * 0.5
	var sz: Vector2 = _map.size
	var k: float = minf(sz.x / span.x, sz.y / span.y)
	var to_map := func(w: Vector2) -> Vector2: return sz * 0.5 + (w - mid) * k
	_map.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.80, 0.86, 0.74))
	for b in blocks:
		var poly := PackedVector2Array()
		for v in b:
			poly.append(to_map.call(v))
		_map.draw_colored_polygon(poly, Color(0.66, 0.64, 0.62))
	for r in roads:
		var w: float = maxf(2.0, float(r[2]) * 2.0 * k)
		_map.draw_line(to_map.call(r[0]), to_map.call(r[1]), Color(1, 1, 1), w + 2.0)
	for r in roads:
		var w: float = maxf(1.5, float(r[2]) * 2.0 * k)
		_map.draw_line(to_map.call(r[0]), to_map.call(r[1]), Color(0.42, 0.43, 0.47), w)
	var font: Font = ThemeDB.fallback_font
	for p in pins:
		var at: Vector2 = to_map.call(p["pos"])
		var col := Color(0.55, 0.55, 0.55) if p["delivered"] else (Color(1.0, 0.72, 0.1) if p["current"] else Color(0.86, 0.15, 0.2))
		_map.draw_circle(at + Vector2(0, -12), 11.0, Color(0, 0, 0, 0.6))
		_map.draw_circle(at + Vector2(0, -12), 9.5, col)
		_map.draw_colored_polygon(PackedVector2Array([at + Vector2(-6, -6), at + Vector2(6, -6), at]), col)
		_map.draw_string(font, at + Vector2(-14, -8), str(int(p["no"]) % 1000), HORIZONTAL_ALIGNMENT_CENTER, 28, 11, Color(0, 0, 0))
	if not van.is_empty():
		var at: Vector2 = to_map.call(van[0])
		var f: Vector2 = (van[1] as Vector2).normalized()
		var r := Vector2(-f.y, f.x)
		var tri := PackedVector2Array([at + f * 11.0, at - f * 7.0 + r * 7.0, at - f * 3.0, at - f * 7.0 - r * 7.0])
		_map.draw_colored_polygon(tri, Color(0.15, 0.45, 1.0))
		_map.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[3], tri[0]]), Color(1, 1, 1), 1.5)
	# compass
	_map.draw_circle(Vector2(sz.x - 22, 22), 15.0, Color(1, 1, 1, 0.85))
	_map.draw_string(font, Vector2(sz.x - 37, 28), "N", HORIZONTAL_ALIGNMENT_CENTER, 30, 15, Color(0.8, 0.1, 0.1))
