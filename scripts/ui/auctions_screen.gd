# auctions_screen.gd — root of the Auctions screen (a CanvasLayer).
#
# Launched from the Brewer's Desk computer's Auctions tab, following the same
# pattern as bookkeeping_screen.gd / social_media_screen.gd (a code-built
# CanvasLayer that emits `closed`).
#
# Lists this month's used-equipment listings (AuctionsState.listings) with a
# Buy button on each, plus anything already on its way. All the actual numbers
# live in AuctionsState; this screen just displays them and calls in.
extends CanvasLayer

signal closed

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)

var _auctions   # AuctionsState
var listings_box: VBoxContainer
var pending_box: VBoxContainer
var regions_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 90
	_auctions = get_node_or_null("/root/AuctionsState")
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()
	_refresh()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var frame := PanelContainer.new()
	frame.anchor_right = 1.0
	frame.anchor_bottom = 1.0
	frame.offset_left = 60; frame.offset_top = 40
	frame.offset_right = -60; frame.offset_bottom = -40
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)

	# ── Header ──
	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "🔨  AUCTIONS — Used Equipment"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.pressed.connect(_on_close)
	header.add_child(close_btn)

	root.add_child(HSeparator.new())

	regions_label = Label.new()
	regions_label.add_theme_font_size_override("font_size", 12)
	regions_label.add_theme_color_override("font_color", COL_DIM)
	regions_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(regions_label)

	var sub := Label.new()
	sub.text = "New listings once a month. Other breweries selling off gear " + \
			"they've outgrown or don't need anymore."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", COL_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(sub)

	pending_box = VBoxContainer.new()
	pending_box.add_theme_constant_override("separation", 4)
	root.add_child(pending_box)

	root.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	listings_box = VBoxContainer.new()
	listings_box.add_theme_constant_override("separation", 8)
	listings_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(listings_box)


func _refresh() -> void:
	if _auctions == null:
		var lbl := Label.new()
		lbl.text = "(Auctions not loaded)"
		listings_box.add_child(lbl)
		return

	var regions: Array = _auctions.unlocked_regions()
	var region_names: Array = []
	for r in regions:
		region_names.append(_auctions.region_label(r))
	regions_label.text = "Auction network: %s" % ", ".join(region_names)

	for c in pending_box.get_children():
		c.queue_free()
	var pending: Array = _auctions.get_pending_deliveries()
	if not pending.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		for d in pending:
			var days_left: int = maxi(0, int(d.get("arrival_day", 0)) - today)
			var lbl := Label.new()
			lbl.text = "On the way: %s from %s — arriving in %d day(s)." % \
					[d.get("label", "equipment"), d.get("seller", "?"), days_left]
			lbl.add_theme_color_override("font_color", COL_GOOD)
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pending_box.add_child(lbl)

	for c in listings_box.get_children():
		c.queue_free()

	if _auctions.listings.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Nothing listed right now — check back next month."
		empty_lbl.add_theme_color_override("font_color", COL_DIM)
		listings_box.add_child(empty_lbl)
		return

	var em = get_node_or_null("/root/EconomyManager")
	for listing in _auctions.listings:
		listings_box.add_child(_build_listing_row(listing, em))


func _build_listing_row(listing: Dictionary, em) -> PanelContainer:
	var panel := PanelContainer.new()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)

	var title := Label.new()
	title.text = "%s — %s condition" % [listing["label"], listing["condition_label"]]
	title.add_theme_font_size_override("font_size", 15)
	info.add_child(title)

	var region_name: String = _auctions.region_label(listing["region"])
	var detail := Label.new()
	detail.text = "%s · %s" % [listing["seller"], region_name]
	detail.add_theme_font_size_override("font_size", 12)
	detail.add_theme_color_override("font_color", COL_DIM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(detail)

	var price: float = _auctions.quoted_price(listing["id"])
	var new_price: float = float(listing["new_price"])
	var price_lbl := Label.new()
	price_lbl.text = "$%.0f  (new: $%.0f)" % [price, new_price]
	price_lbl.add_theme_font_size_override("font_size", 13)
	price_lbl.add_theme_color_override("font_color", COL_HEADER)
	info.add_child(price_lbl)

	var buy_btn := Button.new()
	buy_btn.text = "Buy"
	buy_btn.custom_minimum_size = Vector2(100, 40)
	var can_afford: bool = em == null or em.can_afford(price)
	buy_btn.disabled = not can_afford
	buy_btn.tooltip_text = "" if can_afford else "Not enough money"
	var listing_id: int = int(listing["id"])
	buy_btn.pressed.connect(func():
		_auctions.buy_listing(listing_id)
		_refresh()
	)
	row.add_child(buy_btn)

	return panel


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()
