# town_map_screen.gd — the Town Map: the whole valley, then each borough with its streets and landmarks.
# Opened from the computer's "Town Map" tab. data/boroughs.json holds the places and tools/borough_maps.py draws the
# pictures from it, so a landmark in the list always sits where the picture shows it.
extends CanvasLayer
class_name TownMapScreen

signal closed

const DATA_PATH := "res://data/boroughs.json"
const MAP_DIR := "res://assets/maps/"
const VALLEY := "valley"
const PICTURE := Vector2(1600, 1000)             # the size the borough pictures are drawn at
const REACH := 60.0                              # how close a click must be to a landmark, in picture pixels
const KINDS := {"home": "Yours", "brewery": "Breweries", "bar": "Bars and pubs", "shop": "Shops and food", "landmark": "Landmarks",
	"shortcut": "Shortcuts", "jump": "Jumps", "fun": "Fun stops"}
const BUILT := {"all": "You can drive every street, shortcut and jump here today.",
	"drivable": "You can drive these streets today. Most shortcuts and jumps are still planned.",
	"loop": "You can drive the main loop today. The side streets are planned.",
	"planned": "This is the plan. The streets aren't built for driving yet."}

var boroughs: Dictionary = {}
var _here := VALLEY
var _picked: Dictionary = {}
var _tabs: Dictionary = {}                       # borough id -> its button
var _map: TextureRect
var _mark: Control
var _list: VBoxContainer
var _about: Label


static func load_boroughs() -> Dictionary:
	var out: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	out.erase("_note")
	return out

## Every place in a borough: the ones listed for it, its shortcuts and jumps, plus the stops on its 3D map.
static func places(b: Dictionary) -> Array:
	var out: Array = b["spots"].duplicate()
	for r in b["roads"]:
		if r["kind"] == "shortcut":
			out.append(r.merged({"at": _halfway(r["pts"])}))
	for j in b["jumps"]:
		out.append(j.merged({"kind": "jump", "at": _halfway([j["from"], j["to"]])}))
	if not b.has("streets_from"):
		return out
	var have := out.map(func(s): return s["name"])
	var map: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(b["streets_from"]))
	for s in map["stops"]:
		if not have.has(s["name"]):
			out.append({"name": s["name"], "kind": _stop_kind(s["name"]), "at": s["pos"], "note": "In %s." % s["area"]})
	for s in map["taprooms"]:
		out.append({"name": s["name"], "kind": "home", "at": s["pos"], "note": "A run-down taproom in %s, for sale one day." % s["area"]})
	return out

## The point halfway along a line of [x, z] points.
static func _halfway(pts: Array) -> Array:
	var line := Curve2D.new()
	for p in pts:
		line.add_point(Vector2(p[0], p[1]))
	var mid := line.sample_baked(line.get_baked_length() * 0.5)
	return [mid.x, mid.y]

static func _stop_kind(place: String) -> String:
	for type in VenueAccounts.NAMED["the_heights"]:
		if place in VenueAccounts.NAMED["the_heights"][type]:
			return "bar" if type in ["pub", "dive_bar", "craft_bar"] else "shop"
	return "landmark"

## Where a place sits on its borough's picture, in picture pixels.
static func on_picture(b: Dictionary, at: Array) -> Vector2:
	var k: float = PICTURE.x * 0.5 / float(b["half"][0])
	return PICTURE * 0.5 + (Vector2(at[0], at[1]) - Vector2(b["center"][0], b["center"][1])) * k


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	boroughs = load_boroughs()
	_build()
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	show_borough(VALLEY)
	_tabs[VALLEY].grab_focus.call_deferred()

func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _here == VALLEY:
			_close()
		else:
			show_borough(VALLEY)
			_tabs[VALLEY].grab_focus()

func _close() -> void:
	closed.emit()
	queue_free()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	root.add_child(top)
	var group := ButtonGroup.new()
	for id in [VALLEY] + boroughs.keys():
		var tab := Button.new()
		tab.text = "The Valley" if id == VALLEY else str(boroughs[id]["name"])
		tab.toggle_mode = true
		tab.button_group = group
		tab.pressed.connect(show_borough.bind(id))
		top.add_child(tab)
		_tabs[id] = tab
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(gap)
	var close := Button.new()
	close.text = "X  Close"
	close.pressed.connect(_close)
	top.add_child(close)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	root.add_child(row)
	_map = TextureRect.new()
	_map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.mouse_filter = Control.MOUSE_FILTER_STOP
	_map.gui_input.connect(_on_map_input)
	row.add_child(_map)
	_mark = Control.new()
	_mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mark.draw.connect(_draw_mark)
	_map.add_child(_mark)

	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 300
	side.add_theme_constant_override("separation", 8)
	row.add_child(side)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	side.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_about = Label.new()
	_about.custom_minimum_size = Vector2(300, 190)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.add_theme_font_size_override("font_size", 15)
	side.add_child(_about)


## Turn to one borough, or to the whole valley.
func show_borough(id: String) -> void:
	_here = id
	_picked = {}
	_tabs[id].button_pressed = true
	_map.texture = load(MAP_DIR + id + ".png")
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	if id == VALLEY:
		for b in boroughs:
			_row(str(boroughs[b]["name"]), func(): show_borough(b); _tabs[b].grab_focus())
		_about.text = "Pick a borough to see its streets and landmarks."
	else:
		var here := places(boroughs[id])
		for kind in KINDS:
			var some := here.filter(func(s): return s["kind"] == kind)
			if some.is_empty():
				continue
			var head := Label.new()
			head.text = KINDS[kind]
			head.add_theme_color_override("font_color", NLStyle.GOLD)
			_list.add_child(head)
			for s in some:
				var b := _row(str(s["name"]), pick.bind(s))
				b.focus_entered.connect(pick.bind(s))
		_about.text = "%s: %s.\n\n%s" % [boroughs[id]["name"], boroughs[id]["tagline"], BUILT[boroughs[id]["built"]]]
	_mark.queue_redraw()

func _row(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.pressed.connect(cb)
	_list.add_child(b)
	return b

## Ring a place on the picture and say what it is.
func pick(s: Dictionary) -> void:
	_picked = s
	_about.text = "%s\n%s" % [s["name"], describe(_here, s)]
	_mark.queue_redraw()

static func describe(borough: String, s: Dictionary) -> String:
	var out: Array = []
	var brewery: Dictionary = NpcBreweryCatalog.by_name(str(s["name"])) if s["kind"] == "brewery" else {}
	if not brewery.is_empty():
		if NpcBreweryCatalog.is_open(brewery):
			out.append("Brewer: %s. %s" % [NpcBreweryCatalog.brewer_of(str(s["name"])), brewery["blurb"]])
		else:
			out.append("Not open yet.")
	if s.has("note"):
		out.append(str(s["note"]))
	if s["kind"] in ["shortcut", "jump", "fun"]:
		out.append("It's in the game now." if s.get("built", false) or load_boroughs()[borough]["built"] == "all" else "Planned. It isn't in the game yet.")
	var va = Engine.get_main_loop().root.get_node_or_null("VenueAccounts")
	if va != null:
		for v in va.venues.values():
			if v["name"] == s["name"] and v["borough"] == borough and va.is_active(v):
				out.append("They pour your beer.")
	if borough == "the_heights":
		for look in LandmarkGlass.looks():
			if look["name"] == s.get("glass", s["name"]):
				out.append("Look for the %s." % look["look"])
	return "\n".join(out)


## The picture's scale and corner inside the space it's given.
func _fit() -> Transform2D:
	var full := _map.texture.get_size()
	var k := minf(_map.size.x / full.x, _map.size.y / full.y)
	return Transform2D(0.0, Vector2(k, k), 0.0, (_map.size - full * k) * 0.5)

## Buildings stand up from their spot; shortcuts and jumps lie flat on it.
func _lift(s: Dictionary, up: float) -> Vector2:
	return Vector2.ZERO if s["kind"] in ["shortcut", "jump"] else Vector2(0, up)

func _draw_mark() -> void:
	if _picked.is_empty():
		return
	var fit := _fit()
	var at := fit * (on_picture(boroughs[_here], _picked["at"]) - _lift(_picked, 16 if _here == "the_heights" else 28))
	var r := (26.0 if _here == "the_heights" else 44.0) * fit.get_scale().x
	_mark.draw_arc(at, r, 0.0, TAU, 48, NLStyle.INK, 8.0, true)
	_mark.draw_arc(at, r, 0.0, TAU, 48, NLStyle.GOLD, 4.0, true)

func _on_map_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	var at: Vector2 = _fit().affine_inverse() * e.position
	if _here == VALLEY:
		var spot := at / _map.texture.get_size() * Vector2(2400, 1600)       # the valley map's own units
		var near := ""
		for id in boroughs:
			var v: Array = boroughs[id]["valley"]
			var mid := Vector2(v[0], v[1])
			if spot.distance_to(mid) < 330.0 and (near == "" or spot.distance_to(mid) < spot.distance_to(Vector2(boroughs[near]["valley"][0], boroughs[near]["valley"][1]))):
				near = id
		if near != "":
			show_borough(near)
			_tabs[near].grab_focus()
		return
	var best := {}
	var reach := REACH
	for s in places(boroughs[_here]):
		var far := at.distance_to(on_picture(boroughs[_here], s["at"]) - _lift(s, 20))
		if far < reach:
			reach = far
			best = s
	if best.is_empty():
		return
	for c in _list.get_children():
		if c is Button and c.text == best["name"]:
			c.grab_focus()
	pick(best)
