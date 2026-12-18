# flaking_line.gd
# Area2D over the gelatinization / flaking station (SW corner of the malt house).
# Pressing E — or clicking it — opens the Flaking Line panel: load raw wheat / oats /
# corn to flake, or check + collect a running batch. All logic lives in FlakingState.
#
# Deliberately a SMALLER, separate station from the malting line so the player can
# tell flaking (gelatinize + roll) apart from malting (steep + germinate).
extends Area2D

const PANEL_NAME := "FlakingLinePanel"

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Flaking Line")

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

func _panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

# ─── Panel ────────────────────────────────────────────────────────────────────
func _open_panel() -> void:
	if _panel_open():
		return
	var fs = get_node_or_null("/root/FlakingState")
	if fs == null:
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
	panel.custom_minimum_size = Vector2(540, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(500, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "FLAKING LINE"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "de-hull · gelatinize (steam) · flake (roll) · dry"
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.75, 0.7))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	if fs.is_busy():
		_build_status(vbox, fs, close)
	else:
		_build_setup(vbox, fs, close)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

# ─── Running-batch view ───────────────────────────────────────────────────────
func _build_status(vbox: VBoxContainer, fs, close: Callable) -> void:
	var b: Dictionary = fs.batch
	var ready: bool = fs.is_ready()

	var head := Label.new()
	head.text = "Currently flaking:" if not ready else "Ready to collect:"
	head.add_theme_font_size_override("font_size", 15)
	head.add_theme_color_override("font_color", Color(0.75, 0.82, 0.7))
	vbox.add_child(head)

	var line := Label.new()
	line.text = "%s  →  %s" % [b.get("source_name", "?"), b.get("flake_display", "?")]
	line.add_theme_font_size_override("font_size", 18)
	vbox.add_child(line)

	var amt := Label.new()
	amt.text = "%d lbs raw  →  ≈ %d lbs flakes" % [
		int(round(float(b.get("raw_lbs", 0.0)))),
		int(round(float(b.get("out_lbs", 0.0)))),
	]
	amt.add_theme_font_size_override("font_size", 14)
	amt.add_theme_color_override("font_color", Color(0.72, 0.75, 0.66))
	vbox.add_child(amt)

	var status := Label.new()
	if ready:
		status.text = "✓ Ready — collect your flaked grain."
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	else:
		status.text = "%s…  %d%% done · ready tomorrow morning" % [
			fs.stage_name(), int(round(fs.progress() * 100.0))]
		status.add_theme_color_override("font_color", Color(0.7, 0.85, 0.45))
	status.add_theme_font_size_override("font_size", 14)
	vbox.add_child(status)

	vbox.add_child(_stage_bar(fs))
	vbox.add_child(HSeparator.new())

	if ready:
		var flake_var := String(b.get("flake_var", ""))
		var pkg_box := VBoxContainer.new()
		pkg_box.add_theme_constant_override("separation", 6)
		pkg_box.visible = false

		var cta := Button.new()
		cta.text = "✓  Flaking Done — Ready to Package"
		cta.custom_minimum_size = Vector2(0, 48)
		cta.add_theme_font_size_override("font_size", 16)
		cta.add_theme_color_override("font_color", Color(0.7, 1.0, 0.7))
		cta.pressed.connect(func():
			cta.visible = false
			pkg_box.visible = true
		)
		vbox.add_child(cta)
		vbox.add_child(pkg_box)

		var prompt := Label.new()
		prompt.text = "Bag it, or pump it into a silo:"
		prompt.add_theme_font_size_override("font_size", 13)
		prompt.add_theme_color_override("font_color", Color(0.65, 0.7, 0.55))
		pkg_box.add_child(prompt)

		var bag_btn := Button.new()
		bag_btn.text = "Bag it all  (→ 50 lb bags)"
		bag_btn.custom_minimum_size = Vector2(0, 40)
		bag_btn.pressed.connect(func():
			_toast(fs.collect_to_bags())
			close.call()
		)
		pkg_box.add_child(bag_btn)

		var sm = get_node_or_null("/root/SiloManager")
		if sm:
			for silo in sm.silos_accepting(flake_var):
				var sid: int = int(silo["id"])
				var gv := String(silo["grain_var"])
				var holding := "empty" if gv == "" else SiloManager.grain_display(gv)
				var room := int(round(sm.room_in(sid)))
				var btn := Button.new()
				btn.text = "Fill %s  (%s · room %d lbs)" % [sm.display_name_for(sid), holding, room]
				btn.custom_minimum_size = Vector2(0, 38)
				btn.pressed.connect(func():
					_toast(fs.collect_to_silo(sid))
					close.call()
				)
				pkg_box.add_child(btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

## Four-segment progress bar: De-hull · Gelatinize · Flake · Dry.
func _stage_bar(fs) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)

	var p: float = fs.progress()
	var st: int = fs.stage()
	var ready := (st >= FlakingState.STAGE_READY)
	var names := ["De-hull", "Gelatinize", "Flake", "Dry"]

	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 4)
	wrap.add_child(bars)
	var labels := HBoxContainer.new()
	labels.add_theme_constant_override("separation", 4)
	wrap.add_child(labels)

	for i in 4:
		var frac := 0.0
		if ready or i < st:
			frac = 1.0
		elif i == st:
			frac = clampf(p * 4.0 - float(i), 0.0, 1.0)

		var pb := ProgressBar.new()
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.custom_minimum_size = Vector2(0, 16)
		pb.min_value = 0.0
		pb.max_value = 1.0
		pb.show_percentage = false
		pb.value = frac
		bars.add_child(pb)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = names[i]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 10)
		var col := Color(0.5, 0.48, 0.42)
		if ready or i < st:
			col = Color(0.5, 0.85, 0.5)
		elif i == st:
			col = Color(1.0, 0.9, 0.4)
		lbl.add_theme_color_override("font_color", col)
		labels.add_child(lbl)

	return wrap

# ─── Load-a-batch view ────────────────────────────────────────────────────────
func _build_setup(vbox: VBoxContainer, fs, close: Callable) -> void:
	var sources: Array = fs.available_sources()
	if sources.is_empty():
		var none := Label.new()
		none.text = "No flakeable grain in storage.\nHarvest wheat, oats or corn at the farm first."
		none.add_theme_color_override("font_color", Color(0.85, 0.6, 0.45))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(none)
		var cb := Button.new()
		cb.text = "Close"
		cb.custom_minimum_size = Vector2(0, 36)
		cb.pressed.connect(func(): close.call())
		vbox.add_child(cb)
		return

	var st := { "source_key": sources[0]["key"], "star": int(sources[0]["star"]), "amount": 0.0 }

	vbox.add_child(_section_label("Grain to flake"))
	var source_opt := OptionButton.new()
	for i in sources.size():
		var s: Dictionary = sources[i]
		source_opt.add_item("%s  (%d lbs raw)" % [s["display"], int(s["lbs"])], i)
	vbox.add_child(source_opt)

	var makes_lbl := Label.new()
	makes_lbl.add_theme_font_size_override("font_size", 12)
	makes_lbl.add_theme_color_override("font_color", Color(0.7, 0.8, 0.65))
	vbox.add_child(makes_lbl)

	vbox.add_child(_section_label("Batch size (lbs)"))
	var amount := SpinBox.new()
	amount.step = 50.0
	amount.min_value = FlakingState.MIN_BATCH_LBS
	vbox.add_child(amount)

	var cap_lbl := Label.new()
	cap_lbl.add_theme_font_size_override("font_size", 11)
	cap_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(cap_lbl)

	var estimate := Label.new()
	estimate.add_theme_font_size_override("font_size", 15)
	estimate.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	estimate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(estimate)

	var start_btn := Button.new()
	start_btn.text = "Start Flaking"
	start_btn.custom_minimum_size = Vector2(0, 42)
	vbox.add_child(start_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 34)
	cancel_btn.pressed.connect(func(): close.call())
	vbox.add_child(cancel_btn)

	var refresh := func():
		var grain = fs.flake_grain_for(String(st["source_key"]))
		var made: String = String(grain.display_name) if grain else "flakes"
		makes_lbl.text = "→ makes %s" % made
		var maxb: float = fs.max_batch_for(String(st["source_key"]), int(st["star"]))
		amount.max_value = max(FlakingState.MIN_BATCH_LBS, maxb)
		var out_lbs: float = FlakingState.estimate_output(float(st["amount"]))
		estimate.text = "≈ %d lbs %s  ·  ready tomorrow morning" % [int(round(out_lbs)), made]
		cap_lbl.text = "Line capacity %d lbs · you have %d lbs of this grade" % [int(fs.capacity_lbs), int(maxb)]
		if maxb < FlakingState.MIN_BATCH_LBS:
			cap_lbl.text += "  — need at least %d lbs to run a batch" % int(FlakingState.MIN_BATCH_LBS)
		var amt: float = float(st["amount"])
		start_btn.disabled = amt < FlakingState.MIN_BATCH_LBS or amt > maxb

	var reset_amount := func():
		var maxb: float = fs.max_batch_for(String(st["source_key"]), int(st["star"]))
		amount.max_value = max(FlakingState.MIN_BATCH_LBS, maxb)
		amount.value = clamp(1000.0, FlakingState.MIN_BATCH_LBS, maxb)
		st["amount"] = amount.value
		refresh.call()

	source_opt.item_selected.connect(func(idx: int):
		st["source_key"] = sources[idx]["key"]
		st["star"] = int(sources[idx]["star"])
		reset_amount.call()
	)
	amount.value_changed.connect(func(v: float):
		st["amount"] = v
		refresh.call()
	)
	start_btn.pressed.connect(func():
		var err: String = fs.start_batch(String(st["source_key"]), int(st["star"]), float(st["amount"]))
		if err == "":
			_toast("Flaking started — ready tomorrow morning.")
			close.call()
		else:
			_toast(err)
	)

	reset_amount.call()

func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.65, 0.72, 0.55))
	return l

func _toast(msg: String) -> void:
	if msg == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)
