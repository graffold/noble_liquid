# dishwasher_interaction.gd — Interactable bar dishwasher / glass sink.
# Players click this (or press E when nearby) to open the wash popup. Dirty
# glasses are listed; "Wash All" returns them to the bar staging racks (serve-
# ready), overflowing to the cabinet only when the racks are full.
# Mirrors the brewery Parts Sink, but works on glassware via FloorInventory.
extends Area2D
class_name DishwasherInteraction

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
			vim.register(self, self, "Dishwasher")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_popup()

# E-key handled by VesselInteractionManager
func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:   # Use / Move / Close — the glass sink can be moved + rotated (user 11-09)
		fm.open_menu(self, "Glass Sink", Callable(self, "_open_popup"))
	else:
		_open_popup()

# ─── Wash popup ──────────────────────────────────────────────────────────────

func _open_popup() -> void:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null:
		return
	# Carrying used glasses? Tip them in first (leftover beer goes down the drain).
	# They wait here as dirty glasses — wash now, or walk away and come back later.
	var dropped := ""
	if fi.has_method("sink_carried_glasses") and not fi.carried_glasses.is_empty():
		var r: Dictionary = fi.sink_carried_glasses()
		var n := int(r.get("glasses", 0))
		var oz := float(r.get("beer_oz", 0.0))
		dropped = "Put %d glass%s in the sink" % [n, "" if n == 1 else "es"]
		if oz >= 0.5:
			dropped += " — dumped %.0f oz of unfinished beer" % oz

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var layer := CanvasLayer.new()
	layer.name = "DishwasherPopup"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.85)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 340)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -220
	panel.offset_top = -170
	panel.offset_right = 220
	panel.offset_bottom = 170
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Glass Sink"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.80, 0.88, 0.95))
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Wash dirty glasses — they go back onto the bar racks, ready to serve.\nNot now? Close — they'll wait in the sink."
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.62, 0.66))
	vbox.add_child(subtitle)
	if dropped != "":
		var dl := Label.new()
		dl.text = dropped
		dl.add_theme_font_size_override("font_size", 13)
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dl.add_theme_color_override("font_color", Color(0.95, 0.80, 0.45))
		vbox.add_child(dl)
	var left_out: int = fi.loose_glasses.size() if "loose_glasses" in fi else 0
	if left_out > 0:
		var lo := Label.new()
		lo.text = "%d used glass%s still out on the bar / tables" % [left_out, "" if left_out == 1 else "es"]
		lo.add_theme_font_size_override("font_size", 12)
		lo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lo.add_theme_color_override("font_color", Color(0.75, 0.6, 0.5))
		vbox.add_child(lo)

	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 170)
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(list_vbox)

	var dirty: Array = fi.dirty_glass_list()
	if dirty.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No dirty glasses — all clean!"
		empty_label.add_theme_font_size_override("font_size", 14)
		empty_label.add_theme_color_override("font_color", Color(0.45, 0.65, 0.40))
		empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list_vbox.add_child(empty_label)
	else:
		for entry in dirty:
			var row := Label.new()
			row.text = "  %s  x%d" % [str(entry.get("display_name", "Glass")), int(entry.get("count", 0))]
			row.add_theme_font_size_override("font_size", 14)
			row.add_theme_color_override("font_color", Color(0.70, 0.78, 0.90))
			list_vbox.add_child(row)

	vbox.add_child(HSeparator.new())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var total_dirty: int = fi.total_dirty_glasses()

	var wash_btn := Button.new()
	wash_btn.text = "Wash All (%d)" % total_dirty
	wash_btn.custom_minimum_size = Vector2(150, 38)
	wash_btn.disabled = total_dirty == 0
	wash_btn.pressed.connect(func():
		var cleaned = fi.clean_all_glasses()
		_close_popup(layer)
		if cleaned > 0:
			_show_toast(cleaned)
		_open_popup()
	)
	btn_row.add_child(wash_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(90, 38)
	close_btn.pressed.connect(func(): _close_popup(layer))
	btn_row.add_child(close_btn)

	dim.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_popup(layer))

	get_tree().current_scene.add_child(layer)

func _close_popup(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	if is_instance_valid(layer):
		layer.queue_free()

func _show_toast(count: int) -> void:
	var toast := Label.new()
	toast.text = "Washed %d glass%s!" % [count, "es" if count != 1 else ""]
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(0.45, 0.80, 0.90))
	toast.position = Vector2(80, 80)
	get_tree().current_scene.add_child(toast)
	var tw = get_tree().create_tween()
	tw.tween_property(toast, "modulate:a", 0.0, 0.5).set_delay(1.5)
	tw.tween_callback(func():
		if is_instance_valid(toast):
			toast.queue_free())
