# centrifuge_interaction.gd
# Makes a Centrifuge clickable + E-key interactable.
# Spawns TWO valves (inlet on top, outlet on bottom) and a proximity area.
# Menu has 4 standard actions: Attach Hose, CIP, Filter, Check Filter.
# When running, also shows RPM controls.
# Attach as a child Node of a Centrifuge StaticBody2D.
extends Node
class_name CentrifugeInteraction

var _filter = null               # Centrifuge parent
var _inlet_valve: TankValve = null   # Top valve — beer comes IN from fermentor
var _outlet_valve: TankValve = null  # Bottom valve — beer goes OUT to BBT
var _player_inside: bool = false
var _area: Area2D = null

## Floating world-space "Push Out Filter" button
var _push_out_world_btn: Button = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_filter = get_parent()
	if _filter == null or not _filter.has_method("start_filtering"):
		push_warning("[CentrifugeInteraction] Parent is not a Centrifuge")
		_filter = null
		return

	_spawn_valves()
	_create_proximity_area()
	print("[CentrifugeInteraction] Ready on Centrifuge #%d" % _filter.filter_id)

# ─── Live Label ──────────────────────────────────────────────────────────

var _label_update_timer: float = 0.0
const LABEL_UPDATE_INTERVAL: float = 0.5

func _process(delta: float) -> void:
	if _filter == null:
		return
	_label_update_timer += delta
	if _label_update_timer < LABEL_UPDATE_INTERVAL:
		return
	_label_update_timer = 0.0
	_update_filter_label()

func _update_filter_label() -> void:
	var lbl = _filter.get_node_or_null("Label") as Label
	if lbl == null:
		return
	var name_str: String = "Centrifuge"
	var fill_frac: float = 0.0
	match _filter.state:
		0:  # IDLE
			lbl.text = "%s\n%s" % [name_str, "Clean" if _filter.is_clean else "Dirty"]
		1:  # RUNNING
			if _filter.run != null:
				fill_frac = _filter.run.get_progress_percent()
				var rpm_desc: String = _filter.run.get_rpm_description()
				lbl.text = "%s\n%s" % [name_str, rpm_desc]
			else:
				lbl.text = "%s\nSpinning..." % name_str
		3:  # COMPLETE
			fill_frac = 1.0
			lbl.text = "%s\nDone" % name_str
			_show_push_out_world_btn()
		4:  # CLEANING
			lbl.text = "%s\nCleaning" % name_str
		_:
			lbl.text = name_str
	if _filter.state != 3:
		_destroy_push_out_world_btn()
	_update_fill_bar(fill_frac)

func _update_fill_bar(fill_fraction: float) -> void:
	var visual = _filter.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return
	var bar = _filter.get_node_or_null("FillBar") as ColorRect
	var pct_lbl = _filter.get_node_or_null("FillPctLabel") as Label
	if fill_fraction <= 0.0:
		if bar: bar.visible = false
		if pct_lbl: pct_lbl.visible = false
		return
	if bar == null:
		bar = ColorRect.new()
		bar.name = "FillBar"
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_filter.add_child(bar)
	bar.visible = true
	bar.color = Color(0.36, 0.78, 0.65, 0.75)
	var vis_h: float = visual.size.y
	var vis_w: float = visual.size.x
	var fill_h: float = vis_h * clampf(fill_fraction, 0.0, 1.0)
	bar.position = Vector2(visual.position.x + 1, visual.position.y + vis_h - fill_h)
	bar.size = Vector2(vis_w - 2, fill_h)
	if pct_lbl == null:
		pct_lbl = Label.new()
		pct_lbl.name = "FillPctLabel"
		pct_lbl.add_theme_font_size_override("font_size", 10)
		pct_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
		pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pct_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		pct_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pct_lbl.z_index = 1
		_filter.add_child(pct_lbl)
	pct_lbl.visible = true
	pct_lbl.text = "%d%%" % int(fill_fraction * 100.0)
	pct_lbl.position = Vector2(visual.position.x, visual.position.y + vis_h - 14)
	pct_lbl.size = Vector2(vis_w, 14)

# ─── Valve Setup ──────────────────────────────────────────────────────────

func _spawn_valves() -> void:
	_inlet_valve = TankValve.new()
	_inlet_valve.plain_box = true
	_inlet_valve.name = "InletValve"
	_inlet_valve.valve_id = "filter_inlet"
	_inlet_valve.valve_size = 12.0
	_inlet_valve.valve_offset = Vector2(0, -30)
	_filter.add_child.call_deferred(_inlet_valve)
	_inlet_valve.valve_clicked.connect(_on_valve_clicked)

	_outlet_valve = TankValve.new()
	_outlet_valve.plain_box = true
	_outlet_valve.name = "OutletValve"
	_outlet_valve.valve_id = "filter_outlet"
	_outlet_valve.valve_size = 12.0
	_outlet_valve.valve_offset = Vector2(0, 30)
	_filter.add_child.call_deferred(_outlet_valve)
	_outlet_valve.valve_clicked.connect(_on_valve_clicked)

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "CentrifugeInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(100, 120)
	col.shape = shape
	_area.add_child(col)
	_filter.add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, _filter, "Centrifuge #%d" % _filter.filter_id)
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)

# ─── Input Handling ────────────────────────────────────────────────────────

func _on_valve_clicked(_valve_ref) -> void:
	if _any_menu_open():
		return
	if _find_active_hose_drag() != null:
		return
	_open_filter_menu()

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		if _find_active_hose_drag() != null:
			return
		_open_filter_menu()

func _input(event: InputEvent) -> void:
	if _filter == null:
		return
	# PERFORMANCE: skip the expensive menu scan on non-click events (mouse motion etc.)
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_click_on_filter(event.position):
			if _find_active_hose_drag() != null:
				return
			_open_filter_menu()
			get_viewport().set_input_as_handled()
			return

	# E-key handled by VesselInteractionManager

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _filter == null:
		return
	if _any_menu_open():
		return
	print("[CentrifugeInteraction] interact_from_manager() on Centrifuge #%d" % _filter.filter_id)
	_open_filter_menu()

func _is_click_on_filter(viewport_pos: Vector2) -> bool:
	if _filter == null:
		return false
	var visual = _filter.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = _filter.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(
		_filter.global_position + visual.position,
		visual.size
	)
	return rect.has_point(world_pos)

# ─── Filter Menu (4 standard actions) ─────────────────────────────────────

func _open_filter_menu() -> void:
	if _any_menu_open():
		return

	var popup_layer := CanvasLayer.new()
	popup_layer.name = "CentrifugeMenu"
	popup_layer.layer = 90
	popup_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	popup_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 380)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -190
	panel.offset_right = 210
	panel.offset_bottom = 190
	popup_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Centrifuge #%d" % _filter.filter_id
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Status
	var status := Label.new()
	status.text = _filter.get_status_text()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(status)

	# Hose status
	var hose_status := Label.new()
	hose_status.text = _get_hose_status_text()
	hose_status.add_theme_font_size_override("font_size", 11)
	hose_status.add_theme_color_override("font_color", Color(0.55, 0.55, 0.50))
	hose_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hose_status)

	vbox.add_child(HSeparator.new())

	# ── Running state: show RPM controls ──
	if _filter.state == _filter.FilterState.RUNNING and _filter.run:
		_add_running_controls(vbox, popup_layer)
		vbox.add_child(HSeparator.new())

	# ── Complete state: push-out button ──
	elif _filter.state == _filter.FilterState.COMPLETE:
		var pushout_btn := Button.new()
		pushout_btn.text = "Push Out Filter"
		pushout_btn.custom_minimum_size = Vector2(0, 38)
		pushout_btn.tooltip_text = "Push any remaining beer through the filter into the BBT"
		pushout_btn.pressed.connect(func():
			_filter.push_out()
			_destroy_push_out_world_btn()
			_close_menu(popup_layer)
		)
		vbox.add_child(pushout_btn)
		vbox.add_child(HSeparator.new())

	# ── 4 Standard Actions ──

	# 1. Attach Hose (receive an incoming drag OR start a new drag from this centrifuge)
	var attach_btn := Button.new()
	attach_btn.custom_minimum_size = Vector2(0, 38)
	var active_drag = _find_active_hose_drag()
	if active_drag != null:
		attach_btn.text = "Attach Hose"
		attach_btn.tooltip_text = "Connect the hose you're dragging to this centrifuge"
		attach_btn.pressed.connect(func():
			_close_menu(popup_layer)
			_attach_hose_from_drag(active_drag)
		)
	else:
		var has_free_valve = (_inlet_valve and not _inlet_valve.port_connected) or (_outlet_valve and not _outlet_valve.port_connected)
		attach_btn.text = "Attach Hose"
		attach_btn.disabled = not has_free_valve
		if has_free_valve:
			attach_btn.tooltip_text = "Start dragging a hose from this centrifuge to another vessel"
			attach_btn.pressed.connect(func():
				_close_menu(popup_layer)
				_start_hose_drag_from_filter()
			)
		else:
			attach_btn.tooltip_text = "Both valves already have hoses connected"
	vbox.add_child(attach_btn)

	# 2. CIP
	var cip_btn := Button.new()
	cip_btn.text = "CIP"
	cip_btn.custom_minimum_size = Vector2(0, 38)
	var can_cip = (_filter.state == _filter.FilterState.IDLE and not _filter.is_clean)
	cip_btn.disabled = not can_cip
	if _filter.is_clean:
		cip_btn.tooltip_text = "Centrifuge is already clean"
	elif _filter.state != _filter.FilterState.IDLE:
		cip_btn.tooltip_text = "Centrifuge must be idle to clean"
	else:
		cip_btn.tooltip_text = "Clean the centrifuge (Clean-In-Place)"
	cip_btn.pressed.connect(func():
		_filter.clean()
		_close_menu(popup_layer)
	)
	vbox.add_child(cip_btn)

	# 3. Filter (start spinning)
	var filter_btn := Button.new()
	filter_btn.text = "Filter"
	filter_btn.custom_minimum_size = Vector2(0, 38)
	var can_filter = (_filter.state == _filter.FilterState.IDLE and _filter.is_clean
		and _has_inlet_hose() and _has_outlet_hose())
	filter_btn.disabled = not can_filter
	if not _filter.is_clean:
		filter_btn.tooltip_text = "CIP the centrifuge first"
	elif _filter.state != _filter.FilterState.IDLE:
		filter_btn.tooltip_text = "Centrifuge is busy"
	elif not _has_inlet_hose():
		filter_btn.tooltip_text = "Attach an inlet hose from a fermentor"
	elif not _has_outlet_hose():
		filter_btn.tooltip_text = "Attach an outlet hose to a BBT"
	else:
		filter_btn.tooltip_text = "Start the centrifuge — set RPM to control clarity"
	filter_btn.pressed.connect(func():
		_close_menu(popup_layer)
		_start_filter_run()
	)
	vbox.add_child(filter_btn)

	# 4. Check Filter
	var check_btn := Button.new()
	check_btn.text = "Check Filter"
	check_btn.custom_minimum_size = Vector2(0, 38)
	var has_data = (_filter.state != _filter.FilterState.IDLE
		or not _filter.is_clean)
	check_btn.disabled = not has_data and _filter.state == _filter.FilterState.IDLE
	check_btn.tooltip_text = "View centrifuge RPM, clarity, and progress"
	check_btn.pressed.connect(func():
		_close_menu(popup_layer)
		_open_check_filter_popup()
	)
	vbox.add_child(check_btn)

	# Move Filter — same rules as the FV: epoxy floor, clear of other equipment.
	var move_btn := Button.new()
	move_btn.text = "Move Centrifuge"
	move_btn.custom_minimum_size = Vector2(0, 38)
	var can_move: bool = _filter.state == _filter.FilterState.IDLE
	move_btn.disabled = not can_move
	move_btn.tooltip_text = ("Pick up and reposition the centrifuge (epoxy floor, clear of other equipment)"
		if can_move else "Centrifuge must be idle to move")
	move_btn.pressed.connect(func():
		var vmm = get_node_or_null("/root/VesselMoveManager")
		_close_menu(popup_layer)
		if vmm and vmm.has_method("start_move"):
			vmm.start_move(_filter)
	)
	vbox.add_child(move_btn)

	# Close
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(popup_layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(popup_layer)

func _add_running_controls(vbox: VBoxContainer, layer: CanvasLayer) -> void:
	# Progress bar
	var prog_row := HBoxContainer.new()
	prog_row.add_theme_constant_override("separation", 8)
	vbox.add_child(prog_row)

	var prog_lbl := Label.new()
	prog_lbl.text = "Progress:"
	prog_lbl.add_theme_font_size_override("font_size", 13)
	prog_row.add_child(prog_lbl)

	var prog_bar := ProgressBar.new()
	prog_bar.min_value = 0.0
	prog_bar.max_value = 1.0
	prog_bar.value = _filter.run.get_progress_percent()
	prog_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prog_bar.custom_minimum_size = Vector2(0, 20)
	prog_row.add_child(prog_bar)

	# RPM display
	var rpm_desc := Label.new()
	rpm_desc.text = "%d RPM — %s" % [_filter.run.current_rpm, _filter.run.get_rpm_description()]
	rpm_desc.add_theme_font_size_override("font_size", 12)
	rpm_desc.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9))
	rpm_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rpm_desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(rpm_desc)

	# Clarity readout
	var clarity_lbl := Label.new()
	clarity_lbl.text = "Current clarity: %.0f%% | Run avg: %.0f%%" % [
		_filter.run.get_current_clarity_power() * 100.0,
		_filter.run.get_average_clarity_power() * 100.0]
	clarity_lbl.add_theme_font_size_override("font_size", 11)
	clarity_lbl.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	clarity_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(clarity_lbl)

	# RPM control buttons
	var rpm_step: int = 500

	var slow_btn := Button.new()
	slow_btn.text = "Slower (-%d RPM)" % rpm_step
	slow_btn.custom_minimum_size = Vector2(0, 34)
	slow_btn.tooltip_text = "Slow down — clearer beer, takes longer"
	slow_btn.pressed.connect(func():
		_filter.set_rpm(_filter.run.current_rpm - rpm_step)
		_close_menu(layer)
	)
	vbox.add_child(slow_btn)

	var fast_btn := Button.new()
	fast_btn.text = "Faster (+%d RPM)" % rpm_step
	fast_btn.custom_minimum_size = Vector2(0, 34)
	fast_btn.tooltip_text = "Speed up — hazier beer, finishes sooner"
	fast_btn.pressed.connect(func():
		_filter.set_rpm(_filter.run.current_rpm + rpm_step)
		_close_menu(layer)
	)
	vbox.add_child(fast_btn)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

# ─── Action Callbacks ──────────────────────────────────────────────────────

func _attach_hose_from_drag(hose_drag: HoseDrag) -> void:
	# Check how many valves are available (not connected)
	var inlet_free = _inlet_valve and not _inlet_valve.port_connected
	var outlet_free = _outlet_valve and not _outlet_valve.port_connected

	if not inlet_free and not outlet_free:
		print("[CentrifugeInteraction] Both valves already connected on Centrifuge #%d" % _filter.filter_id)
		return

	# If only one valve is free, connect directly (no popup needed)
	if inlet_free and not outlet_free:
		hose_drag.complete_drag(_inlet_valve, _filter)
		print("[CentrifugeInteraction] Hose attached to inlet of Centrifuge #%d (only free valve)" % _filter.filter_id)
		return
	elif outlet_free and not inlet_free:
		hose_drag.complete_drag(_outlet_valve, _filter)
		print("[CentrifugeInteraction] Hose attached to outlet of Centrifuge #%d (only free valve)" % _filter.filter_id)
		return

	# Both valves are free — open the valve picker popup so player can choose
	var picker = DEFilterValvePicker.new()
	picker.name = "DEFilterValvePicker"
	picker.equipment_name = "Centrifuge"
	get_tree().current_scene.add_child(picker)
	picker.open_for_filter(_filter, hose_drag)

func _start_hose_drag_from_filter() -> void:
	var inlet_free = _inlet_valve and not _inlet_valve.port_connected
	var outlet_free = _outlet_valve and not _outlet_valve.port_connected

	if not inlet_free and not outlet_free:
		print("[CentrifugeInteraction] No free valves on Centrifuge #%d" % _filter.filter_id)
		return

	var existing = HoseDrag.find_active(get_tree())
	if existing != null:
		_attach_hose_from_drag(existing)
		return

	if inlet_free and not outlet_free:
		var drag = HoseDrag.new()
		get_tree().current_scene.add_child(drag)
		drag.start_drag(_inlet_valve, _filter)
		print("[CentrifugeInteraction] Started hose drag from inlet of Centrifuge #%d" % _filter.filter_id)
		return
	elif outlet_free and not inlet_free:
		var drag = HoseDrag.new()
		get_tree().current_scene.add_child(drag)
		drag.start_drag(_outlet_valve, _filter)
		print("[CentrifugeInteraction] Started hose drag from outlet of Centrifuge #%d" % _filter.filter_id)
		return

	# Both valves free — open valve picker so player chooses which to drag from
	var picker = DEFilterValvePicker.new()
	picker.name = "DEFilterValvePicker"
	picker.equipment_name = "Centrifuge"
	picker.mode = DEFilterValvePicker.PickerMode.START_DRAG
	get_tree().current_scene.add_child(picker)
	picker.open_for_filter(_filter, null)

func _start_filter_run() -> void:
	var source_fv = _find_connected_fermentor()
	if source_fv == null:
		print("[CentrifugeInteraction] No fermentor connected to inlet — can't start")
		return
	if source_fv.state != FermentorTank.FermentorState.READY:
		print("[CentrifugeInteraction] Fermentor not ready — state %d" % source_fv.state)
		return
	var target_bbt = _find_connected_bbt()
	if target_bbt == null:
		print("[CentrifugeInteraction] No BBT connected to outlet — can't start")
		return
	var transfer = source_fv.transfer_to_filter()
	if transfer.is_empty():
		print("[CentrifugeInteraction] Fermentor returned empty transfer data")
		return
	var batch_data_dict: Dictionary = transfer["batch_data"]
	var turbidity_factors = transfer["turbidity_factors"]
	var outlet_hose_len = _get_outlet_hose_length()
	_filter.start_filtering(batch_data_dict, turbidity_factors, source_fv, target_bbt, outlet_hose_len)
	print("[CentrifugeInteraction] Centrifuge run started — %.1f BBL from FV #%d → BBT #%d" % [
		batch_data_dict.get("current_bbl", 0.0), source_fv.tank_id, target_bbt.tank_id])

func _do_transfer_to_bbt() -> void:
	var connected_bbt = _find_connected_bbt()
	if connected_bbt == null:
		var bbts = get_tree().get_nodes_in_group("bright_tanks")
		for bbt in bbts:
			if bbt.state == 0:
				connected_bbt = bbt
				break
	if connected_bbt == null:
		print("[CentrifugeInteraction] No BBT available for transfer")
		return
	_filter.transfer_to_bbt(connected_bbt)
	print("[CentrifugeInteraction] Transferred to BBT #%d" % connected_bbt.tank_id)

func _open_check_filter_popup() -> void:
	var popup_layer := CanvasLayer.new()
	popup_layer.name = "CentrifugeMenu"
	popup_layer.layer = 90
	popup_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	popup_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 280)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -190
	panel.offset_top = -140
	panel.offset_right = 190
	panel.offset_bottom = 140
	popup_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Centrifuge #%d — Readings" % _filter.filter_id
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	_add_info_row(vbox, "State", _filter.get_state_name())
	_add_info_row(vbox, "Clean", "Yes" if _filter.is_clean else "No")

	if _filter.run and _filter.state == _filter.FilterState.RUNNING:
		_add_info_row(vbox, "RPM", "%d" % _filter.run.current_rpm)
		_add_info_row(vbox, "Progress", "%.0f%%" % (_filter.run.get_progress_percent() * 100.0))
		_add_info_row(vbox, "Current Clarity", "%.0f%%" % (_filter.run.get_current_clarity_power() * 100.0))
		_add_info_row(vbox, "Run Avg Clarity", "%.0f%%" % (_filter.run.get_average_clarity_power() * 100.0))
		_add_info_row(vbox, "Est. Turbidity", "%.2f" % _filter.run.get_estimated_post_turbidity())
	elif _filter.state == _filter.FilterState.COMPLETE:
		var rd = _filter.filter_run_data
		_add_info_row(vbox, "Avg Clarity", "%.0f%%" % (rd.get("avg_clarity_power", 0.0) * 100.0))
		_add_info_row(vbox, "Final RPM", "%d" % rd.get("rpm", 0))

	_add_info_row(vbox, "Inlet Hose", "Connected" if _has_inlet_hose() else "None")
	_add_info_row(vbox, "Outlet Hose", "Connected" if _has_outlet_hose() else "None")

	vbox.add_child(HSeparator.new())

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(popup_layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(popup_layer)

# ─── Hose / Connection Helpers ─────────────────────────────────────────────

func _has_inlet_hose() -> bool:
	if _inlet_valve and _inlet_valve.port_connected:
		return true
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.target_owner == _filter and hose.target_valve == _inlet_valve:
			return true
	return false

func _has_outlet_hose() -> bool:
	if _outlet_valve and _outlet_valve.port_connected:
		return true
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _filter and hose.source_valve == _outlet_valve:
			return true
	return false

func _get_hose_status_text() -> String:
	var inlet = "Connected" if _has_inlet_hose() else "None"
	var outlet = "Connected" if _has_outlet_hose() else "None"
	return "Inlet: %s | Outlet: %s" % [inlet, outlet]

func _get_outlet_hose_length() -> float:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		var is_outlet = false
		if (hose.source_owner == _filter or hose.source_valve == _outlet_valve):
			if hose.target_owner and hose.target_owner.is_in_group("bright_tanks"):
				is_outlet = true
		if (hose.target_owner == _filter or hose.target_valve == _outlet_valve):
			if hose.source_owner and hose.source_owner.is_in_group("bright_tanks"):
				is_outlet = true
		if is_outlet and hose.path_points.size() >= 2:
			var total: float = 0.0
			for i in range(1, hose.path_points.size()):
				total += hose.path_points[i - 1].distance_to(hose.path_points[i])
			return total
	return 0.0

func _find_connected_fermentor():
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.target_owner == _filter or hose.target_valve == _inlet_valve:
			var sv = hose.get("source_valve")
			var candidate = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if candidate and candidate.is_in_group("fermentor_tanks"):
				return candidate
		if hose.source_owner == _filter or hose.source_valve == _inlet_valve:
			var tv = hose.get("target_valve")
			var candidate = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if candidate and candidate.is_in_group("fermentor_tanks"):
				return candidate
	return null

func _find_connected_bbt():
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == _filter or hose.source_valve == _outlet_valve:
			var tv = hose.get("target_valve")
			var candidate = SwingPanel.resolve_endpoint(hose.target_owner,
				tv.valve_id if tv != null else "")
			if candidate and candidate.is_in_group("bright_tanks"):
				return candidate
		if hose.target_owner == _filter or hose.target_valve == _outlet_valve:
			var sv = hose.get("source_valve")
			var candidate = SwingPanel.resolve_endpoint(hose.source_owner,
				sv.valve_id if sv != null else "")
			if candidate and candidate.is_in_group("bright_tanks"):
				return candidate
	return null

func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

# ─── Helpers ──────────────────────────────────────────────────────────────

func _add_info_row(parent: VBoxContainer, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	lbl.custom_minimum_size = Vector2(110, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 13)
	val.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

# ─── Floating "Push Out Filter" World Button ─────────────────────────────

func _show_push_out_world_btn() -> void:
	if _push_out_world_btn != null and is_instance_valid(_push_out_world_btn):
		_push_out_world_btn.global_position = _filter.global_position + Vector2(-90, -80)
		return

	_push_out_world_btn = Button.new()
	_push_out_world_btn.text = "Push Out Filter"
	_push_out_world_btn.custom_minimum_size = Vector2(180, 44)
	_push_out_world_btn.add_theme_font_size_override("font_size", 14)
	_push_out_world_btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))

	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = Color(0.15, 0.28, 0.12, 0.9)
	style_normal.corner_radius_top_left = 6
	style_normal.corner_radius_top_right = 6
	style_normal.corner_radius_bottom_left = 6
	style_normal.corner_radius_bottom_right = 6
	style_normal.content_margin_left = 12
	style_normal.content_margin_right = 12
	style_normal.content_margin_top = 6
	style_normal.content_margin_bottom = 6
	style_normal.border_width_top = 2
	style_normal.border_width_bottom = 2
	style_normal.border_width_left = 2
	style_normal.border_width_right = 2
	style_normal.border_color = Color(0.45, 0.75, 0.35, 0.8)
	_push_out_world_btn.add_theme_stylebox_override("normal", style_normal)
	var style_hover := style_normal.duplicate()
	style_hover.bg_color = Color(0.20, 0.36, 0.16, 0.95)
	style_hover.border_color = Color(0.55, 0.90, 0.40, 0.9)
	_push_out_world_btn.add_theme_stylebox_override("hover", style_hover)
	var style_pressed := style_normal.duplicate()
	style_pressed.bg_color = Color(0.25, 0.42, 0.20, 0.95)
	_push_out_world_btn.add_theme_stylebox_override("pressed", style_pressed)

	_push_out_world_btn.pressed.connect(func():
		_filter.push_out()
		_destroy_push_out_world_btn()
	)
	_push_out_world_btn.z_index = 10
	get_tree().current_scene.add_child(_push_out_world_btn)
	_push_out_world_btn.global_position = _filter.global_position + Vector2(-90, -80)

func _destroy_push_out_world_btn() -> void:
	if _push_out_world_btn != null and is_instance_valid(_push_out_world_btn):
		_push_out_world_btn.queue_free()
	_push_out_world_btn = null

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for mn in ["BrightTankMenu", "FermentorMenu", "CipPopup", "BbtCipPopup",
			   "TankReadsPopup", "VesselMenu", "BrewhouseMenu", "LauterFlowPanel",
			   "ComputerMenu", "GlassStorageMenu", "RecipeCreation",
			   "GrainOutMinigame", "PackagingLineMenu", "DEFilterMenu",
			   "CentrifugeMenu", "CrossFlowMenu",
			   "HoseValvePicker", "BbtHoseValvePicker", "BadConnectionWarning",
			   "YeastHarvestPopup", "YeastInfoPopup", "YeastPitchPopup",
			   "YeastKegMenu", "BeerKegMenu", "WasteOutMinigame",
			   "PartsConnectionMenu", "PartsBuilder3D", "ValveChoicePopup",
			   "PartsEditPopup", "ValveManagerPopup"]:
		var node = scene.find_child(mn, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false

