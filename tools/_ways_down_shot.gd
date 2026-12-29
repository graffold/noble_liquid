# A picture of every way down from the pallet (LineSim.DROPS), running, with bottles or cans:
#   Godot --path . -s res://tools/_ways_down_shot.gd -- out=<file.png> [can] [up]
# `up` = the first belt goes up the screen instead of across.
extends SceneTree

var _f := 0
var _out := "user://ways_down.png"

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 5:
		var args := OS.get_cmdline_user_args()
		for a in args:
			if a.begins_with("out="): _out = a.substr(4)
		root.size = Vector2i(1280, 720)
		var bg := ColorRect.new()
		bg.color = Color("4a3218")
		bg.size = Vector2(1280, 720)
		root.add_child(bg)
		var n := 0
		for key: String in LineSim.DROPS:
			var pts := [[-150.0, 60.0], [-150.0, -60.0], [-38.0, -60.0], [-38.0, 0.0]] if "up" in args else [[-150.0, 0.0], [-38.0, 0.0]]
			var belts := [LineSim.new_belt(pts), LineSim.new_belt([[38.0, 0.0], [90.0, 0.0]]), LineSim.new_belt([[0, 0], [1, 0]])]
			belts[0]["drop"] = key
			var own := {"belts": belts.slice(0, 3), "levels": {"filler": 1}, "unload": pts[0] + [false]}
			var sim := LineSim.new(own, not "can" in args)
			sim.step(23.0)
			var art := OwnLineArt.new()
			root.add_child(art)
			art.show_line(PackagingLineSpec.CAN if "can" in args else PackagingLineSpec.BOTTLE, sim)
			art.running = true
			art.scale = Vector2(1.15, 1.15)
			art.position = Vector2(205 + (n % 4) * 315, 160 + (n / 4) * 235)
			var l := Label.new()
			l.text = LineSim.DROPS[key]["name"]
			l.position = art.position + Vector2(-190, 62)
			root.add_child(l)
			n += 1
	if _f == 25:
		root.get_texture().get_image().save_png(_out)
		return true
	return false
