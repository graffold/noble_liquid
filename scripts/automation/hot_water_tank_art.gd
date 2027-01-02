# hot_water_tank_art.gd — what's fitted to a cleaning tank, and the water in its sight glass.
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
# a pathway's ends and its number plate
const PATH_OUT := Vector3(0.95, -0.08, 0.98)
const PATH_BACK := Vector3(0.95, -0.08, 0.58)
const PIPE_FROM := -0.26       # the stretch of either pipe a meter can slide along
const PIPE_TO := 0.66
const METER_AT := 0.02         # where the meters are rendered
const PLATE := Vector3(0.0, 0.04, 1.33)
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

static func _along(m: Dictionary) -> float:
	return lerpf(PIPE_FROM, PIPE_TO, float(m["at"]))

## Where a pathway's meter is, and back again: which pipe a point is nearest, and how far along.
static func meter_spot(m: Dictionary) -> Vector2:
	return spot(Vector3(_along(m), PATH_OUT.y, PATH_OUT.z if m["pipe"] == "out" else PATH_BACK.z))

static func pipe_at(p: Vector2) -> Dictionary:
	var halfway := (spot(PATH_OUT).y + spot(PATH_BACK).y) * 0.5
	return {"pipe": "out" if p.y < halfway else "back", "at": clampf(inverse_lerp(PIPE_FROM, PIPE_TO, p.x / FLOOR_PX), 0.0, 1.0)}

func _put(n: String, up := 0.0, along := 0.0) -> void:
	var t := _pic(n)
	var size := t.get_size() * PIC_SCALE
	draw_texture_rect(t, Rect2(-size * 0.5 + Vector2(along * FLOOR_PX, -up * UP_PX), size), false)

func _draw() -> void:
	if state.is_empty():
		return
	if CipPathway.is_path(state):
		_draw_pathway()
		return
	if with_tank:
		_put("tank_big_" + state["chem"] if ChemTank.is_chem(state) else "tank_big_cold" if state["cold"] else "tank_big")
	var foot := spot(GLASS)
	var tall := GLASS_TALL * UP_PX * LevelControl.fill(state)
	draw_rect(Rect2(foot.x - 1.2, foot.y - tall, 2.4, tall), WATER)
	for part: String in ChemTank.PARTS:
		if state.get(part, false):
			_put("part_" + part + ("_" + state["doser_pump"] if part == "doser" and state["doser_pump"] != "diaphragm" else ""))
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

func _draw_pathway() -> void:
	if with_tank:
		_put("pathway_big")
	if state["pump"] != CipPump.OWN:         # its own one is in the picture; these cover it
		_put("part_pump_" + state["pump"])
	if state["bypass"]:
		_put("part_bypass")
	for part: String in ["heater", "box"]:
		if state.get(part, false):
			_put("part_path_" + part)
	for m: Dictionary in state["meters"]:
		_put(CipPathway.METERS[m["type"]]["pic"], (PATH_OUT.z if m["pipe"] == "out" else PATH_BACK.z) - PATH_BACK.z, _along(m) - METER_AT)
	# its number, the right way round on a flipped one too
	draw_set_transform(spot(PLATE), 0.0, Vector2(0.125 * signf(scale.x), 0.125))
	draw_string(NLStyle.title_font(), Vector2(-40, 22), str(state["pathway"]), HORIZONTAL_ALIGNMENT_CENTER, 80, 60, Color(0.12, 0.2, 0.32))
	draw_set_transform(Vector2.ZERO)
