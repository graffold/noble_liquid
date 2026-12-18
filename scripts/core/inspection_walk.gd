# inspection_walk.gd — the inspector's visit you watch play out.
#
# Spawned by InspectionState.start_visit() into the brewery scene. A clipboard-
# carrying inspector walks in the door and visits every stop (already graded by
# InspectionState.run_checks — so nothing can be fixed once they're in). At each
# stop a green check or a red cross pops up with a short note. Then they walk
# back to the door and you get the report card (InspectionState.finish_visit()
# charges any fine + books a follow-up).
#
# [F] / pad Y fast-forwards; [Enter]/(A) on the banner button skips to the report.
extends Node2D

const SPEED: float = 170.0
const FF_MULT: float = 4.0
const PAUSE_AT_STOP: float = 0.55

var visit: Dictionary = {}

var _stops: Array = []
var _i: int = 0
var _pos: Vector2 = Vector2.ZERO
var _door: Vector2 = Vector2.ZERO
var _wait: float = 0.0
var _phase: String = "walk"      # walk → pause → home → report
var _ff: bool = false
var _inspector: Node2D = null
var _cam: Camera2D = null
var _banner: CanvasLayer = null
var _banner_lbl: Label = null
var _markers: Array = []
var _report_layer: CanvasLayer = null

func _ready() -> void:
	z_index = 60
	_stops = visit.get("stops", [])
	_door = InspectionWalk_door(get_tree().current_scene)
	_pos = _door
	_inspector = InspectorFigure.new()
	_inspector.z_index = 60
	add_child(_inspector)
	_inspector.global_position = _pos
	_cam = Camera2D.new()
	var old := get_viewport().get_camera_2d()
	_cam.zoom = old.zoom if old else Vector2(1.5, 1.5)
	if old:
		_cam.limit_left = old.limit_left
		_cam.limit_top = old.limit_top
		_cam.limit_right = old.limit_right
		_cam.limit_bottom = old.limit_bottom
		_cam.position_smoothing_enabled = true
	_inspector.add_child(_cam)
	_cam.make_current()
	_build_banner()
	if _stops.is_empty():
		_phase = "home"

static func InspectionWalk_door(scene: Node) -> Vector2:
	var door := scene.get_node_or_null("World/DoorToOutside") as Node2D if scene else null
	return door.global_position if door else Vector2(1650, 700)

func _build_banner() -> void:
	_banner = CanvasLayer.new()
	_banner.layer = 85
	add_child(_banner)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.offset_left = -300; panel.offset_right = 300
	panel.offset_top = 12; panel.offset_bottom = 64
	_banner.add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	panel.add_child(h)
	_banner_lbl = Label.new()
	_banner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_lbl.add_theme_font_size_override("font_size", 14)
	_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(_banner_lbl)
	var skip := Button.new()
	skip.text = "Skip to report"
	skip.focus_mode = Control.FOCUS_NONE
	skip.pressed.connect(_skip)
	h.add_child(skip)
	_update_banner()

func _update_banner() -> void:
	if _banner_lbl == null:
		return
	var reason := str(visit.get("reason", "routine")).replace("_", "-")
	_banner_lbl.text = "%s inspection (%s visit) — stop %d of %d.  [F] / (Y) fast-forward%s" % [
			_cap(Inspections._kinds_text(visit.get("kinds", []))), reason,
			mini(_i + 1, _stops.size()), _stops.size(), "  ▶▶" if _ff else ""]

func _input(event: InputEvent) -> void:
	if _report_layer != null:
		return
	var ff: bool = (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y)
	if ff:
		_ff = not _ff
		_update_banner()
		get_viewport().set_input_as_handled()

func _skip() -> void:
	while _i < _stops.size():
		_pop_marker(_stops[_i])
		_i += 1
	_show_report()

func _process(delta: float) -> void:
	if _report_layer != null:
		return
	# keep the view on the inspector (other systems re-make the player camera current)
	if _cam and get_viewport().get_camera_2d() != _cam:
		_cam.make_current()
	var step := SPEED * delta * (FF_MULT if _ff else 1.0)
	match _phase:
		"walk":
			var target: Vector2 = _stops[_i]["pos"]
			_pos = _pos.move_toward(target, step)
			_inspector.global_position = _pos
			if _pos.distance_to(target) < 1.0:
				_pop_marker(_stops[_i])
				_wait = PAUSE_AT_STOP / (FF_MULT if _ff else 1.0)
				_phase = "pause"
		"pause":
			_wait -= delta
			if _wait <= 0.0:
				_i += 1
				_update_banner()
				_phase = "walk" if _i < _stops.size() else "home"
		"home":
			_pos = _pos.move_toward(_door, step)
			_inspector.global_position = _pos
			if _pos.distance_to(_door) < 1.0:
				_show_report()

func _pop_marker(s: Dictionary) -> void:
	var m := StopMarker.new()
	m.ok = bool(s.get("ok", true))
	m.major = str(s.get("severity", "")) == "major"
	m.note = "" if m.ok else "%s: %s" % [s.get("what", ""), s.get("note", "")]
	m.z_index = 80
	add_child(m)
	m.global_position = s["pos"]
	_markers.append(m)

# ── Report card ───────────────────────────────────────────────────────────────

func _show_report() -> void:
	if _report_layer != null:
		return
	var st = get_node_or_null("/root/InspectionState")
	var report: Dictionary = st.finish_visit() if st else {}
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_report_layer = CanvasLayer.new()
	_report_layer.layer = 92
	_report_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	add_child(_report_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	_report_layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -280; panel.offset_right = 280; panel.offset_top = -230; panel.offset_bottom = 230
	_report_layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var passed: bool = bool(report.get("passed", true))
	v.add_child(_lbl("Inspection Report", 20, Color(0.85, 0.8, 0.6)))
	v.add_child(_lbl("%s  ·  %s visit  ·  Day %d" % [_cap(Inspections._kinds_text(report.get("kinds", []))),
			str(report.get("reason", "routine")).replace("_", "-"), int(report.get("day", 0))], 12, Color(0.65, 0.62, 0.55)))
	v.add_child(_lbl("PASSED" if passed else "FAILED", 30, Color(0.45, 0.9, 0.5) if passed else Color(1.0, 0.4, 0.3)))
	var total := _stops.size()
	var bad: Array = report.get("findings", [])
	v.add_child(_lbl("%d of %d checks passed  ·  %d major, %d minor problem%s" % [total - bad.size(), total,
			int(report.get("majors", 0)), int(report.get("minors", 0)), "" if int(report.get("minors", 0)) == 1 else "s"],
			13, Color(0.8, 0.78, 0.7)))
	v.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 170)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	if bad.is_empty():
		list.add_child(_lbl("Nothing to write up. Keep it this way.", 13, Color(0.6, 0.85, 0.6)))
	for f in bad:
		var major: bool = str(f.get("severity", "")) == "major"
		list.add_child(_lbl("%s  %s — %s  (%s, %s)" % ["■" if major else "•", f.get("what", ""), f.get("note", ""),
				str(f.get("kind", "")).capitalize(), "MAJOR" if major else "minor"], 13,
				Color(1.0, 0.5, 0.4) if major else Color(1.0, 0.8, 0.45), HORIZONTAL_ALIGNMENT_LEFT))
	v.add_child(HSeparator.new())
	var rule := "Fails on 1 major or %d minor problems." % Inspections.MINORS_TO_FAIL
	if passed:
		v.add_child(_lbl(rule, 11, Color(0.6, 0.6, 0.55)))
	else:
		v.add_child(_lbl("Fine: $%d   ($%d per minor, $%d per major)" % [int(report.get("fine", 0)),
				int(Inspections.FINE_MINOR), int(Inspections.FINE_MAJOR)], 14, Color(1.0, 0.6, 0.45)))
		v.add_child(_lbl("They'll be back for a follow-up on Day %d (in %d days). %s" % [int(report.get("follow_up_day", 0)),
				Inspections.FOLLOW_UP_DAYS, rule], 12, Color(0.8, 0.75, 0.65)))
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(110, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)
	close.call_deferred("grab_focus")

## First letter up, rest untouched (keeps "OSHA" / "TTB" in caps).
static func _cap(s: String) -> String:
	return s.substr(0, 1).to_upper() + s.substr(1) if s != "" else s

func _lbl(t: String, size: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	var pm = get_node_or_null("/root/PlayerMover")
	var pc = pm.get("camera") if pm else null
	if pc is Camera2D and is_instance_valid(pc):
		(pc as Camera2D).make_current()
	queue_free()


## The inspector: dark suit, hat, clipboard (drawn, ~player height).
class InspectorFigure extends Node2D:
	func _draw() -> void:
		draw_circle(Vector2(0, 2), 12.0, Color(0, 0, 0, 0.25))                       # shadow
		draw_rect(Rect2(-7, -30, 14, 30), Color(0.16, 0.20, 0.30))                    # suit
		draw_rect(Rect2(-7, -30, 14, 4), Color(0.85, 0.85, 0.82))                     # collar
		draw_circle(Vector2(0, -38), 7.0, Color(0.87, 0.70, 0.56))                    # head
		draw_rect(Rect2(-9, -47, 18, 3), Color(0.12, 0.12, 0.14))                     # hat brim
		draw_rect(Rect2(-6, -53, 12, 7), Color(0.12, 0.12, 0.14))                     # hat
		draw_rect(Rect2(6, -24, 10, 13), Color(0.55, 0.40, 0.22))                     # clipboard
		draw_rect(Rect2(7.5, -22, 7, 9), Color(0.97, 0.97, 0.94))
		draw_line(Vector2(8.5, -19), Vector2(13, -19), Color(0.3, 0.3, 0.3), 1.0)
		draw_line(Vector2(8.5, -16), Vector2(13, -16), Color(0.3, 0.3, 0.3), 1.0)

## A green check / red cross over a stop, with the write-up underneath.
class StopMarker extends Node2D:
	var ok: bool = true
	var major: bool = false
	var note: String = ""
	func _draw() -> void:
		var c := Vector2(0, -44)
		var col := Color(0.25, 0.75, 0.35) if ok else (Color(0.85, 0.20, 0.15) if major else Color(0.95, 0.55, 0.15))
		draw_circle(c, 10.0, Color(0.05, 0.05, 0.05, 0.6))
		draw_circle(c, 9.0, col)
		if ok:
			draw_polyline(PackedVector2Array([c + Vector2(-4.5, 0), c + Vector2(-1, 3.5), c + Vector2(5, -4)]), Color.WHITE, 2.2)
		else:
			draw_line(c + Vector2(-4, -4), c + Vector2(4, 4), Color.WHITE, 2.2)
			draw_line(c + Vector2(4, -4), c + Vector2(-4, 4), Color.WHITE, 2.2)
		if note != "":
			var f := ThemeDB.fallback_font
			var w := f.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			draw_rect(Rect2(c.x - w * 0.5 - 3, c.y + 12, w + 6, 13), Color(0.05, 0.05, 0.05, 0.75))
			draw_string(f, Vector2(c.x - w * 0.5, c.y + 22), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.9, 0.8))
