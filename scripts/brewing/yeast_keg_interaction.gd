# yeast_keg_interaction.gd
# Makes a YeastKeg clickable + E-key interactable.
# Spawns a valve on the keg for hose connections.
# Shows context menus based on keg state.
# Attach as a child Node of a YeastKeg StaticBody2D.
extends Node
class_name YeastKegInteraction

var _keg = null              # YeastKeg parent
var _valve: TankValve = null  # Valve for hose connections
var _player_inside: bool = false
var _area: Area2D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_keg = get_parent()
	if _keg == null or not _keg.has_method("can_receive"):
		push_warning("[YeastKegInteraction] Parent is not a YeastKeg")
		_keg = null
		return

	_spawn_valve()
	_create_proximity_area()
	print("[YeastKegInteraction] Ready on Yeast Keg #%d" % _keg.keg_id)

# ─── Valve ─────────────────────────────────────────────────────────────

func _spawn_valve() -> void:
	_valve = TankValve.new()
	_valve.name = "KegValve"
	_valve.valve_id = "keg_input"
	_valve.valve_size = 12.0
	# Keg is smaller than a tank — valve near the top
	_valve.valve_offset = Vector2(0, -15)
	_keg.add_child.call_deferred(_valve)
	_valve.valve_clicked.connect(_on_valve_clicked)

# ─── Proximity Detection ──────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "YeastKegInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(100, 100)
	col.shape = shape
	_area.add_child(col)
	_keg.add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, _keg, "Yeast Keg #%d" % _keg.keg_id)
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)

# ─── Input Handling ────────────────────────────────────────────────────

func _on_valve_clicked(_valve_ref) -> void:
	if not _any_menu_open():
		_open_keg_menu()

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _any_menu_open():
			_open_keg_menu()

func _input(event: InputEvent) -> void:
	if _keg == null:
		return
	# PERFORMANCE: skip the expensive menu scan on non-click events (mouse motion etc.)
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _any_menu_open() or MenuStack.pointer_over_ui():
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_click_on_keg(event.position):
			_open_keg_menu()
			get_viewport().set_input_as_handled()
			return

	# E-key handled by VesselInteractionManager

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _keg == null:
		return
	if _any_menu_open():
		return
	print("[YeastKegInteraction] interact_from_manager() on Yeast Keg #%d" % _keg.keg_id)
	_open_keg_menu()

func _is_click_on_keg(viewport_pos: Vector2) -> bool:
	if _keg == null:
		return false
	var visual = _keg.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return false
	var world_pos: Vector2 = _keg.get_canvas_transform().affine_inverse() * viewport_pos
	var rect := Rect2(
		_keg.global_position + visual.position,
		visual.size
	)
	return rect.has_point(world_pos)

# ─── Keg Menu ─────────────────────────────────────────────────────────

func _open_keg_menu() -> void:
	if _any_menu_open():
		return

	var actions := _get_available_actions()
	if actions.is_empty():
		return

	var layer := CanvasLayer.new()
	layer.name = "YeastKegMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _keg.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 300)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -190
	panel.offset_top = -150
	panel.offset_right = 190
	panel.offset_bottom = 150
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Yeast Keg #%d" % _keg.keg_id
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var status := Label.new()
	status.text = _keg.get_status_text()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	# Show yeast details if keg has yeast
	if _keg.state == YeastKeg.KegState.FULL and _keg.stored_batch:
		vbox.add_child(HSeparator.new())
		var batch = _keg.stored_batch
		_add_info_row(vbox, "Yeast", batch.yeast_name)
		_add_info_row(vbox, "Generation", "Gen %d" % batch.generation)
		_add_info_row(vbox, "Viability", "%.0f%%" % (batch.viability * 100.0))
		if batch.cell_count_known:
			_add_info_row(vbox, "Cell Count", "%.0f billion" % batch.cell_count_billions)
		else:
			_add_info_row(vbox, "Cell Count", "Unknown")
		_add_info_row(vbox, "Health", YeastBatch.generation_health_label(batch.generation))
		var hours_left: float = maxf(48.0 - batch.hours_since_harvest, 0.0)
		if hours_left > 24.0:
			_add_info_row(vbox, "Fresh for", "%.0f hours" % hours_left)
		elif hours_left > 0.0:
			_add_info_row(vbox, "Fresh for", "%.0f hours — use soon!" % hours_left)
		else:
			_add_info_row(vbox, "Freshness", "Past prime — viability dropping")
		_add_info_row(vbox, "Source", "Brew #%d — %s" % [batch.source_brew_id, batch.source_recipe_name])
		# Off-flavor burden warning
		if batch.off_flavor_burden > 0.0:
			var dia_tier: String = FermentorTank.off_flavor_tier(batch.diacetyl_at_harvest)
			var acet_tier: String = FermentorTank.off_flavor_tier(batch.acetaldehyde_at_harvest)
			var burden_text: String = ""
			if batch.diacetyl_at_harvest >= FermentorTank.OFF_FLAVOR_CLEAN:
				burden_text += "Diacetyl: %s" % dia_tier
			if batch.acetaldehyde_at_harvest >= FermentorTank.OFF_FLAVOR_CLEAN:
				if burden_text != "":
					burden_text += " / "
				burden_text += "Acetaldehyde: %s" % acet_tier
			_add_info_row_colored(vbox, "Off-Flavors", burden_text, Color(0.95, 0.65, 0.2))
		vbox.add_child(HSeparator.new())

	# Action buttons
	for action in actions:
		var btn := Button.new()
		btn.text = action["label"]
		btn.custom_minimum_size = Vector2(0, 38)
		btn.disabled = not action.get("enabled", true)
		if action.has("tooltip"):
			btn.tooltip_text = action["tooltip"]
		if action.has("callback"):
			var callback: Callable = action["callback"]
			btn.pressed.connect(func():
				_close_menu(layer)
				callback.call()
			)
		else:
			btn.pressed.connect(func(): _close_menu(layer))
		vbox.add_child(btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = _keg.get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _get_available_actions() -> Array:
	var actions: Array = []
	var keg_state: int = _keg.state

	# "Attach Hose to Valve" — available if a drag is in progress
	var active_drag = _find_active_hose_drag()
	if active_drag != null:
		actions.append({
			"label": "Attach Hose to Keg",
			"enabled": true,
			"tooltip": "Connect the hose you're dragging to this yeast keg",
			"callback": func():
				_attach_hose_from_drag(active_drag)
		})

	# Detach Hose
	var has_hose = _keg_has_hose_attached()
	actions.append({
		"label": "Detach Hose",
		"enabled": has_hose,
		"tooltip": "Disconnect the hose from this keg" if has_hose else "No hose attached",
		"callback": func():
			_detach_hose()
	})

	# Pick Up / Put Down
	var player = _find_player()
	if _keg.is_being_carried:
		actions.append({
			"label": "Put Down",
			"enabled": true,
			"tooltip": "Set the keg down here",
			"callback": func():
				_keg.putdown()
		})
	elif player and not player.is_carrying_keg and not player.is_dragging_hose:
		var can_pickup: bool = not has_hose  # can't carry if hose attached
		actions.append({
			"label": "Pick Up",
			"enabled": can_pickup,
			"tooltip": "Carry this keg (empty = normal speed, full = slow)" if can_pickup else "Detach hose before picking up",
			"callback": func():
				_keg.pickup(player)
		})

	match keg_state:
		YeastKeg.KegState.EMPTY:
			actions.append({
				"label": "Clean Keg",
				"enabled": not _keg.is_clean and not _keg.is_being_carried,
				"tooltip": "Rinse and sanitize the keg" if not _keg.is_clean else "Keg is already clean",
				"callback": func():
					_keg.clean()
					print("[YeastKegInteraction] Keg #%d cleaned" % _keg.keg_id)
			})
		YeastKeg.KegState.FULL:
			actions.append({
				"label": "Cell Count",
				"enabled": _keg.stored_batch != null,
				"tooltip": "Perform a cell count to check yeast health",
				"callback": func():
					_do_cell_count()
			})
			actions.append({
				"label": "Discard Yeast",
				"enabled": true,
				"tooltip": "Dump the yeast — keg needs cleaning after",
				"callback": func():
					_discard_yeast()
			})

	return actions

# ─── Action Callbacks ──────────────────────────────────────────────────

func _do_cell_count() -> void:
	if _keg.stored_batch == null:
		return
	# Mark cell count as known
	_keg.stored_batch.cell_count_known = true
	print("[YeastKegInteraction] Cell count on Keg #%d: %.0f B cells, %.0f%% viable" % [
		_keg.keg_id, _keg.stored_batch.cell_count_billions,
		_keg.stored_batch.viability * 100.0])
	_show_cell_count_popup()

func _show_cell_count_popup() -> void:
	var batch = _keg.stored_batch
	if batch == null:
		return

	var layer := CanvasLayer.new()
	layer.name = "YeastCellCountPopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = _keg.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 420)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -200
	panel.offset_top = -210
	panel.offset_right = 200
	panel.offset_bottom = 210
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Yeast Analysis — Keg #%d" % _keg.keg_id
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	# ── Identity ──
	_add_info_row(vbox, "Strain", batch.yeast_name)
	_add_info_row(vbox, "Generation", "Gen %d" % batch.generation)
	_add_info_row(vbox, "Source Brew", "#%d — %s" % [batch.source_brew_id, batch.source_recipe_name])
	var method_text: String = "Vessel (Keg)" if batch.harvest_method == YeastBatch.HarvestMethod.VESSEL else "Cone to Cone"
	_add_info_row(vbox, "Harvest Method", method_text)

	vbox.add_child(HSeparator.new())

	# ── Cell Count & Viability ──
	var count_header := Label.new()
	count_header.text = "Cell Count & Health"
	count_header.add_theme_font_size_override("font_size", 14)
	count_header.add_theme_color_override("font_color", Color(0.85, 0.80, 0.65))
	count_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(count_header)

	if batch.cell_count_known:
		_add_info_row(vbox, "Cell Count", "%.0f billion" % batch.cell_count_billions)
	else:
		_add_info_row(vbox, "Cell Count", "Unknown")

	# Viability with color coding
	var viab_pct: float = batch.viability * 100.0
	var viab_row := HBoxContainer.new()
	vbox.add_child(viab_row)
	var viab_lbl := Label.new()
	viab_lbl.text = "Viability"
	viab_lbl.add_theme_font_size_override("font_size", 13)
	viab_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	viab_lbl.custom_minimum_size = Vector2(110, 0)
	viab_row.add_child(viab_lbl)
	var viab_val := Label.new()
	viab_val.text = "%.1f%%" % viab_pct
	viab_val.add_theme_font_size_override("font_size", 13)
	var viab_color: Color
	if viab_pct >= 95.0:
		viab_color = Color(0.4, 0.9, 0.4)
	elif viab_pct >= 85.0:
		viab_color = Color(0.85, 0.85, 0.3)
	elif viab_pct >= 70.0:
		viab_color = Color(0.95, 0.65, 0.2)
	else:
		viab_color = Color(0.95, 0.35, 0.25)
	viab_val.add_theme_color_override("font_color", viab_color)
	viab_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viab_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	viab_row.add_child(viab_val)

	# Health tier
	var health_text: String = YeastBatch.generation_health_label(batch.generation)
	var health_row := HBoxContainer.new()
	vbox.add_child(health_row)
	var health_lbl := Label.new()
	health_lbl.text = "Health"
	health_lbl.add_theme_font_size_override("font_size", 13)
	health_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	health_lbl.custom_minimum_size = Vector2(110, 0)
	health_row.add_child(health_lbl)
	var health_val := Label.new()
	health_val.text = health_text
	health_val.add_theme_font_size_override("font_size", 13)
	var health_color: Color
	match health_text:
		"Excellent":
			health_color = Color(0.4, 0.9, 0.4)
		"Good":
			health_color = Color(0.85, 0.85, 0.3)
		"Fair":
			health_color = Color(0.95, 0.65, 0.2)
		_:
			health_color = Color(0.95, 0.35, 0.25)
	health_val.add_theme_color_override("font_color", health_color)
	health_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	health_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	health_row.add_child(health_val)

	# ── Off-Flavor Burden ──
	if batch.off_flavor_burden > 0.0:
		vbox.add_child(HSeparator.new())
		var burden_header := Label.new()
		burden_header.text = "Off-Flavor Burden"
		burden_header.add_theme_font_size_override("font_size", 14)
		burden_header.add_theme_color_override("font_color", Color(0.95, 0.65, 0.2))
		burden_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(burden_header)

		if batch.diacetyl_at_harvest >= FermentorTank.OFF_FLAVOR_CLEAN:
			var dia_tier: String = FermentorTank.off_flavor_tier(batch.diacetyl_at_harvest)
			_add_info_row_colored(vbox, "Diacetyl", "%s (%.0f%%)" % [dia_tier, batch.diacetyl_at_harvest * 100.0],
				Color(0.95, 0.65, 0.2))
		if batch.acetaldehyde_at_harvest >= FermentorTank.OFF_FLAVOR_CLEAN:
			var acet_tier: String = FermentorTank.off_flavor_tier(batch.acetaldehyde_at_harvest)
			_add_info_row_colored(vbox, "Acetaldehyde", "%s (%.0f%%)" % [acet_tier, batch.acetaldehyde_at_harvest * 100.0],
				Color(0.95, 0.65, 0.2))

		var warning_lbl := Label.new()
		warning_lbl.text = "Next batch will take longer to clean up"
		warning_lbl.add_theme_font_size_override("font_size", 11)
		warning_lbl.add_theme_color_override("font_color", Color(0.8, 0.55, 0.2))
		warning_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warning_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		vbox.add_child(warning_lbl)

	# ── Freshness ──
	var hrs = batch.hours_since_harvest
	var fresh_limit: float = 48.0 if batch.harvest_method == YeastBatch.HarvestMethod.VESSEL else 24.0
	var hours_left: float = fresh_limit - hrs
	if hours_left > 24.0:
		_add_info_row(vbox, "Fresh for", "%.0f hours" % hours_left)
	elif hours_left > 0.0:
		_add_info_row(vbox, "Fresh for", "%.0f hours — use soon!" % hours_left)
	else:
		_add_info_row(vbox, "Freshness", "Past prime — viability dropping")

	vbox.add_child(HSeparator.new())

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

# ─── Hose Helpers ─────────────────────────────────────────────────────────

func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

func _keg_has_hose_attached() -> bool:
	if _valve == null:
		return false
	return _valve.port_connected

func _attach_hose_from_drag(hose_drag: HoseDrag) -> void:
	if _valve == null or _valve.port_connected:
		print("[YeastKegInteraction] Valve busy or missing on Keg #%d" % _keg.keg_id)
		return
	hose_drag.complete_drag(_valve, _keg)
	print("[YeastKegInteraction] Hose attached to Keg #%d" % _keg.keg_id)

func _detach_hose() -> void:
	if _valve == null:
		return
	_valve.detach_hose()
	print("[YeastKegInteraction] Hose detached from Keg #%d" % _keg.keg_id)

func _discard_yeast() -> void:
	if _keg == null:
		return
	_keg.stored_batch = null
	_keg.state = YeastKeg.KegState.EMPTY
	_keg.is_clean = false
	print("[YeastKegInteraction] Yeast discarded from Keg #%d — needs cleaning" % _keg.keg_id)

func _find_player() -> CharacterBody2D:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	var player = scene.find_child("Player", true, false)
	if player is CharacterBody2D:
		return player as CharacterBody2D
	return null

# ─── UI Helpers ───────────────────────────────────────────────────────────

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

func _add_info_row_colored(parent: VBoxContainer, label_text: String, value_text: String, color: Color) -> void:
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
	val.add_theme_color_override("font_color", color)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	for menu_name in ["YeastKegMenu", "YeastCellCountPopup", "FermentorMenu",
					   "BrightTankMenu", "CipPopup", "BbtCipPopup", "TankReadsPopup",
					   "VesselMenu", "BrewhouseMenu", "LauterFlowPanel", "ComputerMenu",
					   "GlassStorageMenu", "RecipeCreation", "GrainOutMinigame",
					   "HoseValvePicker", "BbtHoseValvePicker", "BadConnectionWarning",
					   "DEFilterMenu", "CentrifugeMenu", "CrossFlowMenu"]:
		var node = scene.find_child(menu_name, true, false)
		if node != null and not node.is_queued_for_deletion():
			return true
	return false
