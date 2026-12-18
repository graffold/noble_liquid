# hop_staging_interaction.gd
# Attach to an Area2D placed over the Hop Staging Area inside Cold Storage.
# Shows the player's hop inventory when interacted with.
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
			vim.register(self, self, "Hop Staging")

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
	# Use / Move (+ rotate with R / pad Y while moving) / Close — the hop shelf is a
	# movable, rotatable fixture like the hop scale.
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Hop Storage", Callable(self, "_open_staging_info"))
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
	overlay.name = "HopStagingPanel"
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 420)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -230
	panel.offset_top    = -210
	panel.offset_right  = 230
	panel.offset_bottom = 210
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "HOP STAGING — Cold Storage"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# ── Weighed-out batches (highlighted section) ──
	var wb = get_node_or_null("/root/WeighedBatches")
	if wb:
		var hop_list = wb.get_hop_list()
		if not hop_list.is_empty():
			var batch_title := Label.new()
			batch_title.text = "Weighed Out — Ready to Brew:"
			batch_title.add_theme_font_size_override("font_size", 15)
			batch_title.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
			vbox.add_child(batch_title)

			for b in hop_list:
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

	var subtitle := Label.new()
	subtitle.text = "Hop inventory (11 lb bags):"
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.55, 0.7, 0.65))
	vbox.add_child(subtitle)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(list_vbox)

	# Grouped by ideal season (Spring→Summer→Fall→Winter), alphabetical within;
	# only hops actually in stock are shown, under their season header.
	for group in HopDatabase.hops_grouped_by_season():
		var in_stock: Array = []
		for hop in group["hops"]:
			if hop.inventory_var == "":
				continue
			var oz = inv.get(hop.inventory_var)
			if oz == null or oz <= 0.0:
				continue
			in_stock.append({"hop": hop, "oz": oz})
		if in_stock.is_empty():
			continue

		var header := Label.new()
		header.text = "—  %s  —" % group["name"]
		header.add_theme_color_override("font_color", Color(0.7, 0.82, 0.6))
		list_vbox.add_child(header)

		for entry in in_stock:
			var hop = entry["hop"]
			var oz: float = entry["oz"]
			var lbs_val: float = oz / 16.0
			var bags_full: int = int(floor(lbs_val / 11.0))
			var remainder_lbs: float = fmod(lbs_val, 11.0)

			var row := HBoxContainer.new()
			list_vbox.add_child(row)

			var name_label := Label.new()
			name_label.text = hop.display_name
			name_label.custom_minimum_size = Vector2(160, 0)
			row.add_child(name_label)

			var amount_label := Label.new()
			if remainder_lbs < 0.01:
				amount_label.text = "%.1f lbs (%d bags)" % [lbs_val, bags_full]
			elif bags_full > 0:
				amount_label.text = "%.1f lbs (%d bags + %.1f lbs)" % [lbs_val, bags_full, remainder_lbs]
			else:
				amount_label.text = "%.1f lbs (partial bag)" % lbs_val
			amount_label.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
			row.add_child(amount_label)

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
