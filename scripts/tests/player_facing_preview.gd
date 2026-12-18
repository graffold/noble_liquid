# Renders the player GLB at 4 facings (down/right/up/left) from a game-style 3/4
# top-down camera, to prove the live "turn to face movement" look.
# Run WITHOUT --headless.  Godot --path <proj> -s res://scripts/tests/player_facing_preview.gd
extends SceneTree

const GLB := "C:/Users/lsosb/Desktop/viben liquid bliss/art work/3d NPC and charcture/player character/player-character GLB.glb"
const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/player_facing.png"
const YAW := {"down": 0.0, "right": -90.0, "up": 180.0, "left": 90.0}

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	if doc.append_from_file(GLB, st) != OK: push_error("load fail"); quit(1); return

	var vp := SubViewport.new()
	vp.size = Vector2i(240, 320)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0); light.light_energy = 1.3
	vp.add_child(light)
	var we := WorldEnvironment.new(); var e := Environment.new()
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(0,0,0,0)
	e.ambient_light_color = Color(0.55,0.57,0.62); e.ambient_light_energy = 0.55
	we.environment = e; vp.add_child(we)

	var pivot := Node3D.new(); vp.add_child(pivot)
	var model := doc.generate_scene(st); pivot.add_child(model)
	var aabb := _aabb(model)
	var center := aabb.position + aabb.size * 0.5

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = aabb.size.y * 1.15
	vp.add_child(cam)
	# game-style: camera above and in front, looking down ~35°
	var cdir := Vector3(0.0, 0.62, 1.0).normalized()
	cam.look_at_from_position(center + cdir * aabb.size.y * 3.0, center, Vector3.UP)
	cam.current = true

	var frames: Array = []
	for key in ["down", "right", "up", "left"]:
		pivot.rotation_degrees = Vector3(0, YAW[key], 0)
		# keep pivot centered on the model center regardless of rotation
		pivot.position = center - (Basis(Vector3.UP, deg_to_rad(YAW[key])) * (center - Vector3.ZERO))
		for _f in 4: await process_frame
		frames.append(vp.get_texture().get_image())

	var pad := 12
	var cw: int = frames[0].get_width(); var ch: int = frames[0].get_height()
	var strip := Image.create(pad + frames.size()*(cw+pad), pad*2+ch, false, Image.FORMAT_RGBA8)
	for y in strip.get_height():
		for x in strip.get_width():
			var v := 0.15 if ((x/16+y/16)%2==0) else 0.2
			strip.set_pixel(x,y,Color(v,v,v,1))
	var xx := pad
	for f in frames:
		strip.blend_rect(f, Rect2i(0,0,cw,ch), Vector2i(xx, pad)); xx += cw+pad
	print("SAVE -> %s" % ["OK" if strip.save_png(OUT)==OK else "ERR"])
	quit(0)

func _aabb(n: Node) -> AABB:
	var out := AABB(); var first := true
	var stack := [n]
	while not stack.is_empty():
		var m = stack.pop_back()
		if m is MeshInstance3D:
			var mi: MeshInstance3D = m
			var a: AABB = mi.global_transform * mi.get_aabb()
			if first: out = a; first = false
			else: out = out.merge(a)
		for c in m.get_children(): stack.append(c)
	return out
