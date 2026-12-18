# Validates the production CharacterSheets loader: front/side/back frames for each
# authored character, on a checker so transparency + badge-removal are visible.
#   Godot --headless -s res://scripts/tests/character_sheets_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/character_sheets.png"
const SLUGS := ["brad", "farmer_otis", "gus_keller_marlow"]

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var rows: Array = []
	for slug in SLUGS:
		if not CharacterSheets.has(slug):
			push_error("no sheet: %s" % slug); continue
		var sf := CharacterSheets.frames_for(slug)
		if sf == null:
			push_error("frames_for null: %s" % slug); continue
		var imgs: Array = []
		for anim in ["idle_down", "idle_side", "idle_up"]:
			imgs.append((sf.get_frame_texture(anim, 0) as Texture2D).get_image())
		rows.append(imgs)
		print("%s: %dx%d frames, %d anims" % [slug,
			imgs[0].get_width(), imgs[0].get_height(), sf.get_animation_names().size()])

	if rows.is_empty():
		quit(1); return
	var pad := 16
	var cw: int = rows[0][0].get_width()
	var ch: int = rows[0][0].get_height()
	var cols := 3
	var canvas := Image.create(pad + cols * (cw + pad), pad + rows.size() * (ch + pad), false, Image.FORMAT_RGBA8)
	for y in canvas.get_height():
		for x in canvas.get_width():
			var v := 0.16 if ((x / 16 + y / 16) % 2 == 0) else 0.22
			canvas.set_pixel(x, y, Color(v, v, v, 1))
	var yy := pad
	for imgs in rows:
		var xx := pad
		for im in imgs:
			canvas.blend_rect(im, Rect2i(0, 0, im.get_width(), im.get_height()), Vector2i(xx, yy))
			xx += cw + pad
		yy += ch + pad
	print("SAVE -> %s" % ["OK" if canvas.save_png(OUT) == OK else "ERR"])
	quit(0)
