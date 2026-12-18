# _cip_fx_capture.gd - renders the CIP "being cleaned" animation on three FVs
# (static / rotary / gamma jet) + one in rinse-wait, and saves PNG frames.
# Run WITHOUT --headless:  Godot --path <proj> -s res://tools/_cip_fx_capture.gd -- <out_dir>
extends SceneTree

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else OS.get_user_data_dir()
	var world := Node2D.new()
	root.add_child(world)
	var bg := ColorRect.new()
	bg.color = Color(0.36, 0.30, 0.24)
	bg.position = Vector2(-200, -200)
	bg.size = Vector2(1400, 800)
	bg.z_index = -10
	world.add_child(bg)
	var setups := [
		["static", "caustic_running", 15.0, 1.33, 11.0],
		["rotary", "caustic_running", 5.0, 1.0, 8.0],
		["gammajet", "sani_running", 15.0, 1.33, 11.0],
		["rotary", "caustic_done", 30.0, 1.8, 13.0],
	]
	var x := 120.0
	var tanks: Array = []
	for s in setups:
		var t = load("res://scripts/brewing/fermentor_tank.gd").new()
		var vis := ColorRect.new()
		vis.name = "Visual"
		t.add_child(vis)
		var lbl := Label.new()
		lbl.name = "Label"
		t.add_child(lbl)
		t.capacity_bbl = s[2]
		t.footprint_tiles = s[3]
		t.height_ft = s[4]
		t.tank_id = tanks.size() + 1
		t.cip_sprayball = s[0]
		t.position = Vector2(x, 260)
		world.add_child(t)
		t.cip_phase = s[1]
		lbl.text = "%s / %s" % [s[0], s[1]]
		t.cip_start_gm = t._now_gm()
		t.cip_end_gm = t.cip_start_gm + 600.0
		tanks.append(t)
		x += 230.0
	# A bright tank too (it carries the same permanent CIP arm).
	var bbt = load("res://scripts/brewing/bright_tank.gd").new()
	for nm in ["Visual", "Label"]:
		var c: Control = ColorRect.new() if nm == "Visual" else Label.new()
		c.name = nm
		bbt.add_child(c)
	bbt.position = Vector2(1010, 300)
	world.add_child(bbt)
	# Real wheeled pump cart hooked to tank 2 (rotary), + the player sprite for scale.
	if "--cart" in args:
		var cs = root.get_node("CipSupplies")
		cs.active_cips.clear()
		var t2 = tanks[1]
		cs.set_cip_status(t2.tank_id, "FV 2", "caustic_running", t2.cip_start_gm, t2.cip_end_gm)
		var cart = load("res://scripts/brewing/cip_pump_cart.gd").new()
		cart.name = "CipPump"
		world.add_child(cart)
		cart.global_position = t2.global_position + Vector2(78, t2._feet_local_y)
		var frames = load("res://art/player/player_frames.tres")
		if frames:
			var spr := AnimatedSprite2D.new()
			spr.sprite_frames = frames
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			spr.scale = Vector2(3, 3)
			spr.offset = Vector2(0, -2)
			spr.animation = &"idle_s"
			world.add_child(spr)
			var tex = frames.get_frame_texture(&"idle_s", 0)
			var hpx: float = float(tex.get_height()) * 3.0 if tex else 56.0
			# feet on the cart's floor line
			spr.global_position = cart.global_position + Vector2(34, -hpx * 0.5 + 6.0)
			print("player sprite height px: %.0f" % hpx)
		# The NEW character-creator brewer (what most players use), for scale.
		var look_script = load("res://scripts/player/character_appearance.gd")
		var blf = load("res://scripts/player/brewer_look_frames.gd")
		var cb = load("res://scripts/player/character_builder.gd")
		if look_script and blf:
			var nf: SpriteFrames = blf.build(look_script.new())
			if nf and not nf.get_animation_names().is_empty():
				var an: StringName = &"idle_s" if nf.has_animation(&"idle_s") else nf.get_animation_names()[0]
				var spr2 := AnimatedSprite2D.new()
				spr2.sprite_frames = nf
				spr2.animation = an
				spr2.centered = true
				spr2.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				spr2.offset = cb.SPRITE_OFFSET
				spr2.scale = Vector2(2, 2)
				world.add_child(spr2)
				var img2: Image = nf.get_frame_texture(an, 0).get_image()
				var used: Rect2i = img2.get_used_rect()
				var fh: float = float(img2.get_height())
				# feet (bottom of opaque pixels) on the cart's floor line
				var feet_off: float = (float(used.end.y) - fh * 0.5 + cb.SPRITE_OFFSET.y) * 2.0
				spr2.global_position = cart.global_position + Vector2(64, -feet_off + 6.0)
				print("NEW brewer opaque height px: %.0f (rect %s, frame %d)" % [used.size.y * 2.0, str(used), int(fh)])
		# The newest AI-turnaround characters (CharacterSheets), e.g. Brad â€” real proportions.
		var csh = load("res://scripts/data/character_sheets.gd")
		if csh and csh.has("brad"):
			var spr3 := AnimatedSprite2D.new()
			spr3.sprite_frames = csh.frames_for("brad")
			spr3.centered = true
			spr3.offset = csh.sprite_offset()
			spr3.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			spr3.animation = &"idle_down"
			world.add_child(spr3)
			spr3.global_position = cart.global_position + Vector2(100, 6.0)
			print("Brad sheet height px: %d" % int(csh.TARGET_H))
	var cam := Camera2D.new()
	cam.position = Vector2(520, 240)
	cam.zoom = Vector2(1.2, 1.2)
	world.add_child(cam)
	cam.make_current()
	for i in range(3):
		await create_timer(1.5).timeout
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.save_png(out_dir.path_join("cip_fx_%d.png" % i))
		print("saved frame %d" % i)
	quit(0)
