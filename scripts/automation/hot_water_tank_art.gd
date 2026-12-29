# hot_water_tank_art.gd — what's fitted to a hot or cold water tank, and the water in its sight glass.
# Drawn over the CellarGear picture on the floor, and with the tank itself (with_tank) in
# the set-up menu, scaled up. Art: tools/blender/build_hot_water_tank.py.
class_name HotWaterTankArt
extends Node2D

const DIR := "res://assets/brewery/automation/"
const FLOOR_PX := 54.7       # px per metre across the floor
const UP_PX := 35.0          # px per metre up
const PIC_SCALE := 1.0 / 6.0 # the parts are rendered 3x, the floor art shows at half size
# metres; the same numbers as the Blender script
const GLASS := Vector3(-0.02, -0.385, 0.37)
const GLASS_TALL := 1.04
const SENSOR := Vector3(0.27, -0.42, 0.40)
const LAMP := Vector3(-0.46, -0.39, 0.95)
const DRAIN := Vector3(0.10, -0.45, 0.22)
const WATER := Color(0.36, 0.68, 0.92)

var state: Dictionary = {}
var with_tank := false
static var _pics: Dictionary = {}

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _process(_delta: float) -> void:
	queue_redraw()

static func _pic(n: String) -> Texture2D:
	if not _pics.has(n):
		_pics[n] = load(DIR + n + ".png")
	return _pics[n]

static func spot(m: Vector3) -> Vector2:
	return Vector2(m.x * FLOOR_PX, -(m.y * FLOOR_PX + m.z * UP_PX))

## Where a contact sensor's cap is when it sits `at` of the way up the tank, and back again.
static func sensor_spot(at: float) -> Vector2:
	return spot(Vector3(SENSOR.x, SENSOR.y, GLASS.z + GLASS_TALL * at))

static func height_at(y: float) -> float:
	return (sensor_spot(0.0).y - y) / (GLASS_TALL * UP_PX)

func _put(n: String, up := 0.0) -> void:
	var t := _pic(n)
	var size := t.get_size() * PIC_SCALE
	draw_texture_rect(t, Rect2(-size * 0.5 - Vector2(0, up * UP_PX), size), false)

func _draw() -> void:
	if state.is_empty():
		return
	if with_tank:
		_put("tank_big_cold" if state["cold"] else "tank_big")
	var foot := spot(GLASS)
	var tall := GLASS_TALL * UP_PX * LevelControl.fill(state)
	draw_rect(Rect2(foot.x - 1.2, foot.y - tall, 2.4, tall), WATER)
	if state["valve"]:
		_put("part_valve")
	if state["box"]:
		_put("part_control_box")
	if state["radar"]:
		_put("part_radar")
	if state["empty"]:
		_put("part_empty_sensor")
	for k: String in ["low", "high"]:
		if state[k]:
			_put("part_sensor", GLASS.z + GLASS_TALL * float(state[k + "_at"]) - SENSOR.z)
	if state["valve"]:
		draw_circle(spot(LAMP), 1.3, Color(0.35, 0.95, 0.45) if state["open"] else Color(0.35, 0.12, 0.10))
	if state["draining"] and float(state["gal"]) > 0.0:
		var d := spot(DRAIN)
		draw_line(d, d + Vector2(0, DRAIN.z * UP_PX), WATER, 1.6)
