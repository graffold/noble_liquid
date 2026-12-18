# pellet_press_station.gd
# Area2D over the Pellet Press. COLLECT-ONLY: this is where the player picks up the
# finished T90 pellets. The whole-cone → pellet batch is STARTED at the Mill or the
# De-leaf/Intake (see mill_station.gd / pellet_load_ui.gd). Reads the PelletPressState
# autoload. Shows an in-scene "READY" banner above the press when a batch is done.
extends Area2D

const PANEL_NAME := "PelletPressStationPanel"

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
			vim.register(self, self, "Pellet Press")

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
	var batches := _pellet_batches()
	var any_ready := false
	var any_busy := false
	var pct := 0
	for e in batches:
		if bool(e["ready"]):
			any_ready = true
		else:
			any_busy = true
			pct = int(round(float(e["progress"]) * 100.0))
	if any_ready:
		_banner.text = "✓ PELLETS READY"
		_banner.add_theme_color_override("font_color", Color(0.4, 1.0, 0.45))
		_banner.visible = true
	elif any_busy:
		_banner.text = "pressing… %d%%" % pct
		_banner.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
		_banner.visible = true
	else:
		_banner.visible = false

# Every pellet batch that finishes AT the press: the press's own whole-cone → pellet
# conversions (PelletPressState) PLUS any "pellet" batch chosen at the Intake, which
# dries at the Kiln and is pelletized here (PelletizerState with form == "pellet").
func _pellet_batches() -> Array:
	var out: Array = []
	var press = get_node_or_null("/root/PelletPressState")
	if press and press.is_busy():
		var pb: Dictionary = press.batch
		out.append({
			"state": press, "hop_display": String(pb.get("hop_display", "hops")),
			"in_oz": float(pb.get("cone_oz", 0.0)), "in_word": "oz cones",
			"out_oz": float(pb.get("out_oz", 0.0)),
			"ready": press.is_ready(), "progress": press.progress(), "stage_name": press.stage_name(),
		})
	var pel = get_node_or_null("/root/PelletizerState")
	if pel and pel.is_busy() and String(pel.batch.get("form", "")) == "pellet":
		var eb: Dictionary = pel.batch
		out.append({
			"state": pel, "hop_display": String(eb.get("hop_display", "hops")),
			"in_oz": float(eb.get("wet_oz", 0.0)), "in_word": "oz wet",
			"out_oz": float(eb.get("out_oz", 0.0)),
			"ready": pel.is_ready(), "progress": pel.progress(), "stage_name": pel.stage_name(),
		})
	return out

# ─── Panel ──────────────────────────────────────────────────────────────────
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
	bg.color = Color(0.04, 0.05, 0.04, 0.92)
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
	title.text = "PELLET PRESS"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "collect your finished T90 pellets here"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)
	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	var batches := _pellet_batches()
	if batches.is_empty():
		var idle := Label.new()
		idle.text = "Nothing to collect.\nStart a batch at the MILL or the De-leaf/Intake,\nthen come back here for the pellets."
		idle.add_theme_color_override("font_color", Color(0.8, 0.85, 0.65))
		idle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(idle)
	else:
		for i in batches.size():
			if i > 0:
				vbox.add_child(HSeparator.new())
			_render_source(vbox, batches[i], close)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

func _render_source(vbox: VBoxContainer, e: Dictionary, close: Callable) -> void:
	var head := Label.new()
	head.text = "%s → Pellet (T90)" % String(e["hop_display"])
	head.add_theme_font_size_override("font_size", 18)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(head)

	var amt := Label.new()
	amt.text = "%d %s  →  ≈ %d oz pellets" % [int(round(float(e["in_oz"]))), String(e["in_word"]), int(round(float(e["out_oz"])))]
	amt.add_theme_color_override("font_color", Color(0.75, 0.75, 0.66))
	amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(amt)

	var status := Label.new()
	if bool(e["ready"]):
		status.text = "✓ Ready — collect your pellets."
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	else:
		status.text = "%s… %d%% · ready tomorrow morning" % [String(e["stage_name"]), int(round(float(e["progress"]) * 100.0))]
		status.add_theme_color_override("font_color", Color(0.85, 0.9, 0.4))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	if bool(e["ready"]):
		var st = e["state"]
		var collect := Button.new()
		collect.text = "Collect Pellets"
		collect.custom_minimum_size = Vector2(0, 42)
		collect.pressed.connect(func():
			_toast(st.collect())
			_update_banner()
			close.call()
		)
		vbox.add_child(collect)

func _toast(msg: String) -> void:
	if msg == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)
