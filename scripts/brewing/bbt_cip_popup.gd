# bbt_cip_popup.gd — Head-on view of a Bright Beer Tank showing valve positions
# BBTs differ from fermentors:
#   - Shallow / almost flat bottom (no steep cone)
#   - NO racking arm
#   - Bottom drain valve (center bottom)
#   - Blow Off Arm valve (right side, near top of body)
#   - CIP Spray Ball pathway valve (left side, same height as blow off)
#
# Each valve is drawn as two triangles facing each other (butterfly valve style).
extends CanvasLayer
class_name BbtCipPopup

signal cip_complete()

var _tank = null  # BrightTank reference (untyped)
var _tank_drawing: Control = null

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

func open_for_tank(tank) -> void:
	_tank = tank

	var ms = _get_menu_stack()
	if ms:
		ms.push()

	# See-through backdrop: the tank stays visible and its valves glow (user 12-08)
	var bg := ColorRect.new()
	bg.color = WorldPickHighlight.BACKDROP
	bg.set_meta("pad_modal", true)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close()
	)
	add_child(bg)

	# Main panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 480)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -250
	panel.offset_top = -240
	panel.offset_right = 250
	panel.offset_bottom = 240
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "CIP — Bright Tank #%d" % _tank.tank_id
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Click valves to connect hoses for cleaning"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# Tank drawing area
	_tank_drawing = BbtDiagram.new()
	_tank_drawing.custom_minimum_size = Vector2(460, 320)
	_tank_drawing.cip_popup = self
	vbox.add_child(_tank_drawing)

	# Clean button
	var clean_btn := Button.new()
	clean_btn.text = "Run CIP Cycle"
	clean_btn.custom_minimum_size = Vector2(0, 40)
	clean_btn.tooltip_text = "Start the clean-in-place cycle (connect hoses first in future)"
	clean_btn.pressed.connect(func():
		cip_complete.emit()
		_close()
	)
	vbox.add_child(clean_btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close())
	vbox.add_child(close_btn)
	# Menu moves off the tank; the hovered / pad-picked valve glows on the tank.
	WorldPickHighlight.attach_valves(self, panel, _tank, _tank_drawing,
			BbtHoseValvePicker.VALVE_OFFSETS.keys(), BbtHoseValvePicker.VALVE_OFFSETS,
			BbtHoseValvePicker.VALVE_NAMES)

func _close() -> void:
	var ms = _get_menu_stack()
	if ms:
		ms.pop()
	queue_free()

func _get_menu_stack():
	if _tank:
		return _tank.get_node_or_null("/root/MenuStack")
	return null

func _on_valve_clicked(valve_id: String) -> void:
	print("[BbtCipPopup] Valve clicked: %s" % valve_id)

# ─── Inner class: BBT Diagram ──────────────────────────────────────────
# Draws a head-on view of a bright tank — wider body, shallow bottom, no racking arm

class BbtDiagram extends Control:
	var cip_popup = null

	var _valve_rects: Dictionary = {}
	var _hovered_valve: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		# pad / keyboard: arrows hop between valves, A / E picks (PadUI.valve_nav)
		focus_mode = Control.FOCUS_ALL
		call_deferred("grab_focus")

	func _gui_input(event: InputEvent) -> void:
		var pad_ui = get_node_or_null("/root/PadUI")
		if pad_ui and pad_ui.valve_nav(self, event):
			return
		if event is InputEventMouseMotion:
			var old_hover = _hovered_valve
			_hovered_valve = ""
			for valve_id in _valve_rects:
				if _valve_rects[valve_id].has_point(event.position):
					_hovered_valve = valve_id
					break
			if _hovered_valve != old_hover:
				queue_redraw()

		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			for valve_id in _valve_rects:
				if _valve_rects[valve_id].has_point(event.position):
					if cip_popup:
						cip_popup._on_valve_clicked(valve_id)
					break

	func _draw() -> void:
		var w = size.x
		var h = size.y
		var cx = w / 2.0

		# BBT is wider and shorter than a fermentor
		var tank_width = 200.0
		var tank_body_top = 30.0
		var tank_body_bottom = h - 80.0
		# Shallow bottom — barely dips down (not a steep cone like FMTs)
		var bottom_dip = 18.0  # how far the shallow dish curves down
		var bottom_lowest = tank_body_bottom + bottom_dip

		# ── Tank body (cylinder, front view = rectangle) ──
		var body_rect = Rect2(cx - tank_width / 2.0, tank_body_top, tank_width, tank_body_bottom - tank_body_top)
		draw_rect(body_rect, Color(0.44, 0.46, 0.50, 1.0), true)
		draw_rect(body_rect, Color(0.32, 0.34, 0.37, 1.0), false, 2.0)

		# ── Dome top (same as FMT) ──
		var dome_points: PackedVector2Array = PackedVector2Array()
		for i in range(21):
			var angle = PI + (PI * i / 20.0)
			var px = cx + cos(angle) * (tank_width / 2.0)
			var py = tank_body_top + sin(angle) * 22.0
			dome_points.append(Vector2(px, py))
		var dome_colors: PackedColorArray = PackedColorArray()
		for i in range(dome_points.size()):
			dome_colors.append(Color(0.50, 0.52, 0.56, 1.0))
		if dome_points.size() >= 3:
			draw_polygon(dome_points, dome_colors)
		for i in range(dome_points.size() - 1):
			draw_line(dome_points[i], dome_points[i + 1], Color(0.32, 0.34, 0.37), 2.0)

		# ── Shallow dish bottom (gentle curve, not a cone) ──
		# Draw as a shallow arc from left edge to right edge
		var dish_points: PackedVector2Array = PackedVector2Array()
		var dish_steps = 24
		for i in range(dish_steps + 1):
			var t = float(i) / float(dish_steps)
			var px = (cx - tank_width / 2.0) + t * tank_width
			# Parabolic curve: deepest at center, flat at edges
			var normalized = (t - 0.5) * 2.0  # -1 to 1
			var py = tank_body_bottom + bottom_dip * (1.0 - normalized * normalized)
			dish_points.append(Vector2(px, py))

		# Fill the dish area
		var dish_fill: PackedVector2Array = PackedVector2Array()
		dish_fill.append(Vector2(cx - tank_width / 2.0, tank_body_bottom))
		dish_fill.append_array(dish_points)
		dish_fill.append(Vector2(cx + tank_width / 2.0, tank_body_bottom))
		var dish_fill_colors: PackedColorArray = PackedColorArray()
		for i in range(dish_fill.size()):
			dish_fill_colors.append(Color(0.40, 0.42, 0.46, 1.0))
		if dish_fill.size() >= 3:
			draw_polygon(dish_fill, dish_fill_colors)

		# Dish outline
		for i in range(dish_points.size() - 1):
			draw_line(dish_points[i], dish_points[i + 1], Color(0.30, 0.32, 0.35), 2.0)

		# ── Legs (BBTs often sit on short legs) ──
		var leg_width = 8.0
		var leg_height = 20.0
		var leg_y = bottom_lowest + 2
		var leg_color = Color(0.35, 0.37, 0.40)
		# Left leg
		draw_rect(Rect2(cx - tank_width / 3.0 - leg_width / 2.0, leg_y, leg_width, leg_height), leg_color, true)
		# Right leg
		draw_rect(Rect2(cx + tank_width / 3.0 - leg_width / 2.0, leg_y, leg_width, leg_height), leg_color, true)

		# ── Valve positions ──
		_valve_rects.clear()

		# 1) Bottom Drain — center of the shallow dish bottom
		var drain_pos = Vector2(cx, bottom_lowest + 4)
		_draw_butterfly_valve(drain_pos, "bottom_drain", "Bottom Drain")

		# 2) Blow Off Arm — right side, near top of the tank body
		var arm_y = tank_body_top + (tank_body_bottom - tank_body_top) * 0.25
		var blow_off_pos = Vector2(cx + tank_width / 2.0 + 8, arm_y)
		_draw_butterfly_valve(blow_off_pos, "blow_off", "Blow Off")

		# 3) CIP Spray Ball pathway — left side, same height as blow off
		var cip_pos = Vector2(cx - tank_width / 2.0 - 8, arm_y)
		_draw_butterfly_valve(cip_pos, "cip_sprayball", "CIP / Spray Ball")

		# ── Pipe stubs connecting side valves to tank wall ──
		draw_line(Vector2(cx + tank_width / 2.0, arm_y),
				  Vector2(cx + tank_width / 2.0 + 8, arm_y),
				  Color(0.35, 0.37, 0.40), 3.0)
		draw_line(Vector2(cx - tank_width / 2.0, arm_y),
				  Vector2(cx - tank_width / 2.0 - 8, arm_y),
				  Color(0.35, 0.37, 0.40), 3.0)

		# ── Drain pipe stub going down from dish center ──
		draw_line(Vector2(cx, bottom_lowest),
				  Vector2(cx, bottom_lowest + 4),
				  Color(0.35, 0.37, 0.40), 3.0)

		# ── Label at top ──
		draw_string(ThemeDB.fallback_font, Vector2(cx - 50, 22), "BRIGHT TANK",
					HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(0.7, 0.68, 0.6))

	## Draw a butterfly valve: two triangles facing each other (like a bowtie)
	func _draw_butterfly_valve(pos: Vector2, valve_id: String, label_text: String) -> void:
		var tri_size = 12.0
		var gap = 2.0
		var is_hovered = (_hovered_valve == valve_id)

		var col = Color(0.6, 0.55, 0.45) if not is_hovered else Color(0.85, 0.75, 0.50)
		var outline_col = Color(0.35, 0.33, 0.28) if not is_hovered else Color(0.5, 0.45, 0.30)

		# Left triangle (pointing right)
		var left_tri = PackedVector2Array([
			Vector2(pos.x - gap - tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x - gap - tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x - gap, pos.y),
		])
		var left_cols = PackedColorArray([col, col, col])
		draw_polygon(left_tri, left_cols)
		draw_line(left_tri[0], left_tri[1], outline_col, 1.5)
		draw_line(left_tri[1], left_tri[2], outline_col, 1.5)
		draw_line(left_tri[2], left_tri[0], outline_col, 1.5)

		# Right triangle (pointing left)
		var right_tri = PackedVector2Array([
			Vector2(pos.x + gap + tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x + gap + tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x + gap, pos.y),
		])
		var right_cols = PackedColorArray([col, col, col])
		draw_polygon(right_tri, right_cols)
		draw_line(right_tri[0], right_tri[1], outline_col, 1.5)
		draw_line(right_tri[1], right_tri[2], outline_col, 1.5)
		draw_line(right_tri[2], right_tri[0], outline_col, 1.5)

		# Clickable rect
		var valve_rect = Rect2(
			pos.x - gap - tri_size - 4,
			pos.y - tri_size / 2.0 - 4,
			(gap + tri_size) * 2.0 + 8,
			tri_size + 8
		)
		_valve_rects[valve_id] = valve_rect

		# Label below valve
		var label_pos = Vector2(pos.x - 30, pos.y + tri_size / 2.0 + 14)
		draw_string(ThemeDB.fallback_font, label_pos, label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
					Color(0.6, 0.58, 0.52) if not is_hovered else Color(0.9, 0.85, 0.65))
