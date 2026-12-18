extends CanvasLayer
class_name DeskStylePicker
## Pick the Brewer's Desk look: desk, computer and radio, each on its own row.
## Every click applies right away (GameManager.desk_style / computer_style /
## radio_style — saved, and the desk in the brewery re-skins live); the big preview
## at the top shows the whole desk from the real game sprites on the brewery floor.
## Opened from the computer's "Desk" tab.

signal closed

const FLOOR_COL := Color(0.20, 0.34, 0.34)
const ROWS := [
	["desk_style", "Desk", "desk_", BrewersDeskArt.DESKS, BrewersDeskArt.DESK_NAMES],
	["computer_style", "Computer", "computer_", BrewersDeskArt.COMPUTERS, BrewersDeskArt.COMPUTER_NAMES],
	["radio_style", "Radio", "radio_", BrewersDeskArt.RADIOS, BrewersDeskArt.RADIO_NAMES],
]

var _preview: _Preview
var _cards: Dictionary = {}     # prop -> {style: Button}

static func open(host: Node) -> DeskStylePicker:
	var p := DeskStylePicker.new()
	host.add_child(p)
	return p

func _ready() -> void:
	layer = 96
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build()

func _gm() -> Node:
	return get_node_or_null("/root/GameManager")

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 30
	root.offset_right = -30
	root.offset_top = 14
	root.offset_bottom = -14
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var title := Label.new()
	title.text = "Brewer's Desk"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	_preview = _Preview.new()
	_preview.custom_minimum_size = Vector2(0, 170)
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_preview)

	var first_focus: Button = null
	for row in ROWS:
		var prop: String = row[0]
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		root.add_child(h)
		var lbl := Label.new()
		lbl.text = row[1]
		lbl.custom_minimum_size = Vector2(90, 0)
		lbl.add_theme_font_size_override("font_size", 16)
		lbl.add_theme_color_override("font_color", Color(0.85, 0.8, 0.55))
		h.add_child(lbl)
		_cards[prop] = {}
		for st: String in row[3]:
			var b := Button.new()
			b.custom_minimum_size = Vector2(176, 132)
			b.focus_mode = Control.FOCUS_ALL
			var box := VBoxContainer.new()
			box.set_anchors_preset(Control.PRESET_FULL_RECT)
			box.offset_left = 4
			box.offset_right = -4
			box.offset_top = 4
			box.offset_bottom = -4
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(box)
			var tr := TextureRect.new()
			tr.texture = BrewersDeskArt.tex(row[2] + st)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(tr)
			var nm := Label.new()
			nm.text = str(row[4].get(st, st))
			nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			nm.add_theme_font_size_override("font_size", 11)
			nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(nm)
			b.pressed.connect(_choose.bind(prop, st))
			h.add_child(b)
			_cards[prop][st] = b
			if first_focus == null:
				first_focus = b

	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(220, 38)
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(_close)
	root.add_child(done)
	_mark()
	var gm := _gm()
	if gm and _cards["desk_style"].has(str(gm.desk_style)):
		first_focus = _cards["desk_style"][str(gm.desk_style)]
	if first_focus:
		first_focus.call_deferred("grab_focus")

func _choose(prop: String, style: String) -> void:
	var gm := _gm()
	if gm:
		gm.set(prop, style)
	_mark()

## Highlight the current pick in each row and redraw the preview.
func _mark() -> void:
	var gm := _gm()
	for prop in _cards:
		var cur: String = str(gm.get(prop)) if gm else ""
		for st in _cards[prop]:
			var b: Button = _cards[prop][st]
			b.modulate = Color(1, 1, 1) if st == cur else Color(0.62, 0.62, 0.62)
			b.text = ""
			b.tooltip_text = "Current" if st == cur else ""
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.16, 0.28, 0.28) if st == cur else Color(0.12, 0.11, 0.10)
			sb.border_color = Color(0.95, 0.80, 0.35) if st == cur else Color(0.25, 0.23, 0.2)
			sb.set_border_width_all(3 if st == cur else 1)
			sb.set_corner_radius_all(6)
			b.add_theme_stylebox_override("normal", sb)
	if _preview:
		_preview.d = str(gm.desk_style) if gm else "steel"
		_preview.c = str(gm.computer_style) if gm else "retro"
		_preview.r = str(gm.radio_style) if gm else "tape"
		_preview.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	closed.emit()
	queue_free()


## The whole desk (desk + computer + radio) from the game sprites, on the teal floor.
class _Preview:
	extends Control
	var d := "steel"
	var c := "retro"
	var r := "tape"

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), FLOOR_COL)
		var dt: Texture2D = BrewersDeskArt.tex("desk_" + d)
		if dt == null:
			return
		var k: float = minf(size.x * 0.8 / dt.get_width(), size.y * 0.62 / dt.get_height())
		var front := Vector2(size.x * 0.5, size.y * 0.86)      # desk front-centre floor point
		_spr("desk_" + d, front, k)
		_spr("computer_" + c, front + BrewersDeskArt.seat("computer") * 2.0 * k, k)
		_spr("radio_" + r, front + BrewersDeskArt.seat("radio") * 2.0 * k, k)

	func _spr(key: String, at: Vector2, k: float) -> void:
		var t: Texture2D = BrewersDeskArt.tex(key)
		if t:
			draw_texture_rect(t, Rect2(at - BrewersDeskArt.anchor(key) * k, t.get_size() * k), false)
