# Slices a 3-view turnaround sheet into front/side/back, keys out the grey studio
# background (flood-fill from edges so interior greys like beards survive), trims,
# and dumps a preview. Tune here before wiring into the game.
#   Godot --path <proj> -s res://scripts/tests/sheet_slice_preview.gd
extends SceneTree

const SRC := "res://art/characters/brad.png"
const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/C--Users-lsosb-Desktop-liquid-bliss--4-3-/07476516-e3cd-4b58-a652-b6b3c04ac072/scratchpad/sheet_slice.png"

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var img := Image.new()
	if img.load(SRC) != OK:
		push_error("load failed: %s" % SRC); quit(1); return
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)

	var rects := _split_three(img)
	print("figures found: %d -> %s" % [rects.size(), str(rects)])
	var views: Array = []
	for r in rects:
		views.append(_key_and_trim(img, r))

	# compose on a checker so transparency is visible
	var pad := 20
	var cw := 0; var ch := 0
	for v in views:
		cw = maxi(cw, v.get_width()); ch = maxi(ch, v.get_height())
	var canvas := Image.create(pad + views.size() * (cw + pad), pad * 2 + ch, false, Image.FORMAT_RGBA8)
	for y in canvas.get_height():
		for x in canvas.get_width():
			var c := 0.16 if ((x / 16 + y / 16) % 2 == 0) else 0.22
			canvas.set_pixel(x, y, Color(c, c, c, 1))
	var x0 := pad
	for v in views:
		canvas.blend_rect(v, Rect2i(0, 0, v.get_width(), v.get_height()), Vector2i(x0, pad + ch - v.get_height()))
		x0 += cw + pad
	print("SAVE -> %s (%d views)" % ["OK" if canvas.save_png(OUT) == OK else "ERR", views.size()])
	quit(0)


## A grey, desaturated, mid-value pixel = background or its soft shadow.
func _is_bg(c: Color) -> bool:
	return c.s < 0.16 and c.v > 0.28 and c.v < 0.74


## Find the 3 figure column-ranges (ignoring the top badge strip).
func _split_three(img: Image) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var y0 := int(h * 0.14)
	var thr := float(h - y0) * 0.05
	var runs: Array = []
	var in_run := false
	var start := 0
	for x in w:
		var cnt := 0
		for y in range(y0, h):
			if not _is_bg(img.get_pixel(x, y)):
				cnt += 1
		var fig := cnt > thr
		if fig and not in_run:
			in_run = true; start = x
		elif not fig and in_run:
			in_run = false; runs.append(Vector2i(start, x - 1))
	if in_run:
		runs.append(Vector2i(start, w - 1))
	# widest 3, left-to-right
	runs.sort_custom(func(a, b): return (a.y - a.x) > (b.y - b.x))
	runs = runs.slice(0, 3)
	runs.sort_custom(func(a, b): return a.x < b.x)
	var rects: Array = []
	for r in runs:
		rects.append(Rect2i(r.x, 0, r.y - r.x + 1, h))
	return rects


## Crop the figure column, flood-fill the background to transparent from the
## edges (keeps enclosed greys), then trim to the visible bounds.
func _key_and_trim(img: Image, rect: Rect2i) -> Image:
	var reg := img.get_region(rect)
	if reg.get_format() != Image.FORMAT_RGBA8:
		reg.convert(Image.FORMAT_RGBA8)
	var w := reg.get_width()
	var h := reg.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var q: Array = []
	var push := func(x: int, y: int):
		if x < 0 or y < 0 or x >= w or y >= h: return
		var i := y * w + x
		if seen[i] != 0: return
		if not _is_bg(reg.get_pixel(x, y)): return
		seen[i] = 1; q.append(i)
	for x in w:
		push.call(x, 0); push.call(x, h - 1)
	for y in h:
		push.call(0, y); push.call(w - 1, y)
	while not q.is_empty():
		var i: int = q.pop_back()
		var x := i % w
		var y := i / w
		push.call(x - 1, y); push.call(x + 1, y); push.call(x, y - 1); push.call(x, y + 1)
	# apply transparency + find bounds
	var minx := w; var miny := h; var maxx := 0; var maxy := 0
	for y in h:
		for x in w:
			if seen[y * w + x] != 0:
				reg.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				minx = mini(minx, x); miny = mini(miny, y)
				maxx = maxi(maxx, x); maxy = maxi(maxy, y)
	if maxx < minx:
		return reg
	return reg.get_region(Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1))
