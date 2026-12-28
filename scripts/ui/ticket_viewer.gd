# ticket_viewer.gd — read today's delivery tickets outside the drive (the parking-lot car).
#
# Holds the InvoiceBook up full-size over a dim background. Flip with invoice_prev /
# invoice_next (Q / E, LB / RB); close with B / Esc / Start. Runs while the game is
# paused (the car's menu pauses it).
class_name TicketViewer
extends CanvasLayer

signal closed
signal next                 # the "Next" button (only there when next_text is set)

var _book: InvoiceBook = null
## true = the tickets of the daily route in hand (DeliveryRoutes.daily_map) (set before adding it)
var nh: bool = false
## what the Next button says, "" = no button: just reading
var next_text: String = ""

func _ready() -> void:
	layer = 61   # above outside-map HUDs (watershed buttons sit at 55)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_book = InvoiceBook.new()
	_book.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_book)
	var dr = get_node_or_null("/root/DeliveryRoutes")
	var pages: Array = []
	if dr:
		for s in dr.todays_book_stops(nh):
			pages.append(dr.invoice_page(s))
	_book.set_pages(pages, 0)
	_book.set_raised(true)
	var hint := Label.new()
	hint.text = "Today's tickets  ·  %d stop%s  ·  ◀ Q/LB   E/RB ▶   ·   B / Esc: back" % [pages.size(), "" if pages.size() == 1 else "s"]
	hint.anchor_left = 0.0
	hint.anchor_right = 1.0
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_top = -34
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	hint.add_theme_constant_override("outline_size", 6)
	add_child(hint)
	# beside the book, so nothing covers the ticket
	var col := VBoxContainer.new()
	col.position = Vector2(900, 560)
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	if next_text != "":
		var go := _button(col, next_text, 48)
		go.pressed.connect(func(): queue_free(); next.emit())
		go.grab_focus()
	var back := _button(col, "Back", 40)
	back.pressed.connect(_back)
	if next_text == "":
		back.grab_focus()

func _button(parent: Control, text: String, height: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, height)
	b.add_theme_font_size_override("font_size", 20)
	parent.add_child(b)
	return b

func _back() -> void:
	queue_free()
	closed.emit()

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("invoice_next"):
		_book.flip(1)
	elif e.is_action_pressed("invoice_prev"):
		_book.flip(-1)
	elif e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause"):
		_back()
	else:
		return
	get_viewport().set_input_as_handled()
