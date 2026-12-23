# pelletizer_scene.gd — root of pelletizer.tscn.
#
# Shows a top-of-screen STAGE banner for the current hop batch, like the malt house,
# so the player can always see what stage the hops are in. Reads whichever hop line
# is running:
#   • PelletizerState (Intake → Kiln): Separating → Drying → Bagging/… → Ready
#     (the step list is form-aware — a pellet batch also shows Milling/Pelletizing).
#   • PelletPressState (Mill → Press): Milling → Pelletizing → Ready.
extends Node2D

var _banner: CanvasLayer
var _banner_title: Label
var _steps_box: HBoxContainer
var _step_labels: Array = []
var _cur_names: Array = []

# Floating world buttons (like the malt house / brewery push-out button): a green
# "collect" button pops over the Kiln when whole cones are ready, and over the Pellet
# Press when pellets are ready.
var _kiln_node: Node2D
var _press_node: Node2D
var _cone_btn: Button
var _pellet_btn: Button

func _ready() -> void:
	_kiln_node = get_node_or_null("World/Kiln")
	_press_node = get_node_or_null("World/Press")
	# green terrazzo, with a hop mosaic in the open floor by the door
	RoomFloor.lay(get_node_or_null("World"), "pel_terrazzo", "hop_medallion", Vector2(640, 835))
	_build_banner()
	_refresh()

func _process(_delta: float) -> void:
	_refresh()

func _build_banner() -> void:
	_banner = CanvasLayer.new()
	_banner.layer = 50
	add_child(_banner)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.offset_top = 14.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	panel.add_child(vb)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 15)
	vb.add_child(_banner_title)

	_steps_box = HBoxContainer.new()
	_steps_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_steps_box.add_theme_constant_override("separation", 6)
	vb.add_child(_steps_box)

	_banner.visible = false

func _rebuild_steps(names: Array) -> void:
	for c in _steps_box.get_children():
		_steps_box.remove_child(c)
		c.queue_free()
	_step_labels.clear()
	for i in names.size():
		if i > 0:
			var arrow := Label.new()
			arrow.text = "→"
			arrow.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
			_steps_box.add_child(arrow)
		var l := Label.new()
		l.text = "%d · %s" % [i + 1, String(names[i])]
		l.add_theme_font_size_override("font_size", 14)
		_steps_box.add_child(l)
		_step_labels.append(l)

func _refresh() -> void:
	_update_ready_buttons()
	var info := _active_info()
	if not bool(info.get("busy", false)):
		_banner.visible = false
		return
	_banner.visible = true

	var names: Array = info["names"]
	if names != _cur_names:
		_rebuild_steps(names)
		_cur_names = names

	var idx: int = int(info["idx"])
	if bool(info["ready"]):
		_banner_title.text = "✓ %s — ready to collect" % String(info["label"])
		_banner_title.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		for l in _step_labels:
			l.add_theme_color_override("font_color", Color(0.5, 0.9, 0.5))
	else:
		_banner_title.text = "%s — ready tomorrow morning" % String(info["label"])
		_banner_title.add_theme_color_override("font_color", Color(0.95, 0.88, 0.6))
		for i in _step_labels.size():
			var active := (i == idx)
			_step_labels[i].add_theme_color_override("font_color",
				Color(1.0, 0.95, 0.4) if active else Color(0.55, 0.52, 0.45))

func _active_info() -> Dictionary:
	var pel = get_node_or_null("/root/PelletizerState")
	if pel and pel.is_busy():
		var form: String = String(pel.batch.get("form", "whole_cone"))
		var names: Array = PelletizerState.STAGES_PELLET if form == "pellet" else PelletizerState.STAGES_CONE
		var fl: String = "Pellet" if form == "pellet" else "Whole Cone"
		return {
			"busy": true, "names": names, "idx": pel.stage(), "ready": pel.is_ready(),
			"label": "%s %s" % [String(pel.batch.get("hop_display", "hops")), fl],
		}
	var press = get_node_or_null("/root/PelletPressState")
	if press and press.is_busy():
		return {
			"busy": true, "names": PelletPressState.STAGES, "idx": press.stage(), "ready": press.is_ready(),
			"label": "%s Pellet" % String(press.batch.get("hop_display", "hops")),
		}
	return {"busy": false}

# ─── Floating "collect" buttons over the finished station ─────────────────────
func _update_ready_buttons() -> void:
	var pel = get_node_or_null("/root/PelletizerState")
	var press = get_node_or_null("/root/PelletPressState")
	# Whole cones finish at the Kiln.
	var cone_ready: bool = pel != null and pel.is_ready() and String(pel.batch.get("form", "whole_cone")) == "whole_cone"
	# Pellets finish at the Press — the press's own conversions OR an intake pellet batch.
	var pellet_ready: bool = (press != null and press.is_ready()) \
		or (pel != null and pel.is_ready() and String(pel.batch.get("form", "")) == "pellet")

	if cone_ready:
		_cone_btn = _ensure_btn(_cone_btn, _kiln_node, "✓ Collect Whole Cones", _on_kiln_pressed)
	else:
		_cone_btn = _free_btn(_cone_btn)

	if pellet_ready:
		_pellet_btn = _ensure_btn(_pellet_btn, _press_node, "✓ Collect Pellets", _on_press_pressed)
	else:
		_pellet_btn = _free_btn(_pellet_btn)

func _ensure_btn(btn: Button, node: Node2D, text: String, cb: Callable) -> Button:
	if node == null:
		return btn
	if btn != null and is_instance_valid(btn):
		btn.global_position = node.global_position + Vector2(-95, -132)
		return btn
	var b := _make_ready_btn(text, cb)
	get_tree().current_scene.add_child(b)
	b.global_position = node.global_position + Vector2(-95, -132)
	return b

func _free_btn(btn: Button) -> Button:
	if btn != null and is_instance_valid(btn):
		btn.queue_free()
	return null

func _make_ready_btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(190, 44)
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Color(0.95, 0.95, 0.85))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.28, 0.12, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.45, 0.85, 0.35, 0.9)
	b.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.2, 0.38, 0.16, 0.97)
	sbh.border_color = Color(0.55, 0.95, 0.4, 1.0)
	b.add_theme_stylebox_override("hover", sbh)
	b.z_index = 20
	b.pressed.connect(cb)
	return b

func _on_kiln_pressed() -> void:
	var st = _kiln_node.get_node_or_null("KilnStation") if _kiln_node else null
	if st and st.has_method("interact_from_manager"):
		st.interact_from_manager()

func _on_press_pressed() -> void:
	var st = _press_node.get_node_or_null("PressStation") if _press_node else null
	if st and st.has_method("interact_from_manager"):
		st.interact_from_manager()
