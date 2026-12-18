# _cip_pump_sizes.gd - side-by-side of the CIP pump cart at two sizes, with Brad
# (new AI-sheet character) and the old chibi brewer for scale.
# Run WITHOUT --headless:  Godot --path <proj> -s res://tools/_cip_pump_sizes.gd -- <out_png>
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://pump_sizes.png"
	var world := Node2D.new()
	root.add_child(world)
	var bg := ColorRect.new()
	bg.color = Color(0.36, 0.30, 0.24)
	bg.position = Vector2(-400, -400)
	bg.size = Vector2(1600, 1200)
	bg.z_index = -10
	world.add_child(bg)
	root.get_node("CipSupplies").active_cips.clear()

	var cart_script = load("res://scripts/brewing/cip_pump_cart.gd")
	var csh = load("res://scripts/data/character_sheets.gd")
	var old_frames = load("res://art/player/player_frames.tres")
	var K_NOW: float = 1.15
	var sizes := [[0.82, "Before: belly height (0.82)"], [1.15, "Now: bigger (1.15)"]]
	var x := 0.0
	for s in sizes:
		var cart = cart_script.new()
		world.add_child(cart)
		cart.position = Vector2(x, 0)
		cart.scale = Vector2.ONE * (float(s[0]) / K_NOW)
		# Brad (new character) beside it
		if csh and csh.has("brad"):
			var b := AnimatedSprite2D.new()
			b.sprite_frames = csh.frames_for("brad")
			b.centered = true
			b.offset = csh.sprite_offset()
			b.animation = &"idle_down"
			world.add_child(b)
			b.position = Vector2(x + 42, 0)
		# old chibi brewer
		if old_frames:
			var o := AnimatedSprite2D.new()
			o.sprite_frames = old_frames
			o.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			o.scale = Vector2(3, 3)
			o.offset = Vector2(0, -2)
			o.animation = &"idle_s"
			world.add_child(o)
			var tex = old_frames.get_frame_texture(&"idle_s", 0)
			var h: float = float(tex.get_height()) * 3.0 if tex else 66.0
			o.position = Vector2(x + 84, -h * 0.5 + 6.0)
		var lbl := Label.new()
		lbl.text = String(s[1])
		lbl.add_theme_font_size_override("font_size", 8)
		lbl.position = Vector2(x - 24, 14)
		world.add_child(lbl)
		x += 170.0
	var cam := Camera2D.new()
	cam.position = Vector2(125, -18)
	cam.zoom = Vector2(3.2, 3.2)
	world.add_child(cam)
	cam.make_current()
	await create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit(0)
