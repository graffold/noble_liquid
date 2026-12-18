# co2_tank_interaction.gd
# Makes a Co2Tank clickable + E-key interactable. Shows the fill level (above
# the tank, always) and opens a menu to order a delivery, see a delivery
# already on the way, move the tank, or rename it.
extends Node
class_name Co2TankInteraction

var _tank = null
var _area: Area2D = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tank = get_parent()
	if _tank == null or not _tank.has_method("get_fill_frac"):
		push_warning("[Co2TankInteraction] Parent is not a Co2Tank — has_method check failed")
		_tank = null
		return
	_create_proximity_area()
	print("[Co2TankInteraction] Ready on %s" % _tank.get_display_name())

# ─── Live label + fill bar (updates periodically) ────────────────────────

var _label_update_timer: float = 0.0
const LABEL_UPDATE_INTERVAL: float = 0.5

func _process(delta: float) -> void:
	if _tank == null:
		return
	_label_update_timer += delta
	if _label_update_timer < LABEL_UPDATE_INTERVAL:
		return
	_label_update_timer = 0.0
	_update_tank_label()
	_update_fill_bar()

func _update_tank_label() -> void:
	var lbl = _tank.get_node_or_null("Label") as Label
	if lbl == null:
		return
	var supply = get_node_or_null("/root/Co2Supply")
	var pct: int = int(round(_tank.get_fill_frac() * 100.0))
	var status: String = "%d%% full" % pct
	if supply != null and not supply.get_pending_order().is_empty():
		status = "%d%% — delivery inbound" % pct
	lbl.text = "%s\n%s" % [_tank.get_display_name(), status]

## Visual fill bar inside the tank — pale CO2-cylinder blue, fills bottom-up.
func _update_fill_bar() -> void:
	var visual = _tank.get_node_or_null("Visual") as ColorRect
	if visual == null:
		return
	var bar = _tank.get_node_or_null("FillBar") as ColorRect
	if bar == null:
		bar = ColorRect.new()
		bar.name = "FillBar"
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tank.add_child(bar)
	bar.color = Color(0.55, 0.78, 0.85, 0.8)
	var vis_h: float = visual.size.y
	var vis_w: float = visual.size.x
	var fill_h: float = vis_h * _tank.get_fill_frac()
	bar.position = Vector2(visual.position.x + 2, visual.position.y + vis_h - fill_h)
	bar.size = Vector2(vis_w - 4, fill_h)

# ─── Proximity + click ────────────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "Co2TankInteractArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(90, 140)
	col.shape = shape
	_area.add_child(col)
	_tank.add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, _tank, _tank.get_display_name())
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)

func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		_open_tank_menu()

## Called by VesselInteractionManager when this vessel wins the E-key contest.
func interact_from_manager() -> void:
	if _any_menu_open():
		return
	_open_tank_menu()

func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	return scene.find_child("Co2TankMenu", true, false) != null

# ─── Tank menu ─────────────────────────────────────────────────────────────

func _open_tank_menu() -> void:
	if _any_menu_open():
		return
	var supply = get_node_or_null("/root/Co2Supply")
	if supply == null:
		return

	var layer := CanvasLayer.new()
	layer.name = "Co2TankMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -190; panel.offset_right = 190
	panel.offset_top = -230; panel.offset_bottom = 230
	layer.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	panel.add_child(outer)

	var title := Label.new()
	title.text = _tank.get_display_name()
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)

	var fill_lbl := Label.new()
	fill_lbl.text = "%.0f / %.0f lb  (%d%%)" % [
		supply.co2_lbs, supply.CAPACITY_LBS, int(round(_tank.get_fill_frac() * 100.0))]
	fill_lbl.add_theme_font_size_override("font_size", 14)
	fill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(fill_lbl)

	var fill_bar := ProgressBar.new()
	fill_bar.min_value = 0.0
	fill_bar.max_value = 100.0
	fill_bar.value = _tank.get_fill_frac() * 100.0
	fill_bar.show_percentage = false
	fill_bar.custom_minimum_size = Vector2(0, 16)
	outer.add_child(fill_bar)

	outer.add_child(HSeparator.new())

	var pending: Dictionary = supply.get_pending_order()
	if not pending.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		var days_left: int = maxi(int(pending.get("arrival_day", 0)) - today, 0)
		var pend_lbl := Label.new()
		pend_lbl.text = "Delivery on the way: %.0f lb, arriving in %d day(s)." % [
			pending.get("lbs", 0.0), days_left]
		pend_lbl.add_theme_font_size_override("font_size", 12)
		pend_lbl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
		pend_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pend_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		outer.add_child(pend_lbl)
	else:
		var order_hdr := Label.new()
		order_hdr.text = "Order CO2 — tops the tank all the way off"
		order_hdr.add_theme_font_size_override("font_size", 12)
		order_hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
		order_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		outer.add_child(order_hdr)

		var quotes: Array = supply.get_order_quotes()
		var em = get_node_or_null("/root/EconomyManager")
		for quote in quotes:
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(0, 38)
			if float(quote["lbs"]) <= 0.5:
				btn.text = "Tank is already full"
				btn.disabled = true
			else:
				btn.text = "%s — %.0f lb for $%.0f" % [quote["label"], quote["lbs"], quote["cost"]]
				var can_afford: bool = em == null or em.can_afford(quote["cost"])
				btn.disabled = not can_afford
				btn.tooltip_text = "" if can_afford else "Not enough money"
				var key: String = quote["key"]
				var layer_ref := layer
				btn.pressed.connect(func():
					var err: String = supply.place_order(key)
					_close_menu(layer_ref)
					_show_toast("CO2 order placed." if err == "" else err)
				)
			outer.add_child(btn)

	outer.add_child(HSeparator.new())

	var move_btn := Button.new()
	move_btn.text = "Move Tank"
	move_btn.custom_minimum_size = Vector2(0, 34)
	move_btn.pressed.connect(func():
		_close_menu(layer)
		var vmm = get_node_or_null("/root/VesselMoveManager")
		if vmm and vmm.has_method("start_move"):
			vmm.start_move(_tank)
			if not vmm.vessel_moved.is_connected(_on_vessel_moved):
				vmm.vessel_moved.connect(_on_vessel_moved, CONNECT_ONE_SHOT)
	)
	outer.add_child(move_btn)

	var rename_btn := Button.new()
	rename_btn.text = "Rename"
	rename_btn.custom_minimum_size = Vector2(0, 34)
	rename_btn.pressed.connect(func():
		_close_menu(layer)
		_open_rename_popup()
	)
	outer.add_child(rename_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	outer.add_child(close_btn)

	get_tree().current_scene.add_child(layer)

func _on_vessel_moved(moved: Node2D) -> void:
	if is_instance_valid(_tank) and moved == _tank:
		var supply = get_node_or_null("/root/Co2Supply")
		if supply:
			supply.tank_position = _tank.global_position

func _close_menu(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()

func _show_toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.0)
	else:
		print("[Co2TankInteraction] %s" % msg)

func _open_rename_popup() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Co2TankRenamePopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 160)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -170; panel.offset_right = 170
	panel.offset_top = -80; panel.offset_bottom = 80
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Rename CO2 Tank"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var line_edit := LineEdit.new()
	line_edit.placeholder_text = "CO2 Tank"
	line_edit.text = _tank.custom_name
	line_edit.max_length = 24
	line_edit.custom_minimum_size = Vector2(0, 36)
	vbox.add_child(line_edit)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm"
	confirm_btn.custom_minimum_size = Vector2(100, 34)
	confirm_btn.pressed.connect(func():
		_tank.custom_name = line_edit.text.strip_edges()
		_close_menu(layer)
	)
	btn_row.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 34)
	cancel_btn.pressed.connect(func(): _close_menu(layer))
	btn_row.add_child(cancel_btn)

	get_tree().current_scene.add_child(layer)
	line_edit.grab_focus()
