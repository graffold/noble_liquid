# flavor_lab_page.gd — the brewery computer's "Flavors" tab (FlavorSupplyState): what's on the
# flavor shelf, mixing flavors into one you name, steeping your own from real fruit, and
# handing a flavor you've made to one of the companies.
class_name FlavorLabPage
extends ScrollContainer

const MIX_SIZES := [8.0, 16.0, 32.0, 64.0]
const FRUIT_STEP := 5
const GOLD := Color(0.95, 0.9, 0.8)
const DIM := Color(0.65, 0.63, 0.55)
const GOOD := Color(0.6, 0.85, 0.6)
const WARN := Color(1.0, 0.75, 0.45)

var _body: VBoxContainer
var _parts: Dictionary = {}           # the blend being mixed: item → parts
var _size := 1                        # index into MIX_SIZES
var _fruits: Dictionary = {}          # the jar being filled: fruit → lb
var _mix_name := ""
var _jar_name := ""
var _said := ""

func _fs():
	return get_node_or_null("/root/FlavorSupplyState")

func _ready() -> void:
	name = "Flavors"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	add_child(_body)
	var fs = _fs()
	if fs:
		fs.changed.connect(_rebuild)
	visibility_changed.connect(func(): if is_visible_in_tree(): _rebuild())
	_rebuild()

## Built again after every change. The button a controller was on keeps the focus.
func _rebuild() -> void:
	var fs = _fs()
	if fs == null or not is_visible_in_tree():
		return
	var had := get_viewport().gui_get_focus_owner()
	var focus_id: String = str(had.get_meta("id", "")) if had and is_ancestor_of(had) else ""
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_lbl(_body, "Flavor Lab", 20, GOLD)
	_lbl(_body, "Flavorings for hard seltzer. Buy ready-made ones in the Order tab, then mix them here, or steep your own from real fruit. Any of them goes in at the tank.", 12, DIM)
	if _said != "":
		_lbl(_body, _said, 13, WARN)
	_shelf(fs)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	_body.add_child(cols)
	_mix_column(_column(cols), fs)
	_steep_column(_column(cols), fs)
	_body.add_child(HSeparator.new())
	_mine(fs)
	if focus_id != "":
		_refocus(self, focus_id)

func _refocus(at: Node, id: String) -> bool:
	for c in at.get_children():
		if c is Button and not c.disabled and str(c.get_meta("id", "")) == id:
			c.grab_focus()
			return true
		if _refocus(c, id):
			return true
	return false

func _shelf(fs) -> void:
	var lots: Array = fs.lots()
	_lbl(_body, "On the shelf: " + ("nothing yet." if lots.is_empty() else "  ·  ".join(lots.map(func(l):
		return "%s %s %.0f oz" % [l["name"], fs.stars_text(l["star"]), l["oz"]]))), 13, GOLD)
	_body.add_child(HSeparator.new())

# ── Mix ──────────────────────────────────────────────────────────────────────

func _mix_column(col: VBoxContainer, fs) -> void:
	_lbl(col, "Mix a new flavor", 16, GOLD)
	_lbl(col, "Pick two to four flavors and how many parts of each. Pineapple 2 and lime 1 makes a sweet one with a sharp edge.", 12, DIM)
	var keys: Array = fs.stock.keys()
	keys.sort_custom(func(a, b): return fs.item_name(a) < fs.item_name(b))
	for k in _parts.keys():
		if not k in keys:
			_parts.erase(k)
	if keys.size() < 2:
		_lbl(col, "You need at least two flavors on the shelf. Buy some in the Order tab.", 13, WARN)
		return
	for k in keys:
		var n: int = _parts.get(k, 0)
		_stepper(col, "%s (%.0f oz)" % [fs.item_name(k), fs.total_oz(k)], "%d part%s" % [n, "" if n == 1 else "s"], "mix_" + str(k),
			n > 0, n < 9 and (n > 0 or _parts.size() < FlavorSupplyState.MAX_PARTS),
			func(d: int): _bump(_parts, k, n + d))
	var oz: float = MIX_SIZES[_size]
	_stepper(col, "How much to mix", "%.0f oz" % oz, "mix_size", _size > 0, _size < MIX_SIZES.size() - 1, func(d: int):
		_size += d
		_rebuild())
	if not _parts.is_empty():
		_lbl(col, "Tastes like: " + notes_text(fs.blend_notes(_parts)), 13, GOLD)
	var idea: String = FlavorSupplyState.suggest_name(_parts.keys().map(func(k): return fs.item_name(k)))
	var edit := _name_row(col, _mix_name, idea, func(t: String): _mix_name = t)
	var why: String = fs.mix_block(_parts, oz)
	_button(col, "Mix it", "mix_go", why == "", func():
		var id: String = fs.create_blend(edit.text if edit.text.strip_edges() != "" else idea, _parts.duplicate(), oz)
		if id != "":
			_said = "Mixed %.0f oz of %s. The recipe is saved below." % [oz, fs.item_name(id)]
			_parts = {}
			_mix_name = ""
		_rebuild())
	if why != "" and not _parts.is_empty():
		_lbl(col, why, 12, WARN)

# ── Steep ────────────────────────────────────────────────────────────────────

func _steep_column(col: VBoxContainer, fs) -> void:
	_lbl(col, "Make your own from fruit", 16, GOLD)
	_lbl(col, "Real extract is fruit steeped in strong alcohol, strained and cooked down. Stars come from time (14 to 28 days), fresh ripe fruit, and wild fruit in its own season. Get all three right for 5★, better than anyone sells. Greenhouse fruit never counts as in season.", 12, DIM)
	for i in fs.jars.size():
		var j: Dictionary = fs.jars[i]
		var days: int = fs.jar_days(j)
		var star: float = fs.jar_star(j)
		var row := _row(col)
		var l := _lbl(row, "%s: day %d, %s" % [j["name"], days, ("%.1f★ if you strain it now" % star).replace(".0★", "★") if star > 0.0 else "ready on day 14"], 13, GOOD if star > 0.0 else GOLD)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(row, "Strain", "strain_%d" % i, star > 0.0, func():
			var made: String = "%.0f oz of %s %s" % [FlavorSupplyState.extract_from(j["fruits"]), ("%.1f★" % star).replace(".0", ""), j["name"]]
			_said = "Strained %s. You can make it again below, or hand it to a company." % made
			fs.strain(i)
			_rebuild())
	var have := _fruit_on_hand()
	for k in _fruits.keys():
		if not have.has(k):
			_fruits.erase(k)
	if have.is_empty():
		_lbl(col, "No fruit in cold storage. Pick some in the forest or the greenhouse.", 13, WARN)
		return
	for k in have:
		var n: int = _fruits.get(k, 0)
		_stepper(col, "%s (%d lb, %s%s)" % [FruitDB.def(k).label, have[k], _fresh_text(fs, k, maxi(n, 1)), ", in season" if _seasonal(fs, k, maxi(n, 1)) else ""], "%d lb" % n, "fruit_" + str(k), n > 0,
			n < have[k] and (n > 0 or _fruits.size() < FlavorSupplyState.MAX_FRUITS),
			func(d: int): _bump(_fruits, k, mini(ceili(n / float(FRUIT_STEP)) * FRUIT_STEP + FRUIT_STEP, have[k]) if d > 0 else (ceili(n / float(FRUIT_STEP)) - 1) * FRUIT_STEP))
	if not _fruits.is_empty():
		var g: Dictionary = fs.jar_grade(_fruits)
		var at := func(days: int) -> String: return ("%.1f★" % FlavorSupplyState.steep_star(days, g["fresh"], g["season"])).replace(".0", "")
		_lbl(col, "This fruit: %s after 14 days, %s after 21, %s after 28." % [at.call(14), at.call(21), at.call(28)], 13, GOOD)
		_lbl(col, "Tastes like: %s\nTakes %.0f oz of food-grade alcohol. Makes %.0f oz of flavoring." % [notes_text(FlavorSupplyState.fruit_notes(_fruits)),
			FlavorSupplyState.alcohol_for(_fruits), FlavorSupplyState.extract_from(_fruits)], 13, GOLD)
	var idea: String = FlavorSupplyState.suggest_name(_fruits.keys().map(func(k): return str(k).replace("_", " ").capitalize()))
	if idea != "":
		idea = "House " + idea
	var edit := _name_row(col, _jar_name, idea, func(t: String): _jar_name = t)
	var why: String = fs.steep_block(_fruits)
	_button(col, "Start steeping", "steep_go", why == "", func():
		if fs.start_jar(edit.text if edit.text.strip_edges() != "" else idea, _fruits.duplicate()) == "":
			_said = "%s is steeping. Come back in two to four weeks." % fs.jars[-1]["name"]
			_fruits = {}
			_jar_name = ""
		_rebuild())
	if why != "" and not _fruits.is_empty():
		_lbl(col, why, 12, WARN)

func _fresh_text(fs, k: String, lbs: int) -> String:
	return FlavorSupplyState.fresh_word(float(fs.fruit_grade(str(FruitDB.def(k).item), lbs)["fresh"]))

func _seasonal(fs, k: String, lbs: int) -> bool:
	return fs.in_season(k) and float(fs.fruit_grade(str(FruitDB.def(k).item), lbs)["wild"]) > 0.5

func _fruit_on_hand() -> Dictionary:
	var ci = get_node_or_null("/root/CraftingInventory")
	var out := {}
	if ci:
		for k in SourBeer.fruit_keys():
			var n: int = ci.get_count(str(FruitDB.def(k).item))
			if n > 0:
				out[k] = n
	return out

# ── Yours ────────────────────────────────────────────────────────────────────

func _mine(fs) -> void:
	_lbl(_body, "Your flavors", 16, GOLD)
	if fs.formulas.is_empty():
		_lbl(_body, "Nothing yet. Every flavor you mix or steep is kept here, so you can make it again or have a company make it.", 12, DIM)
	for id in fs.formulas:
		var f: Dictionary = fs.formulas[id]
		var own: bool = f["kind"] == "own"
		var what: String = ", ".join((f["parts"] as Dictionary).keys().map(func(k):
			return "%d lb %s" % [int(f["parts"][k]), str(k).replace("_", " ")] if own else "%d %s" % [int(f["parts"][k]), fs.item_name(k)]))
		_lbl(_body, "%s  (%s)  ·  %.0f oz on hand  ·  tastes like %s" % [f["name"], what, fs.total_oz(id), notes_text(fs.item_notes(id))], 13, GOLD)
		var row := _row(_body)
		var why: String = fs.steep_block(f["parts"]) if own else fs.mix_block(f["parts"], MIX_SIZES[1])
		_button(row, "Steep it again" if own else "Mix %.0f oz more" % MIX_SIZES[1], "again_" + str(id), why == "", func():
			if own:
				fs.start_jar(f["name"], f["parts"], true)
				_said = "%s is steeping again." % f["name"]
			else:
				fs.mix_again(id, MIX_SIZES[1])
				_said = "Mixed %.0f oz more %s." % [MIX_SIZES[1], f["name"]]
			_rebuild(), why)
		for sid in FlavorSupplyState.SUPPLIER_ORDER:
			var short: String = "%s %d★" % [fs.supplier_name(sid), int(FlavorSupplyState.SUPPLIERS[sid]["star"])]
			if fs.makes(sid, id):
				_lbl(row, "✓ %s makes it" % short, 12, GOOD).autowrap_mode = TextServer.AUTOWRAP_OFF
				continue
			var em = get_node_or_null("/root/EconomyManager")
			var fee: float = fs.setup_fee(sid)
			_button(row, "Have %s make it: $%.0f" % [short, fee], "to_%s_%s" % [sid, id], em == null or em.can_afford(fee), func():
				var err: String = fs.hand_off(sid, id)
				_said = err if err != "" else "%s can make %s now. Buy bottles in the Order tab." % [fs.supplier_name(sid), f["name"]]
				_rebuild(), "Once, to set it up. Then $%.0f a bottle, at their quality." % fs.price_per_bottle(sid, id))

# ── Bits ─────────────────────────────────────────────────────────────────────

## "pineapple, a little lime": strongest first.
static func notes_text(notes: Dictionary) -> String:
	var keys: Array = notes.keys()
	keys.sort_custom(func(a, b): return notes[a] > notes[b])
	return ", ".join(keys.map(func(k):
		return ("a little " if float(notes[k]) < 0.25 else "") + FlavorDatabase.get_note(k).display.to_lower()))

func _bump(d: Dictionary, key, n: int) -> void:
	if n > 0:
		d[key] = n
	else:
		d.erase(key)
	_rebuild()

func _column(parent: Node) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = 1.0
	v.custom_minimum_size = Vector2(440, 0)
	v.add_theme_constant_override("separation", 5)
	parent.add_child(v)
	return v

func _row(parent: Node) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	parent.add_child(h)
	return h

## "Lime (32 oz)   −  2 parts  +"
func _stepper(parent: Node, text: String, amount: String, id: String, can_less: bool, can_more: bool, step: Callable) -> void:
	var row := _row(parent)
	_lbl(row, text, 13, Color(0.85, 0.82, 0.72)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(row, "−", id + "_less", can_less, func(): step.call(-1))
	var n := _lbl(row, amount, 13, GOLD)
	n.custom_minimum_size = Vector2(70, 0)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(row, "+", id + "_more", can_more, func(): step.call(1))

func _name_row(parent: Node, text: String, idea: String, typed: Callable) -> LineEdit:
	var row := _row(parent)
	_lbl(row, "Name it:", 13, Color(0.85, 0.82, 0.72)).autowrap_mode = TextServer.AUTOWRAP_OFF
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = idea if idea != "" else "Your flavor's name"
	e.max_length = FlavorSupplyState.NAME_MAX
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(typed)
	row.add_child(e)
	return e

func _button(parent: Node, text: String, id: String, on: bool, pressed: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.set_meta("id", id)
	b.disabled = not on
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(32, 30)
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(pressed)
	parent.add_child(b)
	return b

func _lbl(parent: Node, text: String, font_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l
