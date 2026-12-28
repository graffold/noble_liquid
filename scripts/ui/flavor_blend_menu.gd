# flavor_blend_menu.gd — the blending table: mix flavors from the shelf into one of your own
# (FlavorSupplyState.create_blend). Opened from the computer's Flavors tab.
#
# Laid out like the Sour Blending Tank's bench trial and the cellar's Blending Vat: every flavor has a
# card with its own spider chart (FlavorWheel) and a percent slider, and the big chart shows the blend
# moving as the percentages change. They always make 100 (FlavorSupplyState.set_share). The table says
# how much each taste changed and which flavor did it. Nothing is used up until "Mix it".
class_name FlavorBlendMenu
extends CanvasLayer

const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const GOOD := Color(0.6, 0.9, 0.6)
const BAD := Color(1.0, 0.6, 0.45)
const HELD := Color(0.85, 0.85, 0.85, 0.9)
const PCT_STEP := 5.0
const OZ_STEP := 4.0
const OZ_MAX := 128.0
const OZ_START := 16.0

var start: Dictionary = {}       # a recipe to begin from: item → parts
var _shares: Dictionary = {}     # item → percent, 100 together
var _oz := OZ_START
var _held: Dictionary = {}       # the blend's tastes kept to compare with, {} = the flavor there's most of
var _cards: Dictionary = {}      # item → { slider, value, color, tastes }
var _msg: Label
var _chart: NoteSpiderChart
var _table: GridContainer
var _taste: RichTextLabel
var _amount: HSlider
var _amount_lbl: Label
var _name: LineEdit
var _mix_btn: Button
var _hold_btn: Button

func _fs():
	return get_node_or_null("/root/FlavorSupplyState")

func _ready() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -620; panel.offset_right = 620; panel.offset_top = -345; panel.offset_bottom = 345
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.1, 0.12, 0.97)
	sb.border_color = Color(0.75, 0.6, 0.35)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	v.add_child(body)
	_msg = _cell("", 12, DIM)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_msg)
	v.add_child(_btn("Close", _close))
	_build(body)
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(body)

func _build(body: VBoxContainer) -> void:
	var fs = _fs()
	var keys: Array = fs.stock.keys()
	keys.sort_custom(func(a, b): return _share_of(a) > _share_of(b) if _share_of(a) != _share_of(b) else fs.item_name(a) < fs.item_name(b))
	var title := _cell("The blending table: mix two to four flavors into one of your own", 16, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 212)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)
	var colors: Array = SourBlendTank.PART_COLORS.filter(func(c): return c.s > 0.1)      # gray is the dashed line's
	for i in keys.size():
		row.add_child(_flavor_card(fs, keys[i], colors[i % colors.size()]))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	body.add_child(bottom)
	_chart = NoteSpiderChart.new()
	_chart.custom_minimum_size = Vector2(400, 330)
	_chart.label_size = 12
	_chart.label_pad = 56.0
	bottom.add_child(_chart)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 5)
	bottom.add_child(right)
	_table = GridContainer.new()
	_table.columns = 4
	_table.add_theme_constant_override("h_separation", 18)
	_table.add_theme_constant_override("v_separation", 0)
	right.add_child(_table)
	_taste = _rich(13)
	_taste.custom_minimum_size = Vector2(0, 40)
	right.add_child(_taste)
	var how := HBoxContainer.new()
	how.add_theme_constant_override("separation", 10)
	right.add_child(how)
	_amount = HSlider.new()
	_amount.min_value = OZ_STEP
	_amount.max_value = OZ_MAX
	_amount.step = OZ_STEP
	_amount.custom_minimum_size = Vector2(220, 22)
	_amount.focus_mode = Control.FOCUS_ALL
	_amount.set_value_no_signal(_oz)
	_amount.value_changed.connect(func(x):
		_oz = x
		_redraw())
	how.add_child(_amount)
	_amount_lbl = _cell("", 12, INK)
	how.add_child(_amount_lbl)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	right.add_child(buttons)
	buttons.add_child(_cell("Name it:", 13, INK))
	_name = LineEdit.new()
	_name.max_length = FlavorSupplyState.NAME_MAX
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(_name)
	_mix_btn = _btn("Mix it", _mix)
	buttons.add_child(_mix_btn)
	_hold_btn = _btn("Compare from here", _hold)
	buttons.add_child(_hold_btn)

	var total := 0.0
	for k in start:
		if _cards.has(k):
			total += float(start[k])
	for k in start:
		if _cards.has(k):
			_shares[k] = float(start[k]) * 100.0 / total
	_redraw()

func _share_of(k: String) -> float:
	return float(start.get(k, 0.0))

func _flavor_card(fs, key: String, col: Color) -> Control:
	var tastes := FlavorWheel.of(fs.item_notes(key))
	var stars: Array = (fs.stock[key] as Dictionary).keys().map(func(s): return str(s).to_float())
	stars.sort()
	stars.reverse()
	var card := _card(fs.item_name(key), "%.0f oz · %s" % [fs.total_oz(key), ", ".join(stars.map(func(s): return FlavorSupplyState.stars_text(s)))], tastes, col)
	var h := HBoxContainer.new()
	card.get_child(0).add_child(h)
	var sl := HSlider.new()
	sl.max_value = 100.0
	sl.step = PCT_STEP
	sl.custom_minimum_size = Vector2(120, 20)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.focus_mode = Control.FOCUS_ALL
	sl.value_changed.connect(func(v): _set_pct(key, v))
	h.add_child(sl)
	var val := _cell("0%", 13, INK)
	val.custom_minimum_size = Vector2(44, 0)
	h.add_child(val)
	_cards[key] = {"slider": sl, "value": val, "color": col, "tastes": tastes}
	return card

func _set_pct(key: String, pct: float) -> void:
	if not _shares.has(key) and _shares.size() >= FlavorSupplyState.MAX_PARTS:
		_redraw()
		_say("Four flavors is plenty. Slide one down to 0 first.", BAD)
		return
	_shares = FlavorSupplyState.set_share(_shares, key, pct)
	_redraw()

func _redraw() -> void:
	var fs = _fs()
	for k in _cards:
		var pct := float(_shares.get(k, 0.0))
		_cards[k].slider.set_value_no_signal(pct)
		_cards[k].value.text = "%d%%" % roundi(pct)
		_cards[k].value.add_theme_color_override("font_color", _cards[k].color if pct > 0.0 else DIM)
	var why: String = fs.mix_block(_shares, _oz)
	_mix_btn.disabled = why != ""
	_hold_btn.disabled = _shares.is_empty()
	_amount_lbl.text = "Make %.0f oz" % _oz
	_name.placeholder_text = _idea() if _shares.size() > 1 else "Your flavor's name"

	var notes: Dictionary = fs.blend_notes(_shares)
	var tastes: Dictionary = FlavorWheel.of(notes) if not _shares.is_empty() else {}
	var from := _compare_with()
	var layers: Array = _shares.keys().map(func(k): return {"values": _cards[k].tastes, "color": _cards[k].color, "width": 1.0})
	if not tastes.is_empty():
		layers.append({"values": from.tastes, "color": HELD, "dashed": true, "width": 1.5})
		layers.append({"values": tastes, "color": SourBlendTank.BLEND_COLOR, "fill": true, "width": 2.5})
	_chart.score_values = tastes
	_chart.score_color = SourBlendTank.BLEND_COLOR
	_chart.set_chart(FlavorWheel.SPOKES, layers, 1.0)
	_fill_table(tastes, from)
	_describe(notes)
	if _shares.size() > 1 and why != "":
		_say(why, BAD)
	else:
		_say("Change is measured from %s (dashed line)." % from.name if not _shares.is_empty() else "", DIM)

## What the changes are measured from: the blend you kept, else the flavor there's most of.
func _compare_with() -> Dictionary:
	if not _held.is_empty():
		return {"tastes": _held, "name": "the blend you kept"}
	var top := _by_share()
	return {"tastes": _cards[top[0]].tastes, "name": "%s alone" % _fs().item_name(top[0])} if not top.is_empty() else {"tastes": {}, "name": ""}

func _by_share() -> Array:
	var keys: Array = _shares.keys()
	keys.sort_custom(func(a, b): return _shares[a] > _shares[b])
	return keys

func _idea() -> String:
	return FlavorSupplyState.suggest_name(_by_share().map(func(k): return _fs().item_name(k)))

func _fill_table(tastes: Dictionary, from: Dictionary) -> void:
	for c in _table.get_children():
		_table.remove_child(c)
		c.queue_free()
	for h in ["Taste (0-10)", "Blend", "Change", "Where it comes from (taste × share)"]:
		_table.add_child(_cell(h, 11, DIM))
	for s in FlavorWheel.SPOKES:
		_table.add_child(_cell(NoteSpiderChart.note_name(s), 12, INK))
		if tastes.is_empty():
			for i in 3:
				_table.add_child(_cell("", 12, DIM))
			continue
		var now := NoteSpiderChart.score(float(tastes[s]))
		var d := now - NoteSpiderChart.score(float(from.tastes[s]))
		_table.add_child(_cell("%.1f" % now, 12, SourBlendTank.BLEND_COLOR))
		_table.add_child(_cell("▲ +%.1f" % d if d >= 0.05 else ("▼ %.1f" % d if d <= -0.05 else "same"), 12, INK if absf(d) >= 0.05 else DIM))
		var sums: Array = _by_share().filter(func(k): return float(_cards[k].tastes[s]) > 0.0).map(func(k):
			return "[color=#%s]%.1f × %d%%[/color]" % [_cards[k].color.to_html(false), NoteSpiderChart.score(float(_cards[k].tastes[s])), roundi(_shares[k])])
		var rt := _rich(12)
		rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		rt.text = " + ".join(sums)
		_table.add_child(rt)

## What drinkers would make of it, by the same rules that score the seltzer.
func _describe(notes: Dictionary) -> void:
	if _shares.is_empty():
		_taste.text = "Slide a flavor up to start: the first one is 100%. Then slide up another, and the rest make room for it."
		return
	var fk = get_node_or_null("/root/FlavorKnowledge")
	var a := FlavorAppealCalculator.evaluate(FlavorProfile.from_dict(notes), 0.0, fk.bridge_set() if fk else {})
	var pts := func(score: float) -> String:
		var p := (score - 50.0) / 50.0 * BeerQualityCalculator.FLAVOR_MAX_ADJ
		return "[color=#%s]%+.1f[/color]" % [(GOOD if p >= 0.0 else BAD).to_html(false), p]
	var fit := "One clear flavor."
	if a.note_count > 1:
		fit = "They go well together." if a.coherence >= 0.99 else ("They almost go together." if a.coherence >= 0.5 else "They fight each other.")
	_taste.text = "[color=#%s]Tastes like %s.[/color] %s\nIn a seltzer, drinkers give it %s points and judges %s." % [GOLD.to_html(false),
		FlavorLabPage.notes_text(notes), fit, pts.call(a.public_score), pts.call(a.judge_score)]

func _hold() -> void:
	_held = FlavorWheel.of(_fs().blend_notes(_shares))
	_redraw()

func _mix() -> void:
	var fs = _fs()
	var id: String = fs.create_blend(_name.text if _name.text.strip_edges() != "" else _idea(), _shares, _oz)
	if id == "":
		_redraw()
		return
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("Mixed %.0f oz of %s. The recipe is saved in the Flavors tab." % [_oz, fs.item_name(id)], 4.0)
	_close()

func _say(text: String, col: Color) -> void:
	_msg.text = text
	_msg.add_theme_color_override("font_color", col)

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

## A name, a line about it, and its own little spider chart on the same spokes as all the others.
func _card(title: String, info: String, tastes: Dictionary, col: Color) -> PanelContainer:
	var card := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.15, 0.17)
	sb.border_color = col
	sb.border_width_top = 3
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	card.add_child(v)
	for line in [_cell(title, 12, col), _cell(info, 11, DIM)]:
		line.custom_minimum_size = Vector2(190, 0)
		line.clip_text = true
		v.add_child(line)
	var ch := NoteSpiderChart.new()
	ch.custom_minimum_size = Vector2(190, 116)
	ch.label_size = 9
	ch.label_pad = 20.0
	ch.show_names = false
	ch.score_values = tastes
	ch.score_color = col
	ch.set_chart(FlavorWheel.SPOKES, [{"values": tastes, "color": col, "fill": true, "width": 1.5}], 1.0)
	v.add_child(ch)
	return card

func _cell(t: String, font_px: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", col)
	return l

func _rich(font_px: int) -> RichTextLabel:
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_size_override("normal_font_size", font_px)
	rt.add_theme_color_override("default_color", INK)
	return rt

func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 32)
	b.pressed.connect(cb)
	return b
