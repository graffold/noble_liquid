# serve_picker.gd — Pops when the player clicks a waiting customer / table.
#
# Lists every beer STYLE currently poured on the bar (OrderManager.staged_pints)
# with how well each matches the order, so a wrong pick is an informed gamble.
#
#   SOLO   → one click on a style serves that pint (OrderManager.try_deliver_style).
#   GROUP  → per-style quantity steppers ([−] N [+]); the player dials in how many
#            of each poured beer the table gets (up to the pints they still need +
#            what's on the bar), then "Serve" delivers them all in one go.
extends CanvasLayer
class_name ServePicker

var _customer: Node = null
var _om: Node = null
var _rows: VBoxContainer = null

var _needed: int = 1                 # pints this order still needs
var _is_group: bool = false
var _sel: Dictionary = {}            # style -> selected count (group mode)
var _total_lbl: Label = null
var _serve_btn: Button = null
## Keep the controller highlight where it was after a [+]/[−] press. The rows are
## rebuilt on every bump (old buttons freed), which used to drop focus and send
## the highlight down to Serve — adding two of the same style meant walking back
## up every time. Now the same style's same button keeps focus.
var _focus_style: String = ""
var _focus_which: String = ""        # "plus" / "minus"
var _step_btns: Dictionary = {}      # "style|plus" -> Button (current rebuild)

func setup(customer: Node, om: Node) -> void:
	_customer = customer
	_om = om

func _ready() -> void:
	layer = 92
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	if _customer and _customer.has_method("pints_needed"):
		_needed = maxi(int(_customer.pints_needed()), 1)
	if _customer and _customer.has_method("is_group_order"):
		_is_group = bool(_customer.is_group_order())
	_build()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.82)
	dim.anchor_right = 1.0
	dim.anchor_bottom = 1.0
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			_close())

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 420)
	panel.anchor_left = 0.5; panel.anchor_top = 0.5
	panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -270; panel.offset_top = -210
	panel.offset_right = 270; panel.offset_bottom = 210
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	if _is_group:
		title.text = "Serve the Table  —  %d needed" % _needed
	else:
		title.text = "Serve the %s" % (_customer.type_display() if _customer and _customer.has_method("type_display") else "Customer")
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.9, 0.84, 0.6))
	vbox.add_child(title)

	var asked := "a beer"
	if _customer and _customer.has_method("order_request_text"):
		asked = _customer.order_request_text()
	var subtitle := Label.new()
	if _is_group:
		subtitle.text = "They asked for: %s   —   dial in how many of each poured beer:" % asked
	else:
		subtitle.text = "They asked for: %s   —   pick a poured beer to hand over:" % asked
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.68, 0.6))
	vbox.add_child(subtitle)

	vbox.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 250)
	vbox.add_child(scroll)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 5)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	_rebuild_rows()

	vbox.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 12)
	vbox.add_child(footer)

	if _is_group:
		_total_lbl = Label.new()
		_total_lbl.custom_minimum_size = Vector2(150, 0)
		_total_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
		footer.add_child(_total_lbl)

		_serve_btn = Button.new()
		_serve_btn.custom_minimum_size = Vector2(150, 38)
		_serve_btn.pressed.connect(_serve_selected)
		footer.add_child(_serve_btn)
		_update_total()

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(110, 38)
	cancel.pressed.connect(_close)
	footer.add_child(cancel)

# ─── Rows ────────────────────────────────────────────────────────────────────

func _rebuild_rows() -> void:
	for c in _rows.get_children():
		_rows.remove_child(c)   # out of the tree now, so it can't keep/steal focus
		c.queue_free()
	_step_btns.clear()

	var styles: Array = _om.staged_style_counts() if _om and _om.has_method("staged_style_counts") else []
	if styles.is_empty():
		var none := Label.new()
		none.text = "No beer poured. Pour a pint at a tap first."
		none.add_theme_color_override("font_color", Color(0.8, 0.6, 0.5))
		_rows.add_child(none)
		return

	var wanted: String = _customer.wanted_style() if _customer and _customer.has_method("wanted_style") else ""

	# Best match first (penalty closest to 0).
	styles.sort_custom(func(a, b):
		return StyleSimilarity.substitution_penalty(wanted, str(a["style"])) \
			> StyleSimilarity.substitution_penalty(wanted, str(b["style"])))

	for entry in styles:
		var style := str(entry["style"])
		var avail := int(entry["count"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var name_lbl := Label.new()
		name_lbl.text = "%s  (%d on bar)" % [_style_name(style), avail]
		name_lbl.custom_minimum_size = Vector2(190, 0)
		row.add_child(name_lbl)

		var tag_lbl := Label.new()
		var tag := _match_tag(wanted, style)
		tag_lbl.text = tag[0]
		tag_lbl.custom_minimum_size = Vector2(120, 0)
		tag_lbl.add_theme_color_override("font_color", tag[1])
		row.add_child(tag_lbl)

		if _is_group:
			_add_stepper(row, style, avail)
		else:
			var serve_btn := Button.new()
			serve_btn.text = "Serve"
			serve_btn.custom_minimum_size = Vector2(80, 32)
			serve_btn.pressed.connect(func(): _serve_one(style))
			row.add_child(serve_btn)

		_rows.add_child(row)

	# Put the highlight back on the button the player just pressed.
	if _focus_style != "":
		var b: Button = _step_btns.get(_focus_style + "|" + _focus_which)
		if b != null:
			b.grab_focus.call_deferred()

## A [−] N [+] stepper for one style, capped by what's on the bar and by how many
## pints the table still needs across ALL styles.
func _add_stepper(row: HBoxContainer, style: String, avail: int) -> void:
	var cur := int(_sel.get(style, 0))

	var minus := Button.new()
	minus.text = "−"
	minus.custom_minimum_size = Vector2(34, 32)
	minus.disabled = cur <= 0
	minus.pressed.connect(func(): _bump(style, -1, avail))
	row.add_child(minus)
	_step_btns[style + "|minus"] = minus

	var cnt := Label.new()
	cnt.text = "%d" % cur
	cnt.custom_minimum_size = Vector2(28, 0)
	cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(cnt)

	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(34, 32)
	# Can add if there's another of this style on the bar AND the table still wants more.
	plus.disabled = cur >= avail or _selected_total() >= _needed
	plus.pressed.connect(func(): _bump(style, 1, avail))
	row.add_child(plus)
	_step_btns[style + "|plus"] = plus

func _bump(style: String, delta: int, avail: int) -> void:
	_focus_style = style
	_focus_which = "plus" if delta > 0 else "minus"
	var cur := int(_sel.get(style, 0))
	var next := cur + delta
	next = clampi(next, 0, avail)
	# Don't let the grand total exceed what the table still needs.
	if delta > 0 and _selected_total() >= _needed:
		return
	_sel[style] = next
	_rebuild_rows()
	_update_total()

func _selected_total() -> int:
	var t := 0
	for k in _sel:
		t += int(_sel[k])
	return t

func _update_total() -> void:
	if _total_lbl == null or _serve_btn == null:
		return
	var sel := _selected_total()
	_total_lbl.text = "Selected: %d / %d" % [sel, _needed]
	_serve_btn.text = "Serve %d" % sel
	_serve_btn.disabled = sel <= 0

# ─── Match tag ───────────────────────────────────────────────────────────────

func _match_tag(wanted: String, style: String) -> Array:
	if wanted == "" :
		return ["", Color(0.7, 0.7, 0.7)]
	if style == wanted:
		return ["✓ spot on", Color(0.5, 0.9, 0.5)]
	if StyleSimilarity.family_of(style) == StyleSimilarity.family_of(wanted):
		return ["○ same family", Color(0.85, 0.85, 0.5)]
	return ["✗ off-style", Color(0.9, 0.5, 0.45)]

func _style_name(style: String) -> String:
	if style == "":
		return "Unmarked pour"
	return style.replace("_", " ").capitalize()

# ─── Serve ───────────────────────────────────────────────────────────────────

## Solo: hand over one pint of `style` and close.
func _serve_one(style: String) -> void:
	if _om and _om.has_method("try_deliver_style") and _customer and is_instance_valid(_customer):
		_om.try_deliver_style(_customer, style)
	_close()

## Group: deliver the whole selected multiset at once (each pint routes to the
## next member via try_deliver_style), then close.
func _serve_selected() -> void:
	if _om == null or not _om.has_method("try_deliver_style"):
		_close()
		return
	for style in _sel:
		var c := int(_sel[style])
		for _i in range(c):
			if not is_instance_valid(_customer):
				break
			_om.try_deliver_style(_customer, str(style))
	_close()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	if _customer and is_instance_valid(_customer):
		_customer._serve_picker = null
	queue_free()
