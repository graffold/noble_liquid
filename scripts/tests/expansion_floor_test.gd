# The floor of built-on (expansion) squares can be chosen like the original room's:
#   outside - the Build Room floor picker offers every finish, and the square keeps it
#   inside  - Lay Floor, Restyle Square and Restyle All Floor work on new squares
#   godot --headless --path . --script res://scripts/tests/expansion_floor_test.gd
# With a display, add `-- <out_dir>` to also save screenshots.
extends SceneTree

const WEST := Vector2i(2, -5)     # x 200..300, just west of the brewery
const WEST2 := Vector2i(2, -4)
const SOUTH := Vector2i(6, 4)     # just south of the brewery

var _fails := 0
var _shots := ""

func _check(ok: bool, msg: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + msg)
	if not ok:
		_fails += 1

func _init() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find(node: Node, prop: String) -> Node:
	if prop in node:
		return node
	for c in node.get_children():
		var f := _find(c, prop)
		if f != null:
			return f
	return null

## Texture path of the top-most floor polygon at a world point ("" = flat colour only).
func _tex_at(bi, p: Vector2) -> String:
	var out := ""
	for n in bi._floor_layer.get_children():
		if n.is_queued_for_deletion():
			continue
		if n is Polygon2D and Geometry2D.is_point_in_polygon(p, n.polygon):
			out = n.texture.resource_path if n.texture else ""
		elif n is ColorRect and Rect2(n.position, n.size).has_point(p):
			out = ""
	return out

func _shot(name: String, at: Vector2, zoom: float) -> void:
	if _shots == "":
		return
	var cam := Camera2D.new()
	current_scene.add_child(cam)
	cam.global_position = at
	cam.zoom = Vector2(zoom, zoom)
	cam.make_current()
	await _frames(8)
	root.get_texture().get_image().save_png(_shots.path_join(name + ".png"))
	cam.queue_free()

func _run() -> void:
	await _frames(5)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_shots = args[0]
	var sg = root.get_node("SiteGrid")
	var inv = root.get_node("CraftingInventory")
	var em = root.get_node("EconomyManager")
	root.get_node("GameManager").is_new_game = false
	em.money = 50000.0
	sg.room_squares = {}

	# -- outside: the picker
	change_scene_to_file("res://scenes/outside.tscn")
	await _frames(30)
	var ed = _find(current_scene, "_build_floor")
	_check(ed != null, "outside scene has the Build Room editor")
	var seen := []
	for i in ed._floor_btn.item_count:
		ed._floor_btn.item_selected.emit(i)
		seen.append([ed._build_floor, ed._build_style])
	_check(seen == [["concrete", ""], ["epoxy", "flake"], ["epoxy", "hex"], ["epoxy", "mosaic"]], "floor picker offers %s" % [seen])
	ed._floor_btn.select(2)
	ed._floor_btn.item_selected.emit(2)
	ed._toggle_edit()
	await _shot("outside_picker", Vector2(400, 0), 1.0)
	_check(sg.prepare_for_expansion(SOUTH, "wood", ed._build_floor, ed._build_style), "build a south square with Hex Tile")
	_check(sg.square_floor_style("brewery", SOUTH) == "hex", "the new square remembers Hex Tile")
	# A square as older saves store it: bare concrete, no style.
	sg.room_squares["brewery"]["2,-5"] = {"wall": "stone", "floor": "concrete"}
	sg.claim_square("brewery", WEST2)

	# -- inside
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(40)
	var bi = _find(current_scene, "_epoxy_color_btn")
	_check(bi != null, "brewery scene has Build Mode")
	var west: Vector2 = sg.interior_cell_rect("brewery", WEST).get_center()
	var south: Rect2 = sg.interior_cell_rect("brewery", SOUTH)
	_check("hex_tile" in _tex_at(bi, south.get_center()), "the Hex Tile square is drawn as hex tile")
	_check("hex_tile" in _tex_at(bi, south.position + Vector2(50, 5)), "...right up to the old room's edge")
	_check(sg.is_epoxy_at("brewery", south.position + Vector2(50, 5)), "...and counts as finished there")
	await _shot("inside_before", Vector2(300, 750), 0.7)

	bi._floor_style = "mosaic"
	var cash: float = em.money
	bi._do_epoxy(west)
	await _frames(2)
	_check(sg.square_floor("brewery", WEST) == "epoxy" and "mosaic" in _tex_at(bi, west), "Lay Floor puts the picked finish on a new square")
	_check(inv.get_count("epoxy_panel") == 0 and is_equal_approx(cash - em.money, bi._expansion_floor_cost()), "...for money only, no epoxy panels (like building it outside)")
	_check(sg.square_wall("brewery", WEST) == "stone", "its wall material is kept")

	bi._floor_style = "flake"
	bi._epoxy_color = Color("#8a3b2e")
	bi._do_recolor(west)
	await _frames(2)
	_check("flake" in _tex_at(bi, west), "Restyle Square changes a new square")
	_check(sg.square_floor_color_str("brewery", WEST) == bi._epoxy_color.to_html(), "...and its colour")

	bi._floor_style = "hex"
	bi._recolor_all_epoxy()
	await _frames(2)
	_check("hex_tile" in _tex_at(bi, west) and "hex_tile" in _tex_at(bi, Vector2(300, 700)), "Restyle All changes old and new floor together")
	_check(sg.square_floor("brewery", WEST2) == "concrete" and "1 new square is still bare" in bi._info.text, "Restyle All points out bare squares: %s" % bi._info.text)

	# A bare single-width row: Restyle Square lays the floor (paid) in one click.
	for c in [Vector2i(8, 4), Vector2i(9, 4), Vector2i(10, 4)]:
		_check(sg.claim_square("brewery", c), "claim row square %s" % c)
		cash = em.money
		bi._do_recolor(sg.interior_cell_rect("brewery", c).get_center())
		_check(sg.square_floor("brewery", c) == "epoxy" and sg.square_floor_style("brewery", c) == "hex" and em.money < cash, "...Restyle Square lays Hex Tile there")
	em.money = 0.0
	bi._do_recolor(sg.interior_cell_rect("brewery", WEST2).get_center())
	_check(sg.square_floor("brewery", WEST2) == "concrete", "no money, no floor")
	em.money = 50000.0

	# The cursor previews draw without errors on a new square for every tool.
	bi._toggle_edit()
	for t in ["epoxy", "recolor", "drain"]:
		bi._select_tool(t)
		for sq in [WEST, WEST2]:
			bi._update_hover(sg.interior_cell_rect("brewery", sq).get_center())
			await _frames(2)
	bi._select_tool("recolor")
	bi._update_hover(sg.interior_cell_rect("brewery", WEST2).get_center())
	await _shot("inside_after", Vector2(300, 750), 0.7)

	# -- save / load (through JSON, like a real save file)
	var data = JSON.parse_string(JSON.stringify(sg.get_save_data()))
	sg.room_squares = {}
	sg.load_save_data(data)
	_check(sg.square_floor_style("brewery", WEST) == "hex" and sg.square_floor_color_str("brewery", WEST) == bi._epoxy_color.to_html(), "finish + colour survive save and load")

	print("RESULT: %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(_fails)
