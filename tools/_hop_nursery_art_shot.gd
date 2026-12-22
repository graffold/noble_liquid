# tools/_hop_nursery_art_shot.gd — screenshots of the hop nursery art: the
# greenhouse from outside (empty, then again once beds and slots are growing:
# the glass shows them), then the inside with greenhouse beds and breeding
# slots at a spread of growth stages. Never saves.
#
#   xvfb-run godot --path . res://tools/_hop_nursery_art_shot.tscn -- <out_dir> [day_offset]
#
# day_offset (default 0) jumps the clock forward after planting, so a second run
# shows the same beds further along.
extends Node

const FRUITS := ["banana", "orange", "pineapple", "blueberry", "sugarcane", "fig"]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://"
	var offset: int = int(args[1]) if args.size() > 1 else 0
	await get_tree().process_frame
	var tree := get_tree()
	var pm = get_node("/root/PlayerMover")
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(11.0 * 60.0)        # late morning light, not midnight
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy

	# ── outside: stand south of the greenhouse door ──
	pm.go_to("res://scenes/outside.tscn", Vector2(2500, 1230), true)
	for i in 60:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("outside_empty.png"))
	print("saved outside_empty")

	# ── plant the greenhouse beds at staggered days ──
	var today: int = int(tm.total_day_count()) if tm else 0
	var gs = get_node("/root/GreenhouseState")
	for i in FRUITS.size():
		var k: String = FRUITS[i]
		var grow: int = FruitDB.gh_grow(k)
		# bed i is i/(n-1) of the way to ripe (the last one is ripe)
		var done := int(round(float(grow) * float(i) / float(FRUITS.size() - 1)))
		gs.beds[i] = {"fruit": k, "planted": today - done - offset, "last": -1, "waiting": 0.0}
	gs.changed.emit()

	# ── breeding slots: cross landraces at staggered days ──
	var ns = get_node("/root/NurseryState")
	var moms: Array = ns.available_mothers()
	var dads: Array = ns.available_fathers()
	if not moms.is_empty() and not dads.is_empty():
		for i in ns.slot_count():
			var s: int = ns.cross(moms[i % moms.size()].id, dads[i % dads.size()].id)
			if s >= 0:
				ns.slots[s].day_planted = today - i - offset
		ns.changed.emit()
	print("slots ", ns.occupied_count(), " mature_days ", ns.mature_days())

	# ── outside again: the glass shows what's growing now ──
	pm.go_to("res://scenes/outside.tscn", Vector2(2500, 1230), true)
	for i in 60:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("outside.png"))
	print("saved outside")

	pm.go_to("res://scenes/hop_nursery.tscn", Vector2(390, 420), true)
	for i in 60:
		await tree.process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("inside.png"))
	print("saved inside")
	# walk up between two west beds: the lower bed's plants should hide your legs
	var pl = tree.current_scene.find_child("Player", true, false)
	if pl:
		pl.global_position = Vector2(150, 200)
		for i in 10:
			await tree.process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out_dir.path_join("inside_behind.png"))
		print("saved inside_behind")
	tree.quit()
