# bookkeeping_screen.gd — root of the Books screen (a CanvasLayer).
#
# Launched from the Brewer's Desk computer's Books tab, following the same
# pattern as social_media_screen.gd / staff_screen.gd (a code-built CanvasLayer
# that emits `closed`).
#
# Shows the current overhead bill (or "no bill right now"), a Pay Bill button,
# and Close the Books — the weekly BusinessBookkeeping ritual that can catch a
# billing error or turn up a little overlooked cash. All the actual numbers
# live in BookkeepingState; this screen just displays them and calls in.
extends CanvasLayer

signal closed

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)

var _bk   # BookkeepingState
var status_label: Label
var message_label: Label
var pay_button: Button
var close_books_button: Button
var stats_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 90
	_bk = get_node_or_null("/root/BookkeepingState")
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
	frame.anchor_left = 0.5; frame.anchor_right = 0.5
	frame.anchor_top = 0.5; frame.anchor_bottom = 0.5
	frame.offset_left = -260; frame.offset_right = 260
	frame.offset_top = -220; frame.offset_bottom = 220
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)

	# ── Header ──
	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "📒  THE BOOKS"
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

	var sub := Label.new()
	sub.text = "Overhead — utilities, permits, the everyday paperwork."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", COL_DIM)
	root.add_child(sub)

	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(status_label)

	pay_button = Button.new()
	pay_button.text = "Pay Bill"
	pay_button.custom_minimum_size = Vector2(0, 40)
	pay_button.pressed.connect(_on_pay_pressed)
	root.add_child(pay_button)

	root.add_child(HSeparator.new())

	var cb_desc := Label.new()
	cb_desc.text = "Close the Books — review the ledger for mistakes and overlooked cash."
	cb_desc.add_theme_font_size_override("font_size", 12)
	cb_desc.add_theme_color_override("font_color", COL_DIM)
	cb_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(cb_desc)

	close_books_button = Button.new()
	close_books_button.custom_minimum_size = Vector2(0, 40)
	close_books_button.pressed.connect(_on_close_books_pressed)
	root.add_child(close_books_button)

	message_label = Label.new()
	message_label.add_theme_font_size_override("font_size", 13)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(message_label)

	root.add_child(HSeparator.new())

	stats_label = Label.new()
	stats_label.add_theme_font_size_override("font_size", 11)
	stats_label.add_theme_color_override("font_color", COL_DIM)
	root.add_child(stats_label)


func _refresh() -> void:
	if _bk == null:
		status_label.text = "(Bookkeeping not loaded)"
		pay_button.disabled = true
		close_books_button.disabled = true
		return

	status_label.text = _bk.status_summary()
	status_label.add_theme_color_override(
			"font_color", COL_BAD if _bk.is_bill_overdue() else COL_GOOD)

	pay_button.disabled = not _bk.has_open_bill()

	var mins: float = _bk.close_books_minutes_cost()
	close_books_button.text = "Close the Books (%d min)" % int(mins)

	stats_label.text = "Bills paid: %d (%d late)" % \
			[_bk.bills_paid_count, _bk.bills_paid_late_count]


func _on_pay_pressed() -> void:
	if _bk == null:
		return
	if _bk.pay_bill():
		message_label.text = "Paid in full."
		message_label.add_theme_color_override("font_color", COL_GOOD)
	else:
		message_label.text = "Not enough cash to pay that bill."
		message_label.add_theme_color_override("font_color", COL_BAD)
	_refresh()


func _on_close_books_pressed() -> void:
	if _bk == null:
		return
	var result: Dictionary = _bk.close_the_books()
	var lines: Array = []
	if bool(result.get("caught_error", false)):
		lines.append("Caught a billing error — saved $%.0f." % float(result.get("error_savings", 0.0)))
	if bool(result.get("found_savings", false)):
		lines.append("Found $%.0f in overlooked savings!" % float(result.get("found_amount", 0.0)))
	if lines.is_empty():
		lines.append("Books closed — nothing out of the ordinary this time.")
	message_label.text = "\n".join(lines)
	var hit_something: bool = bool(result.get("caught_error")) or bool(result.get("found_savings"))
	message_label.add_theme_color_override("font_color", COL_GOOD if hit_something else COL_DIM)
	_refresh()


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()
