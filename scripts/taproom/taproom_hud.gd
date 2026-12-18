# taproom_hud.gd
#
# In-session HUD for the taproom. Shows pending orders and staged pint count.
# Attach to the OrderHUD CanvasLayer node inside taproom.tscn.
#
# HOW IT WORKS:
#   - Connects to OrderManager.orders_changed on _ready
#   - Rebuilds the order ticket list every time orders change
#   - Shows a "Press [E] to serve" hint when player is near a waiting customer
#
# ORDER TICKET FORMAT:
#   🧍 Regular — Hazy Ipa
#   🧍 Casual  — Pilsner
#   (...up to 8 visible)

extends CanvasLayer

@onready var order_list: VBoxContainer = get_node_or_null("HUDPanel/VBox/OrderList")
@onready var pint_label: Label         = get_node_or_null("HUDPanel/VBox/PintCount")
@onready var serve_hint: Label         = get_node_or_null("ServeHint")
@onready var money_label: Label        = get_node_or_null("MoneyLabel")

var _player: Node = null

func _ready() -> void:
	var om := get_node_or_null("/root/OrderManager")
	if om:
		om.orders_changed.connect(_rebuild_orders)
	_rebuild_orders()
	_player = get_tree().get_first_node_in_group("player")

func _process(_delta: float) -> void:
	_update_serve_hint()
	_update_money_label()

# ── Order list ────────────────────────────────────────────────────────────────

func _rebuild_orders() -> void:
	if order_list == null:
		return

	# Clear old tickets
	for child in order_list.get_children():
		child.queue_free()

	var om := get_node_or_null("/root/OrderManager")
	if om == null:
		return

	var orders: Array = om.get_active_orders()
	var max_shown := 8

	for i in range(min(orders.size(), max_shown)):
		var o: Dictionary = orders[i]
		var customer: Node = o.get("customer")
		if customer == null or not is_instance_valid(customer):
			continue

		var type_name := "Customer"
		if customer.get("customer_type") != null:
			type_name = CustomerBase.TYPE_NAMES.get(customer.customer_type, "Customer")
		var style: String = str(o.get("beer_style", "?")).replace("_", " ").capitalize()

		var row := Label.new()
		row.text = "🧍 %s — %s" % [type_name, style]
		row.add_theme_font_size_override("font_size", 11)
		row.add_theme_color_override("font_color", Color(1.0, 0.92, 0.65))
		order_list.add_child(row)

	if orders.is_empty():
		var empty := Label.new()
		empty.text = "No orders yet"
		empty.add_theme_font_size_override("font_size", 10)
		empty.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		order_list.add_child(empty)

	# Update staged pint count
	if pint_label and om.has_method("staged_count"):
		var n: int = om.staged_count()
		pint_label.text = "Pints on bar: %d" % n
		pint_label.add_theme_color_override("font_color",
			Color(0.4, 0.9, 0.4) if n > 0 else Color(0.6, 0.6, 0.6))

# ── Serve hint ────────────────────────────────────────────────────────────────

func _update_serve_hint() -> void:
	if serve_hint == null:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
		if _player == null:
			serve_hint.visible = false
			return

	var om := get_node_or_null("/root/OrderManager")
	if om == null or not om.has_method("nearest_waiting_customer"):
		serve_hint.visible = false
		return

	var nearest = om.nearest_waiting_customer(_player.global_position)
	if nearest != null:
		var om_pints: int = om.staged_count() if om.has_method("staged_count") else 0
		if om_pints > 0:
			serve_hint.text    = "Press [E] to serve!"
			serve_hint.visible = true
		else:
			serve_hint.text    = "Pour a pint first 🍺"
			serve_hint.visible = true
	else:
		serve_hint.visible = false

# ── Money label ───────────────────────────────────────────────────────────────

func _update_money_label() -> void:
	if money_label == null:
		return
	var em := get_node_or_null("/root/EconomyManager")
	if em:
		money_label.text = "$%.2f" % em.money
