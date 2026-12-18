# character_sheets.gd — turns an AI 3-view turnaround PNG (front / side / back on a
# grey studio background, in res://art/characters/<slug>.png) into a game-ready
# SpriteFrames: slice the three figures, flood-fill the background to transparent
# (interior greys like beards survive), normalise onto feet-aligned frames.
#
# Drop-in: if a sheet exists for a character it's used; otherwise callers fall back
# to the procedural CharacterBuilder. One sheet upgrades one character, no risk.
class_name CharacterSheets

const DIR := "res://art/characters/"
const TARGET_H := 60           # on-screen height of the character, px (tune to taste)
const PAD := 4

static var _cache: Dictionary = {}


static func has(slug: String) -> bool:
	return slug != "" and FileAccess.file_exists(DIR + slug + ".png")


## Cutting a sheet out (flood fill, trim, Lanczos) is per-pixel GDScript — ~1.7 s a
## character — so it was the loading-screen freeze (user 12-13). The cut frames are
## BAKED once: res://art/characters/baked/<slug>_{front,side,back}.png (shipped,
## made in the editor) or user://character_cache/ (made on the player's machine).
## A <slug>.md5 next to them = the source sheet's md5, so a changed sheet re-bakes.
const BAKED_DIR := "res://art/characters/baked/"
const USER_DIR := "user://character_cache/"
const VIEWS := ["front", "side", "back"]


## SpriteFrames with idle_down/up/side + walk_/run_/carry_ aliases (single frame
## each for now — walk poses come from a second turnaround later). null if no sheet.
static func frames_for(slug: String) -> SpriteFrames:
	if _cache.has(slug):
		return _cache[slug]
	var texs: Array = _load_baked(slug)
	if texs.is_empty():
		texs = _cut_and_bake(slug)
	if texs.is_empty():
		return null
	var tex_front: Texture2D = texs[0]
	var tex_side: Texture2D = texs[1]
	var tex_back: Texture2D = texs[2]

	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	# NPCCharacter's animator plays idle_/walk_ + {down,up,side}; the player animator
	# also reads _s/_n/_e; provide both namings so either consumer works.
	var map := {
		"down": tex_front, "s": tex_front,
		"up": tex_back, "n": tex_back,
		"side": tex_side, "e": tex_side, "se": tex_side, "ne": tex_side,
	}
	for dir in map.keys():
		for state in ["idle", "walk", "run", "carry_keg_idle", "carry_keg_walk",
				"drag_hose_idle", "drag_hose_walk", "carry_case_idle", "carry_case_walk"]:
			var name := "%s_%s" % [state, dir]
			sf.add_animation(name)
			sf.set_animation_loop(name, true)
			sf.add_frame(name, map[dir])
	_cache[slug] = sf
	return sf


static func _source_md5(slug: String) -> String:
	var p := DIR + slug + ".png"
	return FileAccess.get_md5(p) if FileAccess.file_exists(p) else ""


## [front, side, back] textures from a bake whose md5 still matches the sheet, or [].
static func _load_baked(slug: String) -> Array:
	var src := _source_md5(slug)
	for dir in [BAKED_DIR, USER_DIR]:
		var md5_path: String = dir + slug + ".md5"
		if not FileAccess.file_exists(md5_path):
			continue
		# In an exported game the raw sheet isn't there (src == "") — trust the bake.
		if src != "" and FileAccess.get_file_as_string(md5_path).strip_edges() != src:
			continue
		var out: Array = []
		for v in VIEWS:
			var p: String = "%s%s_%s.png" % [dir, slug, v]
			var t: Texture2D = null
			if ResourceLoader.exists(p):
				t = load(p) as Texture2D
			else:
				var img := Image.load_from_file(ProjectSettings.globalize_path(p))
				if img:
					t = ImageTexture.create_from_image(img)
			if t == null:
				break
			out.append(t)
		if out.size() == 3:
			return out
	return []


## The slow path: cut the three views out of the sheet, frame them, and bake them
## (res:// in the editor so they ship, user:// otherwise). [front, side, back] or [].
static func _cut_and_bake(slug: String) -> Array:
	var path := DIR + slug + ".png"
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		return []
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	_blank_badge(img)

	var rects := _split_three(img)
	if rects.size() < 3:
		push_warning("[CharacterSheets] %s: expected 3 views, got %d" % [slug, rects.size()])
		return []
	var front := _key_and_trim(img, rects[0])
	var side := _key_and_trim(img, rects[1])
	var back := _key_and_trim(img, rects[2])

	# common feet-aligned canvas
	var fw := 0
	for v in [front, side, back]:
		fw = maxi(fw, _scaled_w(v))
	fw += PAD * 2
	var frames: Array = [_frame_image(front, fw), _frame_image(side, fw), _frame_image(back, fw)]

	var dir: String = BAKED_DIR if OS.has_feature("editor") else USER_DIR
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var ok := true
	for i in 3:
		ok = ok and (frames[i] as Image).save_png(ProjectSettings.globalize_path("%s%s_%s.png" % [dir, slug, VIEWS[i]])) == OK
	if ok:
		var fa := FileAccess.open(dir + slug + ".md5", FileAccess.WRITE)
		if fa:
			fa.store_string(_source_md5(slug))
	return frames.map(func(im): return ImageTexture.create_from_image(im))


## Where feet sit relative to the node when using these frames (centered sprite).
static func sprite_offset() -> Vector2:
	return Vector2(0, -TARGET_H / 2.0)


## The three keyed, trimmed views [front, side, back] at full source resolution,
## or [] if no sheet. Used by the limb-puppet rigger.
static func views(slug: String) -> Array:
	var img := Image.load_from_file(ProjectSettings.globalize_path(DIR + slug + ".png"))
	if img == null or img.is_empty():
		return []
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	_blank_badge(img)
	var rects := _split_three(img)
	if rects.size() < 3:
		return []
	return [_key_and_trim(img, rects[0]), _key_and_trim(img, rects[1]), _key_and_trim(img, rects[2])]


# ── internals ────────────────────────────────────────────────────────────────

static func _scaled_w(v: Image) -> int:
	if v.get_height() == 0:
		return 0
	return int(round(v.get_width() * float(TARGET_H) / float(v.get_height())))


## Scale a keyed view to TARGET_H and place it bottom-centred on a fw×TARGET_H frame.
static func _frame(v: Image, fw: int) -> ImageTexture:
	return ImageTexture.create_from_image(_frame_image(v, fw))


static func _frame_image(v: Image, fw: int) -> Image:
	var sw := _scaled_w(v)
	var s := v.duplicate()
	s.resize(maxi(1, sw), TARGET_H, Image.INTERPOLATE_LANCZOS)
	var canvas := Image.create(fw, TARGET_H, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(0, 0, 0, 0))
	canvas.blend_rect(s, Rect2i(0, 0, s.get_width(), s.get_height()),
		Vector2i(int((fw - s.get_width()) / 2.0), 0))
	return canvas


## Grey, desaturated, mid-value = studio background or its soft shadow.
static func _is_bg(c: Color) -> bool:
	return c.s < 0.16 and c.v > 0.28 and c.v < 0.74


## Paint the "Made with AI" badge corner (top-right) out to background grey.
static func _blank_badge(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var bg := img.get_pixel(2, 2)
	for y in int(h * 0.11):
		for x in range(int(w * 0.80), w):
			img.set_pixel(x, y, bg)


static func _split_three(img: Image) -> Array:
	var w := img.get_width()
	var h := img.get_height()
	var y0 := int(h * 0.14)
	var thr := float(h - y0) * 0.05
	# per-column count of non-background pixels
	var counts := PackedInt32Array()
	counts.resize(w)
	for x in w:
		var cnt := 0
		for y in range(y0, h):
			if not _is_bg(img.get_pixel(x, y)):
				cnt += 1
		counts[x] = cnt
	var runs := _runs_from_counts(counts, int(thr))
	# Figures can touch (no clean background column between them). Split the widest
	# run at its interior "valley" until we have three.
	var guard := 0
	while runs.size() < 3 and guard < 6:
		guard += 1
		runs.sort_custom(func(a, b): return (a.y - a.x) > (b.y - b.x))
		var big: Vector2i = runs[0]
		var span := big.y - big.x
		var s0 := big.x + int(span * 0.25)
		var s1 := big.y - int(span * 0.25)
		var mv := 1 << 30
		var mx := (big.x + big.y) / 2
		for x in range(s0, s1 + 1):
			if counts[x] < mv:
				mv = counts[x]; mx = x
		runs.remove_at(0)
		runs.append(Vector2i(big.x, mx - 1))
		runs.append(Vector2i(mx + 1, big.y))
	runs.sort_custom(func(a, b): return (a.y - a.x) > (b.y - b.x))
	runs = runs.slice(0, 3)
	runs.sort_custom(func(a, b): return a.x < b.x)
	var rects: Array = []
	for r in runs:
		rects.append(Rect2i(r.x, 0, r.y - r.x + 1, h))
	return rects


static func _runs_from_counts(counts: PackedInt32Array, thr: int) -> Array:
	var runs: Array = []
	var in_run := false
	var start := 0
	for x in counts.size():
		var fig: bool = counts[x] > thr
		if fig and not in_run:
			in_run = true; start = x
		elif not fig and in_run:
			in_run = false; runs.append(Vector2i(start, x - 1))
	if in_run:
		runs.append(Vector2i(start, counts.size() - 1))
	return runs


static func _key_and_trim(img: Image, rect: Rect2i) -> Image:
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
