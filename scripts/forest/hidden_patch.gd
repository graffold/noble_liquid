# hidden_patch.gd — a secret plot in the forest (Area2D, spawned by
# forest_scene_controller.gd at MoonshineState.PATCH_POSITIONS[patch_index]).
#
# Off the books: whatever grows here never shows on the farm's records.
# Walk up + E: plant potatoes or a fruit tree (uses some of the crop as seed),
# see days left, harvest when ready, or dig it out.
extends Area2D

var patch_index: int = 0
var _menu: CanvasLayer = null
var _body: VBoxContainer = null
var _msg: Label = null

func _ms():
	return get_node_or_null("/root/MoonshineState")

func _ready() -> void:
	add_to_group("hidden_patches")
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(80, 70)
	col.shape = sh
	add_child(col)
	body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, "Hidden patch"))
	body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self))
	var ms = _ms()
	if ms:
		ms.changed.connect(queue_redraw)

func _draw() -> void:
	draw_rect(Rect2(-30, -22, 60, 44), Color(0.30, 0.22, 0.14))            # turned soil
	for r in 3:
		draw_line(Vector2(-26, -12 + r * 12), Vector2(26, -12 + r * 12), Color(0.24, 0.17, 0.1), 2.0)
	var ms = _ms()
	if ms == null:
		return
	var p: Dictionary = ms.patch(patch_index)
	if p.is_empty():
		return
	var d: Dictionary = Moonshine.PATCH_CROPS.get(str(p.crop), {})
	var ready: bool = ms.patch_ready(patch_index)
	if bool(d.get("tree", false)):
		var grown: bool = int(p.get("harvests", 0)) > 0 or ready
		draw_rect(Rect2(-3, -30 if grown else -12, 6, 30 if grown else 12), Color(0.4, 0.26, 0.14))   # trunk
		draw_circle(Vector2(0, -38 if grown else -16), 20.0 if grown else 9.0, Color(0.22, 0.48, 0.2))
		if ready:
			var fc := {"apple": Color(0.85, 0.15, 0.15), "pear": Color(0.8, 0.8, 0.3), "peach": Color(0.98, 0.6, 0.35),
					"cherry": Color(0.6, 0.05, 0.15)}.get(str(p.crop), Color.RED) as Color
			for v in [Vector2(-9, -42), Vector2(8, -36), Vector2(-2, -50), Vector2(11, -46), Vector2(-12, -32)]:
				draw_circle(v, 3.0, fc)
	else:
		for x in [-18, 0, 18]:
			for y in [-10, 6]:
				draw_circle(Vector2(x, y), 5.0 if ready else 3.0, Color(0.3, 0.6, 0.25))

func interact_from_manager() -> void:
	if _menu != null and is_instance_valid(_menu):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_menu = CanvasLayer.new()
	_menu.layer = 90
	_menu.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	_menu.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -240; panel.offset_right = 240; panel.offset_top = -200; panel.offset_bottom = 200
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Hidden Patch", 20, Color(0.9, 0.75, 0.45)))
	v.add_child(_lbl("Not on the farm's books — nobody's counting what grows out here.", 11, Color(0.65, 0.62, 0.55)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)
	get_tree().current_scene.add_child(_menu)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_refresh()

func _close() -> void:
	if _menu == null or not is_instance_valid(_menu):
		return
	_menu.queue_free()
	_menu = null
	process_mode = Node.PROCESS_MODE_INHERIT
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _unhandled_input(event: InputEvent) -> void:
	if _menu != null and is_instance_valid(_menu) and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 32)
	b.disabled = disabled
	b.pressed.connect(cb)
	return b

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var ms = _ms()
	var p: Dictionary = ms.patch(patch_index)
	if p.is_empty():
		_body.add_child(_lbl("Plant something (some of the crop goes in as seed):", 13, Color(0.85, 0.8, 0.7)))
		for crop in Moonshine.PATCH_CROPS:
			var d: Dictionary = Moonshine.PATCH_CROPS[crop]
			var why: String = ms.can_plant(patch_index, str(crop))
			var info := "ready in %d days, %d lb" % [int(d.grow), int(d.yield)]
			if bool(d.get("tree", false)):
				info = "first fruit in %d days, then %d lb every %d days" % [int(d.grow), int(d.yield), int(d.regrow)]
			var key: String = str(crop)
			_body.add_child(_btn("%s  (uses %d lb %s · %s)" % [d.label, int(d.seed), d.item, info],
					func(): _do(ms.plant_patch(patch_index, key), "Planted."), why != ""))
	else:
		var d2: Dictionary = Moonshine.PATCH_CROPS.get(str(p.crop), {})
		if ms.patch_ready(patch_index):
			_body.add_child(_lbl("%s — ready to pick (%d lb)." % [d2.get("label", p.crop), int(d2.get("yield", 0))], 14, Color(0.6, 0.9, 0.6)))
			_body.add_child(_btn("Harvest", func(): _do(ms.harvest_patch(patch_index),
					"Picked %d lb of %s." % [int(d2.get("yield", 0)), str(d2.get("item", ""))])))
		else:
			var first: bool = bool(d2.get("tree", false)) and int(p.get("harvests", 0)) == 0
			_body.add_child(_lbl("%s — %s in %d day%s." % [d2.get("label", p.crop), "first fruit" if first else "ready",
					ms.patch_days_left(patch_index), "" if ms.patch_days_left(patch_index) == 1 else "s"], 14, Color(0.85, 0.8, 0.7)))
		if bool(d2.get("tree", false)):
			_body.add_child(_btn("Dig the tree out", func(): ms.clear_patch(patch_index); _msg.text = "Dug out."; _refresh()))
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)

func _do(err: String, ok_text: String) -> void:
	_msg.text = err if err != "" else ok_text
	_refresh()
