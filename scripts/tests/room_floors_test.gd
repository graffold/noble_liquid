# room_floors_test.gd — headless: the QA lab, malt house and pelletizer lay their
# Blender floor tiles, the pelletizer has its hop inlay, and the QA lab shows its
# Blender equipment (placeholder boxes hidden) with a carboy that follows the wort.
# Run: godot --headless --path <project> --script scripts/tests/room_floors_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   " + msg)
	else:
		print("  FAIL " + msg)
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _open(path: String) -> Node:
	var scene: Node = (load(path) as PackedScene).instantiate()
	root.add_child(scene)
	await _frames(3)
	return scene

func _floor(scene: Node, want: String) -> TextureRect:
	var tile := scene.get_node_or_null("World/FloorTile") as TextureRect
	_check(tile != null and tile.texture != null, "%s lays a floor tile" % scene.name)
	if tile:
		_check(tile.texture.resource_path.ends_with(want + ".png"), "%s floor is %s" % [scene.name, want])
		var base := scene.get_node("World/Floor") as ColorRect
		_check(tile.get_index() == base.get_index() + 1, "%s tile sits right over the Floor rect, under the rest" % scene.name)
		_check(tile.position == base.position and tile.size * tile.scale == base.size, "%s tile covers the whole floor" % scene.name)
		_check(tile.stretch_mode == TextureRect.STRETCH_TILE, "%s tile repeats" % scene.name)
	return tile

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var malt := await _open("res://scenes/malt_house.tscn")
	_floor(malt, "malt_quarry")
	malt.queue_free()
	await _frames(2)

	var pel := await _open("res://scenes/pelletizer.tscn")
	_floor(pel, "pel_terrazzo")
	var inlay := pel.get_node_or_null("World/FloorInlay") as Sprite2D
	_check(inlay != null and inlay.texture != null and inlay.texture.resource_path.ends_with("hop_medallion.png"), "pelletizer has the hop mosaic")
	if inlay:
		_check(Rect2(100, 100, 1400, 900).encloses(Rect2(inlay.position - inlay.texture.get_size() * 0.25, inlay.texture.get_size() * 0.5)), "the hop mosaic is inside the room")
	pel.queue_free()
	await _frames(2)

	var lab := await _open("res://scenes/qa_lab.tscn")
	_floor(lab, "lab_octagon_dot")
	for n in ["YeastBank", "StirBench", "Microscope"]:
		var body := lab.get_node("World/" + n)
		var art := body.get_node_or_null("Art")
		var spr: Sprite2D = null
		if art:
			for ch in art.get_children():
				if ch is Sprite2D:
					spr = ch
		_check(spr != null and spr.texture != null, "%s shows its Blender art" % n)
		var boxes_hidden := true
		for ch in body.get_children():
			if ch is ColorRect and ch.name != "Glow" and (ch as CanvasItem).visible:
				boxes_hidden = false
		_check(boxes_hidden, "%s placeholder boxes are hidden" % n)
		var tag := body.get_node_or_null("L") as Label
		_check(tag != null and tag.visible and tag.get_theme_color("font_color").get_luminance() < 0.4, "%s name tag shows in dark ink on the white floor" % n)
	var wort := lab.get_node_or_null("World/WortReserve/Art") as Sprite2D
	_check(wort != null and wort.texture != null, "the Starter Wort carboy shows its art")
	var yp = root.get_node_or_null("YeastPropagation")
	if yp and wort:
		yp.wort_reserve_gal = 0.0
		await _frames(2)
		_check(wort.texture.resource_path.ends_with("wort_0.png"), "empty reserve: empty carboy")
		yp.wort_reserve_gal = 30.0
		await _frames(2)
		_check(wort.texture.resource_path.ends_with("wort_4.png"), "30 of 60 gal: carboy half full (%s)" % wort.texture.resource_path.get_file())
		yp.wort_reserve_gal = 500.0
		await _frames(2)
		_check(wort.texture.resource_path.ends_with("wort_8.png"), "a big reserve: carboy full")
		yp.wort_reserve_gal = 0.0
	lab.queue_free()
	await _frames(2)

	print("room_floors_test: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(1 if _fails else 0)
