extends CanvasLayer
class_name TaproomStylePicker
## Pick the taproom's furniture style (bar counter, stools, tables + chairs) —
## TaproomBarArt.STYLES. Shown in the new-game chain right after the logo editor
## (first_time: no Cancel), and from the computer's Taproom tab any time after.
## Each card is drawn from the REAL in-game sprites on the real wood floor, so the
## preview is exactly what the taproom will look like. Picking sets
## GameManager.bar_style (saved; the taproom re-skins live).

signal picked(style: String)
signal closed

var first_time: bool = false
var _meta: Dictionary = {}
var _tex_cache: Dictionary = {}

static func open(host: Node, is_first_time: bool) -> TaproomStylePicker:
	var p := TaproomStylePicker.new()
	p.first_time = is_first_time
	host.add_child(p)
	return p

func _ready() -> void:
	layer = 96
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var f := FileAccess.open(TaproomBarArt.ART_DIR + "bar_meta.json", FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_meta = m
	_build()

func _tex(key: String) -> Texture2D:
	if not _tex_cache.has(key):
		var p := TaproomBarArt.ART_DIR + key + ".png"
		_tex_cache[key] = load(p) if ResourceLoader.exists(p) else null
	return _tex_cache[key]

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 40
	root.offset_right = -40
	root.offset_top = 24
	root.offset_bottom = -24
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	var title := Label.new()
	title.text = "Pick Your Taproom Style" if first_time else "Taproom Style"
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)
	var sub := Label.new()
	sub.text = "Bar, stools, tables and chairs.  You can change this later on the computer (Taproom tab)." if first_time \
			else "Bar, stools, tables and chairs. Changes right away."
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	root.add_child(grid)

	var gm := get_node_or_null("/root/GameManager")
	var current: String = str(gm.bar_style) if gm else "rustic"
	var focus_btn: Button = null
	for st: String in TaproomBarArt.STYLES:
		var card := Button.new()
		card.custom_minimum_size = Vector2(360, 236)
		card.toggle_mode = false
		card.focus_mode = Control.FOCUS_ALL
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.offset_left = 6
		box.offset_right = -6
		box.offset_top = 6
		box.offset_bottom = -6
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(box)
		var pv := _Preview.new()
		pv.picker = self
		pv.style = st
		pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(pv)
		var nm := Label.new()
		nm.text = str(TaproomBarArt.STYLE_NAMES.get(st, st)) + ("   ✓ current" if st == current and not first_time else "")
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.add_theme_font_size_override("font_size", 15)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(nm)
		card.pressed.connect(_choose.bind(st))
		grid.add_child(card)
		if st == current:
			focus_btn = card

	if not first_time:
		var cancel := Button.new()
		cancel.text = "Keep Current"
		cancel.custom_minimum_size = Vector2(220, 40)
		cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cancel.pressed.connect(_close)
		root.add_child(cancel)
	if focus_btn:
		focus_btn.call_deferred("grab_focus")

func _unhandled_input(event: InputEvent) -> void:
	if not first_time and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _choose(style: String) -> void:
	var gm := get_node_or_null("/root/GameManager")
	if gm:
		gm.bar_style = style
	picked.emit(style)
	_close()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	closed.emit()
	queue_free()


## A little taproom vignette drawn from the game sprites: wood floor, a slice of the
## bar, three stools, and one table with its four chairs. Laid out in game px
## (same spacing as the real taproom), scaled to fit the card.
class _Preview:
	extends Control
	var picker: TaproomStylePicker
	var style: String = "rustic"
	const SCENE := Vector2(360.0, 214.0)
	const BAR_FRONT_Y := 54.0

	func _ready() -> void:
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		clip_contents = true

	func _draw() -> void:
		var k: float = minf(size.x / SCENE.x, size.y / SCENE.y)
		var off := (size - SCENE * k) * 0.5
		var floor_tex: Texture2D = TaproomBarArt.floor_tex_for(style)
		if floor_tex:   # same plank size as in game (512 px tile = 256 game px)
			draw_set_transform(off, 0.0, Vector2(k * 0.5, k * 0.5))
			draw_texture_rect(floor_tex, Rect2(Vector2.ZERO, SCENE * 2.0), true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_rect(Rect2(off, SCENE * k), Color(0.40, 0.28, 0.18))
		# bar: the middle 360 game px of the 500 px counter
		var bar: Texture2D = picker._tex("bar_" + style)
		if bar:
			var a := _anchor("bar_" + style)
			var src := Rect2(a.x - SCENE.x, 0.0, SCENE.x * 2.0, bar.get_height())
			var top_left := Vector2(0.0, BAR_FRONT_Y - a.y * 0.5)
			draw_texture_rect_region(bar, Rect2(off + top_left * k, src.size * 0.5 * k), src)
		for x in [40.0, 100.0, 160.0]:
			_spr("stool_" + style, Vector2(x, BAR_FRONT_Y + 64.0), k, off)
		var c := Vector2(272.0, BAR_FRONT_Y + 95.0)
		_spr("chair_%s_front" % style, c + Vector2(0, -34 + 24), k, off)
		_spr("chair_%s_faceright" % style, c + Vector2(-34, 24), k, off)
		_spr("chair_%s_faceleft" % style, c + Vector2(34, 24), k, off)
		_spr("table_" + style, c, k, off)
		_spr("chair_%s_back" % style, c + Vector2(0, 34 + 24), k, off)

	func _anchor(key: String) -> Vector2:
		var m: Dictionary = picker._meta.get(key, {})
		var a = m.get("anchor", [0, 0])
		return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO

	func _spr(key: String, floor_pt: Vector2, k: float, off: Vector2) -> void:
		var t: Texture2D = picker._tex(key)
		if t == null:
			return
		var pos := floor_pt - _anchor(key) * 0.5
		draw_texture_rect(t, Rect2(off + pos * k, t.get_size() * 0.5 * k), false)
