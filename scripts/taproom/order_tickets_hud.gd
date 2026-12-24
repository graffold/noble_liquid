# order_tickets_hud.gd
# Top-right taproom HUD: a live list of seated customers waiting to be served —
# who they are, the beer they're asking for, and a patience bar that drains as
# they wait. Built programmatically, parented under TaproomSystems (frees on
# close). The ticket SET is rebuilt on OrderManager.orders_changed; patience bars
# update every frame.
#
# Phase 2B: rows sort by remaining patience (most urgent first), show a shared
# table/seat badge, and hovering / D-pad focusing a row highlights that patron.
extends CanvasLayer

const PatronFocus := preload("res://scripts/taproom/patron_focus.gd")
const HighlightScript := preload("res://scripts/taproom/patron_highlight.gd")

const TOP := 86.0

var _panel: PanelContainer
var _list: VBoxContainer
var _empty_label: Label
## [{customer, root, bar, badge, dead, id, remain}]
var _rows: Array = []
var _focus: int = PatronFocus.FOCUS_NONE
var _hover: int = PatronFocus.FOCUS_NONE
var _pad_focus: bool = false
var _highlight: Node2D = null

func _ready() -> void:
	layer = 50
	_build()
	_ensure_highlight()
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_signal("orders_changed"):
		om.orders_changed.connect(_rebuild)
	_rebuild()

func _build() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -12
	panel.offset_right = -12
	panel.offset_top = TOP
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	_panel = panel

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
	# (user 12-08) movable + resizable during service; the list grows down from its
	# top-right. New key: places saved while it lived on the left would be off the screen.
	HudGrip.attach(self, panel, "order_tickets_right", Vector2(1.0, 0.0))

func _ensure_highlight() -> void:
	if _highlight != null and is_instance_valid(_highlight):
		return
	_highlight = Node2D.new()
	_highlight.set_script(HighlightScript)
	_highlight.name = "PatronHighlight"
	var host: Node = get_tree().current_scene if get_tree() else self
	host.add_child(_highlight)

# ─── Build the ticket rows from active orders ────────────────────────────────

func _rebuild() -> void:
	var keep_customer = _focused_customer()
	for r in _rows:
		if is_instance_valid(r["root"]):
			r["root"].queue_free()
	_rows.clear()

	var om := get_node_or_null("/root/OrderManager")
	var orders: Array = om.get_active_orders() if om and om.has_method("get_active_orders") else []

	var pending: Array = []
	for o in orders:
		var c = o.get("customer")
		if c == null or not is_instance_valid(c) or not (c.has_method("is_waiting") and c.is_waiting()):
			continue
		pending.append({
			"customer": c,
			"id": int(o.get("id", 0)),
			"remain": _remain_of(c),
		})
	PatronFocus.sort_by_urgency(pending)

	var shown := 0
	for item in pending:
		_add_row(item["customer"], int(item["id"]), float(item["remain"]))
		shown += 1
		if shown >= 8:
			break

	_empty_label.visible = (shown == 0)
	_restore_focus(keep_customer)
	_apply_highlight()

func _add_row(c: Node, order_id: int, remain: float) -> void:
	var ticket := PanelContainer.new()
	ticket.mouse_filter = Control.MOUSE_FILTER_STOP
	_list.add_child(ticket)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.custom_minimum_size = Vector2(214, 0)
	ticket.add_child(box)

	var who := "Customer"
	if c.get("customer_type") != null:
		who = str(CustomerBase.TYPE_NAMES.get(c.customer_type, "Customer"))
	var want := str(c.order_request_text()) if c.has_method("order_request_text") else "?"
	var badge := str(c.seat_badge) if c.get("seat_badge") != null and str(c.seat_badge) != "" else "?"

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	box.add_child(head)

	var badge_lbl := Label.new()
	badge_lbl.text = badge
	badge_lbl.add_theme_font_size_override("font_size", 11)
	badge_lbl.add_theme_color_override("font_color", PatronFocus.badge_color(badge))
	head.add_child(badge_lbl)

	var line := Label.new()
	line.text = "%s — %s" % [who, want]
	line.add_theme_font_size_override("font_size", 12)
	line.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(line)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 5)
	box.add_child(bar)

	_rows.append({
		"customer": c, "root": ticket, "bar": bar, "badge": badge_lbl,
		"dead": false, "id": order_id, "remain": remain,
	})

## Just under the Yeast Lab card when that's up (same corner).
func _dodge_yeast_card() -> void:
	var yh := get_node_or_null("/root/YeastHud")
	var card := yh.get("_panel") as Control if yh else null
	var top := TOP
	if card != null and card.is_visible_in_tree():
		top = maxf(TOP, card.get_rect().end.y + 8.0)
	if _panel.offset_top != top:
		_panel.offset_top = top

# ─── Per-frame: drain patience bars, drop finished/gone customers ─────────────

func _process(_delta: float) -> void:
	_ensure_highlight()
	_dodge_yeast_card()
	var pruned := false
	var resort := false
	for r in _rows:
		var c = r["customer"]
		if not is_instance_valid(c) or not (c.has_method("is_waiting") and c.is_waiting()):
			if is_instance_valid(r["root"]):
				r["root"].queue_free()
			r["dead"] = true
			pruned = true
			continue
		var remain: float = _remain_of(c)
		if absf(remain - float(r.get("remain", remain))) > 0.35:
			resort = true
		r["remain"] = remain
		var max_p: float = float(c.max_patience) if c.get("max_patience") != null else 1.0
		var remain_frac: float = remain / maxf(max_p, 0.001)
		var bar: ProgressBar = r["bar"]
		bar.value = remain_frac * 100.0          # full = patient, empties as they wait
		bar.modulate = PatronFocus.patience_bar_color(remain_frac)
	if pruned:
		_rows = _rows.filter(func(x): return not x.get("dead", false))
		_empty_label.visible = _rows.is_empty()
		resort = true
	if resort and not _rows.is_empty():
		_resort_rows()
	_poll_mouse_hover()
	_apply_highlight()

func _resort_rows() -> void:
	var keep = _focused_customer()
	_rows.sort_custom(func(a, b):
		return PatronFocus.urgency_less(
			float(a.get("remain", 0.0)), int(a.get("id", 0)),
			float(b.get("remain", 0.0)), int(b.get("id", 0))))
	var base := 1 if _empty_label != null and _empty_label.get_parent() == _list else 0
	for i in _rows.size():
		if is_instance_valid(_rows[i]["root"]):
			_list.move_child(_rows[i]["root"], base + i)
	_restore_focus(keep)

func _remain_of(c: Node) -> float:
	if c.has_method("remaining_patience"):
		return float(c.remaining_patience())
	var timer: float = float(c.patience_timer) if c.get("patience_timer") != null else 0.0
	var max_p: float = float(c.max_patience) if c.get("max_patience") != null else 0.0
	return PatronFocus.remaining_patience(timer, max_p)

# ─── Mouse hover + controller D-pad / bumpers ────────────────────────────────

func _poll_mouse_hover() -> void:
	var mouse := get_viewport().get_mouse_position()
	var hit := PatronFocus.FOCUS_NONE
	for i in _rows.size():
		var root: Control = _rows[i]["root"]
		if root != null and is_instance_valid(root) and root.get_global_rect().has_point(mouse):
			hit = i
			break
	if hit != _hover:
		_hover = hit
		if hit >= 0:
			_pad_focus = false
			_focus = hit

func _step_focus(delta: int) -> void:
	_pad_focus = true
	_hover = PatronFocus.FOCUS_NONE
	_focus = PatronFocus.wrap_index(_focus, _rows.size(), delta)
	_apply_highlight()
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if _rows.is_empty() or get_tree().paused:
		return
	if event is InputEventJoypadButton and event.pressed:
		var b: int = event.button_index
		if b == JOY_BUTTON_DPAD_UP or b == JOY_BUTTON_LEFT_SHOULDER:
			_step_focus(-1)
		elif b == JOY_BUTTON_DPAD_DOWN or b == JOY_BUTTON_RIGHT_SHOULDER:
			_step_focus(1)

func _focused_customer():
	var idx := _active_index()
	if idx < 0 or idx >= _rows.size():
		return null
	return _rows[idx]["customer"]

func _active_index() -> int:
	if _pad_focus and _focus >= 0:
		return _focus
	if _hover >= 0:
		return _hover
	return _focus

func _restore_focus(customer) -> void:
	if customer == null or not is_instance_valid(customer):
		if _focus >= _rows.size():
			_focus = _rows.size() - 1
		return
	for i in _rows.size():
		if _rows[i]["customer"] == customer:
			_focus = i
			return
	_focus = PatronFocus.FOCUS_NONE

func _apply_highlight() -> void:
	if _highlight == null or not is_instance_valid(_highlight):
		return
	var idx := _active_index()
	if idx < 0 or idx >= _rows.size():
		_highlight.clear()
		_paint_row_focus(-1)
		return
	_highlight.set_focused(_rows[idx]["customer"])
	_paint_row_focus(idx)

func _paint_row_focus(idx: int) -> void:
	for i in _rows.size():
		var root: Control = _rows[i]["root"]
		if root == null or not is_instance_valid(root):
			continue
		root.modulate = Color(1.15, 1.1, 0.85) if i == idx else Color.WHITE

func _exit_tree() -> void:
	if _highlight != null and is_instance_valid(_highlight):
		_highlight.clear()
		_highlight.queue_free()
