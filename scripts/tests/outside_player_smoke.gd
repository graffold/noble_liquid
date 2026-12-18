# Verify the outside scene's player renders the brewer art (not the blue rect).
# Run: Godot --headless -s res://scripts/tests/outside_player_smoke.gd
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var fail := 0
	var ps: PackedScene = load("res://scenes/outside.tscn")
	if ps == null:
		push_error("outside.tscn failed to load"); quit(1); return
	var inst = ps.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame

	var player = inst.find_child("Player", true, false)
	if player == null:
		push_error("no Player in outside"); fail += 1
	else:
		var brewer = player.get_node_or_null("BrewerSprite")
		var vis = player.get_node_or_null("Visual")
		var has_art: bool = brewer != null and brewer is AnimatedSprite2D and brewer.sprite_frames != null
		var rect_hidden: bool = vis == null or not vis.visible
		if not has_art:
			push_error("outside player has NO BrewerSprite art"); fail += 1
		if not rect_hidden:
			push_error("blue Visual rect still visible over the art"); fail += 1
		var n_anims: int = brewer.sprite_frames.get_animation_names().size() if has_art else 0
		print("outside player -> BrewerSprite=%s anims=%d  blue_rect_hidden=%s" % [
			brewer != null, n_anims, rect_hidden])

	print("OUTSIDE PLAYER SMOKE: %s (%d failures)" % ["PASS" if fail == 0 else "FAIL", fail])
	quit(fail)
