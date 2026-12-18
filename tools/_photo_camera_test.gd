# tools/_photo_camera_test.gd — the player's camera in the REAL brewery + farm.
# Loads the KO-test save read-only, opens PhotoCamera in the brewery, jumps to a
# tank, snaps; then in outside.tscn jumps to a crop field and snaps; then opens
# the Marketing screen on "What's brewing?" + "We grew this" and checks the
# camera-roll photo is staged. Test photo files are deleted at the end.
#   godot --path . res://tools/_photo_camera_test.tscn -- <out_dir>
extends Node

const SLOT := 5

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _save(out: String, nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(nm + ".png"))
	print("[cam] saved ", nm)

func _shoot(out: String, scene: String, want_tag: String, nm: String) -> Dictionary:
	get_tree().change_scene_to_file(scene)
	await _frames(90)
	var cam := PhotoCamera.open(get_tree())
	await _frames(4)
	var subs: Array = cam.get("_subjects")
	print("[cam] %s: %d subjects" % [scene.get_file(), subs.size()])
	for s in subs:
		print("    · ", s["label"], "  tags=", s["tags"], " base=", s["base"])
	var pick: int = 0
	for i in subs.size():
		if want_tag in subs[i]["tags"]:
			pick = i
			break
	cam.set("_sub_i", pick - 1)
	cam.call("_step_subject", 1)
	await _frames(40)
	await _save(out, nm + "_viewfinder")
	if nm == "brewery":
		# wide on the tank row + keg zones, with the player walked into frame
		var pl = get_node("/root/PlayerMover").get("player")
		var fv: Node2D = get_tree().get_first_node_in_group("fermentor_tanks")
		var kz: Node = get_tree().current_scene.find_child("KegPalletStation1", true, false)
		var mid: Vector2 = (fv.global_position + (kz as Node2D).global_position) * 0.5 if kz else fv.global_position
		if pl: pl.global_position = mid + Vector2(60, 40)
		cam.set("_target", mid)
		cam.set("_center", mid)
		cam.set("_target_zoom", 1.1)
		cam.set("_zoom", 1.1)
		await _frames(20)
		await _save(out, "brewery_wide_with_player")
		cam.call("_toggle_player")
		await _frames(6)
		await _save(out, "brewery_wide_no_player")
		cam.call("_toggle_player")
		await _frames(2)
	var got: Array = []
	cam.shot_taken.connect(func(s): got.append(s))
	cam.call("_snap")
	await _frames(12)
	await _save(out, nm + "_snap")
	var shot: Dictionary = got[0] if not got.is_empty() else {}
	print("[cam] SHOT label=%s tags=%s score=%.2f luma=%.2f file=%s" % [shot.get("label"), shot.get("tags"),
		float(shot.get("subject_score", 0)), float(shot.get("luma", 0)), FileAccess.file_exists(str(shot.get("path", "")))])
	cam.call("_close")
	await _frames(3)
	return shot

func _marketing(out: String, post_id: String, nm: String) -> void:
	var scr: CanvasLayer = load("res://scripts/ui/social_media_screen.gd").new()
	get_tree().root.add_child(scr)
	await _frames(2)
	scr.call("_select_post", post_id)
	await _frames(12)
	await _save(out, nm)
	var sp: Dictionary = scr.get("_shot_photo")
	print("[cam] MARKETING %s staged=%s quality=%.2f caption=%s" % [post_id, not sp.is_empty(),
		float(scr.call("_quality", "shot")), str((sp.get("caption", {}) as Dictionary).get("text", ""))])
	if post_id == "teaser" and not sp.is_empty():
		var ed: CanvasLayer = load("res://scripts/ui/post_photo_editor.gd").new()
		ed.call("setup", sp, get_node("/root/SocialMediaState"), "The Heights")
		scr.add_child(ed)
		await _frames(14)
		await _save(out, "studio_shot")
		ed.call("_on_cancel") if ed.has_method("_on_cancel") else ed.queue_free()
		await _frames(2)
	scr.queue_free()
	var ms = get_node("/root/MenuStack")
	while ms.is_open():
		ms.pop()
	await _frames(2)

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
	ss.active_slot = -1            # read-only from here
	get_node("/root/GameManager").is_new_game = false
	var dummy := Node.new()
	get_tree().root.add_child(dummy)
	get_tree().current_scene = dummy
	var sm = get_node("/root/SocialMediaState")
	var roll0: int = (sm.get("camera_roll") as Array).size()
	var tank: Dictionary = await _shoot(out, "res://scenes/main.tscn", "brewery", "brewery")
	await _marketing(out, "teaser", "marketing_teaser")
	# a few rows of barley well along (the save has nothing planted)
	var fs = get_node("/root/FarmState")
	for i in mini(12, int(fs.cell_count())):
		var c: Dictionary = fs.cells[i]
		c["tilled"] = true
		c["crop_type"] = FarmPlot.CropType.BARLEY
		c["state"] = FarmPlot.PlotState.GROWING
		c["days_growing"] = 30
	var farm: Dictionary = await _shoot(out, "res://scenes/outside.tscn", "farm", "farm")
	await _marketing(out, "farm_to_glass", "marketing_grew")
	print("[cam] ROLL +%d" % [(sm.get("camera_roll") as Array).size() - roll0])
	for s in [tank, farm]:
		if s.has("id"):
			sm.call("delete_shot", int(s["id"]))
	print("[cam] done → ", out)
	get_tree().quit()
