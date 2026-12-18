extends SceneTree
## Re-tones the rendered stainless sprites (5 BBL FV, brewhouse, DE filter) to a
## neutral cool SILVER so they read like the polygon BBTs on the teal floor.
## The Blender renders baked in a brown/olive environment reflection, which reads
## green-khaki on the teal epoxy. Saturated details (blue valves, red/green panel
## lights, screen) are kept; only low-saturation "steel" pixels are re-toned.
##
## Originals are read from assets/brewhouse/originals/ (a .gdignore folder) so the
## tool is re-runnable with new tuning without compounding.
##   Godot --headless --path . --script res://tools/silver_tank_art.gd            (apply)
##   Godot --headless --path . --script res://tools/silver_tank_art.gd -- stats   (report only)

const FILES := ["fv_5bbl.png", "brewhouse_5bbl.png", "de_filter_5bbl.png"]
const SRC_DIR := "res://assets/brewhouse/originals/"
const DST_DIR := "res://assets/brewhouse/"

## Target steel tint (BBT body is Color(0.58, 0.61, 0.65): a touch cool).
const TINT := Vector3(0.95, 0.985, 1.03)
const LIFT := 0.28          # raise the darks so the shell isn't murky
const GAIN := 0.86          # luminance gain after lift
const SAT_KEEP_LO := 0.30   # below this saturation → fully re-toned
const SAT_KEEP_HI := 0.50   # above this → original pixel kept (valves, lights)

func _init() -> void:
	var stats_only := "stats" in OS.get_cmdline_user_args()
	for f in FILES:
		var src: String = SRC_DIR + f
		if not FileAccess.file_exists(src):
			push_error("missing original: " + src)
			continue
		var img := Image.load_from_file(ProjectSettings.globalize_path(src))
		img.convert(Image.FORMAT_RGBA8)
		_report(f + " (orig)", img)
		if stats_only:
			continue
		_retone(img)
		_report(f + " (silver)", img)
		var err := img.save_png(ProjectSettings.globalize_path(DST_DIR + f))
		print("saved ", f, " err=", err)
	quit()

func _retone(img: Image) -> void:
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var mx := maxf(c.r, maxf(c.g, c.b))
			var mn := minf(c.r, minf(c.g, c.b))
			var sat := 0.0 if mx <= 0.001 else (mx - mn) / mx
			var keep := clampf((sat - SAT_KEEP_LO) / (SAT_KEEP_HI - SAT_KEEP_LO), 0.0, 1.0)
			if keep >= 1.0:
				continue
			var lum := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
			var l := clampf(LIFT + lum * GAIN, 0.0, 1.0)
			var s := Color(clampf(l * TINT.x, 0, 1), clampf(l * TINT.y, 0, 1), clampf(l * TINT.z, 0, 1), c.a)
			img.set_pixel(x, y, s.lerp(c, keep) if keep > 0.0 else s)

## Mean colour of the opaque low-saturation (steel) pixels.
func _report(label: String, img: Image) -> void:
	var sum := Vector3.ZERO
	var n := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			if c.a < 0.9:
				continue
			var mx := maxf(c.r, maxf(c.g, c.b))
			var mn := minf(c.r, minf(c.g, c.b))
			if mx > 0.001 and (mx - mn) / mx > SAT_KEEP_LO:
				continue
			sum += Vector3(c.r, c.g, c.b)
			n += 1
	var m := sum / maxf(n, 1)
	print("%-26s steel mean = (%.3f, %.3f, %.3f)  n=%d" % [label, m.x, m.y, m.z, n])
