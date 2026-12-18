# parts_connection_menu.gd — Full-screen UI for building pathways with parts
# Player flow:
#   1. See all available parts with inventory counts
#   2. Pick a part (T, Sight Glass, Elbow, Valve, Keg Coupler, Hose)
#   3. For each port on the part, choose what to connect it to:
#      - A vessel valve (FMT, BBT, etc.)
#      - Another placed part's open port
#      - Leave empty (connect later)
#   4. Confirm — part is placed and connected, removed from inventory
#
# Access: from the Brewer's Desk computer, or a future "Parts" button in the cellar HUD.
extends CanvasLayer
class_name PartsConnectionMenu

signal part_placed(part_key: String, connections: Array)
signal menu_closed()

## The vessel/tank this menu was opened from (if any).
## When set, Port A of any placed part auto-connects to this vessel.
var source_vessel: Node = null
var source_vessel_label: String = ""

## Currently selected part definition
var _selected_part: PartsDatabase.PartDef = null

## Port assignments: Array of { "target_type": String, "target_ref": Node or null, "label": String }
## target_type: "none", "vessel_valve", "placed_part", "keg"
var _port_assignments: Array = []

## UI references
var _parts_list_container: VBoxContainer = null
var _detail_panel: VBoxContainer = null
var _port_config_panel: VBoxContainer = null
var _confirm_btn: Button = null

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED

func open() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	_build_ui()

## Open the menu pre-linked to a specific vessel.
## Port A of the next placed part will auto-connect to this vessel.
func open_for_vessel(vessel: Node, vessel_label: String) -> void:
	source_vessel = vessel
	source_vessel_label = vessel_label
	open()

func _build_ui() -> void:
	# Dim background
	var bg := ColorRect.new()
	bg.name = "DimBG"
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Main panel
	var main_panel := PanelContainer.new()
	main_panel.name = "MainPanel"
	main_panel.custom_minimum_size = Vector2(750, 550)
	main_panel.anchor_left = 0.5
	main_panel.anchor_top = 0.5
	main_panel.anchor_right = 0.5
	main_panel.anchor_bottom = 0.5
	main_panel.offset_left = -375
	main_panel.offset_top = -275
	main_panel.offset_right = 375
	main_panel.offset_bottom = 275
	add_child(main_panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 8)
	main_panel.add_child(outer_vbox)

	# ── Title ──
	var title := Label.new()
	title.text = "Parts Connection"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(title)

	var subtitle := Label.new()
	if source_vessel != null and source_vessel_label != "":
		subtitle.text = "Building from: %s" % source_vessel_label
		subtitle.add_theme_color_override("font_color", Color(0.5, 0.75, 0.55))
	else:
		subtitle.text = "Build pathways — connect parts to vessels and each other"
		subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.50))
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer_vbox.add_child(subtitle)

	outer_vbox.add_child(HSeparator.new())

	# ── Two-column layout ──
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 12)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_vbox.add_child(columns)

	# Left column: parts list
	var left_col := VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(260, 0)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(left_col)

	var parts_title := Label.new()
	parts_title.text = "Available Parts"
	parts_title.add_theme_font_size_override("font_size", 16)
	left_col.add_child(parts_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 360)
	left_col.add_child(scroll)

	_parts_list_container = VBoxContainer.new()
	_parts_list_container.add_theme_constant_override("separation", 4)
	scroll.add_child(_parts_list_container)

	# Vertical separator
	columns.add_child(VSeparator.new())

	# Right column: part details + port config
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	columns.add_child(right_col)

	_detail_panel = VBoxContainer.new()
	_detail_panel.add_theme_constant_override("separation", 6)
	right_col.add_child(_detail_panel)

	_port_config_panel = VBoxContainer.new()
	_port_config_panel.add_theme_constant_override("separation", 6)
	right_col.add_child(_port_config_panel)

	# ── Bottom buttons ──
	outer_vbox.add_child(HSeparator.new())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	outer_vbox.add_child(btn_row)

	# Craft button (if materials available)
	var craft_btn := Button.new()
	craft_btn.name = "CraftBtn"
	craft_btn.text = "Craft Selected"
	craft_btn.custom_minimum_size = Vector2(130, 36)
	craft_btn.disabled = true
	craft_btn.pressed.connect(_on_craft_pressed)
	btn_row.add_child(craft_btn)

	# Buy button
	var buy_btn := Button.new()
	buy_btn.name = "BuyBtn"
	buy_btn.text = "Buy Selected"
	buy_btn.custom_minimum_size = Vector2(130, 36)
	buy_btn.disabled = true
	buy_btn.pressed.connect(_on_buy_pressed)
	btn_row.add_child(buy_btn)

	# Place/Connect button
	_confirm_btn = Button.new()
	_confirm_btn.name = "ConfirmBtn"
	_confirm_btn.text = "Place Part"
	_confirm_btn.custom_minimum_size = Vector2(130, 36)
	_confirm_btn.disabled = true
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	btn_row.add_child(_confirm_btn)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(100, 36)
	close_btn.pressed.connect(_close)
	btn_row.add_child(close_btn)

	# Populate the parts list
	_populate_parts_list()

	# Show empty detail panel
	_show_empty_detail()

func _populate_parts_list() -> void:
	# Clear existing
	for child in _parts_list_container.get_children():
		child.queue_free()

	var pi = get_node_or_null("/root/PartsInventory")

	for part in PartsDatabase.all_parts():
		var count: int = 0
		if pi:
			count = pi.get_count(part.inventory_key)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 40)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

		# Part name + count + type icon
		var type_icon: String
		match part.part_type:
			PartsDatabase.PartType.T_FITTING:       type_icon = "T"
			PartsDatabase.PartType.CROSS_FITTING:    type_icon = "+"
			PartsDatabase.PartType.SIGHT_GLASS:      type_icon = "SG"
			PartsDatabase.PartType.ELBOW_90:          type_icon = "90"
			PartsDatabase.PartType.KEG_COUPLER:       type_icon = "KC"
			PartsDatabase.PartType.BUTTERFLY_VALVE:   type_icon = "BV"
			PartsDatabase.PartType.BREW_HOSE:         type_icon = "BH"
			PartsDatabase.PartType.DRAIN_HOSE:        type_icon = "DH"
			PartsDatabase.PartType.PIPE_3FT:          type_icon = "P3"
			PartsDatabase.PartType.PIPE_6FT:          type_icon = "P6"
			PartsDatabase.PartType.PIPE_9FT:          type_icon = "P9"
			PartsDatabase.PartType.MANIFOLD_4:        type_icon = "M4"
			_: type_icon = "?"

		btn.text = "[%s]  %s  (x%d)" % [type_icon, part.display_name, count]

		if count > 0:
			btn.add_theme_color_override("font_color", Color(0.9, 0.88, 0.80))
		else:
			btn.add_theme_color_override("font_color", Color(0.55, 0.50, 0.45))

		var captured_part = part
		btn.pressed.connect(func(): _select_part(captured_part))
		_parts_list_container.add_child(btn)

func _select_part(part: PartsDatabase.PartDef) -> void:
	_selected_part = part

	# Initialize port assignments
	_port_assignments.clear()
	for i in range(part.port_count):
		var label = part.port_labels[i] if i < part.port_labels.size() else "Port %d" % (i + 1)
		_port_assignments.append({
			"target_type": "none",
			"target_ref": null,
			"label": label,
		})

	# Auto-assign Port A to the source vessel if we were opened from one
	if source_vessel != null and _port_assignments.size() > 0:
		_port_assignments[0]["target_type"] = "vessel_valve"
		_port_assignments[0]["target_ref"] = source_vessel

	_show_part_detail()
	_show_port_config()
	_update_buttons()

func _show_empty_detail() -> void:
	for child in _detail_panel.get_children():
		child.queue_free()
	for child in _port_config_panel.get_children():
		child.queue_free()

	var hint := Label.new()
	hint.text = "Select a part from the list\nto see details and configure connections."
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.55, 0.52, 0.45))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_panel.add_child(hint)

func _show_part_detail() -> void:
	for child in _detail_panel.get_children():
		child.queue_free()

	if _selected_part == null:
		return

	var part = _selected_part

	# Part name
	var name_label := Label.new()
	name_label.text = part.display_name
	name_label.add_theme_font_size_override("font_size", 18)
	_detail_panel.add_child(name_label)

	# Description
	var desc_label := Label.new()
	desc_label.text = part.description
	desc_label.add_theme_font_size_override("font_size", 12)
	desc_label.add_theme_color_override("font_color", Color(0.7, 0.68, 0.6))
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(desc_label)

	# Info row
	var pi = get_node_or_null("/root/PartsInventory")
	var count = pi.get_count(part.inventory_key) if pi else 0

	var info := Label.new()
	info.text = "In Stock: %d  |  Ports: %d  |  Buy: $%d" % [count, part.port_count, part.buy_price]
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.6, 0.75, 0.5) if count > 0 else Color(0.75, 0.45, 0.35))
	_detail_panel.add_child(info)

	# Crafting recipe
	if not part.craft_recipe.is_empty():
		var recipe_label := Label.new()
		var recipe_parts: Array = []
		for mat_key in part.craft_recipe:
			recipe_parts.append("%dx %s" % [part.craft_recipe[mat_key], mat_key])
		recipe_label.text = "Craft: %s" % ", ".join(recipe_parts)
		recipe_label.add_theme_font_size_override("font_size", 11)
		recipe_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.50))
		_detail_panel.add_child(recipe_label)

	_detail_panel.add_child(HSeparator.new())

func _show_port_config() -> void:
	for child in _port_config_panel.get_children():
		child.queue_free()

	if _selected_part == null:
		return

	var ports_title := Label.new()
	ports_title.text = "Port Connections"
	ports_title.add_theme_font_size_override("font_size", 15)
	_port_config_panel.add_child(ports_title)

	for i in range(_port_assignments.size()):
		var assignment = _port_assignments[i]

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_port_config_panel.add_child(row)

		# Port label
		var port_label := Label.new()
		port_label.text = assignment["label"] + ":"
		port_label.add_theme_font_size_override("font_size", 13)
		port_label.custom_minimum_size = Vector2(120, 0)
		row.add_child(port_label)

		# Connection target dropdown
		var dropdown := OptionButton.new()
		dropdown.custom_minimum_size = Vector2(220, 32)
		dropdown.add_item("(not connected)", 0)

		# Add available vessels
		var vessel_idx: int = 1
		var vessels = _get_available_vessels()
		for vessel_info in vessels:
			dropdown.add_item(vessel_info["label"], vessel_idx)
			vessel_idx += 1

		# Add available part ports
		var placed_parts = _get_available_part_ports()
		for pp in placed_parts:
			dropdown.add_item(pp["label"], vessel_idx)
			vessel_idx += 1

		# Set current selection — find matching vessel if pre-assigned
		dropdown.selected = 0
		if assignment["target_type"] == "vessel_valve" and assignment["target_ref"] != null:
			for v_idx in range(vessels.size()):
				if vessels[v_idx]["node"] == assignment["target_ref"]:
					dropdown.selected = v_idx + 1  # +1 because index 0 is "(not connected)"
					break
			# If source vessel not found in the list (shouldn't happen), fallback
			if dropdown.selected == 0 and source_vessel != null and assignment["target_ref"] == source_vessel:
				dropdown.add_item(source_vessel_label, vessel_idx)
				dropdown.selected = dropdown.item_count - 1

		var captured_i = i
		dropdown.item_selected.connect(func(idx: int):
			_on_port_target_changed(captured_i, idx, vessels, placed_parts)
		)
		row.add_child(dropdown)

func _on_port_target_changed(port_index: int, selected_idx: int,
		vessels: Array, placed_parts: Array) -> void:
	if selected_idx == 0:
		# Not connected
		_port_assignments[port_index]["target_type"] = "none"
		_port_assignments[port_index]["target_ref"] = null
	elif selected_idx <= vessels.size():
		# Vessel valve
		var vessel_info = vessels[selected_idx - 1]
		_port_assignments[port_index]["target_type"] = "vessel_valve"
		_port_assignments[port_index]["target_ref"] = vessel_info["node"]
	else:
		# Placed part port
		var pp_idx = selected_idx - vessels.size() - 1
		if pp_idx < placed_parts.size():
			var pp = placed_parts[pp_idx]
			_port_assignments[port_index]["target_type"] = "placed_part"
			_port_assignments[port_index]["target_ref"] = pp["part"]

	_update_buttons()

## Get all available vessel valves (FMTs, BBTs, vessels with output valves)
func _get_available_vessels() -> Array:
	var result: Array = []
	var scene = get_tree().current_scene
	if scene == null:
		return result

	# Fermentors
	for node in get_tree().get_nodes_in_group("fermentor_tanks"):
		if is_instance_valid(node):
			var label = "FMT #%d" % node.tank_id if node.has_method("clean") else node.name
			result.append({
				"label": label,
				"node": node,
				"type": "fermentor",
			})

	# Bright tanks
	for node in get_tree().get_nodes_in_group("bright_tanks"):
		if is_instance_valid(node):
			var label = "BT #%d" % node.tank_id if node.has_method("tap") else node.name
			result.append({
				"label": label,
				"node": node,
				"type": "bright_tank",
			})

	# Yeast kegs
	for node in get_tree().get_nodes_in_group("yeast_kegs"):
		if is_instance_valid(node) and node is YeastKeg:
			result.append({
				"label": "Yeast Keg #%d" % node.keg_id,
				"node": node,
				"type": "yeast_keg",
			})

	# Hot-side vessels with output valves
	for node in get_tree().get_nodes_in_group("vessels"):
		if is_instance_valid(node) and node is Vessel and node.has_output_valve:
			result.append({
				"label": "%s (output)" % node.vessel_key.capitalize(),
				"node": node,
				"type": "vessel",
			})

	return result

## Get all placed parts with unoccupied ports
func _get_available_part_ports() -> Array:
	var result: Array = []

	for node in get_tree().get_nodes_in_group("connectable_parts"):
		if not is_instance_valid(node) or not (node is ConnectablePart):
			continue
		var part_node: ConnectablePart = node as ConnectablePart
		var part_def = PartsDatabase.get_part_by_key(part_node.part_key)
		if part_def == null:
			continue

		for i in range(part_node.ports.size()):
			if not part_node.ports[i]["is_occupied"]:
				var port_label = part_def.port_labels[i] if i < part_def.port_labels.size() else "Port %d" % i
				result.append({
					"label": "%s — %s" % [part_def.display_name, port_label],
					"part": part_node,
					"port_index": i,
				})

	return result

func _update_buttons() -> void:
	if _selected_part == null:
		_confirm_btn.disabled = true
		return

	var pi = get_node_or_null("/root/PartsInventory")
	var has_part = pi != null and pi.has_part(_selected_part.inventory_key)

	# Place button: enabled if we have the part in stock
	_confirm_btn.disabled = not has_part
	_confirm_btn.text = "Place Part" if has_part else "Out of Stock"

	# Craft button
	var craft_btn = get_node_or_null("MainPanel/CraftBtn")
	# (simplified — the button is in a nested path, we'll find it by name)
	var ci = get_node_or_null("/root/CraftingInventory")
	for child in _find_buttons_recursive(self):
		if child.name == "CraftBtn":
			child.disabled = not PartsDatabase.can_craft(_selected_part.inventory_key, ci) if ci else true
		elif child.name == "BuyBtn":
			var em = get_node_or_null("/root/EconomyManager")
			var can_afford = em != null and em.money >= _selected_part.buy_price if em else false
			child.disabled = not can_afford

func _find_buttons_recursive(node: Node) -> Array:
	var result: Array = []
	for child in node.get_children():
		if child is Button:
			result.append(child)
		result.append_array(_find_buttons_recursive(child))
	return result

func _on_craft_pressed() -> void:
	if _selected_part == null:
		return
	var ci = get_node_or_null("/root/CraftingInventory")
	var pi = get_node_or_null("/root/PartsInventory")
	if ci and pi:
		if PartsDatabase.craft_part(_selected_part.inventory_key, ci, pi):
			print("[PartsConnectionMenu] Crafted: %s" % _selected_part.display_name)
			_populate_parts_list()
			_show_part_detail()
			_update_buttons()

func _on_buy_pressed() -> void:
	if _selected_part == null:
		return
	var em = get_node_or_null("/root/EconomyManager")
	var pi = get_node_or_null("/root/PartsInventory")
	if em and pi:
		if em.money >= _selected_part.buy_price:
			em.money -= _selected_part.buy_price
			pi.add(_selected_part.inventory_key)
			print("[PartsConnectionMenu] Bought: %s for $%d" % [_selected_part.display_name, _selected_part.buy_price])
			_populate_parts_list()
			_show_part_detail()
			_update_buttons()

func _on_confirm_pressed() -> void:
	if _selected_part == null:
		return

	var pi = get_node_or_null("/root/PartsInventory")
	if pi == null or not pi.has_part(_selected_part.inventory_key):
		return

	# Remove from inventory
	pi.remove(_selected_part.inventory_key)

	# Spawn the part in the world
	var part_node: ConnectablePart = _create_part_node(_selected_part)
	if part_node == null:
		pi.add(_selected_part.inventory_key)  # refund
		return

	# Position near the player
	var player = get_tree().current_scene.find_child("Player", true, false)
	if player and player is Node2D:
		part_node.global_position = (player as Node2D).global_position + Vector2(40, 0)
	else:
		part_node.global_position = Vector2(400, 300)

	get_tree().current_scene.add_child(part_node)

	# Connect ports based on assignments
	for i in range(_port_assignments.size()):
		var assignment = _port_assignments[i]
		if assignment["target_type"] == "placed_part" and assignment["target_ref"] != null:
			var target_part = assignment["target_ref"] as ConnectablePart
			# Find first open port on target
			for j in range(target_part.ports.size()):
				if not target_part.ports[j]["is_occupied"]:
					part_node.connect_port(i, target_part, j)
					break

	part_placed.emit(_selected_part.inventory_key, _port_assignments)
	print("[PartsConnectionMenu] Placed: %s" % _selected_part.display_name)

	# Refresh UI
	_populate_parts_list()
	_show_part_detail()
	_update_buttons()

func _create_part_node(part_def: PartsDatabase.PartDef) -> ConnectablePart:
	match part_def.part_type:
		PartsDatabase.PartType.T_FITTING:
			var node = TFitting.new()
			node.name = "TFitting_%d" % randi()
			return node
		PartsDatabase.PartType.SIGHT_GLASS:
			var node = SightGlassPart.new()
			node.name = "SightGlass_%d" % randi()
			return node
		PartsDatabase.PartType.ELBOW_90:
			var node = ElbowPart.new()
			node.name = "Elbow_%d" % randi()
			return node
		PartsDatabase.PartType.KEG_COUPLER:
			var node = KegCoupler.new()
			node.name = "KegCoupler_%d" % randi()
			return node
		PartsDatabase.PartType.BUTTERFLY_VALVE:
			var node = InlineValve.new()
			node.name = "InlineValve_%d" % randi()
			return node
		PartsDatabase.PartType.BREW_HOSE:
			# Brew hoses use the existing hose drag system
			# This is a simplified placement — full drag happens in-world
			var node = ConnectablePart.new()
			node.part_key = "brew_hose"
			node.name = "BrewHose_%d" % randi()
			return node
		PartsDatabase.PartType.CROSS_FITTING:
			var node = CrossFitting.new()
			node.name = "CrossFitting_%d" % randi()
			return node
		PartsDatabase.PartType.PIPE_3FT, PartsDatabase.PartType.PIPE_6FT, PartsDatabase.PartType.PIPE_9FT:
			var node = PipePart.new()
			node.part_key = part_def.inventory_key
			node.name = "Pipe_%s_%d" % [part_def.inventory_key, randi()]
			return node
		PartsDatabase.PartType.MANIFOLD_4:
			var node = ManifoldPart.new()
			node.part_key = part_def.inventory_key
			node.name = "Manifold_%s_%d" % [part_def.inventory_key, randi()]
			return node
	return null

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	menu_closed.emit()
	queue_free()
