extends CanvasLayer
## tasting_card.gd — the read-out from tasting a sample (taster-judging-system).
##
## The CHARACTER tastes; the player decides what to do about it. No guessing:
##   • tongue bars (bitter / sweet / tart / body) — everyone tastes these
##   • the mouthfeel scale, Dry & light ↔ Sweet & big
##   • nose notes the player's palate caught: clear ones named, faint ones
##     fuzzy ("Mango… or pineapple?"), faults first
##   • a Compare button on fuzzy / unnamed notes when a reference is on hand
##     (rub the hop, chew the grain) — settles it and teaches the note's name
## A spider chart of what was CAUGHT sits beside it.
##
## Open with:
##   var card = preload("res://scripts/ui/tasting_card.gd").new()
##   card.setup("FMT #3 — Hazy Thing", profile, {"ibu":..,"body_score":..,"faults":{..},"seed_key":..}, "brew12")
##   get_tree().current_scene.add_child(card)
## A MenuStack menu: pauses the game, PadUI focuses buttons, B / Esc close.

const W := 760.0
const COL_TEXT := Color(0.96, 0.93, 0.86)
const COL_DIM := Color(0.70, 0.66, 0.58)
const COL_GOOD := Color(0.55, 0.90, 0.55)
const COL_FUZZY := Color(0.95, 0.82, 0.50)
const COL_FAULT := Color(1.0, 0.55, 0.45)
const COL_BAR := Color(0.86, 0.70, 0.42)

const TONGUE_ORDER := ["bitter", "sweet", "tart", "body"]
const TONGUE_LABEL := {"bitter": "Bitter", "sweet": "Sweet", "tart": "Sour", "body": "Body"}

var _title: String = ""
var _profile: FlavorProfile = null
var _ctx: Dictionary = {}
var _sample_id: String = ""

var _result: Dictionary = {}       # first taste (XP, repeat)
var _read: Taster.TasteRead = null
var _settled: Dictionary = {}      # note_key → true, confirmed on this card
var _message: String = ""
var _root_box: Control = null
var _closed := false

signal closed


func setup(title: String, profile: FlavorProfile, ctx: Dictionary, sample_id: String) -> void:
	_title = title
	_profile = profile
	_ctx = ctx
	_sample_id = sample_id


func _ready() -> void:
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("push"):
		ms.push()
	_result = Tasting.taste(_profile, _ctx, _sample_id)
	_read = _result.get("read")
	_build()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if _closed:
		return
	_closed = true
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("pop"):
		ms.pop()
	closed.emit()
	queue_free()


# ─── Confirming a note ───────────────────────────────────────────────────────

func _on_compare(note_key: String) -> void:
	var res: Dictionary = Tasting.confirm(note_key)
	_message = str(res.get("msg", ""))
	if bool(res.get("ok", false)):
		_settled[note_key] = true
		var xp: float = float(res.get("xp", 0.0))
		if xp > 0.0:
			_message += "  (+%.1f Palate)" % xp
	# Re-read with the grown library (no extra time or XP), then rebuild.
	_read = Taster.for_player().read(_profile, _ctx)
	_rebuild()


func _rebuild() -> void:
	if _root_box:
		_root_box.queue_free()
		_root_box = null
	_build()


# ─── Layout ──────────────────────────────────────────────────────────────────

func _build() -> void:
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(holder)
	_root_box = holder

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(W, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.09, 0.07, 0.97)
	sb.border_color = COL_BAR
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(W - 28, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	scroll.add_child(vb)

	# ── header ──
	vb.add_child(_label("👅  Tasting — %s" % _title, 18, COL_TEXT))
	vb.add_child(_label(_palate_line(), 12, COL_DIM))
	var xp_line := _xp_line()
	if xp_line != "":
		var col := COL_GOOD if float(_result.get("xp", 0.0)) > 0.0 else COL_DIM
		var xl := _label(xp_line, 12, col)
		xl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(xl)
	vb.add_child(HSeparator.new())

	# ── chart (what you caught) | tongue + mouthfeel ──
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	vb.add_child(top)
	var chart := FlavorRadarChart.new()
	chart.custom_minimum_size = Vector2(300, 270)
	top.add_child(chart)
	chart.set_data(FlavorRadar.from_profile(_caught_profile(),
			float(_ctx.get("ibu", -1.0)), float(_ctx.get("body_score", -1.0))))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	top.add_child(right)
	right.add_child(_label("On the tongue", 14, COL_BAR))
	for k in TONGUE_ORDER:
		right.add_child(_tongue_row(str(TONGUE_LABEL[k]), float(_read.tongue.get(k, 0.0))))
	right.add_child(HSeparator.new())
	right.add_child(_label("Mouthfeel — %s" % _read.mouthfeel_text, 14, COL_BAR))

	vb.add_child(HSeparator.new())

	# ── nose ──
	vb.add_child(_label("What you pick out", 14, COL_BAR))
	if _read.notes.is_empty():
		vb.add_child(_label("Nothing stands out to you — it just tastes like beer.", 13, COL_DIM))
	for r in _read.notes:
		vb.add_child(_note_row(r))
	if _read.missed > 0:
		var more := _label("There's more going on in this one than you can pick out yet.", 12, COL_DIM)
		more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(more)

	if _message != "":
		vb.add_child(HSeparator.new())
		var m := _label("🔎  " + _message, 13, COL_GOOD)
		m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(m)

	var close_btn := Button.new()
	close_btn.text = "Done  [Esc]"
	close_btn.custom_minimum_size = Vector2(180, 34)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_close)
	vb.add_child(close_btn)
	close_btn.call_deferred("grab_focus")

	# Keep it on a 1280×720 screen.
	scroll.custom_minimum_size.y = 0
	await get_tree().process_frame
	if is_instance_valid(scroll) and is_instance_valid(vb):
		scroll.custom_minimum_size.y = minf(vb.size.y, 620.0)


func _palate_line() -> String:
	var ls = get_node_or_null("/root/LearningSystem")
	var skill: float = float(ls.skill("palate")) if ls else 0.0
	return "Your palate: %s  (Palate %d)  ·  you can pick out %d notes at once" % [
		Taster.rank_name(_read.rank), int(skill), int(Taster.SLOTS[_read.rank])]


func _xp_line() -> String:
	var xp: float = float(_result.get("xp", 0.0))
	if xp > 0.0:
		return "+%.1f Palate — tasting teaches you." % xp
	if bool(_result.get("repeat", false)):
		return "You already tasted this today — nothing new to learn from it."
	var ls = get_node_or_null("/root/LearningSystem")
	if ls and float(ls.skill("palate")) >= float(ls.ceiling("palate")) - 0.01:
		return "Your palate is at its limit for now — study or a mentor takes you further."
	return ""


## A profile of only what was caught, for the chart: clear notes at full
## strength, fuzzy ones at half. Faults aren't flavor spokes.
func _caught_profile() -> FlavorProfile:
	var p := FlavorProfile.new()
	for r in _read.notes:
		if r.is_fault:
			continue
		var fuzzy: bool = r.fuzzy and not _settled.has(r.key)
		p.add(str(r.key), r.intensity * (0.5 if fuzzy else 1.0))
	# The tongue notes everyone tastes still shape the chart.
	for k in Taster.TONGUE_ONLY:
		if _profile and _profile.intensities.has(k):
			p.add(str(k), float(_profile.intensities[k]))
	return p


func _note_row(r) -> Control:
	var settled: bool = _settled.has(r.key)
	var fuzzy: bool = r.fuzzy and not settled
	var text: String = Taster.note_word(r.key) if settled else str(r.text)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	vb.add_child(hb)
	var icon := "⚠" if r.is_fault else ("?" if fuzzy else "•")
	var col: Color = COL_FAULT if r.is_fault else (COL_FUZZY if fuzzy else COL_TEXT)
	var ic := _label(icon, 15, col)
	ic.custom_minimum_size = Vector2(22, 0)
	hb.add_child(ic)
	var tl := _label(text, 15, col)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(tl)
	if not settled and Tasting.can_confirm(r):
		var ref: Dictionary = Tasting.find_reference(str(r.key))
		if not ref.is_empty():
			var b := Button.new()
			b.text = "%s  (%d min)" % [str(ref.label), int(Tasting.CONFIRM_MINUTES)]
			var key := str(r.key)
			b.pressed.connect(func(): _on_compare(key))
			hb.add_child(b)
		else:
			var h := _label(Tasting.reference_hint(r), 11, COL_DIM)
			h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			h.custom_minimum_size = Vector2(W - 80, 0)
			vb.add_child(h)
	elif r.is_fault and str(r.detail) == "":
		var fh := _label(Tasting.reference_hint(r), 11, COL_DIM)
		vb.add_child(fh)
	if str(r.detail) != "":
		var d := _label(str(r.detail), 12, COL_DIM)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(W - 80, 0)
		vb.add_child(d)
	return vb


func _tongue_row(name_text: String, v: float) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _label(name_text, 13, COL_TEXT)
	l.custom_minimum_size = Vector2(56, 0)
	hb.add_child(l)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(190, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var frac := clampf(v / 10.0, 0.0, 1.0)
	bar.draw.connect(func():
		bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(0.22, 0.19, 0.15))
		bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * frac, bar.size.y)), COL_BAR))
	hb.add_child(bar)
	hb.add_child(_label(_level_word(v), 12, COL_DIM))
	return hb


static func _level_word(v: float) -> String:
	if v < 1.5:
		return "none"
	if v < 3.5:
		return "light"
	if v < 6.0:
		return "medium"
	if v < 8.0:
		return "strong"
	return "very strong"


func _label(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l
