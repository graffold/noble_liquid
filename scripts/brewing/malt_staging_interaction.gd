# malt_staging_interaction.gd
# Attach to an Area2D placed over the Malt Staging Area on the brewery floor.
extends Area2D

var _player_inside: bool = false

const _OVERLAY_NAMES: Array = [
	"MaltStagingPanel", "HopStagingPanel",
	"ScaleRecipePicker", "HopScaleRecipePicker",
	"WeighGrainMinigame", "WeighHopsMinigame",
]

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Malt Staging")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_panel_open():
			return
		_open_staging_info()

# E-key handled by VesselInteractionManager

func interact_from_manager() -> void:
	if _any_panel_open():
		return
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Malt Staging", Callable(self, "_open_staging_info"))
	else:
		_open_staging_info()

func _any_panel_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	for n in _OVERLAY_NAMES:
		if get_tree().current_scene.find_child(n, true, false) != null:
			return true
	return false

func _open_staging_info() -> void:
	if _any_panel_open():
		return

	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return

	var overlay := CanvasLayer.new()
	overlay.name = "MaltStagingPanel"
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 580)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -380
	panel.offset_top    = -290
	panel.offset_right  = 380
	panel.offset_bottom = 290
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "MALT STAGING AREA"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# ── Weighed-out batches (highlighted section) ──
	var wb = get_node_or_null("/root/WeighedBatches")
	if wb:
		var malt_list = wb.get_malt_list()
		if not malt_list.is_empty():
			var batch_title := Label.new()
			batch_title.text = "Weighed Out — Ready to Brew:"
			batch_title.add_theme_font_size_override("font_size", 15)
			batch_title.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
			vbox.add_child(batch_title)

			for b in malt_list:
				var row := HBoxContainer.new()
				vbox.add_child(row)

				var name_label := Label.new()
				name_label.text = "%s — weighed out x%d" % [b["name"], b["count"]]
				name_label.add_theme_font_size_override("font_size", 14)
				name_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6))
				name_label.custom_minimum_size = Vector2(300, 0)
				row.add_child(name_label)

				var acc_label := Label.new()
				acc_label.text = "(%.0f%% acc)" % (b["accuracy"] * 100.0)
				acc_label.add_theme_font_size_override("font_size", 13)
				acc_label.add_theme_color_override("font_color", Color(0.55, 0.8, 0.55))
				row.add_child(acc_label)

			var sep := HSeparator.new()
			vbox.add_child(sep)

	# ── What's stored, where, and how fresh ──
	var store = get_node("/root/MaltStorage")
	var subtitle := Label.new()
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(subtitle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	vbox.add_child(scroll)
	var list_vbox := VBoxContainer.new()
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(list_vbox)
	_fill_list(store, list_vbox, subtitle)

	# Silo status
	var fi = get_node_or_null("/root/FloorInventory")
	if fi != null and fi.total("malt_silo") > 0:
		var silo_label := Label.new()
		silo_label.text = "Malt Silo: INSTALLED — base malt weighs itself out!"
		silo_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
		vbox.add_child(silo_label)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func():
		overlay.queue_free()
	)
	vbox.add_child(close_btn)

	# A real menu (pauses the brewery): otherwise the pad's A on Close also fired
	# interact on the nearest station. B closes it (PadUI presses Close).
	overlay.ready.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.push())
	overlay.tree_exiting.connect(func():
		var ms = overlay.get_node_or_null("/root/MenuStack")
		if ms: ms.pop())
	get_tree().current_scene.add_child(overlay)

## One row per malt: its colour, how much, where it stands, how fresh, and its sealed bin.
func _fill_list(store: Node, box: VBoxContainer, head: Label) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	var p: Dictionary = store.plan()
	var used: int = p["pallets"].filter(func(x): return not x.is_empty()).size()
	head.text = "Pallets in use: %d of %d   ·   Rack slots: %d of %d   ·   Sealed bins: %d of %d\nA pallet holds 40 bags of one malt, 32 of two or 24 of three. The rack takes malts with up to 2 bags. Pale malt costs a beer 1 point from 28 days old and 2 from 56, dark malt less. Sealed malt stays fresh. More pallets, racks and bins: Build Mode, Place Gear." % [
		used, store.pallet_count(), p["rack"].size(), store.rack_count() * store.RACK_SLOTS, store.sealed().size(), store.bin_count()]
	var vars: Array = store.grain_vars().filter(func(v): return store.bagged_lbs(v) > 0.05)
	vars.sort_custom(func(a, b): return store.bagged_lbs(a) > store.bagged_lbs(b))
	for v: String in vars:
		var lbs: float = store.bagged_lbs(v)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)
		var dot := ColorRect.new()
		dot.color = MaltStorageArt.malt_colour(v)
		dot.custom_minimum_size = Vector2(14, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var bags := int(floor(lbs / 50.0))
		var part := _loose_to_fraction(fmod(lbs, 50.0))
		var amount := "%d lb" % int(round(lbs))
		if bags > 0 or part != "":
			amount = "%s bag%s (%s)" % [("%d %s" % [bags, part]).strip_edges() if bags > 0 else part, "" if bags <= 1 and (bags == 0 or part == "") else "s", amount]
		var fresh: String = store.freshness(v)
		for cell in [[SiloManager.grain_display(v), 150], [amount, 150], [store.where(v, p), 190], [fresh, 90]]:
			var l := Label.new()
			l.text = cell[0]
			l.custom_minimum_size = Vector2(cell[1], 0)
			l.clip_text = true
			l.add_theme_font_size_override("font_size", 13)
			row.add_child(l)
			if cell[0] == fresh and fresh != "Fresh":
				l.add_theme_color_override("font_color", Color(1.0, 0.72, 0.30))
		if store.bin_count() > 0:
			var on: bool = store.is_sealed(v)
			var b := Button.new()
			b.text = "Unseal" if on else "Seal"
			b.disabled = not on and store.sealed().size() >= store.bin_count()
			b.pressed.connect(func():
				var at := row.get_index()
				store.set_sealed(v, not on)
				_fill_list(store, box, head)
				var again := box.get_child(at).get_child(-1) as Button
				if again and not again.disabled:
					again.grab_focus())
			row.add_child(b)

## Convert loose lbs (remainder after full 50 lb bags) to the nearest
## fraction label: ¼, ½, ¾. Returns "" if under ~6 lbs (negligible).
static func _loose_to_fraction(loose_lbs: float) -> String:
	if loose_lbs < 6.25:
		return ""  # less than an eighth, basically empty
	# Round to nearest quarter-bag (12.5 lbs)
	# ¼ bag = 12.5 lbs, ½ bag = 25 lbs, ¾ bag = 37.5 lbs
	var quarters = int(round(loose_lbs / 12.5))
	match quarters:
		1: return "¼"
		2: return "½"
		3: return "¾"
		4: return "1"  # basically a full bag
		_: return ""
