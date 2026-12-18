# tools/_photo_camera_test2.gd — camera in the forest + cave, the 3D car camera
# on The Heights (orbit angles), and a beer staged into a camera photo in the
# Photo Studio. KO-test save read-only; test photos deleted at the end.
#   godot --path . res://tools/_photo_camera_test2.tscn -- <out_dir>
extends Node

const SLOT := 5
var _ids: Array = []

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _save(out: String, nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(nm + ".png"))
	print("[cam2] saved ", nm)

func _snap(cam: PhotoCamera) -> Dictionary:
	var got: Array = []
	cam.shot_taken.connect(func(s): got.append(s))
	cam.call("_snap")
	await _frames(12)
	var s: Dictionary = got[0] if not got.is_empty() else {}
	if s.has("id"):
		_ids.append(int(s["id"]))
	print("[cam2] SHOT %s tags=%s score=%.2f" % [s.get("label"), s.get("tags"), float(s.get("subject_score", 0))])
	return s

func _shoot_2d(out: String, scene: String, nm: String) -> Dictionary:
	get_tree().change_scene_to_file(scene)
	await _frames(120)
	var cam := PhotoCamera.open(get_tree())
	await _frames(4)
	var subs: Array = cam.get("_subjects")
	print("[cam2] %s: %d subjects" % [scene.get_file(), subs.size()])
	for s in subs.slice(0, 14):
		print("    · ", s["label"], "  ", s["tags"])
	cam.call("_step_subject", 1)
	await _frames(40)
	await _save(out, nm + "_viewfinder")
	var shot: Dictionary = await _snap(cam)
	cam.call("_close")
	await _frames(3)
	return shot

func _ready() -> void:
	var out := OS.get_user_data_dir()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1500, 900)
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = SLOT
	ss.load_game()
	ss.active_slot = -1
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	var sm = get_node("/root/SocialMediaState")

	var forest: Dictionary = await _shoot_2d(out, "res://scenes/forest.tscn", "forest")
	var cave: Dictionary = await _shoot_2d(out, "res://scenes/cave.tscn", "cave")

	# ── the car ──
	get_tree().change_scene_to_file("res://scenes/heights2.tscn")
	var car: Node3D = null
	for i in 900:
		await get_tree().process_frame
		car = PhotoCamera3D.find_car(get_tree())
		if car != null and i > 200:
			break
	print("[cam2] car found=", car != null, " available=", PhotoCamera3D.car_available(get_tree()))
	var road: Dictionary = {}
	if car != null:
		await _save(out, "car_plain_drive_view")
		var cam3: PhotoCamera = PhotoCamera3D.open_car(get_tree())
		await _frames(30)
		for i in [0, 2, 4, 5]:
			cam3.call("_apply_angle", i, true)
			await _frames(8)
			await _save(out, "car_angle_%d" % i)
		cam3.call("_apply_angle", 0, true)
		cam3.set("_t_yaw", float(cam3.get("_yaw")) + 2.2)
		cam3.set("_target_zoom", 0.6)
		cam3.call("_settle")
		await _frames(8)
		await _save(out, "car_orbit_wide")
		cam3.call("_apply_angle", 4, true)
		await _frames(6)
		road = await _snap(cam3)
		cam3.call("_close")
		await _frames(4)
	print("[cam2] paused after close=", get_tree().paused)

	# ── a beer staged into your own photo (studio) ──
	var base_shot: Dictionary = road if not road.is_empty() else forest
	var p: Dictionary = PostPhoto.new_shot_photo(base_shot, "Out on deliveries.")
	var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
	ed.call("setup", p, sm, "The Heights")
	get_tree().root.add_child(ed)
	await _frames(10)
	await _save(out, "studio_shot_no_beer")
	print("[cam2] studio beers: ", (ed.call("_beer_names") as Array).slice(0, 6))
	ed.call("_set_shot_beer", "Pale Never Fails")
	await _frames(14)
	var ph: Dictionary = ed.get("_photo")
	var sc: Dictionary = sm.call("photo_score", ph)
	var notes: Array = []
	for n in sc["notes"]:
		notes.append(("+ " if n["good"] else "- ") + str(n["text"]))
	print("[cam2] WITH BEER glass=%s can=%s score=%.2f %s" % [(ph["glass"] as Dictionary).get("show"),
		(ph["package"] as Dictionary).get("show"), float(sc["score"]), str(notes)])
	await _save(out, "studio_shot_with_beer")
	ed.call("_on_cancel")
	await _frames(2)
	# a beer post moved onto your photo and back
	var bp: Dictionary = PostPhoto.new_photo(PostPhoto.beer_info("Pale Never Fails"), "river", 18)
	var moved: Dictionary = PostPhoto.to_shot(bp, base_shot)
	var back: Dictionary = PostPhoto.to_place(moved, "mountain", 9)
	print("[cam2] to_shot kind=%s beer=%s · to_place backdrop=%s time=%s beer=%s" % [moved.get("kind"),
		(moved["beer"] as Dictionary).get("name"), back.get("backdrop"), back.get("time"), (back["beer"] as Dictionary).get("name")])
	print("[cam2] out_there post: ", not (sm.call("get_post", "out_there") as Dictionary).is_empty(),
		" road shots=", (sm.call("shots_with_tags", ["road", "forest", "cave"]) as Array).size())
	for id in _ids:
		sm.call("delete_shot", id)
	var ms = get_node("/root/MenuStack")
	while ms.is_open():
		ms.pop()
	print("[cam2] done → ", out)
	get_tree().quit()
