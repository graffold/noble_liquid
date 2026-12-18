# bbt_hose_valve_picker.gd — Valve selection popup for connecting a hose to a Bright Tank
# Same visual style as the BBT CIP popup (head-on tank view with butterfly valves),
# but clicking a valve connects the active hose instead of starting a clean cycle.
#
# BBT has 3 valves: Bottom Drain, Blow Off, CIP Spray Ball
extends CanvasLayer
class_name BbtHoseValvePicker

var _tank = null          # BrightTank reference
var _hose_drag = null     # Active HoseDrag node
var _tank_drawing: Control = null
var _hl: WorldPickHighlight = null   # gold glow on the real tank (user 12-08)

## Where each valve sits on the BBT (tank-local) — same spots _get_or_create_valve uses.
const VALVE_OFFSETS := {
	"bottom_drain": Vector2(0, 44), "blow_off": Vector2(32, -10), "cip_sprayball": Vector2(-32, -10),
}
const VALVE_NAMES := {
	"bottom_drain": "Bottom Drain", "blow_off": "Blow Off", "cip_sprayball": "CIP / Spray Ball",
}

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

func open_for_tank(tank, hose_drag) -> void:
	_tank = tank
	_hose_drag = hose_drag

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
	title.text = "Attach Hose — Bright Tank #%d" % _tank.tank_id
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Click a valve to connect the hose"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# Tank drawing area — BBT geometry
	_tank_drawing = BbtValvePickerDiagram.new()
	_tank_drawing.custom_minimum_size = Vector2(460, 340)
	_tank_drawing.picker_popup = self
	vbox.add_child(_tank_drawing)

	# Cancel button
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 36)
	cancel_btn.pressed.connect(func(): _close())
	vbox.add_child(cancel_btn)
	# Menu moves off the tank; the hovered / pad-picked valve glows on the tank.
	_hl = WorldPickHighlight.attach_valves(self, panel, _tank, _tank_drawing,
			VALVE_OFFSETS.keys(), VALVE_OFFSETS, VALVE_NAMES)

func _on_valve_selected(valve_id: String) -> void:
	print("[BbtHoseValvePicker] Valve selected: %s on BT #%d" % [valve_id, _tank.tank_id])

	# Check if this valve already has parts connected to it.
	# If so, show the parts chain so the player picks which port to attach to.
	var parts_on_valve = _find_parts_on_valve(valve_id)
	if parts_on_valve.size() > 0:
		_show_parts_port_picker(parts_on_valve)
		return

	var target_valve = _get_or_create_valve(valve_id)

	if target_valve and target_valve.port_connected:
		print("[BbtHoseValvePicker] Valve %s already has a hose connected" % valve_id)
		return

	# Check if the source is a brewhouse vessel (Boil Kettle, etc.) — bad idea to go straight to BBT
	if _hose_drag and is_instance_valid(_hose_drag) and _hose_drag.source_owner is Vessel:
		var source_name = _hose_drag.source_owner.name
		var target_name = "Bright Tank #%d" % _tank.tank_id
		_show_bad_connection_warning(source_name, target_name, target_valve)
		return

	# Normal connection — complete the hose drag
	_finish_connection(target_valve, false)

func _finish_connection(target_valve: TankValve, is_bad: bool) -> void:
	if _hose_drag and is_instance_valid(_hose_drag):
		_hose_drag.mark_as_bad_idea = is_bad
		_hose_drag.complete_drag(target_valve, _tank)
	_close()

func _show_bad_connection_warning(source_name: String, target_name: String, target_valve: TankValve) -> void:
	# Overlay warning on top of the valve picker
	var warning_layer := CanvasLayer.new()
	warning_layer.name = "BadConnectionWarning"
	warning_layer.layer = 95
	warning_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	# Dim background
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.02, 0.02, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	warning_layer.add_child(bg)

	# Warning panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 220)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -200
	panel.offset_top = -110
	panel.offset_right = 200
	panel.offset_bottom = 110
	warning_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	# Warning icon / title
	var title := Label.new()
	title.text = "Warning"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.95, 0.30, 0.20))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Description
	var desc := Label.new()
	desc.text = "You are attaching %s to %s.\nNot a good idea!" % [source_name, target_name]
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Color(0.85, 0.75, 0.60))
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(desc)

	var question := Label.new()
	question.text = "Are you sure you want to do this?"
	question.add_theme_font_size_override("font_size", 13)
	question.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(question)

	# Yes / No buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	var no_btn := Button.new()
	no_btn.text = "No"
	no_btn.custom_minimum_size = Vector2(100, 38)
	no_btn.pressed.connect(func():
		warning_layer.queue_free()
		# Go back to the valve picker — player can pick a different valve or cancel
	)
	btn_row.add_child(no_btn)

	var yes_btn := Button.new()
	yes_btn.text = "Yes"
	yes_btn.custom_minimum_size = Vector2(100, 38)
	yes_btn.add_theme_color_override("font_color", Color(0.95, 0.30, 0.20))
	yes_btn.pressed.connect(func():
		warning_layer.queue_free()
		_finish_connection(target_valve, true)
	)
	btn_row.add_child(yes_btn)

	get_tree().current_scene.add_child(warning_layer)

## Find an existing TankValve on the BBT, or create one.
func _get_or_create_valve(valve_id: String) -> TankValve:
	for child in _tank.get_children():
		if child is TankValve and child.valve_id == valve_id:
			return child

	var valve = TankValve.new()
	valve.name = "Valve_%s" % valve_id
	valve.valve_id = valve_id
	valve.valve_size = 14.0

	# BBT visual is roughly -30,-40 to 30,40
	match valve_id:
		"bottom_drain":
			valve.valve_offset = Vector2(0, 44)     # center bottom
		"blow_off":
			valve.valve_offset = Vector2(32, -10)    # right side, upper
		"cip_sprayball":
			valve.valve_offset = Vector2(-32, -10)   # left side, upper
		_:
			valve.valve_offset = Vector2(0, 40)

	_tank.add_child(valve)
	return valve

## Walk the parts chain from a valve to find all ConnectableParts attached to it.
func _find_parts_on_valve(valve_id: String) -> Array:
	var result: Array = []
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return result

	var hs = hs_nodes[0]
	var starting_parts: Array = []

	# Find parts connected via HoseSystem
	var tank_ports = hs.get_ports_for_owner(_tank)
	for port_info in tank_ports:
		if not port_info.is_occupied:
			continue
		if valve_id != "" and port_info.valve_id != valve_id:
			continue
		var other_port_id = port_info.connected_to
		if hs.ports.has(other_port_id):
			var other_owner = hs.ports[other_port_id].owner_node
			if other_owner is ConnectablePart and other_owner not in starting_parts:
				starting_parts.append(other_owner)

	# Also check ground hoses
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _tank and hose.target_owner is ConnectablePart:
			if hose.target_owner not in starting_parts:
				starting_parts.append(hose.target_owner)
		elif hose.target_owner == _tank and hose.source_owner is ConnectablePart:
			if hose.source_owner not in starting_parts:
				starting_parts.append(hose.source_owner)

	if starting_parts.is_empty():
		return result

	# BFS through connected parts
	var visited: Dictionary = {}
	var queue: Array = []
	for sp in starting_parts:
		queue.append(sp)
		visited[sp.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()
		result.append(current)
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue
			if visited.has(connected.get_instance_id()):
				continue
			visited[connected.get_instance_id()] = true
			queue.append(connected)

	return result

## Show a popup listing all parts on the valve chain with their open ports.
## Displayed as an overlay popup on TOP of the valve diagram so the look
## matches tanks that have no parts (the diagram stays visible underneath).
func _show_parts_port_picker(parts: Array) -> void:
	# Build an overlay CanvasLayer so the diagram stays visible underneath
	var overlay := CanvasLayer.new()
	overlay.name = "PartsPortOverlay"
	overlay.layer = 93  # above the valve picker (layer 92)
	overlay.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	get_tree().current_scene.add_child(overlay)

	# See-through backdrop that closes the overlay on click (user 12-08)
	var overlay_bg := ColorRect.new()
	overlay_bg.color = WorldPickHighlight.BACKDROP
	overlay_bg.set_meta("pad_modal", true)
	overlay_bg.anchor_right = 1.0
	overlay_bg.anchor_bottom = 1.0
	overlay_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_bg.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			overlay.queue_free()
	)
	overlay.add_child(overlay_bg)

	# Panel — same style as the valve picker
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
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Attach Hose — Choose Port"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "This valve has parts built on it.\nPick which port to connect the hose to:"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	# Scrollable list of parts with open ports
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(460, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 6)
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_vbox)

	var found_open_port := false
	var pick_btns: Array = []
	var pick_parts: Array = []
	var pick_names: Array = []
	for part in parts:
		if not is_instance_valid(part):
			continue
		var part_def = PartsDatabase.get_part_by_key(part.part_key)
		var display_name: String = part_def.display_name if part_def else part.part_key

		for p_idx in range(part.ports.size()):
			if part.ports[p_idx]["is_occupied"]:
				continue

			found_open_port = true
			var port_label: String = "Port %d" % p_idx
			if part_def and p_idx < part_def.port_labels.size():
				port_label = part_def.port_labels[p_idx]

			var btn := Button.new()
			btn.text = "%s  →  %s" % [display_name, port_label]
			btn.custom_minimum_size = Vector2(0, 42)
			btn.tooltip_text = "Attach hose to %s (%s)" % [display_name, port_label]

			var p_ref = part
			var idx_ref = p_idx
			var overlay_ref = overlay
			btn.pressed.connect(func():
				overlay_ref.queue_free()
				_connect_hose_to_part_port(p_ref, idx_ref)
			)
			list_vbox.add_child(btn)
			pick_btns.append(btn)
			pick_parts.append(part)
			pick_names.append("%s → %s" % [display_name, port_label])

	if not found_open_port:
		var no_ports_label := Label.new()
		no_ports_label.text = "All ports are occupied.\nNo open port to connect the hose."
		no_ports_label.add_theme_font_size_override("font_size", 13)
		no_ports_label.add_theme_color_override("font_color", Color(0.8, 0.5, 0.3))
		no_ports_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list_vbox.add_child(no_ports_label)

	# Cancel button
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 36)
	var overlay_ref2 = overlay
	cancel_btn.pressed.connect(func(): overlay_ref2.queue_free())
	vbox.add_child(cancel_btn)
	# One menu at a time: the valve diagram (and its glow) step aside while the
	# port list is up; the highlighted port's PART glows in the room (user 12-08).
	visible = false
	if _hl != null and is_instance_valid(_hl):
		_hl.visible = false
	overlay.tree_exiting.connect(func():
		if is_instance_valid(self) and not is_queued_for_deletion():
			visible = true
			if _hl != null and is_instance_valid(_hl):
				_hl.visible = true)
	WorldPickHighlight.attach(overlay, panel, pick_parts, pick_btns, pick_names)

func _connect_hose_to_part_port(part: ConnectablePart, port_index: int) -> void:
	if _hose_drag and is_instance_valid(_hose_drag):
		part._connect_hose_to_port(_hose_drag, port_index)
		print("[BbtHoseValvePicker] Hose connected to %s port %d" % [part.part_key, port_index])
	_close()

func _close() -> void:
	var ms = _get_menu_stack()
	if ms:
		ms.pop()
	queue_free()

func _get_menu_stack():
	if _tank:
		return _tank.get_node_or_null("/root/MenuStack")
	return null


# ─── Inner class: BBT Valve Picker Diagram ─────────────────────────────
# Same visual as BbtCipPopup.TankDiagram but clicking connects a hose.

class BbtValvePickerDiagram extends Control:
	var picker_popup = null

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
					if picker_popup:
						picker_popup._on_valve_selected(valve_id)
					break

	func _draw() -> void:
		var w = size.x
		var h = size.y
		var cx = w / 2.0

		# BBT dimensions — wider and shorter than FMT
		var tank_width = 200.0
		var tank_body_top = 30.0
		var tank_body_bottom = h - 80.0
		var bottom_dip = 18.0
		var bottom_lowest = tank_body_bottom + bottom_dip

		# ── Tank body ──
		var body_rect = Rect2(cx - tank_width / 2.0, tank_body_top, tank_width, tank_body_bottom - tank_body_top)
		draw_rect(body_rect, Color(0.44, 0.46, 0.50, 1.0), true)
		draw_rect(body_rect, Color(0.32, 0.34, 0.37, 1.0), false, 2.0)

		# ── Dome top ──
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

		# ── Shallow dish bottom ──
		var dish_points: PackedVector2Array = PackedVector2Array()
		var dish_steps = 24
		for i in range(dish_steps + 1):
			var t = float(i) / float(dish_steps)
			var px = (cx - tank_width / 2.0) + t * tank_width
			var normalized = (t - 0.5) * 2.0
			var py = tank_body_bottom + bottom_dip * (1.0 - normalized * normalized)
			dish_points.append(Vector2(px, py))

		var dish_fill: PackedVector2Array = PackedVector2Array()
		dish_fill.append(Vector2(cx - tank_width / 2.0, tank_body_bottom))
		dish_fill.append_array(dish_points)
		dish_fill.append(Vector2(cx + tank_width / 2.0, tank_body_bottom))
		var dish_fill_colors: PackedColorArray = PackedColorArray()
		for i in range(dish_fill.size()):
			dish_fill_colors.append(Color(0.40, 0.42, 0.46, 1.0))
		if dish_fill.size() >= 3:
			draw_polygon(dish_fill, dish_fill_colors)
		for i in range(dish_points.size() - 1):
			draw_line(dish_points[i], dish_points[i + 1], Color(0.30, 0.32, 0.35), 2.0)

		# ── Legs ──
		var leg_width = 8.0
		var leg_height = 20.0
		var leg_y = bottom_lowest + 2
		var leg_color = Color(0.35, 0.37, 0.40)
		draw_rect(Rect2(cx - tank_width / 3.0 - leg_width / 2.0, leg_y, leg_width, leg_height), leg_color, true)
		draw_rect(Rect2(cx + tank_width / 3.0 - leg_width / 2.0, leg_y, leg_width, leg_height), leg_color, true)

		# ── Valve positions ──
		_valve_rects.clear()

		# 1) Bottom Drain — center of the dish
		var drain_pos = Vector2(cx, bottom_lowest + 2)
		_draw_butterfly_valve(drain_pos, "bottom_drain", "Bottom Drain")

		# 2) Blow Off — right side
		var arm_y = tank_body_top + (tank_body_bottom - tank_body_top) * 0.3
		var blow_off_pos = Vector2(cx + tank_width / 2.0 + 8, arm_y)
		_draw_butterfly_valve(blow_off_pos, "blow_off", "Blow Off", "right")

		# 3) CIP Spray Ball — left side
		var cip_pos = Vector2(cx - tank_width / 2.0 - 8, arm_y)
		_draw_butterfly_valve(cip_pos, "cip_sprayball", "CIP / Spray Ball", "left")

		# ── Pipe stubs ──
		draw_line(Vector2(cx + tank_width / 2.0, arm_y),
				  Vector2(cx + tank_width / 2.0 + 8, arm_y),
				  Color(0.35, 0.37, 0.40), 3.0)
		draw_line(Vector2(cx - tank_width / 2.0, arm_y),
				  Vector2(cx - tank_width / 2.0 - 8, arm_y),
				  Color(0.35, 0.37, 0.40), 3.0)

		# ── Labels ──
		draw_string(ThemeDB.fallback_font, Vector2(cx - 45, 22), "BRIGHT TANK",
					HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(0.7, 0.68, 0.6))
		# (no bottom instruction — the subtitle already says it)

	func _draw_butterfly_valve(pos: Vector2, valve_id: String, label_text: String, label_side: String = "center") -> void:
		var tri_size = 12.0
		var gap = 2.0
		var is_hovered = (_hovered_valve == valve_id)

		var col = Color(0.5, 0.65, 0.45) if not is_hovered else Color(0.6, 0.85, 0.45)
		var outline_col = Color(0.30, 0.40, 0.28) if not is_hovered else Color(0.4, 0.55, 0.30)

		var left_tri = PackedVector2Array([
			Vector2(pos.x - gap - tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x - gap - tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x - gap, pos.y),
		])
		draw_polygon(left_tri, PackedColorArray([col, col, col]))
		draw_line(left_tri[0], left_tri[1], outline_col, 1.5)
		draw_line(left_tri[1], left_tri[2], outline_col, 1.5)
		draw_line(left_tri[2], left_tri[0], outline_col, 1.5)

		var right_tri = PackedVector2Array([
			Vector2(pos.x + gap + tri_size, pos.y - tri_size / 2.0),
			Vector2(pos.x + gap + tri_size, pos.y + tri_size / 2.0),
			Vector2(pos.x + gap, pos.y),
		])
		draw_polygon(right_tri, PackedColorArray([col, col, col]))
		draw_line(right_tri[0], right_tri[1], outline_col, 1.5)
		draw_line(right_tri[1], right_tri[2], outline_col, 1.5)
		draw_line(right_tri[2], right_tri[0], outline_col, 1.5)

		var valve_rect = Rect2(
			pos.x - gap - tri_size - 4,
			pos.y - tri_size / 2.0 - 4,
			(gap + tri_size) * 2.0 + 8,
			tri_size + 8
		)
		_valve_rects[valve_id] = valve_rect

		var label_pos = ValveLabel.place(pos, label_text, tri_size + gap, label_side)
		draw_string(ThemeDB.fallback_font, label_pos, label_text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
					Color(0.55, 0.7, 0.48) if not is_hovered else Color(0.7, 0.9, 0.55))
