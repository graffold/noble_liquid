# tools/_glow_breath_probe.gd — the NEXT-step tank glow over one breath: screenshots of FV 1
# at 0.3 s (fading in), mid-breath (brightest) and a full breath (dimmest), stitched side by side.
# Windowed:  godot --path . res://tools/_glow_breath_probe.tscn -- <out.png>
extends Node

func _ready() -> void:
	var out := "user://glow_breath.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	await get_tree().process_frame
	var tree := get_tree()
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy
	tree.change_scene_to_file("res://scenes/main.tscn")
	for i in range(120):
		await tree.process_frame
	for c in tree.current_scene.get_children():
		if c is CanvasLayer and c.get_script() and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
			get_node("/root/MenuStack").pop()
	var fv: Node2D = tree.current_scene.find_child("FV1", true, false)
	for i in 20:
		await tree.process_frame
	NextStepGlow.set_on(fv, true)
	var g: NextStepGlow = fv.get_node("NextStepGlow")
	var shots: Array = []
	for at in [0.3, NextStepGlow.BREATH_SECS * 0.5 + 1.5, NextStepGlow.BREATH_SECS + 1.5]:
		g._t = at
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		g._t = at
		g.queue_redraw()
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var sp: Vector2 = get_viewport().get_canvas_transform() * fv.global_position
		var o := Vector2i(clampi(int(sp.x) - 150, 0, img.get_width() - 300), clampi(int(sp.y) - 230, 0, img.get_height() - 380))
		shots.append(img.get_region(Rect2i(o, Vector2i(300, 380))))
		print("t=%.1f s" % at)
	var sheet := Image.create(300 * 3 + 20, 380, false, Image.FORMAT_RGBA8)
	for i in 3:
		var s: Image = shots[i]
		s.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(s, Rect2i(Vector2i.ZERO, s.get_size()), Vector2i(i * 310, 0))
	sheet.save_png(out)
	print("saved ", out)
	tree.quit()
