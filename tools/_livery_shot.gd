# tools/_livery_shot.gd — renders a grid of LiveryCanvas previews (cans in
# several finishes, bottles in every glass) with sample vinyls + text, and saves
# a screenshot. Run WINDOWED (needs a real renderer):
#   godot --path . --script tools/_livery_shot.gd -- <out.png>
extends SceneTree

func _initialize() -> void:
	var out := "user://livery_shot.png"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] != "caps" and args[0] != "glass":
		out = args[0]
	root.size = Vector2i(1500, 760)
	var bg := ColorRect.new()
	bg.color = Color(0.13, 0.12, 0.14)
	bg.size = Vector2(1500, 760)
	root.add_child(bg)
	var specs := [
		[LiveryDesign.ContainerType.CAN_12, LiveryDesign.Finish.MATTE, 0, Color(0.85, 0.12, 0.10)],
		[LiveryDesign.ContainerType.CAN_12, LiveryDesign.Finish.GLOSS, 0, Color(0.10, 0.35, 0.80)],
		[LiveryDesign.ContainerType.CAN_16, LiveryDesign.Finish.CHROME, 0, Color(0.83, 0.66, 0.20)],
		[LiveryDesign.ContainerType.CAN_12, LiveryDesign.Finish.HOLOGRAPHIC, 0, Color(1, 1, 1)],
		[LiveryDesign.ContainerType.CAN_16, LiveryDesign.Finish.BRUSHED, 0, Color(0.95, 0.95, 0.97)],
		[LiveryDesign.ContainerType.BOTTLE, 0, LiveryDesign.GlassColor.BROWN, Color(0.93, 0.88, 0.74)],
		[LiveryDesign.ContainerType.BOTTLE, 0, LiveryDesign.GlassColor.GREEN, Color(0.95, 0.95, 0.95)],
		[LiveryDesign.ContainerType.BOTTLE, 0, LiveryDesign.GlassColor.BLUE, Color(0.95, 0.75, 0.20)],
		[LiveryDesign.ContainerType.BOTTLE_22, 0, LiveryDesign.GlassColor.MATTE_BLACK, Color(0.80, 0.18, 0.12)],
	]
	if "caps" in args:
		specs = [specs[0], specs[1], specs[2], specs[5], specs[6], specs[7]]
	if "glass" in args:   # every bottle glass, 12oz
		specs = []
		var labels := [Color(0.93, 0.88, 0.74), Color(0.95, 0.95, 0.95), Color(0.95, 0.75, 0.20), Color(0.80, 0.18, 0.12), Color(0.15, 0.30, 0.60)]
		for gi in range(LiveryDesign.GLASS_NAMES.size()):
			specs.append([LiveryDesign.ContainerType.BOTTLE, 0, gi, labels[gi]])
		specs.append([LiveryDesign.ContainerType.BOTTLE, 0, LiveryDesign.GlassColor.CLEAR, Color(0.95, 0.95, 0.95), 35.0])
		specs.append([LiveryDesign.ContainerType.BOTTLE_22, 0, LiveryDesign.GlassColor.CLEAR, Color(0.95, 0.95, 0.95), 14.0])
	var w := 1340.0 / specs.size()
	for i in range(specs.size()):
		var s: Array = specs[i]
		var d := LiveryDesign.new()
		d.container = s[0]
		d.finish = s[1]
		d.glass = s[2]
		d.base_color = s[3]
		if s.size() > 4:
			d.beer_srm = s[4]
		var metal_cols := [Color(0.85, 0.85, 0.87), Color(0.10, 0.10, 0.11), Color(0.90, 0.72, 0.25), Color(0.80, 0.12, 0.12), Color(0.15, 0.30, 0.75), Color(0.85, 0.70, 0.25), Color(0.12, 0.12, 0.12), Color(0.80, 0.15, 0.12), Color(0.85, 0.85, 0.87)]
		d.lid_color = metal_cols[i % metal_cols.size()]
		d.crown_color = metal_cols[i % metal_cols.size()]
		var hop := LiveryDesign.new_shape("hop")
		hop["u"] = 0.5
		hop["v"] = 0.32
		hop["size_x"] = 0.34
		hop["size_y"] = 0.34
		hop["color"] = "2f7d32ff" if i != 8 else "ffffffff"
		d.elements.append(hop)
		var txt := LiveryDesign.new_text("HOPPY MOON", 22.0)
		txt["v"] = 0.72
		txt["color"] = "ffffffff" if i < 5 else "1a1a1aff"
		if i == 8:
			txt["color"] = "ffffffff"
		d.elements.append(txt)
		var stripe := LiveryDesign.new_shape("square")
		stripe["v"] = 0.9
		stripe["size_x"] = 1.6
		stripe["size_y"] = 0.06
		stripe["size_locked"] = false
		stripe["color"] = "ffffffff" if i < 5 else "8a1c1cff"
		d.elements.append(stripe)
		var cv := LiveryCanvas.new()
		cv.position = Vector2(w * i, 10)
		cv.size = Vector2(w, 740)
		root.add_child(cv)
		cv.set_design(d)
		if i == 2 or i == 6:
			cv.selected_index = 2
	for _f in range(20):
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()
