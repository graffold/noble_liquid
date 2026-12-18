extends Node2D
class_name BrewersDeskArt
## Blender-rendered Brewer's Desk (art work/desk 3d/build_desk.py + render_game.py):
## the desk, the computer and the radio are picked separately (GameManager.desk_style /
## computer_style / radio_style, saved) and re-skin live when any of them changes.
## Sprites are rendered at 2x with an ANCHOR pixel; the desk's anchor (floor point under
## its front-centre edge) sits on the front edge of the old 160 x 40 desk rect, and the
## computer / radio anchors sit on the desk top over the ComputerSeat / RadioSeat spots
## (offsets in desk_meta.json "seats").

const ART_DIR := "res://assets/brewery/desk/"
const DESKS := ["steel", "rustic", "oak", "toolchest", "keg"]
const DESK_NAMES := {"steel": "Stainless Workbench", "rustic": "Barnwood + Pipe", "oak": "Old Oak Pedestal",
		"toolchest": "Butcher Block on Tool Chests", "keg": "Slab on Kegs"}
const COMPUTERS := ["retro", "modern", "rugged", "dual", "bubble"]
const COMPUTER_NAMES := {"retro": "Beige 90s CRT", "modern": "Slim Monitor", "rugged": "Rugged Laptop",
		"dual": "Dual Monitors", "bubble": "Bubble All-in-One"}
const RADIOS := ["tape", "boombox", "jobsite", "midcentury", "bluespk"]
const RADIO_NAMES := {"tape": "Silver Tape Player", "boombox": "Boombox", "jobsite": "Jobsite Roll-Cage",
		"midcentury": "Mid-Century Table Radio", "bluespk": "Blue Bookshelf Speakers"}
## Game-px point (in BrewersDesk local space) of the desk's front-centre floor edge.
const DESK_FRONT := Vector2(0.0, 10.0)

static var _meta: Dictionary = {}

static func meta() -> Dictionary:
	if _meta.is_empty():
		var f := FileAccess.open(ART_DIR + "desk_meta.json", FileAccess.READ)
		if f:
			var m = JSON.parse_string(f.get_as_text())
			if m is Dictionary:
				_meta = m
	return _meta

static func anchor(key: String) -> Vector2:
	var a = meta().get(key, {}).get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1])) if a is Array and (a as Array).size() == 2 else Vector2.ZERO

static func seat(kind: String) -> Vector2:
	var s = meta().get("seats", {}).get(kind, [0, 0])
	return Vector2(float(s[0]), float(s[1])) if s is Array and (s as Array).size() == 2 else Vector2.ZERO

static func tex(key: String) -> Texture2D:
	var p := ART_DIR + key + ".png"
	return load(p) if ResourceLoader.exists(p) else null

## Adds the art to the scene's BrewersDesk (once) and hides the flat placeholder rects.
static func ensure(scene_root: Node) -> void:
	var desk := scene_root.find_child("BrewersDesk", true, false) as Node2D
	if desk == null or desk.get_node_or_null("DeskArt") != null:
		return
	if tex("desk_steel") == null:
		return                                  # art missing → keep the old rects
	var art := BrewersDeskArt.new()
	art.name = "DeskArt"
	desk.add_child(art)
	desk.move_child(art, 0)                     # seat labels draw over the art
	art.set_meta("fixture_art", true)
	for path in ["DeskVisual", "ComputerSeat/Visual", "RadioSeat/Visual"]:
		var n := desk.get_node_or_null(path) as CanvasItem
		if n:
			n.visible = false
			n.set_meta("keep_hidden", true)
	var title := desk.get_node_or_null("DeskTitle") as Control
	if title:                                   # lift the title clear of the monitors
		title.position.y = -100.0

var _desk: Sprite2D
var _computer: Sprite2D
var _radio: Sprite2D

func _ready() -> void:
	_desk = _spr("Desk")
	_computer = _spr("Computer")
	_radio = _spr("Radio")
	var gm := get_node_or_null("/root/GameManager")
	if gm and gm.has_signal("desk_style_changed"):
		gm.desk_style_changed.connect(refresh)
	refresh()

func _spr(n: String) -> Sprite2D:
	var s := Sprite2D.new()
	s.name = n
	s.centered = false
	s.scale = Vector2(0.5, 0.5)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(s)
	return s

func refresh() -> void:
	var gm := get_node_or_null("/root/GameManager")
	var d: String = str(gm.desk_style) if gm else "steel"
	var c: String = str(gm.computer_style) if gm else "retro"
	var r: String = str(gm.radio_style) if gm else "tape"
	if not DESKS.has(d): d = "steel"
	if not COMPUTERS.has(c): c = "retro"
	if not RADIOS.has(r): r = "tape"
	_place(_desk, "desk_" + d, DESK_FRONT)
	_place(_computer, "computer_" + c, DESK_FRONT + seat("computer"))
	_place(_radio, "radio_" + r, DESK_FRONT + seat("radio"))

func _place(s: Sprite2D, key: String, at: Vector2) -> void:
	s.texture = tex(key)
	s.position = at - anchor(key) * 0.5
