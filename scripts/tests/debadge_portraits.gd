# Removes the top-right "Made with AI" badge from the dialogue portraits by
# copying the background strip just below the badge up over it (keeps texture).
#   Godot --headless -s res://scripts/tests/debadge_portraits.gd
extends SceneTree

const DIR := "res://art/portraits/"
const SLUGS := ["taproom_ron", "farmer_otis", "brad", "hipster_warwick",
	"hipster_thuban", "leslie", "taproom_liz", "gus_keller_marlow", "wren"]

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	for slug in SLUGS:
		var path: String = DIR + slug + ".png"
		var img := Image.new()
		if img.load(path) != OK:
			print("%s: LOAD FAIL" % slug); continue
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var w := img.get_width()
		var h := img.get_height()
		var bx0 := int(w * 0.66)      # badge is in the top-right ~34% width
		var by1 := int(h * 0.075)     # ...top ~7.5% height
		# translate the strip just below the badge upward over it
		for y in by1:
			var sy := y + by1
			if sy >= h: sy = h - 1
			for x in range(bx0, w):
				img.set_pixel(x, y, img.get_pixel(x, sy))
		# a light second pass to soften the seam row
		for x in range(bx0, w):
			var a := img.get_pixel(x, by1 - 1)
			var b := img.get_pixel(x, by1 + 1)
			img.set_pixel(x, by1, a.lerp(b, 0.5))
		if img.save_png(path) == OK:
			print("%s: debadged %dx%d" % [slug, w, h])
		else:
			print("%s: SAVE FAIL" % slug)
	quit(0)
