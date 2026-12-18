extends Node2D
class_name ServingStation
## The bar's SERVING STATION (user 11-09): a black ribbed rubber mat on the right end of
## the bar where poured pints wait (BarPintRail draws them here), a chrome brace rail
## standing on each side, and no stool in front. GameManager.serving_slots (1-4, saved)
## sets how many stool-widths it covers; each slot holds 5 pints (1 slot = 5, 2 = 10…)
## and removes the bar seat in front of it. Blender art: art work/taproom 3d/
## build_station.py → assets/taproom/bar/station_mat.png + station_brace.png.

const BAR_RIGHT := 1850.0          # right end of the BarCounter (x 1350…1850)
const BAR_FRONT_Y := 245.0         # bar art anchor line (BarCounter y 230 + 15)
const SLOT_W := 60.0               # one stool-width (stools every 60 px)
const ART_DIR := "res://assets/taproom/bar/"
const ART_SCALE := 0.5

static func _gm() -> Node:
	var ml := Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null("GameManager") if ml else null

static func slots() -> int:
	var gm := _gm()
	return int(gm.serving_slots) if gm and gm.get("serving_slots") != null else 1

static func width() -> float:
	return SLOT_W * slots()

static func x0() -> float:
	return BAR_RIGHT - width()

## A bar seat at this x is open (not covered by the serving station).
static func seat_open(x: float) -> bool:
	return x < x0()

static func ensure(main: Node) -> void:
	var taproom := main.get_node_or_null("World/Taproom")
	if taproom == null or taproom.get_node_or_null("ServingStation") != null \
			or not ResourceLoader.exists(ART_DIR + "station_mat.png"):
		return
	var s := ServingStation.new()
	s.name = "ServingStation"
	s.z_index = 2                    # over the bar top, under the waiting pints (z 50)
	taproom.add_child(s)

var _meta: Dictionary = {}

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var f := FileAccess.open(ART_DIR + "bar_meta.json", FileAccess.READ)
	if f:
		var m = JSON.parse_string(f.get_as_text())
		if m is Dictionary:
			_meta = m
	var gm := _gm()
	if gm and gm.has_signal("serving_slots_changed"):
		gm.serving_slots_changed.connect(func(_n): _rebuild())
	if gm and gm.has_signal("bar_style_changed"):
		gm.bar_style_changed.connect(func(_s): _rebuild())
	_rebuild()

## Mat slots + the two brace pipes as Sprite2Ds (like the bar art).
func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	var gm := _gm()
	var st: String = str(gm.bar_style) if gm else "rustic"
	var bkey := "station_brace_" + st          # pipe metal matches the style (user 11-09)
	if not ResourceLoader.exists(ART_DIR + bkey + ".png"):
		bkey = "station_brace"
	var mkey := "station_mat_" + st            # mat colour stands out from that bar top (user 11-09)
	if not ResourceLoader.exists(ART_DIR + mkey + ".png"):
		mkey = "station_mat"
	for k in slots():
		_spr(mkey, Vector2(BAR_RIGHT - SLOT_W * (k + 0.5), BAR_FRONT_Y))
	for bx in [x0() + 3.0, BAR_RIGHT - 3.0]:
		_spr(bkey, Vector2(bx, BAR_FRONT_Y))

func _spr(key: String, at: Vector2) -> void:
	var s := Sprite2D.new()
	s.texture = load(ART_DIR + key + ".png")
	s.centered = false
	s.scale = Vector2(ART_SCALE, ART_SCALE)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.position = at - _anchor(key) * ART_SCALE
	add_child(s)

func _anchor(key: String) -> Vector2:
	var a = _meta.get(key, {}).get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1]))

