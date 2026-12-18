# Renders a comparison sheet of the volume-shading pass to a PNG so it can be
# eyeballed without launching the game.
# Run: Godot --headless -s res://scripts/tests/shading_preview.gd
extends SceneTree

const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/shading_preview.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var scale := 8
	var entries: Array = []
	# 1: player default FLAT (shading off)   2: same, SHADED   then 4 NPCs shaded
	entries.append({"look": CharacterAppearance.new(), "flat": true})
	entries.append({"look": CharacterAppearance.new(), "flat": false})
	for n in ["Farmer Otis", "Brad", "Leslie", "Dashiell 'Dash' Okonkwo"]:
		entries.append({"look": NpcAppearances.look_for(n), "flat": false})

	var cells: Array = []
	for e in entries:
		CharacterBuilder.volume_shading = not bool(e["flat"])
		var tex = CharacterBuilder.preview_texture(e["look"], "front")
		var im: Image = tex.get_image()
		im.resize(im.get_width() * scale, im.get_height() * scale, Image.INTERPOLATE_NEAREST)
		cells.append(im)
	CharacterBuilder.volume_shading = true

	var pad := 18
	var cw: int = cells[0].get_width()
	var chh: int = cells[0].get_height()
	var canvas := Image.create(pad + cells.size() * (cw + pad), pad * 2 + chh, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0.13, 0.13, 0.15, 1.0))
	var x := pad
	for im in cells:
		canvas.blend_rect(im, Rect2i(0, 0, im.get_width(), im.get_height()), Vector2i(x, pad))
		x += cw + pad
	var err := canvas.save_png(OUT)
	print("SAVE %s -> %s" % [OUT, "OK" if err == OK else str(err)])
	quit(0)
