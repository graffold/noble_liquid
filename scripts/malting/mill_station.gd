# mill_station.gd
# Area2D over the Mill. This is where you START turning dried WHOLE CONES into T90
# pellets (whole cone → pellet, one-way). The finished pellets are collected next door
# at the PELLET PRESS. The same load action is also available at the De-leaf/Intake.
# Reads the shared PelletPressState autoload.
extends Area2D

const PANEL_NAME := "MillStationPanel"

var _banner: Label

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_make_banner()
	var ps = get_node_or_null("/root/PelletPressState")
	if ps and ps.has_signal("batch_changed"):
		ps.batch_changed.connect(_update_banner)
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_update_banner)
	add_child(t)
	_update_banner()

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Mill")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_panel()

func interact_from_manager() -> void:
	_open_panel()

# ─── In-scene banner (shows milling progress) ────────────────────────────────
func _make_banner() -> void:
	_banner = Label.new()
	_banner.name = "MillBanner"
	_banner.offset_left = -95.0
	_banner.offset_top = -118.0
	_banner.offset_right = 95.0
	_banner.offset_bottom = -96.0
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 13)
	_banner.visible = false
	var host := get_parent()
	if host:
		host.add_child(_banner)

func _update_banner() -> void:
	if _banner == null or not is_instance_valid(_banner):
		return
	var ps = get_node_or_null("/root/PelletPressState")
	if ps and ps.is_busy() and not ps.is_ready():
		_banner.text = "milling… %d%%" % int(round(ps.progress() * 100.0))
		_banner.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
		_banner.visible = true
	else:
		_banner.visible = false   # "ready" cue lives at the Pellet Press

# ─── Panel ────────────────────────────────────────────────────────────────────
func _panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

func _open_panel() -> void:
	if _panel_open():
		return
	var ps = get_node_or_null("/root/PelletPressState")
	if ps == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var overlay := CanvasLayer.new()
	overlay.name = PANEL_NAME
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.05, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(480, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "MILL"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "mills whole cones into T90 pellets — collect at the Pellet Press"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)
	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	if ps.is_busy():
		var b: Dictionary = ps.batch
		var head := Label.new()
		head.text = "%s → Pellet (T90)" % [b.get("hop_display", "?")]
		head.add_theme_font_size_override("font_size", 18)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(head)
		var status := Label.new()
		if ps.is_ready():
			status.text = "✓ Done — collect your pellets at the Pellet Press."
			status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		else:
			status.text = "%s… %d%% · ready tomorrow morning\nCollect at the Pellet Press." % [ps.stage_name(), int(round(ps.progress() * 100.0))]
			status.add_theme_color_override("font_color", Color(0.85, 0.9, 0.4))
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(status)
	else:
		PelletLoadUI.build(vbox, ps, close, _toast)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

func _toast(msg: String) -> void:
	if msg == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)
