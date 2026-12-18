# character_creator.gd — second screen of a new game: build the brewer.
# Reads its option lists straight out of res://data/character_sprites.json, so
# adding a haircut or hat to that file makes it appear here with no code change.
extends Control
class_name CharacterCreator

# Where to go when the player is done. Your logo/brewery screen can set these
# before changing scene, so this file never needs editing:
#
#   CharacterCreator.next_scene = "res://scenes/main.tscn"
#   CharacterCreator.back_scene = "res://scenes/your_brand_screen.tscn"
#   get_tree().change_scene_to_file("res://scenes/character_creator.tscn")
#
static var next_scene: String = "res://scenes/main.tscn"
static var back_scene: String = ""   # empty hides the Back button

# Liquid Bliss new-game flow opens the creator as an OVERLAY on the live
# main.tscn (like the naming prompt / livery editor) rather than swapping scenes.
# When as_overlay is true, "Open the brewery" just stores the look, runs on_done,
# and frees overlay_host — no scene change and no second start_game() call.
static var as_overlay: bool = false
static var overlay_host: Node = null
static var on_done: Callable = Callable()

const BG := Color("#17130f")
const PANEL := Color("#1f1a14")
const LINE := Color("#362c22")
const INK := Color("#e8dfd0")
const DIM := Color("#8a7c68")
const HI := Color("#f0a828")

const TABS := [
	{"id": "body", "label": "Body"},
	{"id": "hair", "label": "Hair"},
	{"id": "hats", "label": "Headwear"},
	{"id": "facial_hair", "label": "Facial hair"},
	{"id": "colour", "label": "Colour"},
	{"id": "accessories", "label": "Accessories"},
	{"id": "outfits", "label": "Outfit"},
	{"id": "cloth", "label": "Fabric"},
]

var look: CharacterAppearance
var _tab: String = "hair"

var _stage: Node2D
var _sprites: Array[AnimatedSprite2D] = []
var _tab_buttons: Array[Button] = []
var _options_box: VBoxContainer
var _summary: Label


func _ready() -> void:
	look = LookSource.get_look().duplicate_look()
	_build_ui()
	_refresh_tab_visibility()
	_rebuild_preview()
	_show_tab("hair")


# ------------------------------------------------------------------ layout

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var brewery := LookSource.brewery_name()
	root.add_child(_kicker("Your brewer" + ("" if brewery.is_empty() else " · " + brewery)))
	root.add_child(_heading("Build your brewer"))

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# ---- left: live 4-direction turnaround ----
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.custom_minimum_size = Vector2(300, 0)
	cols.add_child(left)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _panel_style())
	frame.custom_minimum_size = Vector2(300, 260)
	left.add_child(frame)

	_stage = Node2D.new()
	frame.add_child(_stage)
	for i in 4:
		var s := AnimatedSprite2D.new()
		s.centered = true
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.scale = Vector2(4, 4)
		s.position = Vector2(42 + i * 72, 128)
		_stage.add_child(s)
		_sprites.append(s)

	var dir_row := HBoxContainer.new()
	dir_row.add_theme_constant_override("separation", 0)
	left.add_child(dir_row)
	for name in ["down", "right", "up", "left"]:
		var l := _label(name)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dir_row.add_child(l)

	_summary = Label.new()
	_summary.add_theme_font_size_override("font_size", 14)
	_summary.add_theme_color_override("font_color", HI)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_summary)

	# ---- right: tabs + options ----
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 18)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	right.add_child(tab_row)
	for t in TABS:
		var b := Button.new()
		b.text = t["label"]
		b.custom_minimum_size = Vector2(0, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 14)
		b.set_meta("tab", t["id"])
		b.pressed.connect(func(): _show_tab(t["id"]))
		tab_row.add_child(b)
		_tab_buttons.append(b)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)

	_options_box = VBoxContainer.new()
	_options_box.add_theme_constant_override("separation", 12)
	_options_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_options_box)

	# ---- footer ----
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root.add_child(footer)

	if not back_scene.is_empty():
		var back := Button.new()
		back.text = "←  Back"
		back.custom_minimum_size = Vector2(140, 48)
		back.pressed.connect(func(): get_tree().change_scene_to_file(back_scene))
		footer.add_child(back)

	var random := Button.new()
	random.text = "Surprise me"
	random.custom_minimum_size = Vector2(160, 48)
	random.pressed.connect(_randomise)
	footer.add_child(random)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var start := Button.new()
	start.text = "Open the brewery  →"
	start.custom_minimum_size = Vector2(240, 48)
	start.pressed.connect(_on_start)
	footer.add_child(start)


# ------------------------------------------------------------------ tabs

func _show_tab(id: String) -> void:
	_tab = id
	for b in _tab_buttons:
		var on: bool = String(b.get_meta("tab")) == id
		b.add_theme_color_override("font_color", HI if on else DIM)
	_populate()


func _populate() -> void:
	for child in _options_box.get_children():
		child.queue_free()

	match _tab:
		"body":
			_add_body_options()
		"hair":
			_add_option_grid("hair", func(o): return look.hairstyle == o["id"],
				func(o): look.hairstyle = o["id"])
		"hats":
			_add_option_grid("hats", func(o): return look.hat == o["id"],
				func(o): look.hat = o["id"])
			_add_note("Headwear sits over the hairstyle — a ponytail or braids still show below a cap.")
		"facial_hair":
			_add_option_grid("facial_hair", func(o): return look.facial_hair == o["id"],
				func(o): look.facial_hair = o["id"])
		"accessories":
			_add_option_grid("accessories", func(o): return look.accessory == o["id"],
				func(o): look.accessory = o["id"])
			_add_note("Glasses, shades and freckles sit on the face; a towel or pendant rides over the outfit. Drawn over everything else.")
		"colour":
			_add_hair_colours()
			_add_beard_colours()
			_add_highlights()
		"outfits":
			_add_option_grid("outfits", func(o): return look.outfit == o["id"],
				func(o): look.outfit = o["id"])
		"cloth":
			_add_swatch_row("Shirt", "shirt", func(): return look.shirt_color,
				func(c): look.shirt_color = c)
			_add_swatch_row("Apron / bib", "apron", func(): return look.apron_color,
				func(c): look.apron_color = c)
			_add_swatch_row("Trousers", "pants", func(): return look.pants_color,
				func(c): look.pants_color = c)
			_add_swatch_row("Boots", "shoes", func(): return look.shoe_color,
				func(c): look.shoe_color = c)
			_add_swatch_row("Accent", "accent", func(): return look.accent_color,
				func(c): look.accent_color = c)
			_add_note("Accent shows on stripes, flannel check and hoodie drawstrings.")


func _add_body_options() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_options_box.add_child(row)
	for opt in [{"id": "masc", "label": "Masculine"}, {"id": "fem", "label": "Feminine"}]:
		var on: bool = look.body == opt["id"]
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 176)
		b.clip_contents = true
		b.pressed.connect(func():
			look.body = opt["id"]
			# Female brewers wear no facial hair — hide that tab and leave it if on it.
			if look.body == "fem" and _tab == "facial_hair":
				_tab = "body"
			_refresh_tab_visibility()
			_rebuild_preview()
			_populate())

		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.add_theme_constant_override("separation", 2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(box)

		var probe := look.duplicate_look()
		probe.body = opt["id"]
		var pic := TextureRect.new()
		pic.texture = CharacterBuilder.preview_texture(probe, "front")
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(pic)

		var lbl := Label.new()
		lbl.text = opt["label"]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", HI if on else DIM)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(lbl)

		row.add_child(b)
	_add_swatch_row("Skin tone", "skin", func(): return look.skin_color,
		func(c): look.skin_color = c)
	_add_note("Feminine brewers wear no facial hair.")


# Facial-hair tab is hidden for feminine brewers (they wear none).
func _refresh_tab_visibility() -> void:
	for b in _tab_buttons:
		if String(b.get_meta("tab")) == "facial_hair":
			b.visible = look.body != "fem"


func _add_option_grid(kind: String, is_on: Callable, apply: Callable) -> void:
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_options_box.add_child(grid)

	for o in CharacterBuilder.options(kind):
		var on: bool = is_on.call(o)
		var b := Button.new()
		b.custom_minimum_size = Vector2(92, 112)
		b.clip_contents = true
		b.pressed.connect(func():
			apply.call(o)
			_rebuild_preview()
			_populate())

		# Stack the sprite with its NAME BELOW it, so the label never draws on top
		# of the character. Contents ignore the mouse so the Button still gets clicks.
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.add_theme_constant_override("separation", 2)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(box)

		var pic := TextureRect.new()
		pic.texture = _thumb(kind, o["id"])
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(pic)

		var lbl := Label.new()
		lbl.text = o.get("label", o["id"])
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_color_override("font_color", HI if on else DIM)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(lbl)

		grid.add_child(b)


func _thumb(kind: String, id: String) -> ImageTexture:
	var probe := look.duplicate_look()
	match kind:
		"hair":
			probe.hairstyle = id
			probe.hat = "none"
		"hats":
			probe.hat = id
		"facial_hair":
			probe.facial_hair = id
			probe.hat = "none"
		"outfits":
			probe.outfit = id
			probe.hat = "none"
		"accessories":
			probe.accessory = id
	return CharacterBuilder.preview_texture(probe, "front")


func _add_hair_colours() -> void:
	var natural := []
	var dyed := []
	for c in CharacterBuilder.hair_swatches():
		if c.get("dyed", false):
			dyed.append(c)
		else:
			natural.append(c)
	_add_colour_list("Hair — natural", natural, func(): return look.hair_color,
		func(col): look.hair_color = col)
	_add_colour_list("Hair — dyed", dyed, func(): return look.hair_color,
		func(col): look.hair_color = col)


func _add_beard_colours() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_options_box.add_child(box)
	box.add_child(_label("Facial hair colour"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	var match_btn := Button.new()
	match_btn.text = "Match hair"
	match_btn.custom_minimum_size = Vector2(120, 40)
	match_btn.add_theme_color_override("font_color", HI if look.beard_matches_hair else DIM)
	match_btn.pressed.connect(func():
		look.beard_matches_hair = true
		_rebuild_preview()
		_populate())
	row.add_child(match_btn)

	for c in CharacterBuilder.hair_swatches():
		var hex: String = c["value"]
		var b := _swatch(hex, not look.beard_matches_hair and look.beard_color == Color(hex))
		b.tooltip_text = c.get("name", hex)
		b.pressed.connect(func():
			look.beard_matches_hair = false
			look.beard_color = Color(hex)
			_rebuild_preview()
			_populate())
		row.add_child(b)


func _add_highlights() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_options_box.add_child(box)
	box.add_child(_label("Highlights"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for h in CharacterBuilder.swatches("highlight_styles"):
		var b := Button.new()
		b.text = h["label"]
		b.tooltip_text = h.get("note", "")
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_color_override("font_color", HI if look.highlight_style == h["id"] else DIM)
		b.pressed.connect(func():
			look.highlight_style = h["id"]
			_rebuild_preview()
			_populate())
		row.add_child(b)

	if look.highlight_style == "none":
		return

	box.add_child(_label("Highlight colour"))
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	box.add_child(crow)

	var auto_btn := Button.new()
	auto_btn.text = "Auto"
	auto_btn.custom_minimum_size = Vector2(90, 40)
	auto_btn.add_theme_color_override("font_color", HI if look.highlight_auto else DIM)
	auto_btn.pressed.connect(func():
		look.highlight_auto = true
		_rebuild_preview()
		_populate())
	crow.add_child(auto_btn)

	var seen := {}
	for c in CharacterBuilder.swatches("highlight"):
		var v = c["value"]
		if typeof(v) != TYPE_STRING or v == "auto":
			continue
		var hex: String = v
		seen[hex.to_lower()] = true
		var b := _swatch(hex, not look.highlight_auto and look.highlight_color == Color(hex))
		b.tooltip_text = c.get("name", hex)
		b.pressed.connect(func():
			look.highlight_auto = false
			look.highlight_color = Color(hex)
			_rebuild_preview()
			_populate())
		crow.add_child(b)

	# Natural hair tones also make good highlights (subtle, tonal — e.g. a lighter
	# brown over black). Appended after the dyed set, de-duped against it.
	for c in CharacterBuilder.hair_swatches():
		if bool(c.get("dyed", false)):
			continue
		var hhex: String = String(c["value"])
		if seen.has(hhex.to_lower()):
			continue
		seen[hhex.to_lower()] = true
		var hb := _swatch(hhex, not look.highlight_auto and look.highlight_color == Color(hhex))
		hb.tooltip_text = c.get("name", hhex)
		hb.pressed.connect(func():
			look.highlight_auto = false
			look.highlight_color = Color(hhex)
			_rebuild_preview()
			_populate())
		crow.add_child(hb)


func _add_colour_list(title: String, list: Array, getter: Callable, setter: Callable) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_options_box.add_child(box)
	box.add_child(_label(title))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for c in list:
		var hex: String = c["value"]
		var b := _swatch(hex, getter.call() == Color(hex))
		b.tooltip_text = c.get("name", hex)
		b.pressed.connect(func():
			setter.call(Color(hex))
			_rebuild_preview()
			_populate())
		row.add_child(b)


func _add_swatch_row(title: String, kind: String, getter: Callable, setter: Callable) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_options_box.add_child(box)
	box.add_child(_label(title))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	for hex in CharacterBuilder.swatches(kind):
		var b := _swatch(hex, getter.call() == Color(hex))
		b.pressed.connect(func():
			setter.call(Color(hex))
			_rebuild_preview()
			_populate())
		row.add_child(b)


func _add_note(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", DIM)
	_options_box.add_child(l)


# ------------------------------------------------------------------ preview

func _rebuild_preview() -> void:
	var frames := CharacterBuilder.build_frames(look)
	var anims := ["walk_down", "walk_side", "walk_up", "walk_side"]
	for i in _sprites.size():
		var s := _sprites[i]
		s.sprite_frames = frames
		s.offset = CharacterBuilder.SPRITE_OFFSET
		s.flip_h = i == 3
		s.play(anims[i])
	_summary.text = "%s · %s · %s — %s" % [
		_option_label("hair", look.hairstyle),
		_option_label("hats", look.hat),
		_option_label("facial_hair", look.facial_hair),
		_option_label("outfits", look.outfit),
	]


func _option_label(kind: String, id: String) -> String:
	for o in CharacterBuilder.options(kind):
		if o.get("id", "") == id:
			return o.get("label", id)
	return id


func _randomise() -> void:
	look.hairstyle = _pick(CharacterBuilder.hair_ids())
	look.hat = _pick(CharacterBuilder.hat_ids())
	look.facial_hair = _pick(CharacterBuilder.facial_hair_ids())
	look.accessory = _pick(CharacterBuilder.accessory_ids())
	look.outfit = _pick(CharacterBuilder.outfit_ids())
	var hair_list := CharacterBuilder.hair_swatches()
	if not hair_list.is_empty():
		look.hair_color = Color(hair_list[randi() % hair_list.size()]["value"])
	look.beard_matches_hair = randf() < 0.7
	look.highlight_style = ["none", "sheen", "streaks", "tips"][randi() % 4]
	look.skin_color = _pick_colour("skin", look.skin_color)
	look.shirt_color = _pick_colour("shirt", look.shirt_color)
	look.apron_color = _pick_colour("apron", look.apron_color)
	look.pants_color = _pick_colour("pants", look.pants_color)
	look.shoe_color = _pick_colour("shoes", look.shoe_color)
	look.accent_color = _pick_colour("accent", look.accent_color)
	_rebuild_preview()
	_populate()


func _pick(list: Array) -> String:
	if list.is_empty():
		return ""
	return list[randi() % list.size()]


func _pick_colour(kind: String, fallback: Color) -> Color:
	var list := CharacterBuilder.swatches(kind)
	if list.is_empty():
		return fallback
	return Color(String(list[randi() % list.size()]))


func _on_start() -> void:
	LookSource.set_look(look)

	# Overlay flow (Liquid Bliss): the game is already running underneath, so
	# don't swap scenes or re-run start_game(). Hand back to the chain and close.
	if as_overlay:
		var cb := on_done
		var host := overlay_host
		# Clear the statics so a later new game doesn't inherit this one's callback.
		as_overlay = false
		on_done = Callable()
		overlay_host = null
		if cb.is_valid():
			cb.call()
		if host != null and is_instance_valid(host):
			host.queue_free()
		else:
			queue_free()
		return

	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		if gm.has_method("begin_new_game"):
			gm.begin_new_game()
		elif gm.has_method("start_game"):
			gm.start_game()
	get_tree().change_scene_to_file(next_scene)


# ------------------------------------------------------------------ ui bits

func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = PANEL
	s.border_color = LINE
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	return s


func _swatch(hex: String, on: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(34, 34)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(hex)
	s.set_corner_radius_all(3)
	s.set_border_width_all(2)
	s.border_color = HI if on else LINE
	for state in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(state, s)
	return b


func _kicker(t: String) -> Label:
	var l := Label.new()
	l.text = t.to_upper()
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", DIM)
	return l


func _heading(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 36)
	l.add_theme_color_override("font_color", INK)
	return l


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t.to_upper()
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", DIM)
	return l
