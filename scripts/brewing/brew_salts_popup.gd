# brew_salts_popup.gd — "Add brewing salts?" asked before a brew, after the water
# check and before the yeast (nothing is used up yet, so Cancel just backs out).
# Only shows when you have some of at least one salt (BrewSalts). A slider sets each dose;
# the range shown narrows as your notebook fills up (BrewSalts.known_range). On spring water you
# can measure the tank first, for the exact ppm.
# Usage: BrewSaltsPopup.ask_then(scene_node, recipe, func(): start the brew)
# — writes the picks to recipe["salts"]; calls `go` straight away with no salts.
class_name BrewSaltsPopup
extends CanvasLayer

var recipe: Dictionary = {}
var go: Callable
var picked: Dictionary = {}      # salt → ppm to add
var _amount: Dictionary = {}     # salt → its "120 ppm" label
var _bbl := 5.0
var _srm := 0.0
var _water := "city"
var _style := ""
var _sum: Label
var _own := 0.0                  # ppm already in the water…
var _read := false               # …and whether the player has measured it
var _log: Array = []
var _effect: Dictionary = {}     # salt → its line of advice
var _reading: Label
var _measure: Button

static func ask_then(host: Node, recipe_data: Dictionary, then: Callable) -> void:
	recipe_data.erase("salts")
	var inv = host.get_node_or_null("/root/CraftingInventory")
	var any := false
	for s in BrewSalts.ORDER:
		if inv and inv.get_count(str(s)) >= 1:
			any = true
	if not any or SourFinish.applies(str(recipe_data.get("style", ""))):      # salts do nothing for a sour or a barrel stout
		then.call()
		return
	var p := BrewSaltsPopup.new()
	p.recipe = recipe_data
	p.go = then
	host.get_tree().current_scene.add_child(p)

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_style = str(recipe.get("style", ""))
	_bbl = float(recipe.get("brewhouse_size", 5))
	_srm = load("res://scripts/brewing/fermentor_tank.gd").recipe_srm(recipe)      # loaded here: tests compile this file before the autoloads
	var ws = get_node_or_null("/root/WaterState")
	if ws:
		_water = ws.brew_water_now(float(recipe.get("water_bbl", _bbl)))
		_know_water()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -290; panel.offset_right = 290; panel.offset_top = -230; panel.offset_bottom = 230
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Add brewing salts?", 20, Color(0.75, 0.88, 1.0)))
	v.add_child(_lbl("%s, SRM %.0f, brewed with %s." % [_style, _srm, Waters.water_name(_water)],
			13, Color(0.88, 0.85, 0.78)))
	if BrewSalts.IN_WATER.has(_water):
		_reading = _lbl("", 13, Color(0.75, 0.88, 1.0))
		v.add_child(_reading)
		_measure = _btn("Measure the water (%d min)" % int(Waters.MEASURE_MINUTES), _on_measure)
		v.add_child(_measure)
	var inv = get_node_or_null("/root/CraftingInventory")
	var nb = get_node_or_null("/root/BrewersNotebook")
	_log = nb.salt_log.get(_style, []) if nb else []
	for s in BrewSalts.ORDER:
		var key := str(s)
		var have: int = inv.get_count(key) if inv else 0
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		var nm := _lbl("%s (%d lb)" % [BrewSalts.salt_name(key).get_slice(" (", 0), have], 14, Color(0.92, 0.9, 0.84))
		nm.custom_minimum_size = Vector2(200, 0)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(nm)
		var sl := HSlider.new()
		sl.name = "Dose_" + key
		sl.max_value = maxi(BrewSalts.max_ppm(have, _bbl), BrewSalts.STEP_PPM)
		sl.step = BrewSalts.STEP_PPM
		sl.editable = have > 0
		sl.focus_mode = Control.FOCUS_ALL if have > 0 else Control.FOCUS_NONE
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.value_changed.connect(func(x: float): _pick(key, x))
		row.add_child(sl)
		var amt := _lbl("", 14, Color(1.0, 0.9, 0.6))
		amt.custom_minimum_size = Vector2(120, 0)
		row.add_child(amt)
		_amount[key] = amt
		var good := key == BrewSalts.best_for(_style)
		_effect[key] = _lbl("", 12,
				Color(0.55, 0.85, 0.55) if good else (Color(0.95, 0.6, 0.45) if BrewSalts.match_for(key, _style, _water) < 0 else Color(0.7, 0.7, 0.66)))
		v.add_child(_effect[key])
	_sum = _lbl("", 13, Color(1.0, 0.9, 0.6))
	v.add_child(_sum)
	v.add_child(_btn("Brew", _continue))
	v.add_child(_btn("Cancel — don't brew this now", _cancel))
	_update()
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(v)

func _pick(key: String, ppm: float) -> void:
	picked.erase(key)
	if ppm > 0.0:
		picked[key] = ppm
	_update()

func _know_water() -> void:
	var ws = get_node("/root/WaterState")
	var info: Dictionary = ws.brew_water_info(float(recipe.get("water_bbl", _bbl)))
	_own = float(info["water_ppm"])
	_read = bool(info["water_read"])

func _on_measure() -> void:
	get_node("/root/WaterState").measure()
	_know_water()
	_update()
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(_sum.get_parent())      # the button that had the focus is gone

func _update() -> void:
	if _reading:
		_reading.text = get_node("/root/WaterState").reading_text()
		_measure.visible = not _read
	for key in _effect:
		_effect[key].text = BrewSalts.effect_line(key, _style, _water, _srm, _log, _own, _read)
	for key in _amount:
		var ppm := float(picked.get(key, 0.0))
		_amount[key].text = "none" if ppm <= 0.0 else "+%d ppm (%d lb)" % [int(ppm), BrewSalts.lbs_for(ppm, _bbl)]
	var ph := BrewSalts.mash_ph(_style, _water, float(picked.get("baking_soda", 0.0)))
	var txt := "Mash pH about %.1f (best is 5.3 to 5.6)." % ph if ph > 0.0 else ""
	var salt := BrewSalts.best_for(_style)
	var has := BrewSalts.water_range(salt, _water)
	if picked.has(salt) and has[1] > 0.0:
		var dose := float(picked[salt])
		txt += "  %s in the beer: %s ppm." % [BrewSalts.short_name(salt), "%d" % int(_own + dose) if _read else "%d to %d" % [int(has[0] + dose), int(has[1] + dose)]]
	_sum.text = txt + ("" if not picked.is_empty() else "  No salts: the best this beer can score is 94.")

func _cancel() -> void:
	_leave()

func _continue() -> void:
	if not picked.is_empty():
		recipe["salts"] = picked.duplicate()
	var then := go
	_leave()
	if then.is_valid():
		then.call()

func _leave() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	queue_free()

func _lbl(t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 34)
	b.pressed.connect(cb)
	return b
