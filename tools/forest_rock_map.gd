# forest_rock_map.gd — writes out where the mountain is, for its Blender render
# (tools/blender/forest_mountain/build.py). It asks the game's own functions, so the
# picture always lines up with what you bump into. Run it again after moving the
# range, its trails, the ravine or the still's hollow, then render again.
#   godot --headless --path . -s res://tools/forest_rock_map.gd -- <out.png>
# One pixel = CELL game px. Red = rock, green = a trail or lookout, blue = the ravine.
extends SceneTree

const AREA := Rect2(640, 4260, 1760, 2200)
const CELL := 4.0

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var range_s = load("res://scripts/forest/forest_mountains.gd")
	var valley = load("res://scripts/forest/still_valley.gd")
	var out: String = OS.get_cmdline_user_args()[0]
	var im := Image.create(int(AREA.size.x / CELL), int(AREA.size.y / CELL), false, Image.FORMAT_RGB8)
	for y in im.get_height():
		for x in im.get_width():
			var p: Vector2 = AREA.position + Vector2(x + 0.5, y + 0.5) * CELL
			p.y = minf(p.y, 5890.0)   # the range runs on past the map's south edge
			var c := Color.BLACK
			var on: bool = range_s.on_range(p)
			if valley.in_pass(p) and p.distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS - 30.0:
				c = Color.BLUE
			elif range_s.on_trail(p) and p.distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS:
				c = Color.GREEN
			elif on and p.distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS - 6.0 or valley.in_mountain(p) and p.distance_to(Moonshine.STILL_POS) > Moonshine.VALLEY_RADIUS - 6.0:
				c = Color.RED
			im.set_pixel(x, y, c)
	im.save_png(out)
	quit(0)
