# kiln_station.gd
# Area2D over the Kiln. This is where a whole-cone batch (loaded at the Intake)
# DRIES and where the player COLLECTS the finished dried cones. Reads the shared
# PelletizerState. Shows an in-scene "READY" banner above the Kiln when the hops
# are done.
extends Area2D

const PANEL_NAME := "KilnStationPanel"

var _banner: Label

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_make_banner()
	var ps = get_node_or_null("/root/PelletizerState")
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
			vim.register(self, self, "Kiln")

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

# ─── In-scene ready banner ──────────────────────────────────────────────────
func _make_banner() -> void:
	_banner = Label.new()
	_banner.name = "ReadyBanner"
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
	var ps = get_node_or_null("/root/PelletizerState")
	var is_cone: bool = ps != null and String(ps.batch.get("form", "whole_cone")) == "whole_cone"
	if ps and ps.is_ready() and is_cone:
		_banner.text = "✓ WHOLE CONES READY"
		_banner.add_theme_color_override("font_color", Color(0.4, 1.0, 0.45))
		_banner.visible = true
	elif ps and ps.is_busy() and not ps.is_ready():
		# Pellet batches also dry here first, but they're collected at the Press.
		_banner.text = "drying… %d%%" % int(round(ps.progress() * 100.0))
		_banner.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
		_banner.visible = true
	else:
		_banner.visible = false

# ─── Panel ──────────────────────────────────────────────────────────────────
func _panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

func _open_panel() -> void:
	if _panel_open():
		return
	var ps = get_node_or_null("/root/PelletizerState")
	if ps == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var overlay := CanvasLayer.new()
	overlay.name = PANEL_NAME
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(460, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "KILN"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "finishes your intake batch — whole cones or pellets"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.9, 0.6, 0.4))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)
	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	if not ps.is_busy():
		var idle := Label.new()
		idle.text = "The Kiln is idle.\nLoad wet cones at the Intake to dry them here."
		idle.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
		idle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(idle)
	else:
		var b: Dictionary = ps.batch
		var form: String = String(b.get("form", "whole_cone"))
		var product: String = "Pellet (T90)" if form == "pellet" else "Whole Cone"
		var out_word: String = "pellets" if form == "pellet" else "dried cones"

		var head := Label.new()
		head.text = "%s → %s" % [b.get("hop_display", "?"), product]
		head.add_theme_font_size_override("font_size", 18)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(head)

		var amt := Label.new()
		amt.text = "%d oz wet  →  ≈ %d oz %s" % [int(round(float(b.get("wet_oz", 0.0)))), int(round(float(b.get("out_oz", 0.0)))), out_word]
		amt.add_theme_color_override("font_color", Color(0.75, 0.75, 0.66))
		amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(amt)

		var is_cone: bool = form == "whole_cone"
		var status := Label.new()
		if ps.is_ready():
			if is_cone:
				status.text = "✓ Ready — collect your whole cones."
				status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
			else:
				# Dried, but this batch is bound for pellets — finish at the Press.
				status.text = "✓ Dried — this batch is being pelletized.\nCollect the pellets at the PELLET PRESS."
				status.add_theme_color_override("font_color", Color(0.7, 0.9, 0.6))
		else:
			status.text = "Running… %d%% · ready tomorrow morning" % int(round(ps.progress() * 100.0))
			status.add_theme_color_override("font_color", Color(0.9, 0.85, 0.4))
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(status)

		# The Kiln only hands out WHOLE CONES. Pellet batches are collected at the Press.
		if ps.is_ready() and is_cone:
			vbox.add_child(HSeparator.new())
			var collect := Button.new()
			collect.text = "Collect Whole Cones"
			collect.custom_minimum_size = Vector2(0, 42)
			collect.pressed.connect(func():
				_toast(ps.collect())
				_update_banner()
				close.call()
			)
			vbox.add_child(collect)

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
