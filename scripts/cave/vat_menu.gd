# vat_menu.gd — the Blending Vat (CaveCellarState.vat), opened from the cellar menu.
# Laid out like the Sour Blending Tank's bench trial: every barrel and jar lot has a card with its own
# spider chart and a percent slider, and the big chart shows the blend moving as the percentages
# change. The percentages always make 100 (SpiritBlend.set_share). The table says how much each flavor
# changed and which barrel did it. Nothing is poured until
# "Blend and bottle", or "Pour in the vat" to leave it there and add more another day.
class_name VatMenu
extends CanvasLayer

const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const GOOD := Color(0.6, 0.9, 0.6)
const BAD := Color(1.0, 0.6, 0.45)
const HELD := Color(0.85, 0.85, 0.85, 0.9)
const PCT_STEP := 5.0
const AXES_MAX := 10

var _shares: Dictionary = {}     # source id → percent, 100 together
var _batch := 0                  # quarts to pour
var _all := true                 # keep the batch as big as it can be, until the slider's touched
var _held: Dictionary = {}       # the flavor kept to compare with, {} = the barrel there's most of
var _sources: Array = []
var _cards: Dictionary = {}      # source id → { slider, value, color, src }
var _axes: Array = []
var _scale := 0.4
var _body: VBoxContainer
var _msg: Label
var _chart: NoteSpiderChart
var _table: GridContainer
var _taste: RichTextLabel
var _amount: HSlider
var _amount_lbl: Label
var _pour_btns: Array = []

func _cc():
	return get_node_or_null("/root/CaveCellarState")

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
	sb.border_color = Color(0.6, 0.42, 0.24)          # oak
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	v.add_child(_body)
	_msg = _lbl("", 12, BAD)
	v.add_child(_msg)
	v.add_child(_btn("Close", _close))
	_rebuild()

func _rebuild() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_shares = {}
	_held = {}
	_all = true
	_cards = {}
	var cc = _cc()
	if cc.has_vat():
		_build_blend(cc)
	else:
		_body.add_child(_lbl("The Blending Vat", 18, GOLD))
		_body.add_child(_lbl("A %d gallon oak vat for the cellar. Pour barrels and jars together, and a good blend can beat every barrel that went in." % int(cc.VAT_QUARTS * Moonshine.QUART_GAL), 13, INK))
		var why: String = cc.vat_block_reason()
		_body.add_child(_btn("Build the vat (%d beams, %d planks, %d iron hoops · 1 h)" % [cc.VAT_COST.beam, cc.VAT_COST.plank, cc.VAT_COST.iron_hoop],
				func(): _do(cc.build_vat(), "Built. It smells of fresh oak."), why != ""))
		if why != "":
			_body.add_child(_lbl(why, 12, BAD))
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_body)

func _build_blend(cc) -> void:
	var held: int = cc.vat_quarts()
	_sources = cc.vat_sources()
	var in_vat: Dictionary = cc.vat_preview()
	var head := "The Blending Vat: empty, room for %d quarts" % cc.VAT_QUARTS
	if held > 0:
		head = "The Blending Vat: %d of %d quarts" % [held, cc.VAT_QUARTS]
	_body.add_child(_lbl(head, 16, GOLD))
	var flavors: Array = _sources.map(func(s): return s.flavor)
	if held > 0:
		flavors.append(in_vat.flavor)
	_axes = SourBlendTank.blend_axes(flavors, AXES_MAX)
	_scale = NoteSpiderChart.fit_scale(flavors)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 212)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_body.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)
	if held > 0:
		row.add_child(_card("In the vat", "%s · %d qt" % [Moonshine.style_name(in_vat.style), held], in_vat.flavor, HELD))
	for i in _sources.size():
		row.add_child(_source_card(_sources[i], SourBlendTank.PART_COLORS[i % SourBlendTank.PART_COLORS.size()]))
	if _sources.is_empty():
		row.add_child(_lbl("Nothing to pour. Fill a barrel or run the still. Vodka and gin stay out of the oak.", 13, DIM))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	_body.add_child(bottom)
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
	right.add_child(_taste)
	var how := HBoxContainer.new()
	how.add_theme_constant_override("separation", 10)
	right.add_child(how)
	_amount = HSlider.new()
	_amount.min_value = 0
	_amount.custom_minimum_size = Vector2(220, 22)
	_amount.focus_mode = Control.FOCUS_ALL
	_amount.value_changed.connect(func(v):
		_all = false
		_batch = int(v)
		_redraw())
	how.add_child(_amount)
	_amount_lbl = _lbl("", 12, INK)
	_amount_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_amount_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	how.add_child(_amount_lbl)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	right.add_child(buttons)
	_pour_btns = [_btn("Blend and bottle", _pour_and_bottle), _btn("Pour in the vat", _pour)]
	for b in _pour_btns:
		buttons.add_child(b)
	buttons.add_child(_btn("Compare from here", _hold))
	if held > 0:
		buttons.add_child(_btn("Bottle the vat", _bottle))
	_redraw()

func _source_card(src: Dictionary, col: Color) -> Control:
	var info := "%d qt in glass" % src.quarts
	if src.has("cell"):
		info = "%d qt · %d days · oak %d%%%s%s" % [src.quarts, src.days, roundi(src.oak * 100.0), " · musty" if src.musty else "", " · harsh" if src.harsh else ""]
	var card := _card("%s %d★" % [Moonshine.style_name(src.style), src.star], info, src.flavor, col)
	var h := HBoxContainer.new()
	card.get_child(0).add_child(h)
	var sl := HSlider.new()
	sl.max_value = 100.0
	sl.step = PCT_STEP
	sl.custom_minimum_size = Vector2(120, 20)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.focus_mode = Control.FOCUS_ALL
	sl.value_changed.connect(func(v): _set_pct(src.id, v))
	h.add_child(sl)
	var val := _lbl("0%", 13, INK)
	val.custom_minimum_size = Vector2(44, 0)
	h.add_child(val)
	_cards[src.id] = {"slider": sl, "value": val, "color": col, "src": src}
	return card

func _set_pct(id: String, pct: float) -> void:
	_shares = SpiritBlend.set_share(_shares, id, pct)
	_redraw()

func _picks() -> Dictionary:
	return SpiritBlend.split(_shares, _batch) if _batch > 0 and not _shares.is_empty() else {}

func _redraw() -> void:
	var cc = _cc()
	var have := {}
	for s in _sources:
		have[s.id] = s.quarts
	var most: int = SpiritBlend.max_batch(_shares, have, cc.VAT_QUARTS - cc.vat_quarts())
	_batch = most if _all else mini(_batch, most)
	_amount.set_block_signals(true)      # a smaller maximum moves the slider, but that isn't the player's hand
	_amount.max_value = maxi(most, 1)
	_amount.set_block_signals(false)
	_amount.editable = most > 0
	_amount.set_value_no_signal(_batch)
	for id in _cards:
		var pct := float(_shares.get(id, 0.0))
		_cards[id].slider.set_value_no_signal(pct)
		_cards[id].value.text = "%d%%" % roundi(pct)
		_cards[id].value.add_theme_color_override("font_color", _cards[id].color if pct > 0.0 else DIM)
	var picks := _picks()
	_amount_lbl.text = "Pour %d of up to %d quarts at these percentages" % [_batch, most] if most > 0 else "Set a percentage on a barrel to start"
	for b in _pour_btns:
		b.disabled = cc.pour_block_reason(picks) != ""

	# the blend, with what's already in the vat
	var t: Dictionary = cc.vat_preview(picks)
	var parts: Array = []        # { color, share, flavor }
	if not t.is_empty() and cc.vat_quarts() > 0:
		parts.append({"color": HELD, "share": float(cc.vat_quarts()) / t.quarts, "flavor": cc.vat_preview().flavor})
	for id in picks:
		if picks[id] > 0:
			parts.append({"color": _cards[id].color, "share": float(_shares[id]) / 100.0 * _batch / t.quarts, "flavor": _cards[id].src.flavor})
	var from := _compare_with(cc, picks)
	var layers: Array = parts.map(func(p): return {"values": p.flavor, "color": p.color, "width": 1.0})
	if not t.is_empty():
		layers.append({"values": from.flavor, "color": HELD, "dashed": true, "width": 1.5})
		layers.append({"values": t.flavor, "color": SourBlendTank.BLEND_COLOR, "fill": true, "width": 2.5})
	_chart.score_values = t.get("flavor", {})
	_chart.score_color = SourBlendTank.BLEND_COLOR
	_chart.set_chart(_axes, layers, _scale)
	_fill_table(t, parts, from)
	_describe(t)

## What the changes are measured from: the blend you kept, else what's in the vat, else the barrel
## there's most of.
func _compare_with(cc, picks: Dictionary) -> Dictionary:
	if not _held.is_empty():
		return {"flavor": _held, "name": "the blend you kept"}
	if cc.vat_quarts() > 0:
		return {"flavor": cc.vat_preview().flavor, "name": "what's in the vat"}
	var top := ""
	for id in picks:
		if top == "" or picks[id] > picks[top]:
			top = id
	if top == "":
		return {"flavor": {}, "name": ""}
	return {"flavor": _cards[top].src.flavor, "name": "%s %d★ alone" % [Moonshine.style_name(_cards[top].src.style).to_lower(), _cards[top].src.star]}

func _fill_table(t: Dictionary, parts: Array, from: Dictionary) -> void:
	for c in _table.get_children():
		_table.remove_child(c)
		c.queue_free()
	for h in ["Flavor (0-10)", "Blend", "Change", "Where it comes from (flavor × share)"]:
		_table.add_child(_cell(h, 11, DIM))
	for k in _axes:
		_table.add_child(_cell(NoteSpiderChart.note_name(k), 12, INK))
		if t.is_empty():
			for i in 3:
				_table.add_child(_cell("", 12, DIM))
			continue
		var now := NoteSpiderChart.score(float(t.flavor.get(k, 0.0)))
		var d := now - NoteSpiderChart.score(float(from.flavor.get(k, 0.0)))
		_table.add_child(_cell("%.1f" % now, 12, SourBlendTank.BLEND_COLOR))
		var up := d >= 0.05
		var down := d <= -0.05
		var fault: bool = k in SpiritFlavor.FAULTS      # more of these is the bad news
		_table.add_child(_cell("▲ +%.1f" % d if up else ("▼ %.1f" % d if down else "same"), 12, DIM if not (up or down) else (BAD if up == fault else GOOD)))
		var sums: Array = parts.map(func(p): return "[color=#%s]%.1f × %d%%[/color]" % [p.color.to_html(false), NoteSpiderChart.score(float(p.flavor.get(k, 0.0))), roundi(p.share * 100.0)])
		var rt := _rich(12)
		rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		rt.text = " + ".join(sums.slice(0, 5)) + (" + …" if sums.size() > 5 else "")
		_table.add_child(rt)
	if not t.is_empty():
		_msg.text = "Change is measured from %s (dashed line)." % from.name

func _describe(t: Dictionary) -> void:
	if t.is_empty():
		_taste.text = "Slide a barrel up to start: the first one is 100%. Then slide up another, and the rest make room for it."
		return
	var lines: Array = ["[color=#%s]Makes: %s %d★[/color]  %d quarts · %d proof · oak %d%%" % [GOLD.to_html(false), Moonshine.style_name(t.style), t.star, t.quarts, roundi(t.proof), roundi(t.oak * 100.0)]]
	var bits: Array = ["Stars: average %.1f" % t.average]
	for b in t.bonuses:
		bits.append("[color=#%s]%s %s[/color]" % [(GOOD if b.got else DIM).to_html(false), b.label, "+%.2f" % b.pts if b.got else "(not yet, +%.2f)" % b.pts])
	lines.append(" · ".join(bits))
	_taste.text = "\n".join(lines)

func _hold() -> void:
	var t: Dictionary = _cc().vat_preview(_picks())
	_held = t.get("flavor", {})
	_redraw()

func _pour() -> void:
	_do(_cc().pour_in_vat(_picks()), "Poured in. Bottle it now, or add more another day.")

func _pour_and_bottle() -> void:
	var err: String = _cc().pour_in_vat(_picks())
	if err == "":
		_bottle()
	else:
		_msg.text = err

func _bottle() -> void:
	var r: Dictionary = _cc().bottle_vat()
	_do("", "%d quarts of %s %d★." % [r.jars, Moonshine.style_name(r.style), r.star])

func _do(err: String, ok_text: String) -> void:
	if err == "":
		_rebuild()
	_msg.text = err if err != "" else ok_text

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("track_menu"):
		get_viewport().set_input_as_handled()
		_close()

## A name, a line about it, and its own little spider chart on the same spokes as all the others.
func _card(title: String, info: String, flavor: Dictionary, col: Color) -> PanelContainer:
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
	ch.score_values = flavor
	ch.score_color = col
	ch.set_chart(_axes, [{"values": flavor, "color": col, "fill": true, "width": 1.5}], _scale)
	v.add_child(ch)
	return card

func _cell(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := _cell(t, size, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _rich(size: int) -> RichTextLabel:
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_font_size_override("normal_font_size", size)
	rt.add_theme_color_override("default_color", INK)
	return rt

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 32)
	b.disabled = disabled
	b.pressed.connect(cb)
	return b
