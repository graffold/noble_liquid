# extract_station.gd
# Area2D over the CO₂ Hop-Extract tank (SE of the pelletizer plant). Press E — or
# click — to open the panel: check/refill CO₂, run an extraction (pellets → loose
# extract), and PACKAGE loose extract into 1/2/4/8/16 oz cans. Instant (CO₂-gated).
# All logic lives in HopExtractState + IngredientInventory.
extends Area2D

const PANEL_NAME := "HopExtractPanel"

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "CO₂ Extract Tank")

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
	var es = get_node_or_null("/root/HopExtractState")
	if es == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var overlay := CanvasLayer.new()
	overlay.name = PANEL_NAME
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.06, 0.94)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var scroll := ScrollContainer.new()
	scroll.anchor_left = 0.5
	scroll.anchor_top = 0.5
	scroll.anchor_right = 0.5
	scroll.anchor_bottom = 0.5
	scroll.grow_horizontal = Control.GROW_DIRECTION_BOTH
	scroll.grow_vertical = Control.GROW_DIRECTION_BOTH
	scroll.custom_minimum_size = Vector2(580, 620)
	overlay.add_child(scroll)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.custom_minimum_size = Vector2(540, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "CO₂ HOP EXTRACT"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "concentrate pellet-hop AA (4 lb → 1 oz), then can it (1/2/4/8/16 oz)"
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.6, 0.8, 0.85))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)
	vbox.add_child(HSeparator.new())

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	vbox.add_child(body)
	_refresh_body(body, es, close)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

# Rebuilds the whole body — called after every action so CO₂, loose extract and can
# counts stay current without closing the panel.
func _refresh_body(body: VBoxContainer, es, close: Callable) -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()

	# ── CO₂ gauge + refill ──
	var co2_lbl := Label.new()
	co2_lbl.add_theme_font_size_override("font_size", 13)
	co2_lbl.text = "CO₂ tank: %d%%" % int(round(es.co2_frac() * 100.0))
	co2_lbl.add_theme_color_override("font_color",
		Color(0.5, 0.9, 1.0) if es.co2_frac() > 0.25 else Color(1.0, 0.6, 0.4))
	body.add_child(co2_lbl)
	var co2_bar := ProgressBar.new()
	co2_bar.min_value = 0.0
	co2_bar.max_value = 100.0
	co2_bar.show_percentage = false
	co2_bar.custom_minimum_size = Vector2(0, 16)
	co2_bar.value = es.co2_frac() * 100.0
	body.add_child(co2_bar)
	var refill_btn := Button.new()
	var co2_supply = get_node_or_null("/root/Co2Supply")
	var supply_lbs: float = co2_supply.co2_lbs if co2_supply else 0.0
	refill_btn.text = "Refill CO₂ tank"
	refill_btn.custom_minimum_size = Vector2(0, 32)
	refill_btn.disabled = es.co2_frac() >= 0.999 or supply_lbs <= 0.01
	refill_btn.pressed.connect(func(): es.refill_co2(); _refresh_body(body, es, close))
	body.add_child(refill_btn)
	var supply_lbl := Label.new()
	supply_lbl.text = "Brewery CO₂ supply: %.0f lb" % supply_lbs
	supply_lbl.add_theme_font_size_override("font_size", 11)
	supply_lbl.add_theme_color_override("font_color", Color(0.65, 0.6, 0.5))
	body.add_child(supply_lbl)

	body.add_child(HSeparator.new())
	_build_run_section(body, es, close)
	body.add_child(HSeparator.new())
	_build_package_section(body, es, close)
	_build_on_hand(body)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	body.add_child(close_btn)

# ── Run extraction (pellets → loose extract) ──
func _build_run_section(body: VBoxContainer, es, close: Callable) -> void:
	body.add_child(_section("Extract from pellets"))
	var sources: Array = es.available_sources()
	if sources.is_empty():
		var none := Label.new()
		none.text = "No pellet hops on hand — pellet some at the Mill/Intake, or buy pellets."
		none.add_theme_color_override("font_color", Color(0.85, 0.6, 0.45))
		body.add_child(none)
		return

	var st := { "idx": 0, "lbs": HopExtractState.MIN_LBS }
	var src_opt := OptionButton.new()
	for i in sources.size():
		src_opt.add_item(String(sources[i]["display"]), i)
	body.add_child(src_opt)

	var amount := SpinBox.new()
	amount.step = HopExtractState.LBS_PER_OZ_EXTRACT
	amount.min_value = HopExtractState.MIN_LBS
	body.add_child(amount)

	var estimate := Label.new()
	estimate.add_theme_font_size_override("font_size", 14)
	estimate.add_theme_color_override("font_color", Color(0.6, 1.0, 0.8))
	body.add_child(estimate)

	var run_btn := Button.new()
	run_btn.custom_minimum_size = Vector2(0, 38)
	body.add_child(run_btn)

	var refresh := func():
		var src: Dictionary = sources[int(st["idx"])]
		var maxb: float = es.max_lbs_for(src)
		amount.max_value = max(HopExtractState.MIN_LBS, maxb)
		var lbs: float = float(st["lbs"])
		var ext_oz: float = HopExtractState.extract_oz_for(lbs)
		var aa: float = HopExtractState.extract_aa(float(src["base_aa"]), lbs)
		var co2_need: float = es.co2_for(lbs)
		estimate.text = "→ %.1f oz uncanned extract @ %.0f%% AA   ·   uses %d%% CO₂  (then can it)" % [
			ext_oz, aa, int(round(co2_need / HopExtractState.CO2_MAX * 100.0))]
		var short_hops: bool = lbs > maxb + 0.01
		var short_co2: bool = co2_need > float(es.co2_level) + 0.01
		run_btn.disabled = lbs < HopExtractState.MIN_LBS or short_hops or short_co2
		run_btn.text = "Not enough CO₂ — refill" if short_co2 else ("Not enough pellets" if short_hops else "Run Extraction")

	var reset_amount := func():
		var src: Dictionary = sources[int(st["idx"])]
		var maxb: float = es.max_lbs_for(src)
		amount.max_value = max(HopExtractState.MIN_LBS, maxb)
		amount.value = clamp(HopExtractState.MIN_LBS, HopExtractState.MIN_LBS, maxb)
		st["lbs"] = amount.value
		refresh.call()

	src_opt.item_selected.connect(func(idx: int): st["idx"] = idx; reset_amount.call())
	amount.value_changed.connect(func(v: float): st["lbs"] = v; refresh.call())
	run_btn.pressed.connect(func():
		var src: Dictionary = sources[int(st["idx"])]
		_toast(es.run(src, float(st["lbs"])))
		_refresh_body(body, es, close)
	)
	reset_amount.call()

# ── Package loose extract into cans ──
func _build_package_section(body: VBoxContainer, es, close: Callable) -> void:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	var loose: Array = []
	for hv in inv.hop_extract.keys():
		if float(inv.extract_raw_oz(hv)) > 0.05:
			loose.append(hv)
	if loose.is_empty():
		return
	body.add_child(_section("Package uncanned extract — add cans of any sizes (brew from cans)"))
	for hv in loose:
		var v: String = hv
		var oz: float = float(inv.extract_raw_oz(v))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		body.add_child(row)
		var lbl := Label.new()
		lbl.text = "%s — %.1f oz left:" % [HopExtractState.hop_display(v), oz]
		lbl.custom_minimum_size = Vector2(200, 0)
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)
		# One button per size — click to add a single can of that size. Mix freely
		# until the uncanned extract runs out; buttons disable when a size won't fit.
		for s in IngredientInventory.EXTRACT_CAN_SIZES:
			var size: int = int(s)
			var b := Button.new()
			b.text = "+%doz" % size
			b.custom_minimum_size = Vector2(52, 30)
			b.disabled = oz < float(size) - 0.001
			b.pressed.connect(func():
				if inv.package_extract_cans(v, size, 1) > 0:
					_toast("Canned a %d oz can of %s." % [size, HopExtractState.hop_display(v)])
				_refresh_body(body, es, close)
			)
			row.add_child(b)

# ── Cans on hand ──
func _build_on_hand(body: VBoxContainer) -> void:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	var any := false
	for hv in inv.hop_extract.keys():
		var v: String = hv
		if float(inv.extract_total_oz(v)) <= 0.05:
			continue
		if not any:
			body.add_child(HSeparator.new())
			body.add_child(_section("Extract on hand"))
			any = true
		var cans: Dictionary = inv.extract_cans(v)
		var parts: Array = []
		for s in IngredientInventory.EXTRACT_CAN_SIZES:
			var n: int = int(cans.get(str(s), 0))
			if n > 0:
				parts.append("%d oz × %d" % [int(s), n])
		var open_oz: float = float(inv.extract_open_oz(v))
		if open_oz > 0.05:
			parts.append("opened %.1f oz" % open_oz)
		var raw_oz: float = float(inv.extract_raw_oz(v))
		if raw_oz > 0.05:
			parts.append("uncanned %.1f oz" % raw_oz)
		var lbl := Label.new()
		lbl.text = "%s @ %.0f%% AA:  %s" % [HopExtractState.hop_display(v), float(inv.hop_extract_aa(v)), "  ·  ".join(parts) if not parts.is_empty() else "—"]
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
		body.add_child(lbl)

func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.6, 0.78, 0.8))
	return l

func _toast(msg: String) -> void:
	if msg == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg)
