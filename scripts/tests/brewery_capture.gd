# Loads the actual brewery (main.tscn), waits, reports the test NPCs' state, and
# captures the screen so we can see whether they render. Run WITHOUT --headless.
#   Godot --path <proj> -s res://scripts/tests/brewery_capture.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/brewery.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await create_timer(2.0).timeout
	var scn := current_scene
	if scn == null:
		print("no current_scene"); quit(1); return
	for who in ["TestBrad", "TestOtis", "TestGus", "TestLeslie"]:
		var n = scn.find_child(who, true, false)
		if n == null:
			print("%s: NOT FOUND" % who); continue
		var vis = n.get_node_or_null("Visual")
		var sf_ok := vis != null and vis.sprite_frames != null
		var fcount := 0
		if sf_ok and vis.sprite_frames.has_animation("idle_down"):
			fcount = vis.sprite_frames.get_frame_count("idle_down")
		print("%s: pos=%s vis_node=%s frames=%s idle_down_frames=%d modulate_a=%.2f visible=%s" % [
			who, str(n.global_position), vis != null, sf_ok, fcount,
			(vis.modulate.a if vis else -1.0), (vis.visible if vis else false)])
	var img := root.get_texture().get_image()
	print("SAVE -> %s" % ["OK" if img != null and img.save_png(OUT) == OK else "ERR"])
	quit(0)
