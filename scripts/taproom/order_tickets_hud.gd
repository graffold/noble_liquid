# order_tickets_hud.gd
# Top-left taproom HUD: a live list of seated customers waiting to be served —
# who they are, the beer they're asking for, and a patience bar that drains as
# they wait. Built programmatically, parented under TaproomSystems (frees on
# close). The ticket SET is rebuilt on OrderManager.orders_changed; patience bars
# update every frame.
extends CanvasLayer

var _list: VBoxContainer
var _empty_label: Label
## [{customer, root, bar, dead}]
var _rows: Array = []

func _ready() -> void:
	layer = 50
	_build()
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_signal("orders_changed"):
		om.orders_changed.connect(_rebuild)
	_rebuild()

func _build() -> void:
	var panel := PanelContainer.new()
	panel.offset_left = 12
	panel.offset_top = 86
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.custom_minimum_size = Vector2(230, 0)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "WAITING ORDERS"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	vbox.add_child(title)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	vbox.add_child(_list)

	_empty_label = Label.new()
	_empty_label.text = "No one waiting."
	_empty_label.add_theme_font_size_override("font_size", 11)
	_empty_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_list.add_child(_empty_label)
	# (user 12-08) movable + resizable during service; the list grows down from its top-left
	HudGrip.attach(self, panel, "order_tickets", Vector2(0.0, 0.0))

# ─── Build the ticket rows from active orders ────────────────────────────────

func _rebuild() -> void:
	for r in _rows:
		if is_instance_valid(r["root"]):
			r["root"].queue_free()
	_rows.clear()

	var om := get_node_or_null("/root/OrderManager")
	var orders: Array = om.get_active_orders() if om and om.has_method("get_active_orders") else []

	var shown := 0
	for o in orders:
		var c = o.get("customer")
		if c == null or not is_instance_valid(c) or not (c.has_method("is_waiting") and c.is_waiting()):
			continue
		_add_row(c)
		shown += 1
		if shown >= 8:
			break

	_empty_label.visible = (shown == 0)

func _add_row(c: Node) -> void:
	var ticket := PanelContainer.new()
	_list.add_child(ticket)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.custom_minimum_size = Vector2(214, 0)
	ticket.add_child(box)

	var who := "Customer"
	if c.get("customer_type") != null:
		who = str(CustomerBase.TYPE_NAMES.get(c.customer_type, "Customer"))
	var want := str(c.order_request_text()) if c.has_method("order_request_text") else "?"

	var line := Label.new()
	line.text = "🧍 %s — %s" % [who, want]
	line.add_theme_font_size_override("font_size", 12)
	line.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	box.add_child(line)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	box.add_child(bar)

	_rows.append({"customer": c, "root": ticket, "bar": bar, "dead": false})

# ─── Per-frame: drain patience bars, drop finished/gone customers ─────────────

func _process(_delta: float) -> void:
	var pruned := false
	for r in _rows:
		var c = r["customer"]
		if not is_instance_valid(c) or not (c.has_method("is_waiting") and c.is_waiting()):
			if is_instance_valid(r["root"]):
				r["root"].queue_free()
			r["dead"] = true
			pruned = true
			continue
		var f: float = float(c.patience_fraction()) if c.has_method("patience_fraction") else 0.0
		var bar: ProgressBar = r["bar"]
		bar.value = (1.0 - f) * 100.0          # full = patient, empties as they wait
		if f < 0.5:
			bar.modulate = Color(0.3, 0.85, 0.3)
		elif f < 0.8:
			bar.modulate = Color(0.95, 0.8, 0.1)
		else:
			bar.modulate = Color(0.9, 0.2, 0.2)
	if pruned:
		_rows = _rows.filter(func(x): return not x.get("dead", false))
		_empty_label.visible = _rows.is_empty()
