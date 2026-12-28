# deliveries_done_card.gd — pops up when the last loaded stop of a delivery drive is dropped off:
# the money today's stops paid, which shops are close to buying from you, and
# "keep driving or head back?". Both route drivers open it (nh_route_driver, delivery_route_driver).
extends CanvasLayer

const NLS := preload("res://scripts/ui/nl_style.gd")
const SHOW_SHOPS := 3
const SHOW_STOPS := 7                # the busiest day in NH_ACCOUNTS; longer lists end in "+ n more"
const HOLD_MSEC := 400               # you were just braking: ignore buttons for a moment

signal head_back

var _opened := 0

static func open(host: Node, info: Dictionary) -> CanvasLayer:
	var c: CanvasLayer = load("res://scripts/ui/deliveries_done_card.gd").new()
	c.name = "DeliveriesDoneCard"
	c.layer = 96
	c.process_mode = Node.PROCESS_MODE_ALWAYS      # the menu stack pauses the game
	host.add_child(c)
	c._build(info)
	c._opened = Time.get_ticks_msec()
	var ms = c.get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	return c

## What the card shows, from DeliveryRoutes. `nh` = the daily route in hand.
static func summary(dr, nh: bool) -> Dictionary:
	var out := { "money": 0.0, "stops": [], "not_loaded": 0, "signed": [], "shops": [] }
	for s in dr.todays_book_stops(nh):
		if s["status"] == "delivered":
			out["money"] += float(s.get("paid", 0.0))
			out["stops"].append({ "name": str(s["name"]), "paid": float(s.get("paid", 0.0)) })
		elif s["status"] == "pending":
			out["not_loaded"] += 1
	var tm = dr.get_node_or_null("/root/TimeManager")
	var today: int = int(tm.total_day_count()) if tm else -1
	for nm in dr.nh_unlocked:
		if int(dr.nh_unlocked[nm]) == today:
			out["signed"].append(str(nm))
	out["place"] = DeliveryRoutes.DAILY_MAPS[dr.daily_map]["name"]
	# only daily-route drop-offs count towards new shops, and only for their own borough
	var dropped: int = out["stops"].size() if nh else 0
	for p in dr.nh_prospects(dr.daily_map):
		var done := 0.0
		var closer := false
		var left: Array = []
		for r in p["reqs"]:
			done += clampf(float(r["have"]) / maxf(float(r["need"]), 0.01), 0.0, 1.0)
			if DeliveryRoutes.counts_deliveries(r):
				closer = float(r["have"]) - dropped < float(r["need"]) and dropped > 0
			if not bool(r["ok"]):
				left.append(_still_needs(r))
		out["shops"].append({ "name": str(p["name"]), "done": done / maxi(1, p["reqs"].size()), "closer": closer,
			"needs": " and ".join(left) })
	out["shops"].sort_custom(func(a, b): return a["done"] > b["done"])
	out["shops"] = out["shops"].slice(0, SHOW_SHOPS)
	return out

static func _still_needs(r: Dictionary) -> String:
	if DeliveryRoutes.counts_deliveries(r):
		var n: int = int(r["need"]) - int(r["have"])
		return "%d more %s" % [n, "delivery" if n == 1 else "deliveries"]
	match str(r["what"]):
		"brand score":
			return "a beer rated ★%.1f (best: ★%.1f)" % [float(r["need"]), float(r["have"])]
	return str(r["text"])

func close() -> void:
	if not is_queued_for_deletion():
		queue_free()

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventJoypadMotion:
		return
	if Time.get_ticks_msec() - _opened < HOLD_MSEC:
		if event.is_pressed():
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()

func _build(info: Dictionary) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(mid)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 0)
	mid.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Deliveries done!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLS.chalk_label(title, NLS.hand_font(), 32)
	box.add_child(title)
	_row(box, "Money made on deliveries", "$%.0f" % float(info["money"]), 20, NLS.GOLD)
	var stops: Array = info["stops"]
	var show: int = stops.size() if stops.size() <= SHOW_STOPS else SHOW_STOPS - 1
	for s in stops.slice(0, show):
		_row(box, str(s["name"]), "$%.0f" % float(s["paid"]), 14)
	if show < stops.size():
		_text(box, "+ %d more" % (stops.size() - show), 14, NLS.CHALK_SOFT)
	if int(info["not_loaded"]) > 0:
		_text(box, "%d more of today's stops never got loaded. Head back to load them." % int(info["not_loaded"]), 14, NLS.PEACH)
	box.add_child(HSeparator.new())

	if not (info["signed"] as Array).is_empty():
		_text(box, "New today: %s" % ", ".join(info["signed"]), 16, NLS.MINT)
	var shops: Array = info["shops"]
	_text(box, "Shops close to buying from you" if not shops.is_empty() else "Every shop in %s buys from you!" % info.get("place", "The Heights"), 16, NLS.GOLD)
	for p in shops:
		_row(box, str(p["name"]), "▲ closer today" if bool(p["closer"]) else "", 15, NLS.MINT)
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.step = 0.0
		bar.value = float(p["done"])
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 10)
		box.add_child(bar)
		_text(box, "Needs " + str(p["needs"]) if str(p["needs"]) != "" else "Ready to sign on", 13, NLS.CHALK_SOFT)
	box.add_child(HSeparator.new())

	_text(box, "Do you want to keep driving?", 16).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var stay := _button(row, "Keep driving")
	stay.pressed.connect(close)
	_button(row, "Back to the brewery").pressed.connect(func():
		close()
		head_back.emit())
	stay.grab_focus.call_deferred()

func _button(row: Node, t: String) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 42)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b)
	return b

func _text(box: Node, t: String, size: int, c: Color = NLS.CHALK) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	box.add_child(l)
	return l

func _row(box: Node, left: String, right: String, size: int, c: Color = NLS.CHALK) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	_text(row, left, size).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(row, right, size, c).autowrap_mode = TextServer.AUTOWRAP_OFF
