# pelletizer_line.gd
# Area2D over the pelletizer's intake. E (via VesselInteractionManager) opens the
# panel: load wet cones (pick variety + Whole Cone/Pellet + amount) or check/collect
# a running batch. All logic lives in the PelletizerState autoload.
extends Area2D

const PANEL_NAME := "PelletizerLinePanel"

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Pelletizer Line")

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
	bg.color = Color(0.04, 0.05, 0.03, 0.92)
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
	title.text = "HOP INTAKE"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "wet cones → Whole Cone/Pellet (Kiln)   ·   whole cones → pellets (Pellet Press)"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.65, 0.8, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)
	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	# Two jobs at the intake: process fresh WET cones (→ Kiln), or mill stored dried
	# WHOLE CONES into pellets (→ Pellet Press). A toggle row swaps the body.
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	vbox.add_child(mode_row)
	var wet_btn := Button.new()
	wet_btn.text = "Wet cones → dry"
	wet_btn.toggle_mode = true
	wet_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(wet_btn)
	var pellet_btn := Button.new()
	pellet_btn.text = "Whole cones → pellets"
	pellet_btn.toggle_mode = true
	pellet_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(pellet_btn)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	vbox.add_child(body)

	var fill := func(mode: String):
		for ch in body.get_children():
			body.remove_child(ch)
			ch.queue_free()
		wet_btn.button_pressed = (mode == "wet")
		pellet_btn.button_pressed = (mode == "pellet")
		if mode == "pellet":
			_build_pellet_mode(body, close)
		elif ps.is_busy():
			_build_status(body, ps, close)
		else:
			_build_setup(body, ps, close)

	wet_btn.pressed.connect(func(): fill.call("wet"))
	pellet_btn.pressed.connect(func(): fill.call("pellet"))
	fill.call("wet")

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

# Whole cone → pellet at the intake (shares PelletPressState with the Mill; collect
# the pellets at the Pellet Press).
func _build_pellet_mode(body: VBoxContainer, close: Callable) -> void:
	var press = get_node_or_null("/root/PelletPressState")
	if press == null:
		return
	if press.is_busy():
		var b: Dictionary = press.batch
		var head := Label.new()
		head.text = "%s → Pellet (T90)" % [b.get("hop_display", "?")]
		head.add_theme_font_size_override("font_size", 18)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(head)
		var status := Label.new()
		if press.is_ready():
			status.text = "✓ Done — collect your pellets at the Pellet Press."
			status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		else:
			status.text = "%s… %d%% · ready tomorrow morning\nCollect at the Pellet Press." % [press.stage_name(), int(round(press.progress() * 100.0))]
			status.add_theme_color_override("font_color", Color(0.85, 0.9, 0.4))
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(status)
		var cb := Button.new()
		cb.text = "Close"
		cb.custom_minimum_size = Vector2(0, 34)
		cb.pressed.connect(func(): close.call())
		body.add_child(cb)
	else:
		PelletLoadUI.build(body, press, close, _toast)
		var cb := Button.new()
		cb.text = "Cancel"
		cb.custom_minimum_size = Vector2(0, 34)
		cb.pressed.connect(func(): close.call())
		body.add_child(cb)

func _build_status(vbox: VBoxContainer, ps, close: Callable) -> void:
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

	var where: String = "PELLET PRESS" if form == "pellet" else "KILN"
	var status := Label.new()
	if ps.is_ready():
		status.text = "✓ Done — collect your %s at the %s." % [out_word, where]
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	else:
		status.text = "Running in the Kiln… %d%% · ready tomorrow morning\nCollect at the %s." % [int(round(ps.progress() * 100.0)), where]
		status.add_theme_color_override("font_color", Color(0.8, 0.9, 0.4))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(status)

	vbox.add_child(HSeparator.new())
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

func _build_setup(vbox: VBoxContainer, ps, close: Callable) -> void:
	var sources: Array = ps.available_sources()
	if sources.is_empty():
		var none := Label.new()
		none.text = "No picked hops in storage.\nGrow and harvest hops on a trellis first."
		none.add_theme_color_override("font_color", Color(0.85, 0.6, 0.45))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(none)
		var cb := Button.new()
		cb.text = "Close"
		cb.custom_minimum_size = Vector2(0, 36)
		cb.pressed.connect(func(): close.call())
		vbox.add_child(cb)
		return

	# Whole Cone is always available; Wet Hops only during the first 3 weeks of Aug.
	var wet_season: bool = ps.is_wet_hop_season()
	var st := { "hop_var": sources[0]["hop_var"], "star": int(sources[0]["star"]), "form": "whole_cone", "amount": 0.0 }

	vbox.add_child(_section("Variety (wet cones)"))
	var var_opt := OptionButton.new()
	for i in sources.size():
		var s: Dictionary = sources[i]
		var_opt.add_item("%s  (%d oz wet)" % [s["display"], int(s["oz"])], i)
	vbox.add_child(var_opt)

	vbox.add_child(_section("Finished form"))
	var form_opt := OptionButton.new()
	form_opt.add_item("Whole Cone — dry in the Kiln", 0)          # id 0 → whole_cone
	form_opt.add_item("Pellet (T90) — dry, mill & press", 1)      # id 1 → pellet
	if wet_season:
		form_opt.add_item("Wet Hops — keep fresh (7-day life)", 2)   # id 2 → wet
	vbox.add_child(form_opt)

	if not wet_season:
		var season_note := Label.new()
		season_note.text = "Wet hops can only be kept fresh during the first 3 weeks of August."
		season_note.add_theme_font_size_override("font_size", 10)
		season_note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
		season_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(season_note)

	# ── Whole Cone controls (amount + estimate) ──
	var cone_box := VBoxContainer.new()
	cone_box.add_theme_constant_override("separation", 8)
	vbox.add_child(cone_box)
	cone_box.add_child(_section("Wet cones to load (oz)"))
	var amount := SpinBox.new()
	amount.step = 16.0
	amount.min_value = PelletizerState.MIN_BATCH_OZ
	cone_box.add_child(amount)
	var cap_lbl := Label.new()
	cap_lbl.add_theme_font_size_override("font_size", 11)
	cap_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	cone_box.add_child(cap_lbl)
	var estimate := Label.new()
	estimate.add_theme_font_size_override("font_size", 15)
	estimate.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	estimate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cone_box.add_child(estimate)

	# ── Wet Hops note (shown instead of the amount controls) ──
	var wet_note := Label.new()
	wet_note.text = "Fresh wet hops are ready to brew right now — no drying needed.\nUse them within 7 days before they spoil."
	wet_note.add_theme_color_override("font_color", Color(0.7, 0.95, 0.7))
	wet_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wet_note.visible = false
	vbox.add_child(wet_note)

	var start_btn := Button.new()
	start_btn.text = "Start Drying"
	start_btn.custom_minimum_size = Vector2(0, 42)
	vbox.add_child(start_btn)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 34)
	cancel.pressed.connect(func(): close.call())
	vbox.add_child(cancel)

	var refresh := func():
		var form: String = String(st["form"])
		var is_wet: bool = form == "wet"
		cone_box.visible = not is_wet
		wet_note.visible = is_wet
		if is_wet:
			start_btn.text = "Keep Fresh"
			start_btn.disabled = false
			return
		var is_pellet: bool = form == "pellet"
		var product: String = "pellets" if is_pellet else "dried cones"
		start_btn.text = "Start Pelletizing" if is_pellet else "Start Drying"
		var maxb: float = ps.max_batch_for(String(st["hop_var"]), int(st["star"]))
		amount.max_value = max(PelletizerState.MIN_BATCH_OZ, maxb)
		var out_oz: float = PelletizerState.estimate_output(float(st["amount"]), form)
		estimate.text = "≈ %d oz %s  ·  ready tomorrow at the Kiln" % [int(round(out_oz)), product]
		cap_lbl.text = "Cones dry down a lot — %d oz wet → ~%d oz %s. You have %d oz wet." % [
			int(float(st["amount"])), int(round(out_oz)), product, int(maxb)]
		start_btn.disabled = float(st["amount"]) < PelletizerState.MIN_BATCH_OZ or float(st["amount"]) > maxb

	var reset_amount := func():
		var maxb: float = ps.max_batch_for(String(st["hop_var"]), int(st["star"]))
		amount.max_value = max(PelletizerState.MIN_BATCH_OZ, maxb)
		amount.value = clamp(160.0, PelletizerState.MIN_BATCH_OZ, maxb)
		st["amount"] = amount.value
		refresh.call()

	var_opt.item_selected.connect(func(idx: int):
		st["hop_var"] = sources[idx]["hop_var"]
		st["star"] = int(sources[idx]["star"])
		reset_amount.call()
	)
	form_opt.item_selected.connect(func(idx: int):
		var id: int = form_opt.get_item_id(idx)
		st["form"] = "whole_cone" if id == 0 else ("pellet" if id == 1 else "wet")
		refresh.call()
	)
	amount.value_changed.connect(func(v: float):
		st["amount"] = v
		refresh.call()
	)
	start_btn.pressed.connect(func():
		var form: String = String(st["form"])
		if form == "wet":
			_toast("Fresh wet hops kept — brew them within 7 days.")
			close.call()
			return
		var err: String = ps.start_batch(String(st["hop_var"]), int(st["star"]), form, float(st["amount"]))
		if err == "":
			var product: String = "pellets" if form == "pellet" else "whole cones"
			var where: String = "Pellet Press" if form == "pellet" else "Kiln"
			_toast("Started — collect the %s at the %s tomorrow." % [product, where])
			close.call()
		else:
			_toast(err)
	)

	reset_amount.call()

func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.65, 0.7, 0.5))
	return l

func _toast(msg: String) -> void:
	if msg == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)
