# Hop weighing review shots (needs a window or xvfb): pellets, whole cones and old hops on the table
# scale, pellets and cones on the floor scale, extract.
#   Godot --fixed-fps 60 --path . -s res://tools/_hop_weighing_shot.gd -- <dir>
extends SceneTree

var _dir := "user://"

func _initialize() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		_dir = OS.get_cmdline_user_args()[0] + "/"
	root.size = Vector2i(1280, 720)
	_go.call_deferred()

func _go() -> void:
	await process_frame
	var s := Node.new()
	root.add_child(s)
	current_scene = s
	# name, hop, lb, source, lb in the tub, pour speed
	for c in [["table-pellets", "Citra", 9.0, {"kind": "purchased", "form": "pellet"}, 5.0, 2.6],
			["table-cones", "Cascade", 9.0, {"kind": "home", "form": "whole_cone", "star": 4}, 4.4, 1.8],
			["table-old-pellets", "East Kent Goldings", 12.0, {"kind": "supplier", "form": "pellet", "star": 2}, 9.0, 1.5],
			["floor-pellets", "Citra", 32.0, {"kind": "purchased", "form": "pellet"}, 15.0, 8.0],
			["floor-cones", "Cascade", 30.0, {"kind": "home", "form": "whole_cone", "star": 4}, 6.0, 5.0],
			["table-extract", "Magnum", 2.0, {"kind": "extract", "form": "extract"}, 0.9, 0.35]]:
		var game = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
		s.add_child(game)
		game.start([{"hop": c[1], "oz": c[2] * 16.0, "timing": "60 min boil"}, {"hop": "Saaz", "oz": 24.0, "timing": "Flameout"}], "", 0)
		game._start_weighing(0)
		game._close_source_dialog()
		game._pick_source(c[3])
		game._current_pour_speed = c[5]
		game._current_lbs = maxf(0.0, c[4] - c[5] * 1.2)
		game._pour_button_held = true
		RenderingServer.render_loop_enabled = false     # only the shot needs drawing (run with --fixed-fps 60)
		while game._current_lbs < c[4] or game._surge < 1.2 and c[3]["form"] == "whole_cone":
			await process_frame
		RenderingServer.render_loop_enabled = true
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_png(_dir + c[0] + ".png")
		print("[shot] " + c[0])
		game._on_close()
		await process_frame
	quit()
