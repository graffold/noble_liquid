# delivery_mail.gd — the morning email with today's orders, and what to do about them:
# deliver them yourself, hire a driver, or wait and do them with later orders (by Saturday).
# It opens by itself on a morning with orders (EndDayHud), and from the computer's Email tab.
# The rules and the time estimate are in DeliveryRoutes ("The morning email").
class_name DeliveryMail
extends CanvasLayer

const NLS := preload("res://scripts/ui/nl_style.gd")
const LIST_H := 400.0

var _dr: Node = null

## Shows the email if there are orders you haven't answered yet.
static func morning(host: Node) -> DeliveryMail:
	var dr = host.get_node_or_null("/root/DeliveryRoutes")
	if dr == null:
		return null
	dr.ensure_nh_today()
	return open(host) if dr.mail_waiting() else null

static func open(host: Node) -> DeliveryMail:
	var m := DeliveryMail.new()
	m.name = "DeliveryMail"
	m.layer = 96
	m.process_mode = Node.PROCESS_MODE_ALWAYS      # the menu stack pauses the game
	host.add_child(m)
	return m

func _ready() -> void:
	MenuStack.push()
	_dr = get_node("/root/DeliveryRoutes")
	_dr.ensure_nh_today()
	_build()

func _exit_tree() -> void:
	MenuStack.pop()

func close() -> void:
	if not is_queued_for_deletion():
		queue_free()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(mid)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", NLS.box(NLS.BOARD, NLS.WOOD, 4, 14, 22.0, 16.0))
	panel.custom_minimum_size = Vector2(1060, 0)
	mid.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var list: Array = _dr.open_stops_today()
	var est: Dictionary = _dr.estimate(list)
	var n: int = list.size()
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := Label.new()
	title.text = "📧  %d delivery order%s today" % [n, "" if n == 1 else "s"] if n > 0 else "📧  No orders left for today"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	NLS.chalk_label(title, NLS.hand_font(), 34, NLS.GOLD)
	head.add_child(title)
	_text(head, DeliveryRoutes.DAY_NAMES[_dr._today()] + " morning", 16, NLS.CHALK_SOFT).autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(HSeparator.new())

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	box.add_child(cols)
	_build_orders(cols, list)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 440
	right.add_theme_constant_override("separation", 6)
	cols.add_child(right)
	if n == 0:
		_text(right, "The driver is still out with today's round." if _dr.driver_is_out() else "Nothing to do here. New orders come in the morning.", 17)
	else:
		_build_choices(right, list, est)
	var later := _button(box, "Close" if n == 0 or not _dr.mail_waiting() else "Decide later (it's in the computer's Email tab)")
	later.pressed.connect(close)
	if n == 0:
		later.grab_focus.call_deferred()

func _build_orders(parent: Control, list: Array) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, LIST_H)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	if list.size() > 7:
		scroll.focus_mode = Control.FOCUS_ALL        # so a pad can scroll it
	parent.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	scroll.add_child(col)
	for s in list:
		var where: String = DeliveryRoutes.DAILY_MAPS[s["map"]]["name"] if DeliveryRoutes.is_nh(s) else str(s["borough"]).capitalize()
		_text(col, str(s["name"]) + ("   (waiting since earlier this week)" if s.get("waited", false) else ""), 17)
		_text(col, "%s of %s  ·  %s  ·  %s" % [_amount(s), s["beer"], where, _dr.window_text(str(s["type"]))], 14, NLS.CHALK_SOFT)

func _amount(s: Dictionary) -> String:
	var parts: Array = []
	if int(s["cases"]) > 0:
		parts.append("%d case%s" % [int(s["cases"]), "" if int(s["cases"]) == 1 else "s"])
	var k: Dictionary = _dr.keg_split(float(s["bbl"]))
	if int(k["half"]) > 0:
		parts.append("%d half-barrel%s" % [k["half"], "" if int(k["half"]) == 1 else "s"])
	if int(k["sixtel"]) > 0:
		parts.append("%d sixtel%s" % [k["sixtel"], "" if int(k["sixtel"]) == 1 else "s"])
	return " + ".join(parts)

func _build_choices(col: Control, list: Array, est: Dictionary) -> void:
	_text(col, "Do the deliveries today?", 22, NLS.GOLD)
	var packed: Array = _dr.covered(list)
	var ready_n: int = packed.size()
	if ready_n < list.size():
		_text(col, "You have beer packed for %d of these %d." % [ready_n, list.size()], 15, NLS.PEACH)
	var fee: float = _dr.driver_fee(packed if ready_n > 0 else list)

	var me := _choice(col, "🚚  I'll drive them myself",
		"Takes about %s of the day (around %d min of driving for you). Your car is at the loading dock." % [
			DeliveryRoutes.time_text(est["game"]), maxi(1, ceili(est["real"]))])
	me.pressed.connect(func():
		_dr.answer_mail("me")
		close())

	var hire := _choice(col, "🧑  Hire a driver for $%d" % int(fee),
		"%s, about %s, while you keep brewing. They take the beer now and the money comes in as they go." % [
			"Same round" if ready_n in [0, list.size()] else "The %d with beer" % ready_n,
			DeliveryRoutes.time_text(_dr.estimate(packed)["game"] if ready_n > 0 else est["game"])])
	var em = get_node_or_null("/root/EconomyManager")
	hire.disabled = ready_n == 0 or em == null or float(em.money) < fee
	hire.pressed.connect(func():
		var said: String = _dr.hire_driver()
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("🚚 " + said if said != "" else "There's no beer ready for the driver to take.", 5.0)
		close())

	var more: int = _dr.orders_still_to_come()
	var wait := _choice(col, "⏳  Wait, and do them later this week",
		("They join the %d new order%s due by Saturday, the last day. After that they count as missed." % [more, "" if more == 1 else "s"])
			if _dr.can_wait() else "It's Saturday: orders can't wait any longer.")
	wait.disabled = not _dr.can_wait()
	wait.pressed.connect(func():
		_dr.wait_with_orders()
		close())
	me.grab_focus.call_deferred()

func _choice(col: Control, text: String, about: String) -> Button:
	var b := _button(col, text)
	b.add_theme_font_size_override("font_size", 19)
	_text(col, about, 15, NLS.CHALK_SOFT).custom_minimum_size.y = 50.0
	return b

func _button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 46)
	parent.add_child(b)
	return b

func _text(parent: Control, text: String, size: int, color: Color = NLS.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l
