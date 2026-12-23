# brew_salts_popup.gd — "Add brewing salts?" asked before a brew, after the water
# check and before the yeast (nothing is used up yet, so Cancel just backs out).
# Only shows when you have enough of at least one salt (BrewSalts) for this brew.
# Usage: BrewSaltsPopup.ask_then(scene_node, recipe, func(): start the brew)
# — writes the picks to recipe["salts"]; calls `go` straight away with no salts.
class_name BrewSaltsPopup
extends CanvasLayer

var recipe: Dictionary = {}
var go: Callable
var picked: Array = []
var _water := "city"
var _style := ""
var _sum: Label

static func ask_then(host: Node, recipe_data: Dictionary, then: Callable) -> void:
	recipe_data.erase("salts")
	var inv = host.get_node_or_null("/root/CraftingInventory")
	var need := BrewSalts.dose_lbs(float(recipe_data.get("brewhouse_size", 5)))
	var any := false
	for s in BrewSalts.ORDER:
		if inv and inv.get_count(str(s)) >= need:
			any = true
	if not any:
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
	var bbl := float(recipe.get("brewhouse_size", 5))
	var ws = get_node_or_null("/root/WaterState")
	if ws:
		_water = ws.brew_water_now(float(recipe.get("water_bbl", bbl)))
	var need := BrewSalts.dose_lbs(bbl)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -290; panel.offset_right = 290; panel.offset_top = -210; panel.offset_bottom = 210
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_lbl("Add brewing salts?", 20, Color(0.75, 0.88, 1.0)))
	v.add_child(_lbl("%s, brewed with %s. Each salt uses %d lb." % [_style, Waters.water_name(_water), need],
			13, Color(0.88, 0.85, 0.78)))
	var inv = get_node_or_null("/root/CraftingInventory")
	for s in BrewSalts.ORDER:
		var key := str(s)
		var have: int = inv.get_count(key) if inv else 0
		var cb := CheckBox.new()
		cb.text = "%s  (%d lb on hand)" % [BrewSalts.salt_name(key), have]
		cb.disabled = have < need
		cb.custom_minimum_size = Vector2(0, 30)
		cb.toggled.connect(func(on: bool): _pick(key, on))
		v.add_child(cb)
		var m := BrewSalts.match_for(key, _style, _water)
		v.add_child(_lbl(BrewSalts.effect_line(key, _style, _water), 12,
				Color(0.55, 0.85, 0.55) if m > 0 else (Color(0.95, 0.6, 0.45) if m < 0 else Color(0.7, 0.7, 0.66))))
	_sum = _lbl("", 13, Color(1.0, 0.9, 0.6))
	v.add_child(_sum)
	v.add_child(_btn("Brew", _continue))
	v.add_child(_btn("Cancel — don't brew this now", _cancel))
	_update()
	if ms and ms.has_method("focus_first_control"):
		ms.focus_first_control(v)

func _pick(key: String, on: bool) -> void:
	picked.erase(key)
	if on:
		picked.append(key)
	_update()

func _update() -> void:
	var ph := BrewSalts.mash_ph(_style, _water, picked.has("baking_soda"))
	var ph_txt := "Mash pH about %.1f (best is 5.3 to 5.6).  " % ph if ph > 0.0 else ""
	var pts := int(BrewSalts.quality_adj(picked, _style, _water))
	_sum.text = ph_txt + ("No salts picked." if picked.is_empty() else "Salts: %+d to the beer's score." % pts)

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
