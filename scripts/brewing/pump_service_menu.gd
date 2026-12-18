# pump_service_menu.gd — "Service pump" menu for any pump (PumpState).
# Shows the seals + gaskets wear bars; one job (a Seal & Gasket Kit) replaces both.
#   PumpServiceMenu.open(pump_id, running_check)
# running_check: Callable → bool (true = the pump is running, can't be serviced).
class_name PumpServiceMenu
extends CanvasLayer

var pump_id: String = ""
var running_check: Callable = Callable()
var _body: VBoxContainer = null
var _msg: Label = null

static func _ps():
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/PumpState")

static func open(id: String, running: Callable = Callable()) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := tree.current_scene
	if scene == null or scene.get_node_or_null("PumpServiceMenu") != null:
		return
	var m := PumpServiceMenu.new()
	m.name = "PumpServiceMenu"
	m.pump_id = id
	m.running_check = running
	scene.add_child(m)

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			_close())
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -250; panel.offset_right = 250; panel.offset_top = -190; panel.offset_bottom = 190
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var title := Label.new()
	title.text = Pumps.part_label(pump_id)
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	v.add_child(title)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	v.add_child(_body)
	_msg = Label.new()
	_msg.add_theme_font_size_override("font_size", 12)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_color_override("font_color", Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(100, 34)
	close.pressed.connect(_close)
	var cr := HBoxContainer.new()
	cr.alignment = BoxContainer.ALIGNMENT_CENTER
	cr.add_child(close)
	v.add_child(cr)
	_refresh()

func _running() -> bool:
	return running_check.is_valid() and bool(running_check.call())

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var ps = _ps()
	var intro := Label.new()
	intro.text = "Pumps wear a little every time they run. Dead-heading (running against a closed outlet) wears the seals out fast. Seals past %d%% leak onto the floor; at 100%% the pump has failed." % int(Pumps.LEAK_AT)
	intro.add_theme_font_size_override("font_size", 11)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_color_override("font_color", Color(0.65, 0.62, 0.55))
	_body.add_child(intro)
	var worst: float = maxf(float(ps.seal(pump_id)), float(ps.gasket(pump_id)))
	_body.add_child(_part_row("Seals", float(ps.seal(pump_id))))
	_body.add_child(_part_row("Gaskets", float(ps.gasket(pump_id))))
	# One job: a Seal & Gasket Kit replaces the seals AND the gaskets.
	var b := Button.new()
	b.text = "Replace seals and gaskets  (1 %s · %d min)" % [Pumps.KIT_NAME, int(Pumps.SERVICE_MINUTES)]
	b.custom_minimum_size = Vector2(0, 36)
	var why: String = ps.can_service(pump_id, _running())
	b.disabled = why != "" or worst <= 0.5
	b.tooltip_text = why if why != "" else ("Already like new" if worst <= 0.5 else "")
	b.pressed.connect(func():
		var err: String = _ps().service(pump_id, _running())
		_msg.text = err if err != "" else "Seals and gaskets replaced. The pump is like new."
		_refresh())
	_body.add_child(b)
	if why != "" and worst > 0.5:
		var w := Label.new()
		w.text = why
		w.add_theme_font_size_override("font_size", 11)
		w.add_theme_color_override("font_color", Color(0.85, 0.65, 0.45))
		w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_body.add_child(w)
	var stock := Label.new()
	var k: int = int(ps.kits_on_hand())
	stock.text = "On hand: %d %s%s  (make them at the metal shop)" % [k, Pumps.KIT_NAME, "" if k == 1 else "s"]
	stock.add_theme_font_size_override("font_size", 11)
	stock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stock.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
	_body.add_child(stock)
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_body)

func _part_row(label: String, wear: float) -> Control:
	var box := VBoxContainer.new()
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	h.add_child(l)
	var bar := WearBar.new()
	bar.wear = wear
	bar.custom_minimum_size = Vector2(170, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(bar)
	var st := Label.new()
	st.text = "%d%% worn · %s" % [int(round(wear)), Pumps.condition_text(wear)]
	st.add_theme_font_size_override("font_size", 12)
	h.add_child(st)
	box.add_child(h)
	return box

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

## Wear bar: green → yellow → orange → red, with the leak line marked.
class WearBar extends Control:
	var wear: float = 0.0
	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.08, 0.08, 0.09))
		var t := clampf(wear / Pumps.MAX_WEAR, 0.0, 1.0)
		var col := Color(0.35, 0.8, 0.4).lerp(Color(0.95, 0.8, 0.25), clampf(t / 0.5, 0.0, 1.0)) if t < 0.5 \
				else Color(0.95, 0.8, 0.25).lerp(Color(0.9, 0.25, 0.2), (t - 0.5) / 0.5)
		draw_rect(Rect2(1, 1, (size.x - 2) * maxf(t, 0.02), size.y - 2), col)
		var lx := 1.0 + (size.x - 2) * Pumps.LEAK_AT / Pumps.MAX_WEAR
		draw_line(Vector2(lx, 0), Vector2(lx, size.y), Color(1, 1, 1, 0.6), 1.0)
		draw_rect(r, Color(0.85, 0.8, 0.7, 0.8), false, 1.0)
