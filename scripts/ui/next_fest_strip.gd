# next_fest_strip.gd — "Next FEST": when it is and which beers you can enter.
#   NextFestStrip.add_to(box)                 the calendar: each style, and what you have for it
#   NextFestStrip.add_to(box, pick)           the recipe page: each style is a button → pick.call(style)
class_name NextFestStrip
extends VBoxContainer

const COL_HEAD := Color(0.85, 0.7, 0.4)
const COL_DIM := Color(0.75, 0.7, 0.55)
const COL_READY := Color(0.6, 0.9, 0.6)

static func add_to(box: Container, pick := Callable()) -> NextFestStrip:
	var fh := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("FestHosts")
	var nx: Dictionary = fh.upcoming() if fh else {}
	if nx.is_empty():
		return null
	var s := NextFestStrip.new()
	s.add_theme_constant_override("separation", 4)
	box.add_child(s)
	s._label("🏆 Next FEST: %s, %s at %s" % [nx["name"], fh.when(int(nx["days_until"])), nx["host"]], COL_HEAD, 18)
	if pick.is_valid():
		s._label("Pick one of these to brew a beer you can enter:", COL_DIM, 14)
		s._buttons(CupsFestsDatabase.style_groups(nx["name"], nx["styles"]), pick)
	else:
		s._label("Beers you can enter:", COL_DIM, 14)
		s._rows(CupsFestsDatabase.style_groups(nx["name"], nx["styles"]))
	return s

func _label(t: String, col: Color, px: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	add_child(l)
	return l

func _buttons(groups: Array, pick: Callable) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	add_child(flow)
	for g in groups:
		if (g["styles"] as Array).size() > 1:
			flow.add_child(_choice(g, pick))
			continue
		var st = g["styles"][0]
		var b := Button.new()
		b.text = str(st)
		b.pressed.connect(func(): pick.call(str(st)))
		flow.add_child(b)

## "Any amber style": opens the list of styles that count.
func _choice(g: Dictionary, pick: Callable) -> MenuButton:
	var m := MenuButton.new()
	m.text = str(g["label"]) + "  ▾"
	m.flat = false
	m.focus_mode = Control.FOCUS_ALL
	for st in g["styles"]:
		m.get_popup().add_item(str(st))
	m.get_popup().index_pressed.connect(func(i: int): pick.call(str(g["styles"][i])))
	return m

func _rows(groups: Array) -> void:
	var have := FestInventory.collect(Engine.get_main_loop() as SceneTree)
	var rl := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("RecipeLibrary")
	for g in groups:
		var sts: Array = g["styles"]
		var ready: Array = have.filter(func(e): return str(e["style"]) in sts).map(func(e): return str(e["brand"]))
		var recipes: Array = (rl.recipes if rl else []).filter(func(r): return str(r.get("style", "")) in sts).map(func(r): return str(r.get("name", "")))
		var line := "•  %s" % g["label"]
		if not ready.is_empty():
			line += "   ✔ you have %s" % ", ".join(ready)
		elif not recipes.is_empty():
			line += "   (you have a recipe: %s)" % ", ".join(recipes)
		_label(line, COL_READY if not ready.is_empty() else Color(0.92, 0.9, 0.84), 15)
