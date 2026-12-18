# glass_staging_area.gd — The bar's glass rack, shared by ALL taps.
#
# The player stocks it from the main Glass Storage cabinet; every tap pulls clean
# glasses FROM this rack when pouring. The actual counts live in
# FloorInventory.glass_staging[area_id] (so they save with the rest of inventory)
# — this node is the anchor + the stocking menu.
extends Area2D
class_name GlassStagingArea

## Which staging rack this is. A single "area1" rack now feeds all taps.
@export var area_id: String = "area1"

func _ready() -> void:
	add_to_group("glass_staging")
	input_pickable = true
	# CLICK-only: the neighbouring tap owns [E] (for pouring), so we don't register
	# with the VesselInteractionManager — the player CLICKS this spot to stock it.
	input_event.connect(_on_input_event)
	add_to_group("pad_y_target")   # pad Y stocks it

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_stock_menu()

# ─── Pour-side API (called by the tap handle) ────────────────────────────────

## Clean glasses available to pour — read straight from Glass Storage (cabinet +
## your hand-blown stock) so anything you own or blow can be poured immediately,
## no staging step required.
func glass_options() -> Array:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null:
		return []
	var out: Array = []
	for it in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
		var n: int = int(fi.in_storage(it.inventory_var))
		if n > 0:
			out.append({"var": it.inventory_var, "name": it.display_name, "count": n})
		var bkey: String = "blown:" + it.inventory_var
		var bn: int = int(fi.in_storage(bkey))
		if bn > 0:
			out.append({"var": bkey, "name": it.display_name + " (yours)", "count": bn})
	return out

## Take one clean glass of this type from storage (a pint was poured).
func take_glass(glass_var: String) -> bool:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null:
		return false
	return fi.take_clean_glass(glass_var)

# ─── Stocking menu ───────────────────────────────────────────────────────────

func _open_stock_menu() -> void:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var layer := CanvasLayer.new()
	layer.name = "GlassStagingMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.85)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 380)
	panel.anchor_left = 0.5; panel.anchor_top = 0.5
	panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_top = -190
	panel.offset_right = 260; panel.offset_bottom = 190
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Glasses on Hand"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Every glass you own or blow pours straight from storage — no stocking needed."
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	vbox.add_child(subtitle)

	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 230)
	vbox.add_child(scroll)

	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.add_theme_constant_override("separation", 4)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)

	_rebuild_rows(rows, fi)

	vbox.add_child(HSeparator.new())
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(100, 36)
	close_btn.pressed.connect(func(): _close_menu(layer))
	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	close_row.add_child(close_btn)
	vbox.add_child(close_row)

	dim.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed:
			_close_menu(layer))

	get_tree().current_scene.add_child(layer)

## Read-only list of every glass the player owns (cabinet + hand-blown) — all of
## them are ready to pour straight from storage.
func _rebuild_rows(rows: VBoxContainer, fi) -> void:
	for c in rows.get_children():
		c.queue_free()

	var any := false
	for it in FloorItemsDatabase.items_in_category(FloorItemsDatabase.Category.GLASSWARE):
		var gv: String = it.inventory_var
		var cab: int = int(fi.in_storage(gv))
		if cab > 0:
			any = true
			_add_glass_row(rows, it.display_name, cab, Color(0.85, 0.82, 0.65))
		var bn: int = int(fi.in_storage("blown:" + gv))
		if bn > 0:
			any = true
			_add_glass_row(rows, "%s  (yours)" % it.display_name, bn, Color(0.65, 0.85, 1.0))

	if not any:
		var empty := Label.new()
		empty.text = "No glasses owned yet. Buy some in Glass Storage, or blow your own."
		empty.add_theme_color_override("font_color", Color(0.7, 0.6, 0.5))
		rows.add_child(empty)

func _add_glass_row(rows: VBoxContainer, display: String, count: int, name_color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var name_lbl := Label.new()
	name_lbl.text = display
	name_lbl.custom_minimum_size = Vector2(280, 0)
	name_lbl.add_theme_color_override("font_color", name_color)
	row.add_child(name_lbl)

	var count_lbl := Label.new()
	count_lbl.text = "×%d  ·  ready to pour" % count
	count_lbl.add_theme_color_override("font_color", Color(0.7, 0.9, 0.7))
	row.add_child(count_lbl)

	rows.add_child(row)

func _close_menu(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	if is_instance_valid(layer):
		layer.queue_free()

## Pad Y (PadUI._use_y_target): open the stocking menu when standing near it
## (the neighbouring tap owns A / E).
func pad_y_range() -> float:
	return 90.0

func pad_y_use() -> void:
	_open_stock_menu()
