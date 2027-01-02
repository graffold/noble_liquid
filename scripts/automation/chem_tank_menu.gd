# chem_tank_menu.gd — set up a caustic or acid tank: the water side as on a water tank, and
# a second page for the chemical (its pathway, dosing pump, heater, or a jug by hand).
#   ChemTankMenu.open(gear_entry)
class_name ChemTankMenu
extends HotWaterTankMenu

const JUGS := [8.0, 32.0, 128.0]    # ounces a player can pour in at once

var _pages: Array[Control] = []
var _tabs: Array[Button] = []
var _from: Dictionary = {}           # source → its button
var _dials: Dictionary = {}          # state key → {label, slider, text}
var _reads: Label
var _chem_hint: Label
var _loop: Button
var _heat: Button
var _jugs: Array[Button] = []

static func open(entry: Array) -> void:
	_show(ChemTankMenu.new(), entry)

func _init() -> void:
	zoom = 4.2                       # the dosing jug stands in front
	_art_at = Vector2(208, 390)

func _kind() -> String:
	return ChemTank.KINDS[_s["chem"]]

func _build_body(v: Control) -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	v.add_child(tabs)
	for i in 2:
		_tabs.append(_button(tabs, ["Water", _kind()][i], _show_page.bind(i)))
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 7)
		v.add_child(page)
		_pages.append(page)
	_build_water(_pages[0])
	_build_chem(_pages[1])
	_show_page(1)

func _show_page(i: int) -> void:
	for n in 2:
		_pages[n].visible = n == i
		_tabs[n].modulate.a = 1.0 if n == i else 0.6

func _build_water(v: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	_label(h, "Fill from", 15).custom_minimum_size.x = 80
	for k: String in ChemTank.SOURCES:
		var text: String = {"supply": "Supply", "hot": "Hot tank", "cold": "Cold tank"}[k]
		_from[k] = _button(h, text, func() -> void: _s["source"] = k)
	super._build_body(v)

func _build_chem(v: Control) -> void:
	_reads = _label(v, "", 16, NLStyle.GOLD)
	_path_row(v)
	for part: String in ChemTank.parts_for(_s):
		if part == "doser":
			_pump_row(v, "Dosing pump", _on_doser)
		elif ChemTank.PARTS.has(part):
			_part_row(v, part)
	v.add_child(HSeparator.new())
	_dial(v, "target", "Keep it at %.1f%%", ChemTank.PCT_MIN, ChemTank.PCT_MAX, 0.1)
	_dial(v, "rate", "Dose %.0f oz a minute", CipPump.KINDS["diaphragm"]["lo"], CipPump.KINDS["diaphragm"]["hi"], 1.0)
	_dial(v, "heat_to", "Heat to %.0f°F", ChemTank.HEAT_MIN, ChemTank.HEAT_MAX, 5.0)
	_heat = _button(v, "", func() -> void: _s["heat_on"] = not _s["heat_on"])
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	for oz: float in JUGS:
		_jugs.append(_button(h, "Pour %d oz" % int(oz), _pour.bind(oz)))
	_loop = _button(h, "", func() -> void: _s["loop_on"] = not _s["loop_on"])
	_chem_hint = _label(v, "", 15, NLStyle.PEACH)

func _dial(v: Control, key: String, text: String, lo: float, hi: float, by: float) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var l := _label(h, "", 15)
	l.custom_minimum_size.x = 220
	var sl := HSlider.new()
	sl.min_value = lo
	sl.max_value = hi
	sl.step = by
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(func(x: float) -> void:
		_s[key] = x
		_refresh())
	h.add_child(sl)
	_dials[key] = {"label": l, "slider": sl, "text": text}

## Fits that kind of dosing pump, in place of the one that's on. The one that's on comes off.
func _on_doser(kind: String) -> void:
	_msg.text = ""
	var same: bool = _s["doser"] and _s["doser_pump"] == kind
	if not same and not _obtain(CipPump.KINDS[kind]):
		return
	if _s["doser"]:
		_on_part("doser")
	if not same:
		_s["doser_pump"] = kind
		_s["doser"] = true
		_s["owed"] = 0.0
		_s["rate"] = clampf(_s["rate"], CipPump.KINDS[kind]["lo"], CipPump.KINDS[kind]["hi"])
		_msg.text = CipPump.on_doser(kind)
	LevelControl.forget_mistakes(_s)

func _stock() -> float:
	return get_node("/root/CipSupplies").stock_oz(_s["chem"])

func _pour(oz: float) -> void:
	var cs := get_node("/root/CipSupplies")
	if _s["chem"] == "caustic":
		cs.consume_caustic(oz)
	else:
		cs.consume_acid(oz)
	ChemTank.pour(_s, oz)

func _refresh() -> void:
	super._refresh()
	for k: String in _from:
		_from[k].modulate.a = 1.0 if _s["source"] == k else 0.55
	if _s["open"] and _s["starved"]:
		_hint.text = "It's waiting for water, and there's none to take from a %s water tank. Fill one, or use the supply." % _s["source"]
		_hint.add_theme_color_override("font_color", NLStyle.PEACH)
	var pct := ChemTank.reading(_s)
	var read := "The meter reads %.2f%%" % pct if pct >= 0.0 else ("The tank has to go round for the meter to read" if _s["meters"] != "" else "Nothing reads the strength")
	_reads.text = "%s  ·  %s  ·  %.0f oz on the shelf%s" % [read, ChemTank.heat_text(_s), _stock(), "  ·  Dosing" if _s["dosing"] else ""]
	var on := {"target": ChemTank.doses_itself(_s) or ChemTank.doses_blind(_s), "rate": ChemTank.doses_itself(_s), "heat_to": ChemTank.holds_heat(_s)}
	_refresh_pumps(_s["doser_pump"] if _s["doser"] else "")
	var rate: HSlider = _dials["rate"]["slider"]
	rate.set_block_signals(true)             # a new range moves the knob, and that isn't the player
	rate.min_value = CipPump.KINDS[_s["doser_pump"]]["lo"]
	rate.max_value = CipPump.KINDS[_s["doser_pump"]]["hi"]
	rate.set_block_signals(false)
	for k: String in _dials:
		_dials[k]["label"].text = _dials[k]["text"] % _s[k]
		_dials[k]["label"].modulate.a = 1.0 if on[k] else 0.45
		_dials[k]["slider"].editable = on[k]
		_dials[k]["slider"].set_value_no_signal(_s[k])
	for i in _jugs.size():
		_jugs[i].disabled = _stock() < JUGS[i] or float(_s["gal"]) <= 0.0
	_loop.text = "Stop going round" if _s["loop_on"] else "Go round"
	_loop.disabled = not _s["loops"]
	_heat.disabled = not _s["heater"] or ChemTank.holds_heat(_s)
	_heat.text = "The temperature meter runs the heater" if ChemTank.holds_heat(_s) else ("Switch the heater off" if _s["heat_on"] else "Switch the heater on")
	var hint := ChemTank.hint(_s)
	_chem_hint.text = hint if hint != "" else ("Dosing a little at a time while it goes round and mixes." if _s["dosing"] else "Mixed and at the right strength. Ready to clean with.")
	_chem_hint.add_theme_color_override("font_color", NLStyle.PEACH if hint != "" else NLStyle.MINT)
