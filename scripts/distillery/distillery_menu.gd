# distillery_menu.gd — everything at the legal distillery that isn't the still (DistilleryState).
#   "lot"      the empty lot in the yard: the permit, then the builders
#   "bottles"  the bottling bench: fill bottles, design their labels, stock the taproom's back bar
#   "line"     the bottling line: buy it, order glass, set it running
#   "places"   the bars and shops on your beer routes: who buys spirits, and pouring them a sample
class_name DistilleryMenu
extends CanvasLayer

const INK := Color(0.85, 0.82, 0.75)
const DIM := Color(0.7, 0.68, 0.6)
const GOLD := Color(0.9, 0.75, 0.45)
const GOOD := Color(0.6, 0.9, 0.6)
const BAD := Color(1.0, 0.65, 0.5)
const NOW := Color(0.6, 0.9, 1.0)
const FILL_FACTS := "Every %d quarts fill %d bottles. A cork and a label cost %d cents a bottle, and the tax is about %d."
const BOTTLE_ART := "res://assets/distillery/bottle.png"

var page: String = "bottles"
var _body: VBoxContainer
var _msg: Label
var _pick: String = ""                    # "style|star" on the bench, or what you'd pour as a sample
var _place: String = ""


func _ds():
	return get_node_or_null("/root/DistilleryState")

func _ready() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stack = get_node_or_null("/root/MenuStack")
	if stack:
		stack.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var half := Vector2(280, 210) if page == "lot" else Vector2(420, 230) if page == "line" else Vector2(500, 310)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -half.x; panel.offset_right = half.x; panel.offset_top = -half.y; panel.offset_bottom = half.y
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl({"lot": "The Distillery Lot", "bottles": "The Bottling Bench", "line": "The Bottling Line", "places": "Bars and Shops"}[page], 20, GOLD))
	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	v.add_child(_body)
	_msg = _lbl("", 12, BAD)
	v.add_child(_msg)
	var close := _btn("Close", _close)
	close.custom_minimum_size = Vector2(100, 34)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(close)
	_refresh()
	if page == "line":
		_ds().changed.connect(_refresh)   # so the count keeps up while it runs


func _refresh() -> void:
	var fo := get_viewport().gui_get_focus_owner()
	var had := str(fo.get_meta("fk", "")) if fo and _body.is_ancestor_of(fo) else ""
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	match page:
		"lot": _lot()
		"bottles": _bench()
		"line": _line()
		"places": _places()
	_focus.call_deferred(had)

## Back to the button you were on, or the first one that works.
func _focus(had: String) -> void:
	if not is_inside_tree():
		return
	var first: Button = null
	for b in find_children("*", "Button", true, false):
		if b.disabled or not b.is_visible_in_tree():
			continue
		if had != "" and str(b.get_meta("fk", "")) == had:
			b.grab_focus()
			return
		if first == null:
			first = b
	if first:
		first.grab_focus()

func _done(err: String, ok: String) -> void:
	_msg.text = err if err != "" else ok
	_msg.add_theme_color_override("font_color", BAD if err != "" else GOOD)
	_refresh()


# ── The lot ──────────────────────────────────────────────────────────────────

func _lot() -> void:
	var ds = _ds()
	_body.add_child(_lbl("A still with a front door: your own grain, your own label on the bottle, and nobody to hide from.", 14, INK))
	_body.add_child(_lbl("It sells drinks in your taproom, and bottles to the bars and shops you already deliver to. You pay tax on every bottle. Nothing from any other still can be sold here.", 13, DIM))
	_body.add_child(HSeparator.new())
	if ds.open_day >= 0:
		_body.add_child(_lbl("The builders are on it. The doors open %s." % _in_days(ds.open_day - ds.today()), 14, NOW))
	elif ds.has_permit():
		_body.add_child(_lbl("Your permit's here.", 14, GOOD))
		_ask("Build the distillery  ($%d · %d days)" % [int(Distillery.BUILD_PRICE), Distillery.BUILD_DAYS], ds.build_block_reason(),
				func(): _done(ds.build(), "The builders start today."))
		_body.add_child(_lbl("It comes with a %s." % StillTypes.get_still(Distillery.FIRST_STILL).name, 12, DIM))
	elif ds.permit_day >= 0:
		_body.add_child(_lbl("Your permit's being looked at. The letter comes %s." % _in_days(ds.permit_day - ds.today()), 14, NOW))
	else:
		_ask("Apply for a distiller's permit  ($%d · %d days)" % [int(Distillery.PERMIT_PRICE), Distillery.PERMIT_DAYS], ds.permit_block_reason(),
				func(): _done(ds.apply_for_permit(), "The papers are in the post."))
		_body.add_child(_lbl("Once you have it, the building costs $%d." % int(Distillery.BUILD_PRICE), 12, DIM))

func _ask(text: String, why: String, cb: Callable) -> void:
	var b := _btn(text, cb)
	b.disabled = why != ""
	_body.add_child(b)
	if why != "":
		_body.add_child(_lbl(why, 12, BAD))

static func _in_days(d: int) -> String:
	return "tomorrow" if d <= 1 else "in %d days" % d


# ── The bench ────────────────────────────────────────────────────────────────

func _bench() -> void:
	var ds = _ds()
	var shut: String = ds.shut_reason()
	if shut != "":
		_body.add_child(_lbl(shut, 13, BAD))
	# everything there is, in the tanks or in bottles
	var lots: Array = ds.jars.keys()
	for from in [ds.bottles, ds.bar]:
		for k in from:
			if not k in lots:
				lots.append(k)
	lots.sort()
	if lots.is_empty():
		_body.add_child(_lbl("The tanks are empty. Run the still, then come back and put it in bottles.", 14, INK))
		return
	if not _pick in lots:
		_pick = lots[0]
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 18)
	_body.add_child(h)
	var list := _scroll(h, 330)
	for k in lots:
		var s := Distillery.split_key(k)
		list.add_child(_choice("%s %d★\n%d quarts in the tank · %d bottles · %d on the bar" % [Moonshine.style_name(s.style), int(s.star),
				ds.jars_of(s.style, s.star), int(ds.bottles.get(k, 0)), int(ds.bar.get(k, 0))], k, _pick, func(): _pick = k))
	var s := Distillery.split_key(_pick)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 7)
	h.add_child(right)
	# the label
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	right.add_child(top)
	var label: Dictionary = ds.label_for(s.style)
	var pic := BottlePic.new()
	pic.brand = str(label.name)
	pic.tint = Color(str(label.color))
	top.add_child(pic)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 8)
	top.add_child(form)
	form.add_child(_lbl("The label for your %s" % Moonshine.style_name(s.style).to_lower(), 14, GOLD))
	var edit := LineEdit.new()
	edit.text = str(label.name)
	edit.max_length = 32
	edit.custom_minimum_size = Vector2(0, 34)
	form.add_child(edit)
	var swatch := ColorSwatchButton.new()
	swatch.color = pic.tint
	swatch.dialog_title = "Label colour"
	swatch.dialog_beside = true
	swatch.custom_minimum_size = Vector2(0, 34)
	form.add_child(swatch)
	edit.text_changed.connect(func(t: String):
		pic.brand = t
		pic.queue_redraw())
	swatch.color_changed.connect(func(c: Color):
		pic.tint = c
		pic.queue_redraw())
	form.add_child(_btn("Save the label", func():
		ds.set_label(s.style, edit.text, swatch.color)
		_done("", "Every bottle of it wears that label now.")))
	form.add_child(_lbl("Bars pay $%d a bottle for this. A drink of it in your taproom is $%d." % [int(Distillery.bottle_price(s.style, s.star)),
			int(Distillery.drink_price(s.style, s.star))] if int(s.star) >= Distillery.SELL_STAR
			else "Nobody pays for under %d★. A wider cut of hearts would fix that next time." % Distillery.SELL_STAR, 12, INK))
	right.add_child(HSeparator.new())
	# filling
	var most: int = mini(ds.jars_of(s.style, s.star) / Distillery.QUARTS_PER_CASE, ds.glass() / Distillery.BOTTLES_PER_CASE)
	right.add_child(_lbl(FILL_FACTS % [Distillery.QUARTS_PER_CASE, Distillery.BOTTLES_PER_CASE, roundi(Distillery.DRESS_COST * 100.0),
			roundi(Distillery.TAX_PER_BOTTLE * 100.0)] + " By hand it takes a minute each.", 12, INK))
	_glass_row(right)
	var fill := HBoxContainer.new()
	fill.alignment = BoxContainer.ALIGNMENT_CENTER
	fill.add_theme_constant_override("separation", 10)
	right.add_child(fill)
	for n in [1, most] if most > 1 else [1]:
		var b := _btn("Fill %d bottles  ($%.2f)" % [n * Distillery.BOTTLES_PER_CASE, n * Distillery.BOTTLES_PER_CASE * Distillery.DRESS_COST], func():
			_done(ds.bottle(s.style, s.star, n), "%d bottles of %s, corked and labeled." % [n * Distillery.BOTTLES_PER_CASE, ds.label_for(s.style).name]))
		b.set_meta("fk", "fill%d" % mini(n, 2))
		b.disabled = most < 1 or shut != ""
		fill.add_child(b)
	if ds.tax_owed > 0.0:
		right.add_child(_lbl("$%.2f of tax goes on the brewery's next Monday bill." % ds.tax_owed, 12, DIM))
	right.add_child(HSeparator.new())
	# the taproom
	right.add_child(_lbl("Behind the taproom bar, about 1 guest in %d has a drink with their pint. %d drinks to a bottle." % [roundi(1.0 / Distillery.DRINK_CHANCE),
			Distillery.DRINKS_PER_BOTTLE], 12, INK))
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 10)
	right.add_child(bar)
	var put := _btn("Take 3 bottles to the bar", func(): _done(ds.stock_bar(_pick, 3), "They're on the back bar."))
	put.disabled = int(ds.bottles.get(_pick, 0)) <= 0 or int(s.star) < Distillery.SELL_STAR
	bar.add_child(put)
	var back := _btn("Bring them back", func(): _done(ds.stock_bar(_pick, -int(ds.bar[_pick])), "They're back at the distillery."))
	back.disabled = int(ds.bar.get(_pick, 0)) <= 0
	bar.add_child(back)


## How many empty liquor bottles there are, and buying more.
func _glass_row(into: Control) -> void:
	var ds = _ds()
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	into.add_child(row)
	var have := _lbl("Empty liquor bottles: %d" % ds.glass(), 13, GOLD)
	have.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(have)
	row.add_child(_btn("Buy %d  ($%d)" % [Distillery.GLASS_CASE, int(Distillery.GLASS_CASE_PRICE)], func(): _done(ds.buy_glass(false), "They're here.")))
	if ds.line_owned:
		row.add_child(_btn("Buy a pallet of %d  ($%d)" % [Distillery.GLASS_PALLET, int(Distillery.GLASS_PALLET_PRICE)], func(): _done(ds.buy_glass(true), "The pallet's at the start of the line.")))


# ── The line ─────────────────────────────────────────────────────────────────

func _line() -> void:
	var ds = _ds()
	if ds.shut_reason() != "":
		_body.add_child(_lbl(ds.shut_reason(), 13, BAD))
	if not ds.line_owned:
		_body.add_child(_lbl("There's room here for a line made for liquor bottles. Six copper spouts, a press for the corks, and a labeler.", 14, INK))
		_body.add_child(_lbl("It rinses each bottle with a splash of the spirit, so no water gets in. Then it fills, corks, labels and boxes them on its own, %d a minute, while you do something else. By hand it's one a minute, and you have to stand there." % int(Distillery.LINE_SPEED), 13, INK))
		_body.add_child(_lbl("With the line you can buy glass by the pallet: %d cents a bottle instead of $%.2f." % [roundi(Distillery.GLASS_PALLET_PRICE / Distillery.GLASS_PALLET * 100.0),
				Distillery.GLASS_CASE_PRICE / Distillery.GLASS_CASE], 13, INK))
		_ask("Buy the 6-spout liquor line  ($%d)" % int(Distillery.LINE_PRICE), ds.shut_reason() if ds.shut_reason() != "" else ds._short_of(Distillery.LINE_PRICE),
				func(): _done(ds.buy_line(), "Set up and ready to go."))
		return
	_glass_row(_body)
	_body.add_child(HSeparator.new())
	if not ds.line.is_empty():
		var now := Distillery.split_key(str(ds.line.key))
		var left := int(ds.line.left) * Distillery.BOTTLES_PER_CASE
		_body.add_child(_lbl("Bottling %s, %d★" % [ds.label_for(now.style).name, int(now.star)], 17, GOLD))
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 26)
		bar.max_value = int(ds.line.done) + left
		bar.value = int(ds.line.done)
		_body.add_child(bar)
		_body.add_child(_lbl("%d done, %d to go. About %d minutes. You can leave it to it." % [int(ds.line.done), left, ceili(left / Distillery.LINE_SPEED)], 13, INK))
		_body.add_child(_btn("Stop the line", func():
			ds.stop_line()
			_done("", "Stopped. You keep the glass and corks it hadn't used.")))
		return
	_body.add_child(_lbl(FILL_FACTS % [Distillery.QUARTS_PER_CASE, Distillery.BOTTLES_PER_CASE, roundi(Distillery.DRESS_COST * 100.0), roundi(Distillery.TAX_PER_BOTTLE * 100.0)], 12, INK))
	var lots: Array = ds.jars.keys().filter(func(k): return int(ds.jars[k]) >= Distillery.QUARTS_PER_CASE)
	lots.sort()
	if lots.is_empty():
		_body.add_child(_lbl("The tanks are empty. Run the still, then hook the line up to what it made.", 14, INK))
		return
	var list := _scroll(_body, 0)
	for k in lots:
		var s := Distillery.split_key(k)
		var cases: int = mini(int(ds.jars[k]) / Distillery.QUARTS_PER_CASE, ds.glass() / Distillery.BOTTLES_PER_CASE)
		var n := cases * Distillery.BOTTLES_PER_CASE
		var b := _btn("%s %d★, %d quarts in the tank\n%s" % [Moonshine.style_name(s.style), int(s.star), int(ds.jars[k]),
				"Fill %d bottles  ($%.2f, about %d minutes)" % [n, n * Distillery.DRESS_COST, ceili(n / Distillery.LINE_SPEED)] if n > 0 else "No empty bottles to put it in"],
				func(): _done(ds.start_line(s.style, s.star, cases), "The line's running."))
		b.set_meta("fk", "run:" + k)
		b.custom_minimum_size = Vector2(0, 50)
		b.disabled = n <= 0 or ds.shut_reason() != ""
		list.add_child(b)
	_body.add_child(_lbl("Labels are designed at the bench.", 12, DIM))


# ── Bars and shops ───────────────────────────────────────────────────────────

func _places() -> void:
	var ds = _ds()
	var all: Array = ds.places()
	_body.add_child(_lbl("Pour somebody a taste of something they like. After that they take bottles at every beer drop-off, off the same van.", 13, INK))
	if all.is_empty():
		_body.add_child(_lbl("You haven't dropped off beer anywhere that sells spirits yet. Bars, pubs, restaurants and bottle shops do. Markets can't.", 13, DIM))
		return
	if not all.any(func(p): return p.name == _place):
		_place = all[0].name
	var h := HBoxContainer.new()
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 18)
	_body.add_child(h)
	var list := _scroll(h, 380)
	var p: Dictionary = {}
	for x in all:
		if x.name == _place:
			p = x
		var says: String = "takes %d of %s" % [int(x.n), ds.label_for(ds.accounts[x.name].style).name] if ds.accounts.has(x.name) else "not buying yet"
		list.add_child(_choice("%s\n%s" % [x.name, says], x.name, _place, func(): _place = x.name))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	h.add_child(right)
	right.add_child(_lbl(str(p.name), 17, GOLD))
	right.add_child(_lbl("They like %s, %d★ or better. They'd take %d bottles at every drop-off." % ["any kind of spirit" if p.taste == "" else Distillery.FAMILIES[p.taste], int(p.star), int(p.n)], 13, INK))
	if ds.accounts.has(p.name):
		var acc: Dictionary = ds.accounts[p.name]
		right.add_child(_lbl("They take %s. %d bottles sold there so far." % [ds.label_for(acc.style).name, int(acc.sold)], 13, GOOD))
		if int(acc.missed) > 0:
			right.add_child(_lbl("You've come without it %d %s running. At %d they'll stop." % [int(acc.missed), "time" if int(acc.missed) == 1 else "times", Distillery.MISSES], 12, BAD))
		var stop := _btn("Stop selling them spirits", func():
			ds.drop_account(p.name)
			_done("", "Crossed off."))
		right.add_child(stop)
	right.add_child(HSeparator.new())
	right.add_child(_lbl("Pour them a sample  (uses one bottle)", 14, GOLD))
	if ds.bottles.is_empty():
		right.add_child(_lbl("Nothing's bottled. Fill some at the bench first.", 13, DIM))
		return
	var why := ""
	var box := _scroll(right, 0)
	for k in ds.bottles:
		var s := Distillery.split_key(k)
		if ds.accounts.has(p.name) and ds.accounts[p.name].style == s.style:
			continue
		var no: String = ds.pitch_block_reason(p, k)
		var b := _btn("%s  %d★  ($%d a bottle)" % [ds.label_for(s.style).name, int(s.star), int(Distillery.bottle_price(s.style, s.star))],
				func(): _done(ds.pitch(p, k), "%s will take it from now on." % p.name))
		b.disabled = no != ""
		b.tooltip_text = no
		why = no if no != "" else why
		box.add_child(b)
	if why != "":
		right.add_child(_lbl(why, 12, DIM))


# ── Bits ─────────────────────────────────────────────────────────────────────

func _scroll(into: Control, w: float) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(w, 0)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	into.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	return v

func _choice(text: String, id: String, now: String, pick: Callable) -> Button:
	var b := _btn(text, func():
		pick.call()
		_msg.text = ""
		_refresh())
	b.toggle_mode = true
	b.set_pressed_no_signal(id == now)
	b.set_meta("fk", "pick:" + id)
	b.add_theme_font_size_override("font_size", 13)
	b.custom_minimum_size = Vector2(0, 48)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return b

func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 34)
	b.set_meta("fk", t)
	b.pressed.connect(cb)
	return b

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	var stack = get_node_or_null("/root/MenuStack")
	if stack:
		stack.pop()
	queue_free()


## The bottle with your label on it: the Blender bottle, and the label's colour and name printed on.
class BottlePic extends Control:
	const LABEL := Rect2(0.13, 0.52, 0.74, 0.28)      # where the paper is on the picture
	var brand := ""
	var tint := Color.WHITE
	var _tex: Texture2D = load(DistilleryMenu.BOTTLE_ART)

	func _init() -> void:
		custom_minimum_size = Vector2(110, 210)

	func _draw() -> void:
		var w := size.y * _tex.get_width() / _tex.get_height()
		var at := Rect2((size.x - w) * 0.5, 0.0, w, size.y)
		draw_texture_rect(_tex, at, false)
		var paper := Rect2(at.position + LABEL.position * at.size, LABEL.size * at.size)
		draw_rect(paper, tint)
		var ink := Color(0.12, 0.1, 0.08) if tint.get_luminance() > 0.45 else Color(0.97, 0.93, 0.84)
		draw_rect(paper.grow(-3.0), Color(ink, 0.7), false, 1.0)
		var font := get_theme_font("font", "Label")
		var fs := 11
		var words := brand.split(" ", false)
		while fs > 5 and (_tall(font, fs, paper) > paper.size.y - 8.0
				or Array(words).any(func(w): return font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > paper.size.x - 8.0)):
			fs -= 1
		draw_multiline_string(font, Vector2(paper.position.x + 4.0, paper.get_center().y - _tall(font, fs, paper) * 0.5 + font.get_ascent(fs)), brand,
				HORIZONTAL_ALIGNMENT_CENTER, paper.size.x - 8.0, fs, -1, ink)

	func _tall(font: Font, fs: int, paper: Rect2) -> float:
		return font.get_multiline_string_size(brand, HORIZONTAL_ALIGNMENT_CENTER, paper.size.x - 8.0, fs).y
