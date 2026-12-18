# Prototype: cut a single front sprite into limb pieces (torso / 2 legs / 2 arms),
# pin them at hips + shoulders, and render a walk cycle to a filmstrip PNG.
# Proves whether "moving legs and arms" from ONE image looks acceptable.
# Run WITHOUT --headless (needs the GPU to capture the 2D SubViewport).
#   Godot --path <proj> -s res://scripts/tests/puppet_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/puppet_walk.png"
const PHASES := 8
const PAD := 40
const LEG_DEG := 17.0
const ARM_DEG := 13.0

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var views := CharacterSheets.views("brad")
	if views.is_empty():
		push_error("no views"); quit(1); return
	var front: Image = views[0]
	var fw := front.get_width()
	var fh := front.get_height()
	var hip_y := int(fh * 0.56)
	var sh_y := int(fh * 0.30)
	var arm_bot := int(fh * 0.60)
	var arm_lx := int(fw * 0.24)
	var arm_rx := int(fw * 0.76)

	# five limb canvases (same size as front, pixels placed in situ)
	var body := _blank(fw, fh)
	var legL := _blank(fw, fh); var legR := _blank(fw, fh)
	var armL := _blank(fw, fh); var armR := _blank(fw, fh)
	for y in fh:
		for x in fw:
			var c := front.get_pixel(x, y)
			if c.a <= 0.0: continue
			if y >= hip_y:
				(legL if x < fw / 2 else legR).set_pixel(x, y, c)
			elif y >= sh_y and y < arm_bot and (x < arm_lx or x >= arm_rx):
				(armL if x < arm_lx else armR).set_pixel(x, y, c)
			else:
				body.set_pixel(x, y, c)

	var piv_legL := Vector2(fw * 0.40, hip_y)
	var piv_legR := Vector2(fw * 0.60, hip_y)
	var piv_armL := Vector2(fw * 0.17, sh_y + 4)
	var piv_armR := Vector2(fw * 0.83, sh_y + 4)

	# rig in a 2D SubViewport
	var vp := SubViewport.new()
	vp.size = Vector2i(fw + PAD * 2, fh + PAD * 2)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var puppet := Node2D.new()
	puppet.position = Vector2(PAD, PAD)
	vp.add_child(puppet)
	var jlegL := _joint(puppet, legL, piv_legL)
	var jlegR := _joint(puppet, legR, piv_legR)
	var jarmL := _joint(puppet, armL, piv_armL)
	var jarmR := _joint(puppet, armR, piv_armR)
	var body_spr := Sprite2D.new()
	body_spr.texture = ImageTexture.create_from_image(body)
	body_spr.centered = false
	body_spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	puppet.add_child(body_spr)   # on top, hides hip/shoulder seams

	var frames: Array = []
	for i in PHASES:
		var t := float(i) / float(PHASES)
		var s := sin(t * TAU)
		jlegL.rotation = deg_to_rad(s * LEG_DEG)
		jlegR.rotation = deg_to_rad(-s * LEG_DEG)
		jarmL.rotation = deg_to_rad(-s * ARM_DEG)
		jarmR.rotation = deg_to_rad(s * ARM_DEG)
		var bob := -absf(sin(t * TAU)) * 3.0
		puppet.position = Vector2(PAD, PAD + bob)
		for _f in 3:
			await process_frame
		frames.append(vp.get_texture().get_image())

	# filmstrip
	var cw: int = frames[0].get_width()
	var ch: int = frames[0].get_height()
	var strip := Image.create(frames.size() * cw, ch, false, Image.FORMAT_RGBA8)
	for y in strip.get_height():
		for x in strip.get_width():
			var v := 0.16 if ((x / 16 + y / 16) % 2 == 0) else 0.22
			strip.set_pixel(x, y, Color(v, v, v, 1))
	for i in frames.size():
		strip.blend_rect(frames[i], Rect2i(0, 0, cw, ch), Vector2i(i * cw, 0))
	print("SAVE -> %s (%d frames %dx%d)" % ["OK" if strip.save_png(OUT) == OK else "ERR", frames.size(), cw, ch])
	quit(0)


func _blank(w: int, h: int) -> Image:
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	im.fill(Color(0, 0, 0, 0))
	return im


func _joint(parent: Node2D, part: Image, pivot: Vector2) -> Node2D:
	var j := Node2D.new()
	j.position = pivot
	var spr := Sprite2D.new()
	spr.texture = ImageTexture.create_from_image(part)
	spr.centered = false
	spr.position = -pivot
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	j.add_child(spr)
	parent.add_child(j)
	return j
