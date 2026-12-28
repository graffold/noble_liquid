# moonshine_buyer.gd — the shady buyer who meets you at the still (Area2D,
# spawned by forest_scene_controller.gd next to the still).
#
# Only out on Fridays + Saturdays (MoonshineState.BUYER_DAYS); takes up to
# MoonshineState.buyer_daily() jars a day (more as you sell him more), priced by star. Walk up + E.
# Once he trusts you he has special requests too (MoonshineState.request). The drop-off stump
# (moonshine_drop.gd) is built on this one.
extends Area2D

const BUYER_NAME := "Hollis"
const LINES := [
	"Evenin'. You got somethin' for me?",
	"Keep it quiet and keep it clean. Clear stuff sells.",
	"Don't go cuttin' trees round here. Folks notice an open sky.",
]

var _menu: CanvasLayer = null
var _body: VBoxContainer = null
var _msg: Label = null

func _ms():
	return get_node_or_null("/root/MoonshineState")

func _group() -> String:
	return "moonshine_buyer"

func _title() -> String:
	return BUYER_NAME

func _prompt() -> String:
	return "Talk to %s" % BUYER_NAME

func _line() -> String:
	return "\"%s\"" % LINES[randi() % LINES.size()]

func _ready() -> void:
	add_to_group(_group())
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(70, 80)
	col.shape = sh
	add_child(col)
	body_entered.connect(func(b: Node2D):
		if b is CharacterBody2D and is_here():
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, _prompt()))
	body_exited.connect(func(b: Node2D):
		if b is CharacterBody2D:
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self))
	_sync()

func is_here() -> bool:
	var ms = _ms()
	return ms != null and ms.buyer_here()

func _sync() -> void:
	visible = is_here()
	monitoring = visible

func _process(_d: float) -> void:
	if (_menu == null) and visible != is_here():
		_sync()

func _draw() -> void:
	# a lanky figure in overalls and a battered hat, leaning on a crate
	draw_circle(Vector2(0, 2), 13, Color(0, 0, 0, 0.25))
	draw_rect(Rect2(10, -14, 18, 16), Color(0.45, 0.32, 0.18))                 # crate
	draw_rect(Rect2(-7, -32, 14, 32), Color(0.25, 0.32, 0.45))                 # overalls
	draw_rect(Rect2(-7, -32, 14, 9), Color(0.65, 0.3, 0.25))                   # flannel
	draw_circle(Vector2(0, -40), 7, Color(0.8, 0.62, 0.48))                     # head
	draw_rect(Rect2(-11, -48, 22, 3), Color(0.3, 0.25, 0.18))                   # hat brim
	draw_rect(Rect2(-7, -55, 14, 8), Color(0.3, 0.25, 0.18))                    # hat
	draw_string(ThemeDB.fallback_font, Vector2(-24, -62), BUYER_NAME, HORIZONTAL_ALIGNMENT_CENTER, 48, 11, Color(0.95, 0.9, 0.75))

func interact_from_manager() -> void:
	if not is_here() or (_menu != null and is_instance_valid(_menu)):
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
	panel.offset_left = -290; panel.offset_right = 290; panel.offset_top = -230; panel.offset_bottom = 230
	_menu.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl(_title(), 20, Color(0.9, 0.75, 0.45)))
	v.add_child(_lbl(_line(), 13, Color(0.85, 0.82, 0.7)))
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()   # a lot of kinds of jar scrolls instead of pushing Close off the screen
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	v.add_child(scroll)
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

func _refresh() -> void:
	for c in _body.get_children():
		c.queue_free()
	var ms = _ms()
	_build_request(ms)
	var left: int = ms.buyer_jars_left_today()
	_body.add_child(_lbl("He'll take %d more jar%s today." % [left, "" if left == 1 else "s"], 12, Color(0.7, 0.7, 0.65)))
	if ms.buyer_next_step() > 0:
		_body.add_child(_lbl("Sell him %d more and he'll have customers for a bigger load." % ms.buyer_next_step(), 11, Color(0.65, 0.62, 0.55)))
	var entries: Array = ms.jar_entries()
	for e in entries:
		var style: String = str(e.style)
		var star: int = int(e.star)
		var n: int = int(e.n)
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		var l := Label.new()
		l.text = "%s %d★ × %d   ($%d each)" % [e.name, star, n, int(Moonshine.price_for(star, style))]
		l.custom_minimum_size = Vector2(250, 0)
		h.add_child(l)
		var one := Button.new()
		one.text = "Sell 1"
		one.disabled = left <= 0
		one.pressed.connect(func(): _sell(style, star, 1))
		h.add_child(one)
		var all := Button.new()
		all.text = "Sell all"
		all.disabled = left <= 0
		all.pressed.connect(func(): _sell(style, star, n))
		h.add_child(all)
		_body.add_child(h)
	if entries.is_empty():
		_body.add_child(_lbl("You've got no jars on you.", 13, Color(0.8, 0.75, 0.65)))
	else:
		_body.add_child(_lbl("He pays more for the good stuff: bourbon, kirsch, rye.", 11, Color(0.65, 0.62, 0.55)))
	var m2 = get_node_or_null("/root/MenuStack")
	if m2 and m2.has_method("focus_first_control"):
		m2.focus_first_control(_body)

## What he offers once he trusts you: the stump, and any special request.
func _build_request(ms) -> void:
	if not ms.hollis_trusts():
		return
	_body.add_child(_lbl("Can't wait for Friday? Leave jars in the hollow stump by the road out. He pays more there.", 11, Color(0.65, 0.62, 0.55)))
	if ms.request.is_empty():
		return
	var days: int = ms.request_days_left()
	_body.add_child(_lbl("Special request: %s" % ms.request_text(), 14, Color(0.95, 0.8, 0.5)))
	_body.add_child(_lbl("$%d for the lot. %s You have %d." % [int(ms.request.pay),
			"Today's the last day." if days == 0 else "%d day%s left." % [days, "" if days == 1 else "s"], ms.request_have()], 12, Color(0.8, 0.76, 0.66)))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 8)
	var give := Button.new()
	give.text = "Hand them over"
	give.disabled = ms.request_have() < int(ms.request.n)
	give.pressed.connect(func():
		var pay: int = int(ms.request.pay)
		var err: String = ms.fill_request()
		_msg.text = err if err != "" else "He counts out $%d. \"That'll make his week.\"" % pay
		_refresh())
	h.add_child(give)
	var no := Button.new()
	no.text = "Not this one"
	no.pressed.connect(func():
		ms.end_request()
		_msg.text = "\"Fair enough. I'll ask around.\""
		_refresh())
	h.add_child(no)
	_body.add_child(h)
	_body.add_child(HSeparator.new())

func _sell(style: String, star: int, n: int) -> void:
	var ms = _ms()
	var before: int = int(ms.jars_of(style, star))
	var err: String = ms.sell(style, star, n)
	var sold: int = before - int(ms.jars_of(style, star))
	_msg.text = err if err != "" else "Sold %d jar%s of %s for $%d." % [sold, "" if sold == 1 else "s",
			Moonshine.style_name(style), int(Moonshine.price_for(star, style)) * sold]
	_refresh()
