# tools/_bar_fresh_shot.gd — (1) dirty glasses block seats: a glass on the bar in front of
# stool 1 and one on Table 1 → the spawner must skip both; (2) pints waiting on the 3D bar
# top at ages 0 / 120 / 220 / 320 s (fresh → flat) with their freshness pips. Read-only.
#   godot --path . res://tools/_bar_fresh_shot.tscn -- <out.png>
extends Node

var _fails := 0
func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _ready() -> void:
	var out := "user://bar_fresh.png"
	if OS.get_cmdline_user_args().size() > 0:
		out = OS.get_cmdline_user_args()[0]
	await get_tree().process_frame
	var ss = get_node("/root/SaveSystem")
	ss.active_slot = 4
	ss.load_game()
	get_node("/root/GameManager").is_new_game = false
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(90):
		await tree.process_frame
	var main := tree.current_scene
	main._apply_mode_lighting(true)
	main._open_taproom_systems()
	await tree.process_frame
	var sp = main.find_child("*Spawner*", true, false)
	if sp:
		sp.set_process(false)          # no random walk-ins during the test
	var fi = get_node("/root/FloorInventory")
	fi.loose_glasses.clear()

	# ── (1) dirty seats ──
	var look := {"glass_var": "shaker_pint", "real_key": "shaker_pint", "liquid_oz": 14.0, "foam_oz": 1.8,
		"capacity_oz": 16.0, "beer_color": Color(0.93, 0.62, 0.16), "glass_h": 300.0, "base_hw": 52.0, "top_hw": 66.0}
	var first_stool: Vector2 = sp._bar_seats[0]["pos"]
	fi.leave_glass({"glass_id": "shaker_pint", "look": look}, Vector2(first_stool.x + 7.0, 207.0), 0.0)
	var t1: Array = sp._tables[0]
	var c := Vector2.ZERO
	for s in t1:
		c += s["pos"]
	c /= float(t1.size())
	fi.leave_glass({"glass_id": "shaker_pint", "look": look}, c + Vector2(-14.0, -24.0), 0.4)
	var got: Vector2 = sp._claim_bar_seat()
	_ok(got != first_stool and got != Vector2.ZERO, "stool with a dirty glass is skipped (got %s, dirty %s)" % [got, first_stool])
	sp._release_seat(got)
	_ok(sp._table_dirty(t1), "Table 1 reads dirty")
	var party: Array = sp._claim_table(4)
	var on_t1 := false
	for p in party:
		for s in t1:
			if (s["pos"] as Vector2).distance_to(p) < 1.0:
				on_t1 = true
	_ok(not party.is_empty() and not on_t1, "a party is seated at a CLEAN table, not Table 1")
	for p in party:
		sp._release_seat(p)
	fi.loose_glasses.clear()
	_ok(not sp._table_dirty(t1) and not sp._bar_seat_dirty(first_stool), "bussed → seats open again")

	# ── (1b) grace: a fresh glass only blocks; an over-grace glass costs reputation ──
	var rep = get_node("/root/TaproomReputation")
	rep.reset_day()
	for s in sp._bar_seats:
		s["taken"] = true
	for t in sp._tables:
		for s in t:
			s["taken"] = true
	sp._bar_seats[0]["taken"] = false          # the only free spot… has a glass on it
	fi.leave_glass({"glass_id": "shaker_pint", "look": look}, Vector2(first_stool.x + 7.0, 207.0), 0.0)
	_ok(sp._claim_bar_seat() == Vector2.ZERO, "only free stool is dirty → guest can't sit")
	_ok(rep._messy_turnaways == 0, "inside grace → no reputation hit (%d)" % rep._messy_turnaways)
	fi.age_loose_glasses(fi.GLASS_GRACE_SEC + 5.0)
	_ok(sp._claim_bar_seat() == Vector2.ZERO and rep._messy_turnaways == 1, "past grace → logged as a messy turn-away (%d)" % rep._messy_turnaways)
	rep.record_serve({"sat": 70.0, "served": "pale_ale", "wanted": "pale_ale", "pour": "perfect", "glass": 1.0})
	var fb: Array = rep.generate_day_feedback()
	var texts: Array = fb.map(func(e): return str(e.get("text", "")))
	print("    feedback: ", texts)
	_ok(texts.any(func(t): return "Messy taproom — no clean tables to sit in" in t), "day report has the 'Messy taproom — no clean tables to sit in' review")
	fi.loose_glasses.clear()
	for s in sp._bar_seats:
		s["taken"] = false
	for t in sp._tables:
		for s in t:
			s["taken"] = false

	# ── (2) fresh → flat pints on the bar top ──
	var om = get_node("/root/OrderManager")
	var now := Time.get_ticks_msec() / 1000.0
	for age in [0.0, 120.0, 220.0, 320.0]:
		om.stage_pint({"beer_name": "Haze Daze", "style": "new_england_ipa", "glass_id": "shaker_pint",
			"srm": 5.0, "label_color": "#3c9a3c", "look": look.duplicate()})
		om._staged_pints[om._staged_pints.size() - 1]["poured_at"] = now - age
	for cam0 in main.find_children("*", "Camera2D", true, false):
		(cam0 as Camera2D).enabled = false
	var cam := Camera2D.new()
	cam.global_position = Vector2(ServingStation.x0() + 60.0, 200)
	cam.zoom = Vector2(8.0, 8.0)
	main.add_child(cam)
	cam.make_current()
	for i in range(30):
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	tree.quit()
