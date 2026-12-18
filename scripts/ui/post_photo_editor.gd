# post_photo_editor.gd — the PHOTO STUDIO for a social post (a CanvasLayer).
# Opened from the Marketing screen's "Edit photo" button. The player sees the post
# exactly as it'll look in the feed (brewery name, photo, caption) and edits it:
#   • drag the glass / can / caption on the photo (wheel = size), or use the
#     arrow + size buttons (controller: D-pad through the buttons, or the right
#     stick pointer to drag — PadUI cursor mode)
#   • where (place) and WHEN (time of day) the shot is taken, exposure, warmth,
#     which side the sun is on
#   • IN THE SHOT: any number of pints (any glass, incl. the player's own blown ones),
#     cans and bottles (real label art) of any beers — the whole lineup
#   • caption text, font, size, weight, colour, shadow
# The critique on the right (PostPhoto.score) updates live — it's the photo
# quality the post goes out with.
#   setup(photo, sm, borough_name) before add_child; emits done(photo) or closed.
extends CanvasLayer

signal done(photo: Dictionary)
signal closed

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.62, 0.60, 0.54)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_BAD    := Color(0.92, 0.45, 0.40)
const MOVE_STEP: float = 0.025

var _photo: Dictionary = {}
var _orig: Dictionary = {}
var _sm = null
var _borough_name: String = ""

var _view: PostPhotoView
var _score_lbl: Label
var _notes: RichTextLabel
var _place_opt: OptionButton
var _time_btns: Dictionary = {}
var _exp_slider: HSlider
var _warm_slider: HSlider
var _sun_btn: Button
var _lineup_box: VBoxContainer
var _info_cache: Dictionary = {}
var _cap_edit: TextEdit
var _font_opt: OptionButton
var _size_slider: HSlider
var _bold_slider: HSlider
var _color_btn: ColorSwatchButton
var _shadow_chk: CheckBox
var _syncing: bool = false
var _wall_box: Control = null
var _wall_slider: HSlider = null


func setup(photo: Dictionary, sm, borough_name: String = "") -> void:
	_orig = photo.duplicate(true)
	_photo = photo.duplicate(true)
	_sm = sm
	_borough_name = borough_name


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 95
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build()
	_sync_controls()
	_view.select(_first_item_key())
	_refresh_lineup()
	_on_changed()


# ── Layout ────────────────────────────────────────────────────────────────────
func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.07, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, 24)
	add_child(frame)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	frame.add_child(cols)

	# ── LEFT: the post as it'll look in the feed ──
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.add_child(left)
	var title := Label.new()
	title.text = "📷  PHOTO STUDIO — drag the beer, can and caption · scroll to resize"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COL_HEADER)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(title)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.98, 0.98, 0.97)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 0; sb.content_margin_right = 0
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", sb)
	left.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	card.add_child(cv)
	cv.add_child(_post_header())
	_view = PostPhotoView.new()
	_view.editable = true
	_view.set_render_px(720)
	var side_px: float = _photo_side()
	_view.custom_minimum_size = Vector2(side_px, side_px)
	_view.set_photo(_photo)
	_view.photo_changed.connect(_on_changed)
	_view.selection_changed.connect(_on_view_selected)
	cv.add_child(_view)
	cv.add_child(_post_footer())

	# ── RIGHT: controls ──
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(430, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cols.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	scroll.add_child(right)

	# Score + critique
	_score_lbl = Label.new()
	_score_lbl.add_theme_font_size_override("font_size", 20)
	right.add_child(_score_lbl)
	_notes = RichTextLabel.new()
	_notes.bbcode_enabled = true
	_notes.fit_content = true
	_notes.scroll_active = false
	_notes.add_theme_font_size_override("normal_font_size", 13)
	right.add_child(_notes)

	# SCENE
	var _n_where: int = right.get_child_count()
	_section(right, "WHERE & WHEN")
	_place_opt = OptionButton.new()
	for id: String in PostPhoto.BACKDROPS.keys():
		if _sm != null and _sm.spot_locked(id) and str(_photo.get("backdrop", "")) != id:
			continue          # a Heights spot you have not driven past yet
		_place_opt.add_item(str(PostPhoto.BACKDROPS[id]["label"]) + _place_cost(id))
		_place_opt.set_item_metadata(_place_opt.item_count - 1, id)
	_place_opt.item_selected.connect(func(i: int):
		_photo["backdrop"] = str(_place_opt.get_item_metadata(i))
		_snap_to_surface()
		_sync_wall()
		_on_changed())
	right.add_child(_row("Place", _place_opt))
	if _sm != null and str(_sm.spots_hint()) != "":
		var spot_lbl := Label.new()
		spot_lbl.text = str(_sm.spots_hint())
		spot_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		spot_lbl.add_theme_font_size_override("font_size", 12)
		spot_lbl.add_theme_color_override("font_color", Color(0.85, 0.75, 0.55))
		right.add_child(spot_lbl)
	# Which bit of YOUR taproom wall is behind the beer (TaproomBackdrop) — table, bar, board
	var wall_row := HBoxContainer.new()
	wall_row.add_theme_constant_override("separation", 4)
	var wl := Button.new()
	wl.text = "◀"
	wl.tooltip_text = "Slide along your taproom wall"
	wl.pressed.connect(func(): _nudge_wall(-1.0))
	wall_row.add_child(wl)
	_wall_slider = HSlider.new()
	_wall_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wall_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wall_slider.step = 1.0
	_wall_slider.value_changed.connect(func(v: float):
		if _syncing:
			return
		_photo["wall_x"] = v
		_photo.erase("wall_png")
		_on_changed())
	wall_row.add_child(_wall_slider)
	var wr := Button.new()
	wr.text = "▶"
	wr.tooltip_text = "Slide along your taproom wall"
	wr.pressed.connect(func(): _nudge_wall(1.0))
	wall_row.add_child(wr)
	_wall_box = _row("Your wall behind it — show off posters, signs, plants", wall_row)
	right.add_child(_wall_box)
	var times := GridContainer.new()
	times.columns = 3
	times.add_theme_constant_override("h_separation", 4)
	var group := ButtonGroup.new()
	for t_id: String in PostPhoto.TIME_ORDER:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = "%s  %s" % [str(PostPhoto.TIMES[t_id]["label"]), _hour_txt(int(PostPhoto.TIMES[t_id]["hour"]))]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		var tid: String = t_id
		b.pressed.connect(func():
			_photo["time"] = tid
			_on_changed())
		times.add_child(b)
		_time_btns[t_id] = b
	right.add_child(_row("Time of day", times))
	var mine_btn := Button.new()
	mine_btn.text = "📷  Use one of my own photos instead…"
	mine_btn.tooltip_text = "Put this beer into a photo you took — the brewery, the farm, the woods, the cave, your car…"
	mine_btn.pressed.connect(func(): _open_roll(func(shot: Dictionary):
		_photo = PostPhoto.to_shot(_photo, shot)
		_rebuild()))
	right.add_child(mine_btn)

	# LIGHT
	var _n_light: int = right.get_child_count()
	_section(right, "LIGHT")
	_exp_slider = _slider(-2.0, 2.0, 0.05)
	_exp_slider.value_changed.connect(func(v: float):
		if _syncing: return
		_photo["exposure"] = v
		_on_changed())
	var auto_btn := Button.new()
	auto_btn.text = "Auto"
	auto_btn.tooltip_text = "Set the exposure for this light"
	auto_btn.pressed.connect(_auto_expose)
	var exp_row := HBoxContainer.new()
	exp_row.add_child(_exp_slider)
	exp_row.add_child(auto_btn)
	_exp_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_row("Exposure", exp_row))
	_warm_slider = _slider(-1.0, 1.0, 0.05)
	_warm_slider.value_changed.connect(func(v: float):
		if _syncing: return
		_photo["warmth"] = v
		_on_changed())
	right.add_child(_row("Warmth  (cool ↔ warm)", _warm_slider))
	_sun_btn = Button.new()
	_sun_btn.pressed.connect(func():
		_photo["sun_left"] = not bool(_photo.get("sun_left", true))
		_on_changed())
	var sun_row: Control = _row("Sun", _sun_btn)
	right.add_child(sun_row)
	var _n_beer: int = right.get_child_count()

	# IN THE SHOT — the whole lineup: pints, cans, bottles, any beers
	_section(right, "IN THE SHOT — pints, cans & bottles")
	var add_row := HFlowContainer.new()
	add_row.add_theme_constant_override("h_separation", 4)
	add_row.add_theme_constant_override("v_separation", 4)
	for spec: Array in [["＋ 🍺 Pint", "glass"], ["＋ 🥫 Can / bottle", "package"]]:
		var ab := Button.new()
		ab.text = str(spec[0])
		var kind: String = spec[1]
		ab.pressed.connect(func(): _add_item(kind))
		add_row.add_child(ab)
	var all_btn := Button.new()
	all_btn.text = "＋ Every can & bottle"
	all_btn.tooltip_text = "Line up a can / bottle of every beer that has a label"
	all_btn.pressed.connect(_add_whole_lineup)
	add_row.add_child(all_btn)
	var row_btn := Button.new()
	row_btn.text = "↔ Line them up"
	row_btn.tooltip_text = "Space everything evenly in a row and size it to fit"
	row_btn.pressed.connect(func():
		_arrange_row()
		_after_lineup_change(_view.selected))
	add_row.add_child(row_btn)
	right.add_child(add_row)
	_lineup_box = VBoxContainer.new()
	_lineup_box.add_theme_constant_override("separation", 4)
	right.add_child(_lineup_box)

	# Selected element: pick + move + size (controller friendly)
	var sel_row := HBoxContainer.new()
	sel_row.add_theme_constant_override("separation", 4)
	for spec3: Array in [["◀ Prev", -1], ["Next ▶", 1]]:
		var cb := Button.new()
		cb.text = str(spec3[0])
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var d3: int = spec3[1]
		cb.pressed.connect(func(): _cycle_select(d3))
		sel_row.add_child(cb)
	var capb := Button.new()
	capb.text = "Caption"
	capb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	capb.pressed.connect(func(): _view.select("caption"))
	sel_row.add_child(capb)
	right.add_child(_row("Move / size the selected one", sel_row))
	var pad := HBoxContainer.new()
	pad.add_theme_constant_override("separation", 4)
	for spec: Array in [["◀", Vector2(-1, 0)], ["▲", Vector2(0, -1)], ["▼", Vector2(0, 1)], ["▶", Vector2(1, 0)]]:
		var b := Button.new()
		b.text = str(spec[0])
		b.custom_minimum_size = Vector2(44, 32)
		var step: Vector2 = spec[1]
		b.pressed.connect(func(): _view.nudge_pos(_view.selected, step * MOVE_STEP))
		pad.add_child(b)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(12, 0)
	pad.add_child(spacer)
	for spec2: Array in [["－ smaller", -1.0], ["＋ bigger", 1.0]]:
		var b2 := Button.new()
		b2.text = str(spec2[0])
		var dir: float = spec2[1]
		b2.pressed.connect(func(): _view.nudge_size(_view.selected, dir))
		pad.add_child(b2)
	right.add_child(pad)
	if PostPhoto.is_shot(_photo):
		# a camera-roll photo: the place + light are in the picture already —
		# swap the photo; the lineup above stages beer into it
		for i in range(_n_where, _n_light):
			(right.get_child(i) as CanvasItem).visible = false
		sun_row.visible = false
		var photo_box := VBoxContainer.new()
		photo_box.add_theme_constant_override("separation", 4)
		var hdr := Label.new()
		hdr.text = "YOUR PHOTO"
		hdr.add_theme_color_override("font_color", COL_HEADER)
		hdr.add_theme_font_size_override("font_size", 14)
		photo_box.add_child(hdr)
		var about := _dim("📷  %s" % str((_photo.get("shot", {}) as Dictionary).get("label", "Your photo")))
		about.add_theme_font_size_override("font_size", 13)
		photo_box.add_child(about)
		var prow := HBoxContainer.new()
		prow.add_theme_constant_override("separation", 4)
		var swap := Button.new()
		swap.text = "📷  Swap photo…"
		swap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swap.pressed.connect(func(): _open_roll(func(shot: Dictionary):
			_photo = PostPhoto.to_shot(_photo, shot)
			_rebuild()))
		prow.add_child(swap)
		if PostPhoto.has_beer(_photo):
			var back := Button.new()
			back.text = "🏞  Ready-made place"
			back.tooltip_text = "Back to the taproom table / bar / mountain / river / meadow"
			back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			back.pressed.connect(func():
				var tm = get_node_or_null("/root/TimeManager")
				_photo = PostPhoto.to_place(_photo, "river", int(tm.get("hour")) if tm else 18)
				_rebuild())
			prow.add_child(back)
		photo_box.add_child(prow)
		right.add_child(photo_box)
		right.move_child(photo_box, _n_where)

	# CAPTION
	_section(right, "CAPTION")
	_cap_edit = TextEdit.new()
	_cap_edit.custom_minimum_size = Vector2(0, 58)
	_cap_edit.placeholder_text = "Say something… (leave empty for no text)"
	_cap_edit.text_changed.connect(func():
		if _syncing: return
		(_photo["caption"] as Dictionary)["text"] = _cap_edit.text
		_on_changed())
	right.add_child(_cap_edit)
	_font_opt = OptionButton.new()
	for k in LiveryFontLibrary.keys():
		_font_opt.add_item(LiveryFontLibrary.display_name(str(k)))
		_font_opt.set_item_metadata(_font_opt.item_count - 1, str(k))
	_font_opt.item_selected.connect(func(i: int):
		(_photo["caption"] as Dictionary)["font"] = str(_font_opt.get_item_metadata(i))
		_on_changed())
	right.add_child(_row("Font", _font_opt))
	_size_slider = _slider(18.0, 160.0, 1.0)
	_size_slider.value_changed.connect(func(v: float):
		if _syncing: return
		(_photo["caption"] as Dictionary)["size"] = v
		_on_changed())
	right.add_child(_row("Size", _size_slider))
	_bold_slider = _slider(0.0, 2.0, 0.1)
	_bold_slider.value_changed.connect(func(v: float):
		if _syncing: return
		(_photo["caption"] as Dictionary)["bold"] = v
		_on_changed())
	right.add_child(_row("Weight", _bold_slider))
	var col_row := HBoxContainer.new()
	_color_btn = ColorSwatchButton.new()
	_color_btn.custom_minimum_size = Vector2(70, 30)
	_color_btn.dialog_title = "Caption colour"
	_color_btn.color_changed.connect(func(c: Color):
		(_photo["caption"] as Dictionary)["color"] = "#" + c.to_html(false)
		_on_changed())
	col_row.add_child(_color_btn)
	for hx: String in ["#ffffff", "#111111", "#ffa914", "#2e7d32", "#c0392b", "#1e5f8b"]:
		var q := Button.new()
		q.custom_minimum_size = Vector2(26, 26)
		var qs := StyleBoxFlat.new()
		qs.bg_color = Color(hx)
		qs.set_corner_radius_all(4)
		q.add_theme_stylebox_override("normal", qs)
		q.tooltip_text = hx
		var hh: String = hx
		q.pressed.connect(func():
			(_photo["caption"] as Dictionary)["color"] = hh
			_color_btn.color = Color(hh)
			_on_changed())
		col_row.add_child(q)
	_shadow_chk = CheckBox.new()
	_shadow_chk.text = "Shadow"
	_shadow_chk.toggled.connect(func(on: bool):
		if _syncing: return
		(_photo["caption"] as Dictionary)["shadow"] = on
		_on_changed())
	col_row.add_child(_shadow_chk)
	right.add_child(_row("Colour", col_row))

	# DONE / CANCEL
	right.add_child(HSeparator.new())
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	var ok := Button.new()
	ok.text = "✔  Use this photo"
	ok.custom_minimum_size = Vector2(0, 40)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(_on_done)
	btns.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.custom_minimum_size = Vector2(0, 40)
	cancel.pressed.connect(_on_cancel)
	btns.add_child(cancel)
	right.add_child(btns)


func _photo_side() -> float:
	var vs: Vector2 = Vector2(1280, 720)
	var vp := get_viewport()
	if vp:
		vs = vp.get_visible_rect().size
	return clampf(minf(vs.y - 190.0, vs.x - 560.0), 320.0, 760.0)


func _post_header() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(4, 0)
	h.add_child(pad)
	var av := Label.new()
	av.text = "🍺"
	av.add_theme_font_size_override("font_size", 20)
	h.add_child(av)
	var nm := Label.new()
	var gm = get_node_or_null("/root/GameManager")
	var bname: String = str(gm.get("brewery_name")) if gm else "Your Brewery"
	nm.text = bname
	nm.add_theme_font_size_override("font_size", 15)
	nm.add_theme_color_override("font_color", Color(0.10, 0.10, 0.12))
	h.add_child(nm)
	if _borough_name != "":
		var where := Label.new()
		where.text = "·  %s" % _borough_name
		where.add_theme_font_size_override("font_size", 12)
		where.add_theme_color_override("font_color", Color(0.45, 0.45, 0.50))
		h.add_child(where)
	return h


func _post_footer() -> Control:
	var f := HBoxContainer.new()
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(6, 0)
	f.add_child(pad)
	var icons := Label.new()
	icons.text = "♡   💬   ↗"
	icons.add_theme_font_size_override("font_size", 18)
	icons.add_theme_color_override("font_color", Color(0.15, 0.15, 0.18))
	f.add_child(icons)
	return f


func _section(parent: Control, txt: String) -> void:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", COL_HEADER)
	parent.add_child(HSeparator.new())
	parent.add_child(l)


func _row(label_txt: String, ctrl: Control) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var l := Label.new()
	l.text = label_txt
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", COL_DIM)
	v.add_child(l)
	v.add_child(ctrl)
	return v


func _dim(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", COL_DIM)
	return l


func _slider(lo: float, hi: float, step: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size = Vector2(200, 24)
	s.focus_mode = Control.FOCUS_ALL
	return s


func _hour_txt(h: int) -> String:
	if h == 12:
		return "12 pm"
	return "%d %s" % [h % 12, "pm" if h > 12 else "am"]


func _place_cost(id: String) -> String:
	if _sm == null:
		return ""
	var m: int = int(_sm.backdrop_minutes(id))
	return "  (+%d min)" % m if m > 0 else ""


# ── Behaviour ─────────────────────────────────────────────────────────────────
## Put the controls in step with the photo (on open).
func _sync_controls() -> void:
	_syncing = true
	for i in _place_opt.item_count:
		if str(_place_opt.get_item_metadata(i)) == str(_photo.get("backdrop", "plain")):
			_place_opt.select(i)
	_exp_slider.value = float(_photo.get("exposure", 0.0))
	_warm_slider.value = float(_photo.get("warmth", 0.0))
	var c: Dictionary = _photo.get("caption", {})
	_cap_edit.text = str(c.get("text", ""))
	for i in _font_opt.item_count:
		if str(_font_opt.get_item_metadata(i)) == str(c.get("font", "sans")):
			_font_opt.select(i)
	_size_slider.value = float(c.get("size", 64.0))
	_bold_slider.value = float(c.get("bold", 0.0))
	_color_btn.color = Color(str(c.get("color", "#ffffff")))
	_shadow_chk.button_pressed = bool(c.get("shadow", false))
	_syncing = false
	_sync_wall()


## The wall scroller only for the taproom places; its range is the wall minus a window.
func _sync_wall() -> void:
	if _wall_box == null:
		return
	_wall_box.visible = TaproomBackdrop.uses_wall(_photo)
	if not _wall_box.visible:
		return
	_syncing = true
	var r: Vector2 = TaproomBackdrop.range_x(_photo)
	_wall_slider.min_value = r.x
	_wall_slider.max_value = r.y
	_wall_slider.value = TaproomBackdrop.window(_photo).get_center().x
	_syncing = false


func _nudge_wall(dir: float) -> void:
	TaproomBackdrop.nudge(_photo, dir)
	_sync_wall()
	_on_changed()


func _on_changed() -> void:
	var t_id: String = str(_photo.get("time", "noon"))
	if _time_btns.has(t_id):
		(_time_btns[t_id] as Button).set_pressed_no_signal(true)
	_sun_btn.text = "☀ from the %s  (shadows fall %s) — flip" % [
		"left" if bool(_photo.get("sun_left", true)) else "right",
		"right" if bool(_photo.get("sun_left", true)) else "left"]
	# the caption slider follows wheel-resizing on the photo
	_syncing = true
	_size_slider.value = float((_photo.get("caption", {}) as Dictionary).get("size", 64.0))
	_syncing = false
	_view.photo = _photo
	_view.refresh()
	_refresh_score()


func _refresh_score() -> void:
	var sc: Dictionary = _sm.photo_score(_photo) if _sm else PostPhoto.score(_photo)
	var pct: int = int(round(float(sc["score"]) * 100.0))
	_score_lbl.text = "Photo quality: %d%%  %s" % [pct, _stars(float(sc["score"]))]
	_score_lbl.add_theme_color_override("font_color", COL_GOOD if pct >= 70 else (COL_HEADER if pct >= 45 else COL_BAD))
	var lines: Array = []
	for n in sc["notes"]:
		if bool(n["good"]):
			lines.append("[color=#77dd88]✔ %s[/color]" % str(n["text"]))
		else:
			lines.append("[color=#ee8877]✘ %s[/color]" % str(n["text"]))
	if lines.is_empty():
		lines.append("[color=#999988]Nothing special either way — try the light, the framing, the glass.[/color]")
	_notes.text = "\n".join(lines)


func _stars(s: float) -> String:
	var n: int = clampi(int(round(s * 5.0)), 1, 5)
	return "★".repeat(n) + "☆".repeat(5 - n)


func _on_view_selected(_which: String) -> void:
	_refresh_lineup()


## Exposure that brings this light to a correct brightness.
func _auto_expose() -> void:
	_photo["exposure"] = 0.0
	var b: float = PostPhoto.brightness(_photo)
	var e: float = clampf(-log(maxf(0.05, b)) / log(2.0), -2.0, 2.0)
	_photo["exposure"] = snappedf(e, 0.05)
	_syncing = true
	_exp_slider.value = float(_photo["exposure"])
	_syncing = false
	_on_changed()


## Changing the place sets things back down on its table / rock / bar.
func _snap_to_surface() -> void:
	PostPhoto.set_on_surface(_photo)


func _on_done() -> void:
	done.emit(_photo.duplicate(true))
	_close()


func _on_cancel() -> void:
	_close()


# ── The lineup ────────────────────────────────────────────────────────────────
func _first_item_key() -> String:
	return PostPhoto.item_key(0) if not PostPhoto.items(_photo).is_empty() else "caption"

func _info(nm: String) -> Dictionary:
	if not _info_cache.has(nm):
		_info_cache[nm] = PostPhoto.beer_info(nm)
	return _info_cache[nm]

## Beers with a can / bottle label designed.
func _labelled_beers() -> Array:
	var out: Array = []
	for nm: String in _beer_names():
		if PostPhoto.has_label(_info(nm)):
			out.append(nm)
	return out

## The beer a new pint / can should be: the selected one's, else the post's.
func _default_beer(need_label: bool) -> Dictionary:
	var cands: Array = []
	var sel: Dictionary = PostPhoto.element(_photo, _view.selected) if _view.selected != "caption" else {}
	if not sel.is_empty():
		cands.append(str((sel.get("beer", {}) as Dictionary).get("name", "")))
	cands.append(str((_photo.get("beer", {}) as Dictionary).get("name", "")))
	for nm: String in cands:
		if nm != "" and (not need_label or PostPhoto.has_label(_info(nm))):
			return _info(nm)
	var pool: Array = _labelled_beers() if need_label else _beer_names()
	return _info(str(pool[0])) if not pool.is_empty() else {}

## The table line new things stand on.
func _surface() -> float:
	if PostPhoto.is_shot(_photo):
		var its: Array = PostPhoto.items(_photo)
		var y: float = 0.0
		for it in its:
			y = maxf(y, float(it.get("y", 0.0)))
		return y if y > 0.0 else 0.76      # above the caption line
	return float((PostPhoto.BACKDROPS.get(str(_photo.get("backdrop", "plain")), PostPhoto.BACKDROPS["plain"]) as Dictionary)["surface"])

## A free spot to the right of what's already there (wraps to the left edge).
func _free_x(w: float) -> float:
	var x1: float = -1.0
	for it in PostPhoto.items(_photo):
		x1 = maxf(x1, PostPhoto.item_rect(it).end.x)
	var x: float = (x1 + 0.02 + w * 0.5) if x1 > 0.0 else 0.5
	if x + w * 0.5 > 0.98:
		x = 0.06 + w * 0.5
	return x

func _add_item(kind: String) -> void:
	var its: Array = PostPhoto.items(_photo)
	if its.size() >= PostPhoto.MAX_ITEMS:
		_flash("That's the most the shot can hold (%d)." % PostPhoto.MAX_ITEMS)
		return
	var beer: Dictionary = _default_beer(kind == "package")
	if beer.is_empty():
		_flash("No beer has a can / bottle label yet — design one in the recipe book." if kind == "package" else "No beers yet — brew one first.")
		return
	var sc: float = 0.36 if kind == "package" else 0.42
	if not its.is_empty():
		sc = float((its[its.size() - 1] as Dictionary).get("scale", sc))
	var it: Dictionary = PostPhoto.make_item(kind, beer, 0.5, _surface() - (0.01 if kind == "package" else 0.0), sc)
	it["x"] = _free_x(PostPhoto.item_rect(it).size.x)
	its.append(it)
	_after_lineup_change(PostPhoto.item_key(its.size() - 1))

## A can / bottle of every labelled beer not already in the shot, then all in a row.
func _add_whole_lineup() -> void:
	var its: Array = PostPhoto.items(_photo)
	var have: Dictionary = {}
	for it in its:
		if str(it.get("kind", "")) == "package":
			have[str((it.get("beer", {}) as Dictionary).get("name", ""))] = true
	var added: int = 0
	for nm: String in _labelled_beers():
		if have.has(nm) or its.size() >= PostPhoto.MAX_ITEMS:
			continue
		its.append(PostPhoto.make_item("package", _info(nm), 0.5, _surface() - 0.01, 0.34))
		added += 1
	if added == 0:
		_flash("Every beer with a label is already in the shot." if not _labelled_beers().is_empty() else "No beer has a can / bottle label yet — design one in the recipe book.")
		return
	_arrange_row()
	_after_lineup_change(_view.selected if _view.selected != "" else _first_item_key())

## Everything in one even row across the frame, shrunk to fit if needed.
func _arrange_row() -> void:
	var its: Array = PostPhoto.items(_photo)
	if its.is_empty():
		return
	var order: Array = its.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("x", 0.5)) < float(b.get("x", 0.5)))
	var total: float = 0.0
	for it in order:
		total += PostPhoto.item_rect(it).size.x
	var gap: float = 0.015
	var room: float = 0.90 - gap * float(order.size() - 1)
	if total > room:
		var k: float = room / total
		for it in order:
			it["scale"] = maxf(0.06, float(it.get("scale", 0.4)) * k)
		total = 0.0
		for it in order:
			total += PostPhoto.item_rect(it).size.x
	var x: float = 0.5 - (total + gap * float(order.size() - 1)) * 0.5
	var surf: float = _surface()
	for it in order:
		var w: float = PostPhoto.item_rect(it).size.x
		it["x"] = x + w * 0.5
		it["y"] = surf - (0.01 if str(it.get("kind", "")) == "package" else 0.0)
		x += w + gap

func _remove_item(i: int) -> void:
	var its: Array = PostPhoto.items(_photo)
	if i < 0 or i >= its.size():
		return
	its.remove_at(i)
	_after_lineup_change(PostPhoto.item_key(mini(i, its.size() - 1)) if not its.is_empty() else "caption")

func _duplicate_item(i: int) -> void:
	var its: Array = PostPhoto.items(_photo)
	if i < 0 or i >= its.size() or its.size() >= PostPhoto.MAX_ITEMS:
		return
	var c: Dictionary = (its[i] as Dictionary).duplicate(true)
	c["x"] = _free_x(PostPhoto.item_rect(c).size.x)
	its.append(c)
	_after_lineup_change(PostPhoto.item_key(its.size() - 1))

func _set_item_beer(i: int, nm: String) -> void:
	var it: Dictionary = PostPhoto.element(_photo, PostPhoto.item_key(i))
	if it.is_empty():
		return
	var old: Dictionary = it.get("beer", {})
	var beer: Dictionary = _info(nm)
	if str(it.get("kind", "")) == "glass":
		var gid: String = str(it.get("glass_id", ""))
		if gid == "" or gid == PostPhoto.best_glass(str(old.get("style", ""))):
			it["glass_id"] = str(beer.get("glass_id", "shaker_pint"))   # was on the default → follow the beer
	else:
		it.erase("aspect")                                              # can ↔ bottle
	it["beer"] = PostPhoto._slim(beer)
	if str((_photo.get("beer", {}) as Dictionary).get("name", "")) == "":
		_photo["beer"] = beer.duplicate(true)
	_after_lineup_change(PostPhoto.item_key(i))

func _set_item_glass(i: int, gid: String) -> void:
	var it: Dictionary = PostPhoto.element(_photo, PostPhoto.item_key(i))
	if it.is_empty():
		return
	it["glass_id"] = gid
	_after_lineup_change(PostPhoto.item_key(i))

## Cycle the selection through the lineup and the caption.
func _cycle_select(dir: int) -> void:
	var keys: Array = []
	for i in PostPhoto.items(_photo).size():
		keys.append(PostPhoto.item_key(i))
	keys.append("caption")
	var at: int = keys.find(_view.selected)
	_view.select(str(keys[posmod(at + dir, keys.size())]) if at >= 0 else str(keys[0]))

func _after_lineup_change(select_key: String) -> void:
	if str((_photo.get("beer", {}) as Dictionary).get("name", "")) == "" and not PostPhoto.items(_photo).is_empty():
		_photo["beer"] = ((PostPhoto.items(_photo)[0] as Dictionary).get("beer", {}) as Dictionary).duplicate(true)
	_view.selected = ""                # force the refresh below
	_view.select(select_key)
	_on_changed()

## The list of what's in the shot, with the selected one's beer + glass pickers.
func _refresh_lineup() -> void:
	if _lineup_box == null:
		return
	for c in _lineup_box.get_children():
		_lineup_box.remove_child(c)
		c.queue_free()
	var its: Array = PostPhoto.items(_photo)
	if its.is_empty():
		_lineup_box.add_child(_dim("Nothing in the shot yet — add a pint, a can or the whole lineup ↑"))
		return
	var focus_me: Control = null
	for i in its.size():
		var it: Dictionary = its[i]
		var key: String = PostPhoto.item_key(i)
		var sel: bool = key == _view.selected
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var pick := Button.new()
		pick.text = "%s  %s" % ["🍺" if str(it.get("kind", "")) == "glass" else ("🍾" if PostPhoto._pkg_kind(it) == "bottle" else "🥫"),
			PostPhoto.item_name(it).left(44)]
		pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.toggle_mode = true
		pick.set_pressed_no_signal(sel)
		pick.add_theme_font_size_override("font_size", 12)
		var kk: String = key
		pick.pressed.connect(func(): _view.select(kk))
		row.add_child(pick)
		var ii: int = i
		var dup := Button.new()
		dup.text = "⧉"
		dup.tooltip_text = "Another one of these"
		dup.pressed.connect(func(): _duplicate_item(ii))
		row.add_child(dup)
		var rm := Button.new()
		rm.text = "✕"
		rm.tooltip_text = "Take it out of the shot"
		rm.pressed.connect(func(): _remove_item(ii))
		row.add_child(rm)
		_lineup_box.add_child(row)
		if sel:
			focus_me = pick
			_lineup_box.add_child(_item_editor(i, it))
	if focus_me != null and get_viewport() != null and get_viewport().gui_get_focus_owner() == null:
		var fm: Control = focus_me
		(func(): if is_instance_valid(fm) and fm.is_inside_tree(): fm.grab_focus()).call_deferred()

## Beer + glass pickers for item `i`.
func _item_editor(i: int, it: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_child(box)
	var is_glass: bool = str(it.get("kind", "")) == "glass"
	var cur: String = str((it.get("beer", {}) as Dictionary).get("name", ""))
	var names: Array = _beer_names() if is_glass else _labelled_beers()
	if cur != "" and not (cur in names):
		names.push_front(cur)
	var bopt := OptionButton.new()
	bopt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for nm: String in names:
		bopt.add_item(nm)
		bopt.set_item_metadata(bopt.item_count - 1, nm)
		if nm == cur:
			bopt.select(bopt.item_count - 1)
	bopt.item_selected.connect(func(k: int): _set_item_beer(i, str(bopt.get_item_metadata(k))))
	box.add_child(_row("Beer", bopt))
	if is_glass:
		var gopt := OptionButton.new()
		gopt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var style: String = str((it.get("beer", {}) as Dictionary).get("style", ""))
		var ideal: String = PostPhoto.best_glass(style)
		var gid: String = str(it.get("glass_id", "shaker_pint"))
		var mine: Array = PostPhoto.my_glasses()
		if not mine.is_empty():
			gopt.add_separator("Your hand-blown glasses")
			for g: String in mine:
				gopt.add_item("✋ " + PostPhoto.glass_label(g))
				gopt.set_item_metadata(gopt.item_count - 1, g)
			gopt.add_separator("Standard glassware")
		for g2: String in PostPhoto.GLASSES:
			gopt.add_item(PostPhoto.glass_label(g2) + ("  ★" if g2 == ideal and style != "" else ""))
			gopt.set_item_metadata(gopt.item_count - 1, g2)
		for k in gopt.item_count:
			if not gopt.is_item_separator(k) and str(gopt.get_item_metadata(k)) == gid:
				gopt.select(k)
		gopt.item_selected.connect(func(k: int): _set_item_glass(i, str(gopt.get_item_metadata(k))))
		box.add_child(_row("Glass", gopt))
		if mine.is_empty():
			box.add_child(_dim("Blow your own glasses at the glass station — they'll show up here."))
	return pad

func _flash(msg: String) -> void:
	if _notes == null:
		return
	_notes.text = "[color=#f2c04c]%s[/color]\n%s" % [msg, _notes.text]


# ── Your own photos ───────────────────────────────────────────────────────────
## Tear the studio down and build it again for the photo as it is now (after
## swapping photo / place).
func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_time_btns = {}
	_lineup_box = null
	_build()
	_sync_controls()
	_view.select(_first_item_key())
	_refresh_lineup()
	_on_changed()

## Beers you could stage in a photo: what's in the cold room / on tap, then the
## recipe book.
func _beer_names() -> Array:
	var out: Array = []
	if _sm != null and _sm.has_method("available_beers"):
		for b in _sm.available_beers():
			var nm: String = str(b.get("name", ""))
			if nm != "" and not (nm in out):
				out.append(nm)
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl != null and rl.has_method("get_names"):
		for nm2 in rl.get_names():
			if str(nm2) != "" and not (str(nm2) in out):
				out.append(str(nm2))
	return out

## Pick a photo from the camera roll (any place) → cb(shot).
func _open_roll(cb: Callable) -> void:
	var shots: Array = _sm.shots_with_tags([]) if _sm != null and _sm.has_method("shots_with_tags") else []
	var layer2 := CanvasLayer.new()
	layer2.layer = layer + 1
	layer2.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer2)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.05, 0.95)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer2.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 60; box.offset_right = -60; box.offset_top = 40; box.offset_bottom = -40
	box.add_theme_constant_override("separation", 10)
	layer2.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var t := Label.new()
	t.text = "📷  YOUR PHOTOS — pick one to put the beer in"
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", COL_HEADER)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := Button.new()
	close.text = "Cancel"
	close.pressed.connect(func(): layer2.queue_free())
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	if shots.is_empty():
		# nothing in the roll yet: teach the camera instead of showing an empty grid
		t.text = "📷  YOUR PHOTOS"
		grid.columns = 1
		grid.add_child(PhotoCamera.how_to_label())
		close.text = "Close"
		close.call_deferred("grab_focus")
		return
	for s in shots:
		var b := Button.new()
		b.custom_minimum_size = Vector2(190, 214)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.icon = PostPhoto.photo_texture({ "kind": "shot", "shot": s })
		b.text = str(s.get("label", "Photo")).left(26)
		b.add_theme_font_size_override("font_size", 11)
		var shot: Dictionary = s
		b.pressed.connect(func():
			layer2.queue_free()
			cb.call(shot))
		grid.add_child(b)
	(grid.get_child(0) as Control).call_deferred("grab_focus")


func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()
