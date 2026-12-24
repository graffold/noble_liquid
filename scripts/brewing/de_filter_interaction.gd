# de_filter_interaction.gd
# Makes a DEFilter clickable + E-key interactable.
# Spawns TWO valves (inlet on top, outlet on bottom) and a proximity area.
# Menu has 4 standard actions: Attach Hose, CIP, Filter, Check Filter.
# Attach as a child Node of a DEFilter StaticBody2D.
extends Node
class_name DEFilterInteraction

var _filter = null            # DEFilter parent
var _inlet_valve: TankValve = null   # Top valve — beer comes IN from fermentor
var _outlet_valve: TankValve = null  # Bottom valve — beer goes OUT to BBT
var _player_inside: bool = false
var _area: Area2D = null

## Floating world-space "Push Out Filter" button (like hose drag's "Attach to vessel")
var _push_out_world_btn: Button = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_filter = get_parent()
	if _filter == null or not _filter.has_method("start_filtering"):
		push_warning("[DEFilterInteraction] Parent is not a DEFilter")
		_filter = null
		return

	_spawn_valves()
	_create_proximity_area()
	print("[DEFilterInteraction] Ready on DE Filter #%d" % _filter.filter_id)

# ─── Live Label (updates to show filter status in the world) ─────────────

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
	var name_str: String = "DE Filter"
	var fill_frac: float = 0.0
	var bar_color := Color(0.36, 0.78, 0.65, 0.75)  # teal/green for filter progress
	match _filter.state:
		0:  # IDLE
			lbl.text = "%s\n%s" % [name_str, "Clean" if _filter.is_clean else "Dirty"]
		1:  # RUNNING
			if _filter.run != null:
				fill_frac = _filter.run.get_progress_percent()
				var psi: String = _filter.run.get_pressure_description()
				lbl.text = "%s\n%s" % [name_str, psi]
				# Color shifts toward red at high pressure
				var press_pct: float = _filter.run.get_pressure_percent()
				if press_pct > 0.8:
					bar_color = Color(0.9, 0.3, 0.2, 0.8)  # red — danger
				elif press_pct > 0.6:
					bar_color = Color(0.9, 0.7, 0.2, 0.8)  # yellow — warning
			else:
				lbl.text = "%s\nFiltering..." % name_str
		2:  # BLOWOUT
			fill_frac = 1.0
			bar_color = Color(0.9, 0.2, 0.15, 0.85)  # red
			lbl.text = "%s\nBLOWOUT!" % name_str
		3:  # COMPLETE
			fill_frac = 1.0
			lbl.text = "%s\nDone" % name_str
			_show_push_out_world_btn()
		4:  # CLEANING
			lbl.text = "%s\nCleaning" % name_str
		_:
			lbl.text = name_str
	# Hide floating push-out button when not in COMPLETE state
	if _filter.state != 3:  # not COMPLETE
		_destroy_push_out_world_btn()
	_update_fill_bar(fill_frac, bar_color)
	# Self-heal: if a valve still reads "connected" but no hose is actually on it,
	# free it so the filter returns to standby and can be re-used for another run.
	_free_stuck_valves()

## Visual progress bar inside the filter body.
func _update_fill_bar(fill_fraction: float, color: Color = Color(0.36, 0.78, 0.65, 0.75)) -> void:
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
	bar.color = color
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
	# Show BBL filtered (to the tenth) instead of a percentage while running.
	var prog_text: String = "%d%%" % int(fill_fraction * 100.0)
	var run = _filter.get("run")
	if run != null and is_instance_valid(run) and run.get("beer_filtered_bbl") != null:
		prog_text = "%.1f BBL" % float(run.beer_filtered_bbl)
	pct_lbl.text = prog_text
	pct_lbl.position = Vector2(visual.position.x, visual.position.y + vis_h - 14)
	pct_lbl.size = Vector2(vis_w, 14)

# ─── Valve Setup ──────────────────────────────────────────────────────────

func _spawn_valves() -> void:
	var offs: Dictionary = _filter.get_valve_offsets() if _filter.has_method("get_valve_offsets") \
		else {"inlet": Vector2(0, -30), "outlet": Vector2(0, 30)}
	# Inlet valve — beer enters here from the FV (right end of the manifold)
	_inlet_valve = TankValve.new()
	_inlet_valve.name = "InletValve"
	_inlet_valve.valve_id = "filter_inlet"
	_inlet_valve.valve_size = 12.0
	_inlet_valve.valve_offset = offs["inlet"]
	_filter.add_child.call_deferred(_inlet_valve)
	_inlet_valve.valve_clicked.connect(_on_valve_clicked)

	# Outlet valve — beer exits to the BBT (left end of the manifold)
	_outlet_valve = TankValve.new()
	_outlet_valve.name = "OutletValve"
	_outlet_valve.valve_id = "filter_outlet"
	_outlet_valve.valve_size = 12.0
	_outlet_valve.valve_offset = offs["outlet"]
	_filter.add_child.call_deferred(_outlet_valve)
	_outlet_valve.valve_clicked.connect(_on_valve_clicked)

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "DEFilterInteractArea"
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
				vim.register(self, _filter, "DE Filter #%d" % _filter.filter_id)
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
	print("[DEFilterInteraction] interact_from_manager() on DE Filter #%d" % _filter.filter_id)
	_open_filter_menu()

func _is_click_on_filter(viewport_pos: Vector2) -> bool:
	if _filter == null:
		return false
	var local_rect: Rect2
	if _filter.has_method("get_click_rect"):
		local_rect = _filter.get_click_rect()
	else:
		var visual = _filter.get_node_or_null("Visual") as ColorRect
		if visual == null:
			return false
		local_rect = Rect2(visual.position, visual.size)
	var world_pos: Vector2 = _filter.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(_filter.global_position + local_rect.position, local_rect.size)
	return rect.has_point(world_pos)

# ─── Filter Menu (4 standard actions) ─────────────────────────────────────

func _open_filter_menu() -> void:
	if GameManager.block_brewing_if_taproom():
		return   # filtering locked while the taproom is open
	if _any_menu_open():
		return
	# Make sure valve state is honest before we build the Attach Hose button.
	_free_stuck_valves()

	var layer := CanvasLayer.new()
	layer.name = "DEFilterMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 380)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -215
	panel.offset_right = 210
	panel.offset_bottom = 215
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "DE Filter #%d" % _filter.filter_id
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

	# Hose status line
	var hose_status := Label.new()
	hose_status.text = _get_hose_status_text()
	hose_status.add_theme_font_size_override("font_size", 11)
	hose_status.add_theme_color_override("font_color", Color(0.55, 0.55, 0.50))
	hose_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hose_status)

	vbox.add_child(HSeparator.new())

	# ── Running state: show pressure/progress + DE controls ──
	if _filter.state == _filter.FilterState.RUNNING and _filter.run:
		_add_running_controls(vbox, layer)
		vbox.add_child(HSeparator.new())

	# ── Blowout state: show clean & restart ──
	elif _filter.state == _filter.FilterState.BLOWOUT:
		var clean_btn := Button.new()
		clean_btn.text = "Clean & Restart"
		clean_btn.custom_minimum_size = Vector2(0, 38)
		clean_btn.tooltip_text = "Clean the filter and continue from where you left off"
		clean_btn.pressed.connect(func():
			_filter.clean_and_restart()
			_close_menu(layer)
		)
		vbox.add_child(clean_btn)
		vbox.add_child(HSeparator.new())

	# ── Complete state: show push-out + transfer buttons ──
	elif _filter.state == _filter.FilterState.COMPLETE:
		var pushout_btn := Button.new()
		pushout_btn.text = "Push Out Filter"
		pushout_btn.custom_minimum_size = Vector2(0, 38)
		pushout_btn.tooltip_text = "Push any remaining beer through the filter into the BBT"
		pushout_btn.pressed.connect(func():
			_filter.push_out()
			_destroy_push_out_world_btn()
			_close_menu(layer)
		)
		vbox.add_child(pushout_btn)
		vbox.add_child(HSeparator.new())

	# ── 4 Standard Actions ──

	# 1. Attach Hose (receive an incoming drag OR start a new drag from this filter)
	var attach_btn := Button.new()
	attach_btn.custom_minimum_size = Vector2(0, 38)
	var active_drag = _find_active_hose_drag()
	if active_drag != null:
		# A hose is being dragged — player can connect it to this filter
		attach_btn.text = "Attach Hose"
		attach_btn.tooltip_text = "Connect the hose you're dragging to this filter"
		attach_btn.pressed.connect(func():
			_close_menu(layer)
			_attach_hose_from_drag(active_drag)
		)
	else:
		# No active drag — player can START a hose from this filter
		var has_free_valve = (_inlet_valve and not _inlet_valve.port_connected) or (_outlet_valve and not _outlet_valve.port_connected)
		attach_btn.text = "Attach Hose"
		attach_btn.disabled = not has_free_valve
		if has_free_valve:
			attach_btn.tooltip_text = "Start dragging a hose from this filter to another vessel"
			attach_btn.pressed.connect(func():
				_close_menu(layer)
				_start_hose_drag_from_filter()
			)
		else:
			attach_btn.tooltip_text = "Both valves already have hoses connected"
	vbox.add_child(attach_btn)

	# 2. CIP (Clean In Place)
	var cip_btn := Button.new()
	cip_btn.text = "CIP"
	cip_btn.custom_minimum_size = Vector2(0, 38)
	var can_cip = (_filter.state == _filter.FilterState.IDLE and not _filter.is_clean)
	cip_btn.disabled = not can_cip
	if _filter.is_clean:
		cip_btn.tooltip_text = "Filter is already clean"
	elif _filter.state != _filter.FilterState.IDLE:
		cip_btn.tooltip_text = "Filter must be idle to clean"
	else:
		cip_btn.tooltip_text = "Clean the filter (Clean-In-Place)"
	cip_btn.pressed.connect(func():
		_filter.clean()
		_close_menu(layer)
	)
	vbox.add_child(cip_btn)

	# 3. Filter (start a filter run)
	var filter_btn := Button.new()
	filter_btn.text = "Filter"
	filter_btn.custom_minimum_size = Vector2(0, 38)
	var can_filter = (_filter.state == _filter.FilterState.IDLE and _filter.is_clean
		and _has_inlet_hose() and _has_outlet_hose() and not _filter.pump_failed())
	filter_btn.disabled = not can_filter
	if _filter.pump_failed():
		filter_btn.tooltip_text = "The filter pump has failed — Service pump"
	elif not _filter.is_clean:
		filter_btn.tooltip_text = "CIP the filter first"
	elif _filter.state != _filter.FilterState.IDLE:
		filter_btn.tooltip_text = "Filter is busy"
	elif not _has_inlet_hose():
		filter_btn.tooltip_text = "Attach an inlet hose from a fermentor"
	elif not _has_outlet_hose():
		filter_btn.tooltip_text = "Attach an outlet hose to a BBT"
	else:
		filter_btn.tooltip_text = "Start filtering beer through the DE filter"
	# Tooltips never show on a controller — put the reason on the button itself.
	if not can_filter:
		filter_btn.text = "Filter — %s" % filter_btn.tooltip_text
	filter_btn.pressed.connect(func():
		_close_menu(layer)
		_start_filter_run()
	)
	vbox.add_child(filter_btn)

	# 4. Check Filter
	var check_btn := Button.new()
	check_btn.text = "Check Filter"
	check_btn.custom_minimum_size = Vector2(0, 38)
	var is_running = (_filter.state == _filter.FilterState.RUNNING
		or _filter.state == _filter.FilterState.COMPLETE
		or _filter.state == _filter.FilterState.BLOWOUT)
	check_btn.disabled = not is_running and _filter.state == _filter.FilterState.IDLE
	check_btn.tooltip_text = "View filter pressure, progress, and clarity readings"
	check_btn.pressed.connect(func():
		_close_menu(layer)
		_open_check_filter_popup()
	)
	vbox.add_child(check_btn)

	# Service the skid pump (seal / gaskets, PumpState)
	var svc_btn := Button.new()
	svc_btn.text = "Service pump"
	svc_btn.custom_minimum_size = Vector2(0, 38)
	svc_btn.tooltip_text = "Replace the filter pump's seals and gaskets"
	svc_btn.pressed.connect(func():
		_close_menu(layer)
		_filter.open_pump_service()
	)
	vbox.add_child(svc_btn)

	# 5. Move Filter — same rules as the FV: must sit on epoxy floor, clear of other
	#    equipment. Only when idle (not mid-run / not holding beer).
	var move_btn := Button.new()
	move_btn.text = "Move Filter"
	move_btn.custom_minimum_size = Vector2(0, 38)
	var can_move: bool = _filter.state == _filter.FilterState.IDLE
	move_btn.disabled = not can_move
	move_btn.tooltip_text = ("Pick up and reposition this filter (epoxy floor, clear of other equipment)"
		if can_move else "Filter must be idle to move")
	move_btn.pressed.connect(func():
		var vmm = get_node_or_null("/root/VesselMoveManager")
		_close_menu(layer)
		if vmm and vmm.has_method("start_move"):
			vmm.start_move(_filter)
	)
	vbox.add_child(move_btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _add_running_controls(vbox: VBoxContainer, layer: CanvasLayer) -> void:
	# Pressure bar
	var pressure_row := HBoxContainer.new()
	pressure_row.add_theme_constant_override("separation", 8)
	vbox.add_child(pressure_row)

	var pressure_lbl := Label.new()
	pressure_lbl.text = "Pressure:"
	pressure_lbl.add_theme_font_size_override("font_size", 13)
	pressure_row.add_child(pressure_lbl)

	var pressure_bar := ProgressBar.new()
	pressure_bar.min_value = 0.0
	pressure_bar.max_value = 1.0
	pressure_bar.value = _filter.run.get_pressure_percent()
	pressure_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pressure_bar.custom_minimum_size = Vector2(0, 20)
	pressure_row.add_child(pressure_bar)

	var pressure_desc := Label.new()
	pressure_desc.text = _filter.run.get_pressure_description()
	pressure_desc.add_theme_font_size_override("font_size", 11)
	pressure_desc.add_theme_color_override("font_color", _pressure_color())
	pressure_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(pressure_desc)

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

	# DE-specific controls: speed + dose
	var speed_btn_slow := Button.new()
	speed_btn_slow.text = "Slow Down"
	speed_btn_slow.custom_minimum_size = Vector2(0, 34)
	speed_btn_slow.tooltip_text = "Reduce flow speed — lowers pressure buildup"
	speed_btn_slow.pressed.connect(func():
		_filter.set_flow_speed(_filter.run.flow_speed - 0.15)
		_close_menu(layer)
	)
	vbox.add_child(speed_btn_slow)

	var speed_btn_fast := Button.new()
	speed_btn_fast.text = "Speed Up"
	speed_btn_fast.custom_minimum_size = Vector2(0, 34)
	speed_btn_fast.tooltip_text = "Increase flow speed — faster but more pressure"
	speed_btn_fast.pressed.connect(func():
		_filter.set_flow_speed(_filter.run.flow_speed + 0.15)
		_close_menu(layer)
	)
	vbox.add_child(speed_btn_fast)

	var dose_btn := Button.new()
	dose_btn.text = "Add DE Dose"
	dose_btn.custom_minimum_size = Vector2(0, 34)
	dose_btn.tooltip_text = "Add more diatomaceous earth — reduces pressure, extends run"
	dose_btn.pressed.connect(func():
		_filter.add_de_dose(0.2)
		# Handling diatomaceous earth makes a powdery mess around the filter that
		# builds up with each dose (solid → swept up). Not a beer-infection risk.
		var mm = _filter.get_node_or_null("/root/MessManager")
		if mm and mm.has_method("spawn"):
			mm.spawn((_filter as Node2D).global_position + Vector2(randf_range(-24, 24), 40),
				Mess.Kind.SOLID, 0.5, randf_range(0.5, 0.8), "spilled DE powder", false)
		_close_menu(layer)
	)
	vbox.add_child(dose_btn)

## Say why a filter start was refused (it used to only print to the console).
func _toast(msg: String) -> void:
	print("[DEFilterInteraction] ", msg)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.5)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _pressure_color() -> Color:
	if _filter.run == null:
		return Color(0.7, 0.7, 0.7)
	var pct = _filter.run.get_pressure_percent()
	if pct < 0.5:
		return Color(0.4, 0.8, 0.4)   # green
	elif pct < 0.7:
		return Color(0.9, 0.8, 0.3)   # yellow
	elif pct < 0.9:
		return Color(0.9, 0.5, 0.2)   # orange
	else:
		return Color(0.9, 0.2, 0.2)   # red

# ─── Action Callbacks ──────────────────────────────────────────────────────

func _attach_hose_from_drag(hose_drag: HoseDrag) -> void:
	# Check how many valves are available (not connected)
	var inlet_free = _inlet_valve and not _inlet_valve.port_connected
	var outlet_free = _outlet_valve and not _outlet_valve.port_connected

	if not inlet_free and not outlet_free:
		print("[DEFilterInteraction] Both valves already connected on DE Filter #%d" % _filter.filter_id)
		return

	# If only one valve is free, connect directly (no popup needed)
	if inlet_free and not outlet_free:
		hose_drag.complete_drag(_inlet_valve, _filter)
		print("[DEFilterInteraction] Hose attached to inlet of DE Filter #%d (only free valve)" % _filter.filter_id)
		return
	elif outlet_free and not inlet_free:
		hose_drag.complete_drag(_outlet_valve, _filter)
		print("[DEFilterInteraction] Hose attached to outlet of DE Filter #%d (only free valve)" % _filter.filter_id)
		return

	# Both valves are free — open the valve picker popup so player can choose
	var picker = DEFilterValvePicker.new()
	picker.name = "DEFilterValvePicker"
	get_tree().current_scene.add_child(picker)
	picker.open_for_filter(_filter, hose_drag)

func _start_hose_drag_from_filter() -> void:
	# Check how many valves are free
	var inlet_free = _inlet_valve and not _inlet_valve.port_connected
	var outlet_free = _outlet_valve and not _outlet_valve.port_connected

	if not inlet_free and not outlet_free:
		print("[DEFilterInteraction] No free valves on DE Filter #%d" % _filter.filter_id)
		return

	# If a drag is already active, attach it here instead
	var existing = HoseDrag.find_active(get_tree())
	if existing != null:
		_attach_hose_from_drag(existing)
		return

	# If only one valve is free, start drag directly from it
	if inlet_free and not outlet_free:
		var drag = HoseDrag.new()
		get_tree().current_scene.add_child(drag)
		drag.start_drag(_inlet_valve, _filter)
		print("[DEFilterInteraction] Started hose drag from inlet of DE Filter #%d" % _filter.filter_id)
		return
	elif outlet_free and not inlet_free:
		var drag = HoseDrag.new()
		get_tree().current_scene.add_child(drag)
		drag.start_drag(_outlet_valve, _filter)
		print("[DEFilterInteraction] Started hose drag from outlet of DE Filter #%d" % _filter.filter_id)
		return

	# Both valves free — open valve picker so player chooses which to drag from
	var picker = DEFilterValvePicker.new()
	picker.name = "DEFilterValvePicker"
	picker.mode = DEFilterValvePicker.PickerMode.START_DRAG
	get_tree().current_scene.add_child(picker)
	picker.open_for_filter(_filter, null)

func _start_filter_run() -> void:
	var source_fv = _find_connected_fermentor()
	if source_fv == null:
		_toast("The filter's inlet hose isn't connected to a fermentor.")
		return
	if source_fv.state != FermentorTank.FermentorState.READY:
		_toast("FV #%d isn't ready to filter yet — finish conditioning first." % source_fv.tank_id)
		return
	var target_bbt = _find_connected_bbt()
	if target_bbt == null:
		_toast("The filter's outlet hose isn't connected to a bright tank.")
		return
	# Check the bright tank BEFORE the FV hands its beer over — once it does it
	# sits in FILTERING, and a refused start would strand it there.
	if target_bbt.has_method("can_take_filter_run") and not target_bbt.can_take_filter_run(source_fv.batch_data):
		_toast("BT #%d already holds other beer — empty and clean it first." % target_bbt.tank_id)
		return
	# Prepare the batch data + turbidity (FV stays in FILTERING state, doesn't empty)
	var transfer = source_fv.transfer_to_filter()
	if transfer.is_empty():
		print("[DEFilterInteraction] Fermentor returned empty transfer data")
		return
	var batch_data_dict: Dictionary = transfer["batch_data"]
	var turbidity_factors = transfer["turbidity_factors"]
	# Measure outlet hose length (filter → BBT) for line hold calculation
	var outlet_hose_len = _get_outlet_hose_length()
	# Start with flow-through: FV drains → filter → BBT fills each minute
	_filter.start_filtering(batch_data_dict, turbidity_factors, source_fv, target_bbt, outlet_hose_len)
	print("[DEFilterInteraction] DE filter run started — %.1f BBL from FV #%d → BBT #%d" % [
		batch_data_dict.get("current_bbl", 0.0), source_fv.tank_id, target_bbt.tank_id])

func _do_transfer_to_bbt() -> void:
	var connected_bbt = _find_connected_bbt()
	if connected_bbt == null:
		# Fallback: find any empty BBT
		var bbts = get_tree().get_nodes_in_group("bright_tanks")
		for bbt in bbts:
			if bbt.state == 0:  # EMPTY
				connected_bbt = bbt
				break
	if connected_bbt == null:
		print("[DEFilterInteraction] No BBT available for transfer")
		return
	_filter.transfer_to_bbt(connected_bbt)
	print("[DEFilterInteraction] Transferred to BBT #%d" % connected_bbt.tank_id)

func _open_check_filter_popup() -> void:
	# Quick info popup showing current filter readings
	var layer := CanvasLayer.new()
	layer.name = "DEFilterMenu"  # reuse name so _any_menu_open catches it
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _filter.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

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
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "DE Filter #%d — Readings" % _filter.filter_id
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	_add_info_row(vbox, "State", _filter.get_state_name())
	_add_info_row(vbox, "Clean", "Yes" if _filter.is_clean else "No")

	if _filter.run and _filter.state == _filter.FilterState.RUNNING:
		_add_info_row(vbox, "Pressure", "%.0f%%" % (_filter.run.get_pressure_percent() * 100.0))
		_add_info_row(vbox, "Progress", "%.0f%%" % (_filter.run.get_progress_percent() * 100.0))
		_add_info_row(vbox, "Flow Speed", "%.0f%%" % (_filter.run.flow_speed * 100.0))
		_add_info_row(vbox, "DE Dose", "%.0f%%" % (_filter.run.de_dose_level * 100.0))
	elif _filter.state == _filter.FilterState.COMPLETE:
		var rd = _filter.filter_run_data
		_add_info_row(vbox, "Resets", "%d" % rd.get("resets", 0))
		_add_info_row(vbox, "Beer Lost", "%.2f BBL" % rd.get("beer_lost_bbl", 0.0))
	elif _filter.state == _filter.FilterState.BLOWOUT:
		_add_info_row(vbox, "Beer Lost", "%.2f BBL" % _filter.filter_spec.total_beer_loss_bbl)

	_add_info_row(vbox, "Inlet Hose", "Connected" if _has_inlet_hose() else "None")
	_add_info_row(vbox, "Outlet Hose", "Connected" if _has_outlet_hose() else "None")

	vbox.add_child(HSeparator.new())

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

# ─── Hose / Connection Helpers ─────────────────────────────────────────────

## Frees any valve whose port_connected flag is stuck true with no real hose
## attached. This is what lets the filter go back to standby after a run +
## push out + detach, so the player can hook up hoses and filter again.
func _free_stuck_valves() -> void:
	for v in [_inlet_valve, _outlet_valve]:
		if v == null or not v.port_connected:
			continue
		if not _valve_has_real_hose(v):
			v.detach_hose()
			print("[DEFilterInteraction] Freed stuck valve '%s' on DE Filter #%d" % [
				v.valve_id, _filter.filter_id])

## True if there is a genuine connection on this valve — either a hose currently
## being dragged from it, or a spawned ground hose that references it.
func _valve_has_real_hose(v: Node) -> bool:
	var drag = _find_active_hose_drag()
	if drag != null and drag.source_valve == v:
		return true
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		if hose.source_valve == v or hose.target_valve == v:
			return true
	return false

func _has_inlet_hose() -> bool:
	if _inlet_valve and _inlet_valve.port_connected:
		return true
	# Also check ground hoses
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
	## Returns the pixel length of the outlet hose (filter → BBT).
	## Longer hose = more beer trapped in lines = lower line hold %.
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		# Outlet hose: source is this filter, target is a BBT (or reverse)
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
	# Look for a fermentor connected to our inlet valve (resolves through swing panels)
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
	# Look for a BBT connected to our outlet valve (resolves through swing panels)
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
		# Already showing — just update position
		_push_out_world_btn.global_position = _filter.global_position + Vector2(-90, -80)
		return

	_push_out_world_btn = Button.new()
	_push_out_world_btn.text = "Push Out Filter"
	_push_out_world_btn.custom_minimum_size = Vector2(180, 44)
	_push_out_world_btn.add_theme_font_size_override("font_size", 14)
	_push_out_world_btn.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))

	# Style — amber/orange brewery look (distinct from green hose button)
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
			   "HoseValvePicker", "BbtHoseValvePicker", "DEFilterValvePicker", "BadConnectionWarning",
			   "YeastHarvestPopup", "YeastInfoPopup", "YeastPitchPopup",
			   "YeastKegMenu", "WasteOutMinigame", 			   "PartsConnectionMenu", "PartsBuilder3D", "ValveChoicePopup",
			   "PartsEditPopup", "ValveManagerPopup"]:
		var node = scene.find_child(mn, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false
