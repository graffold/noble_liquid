# de_filter_valve_picker.gd — Valve selection popup for connecting a hose to filter equipment
# Shows a head-on diagram of the filter with inlet (top) and outlet (bottom) valves.
# Player clicks which valve to attach the hose to.
#
# Works for DE Filter, Centrifuge, and Cross Flow Filter — any equipment with
# inlet/outlet valve pattern. Pass equipment_name to customize the title/diagram.
#
# Used by de_filter_interaction.gd, centrifuge_interaction.gd, cross_flow_interaction.gd
# when the player is dragging a hose and clicks on the equipment.
extends CanvasLayer
class_name DEFilterValvePicker

enum PickerMode { ATTACH, START_DRAG }

var _filter = null          # Filter/Centrifuge/CrossFlow reference
var _hose_drag = null       # Active HoseDrag node (null when START_DRAG mode)
var _diagram: Control = null
var equipment_name: String = "DE FILTER"  # Display name for the diagram
var mode: int = PickerMode.ATTACH         # ATTACH = connect incoming hose, START_DRAG = begin new drag

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

func open_for_filter(filter, hose_drag) -> void:
	_filter = filter
	_hose_drag = hose_drag

	var ms = _get_menu_stack()
	if ms:
		ms.push()

	# See-through backdrop: the filter stays visible and its valves glow (user 12-08)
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
	panel.custom_minimum_size = Vector2(460, 440)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -230
	panel.offset_top = -220
	panel.offset_right = 230
	panel.offset_bottom = 220
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	if mode == PickerMode.START_DRAG:
		title.text = "Start Hose — %s #%d" % [equipment_name, _filter.filter_id]
	else:
		title.text = "Attach Hose — %s #%d" % [equipment_name, _filter.filter_id]
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	if mode == PickerMode.START_DRAG:
		subtitle.text = "Click a valve to start dragging a hose from"
	else:
		subtitle.text = "Click a valve to connect the hose"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# Filter diagram area
	_diagram = DEFilterDiagram.new()
	_diagram.custom_minimum_size = Vector2(420, 300)
	_diagram.picker_popup = self
	_diagram.filter_ref = _filter
	_diagram.equipment_name = equipment_name
	vbox.add_child(_diagram)

	# Cancel button
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 36)
	cancel_btn.pressed.connect(func(): _close())
	vbox.add_child(cancel_btn)
	# Menu moves off the filter; the hovered / pad-picked valve glows on it.
	WorldPickHighlight.attach_valves(self, panel, _filter, _diagram,
			["filter_inlet", "filter_outlet"], {},
			{"filter_inlet": "Inlet (Beer In)", "filter_outlet": "Outlet (Beer Out)"})

func _on_valve_selected(valve_id: String) -> void:
	print("[DEFilterValvePicker] Valve selected: %s on %s #%d" % [valve_id, equipment_name, _filter.filter_id])

	# Get the appropriate valve node
	var target_valve: TankValve = _get_valve_by_id(valve_id)

	if target_valve == null:
		print("[DEFilterValvePicker] Could not find valve: %s" % valve_id)
		_close()
		return

	if target_valve.port_connected:
		print("[DEFilterValvePicker] Valve %s already has a hose connected" % valve_id)
		return

	if mode == PickerMode.START_DRAG:
		# Start a new hose drag FROM this valve
		var drag = HoseDrag.new()
		get_tree().current_scene.add_child(drag)
		drag.start_drag(target_valve, _filter)
		print("[DEFilterValvePicker] Started hose drag from %s on %s #%d" % [valve_id, equipment_name, _filter.filter_id])
	else:
		# Complete the incoming hose drag to this valve
		if _hose_drag and is_instance_valid(_hose_drag):
			_hose_drag.complete_drag(target_valve, _filter)

	_close()

## Find the TankValve node on the filter matching the given valve_id
func _get_valve_by_id(valve_id: String) -> TankValve:
	for child in _filter.get_children():
		if child is TankValve and child.valve_id == valve_id:
			return child
	# Check children of children (in case valve is nested)
	for child in _filter.get_children():
		if child.has_method("get_children"):
			for grandchild in child.get_children():
				if grandchild is TankValve and grandchild.valve_id == valve_id:
					return grandchild
	return null

func _close() -> void:
	var ms = _get_menu_stack()
	if ms:
		ms.pop()
	queue_free()

func _get_menu_stack():
	if _filter:
		return _filter.get_node_or_null("/root/MenuStack")
	return null


# ─── Inner class: DE Filter Diagram ─────────────────────────────────────
# Draws a head-on view of the DE filter with inlet (top) and outlet (bottom) valves.

class DEFilterDiagram extends Control:
	var picker_popup = null  # Reference to parent DEFilterValvePicker
	var filter_ref = null    # DEFilter node (to check valve states)
	var equipment_name: String = "DE FILTER"

	var _valve_rects: Dictionary = {}  # valve_id -> Rect2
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
					if picker_popup:
						picker_popup._on_valve_selected(valve_id)
					break

	func _draw() -> void:
		var w = size.x
		var h = size.y
		var cx = w / 2.0

		# ── DE Filter body dimensions ──
		var body_width = 160.0
		var body_height = 140.0
		var body_top = 85.0   # 70 put the Inlet label on the title
		var body_bottom = body_top + body_height

		# ── Main filter housing (rectangular with rounded feel) ──
		var body_rect = Rect2(cx - body_width / 2.0, body_top, body_width, body_height)
		draw_rect(body_rect, Color(0.50, 0.52, 0.55, 1.0), true)
		draw_rect(body_rect, Color(0.35, 0.37, 0.40, 1.0), false, 2.5)

		# ── Filter plates inside (horizontal lines to show stacked plates) ──
		var plate_count = 6
		var plate_spacing = body_height / (plate_count + 1)
		for i in range(1, plate_count + 1):
			var py = body_top + plate_spacing * i
			draw_line(
				Vector2(cx - body_width / 2.0 + 12, py),
				Vector2(cx + body_width / 2.0 - 12, py),
				Color(0.38, 0.40, 0.43, 0.7), 1.5
			)

		# ── Top cap (rounded) ──
		var cap_height = 15.0
		var cap_rect = Rect2(cx - body_width / 2.0 - 4, body_top - cap_height, body_width + 8, cap_height)
		draw_rect(cap_rect, Color(0.55, 0.57, 0.60, 1.0), true)
		draw_rect(cap_rect, Color(0.35, 0.37, 0.40, 1.0), false, 2.0)

		# ── Bottom cap ──
		var bot_cap_rect = Rect2(cx - body_width / 2.0 - 4, body_bottom, body_width + 8, cap_height)
		draw_rect(bot_cap_rect, Color(0.55, 0.57, 0.60, 1.0), true)
		draw_rect(bot_cap_rect, Color(0.35, 0.37, 0.40, 1.0), false, 2.0)

		# ── Inlet pipe stub (top) ──
		var inlet_pipe_top = body_top - cap_height - 30
		var inlet_pipe_bottom = body_top - cap_height
		draw_line(Vector2(cx, inlet_pipe_top), Vector2(cx, inlet_pipe_bottom),
				  Color(0.40, 0.42, 0.45), 4.0)

		# ── Outlet pipe stub (bottom) ──
		var outlet_pipe_top = body_bottom + cap_height
		var outlet_pipe_bottom = body_bottom + cap_height + 30
		draw_line(Vector2(cx, outlet_pipe_top), Vector2(cx, outlet_pipe_bottom),
				  Color(0.40, 0.42, 0.45), 4.0)

		# ── Valve positions ──
		_valve_rects.clear()

		# Check which valves are already connected
		var inlet_connected = _is_valve_connected("filter_inlet")
		var outlet_connected = _is_valve_connected("filter_outlet")

		# 1) Inlet valve — top of the filter
		var inlet_pos = Vector2(cx, inlet_pipe_top - 4)
		_draw_butterfly_valve(inlet_pos, "filter_inlet", "Inlet (Beer In)", inlet_connected)

		# 2) Outlet valve — bottom of the filter
		var outlet_pos = Vector2(cx, outlet_pipe_bottom + 4)
		_draw_butterfly_valve(outlet_pos, "filter_outlet", "Outlet (Beer Out)", outlet_connected)

		# ── Flow direction arrows ──
		# Down arrow on inlet pipe
		var arrow_y = (inlet_pipe_top + inlet_pipe_bottom) / 2.0
		_draw_flow_arrow(Vector2(cx, arrow_y), true)  # pointing down

		# Down arrow on outlet pipe
		var arrow_y2 = (outlet_pipe_top + outlet_pipe_bottom) / 2.0
		_draw_flow_arrow(Vector2(cx, arrow_y2), true)  # pointing down

		# ── Labels ──
		draw_string(ThemeDB.fallback_font, Vector2(cx - 40, 18), equipment_name,
					HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(0.7, 0.68, 0.6))

		# ── Instruction at bottom ���─
		# (no instruction line — the subtitle says it, and right for both modes)

	## Draw a butterfly valve (same style as fermentor picker)
	func _draw_butterfly_valve(pos: Vector2, valve_id: String, label_text: String, is_occupied: bool) -> void:
		var tri_size = 12.0
		var gap = 2.0
		var is_hovered = (_hovered_valve == valve_id)

		# Color based on state
		var col: Color
		var outline_col: Color
		if is_occupied:
			# Red/grey = already connected
			col = Color(0.55, 0.35, 0.30)
			outline_col = Color(0.40, 0.25, 0.22)
		elif is_hovered:
			# Bright green = hovered, ready to connect
			col = Color(0.6, 0.85, 0.45)
			outline_col = Color(0.4, 0.55, 0.30)
		else:
			# Normal green = available
			col = Color(0.5, 0.65, 0.45)
			outline_col = Color(0.30, 0.40, 0.28)

		# Left triangle (pointing right)
		var left_tri = PackedVector2Array([
			Vector2(pos.x - gap - tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x - gap - tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x - gap, pos.y),
		])
		draw_polygon(left_tri, PackedColorArray([col, col, col]))
		draw_line(left_tri[0], left_tri[1], outline_col, 1.5)
		draw_line(left_tri[1], left_tri[2], outline_col, 1.5)
		draw_line(left_tri[2], left_tri[0], outline_col, 1.5)

		# Right triangle (pointing left)
		var right_tri = PackedVector2Array([
			Vector2(pos.x + gap + tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x + gap + tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x + gap, pos.y),
		])
		draw_polygon(right_tri, PackedColorArray([col, col, col]))
		draw_line(right_tri[0], right_tri[1], outline_col, 1.5)
		draw_line(right_tri[1], right_tri[2], outline_col, 1.5)
		draw_line(right_tri[2], right_tri[0], outline_col, 1.5)

		# Clickable rect (only if not already occupied)
		var valve_rect = Rect2(
			pos.x - gap - tri_size - 4,
			pos.y - tri_size / 2.0 - 4,
			(gap + tri_size) * 2.0 + 8,
			tri_size + 8
		)
		if not is_occupied:
			_valve_rects[valve_id] = valve_rect

		# Label
		var label_pos = ValveLabel.place(pos, label_text, tri_size + gap, "beside")
		var label_col: Color
		if is_occupied:
			label_col = Color(0.55, 0.40, 0.35)
		elif is_hovered:
			label_col = Color(0.7, 0.9, 0.55)
		else:
			label_col = Color(0.55, 0.7, 0.48)

		draw_string(ThemeDB.fallback_font, label_pos, label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, label_col)

		# Show "CONNECTED" tag if occupied
		if is_occupied:
			var tag_pos = Vector2(pos.x + gap + tri_size + 10, pos.y + 16)
			draw_string(ThemeDB.fallback_font, tag_pos, "(connected)",
						HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.5, 0.35, 0.30))

	## Draw a small flow direction arrow
	func _draw_flow_arrow(pos: Vector2, pointing_down: bool) -> void:
		var arrow_size = 6.0
		var col = Color(0.45, 0.55, 0.65, 0.6)
		if pointing_down:
			draw_line(Vector2(pos.x - arrow_size, pos.y - arrow_size),
					  Vector2(pos.x, pos.y), col, 1.5)
			draw_line(Vector2(pos.x + arrow_size, pos.y - arrow_size),
					  Vector2(pos.x, pos.y), col, 1.5)
		else:
			draw_line(Vector2(pos.x - arrow_size, pos.y + arrow_size),
					  Vector2(pos.x, pos.y), col, 1.5)
			draw_line(Vector2(pos.x + arrow_size, pos.y + arrow_size),
					  Vector2(pos.x, pos.y), col, 1.5)

	## Check if a specific valve on the filter is already connected
	func _is_valve_connected(valve_id: String) -> bool:
		if filter_ref == null:
			return false
		for child in filter_ref.get_children():
			if child is TankValve and child.valve_id == valve_id:
				return child.port_connected
		return false
