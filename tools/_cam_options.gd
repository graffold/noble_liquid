# Chase-camera options, one still each (needs a window, not --headless):
#   Godot --path . -s res://tools/_cam_options.gd
# Velvet Bubble with the beer pallet, rolling slowly on the test-track circuit.
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/c4f36b05-29cc-4bf4-a0d1-a4fe7de536ce/scratchpad/cam/"
# [name, distance behind, height, look-ahead, look-at height]
const OPTS := [
	["B_higher_chase",  9.0,  6.5, 3.0, 1.2],
	["B1_closer",       7.5,  5.6, 3.0, 1.2],
	["B2_closer",       6.5,  5.0, 2.5, 1.1],
	["B3_closest",      5.5,  4.4, 2.0, 1.0],
]
var _s = null

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	DirAccess.make_dir_recursive_absolute(OUT)
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
	_run()

func _wait(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	await _wait(5)
	_s._on_pack_cancelled()
	_s._pack_view.queue_free()           # the packing menu would cover the shot
	await _wait(10)
	_s._load_mode = 3                    # the beer pallet, drawn on the bed
	_s._spawn_van()
	await _wait(20)
	for o in OPTS:
		var v = _s._van
		v.position = _s._start
		v.rotation = Vector3(0, _s._start_yaw, 0)
		v.velocity = Vector3.ZERO
		v.cam_dist = o[1]; v.cam_height = o[2]; v.cam_lookahead = o[3]; v.cam_look_y = o[4]
		Input.action_press("gas", 1.0)
		await _wait(110)
		Input.action_release("gas")
		await _wait(40)                  # let the camera settle while rolling
		root.get_texture().get_image().save_png(OUT + o[0] + ".png")
		print("[cam] ", o[0], "  mph ", snappedf(Vector2(v.velocity.x, v.velocity.z).length() / 0.44704, 0.1))
	quit()
