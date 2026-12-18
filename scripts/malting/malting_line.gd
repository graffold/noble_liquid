# malting_line.gd
# Attach to an Area2D over the steeping tank in the malt house. Pressing E (via
# VesselInteractionManager) — or clicking it — opens the Malting Line panel,
# where the player loads a batch of raw grain to malt, or checks a running batch.
#
# All batch logic lives in the MaltHouseState autoload; this is just the UI.
extends Area2D

const PANEL_NAME := "MaltHouseLinePanel"

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Malting Line")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_panel()

# E-key path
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
	var mh = get_node_or_null("/root/MaltHouseState")
	if mh == null:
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
	panel.custom_minimum_size = Vector2(560, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(520, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "MALTING LINE"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "steep · germinate · dry · kiln"
	subtitle.add_theme_font_size_override("font_size", 11)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.62, 0.45))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	if mh.is_busy():
		_build_status(vbox, mh, close)
	else:
		_build_setup(vbox, mh, close)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

# ─── Running-batch view ───────────────────────────────────────────────────────
func _build_status(vbox: VBoxContainer, mh, close: Callable) -> void:
	var b: Dictionary = mh.batch
	var ready: bool = mh.is_ready()

	var head := Label.new()
	head.text = "Currently malting:" if not ready else "Ready to collect:"
	head.add_theme_font_size_override("font_size", 15)
	head.add_theme_color_override("font_color", Color(0.85, 0.78, 0.55))
	vbox.add_child(head)

	var line := Label.new()
	line.text = "%s  →  %s" % [b.get("source_name", "?"), b.get("malt_display", "?")]
	line.add_theme_font_size_override("font_size", 18)
	vbox.add_child(line)

	var amt := Label.new()
	amt.text = "%d lbs raw  →  ≈ %d lbs malt" % [
		int(round(float(b.get("raw_lbs", 0.0)))),
		int(round(float(b.get("out_lbs", 0.0)))),
	]
	amt.add_theme_font_size_override("font_size", 14)
	amt.add_theme_color_override("font_color", Color(0.75, 0.72, 0.66))
	vbox.add_child(amt)

	var status := Label.new()
	if ready:
		status.text = "✓ Ready — collect your finished malt."
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	else:
		status.text = "%s…  %d%% done · ready tomorrow morning" % [
			mh.stage_name(), int(round(mh.progress() * 100.0))]
		status.add_theme_color_override("font_color", Color(0.9, 0.75, 0.4))
	status.add_theme_font_size_override("font_size", 14)
	vbox.add_child(status)

	# Segmented bar showing all four steps + progress through the current one.
	vbox.add_child(_stage_bar(mh))

	vbox.add_child(HSeparator.new())

	if ready:
		var malt_var := String(b.get("malt_var", ""))

		# Packaging options live in a box that's revealed by the CTA button below.
		var pkg_box := VBoxContainer.new()
		pkg_box.add_theme_constant_override("separation", 6)
		pkg_box.visible = false

		# The big call-to-action.
		var cta := Button.new()
		cta.text = "✓  Kilning Done — Ready to Package"
		cta.custom_minimum_size = Vector2(0, 48)
		cta.add_theme_font_size_override("font_size", 16)
		cta.add_theme_color_override("font_color", Color(1.0, 0.95, 0.6))
		cta.pressed.connect(func():
			cta.visible = false
			pkg_box.visible = true
		)
		vbox.add_child(cta)
		vbox.add_child(pkg_box)

		var prompt := Label.new()
		prompt.text = "Bag it, or pump it into a silo:"
		prompt.add_theme_font_size_override("font_size", 13)
		prompt.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
		pkg_box.add_child(prompt)

		# Off-books batch (skimmed grain): it goes to the still's stash, nowhere else.
		if bool(b.get("off_books", false)):
			prompt.text = "This batch is off the books:"
			var stash_btn := Button.new()
			stash_btn.text = "Stash it for the still  (off the books)"
			stash_btn.custom_minimum_size = Vector2(0, 40)
			stash_btn.pressed.connect(func():
				_toast(mh.collect_to_bags())
				close.call()
			)
			pkg_box.add_child(stash_btn)
		else:
			var bag_btn := Button.new()
			bag_btn.text = "Bag it all  (→ 50 lb bags)"
			bag_btn.custom_minimum_size = Vector2(0, 40)
			bag_btn.pressed.connect(func():
				_toast(mh.collect_to_bags())
				close.call()
			)
			pkg_box.add_child(bag_btn)
			# Malt-house "shrink": log a little as malting loss and keep it for the still.
			var shrink_btn := Button.new()
			shrink_btn.text = "Bag it, log %d%% as shrink  (stash %d lbs off the books)" % [
				int(MaltHouseState.SHRINK_PCT * 100.0), int(round(float(b.get("out_lbs", 0.0)) * MaltHouseState.SHRINK_PCT))]
			shrink_btn.custom_minimum_size = Vector2(0, 36)
			shrink_btn.pressed.connect(func():
				_toast(mh.collect_to_bags(true))
				close.call()
			)
			pkg_box.add_child(shrink_btn)

		var sm = get_node_or_null("/root/SiloManager") if not bool(b.get("off_books", false)) else null
		if sm:
			for silo in sm.silos_accepting(malt_var):
				var sid: int = int(silo["id"])
				var gv := String(silo["grain_var"])
				var holding := "empty" if gv == "" else SiloManager.grain_display(gv)
				var room := int(round(sm.room_in(sid)))
				var btn := Button.new()
				btn.text = "Fill %s  (%s · room %d lbs)" % [sm.display_name_for(sid), holding, room]
				btn.custom_minimum_size = Vector2(0, 38)
				btn.pressed.connect(func():
					_toast(mh.collect_to_silo(sid))
					close.call()
				)
				pkg_box.add_child(btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

## A four-segment progress bar (Steep · Germinate · Dry · Kiln). Each segment
## fills as the batch moves through it; done steps show full/green, the current
## step shows partial/yellow, future steps stay empty. Snapshot at open time
## (the game is paused while the panel is up) — reopen to see it advance.
func _stage_bar(mh) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 3)

	var p: float = mh.progress()
	var st: int = mh.stage()
	var ready := (st >= MaltHouseState.STAGE_READY)
	var names := ["Steeping", "Germinating", "Drying", "Kilning"]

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
		var col := Color(0.5, 0.48, 0.42)          # future step
		if ready or i < st:
			col = Color(0.5, 0.85, 0.5)            # done
		elif i == st:
			col = Color(1.0, 0.9, 0.4)             # current
		lbl.add_theme_color_override("font_color", col)
		labels.add_child(lbl)

	return wrap

# ─── Load-a-batch view ────────────────────────────────────────────────────────
func _build_setup(vbox: VBoxContainer, mh, close: Callable) -> void:
	var sources: Array = mh.available_sources()
	if sources.is_empty():
		var none := Label.new()
		none.text = "No maltable grain in storage.\nHarvest barley, wheat, rye or oats at the farm first.\n(Corn is flaked, not malted — use the Flaking station.)"
		none.add_theme_color_override("font_color", Color(0.85, 0.55, 0.45))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(none)
		var cb := Button.new()
		cb.text = "Close"
		cb.custom_minimum_size = Vector2(0, 36)
		cb.pressed.connect(func(): close.call())
		vbox.add_child(cb)
		return

	# Mutable UI state shared with the lambdas below.
	var st := { "source_key": sources[0]["key"], "star": int(sources[0]["star"]), "malt_var": "", "amount": 0.0 }

	# ── Source grain ──
	vbox.add_child(_section_label("Source grain"))
	var source_opt := OptionButton.new()
	for i in sources.size():
		var s: Dictionary = sources[i]
		source_opt.add_item("%s  (%d lbs raw)" % [s["display"], int(s["lbs"])], i)
	vbox.add_child(source_opt)

	# ── Target malt ──
	vbox.add_child(_section_label("Make it into"))
	var malt_opt := OptionButton.new()
	vbox.add_child(malt_opt)

	# ── Batch size ──
	vbox.add_child(_section_label("Batch size (lbs)"))
	var amount := SpinBox.new()
	# Fine step so a small or odd-sized harvest can be malted to the last pound;
	# the arrows still move in useful chunks.
	amount.step = 0.1
	amount.custom_arrow_step = 10.0
	amount.min_value = _min_batch()
	vbox.add_child(amount)

	var cap_lbl := Label.new()
	cap_lbl.add_theme_font_size_override("font_size", 11)
	cap_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(cap_lbl)

	# ── Estimate + action ──
	var estimate := Label.new()
	estimate.add_theme_font_size_override("font_size", 15)
	estimate.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	estimate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(estimate)

	var start_btn := Button.new()
	start_btn.text = "Start Malting"
	start_btn.custom_minimum_size = Vector2(0, 42)
	vbox.add_child(start_btn)

	var close_btn := Button.new()
	close_btn.text = "Cancel"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

	# ── Wiring ──
	# Refresh the estimate line for the current selections.
	var refresh_estimate := func():
		var grain = _find_grain(mh, st["source_key"], String(st["malt_var"]))
		if grain == null:
			estimate.text = ""
			start_btn.disabled = true
			return
		var out_lbs: float = MaltHouseState.estimate_output(grain, float(st["amount"]))
		estimate.text = "≈ %d lbs %s  ·  ready tomorrow morning" % [int(round(out_lbs)), grain.display_name]
		var amt: float = float(st["amount"])
		start_btn.disabled = amt < _min_batch() or amt > mh.max_batch_for(st["source_key"], int(st["star"]))

	# Repopulate the malt dropdown when the source changes; clamp the amount.
	var rebuild_malts := func():
		malt_opt.clear()
		var malts: Array = mh.producible_malts(st["source_key"])
		for i in malts.size():
			malt_opt.add_item(_malt_label(malts[i]), i)
		st["malt_var"] = malts[0].inventory_var if not malts.is_empty() else ""

		var maxb: float = mh.max_batch_for(st["source_key"], int(st["star"]))
		amount.max_value = max(_min_batch(), maxb)
		var default_amt: float = clamp(1000.0, _min_batch(), maxb)
		amount.value = default_amt
		st["amount"] = amount.value
		cap_lbl.text = "Line capacity %d lbs · you have %d lbs of this grade" % [
			int(mh.capacity_lbs), int(maxb),
		]
		if maxb < _min_batch():
			cap_lbl.text += "  — need at least %d lbs to run a batch" % int(_min_batch())
		refresh_estimate.call()

	source_opt.item_selected.connect(func(idx: int):
		st["source_key"] = sources[idx]["key"]
		st["star"] = int(sources[idx]["star"])
		rebuild_malts.call()
	)
	malt_opt.item_selected.connect(func(idx: int):
		var malts: Array = mh.producible_malts(st["source_key"])
		if idx >= 0 and idx < malts.size():
			st["malt_var"] = malts[idx].inventory_var
		refresh_estimate.call()
	)
	amount.value_changed.connect(func(v: float):
		st["amount"] = v
		refresh_estimate.call()
	)
	start_btn.pressed.connect(func():
		var err: String = mh.start_batch(st["source_key"], int(st["star"]), float(st["amount"]), String(st["malt_var"]))
		if err == "":
			_toast("Malting started — ready tomorrow morning.")
			close.call()
		else:
			_toast(err)
	)

	rebuild_malts.call()

# ─── Small helpers ────────────────────────────────────────────────────────────
func _min_batch() -> float:
	return MaltHouseState.MIN_BATCH_LBS

func _find_grain(mh, source_key: String, malt_var: String):
	for g in mh.producible_malts(source_key):
		if g.inventory_var == malt_var:
			return g
	return null

static func _malt_label(grain) -> String:
	return "%s  [%s]" % [grain.display_name, grain.category_label()]

func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	return l

## Lightweight transient message at the top of the screen.
func _toast(msg: String) -> void:
	if msg == "":
		return
	var layer := CanvasLayer.new()
	layer.layer = 128
	var lbl := Label.new()
	lbl.text = msg
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.7))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	lbl.anchor_top = 0.12
	lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(lbl)
	get_tree().current_scene.add_child(layer)
	get_tree().create_timer(2.2).timeout.connect(func(): layer.queue_free())
