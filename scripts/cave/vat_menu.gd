# vat_menu.gd — the Marrying Vat (CaveCellarState.vat), opened from the cellar menu.
# Pick quarts from any barrel or jar lot and the taste updates as you go; nothing is poured until
# "Pour it in". Then it marries for a week, and gets bottled from here too.
class_name VatMenu
extends CanvasLayer

const STEP := 5
const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const GOOD := Color(0.6, 0.9, 0.6)

var _picks: Dictionary = {}      # source id → quarts
var _body: VBoxContainer
var _msg: Label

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
	panel.offset_left = -340; panel.offset_right = 340; panel.offset_top = -320; panel.offset_bottom = 320
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	panel.add_child(v)
	v.add_child(_lbl("The Marrying Vat", 20, GOLD))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	v.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 6)
	scroll.add_child(_body)
	_msg = _lbl("", 12, Color(1.0, 0.7, 0.45))
	v.add_child(_msg)
	v.add_child(_btn("Close", _close))
	_refresh()

## Every press rebuilds the rows, so put the pad's highlight back on the same button after.
func _refresh() -> void:
	var fo := get_viewport().gui_get_focus_owner()
	var had := str(fo.get_meta("fk", "")) if fo != null and _body.is_ancestor_of(fo) else ""
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var cc = _cc()
	if cc.has_vat():
		_build_blend(cc)
	else:
		_body.add_child(_lbl("A %d gallon oak vat for the cellar. Pour barrels and jars together, let them rest a week, and a good blend can beat every barrel that went in." % int(cc.VAT_QUARTS * Moonshine.QUART_GAL), 13, INK))
		var why: String = cc.vat_block_reason()
		_body.add_child(_btn("Build the vat (%d beams, %d planks, %d iron hoops · 1 h)" % [cc.VAT_COST.beam, cc.VAT_COST.plank, cc.VAT_COST.iron_hoop],
				func(): _do(cc.build_vat(), "Built. It smells of fresh oak."), why != ""))
		if why != "":
			_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
	for b in _body.find_children("*", "Button", true, false):
		if had != "" and str(b.get_meta("fk", "")) == had and not b.disabled:
			b.grab_focus()
			return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_body)

func _build_blend(cc) -> void:
	var held: int = cc.vat_quarts()
	var left: int = cc.vat_days_left()
	if held > 0:
		_body.add_child(_lbl("In the vat: %d of %d quarts. %s" % [held, cc.VAT_QUARTS,
				"Married and ready to bottle." if left == 0 else "Ready in %d day%s." % [left, "" if left == 1 else "s"]], 13, GOOD if left == 0 else INK))
	else:
		_body.add_child(_lbl("The vat is empty. It holds %d quarts." % cc.VAT_QUARTS, 13, INK))
	var sources: Array = cc.vat_sources()
	for src in sources:
		_body.add_child(_source_row(src))
	if sources.is_empty():
		_body.add_child(_lbl("Nothing to pour. Fill a barrel or run the still. Vodka and gin stay out of the oak.", 12, DIM))
	var t: Dictionary = cc.vat_preview(_picks)
	if not t.is_empty():
		_build_taste(t)
	var why: String = cc.pour_block_reason(_picks)
	if not sources.is_empty():
		_body.add_child(_btn("Pour it in (it rests %d days%s)" % [SpiritBlend.MARRY_DAYS, ", starting over" if held > 0 else ""], _pour, why != ""))
		if why != "" and not _picks.is_empty():
			_body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
	if held > 0:
		_body.add_child(_btn("Bottle what's in the vat" if left == 0 else "Bottle it now: rough, one star less", _bottle))

func _source_row(src: Dictionary) -> Control:
	var id: String = src.id
	var most: int = src.quarts
	var n := mini(int(_picks.get(id, 0)), most)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var what := "%s %d★ · %d qt" % [Moonshine.style_name(src.style), src.star, most]
	if src.has("cell"):
		what += "\n%s%s · %d days · oak %d%%%s%s" % ["Pantry, " if CaveAging.is_pantry_cell(src.cell) else "", CaveAging.size_name(src.size_gal), src.days,
				roundi(src.oak * 100.0), " · musty" if src.musty else "", " · harsh" if src.harsh else ""]
	else:
		what += "\nIn glass"
	var l := _lbl(what, 12, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	row.add_child(_pick_btn("−", id, maxi(n - STEP, 0), n <= 0))
	var amt := _lbl("%d qt" % n, 13, GOLD if n > 0 else DIM)
	amt.custom_minimum_size = Vector2(60, 0)
	row.add_child(amt)
	row.add_child(_pick_btn("+", id, mini(n + STEP, most), n >= most))
	row.add_child(_pick_btn("All", id, most, n >= most))
	return row

func _pick_btn(t: String, id: String, to: int, off: bool) -> Button:
	var b := _btn(t, func():
		_picks[id] = to
		if to <= 0:
			_picks.erase(id)
		_refresh(), off)
	b.custom_minimum_size = Vector2(44, 30)
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.set_meta("fk", t + id)
	return b

func _build_taste(t: Dictionary) -> void:
	_body.add_child(HSeparator.new())
	_body.add_child(_lbl("Once it has rested: %s %d★" % [Moonshine.style_name(t.style), t.star], 15, GOLD))
	_body.add_child(_lbl("%d quarts · %d proof · oak %d%% · average of what's in it %.1f, blend %.1f" % [t.quarts, roundi(t.proof), roundi(t.oak * 100.0), t.average, t.points], 12, INK))
	for b in t.bonuses:
		_body.add_child(_lbl("%s: %s" % [b.label, "+%.2f" % b.pts if b.got else "not yet (+%.2f)" % b.pts], 12, GOOD if b.got else DIM))

func _pour() -> void:
	var err: String = _cc().pour_in_vat(_picks)
	if err == "":
		_picks = {}
	_do(err, "Poured in. Give it %d days." % SpiritBlend.MARRY_DAYS)

func _bottle() -> void:
	var r: Dictionary = _cc().bottle_vat()
	_do("", "%d quarts of %s %d★%s." % [r.jars, Moonshine.style_name(r.style), r.star, ", a bit rough" if r.rough else ""])

func _do(err: String, ok_text: String) -> void:
	_msg.text = err if err != "" else ok_text
	_refresh()

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("track_menu"):
		get_viewport().set_input_as_handled()
		_close()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable, disabled: bool = false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 30)
	b.disabled = disabled
	b.set_meta("fk", t)
	b.pressed.connect(cb)
	return b
