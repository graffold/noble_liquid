# horizontal_stack_picker.gd
# Top / Middle / Bottom picker for a stacked horizontal-tank column.
# Clicking any tank in a stack of 2+ opens this popup so the player can pick
# any occupied tier without walking around or always hitting the floor tank.
class_name HorizontalStackPicker
extends RefCounted

const MENU_NAME := "HorizontalStackPicker"
const MAX_STACK := 3

## Tier name for stack index `idx` of `count` tanks (0 = floor).
## 1-high: Bottom. 2-high: Bottom / Top. 3-high: Bottom / Middle / Top.
static func tier_name(idx: int, count: int) -> String:
	if count <= 1:
		return "Bottom"
	if idx <= 0:
		return "Bottom"
	if idx >= count - 1:
		return "Top"
	return "Middle"

## Occupied tiers only, listed Top → Bottom so the rack reads like the stack.
static func occupied_tiers(members: Array) -> Array:
	var out: Array = []
	var count: int = members.size()
	for i in range(count - 1, -1, -1):
		var tank = members[i]
		if tank == null or not is_instance_valid(tank):
			continue
		out.append({
			"index": i,
			"tier": tier_name(i, count),
			"tank": tank,
			"label": tank_status_label(tank, i, count),
		})
	return out

## "Top · FV 3 · Pale Ale · Fermenting · 15.0 BBL" (empty tanks skip beer/fill).
static func tank_status_label(tank, idx: int, count: int) -> String:
	var tier := tier_name(idx, count)
	var name := str(tank.get_display_name()) if tank.has_method("get_display_name") else str(tank.name)
	var beer := ""
	if "recipe_name" in tank:
		beer = str(tank.recipe_name)
	var stage := _stage_name(tank)
	var fill := ""
	if "current_bbl" in tank and "capacity_bbl" in tank:
		var cur := float(tank.current_bbl)
		if cur > 0.05:
			fill = "%.1f BBL" % cur
	var bits: PackedStringArray = [tier, name]
	if beer != "":
		bits.append(beer)
	if stage != "":
		bits.append(stage)
	if fill != "":
		bits.append(fill)
	return " · ".join(bits)

static func _stage_name(tank) -> String:
	if tank == null or not ("state" in tank):
		return ""
	var st: int = int(tank.state)
	# FermentorTank.FermentorState
	match st:
		0:
			return "Empty" if (not ("is_clean" in tank) or bool(tank.is_clean)) else "Dirty"
		1:
			return "Fermenting"
		2:
			return "Diacetyl rest"
		3:
			return "Cold crash"
		4:
			return "Conditioning"
		5:
			return "Ready"
		6:
			return "Cleaning"
		7:
			return "Filtering"
	return ""

## Open the picker for `tank`'s stack. Returns true if a picker was shown.
static func open_for_tank(tank) -> bool:
	if tank == null or not is_instance_valid(tank):
		return false
	if not tank.has_method("stack_members"):
		return false
	var members: Array = tank.stack_members()
	if members.size() <= 1:
		return false
	_show(tank, members)
	return true

static func _show(anchor, members: Array) -> void:
	var tree: SceneTree = anchor.get_tree()
	if tree == null:
		return
	var scene = tree.current_scene
	if scene != null and scene.find_child(MENU_NAME, true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = MENU_NAME
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS

	var ms = tree.root.get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_close(layer)
	)
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -190
	panel.offset_top = -120
	panel.offset_right = 190
	panel.offset_bottom = 120
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Stacked tanks"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Pick Top, Middle, or Bottom:"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)

	for entry in occupied_tiers(members):
		var btn := Button.new()
		btn.text = str(entry["label"])
		btn.custom_minimum_size = Vector2(0, 40)
		var captured = entry["tank"]
		btn.pressed.connect(func() -> void:
			_close(layer)
			_open_tank_menu(captured)
		)
		vbox.add_child(btn)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 32)
	cancel.pressed.connect(func() -> void: _close(layer))
	vbox.add_child(cancel)

	tree.root.add_child(layer)

static func _open_tank_menu(tank) -> void:
	if tank == null or not is_instance_valid(tank):
		return
	for c in tank.get_children():
		if c.has_method("_open_tank_menu"):
			c._open_tank_menu()
			return

static func _close(layer: CanvasLayer) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	var ms = layer.get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	layer.queue_free()
