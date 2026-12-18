# tools/_livery_edge_probe.gd — (user 12-13) text outline colour + Weight, vinyls hanging
# off the can's top/side (clipped), selection = the piece's own outline, clicks only on
# the piece. Windowed:  godot --path . res://tools/_livery_edge_probe.tscn -- <out_dir>
extends Node

var _fails := 0
func _ok(c: bool, m: String) -> void:
	print(("  ok   " if c else "  FAIL ") + m)
	if not c:
		_fails += 1

func _ready() -> void:
	var out := "user://"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var hop := LiveryDesign.new_shape("hop")
	hop.merge({ "u": 0.62, "v": -0.42, "size_x": 0.7, "size_y": 0.7, "color": "3faa3cff" }, true)
	var star := LiveryDesign.new_shape("star")
	star.merge({ "u": 0.98, "v": 0.55, "size_x": 0.5, "size_y": 0.5, "color": "e8c030ff" }, true)
	var t1 := LiveryDesign.new_text("OUTLINED", 30.0)
	t1.merge({ "u": 0.5, "v": 0.55, "color": "ffffffff", "text_outline": true, "text_outline_color": "c0202aff", "text_outline_width": 6.0 }, true)
	var t2 := LiveryDesign.new_text("BOLD", 30.0)
	t2.merge({ "u": 0.5, "v": 0.85, "color": "ffffffff", "bold": 1.5 }, true)
	var dsn := { "container": 0, "finish": 1, "base_color": "203040ff", "lid_color": "ccccd1ff", "elements": [hop, star, t1, t2] }
	var ed = load("res://scripts/ui/livery/livery_editor.gd").new()
	ed.setup(1, dsn)
	add_child(ed)
	for i in 20:
		await get_tree().process_frame
	var cv: LiveryCanvas = ed.canvas
	cv.selected_index = 0
	cv.queue_redraw()
	for i in 10:
		await get_tree().process_frame
	var L = cv._layout()
	_ok(float(cv.design.elements[0]["v"]) < -0.3, "the hop stays where it was put, hanging off the top (v=%.2f)" % float(cv.design.elements[0]["v"]))
	_ok(float(cv.design.elements[1]["u"]) > 0.95, "the star hangs off the side (u=%.2f)" % float(cv.design.elements[1]["u"]))
	var rings: Array = cv._shape_rings(cv.design.elements[0], L)
	_ok(rings.size() >= 1 and (rings[0] as PackedVector2Array).size() > 8, "the hop's selection is its outline (%d ring(s))" % rings.size())
	# a click in the hop's empty box corner misses it; its middle hits it
	var c := Vector2(cv._u_to_x(0.62, L), cv._v_to_y(-0.42, L) + cv._sag_at_x(cv._u_to_x(0.62, L), L))
	var ext: Vector2 = cv._element_half_extent(cv.design.elements[0], L)
	var corner := c + Vector2(ext.x * 0.92 * cv._u_to_foreshorten(0.62, L), ext.y * 0.92)
	_ok(cv._pick(c, L) == 0, "a click on the hop picks it")
	_ok(cv._pick(corner, L) != 0, "a click in its empty box corner doesn't")
	var f := LiveryFontLibrary.get_font_weighted("sans", 1.5)
	_ok(f is FontVariation and (f as FontVariation).variation_embolden > 0.5, "Weight makes a bolder font")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("livery_edge.png"))
	print("=== livery edge probe: %d fail(s)" % _fails)
	get_tree().quit()
