# parts_sink_interaction.gd — Interactable Parts Sink on the brewery wall
# Players click this (or press E when nearby) to open the cleaning popup.
# Dirty parts are listed, and "Clean All" moves them back to ready-to-use
# inventory instantly.
extends Area2D
class_name PartsSinkInteraction

var _player_inside: bool = false

func _ready() -> void:
	input_pickable = true
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Parts Sink")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_sink_popup()

# E-key handled by VesselInteractionManager

func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Parts Sink", Callable(self, "_open_sink_popup"))
	else:
		_open_sink_popup()

# ─── Sink Popup ──────────────────────────────────────────────────────

func _open_sink_popup() -> void:
	var pi = get_node_or_null("/root/PartsInventory")
	if pi == null:
		return

	# Push menu stack to pause game
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var layer := CanvasLayer.new()
	layer.name = "PartsSinkPopup"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	# Dim background
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 1.0)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	# Centered panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420, 320)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -210
	panel.offset_top = -160
	panel.offset_right = 210
	panel.offset_bottom = 160
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Parts Sink"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.85, 0.80, 0.65))
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Clean dirty parts to return them to inventory"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	vbox.add_child(subtitle)

	vbox.add_child(HSeparator.new())

	# Scrollable dirty parts list
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 160)
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.name = "DirtyList"
	list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(list_vbox)

	var dirty_parts = pi.get_dirty_parts()

	if dirty_parts.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No dirty parts — everything is clean!"
		empty_label.add_theme_font_size_override("font_size", 14)
		empty_label.add_theme_color_override("font_color", Color(0.45, 0.65, 0.40))
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list_vbox.add_child(empty_label)
	else:
		for entry in dirty_parts:
			var part = entry["part"]
			var count: int = entry["count"]
			var row := Label.new()
			row.text = "  %s  x%d" % [part.display_name, count]
			row.add_theme_font_size_override("font_size", 14)
			row.add_theme_color_override("font_color", Color(0.85, 0.60, 0.35))
			list_vbox.add_child(row)

	vbox.add_child(HSeparator.new())

	# Buttons row
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var total_dirty: int = pi.get_total_dirty()

	var clean_btn := Button.new()
	clean_btn.text = "Clean All (%d)" % total_dirty
	clean_btn.custom_minimum_size = Vector2(140, 38)
	clean_btn.disabled = total_dirty == 0
	clean_btn.pressed.connect(func():
		var cleaned = pi.clean_all_dirty()
		# Refresh the popup by closing and reopening
		_close_popup(layer)
		if cleaned > 0:
			# Show quick toast
			_show_clean_toast(cleaned)
		# Reopen to show updated state
		_open_sink_popup()
	)
	btn_row.add_child(clean_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(90, 38)
	close_btn.pressed.connect(func(): _close_popup(layer))
	btn_row.add_child(close_btn)

	# Escape to close
	layer.set_meta("_popup_layer", true)
	dim.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_popup(layer)
	)

	get_tree().current_scene.add_child(layer)

func _close_popup(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	if is_instance_valid(layer):
		layer.queue_free()

func _show_clean_toast(count: int) -> void:
	var toast := Label.new()
	toast.text = "Cleaned %d part%s!" % [count, "s" if count != 1 else ""]
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(0.45, 0.80, 0.40))
	toast.position = Vector2(80, 80)
	get_tree().current_scene.add_child(toast)
	# Auto-remove after 2 seconds
	var tw = get_tree().create_tween()
	tw.tween_property(toast, "modulate:a", 0.0, 0.5).set_delay(1.5)
	tw.tween_callback(func():
		if is_instance_valid(toast):
			toast.queue_free()
	)
