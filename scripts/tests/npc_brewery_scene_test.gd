# npc_brewery_scene_test.gd — builds all 19 NPC breweries from the catalog and
# checks each one: tanks placed + fit their rooms, brewer spawned, bar + exit
# inside the building, the bar opens the brewery's business page.
# Run: godot --headless --path <project> --script scripts/tests/npc_brewery_scene_test.gd
# Without --headless it also saves an overview PNG per brewery to
#   user://npc_brewery_shots/<id>.png
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	var fh = root.get_node("FestHosts")
	var shots := DisplayServer.get_name() != "headless"
	if shots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://npc_brewery_shots"))
	var ps: PackedScene = load("res://scenes/npc_brewery.tscn")
	_check(ps != null, "scene loads")
	for e in NpcBreweryCatalog.all():
		fh.visiting = str(e["name"])
		var sc = ps.instantiate()
		root.add_child(sc)
		await _frames(5)
		var b: Rect2 = sc.bounds()
		var t: Rect2 = sc.rooms["taproom"]
		var fvs := 0
		var bbts := 0
		var bh := 0
		for p in sc.placed:
			if p.kind == "fermentor": fvs += 1
			elif str(p.key).begins_with("bbt"): bbts += 1
			elif str(p.key).begins_with("bh_"): bh += 1
		var want_fv := 0
		for fv in e["fv"]:
			want_fv += int(fv[2])
		for fv in (e.get("annex", {}) as Dictionary).get("fv", []):
			want_fv += int(fv[2])
		var want_lines := 0
		for k in e.get("pack", []):
			if str(k) != "bottle750":
				want_lines += 1
		var pl: Node2D = sc._player()
		var ok: bool = sc.overflow == 0 and sc.tight_rows == 0 and sc.lines.size() == want_lines and fvs == want_fv and bbts == int(e["bbt"][1]) and bh >= 2 \
			and sc.brewer_npc != null and t.has_point(sc.bar_spot) and pl != null \
			and sc.garden != null and pl.global_position.distance_to(sc.player_spawn()) < 40.0 \
			and Rect2(sc.door_pos.x - 56.0, sc.door_pos.y, 112.0, BreweryGarden.DEPTH).has_point(pl.global_position)   # you arrive at the garden gate, on the path
		_check(ok, "%-34s %3d BBL  bh %d · FV %d/%d · BBT %d · lines %d/%d · overflow %d · tight %d · brewer %s" % [
			e["name"], int(e["bh"]), bh, fvs, want_fv, bbts, sc.lines.size(), want_lines, sc.overflow, sc.tight_rows, "yes" if sc.brewer_npc else "NO"])
		if shots:
			var cam := Camera2D.new()
			sc.add_child(cam)
			cam.position = b.get_center() + Vector2(0, -90)
			var vp := root.get_visible_rect().size
			var z := minf(vp.x / (b.size.x + 260.0), vp.y / (b.size.y + 460.0))
			cam.zoom = Vector2(z, z)
			cam.limit_left = -100000; cam.limit_top = -100000; cam.limit_right = 100000; cam.limit_bottom = 100000
			cam.make_current()
			await _frames(4)
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			img.save_png("user://npc_brewery_shots/%s.png" % e["id"])
		if str(e["id"]) == "neon_bee":
			var scr = sc.open_business()
			await _frames(2)
			_check(scr != null and scr._view == scr.View.BREWERY and scr._header.text == "NEON BEE BREWING", "bar opens Neon Bee's business page")
			if scr: scr.queue_free()
		sc.queue_free()
		await _frames(2)
	print("\nRESULT: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
