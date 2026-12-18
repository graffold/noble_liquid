# crafting_station_ui.gd
# Attach to the interaction Area2D for the Woodworking Bench, Metal Shop, OR
# Glass Blowing Station fixture (set `station_kind`). E-key routes through
# FixtureMover for the Use / Move / Close menu (mirrors
# brewers_desk_interaction.gd); "Use" opens this station's crafting panel —
# a recipe+qty picker when idle, status + Collect when a batch is running
# (mirrors scripts/malting/malting_line.gd, with recipes sourced from
# CraftingRecipeDatabase / CraftingInventory instead of GrainDatabase /
# IngredientInventory). For the Glass Blowing Station, the idle view ALSO
# offers the active "shape a pint glass" step (see glass_blowing_minigame.gd)
# alongside the passive batch/melt recipes shared with the other two stations.
extends Area2D

@export_enum("wood", "metal", "glass") var station_kind: String = "wood"

const PANEL_NAME := "CraftingStationPanel"

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _title() -> String:
	match station_kind:
		"wood":  return "Woodworking Bench"
		"metal": return "Metal Shop"
		"glass": return "Glass Blowing Station"
	return "Crafting Station"

func _state():
	var path := "/root/WoodworkingState"
	match station_kind:
		"metal": path = "/root/MetalShopState"
		"glass": path = "/root/GlassStationState"
	return get_node_or_null(path)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, _title())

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
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, _title(), Callable(self, "_open_panel"))
	else:
		_open_panel()

func _panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

# ─── Panel ────────────────────────────────────────────────────────────────────
func _open_panel() -> void:
	# Brewery equipment — locked while the taproom is open, same as the
	# fermentors/brite tanks/de-filter/packaging line (block_brewing_if_taproom
	# shows the "close it to use brewing equipment" toast).
	if GameManager.block_brewing_if_taproom():
		return
	if _panel_open():
		return
	var st = _state()
	if st == null:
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

	# Fixed-height panel (bounded to fit the 720px viewport with margin) — the
	# glass station's 4 sections (Furnace/Shape/Auto-Production/Batch&Melt) are
	# too tall to fit unbounded, which used to push the top sections (Shape a
	# Pint Glass included) off-screen with no way to reach them. Everything
	# below the title now scrolls instead.
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_top = -330
	panel.offset_bottom = 330
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 10)
	panel.add_child(outer_vbox)

	var title := Label.new()
	title.text = _title().to_upper()
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	outer_vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_vbox.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(520, 0)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	if st.is_busy():
		_build_status(vbox, st, close)
	else:
		_build_setup(vbox, st, close)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

# ─── Running-batch view ───────────────────────────────────────────────────────
func _build_status(vbox: VBoxContainer, st, close: Callable) -> void:
	var b: Dictionary = st.batch
	var ready: bool = st.is_ready()

	var head := Label.new()
	head.text = "Ready to collect:" if ready else "Currently crafting:"
	head.add_theme_font_size_override("font_size", 15)
	head.add_theme_color_override("font_color", Color(0.85, 0.78, 0.55))
	vbox.add_child(head)

	var line := Label.new()
	var total := int(b.get("qty", 0)) * int(b.get("output_qty", 1))
	line.text = "%d x %s" % [total, b.get("display", "?")]
	line.add_theme_font_size_override("font_size", 18)
	vbox.add_child(line)

	var status := Label.new()
	if ready:
		status.text = "✓ Ready — collect your finished parts."
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
	else:
		status.text = "In progress… %s" % _hours_text(st.hours_remaining())
		status.add_theme_color_override("font_color", Color(0.9, 0.75, 0.4))
	status.add_theme_font_size_override("font_size", 14)
	vbox.add_child(status)

	vbox.add_child(HSeparator.new())

	if ready:
		var collect_btn := Button.new()
		collect_btn.text = "Collect"
		collect_btn.custom_minimum_size = Vector2(0, 42)
		collect_btn.pressed.connect(func():
			_toast(st.collect())
			close.call()
		)
		vbox.add_child(collect_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

# ─── Load-a-batch view ────────────────────────────────────────────────────────
func _build_setup(vbox: VBoxContainer, st, close: Callable) -> void:
	if station_kind == "glass":
		_build_glass_shapes(vbox, st, close)
		vbox.add_child(HSeparator.new())
		_build_glass_auto_section(vbox, close)
		vbox.add_child(HSeparator.new())
		vbox.add_child(_section_label("— Batch & Melt (passive) —"))

	var all_recipes: Array = st.available_recipes()
	if all_recipes.is_empty():
		var none := Label.new()
		none.text = "No recipes available."
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(none)
		var cb := Button.new()
		cb.text = "Close"
		cb.custom_minimum_size = Vector2(0, 36)
		cb.pressed.connect(func(): close.call())
		vbox.add_child(cb)
		return

	# Split milled PARTS from FURNITURE (recipes that output placeable items). The
	# woodworking bench has both → offer a "Mill Parts / Craft Furniture" mode
	# selector; the metal shop (parts only) shows the plain list.
	var parts_recipes: Array = []
	var furn_recipes: Array = []
	for r in all_recipes:
		if r.to_floor_inventory:
			furn_recipes.append(r)
		else:
			parts_recipes.append(r)
	var has_both := not parts_recipes.is_empty() and not furn_recipes.is_empty()

	var cur := {"list": (parts_recipes if has_both else all_recipes), "idx": 0, "qty": 1}

	var recipe_opt := OptionButton.new()
	var amount := SpinBox.new()
	var needs_lbl := Label.new()
	var have_lbl := Label.new()
	var start_btn := Button.new()

	var rebuild_recipes := func():
		recipe_opt.clear()
		var lst: Array = cur["list"]
		for i in lst.size():
			recipe_opt.add_item(lst[i].display_name, i)

	var refresh := func():
		var lst: Array = cur["list"]
		if lst.is_empty():
			return
		var r = lst[cur["idx"]]
		var maxq: int = st.max_qty_for(r.output)
		amount.max_value = max(1, maxq)
		amount.value = clamp(amount.value, 1, max(1, maxq))
		cur["qty"] = int(amount.value)
		var need_parts: Array = []
		for k in r.inputs:
			need_parts.append("%d %s" % [int(r.inputs[k]) * int(cur["qty"]), _mat_display(k)])
		needs_lbl.text = "Needs: %s" % ", ".join(need_parts)
		var dest := "→ placeable storage" if r.to_floor_inventory else "→ parts inventory"
		have_lbl.text = "Craftable now: %d  ·  yields %d %s each  %s" % [maxq, r.output_qty, r.display_name, dest]
		start_btn.disabled = maxq <= 0

	if has_both:
		vbox.add_child(_section_label("What to make"))
		var mode_opt := OptionButton.new()
		var parts_label := "Mill Lumber (planks, beams, dowels…)" if station_kind == "wood" else "Make Parts (bars, pipes, valves…)"
		var build_label := "Craft Furniture (from parts)" if station_kind == "wood" else "Build Equipment (from parts)"
		mode_opt.add_item(parts_label, 0)
		mode_opt.add_item(build_label, 1)
		mode_opt.item_selected.connect(func(m: int):
			cur["list"] = parts_recipes if m == 0 else furn_recipes
			cur["idx"] = 0
			rebuild_recipes.call()
			refresh.call())
		vbox.add_child(mode_opt)

	vbox.add_child(_section_label("Craft"))
	rebuild_recipes.call()
	vbox.add_child(recipe_opt)

	vbox.add_child(_section_label("Quantity"))
	amount.step = 1
	amount.min_value = 1
	vbox.add_child(amount)

	needs_lbl.add_theme_font_size_override("font_size", 12)
	needs_lbl.add_theme_color_override("font_color", Color(0.75, 0.72, 0.66))
	vbox.add_child(needs_lbl)

	have_lbl.add_theme_font_size_override("font_size", 11)
	have_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(have_lbl)

	start_btn.text = "Start Crafting"
	start_btn.custom_minimum_size = Vector2(0, 42)
	vbox.add_child(start_btn)

	var close_btn := Button.new()
	close_btn.text = "Cancel"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

	recipe_opt.item_selected.connect(func(idx: int):
		cur["idx"] = idx
		refresh.call())
	amount.value_changed.connect(func(v: float):
		cur["qty"] = int(v)
		refresh.call())
	start_btn.pressed.connect(func():
		var lst: Array = cur["list"]
		var r = lst[cur["idx"]]
		var err: String = st.start_batch(r.output, int(cur["qty"]))
		if err == "":
			_toast("Crafting started — %s" % _hours_text(st.hours_remaining()))
			close.call()
		else:
			_toast(err))

	refresh.call()

# ─── Glass Blowing Station extra: the ACTIVE "shape a pint glass" step ───────
func _build_glass_shapes(vbox: VBoxContainer, st, close: Callable) -> void:
	vbox.add_child(_section_label("— Furnace —"))
	var furnace_lbl := Label.new()
	furnace_lbl.add_theme_font_size_override("font_size", 13)
	vbox.add_child(furnace_lbl)

	var upgrade_btn := Button.new()
	upgrade_btn.custom_minimum_size = Vector2(0, 34)
	vbox.add_child(upgrade_btn)

	var refresh_furnace := func():
		furnace_lbl.text = "Tier %d / %d" % [st.furnace_tier, st.MAX_FURNACE_TIER]
		if st.can_upgrade_furnace():
			var cost: Dictionary = st.upgrade_cost()
			var parts: Array = []
			for k in cost:
				parts.append("%d %s" % [int(cost[k]), String(k)])
			upgrade_btn.text = "Upgrade to Tier %d  (%s)" % [st.furnace_tier + 1, ", ".join(parts)]
			upgrade_btn.disabled = false
		else:
			upgrade_btn.text = "Furnace fully upgraded"
			upgrade_btn.disabled = true
	upgrade_btn.pressed.connect(func():
		var err: String = st.upgrade_furnace()
		_toast("Furnace upgraded!" if err == "" else err)
		refresh_furnace.call()
	)
	refresh_furnace.call()

	vbox.add_child(HSeparator.new())
	vbox.add_child(_section_label("— Shape a Pint Glass (active) —"))

	var mats_lbl := Label.new()
	mats_lbl.add_theme_font_size_override("font_size", 12)
	mats_lbl.add_theme_color_override("font_color", Color(0.75, 0.72, 0.66))
	mats_lbl.text = "Materials on hand:  %s" % _glass_materials_summary()
	vbox.add_child(mats_lbl)

	var shapes: Array = st.available_glass_shapes()
	if shapes.is_empty():
		var none := Label.new()
		none.text = "No shapes unlocked yet."
		vbox.add_child(none)
		return

	var pick := {"idx": 0}
	var shape_opt := OptionButton.new()
	for i in shapes.size():
		var r = shapes[i]
		shape_opt.add_item("%s  (Tier %d)" % [r.display_name, r.tier], i)
	vbox.add_child(shape_opt)

	var need_lbl := Label.new()
	need_lbl.add_theme_font_size_override("font_size", 11)
	need_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(need_lbl)

	var shape_btn := Button.new()
	shape_btn.custom_minimum_size = Vector2(0, 40)
	vbox.add_child(shape_btn)

	var refresh_shape := func():
		var r = shapes[pick["idx"]]
		var can_afford: bool = _can_make(r)
		need_lbl.text = "Needs: %s" % _recipe_needs_text(r)
		shape_btn.text = "Shape %s" % r.display_name if can_afford else "Shape %s  —  not enough materials" % r.display_name
		shape_btn.disabled = not can_afford

	shape_opt.item_selected.connect(func(idx: int):
		pick["idx"] = idx
		refresh_shape.call()
	)
	shape_btn.pressed.connect(func():
		var r = shapes[pick["idx"]]
		close.call()
		_start_glass_minigame(r)
	)
	refresh_shape.call()

func _start_glass_minigame(recipe) -> void:
	var mg := GlassBlowingMinigame.new()
	get_tree().current_scene.add_child(mg)
	var glass_var: String = recipe.output
	var display_name: String = recipe.display_name
	var tier: int = recipe.tier
	var inputs: Dictionary = recipe.inputs.duplicate()
	mg.glass_blowing_complete.connect(func(result: Dictionary):
		if not bool(result.get("completed", false)):
			return   # bailed early — nothing consumed
		# Raw materials are spent whether the blow succeeds or cracks (you used
		# them up either way), but only on a RESOLVED attempt (not on Esc/leave).
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv:
			for k in inputs:
				inv.remove(k, int(inputs[k]))
		var cracked: bool = bool(result.get("cracked", false))
		var score: float = float(result.get("score", 0.0))
		var skill = get_node_or_null("/root/GlassblowingSkill")
		if skill:
			# Pass the blown SHAPE so a new best also records the custom design
			# (outline + volume) that blown glasses carry into the pour.
			skill.record_attempt(glass_var, score, cracked, tier, result.get("design", {}))
		if cracked:
			_toast("The %s cracked — materials wasted." % display_name)
		else:
			var fi = get_node_or_null("/root/FloorInventory")
			if fi:
				# Blown glasses go into a distinct "blown:" stock so only THEY use
				# the player's custom outline/logo/volume when poured.
				fi.add_to_storage("blown:" + glass_var)
			var stars: String = skill.stars(score) if skill else ""
			var etch_txt: String = "  ·  logo etched" if bool(result.get("etched", false)) else ""
			_toast("%s finished!  %s%s  (auto-production now unlocked)" % [display_name, stars, etch_txt])
	)
	mg.start(glass_var, display_name, tier, recipe.target_widths, recipe.target_heights)

# ─── Glass Blowing Station extra: auto-production for unlocked shapes ───────
func _build_glass_auto_section(vbox: VBoxContainer, close: Callable) -> void:
	vbox.add_child(_section_label("— Auto-Production (passive) —"))
	var auto = get_node_or_null("/root/GlassAutoShapeState")
	if auto == null:
		return
	if auto.is_busy():
		_build_glass_auto_status(vbox, auto, close)
	else:
		_build_glass_auto_setup(vbox, auto, close)

func _build_glass_auto_status(vbox: VBoxContainer, auto, close: Callable) -> void:
	var b: Dictionary = auto.batch
	var ready: bool = auto.is_ready()
	var total := int(b.get("qty", 0)) * int(b.get("output_qty", 1))
	var oz_txt := "%d oz" % int(round(GlassBlowingMinigame.nominal_cap_oz(String(b.get("output", "")))))
	var line := Label.new()
	line.text = "%d x %s  ·  %s" % [total, b.get("display", "?"), oz_txt]
	line.add_theme_font_size_override("font_size", 15)
	vbox.add_child(line)
	var status := Label.new()
	if ready:
		status.text = "✓ Ready — collect your auto-produced glasses."
		status.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		var collect_btn := Button.new()
		collect_btn.text = "Collect"
		collect_btn.custom_minimum_size = Vector2(0, 38)
		collect_btn.pressed.connect(func():
			_toast(auto.collect())
			close.call()
		)
		vbox.add_child(status)
		vbox.add_child(collect_btn)
	else:
		status.text = "In progress… %s" % _hours_text(auto.hours_remaining())
		status.add_theme_color_override("font_color", Color(0.9, 0.75, 0.4))
		vbox.add_child(status)

func _build_glass_auto_setup(vbox: VBoxContainer, auto, close: Callable) -> void:
	var recipes: Array = auto.available_recipes()
	if recipes.is_empty():
		var none := Label.new()
		none.text = "Blow a glass by hand first to unlock auto-production for that type."
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
		vbox.add_child(none)
		return

	var pick := {"idx": 0, "qty": 1}
	var recipe_opt := OptionButton.new()
	var skill = get_node_or_null("/root/GlassblowingSkill")
	for i in recipes.size():
		var r = recipes[i]
		var star_txt: String = skill.stars(skill.best_score_for(r.output)) if skill else ""
		var oz_txt := "%d oz" % int(round(GlassBlowingMinigame.nominal_cap_oz(String(r.output))))
		recipe_opt.add_item("%s  ·  %s  %s" % [r.display_name, oz_txt, star_txt], i)
	vbox.add_child(recipe_opt)

	var amount := SpinBox.new()
	amount.step = 1
	amount.min_value = 1
	vbox.add_child(amount)

	var info_lbl := Label.new()
	info_lbl.add_theme_font_size_override("font_size", 11)
	info_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(info_lbl)

	var start_btn := Button.new()
	start_btn.text = "Start Auto-Batch"
	start_btn.custom_minimum_size = Vector2(0, 38)
	vbox.add_child(start_btn)

	var refresh := func():
		var r = recipes[pick["idx"]]
		var maxq: int = auto.max_qty_for(r.output)
		amount.max_value = max(1, maxq)
		amount.value = clamp(amount.value, 1, max(1, maxq))
		pick["qty"] = int(amount.value)
		info_lbl.text = "Craftable now: %d  ·  %s each  ·  %s" % [
			maxq, _recipe_needs_text(r), _hours_text(auto.estimated_craft_hours())]
		start_btn.disabled = maxq <= 0

	recipe_opt.item_selected.connect(func(idx: int):
		pick["idx"] = idx
		refresh.call()
	)
	amount.value_changed.connect(func(v: float):
		pick["qty"] = int(v)
		refresh.call()
	)
	start_btn.pressed.connect(func():
		var r = recipes[pick["idx"]]
		var err: String = auto.start_batch(r.output, pick["qty"])
		if err == "":
			_toast("Auto-batch started — %s" % _hours_text(auto.hours_remaining()))
			close.call()
		else:
			_toast(err)
	)
	refresh.call()

# ─── Small helpers ────────────────────────────────────────────────────────────

## True if CraftingInventory holds enough of every input for one of `recipe`.
func _can_make(recipe) -> bool:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return false
	for k in recipe.inputs:
		if inv.get_count(k) < int(recipe.inputs[k]):
			return false
	return true

## "1 Quartz, 1 Soda Ash, 1 Limestone" — a recipe's inputs in display names.
func _recipe_needs_text(recipe) -> String:
	var parts: Array = []
	for k in recipe.inputs:
		parts.append("%d %s" % [int(recipe.inputs[k]), _mat_display(k)])
	return ", ".join(parts)

## The three glassmaking materials the player currently holds, for the header.
func _glass_materials_summary() -> String:
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null:
		return ""
	var parts: Array = []
	for k in ["quartz", "soda_ash", "limestone"]:
		parts.append("%s %d" % [_mat_display(k), inv.get_count(k)])
	return "  ·  ".join(parts)

## Human-readable name for a CraftingInventory var (falls back to the raw key).
func _mat_display(var_key: String) -> String:
	for it in CraftingDatabase.all_items():
		if it.inventory_var == var_key:
			return it.display_name
	return var_key

## "ready tomorrow morning" when there's a full day-plus left (the common
## case with no SPEED skill yet), else a plain hour count — SPEED can trim a
## batch down enough to land partway through the same day.
func _hours_text(hours: float) -> String:
	if hours >= 20.0:
		return "ready tomorrow morning."
	var h := int(ceil(hours))
	return "ready in about 1 hour." if h <= 1 else "ready in about %d hours." % h

func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	return l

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
