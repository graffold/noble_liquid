# glass_storage_menu.gd
# Glass Storage panel shown when the player interacts with the cabinet
# behind the bar. Lists every glassware type from FloorItemsDatabase with
# the current count in FloorInventory.
#
# Designs: at game start only Shaker Pint is stocked (seeded in
# FloorInventory). All other glasses show as "0 — not yet available" so
# the player can see what they'll unlock later.
extends CanvasLayer

var close_button: Button
var list: ItemList
var detail_label: Label
var rule_label: Label
var rule_reminder: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()
	_refresh_list()
	var fi = get_node_or_null("/root/FloorInventory")
	if fi: fi.changed.connect(_refresh_list)
	MenuStack.focus_first_control(self)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.06, 0.04, 1.0)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var frame := PanelContainer.new()
	frame.anchor_left = 0.5; frame.anchor_top = 0.5
	frame.anchor_right = 0.5; frame.anchor_bottom = 0.5
	frame.offset_left   = -360
	frame.offset_top    = -260
	frame.offset_right  = 360
	frame.offset_bottom = 260
	add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	frame.add_child(vbox)

	# --- Header ---
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := Label.new()
	title.text = "GLASS STORAGE"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	close_button = Button.new()
	close_button.text = "X  Close"
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	var note := Label.new()
	note.text = "Glassware behind the bar. You start with Shaker Pint + Nonic Pint (stackable — pack tight on the rack) and Pilsner (shaped — takes more room). Grow your brewery to unlock more."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(680, 0)
	note.add_theme_color_override("font_color", Color(0.8, 0.75, 0.55))
	vbox.add_child(note)

	# --- Seating/Glassware Rule ---
	var rule_panel := PanelContainer.new()
	rule_panel.custom_minimum_size = Vector2(680, 0)
	vbox.add_child(rule_panel)

	var rule_vbox := VBoxContainer.new()
	rule_vbox.add_theme_constant_override("separation", 4)
	rule_panel.add_child(rule_vbox)

	rule_reminder = Label.new()
	rule_reminder.text = "RULE — Every seat in the taproom needs at least 2 pint glasses. Before placing a new table, bench, stool, or chair, make sure you have enough Shaker/Nonic Pints in storage."
	rule_reminder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule_reminder.custom_minimum_size = Vector2(660, 0)
	rule_reminder.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	rule_vbox.add_child(rule_reminder)

	rule_label = Label.new()
	rule_label.text = ""
	rule_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rule_label.custom_minimum_size = Vector2(660, 0)
	rule_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.7))
	rule_vbox.add_child(rule_label)

	# --- List + Detail ---
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	vbox.add_child(body)

	list = ItemList.new()
	list.custom_minimum_size = Vector2(360, 360)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_selected.connect(_on_item_selected)
	body.add_child(list)

	detail_label = Label.new()
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.custom_minimum_size = Vector2(300, 0)
	detail_label.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	body.add_child(detail_label)


func _refresh_list() -> void:
	if list == null: return
	list.clear()
	var fi = get_node_or_null("/root/FloorInventory")
	# Update the rule status line with the current seats/glasses ratio.
	if rule_label and fi:
		rule_label.text = fi.rule_status_text()
		# Color it green when satisfied, warm yellow/red when short.
		if fi.pint_glass_shortage() > 0:
			rule_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		else:
			rule_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.7))
	for g in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
		var stored = fi.in_storage(g.inventory_var) if fi else 0
		var placed = fi.placed(g.inventory_var) if fi else 0
		var total  = stored + placed
		var kind: String = "stacks" if g.stackable else "shaped"
		var line: String
		if total > 0:
			line = "%s [%s]  —  %d in storage, %d placed" % [g.display_name, kind, stored, placed]
		else:
			line = "%s [%s]  —  (not yet available)" % [g.display_name, kind]
		list.add_item(line)
		# Gray out the unavailable ones.
		if total == 0:
			list.set_item_custom_fg_color(list.item_count - 1, Color(0.55, 0.5, 0.45))


func _on_item_selected(index: int) -> void:
	var glasses = FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE)
	if index < 0 or index >= glasses.size(): return
	var g: FloorItemsDatabase.Item = glasses[index]
	var fi = get_node_or_null("/root/FloorInventory")
	var stored = fi.in_storage(g.inventory_var) if fi else 0
	var placed = fi.placed(g.inventory_var) if fi else 0
	var status := "Available" if (stored + placed) > 0 else "Not yet available — craft or purchase to unlock."
	detail_label.text = "%s\n\n%s\n\nIn storage: %d\nPlaced: %d\n\n%s" % [
		g.display_name, g.notes, stored, placed, status,
	]


func _on_close_pressed() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	queue_free()
