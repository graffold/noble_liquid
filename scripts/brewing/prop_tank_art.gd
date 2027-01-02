# prop_tank_art.gd — what's in a yeast prop tank, seen through its window, with bubbles while air
# goes in. Drawn over its picture on the floor, and with the tank itself (with_tank) in its menu.
# Art: tools/blender/build_hot_water_tank.py (prop_tank); keep the numbers in step with it.
class_name PropTankArt
extends Node2D

const WINDOW := Vector3(-0.11, -0.40, 0.88)     # the middle of its foot, metres
const TALL := 0.50
const WIDE := 0.072
const WORT := Color("D98A2B")
const YEAST := Color("F0E3BE")

var state: Dictionary = {}
var with_tank := false
var _t := 0.0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if with_tank:
		var pic: Texture2D = HotWaterTankArt._pic("prop_tank_big")
		var size := pic.get_size() * HotWaterTankArt.PIC_SCALE
		draw_texture_rect(pic, Rect2(-size * 0.5, size), false)
	var full := clampf(float(state["gal"]) / PropTank.CAPACITY, 0.0, 1.0)
	if full <= 0.0:
		return
	var foot := HotWaterTankArt.spot(WINDOW)
	var wide := WIDE * HotWaterTankArt.FLOOR_PX
	var tall := TALL * HotWaterTankArt.UP_PX * full
	var thick := clampf(PropTank.cells(state) / (float(state["gal"]) * PropTank.food_per_gal()), 0.0, 1.0)
	var sunk := PropTank.settled(state)
	draw_rect(Rect2(foot.x - wide * 0.5, foot.y - tall, wide, tall), WORT.lerp(YEAST, thick * (1.0 - sunk)))
	if thick > 0.0 and sunk > 0.0:
		var low := tall * 0.25 * thick * sunk
		draw_rect(Rect2(foot.x - wide * 0.5, foot.y - low, wide, low), YEAST)
	if state["air"]:
		for i in 5:
			var up := fmod(_t * 0.5 + i * 0.2, 1.0)
			draw_circle(foot + Vector2(sin(i * 2.4 + _t) * wide * 0.3, -up * tall), 0.35, Color(1, 1, 1, 0.8))
