extends Node2D
class_name TaproomBackWall
## The taproom's BACK WALL, seen face-on in the OPEN (turned) taproom view (user 12-03:
## "focus on the back wall … the walls need to be visible in taproom mode" — players
## decorate it with label posters, logo signs, a chalkboard tap list, later plants…).
##
## Lives under World/Taproom, so it's in ROOM coords (the old north back-bar wall =
## the building's east wall; TaproomView turns the room). The wall stands on the tap
## bays' wall line (room y 70) and rises 2.9 m (138 px: 54.7 px/m × cos 30°) — past
## the old room top (y 20), which the turned camera now shows (TaproomView.TURNED_BOUNDS).
## Art: art work/taproom 3d/build_back_wall.py → assets/taproom/wall/wall_<style>.png,
## a seamless 240 × 276 px tile at 2x, one per bar style. Hidden in the closed view
## (the wall is seen edge-on there).

const WALL_DIR := "res://assets/taproom/wall/"
const FLOOR_LINE := 70.0          # room y where the wall meets the floor (tap bays' wall line)
const WALL_H := 138.0             # visible wall height on screen (2.9 m)
const X0 := 1350.0                # north wall …
const X1 := 2530.0                # … to the south wall (room x)
const TOP_Y := FLOOR_LINE - WALL_H

var _face: TextureRect = null
var _face2: TextureRect = null      # the wall's other side of the patio door (user 12-04)
var _door: Sprite2D = null
var _gap_top: ColorRect = null
var _gap_floor: Polygon2D = null
var _gap_shade: TextureRect = null
## The patio door gap (room x) — PatioState.DOOR_X0..X1.
const DOOR_X0 := 2292.0
const DOOR_X1 := 2388.0
var _top_shade: TextureRect = null
var _foot: ColorRect = null
var decor: TaproomWallDecor = null

static func ensure(main: Node) -> void:
	var room := main.get_node_or_null("World/Taproom")
	if room == null or room.get_node_or_null("TaproomBackWall") != null:
		return
	var w := TaproomBackWall.new()
	w.name = "TaproomBackWall"
	room.add_child(w)
	room.move_child(w, 0)            # behind the taps, signs and everything else in the room

func _ready() -> void:
	_face = TextureRect.new()
	_face.name = "WallFace"
	_face.stretch_mode = TextureRect.STRETCH_TILE
	_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.position = Vector2(X0, TOP_Y)
	_face.scale = Vector2(0.5, 0.5)                    # tiles are rendered at 2x
	_face.size = Vector2(DOOR_X0 - X0, WALL_H) * 2.0
	add_child(_face)
	_face2 = _face.duplicate() as TextureRect
	_face2.name = "WallFace2"
	_face2.position = Vector2(DOOR_X1, TOP_Y)
	_face2.size = Vector2(X1 - DOOR_X1, WALL_H) * 2.0
	add_child(_face2)
	# the doorway: patio ground seen through it, wall-top colour above (behind the door art)
	_gap_top = ColorRect.new()
	_gap_top.color = Color(0.24, 0.20, 0.17)
	_gap_top.position = Vector2(DOOR_X0, TOP_Y - 40.0)
	_gap_top.size = Vector2(DOOR_X1 - DOOR_X0, 40.0 + 40.0)
	_gap_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_gap_top)
	_gap_floor = Polygon2D.new()
	_gap_floor.polygon = PackedVector2Array([Vector2(DOOR_X0, -28), Vector2(DOOR_X1, -28), Vector2(DOOR_X1, FLOOR_LINE), Vector2(DOOR_X0, FLOOR_LINE)])
	_gap_floor.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var guv := PackedVector2Array()
	for q in _gap_floor.polygon:
		guv.append(q * 2.0)
	_gap_floor.uv = guv
	add_child(_gap_floor)
	_gap_shade = _gradient_rect(Vector2(DOOR_X0, -28), Vector2(DOOR_X1 - DOOR_X0, 40), Color(0, 0, 0, 0.45), Color(0, 0, 0, 0))
	_door = Sprite2D.new()
	_door.name = "PatioDoor"
	_door.centered = false
	_door.scale = Vector2(0.5, 0.5)
	_door.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_door.position = Vector2((DOOR_X0 + DOOR_X1) * 0.5, FLOOR_LINE)
	add_child(_door)
	# ceiling shadow along the top edge + a soft contact shadow where wall meets floor
	_top_shade = _gradient_rect(Vector2(X0, TOP_Y), Vector2(X1 - X0, 26), Color(0, 0, 0, 0.55), Color(0, 0, 0, 0))
	_foot = ColorRect.new()
	_foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_foot.color = Color(0, 0, 0, 0.28)
	_foot.position = Vector2(X0, FLOOR_LINE)
	_foot.size = Vector2(X1 - X0, 3)
	add_child(_foot)
	decor = TaproomWallDecor.new()          # posters, logo signs, chalkboards
	decor.name = "Decor"
	add_child(decor)
	_add_body()
	var gm := get_node_or_null("/root/GameManager")
	var ps0 := get_node_or_null("/root/PatioState")
	if ps0 and ps0.has_signal("changed"):
		ps0.changed.connect(refresh)
	if gm and gm.has_signal("bar_style_changed"):
		gm.bar_style_changed.connect(func(_s): refresh())
	var tv := get_node_or_null("/root/TaproomView")
	if tv and tv.has_signal("view_swapped"):
		tv.view_swapped.connect(func(_t): refresh())
	refresh()

func _gradient_rect(pos: Vector2, sz: Vector2, a: Color, b: Color) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, a)
	g.set_color(1, b)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 64
	var r := TextureRect.new()
	r.texture = gt
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.position = pos
	r.size = sz
	add_child(r)
	return r

## The wall is solid: nobody walks "on" it (the strip in front of the old room top).
func _add_body() -> void:
	var b := StaticBody2D.new()
	b.name = "BackWallBody"
	var y0 := TOP_Y - 40.0
	var y1 := FLOOR_LINE - 8.0
	for seg in [[X0, DOOR_X0], [DOOR_X1, X1]]:   # open at the patio door
		var cs := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = Vector2(float(seg[1]) - float(seg[0]), y1 - y0)
		cs.shape = sh
		cs.position = Vector2((float(seg[0]) + float(seg[1])) * 0.5, (y0 + y1) * 0.5)
		b.add_child(cs)
	add_child(b)

static func style_tex(style: String) -> Texture2D:
	var p := WALL_DIR + "wall_%s.png" % style
	if not ResourceLoader.exists(p):
		p = WALL_DIR + "wall_industrial.png"
	return load(p) if ResourceLoader.exists(p) else null

func refresh() -> void:
	var gm := get_node_or_null("/root/GameManager")
	_face.texture = style_tex(str(gm.bar_style) if gm else "industrial")
	_face2.texture = _face.texture
	var dst := str(gm.bar_style) if gm else "industrial"
	var dp := "res://assets/taproom/patio/door_%s.png" % dst
	if ResourceLoader.exists(dp):
		_door.texture = load(dp)
		_door.offset = -_door_anchor(dst)
	var tv := get_node_or_null("/root/TaproomView")
	# only the open (turned) view looks at the wall face-on
	var face_on: bool = tv == null or int(tv.room_screen_quarters()) == 0
	var ps := get_node_or_null("/root/PatioState")
	var fp := "res://assets/taproom/patio/floor/%s.png" % (str(ps.floor_kind) if ps else "pavers")
	if ResourceLoader.exists(fp):
		_gap_floor.texture = load(fp)
	for c in [_face, _face2, _door, _top_shade, _foot, decor, _gap_top, _gap_floor, _gap_shade]:
		(c as CanvasItem).visible = face_on

## The door render's anchor (floor centre of the doorway) from patio_meta.json.
func _door_anchor(style: String) -> Vector2:
	var f := FileAccess.open("res://assets/taproom/patio/patio_meta.json", FileAccess.READ)
	if f == null:
		return Vector2.ZERO
	var m = JSON.parse_string(f.get_as_text())
	var a = m.get("door_" + style, {}).get("anchor", [0, 0]) if m is Dictionary else [0, 0]
	return Vector2(float(a[0]), float(a[1]))
