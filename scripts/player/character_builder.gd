# character_builder.gd — turns a CharacterAppearance into a SpriteFrames at runtime.
#
# No PNGs to maintain: the 24x32 pixel grids live in res://data/character_sprites.json
# and every layer (body -> facial hair -> hair -> hat) is composited per pixel here,
# so a colour change costs one rebuild and nothing else.
#
# Usage:
#   sprite.sprite_frames = CharacterBuilder.build_frames(LookSource.get_look())
#   sprite.offset = CharacterBuilder.SPRITE_OFFSET
#   sprite.play("idle_down")
extends RefCounted
class_name CharacterBuilder

const DATA_PATH := "res://data/character_sprites.json"

const CELL_W := 24
const CELL_H := 32
# Hats and the mohawk crest use negative grid rows, so every frame is padded
# upward and the sprite is offset back down to keep the feet on the origin.
const PAD_TOP := 16
const FRAME_W := CELL_W
const FRAME_H := CELL_H + PAD_TOP
const SPRITE_OFFSET := Vector2(0, -float(PAD_TOP) / 2.0)

const WALK_FPS := 7.5
const RUN_FPS := 11.0

# ── Volume shading (the "3D pixel / voxel" read) ─────────────────────────────
# A post-composite pass bevels every sprite: a rim highlight down the top-left
# silhouette edges, an ambient-occlusion shadow down the bottom-right, computed
# from each pixel's OWN colour so it stays material-correct (lit skin is lighter
# skin, not white). No art is redrawn — this applies to the player + every NPC +
# every part uniformly. Tune here.
static var volume_shading: bool = true
const RIM_TOP: float    = 0.34   # lighten toward white on a top edge
const RIM_LEFT: float   = 0.14   # milder on a left edge
const AO_BOTTOM: float  = 0.36   # darken on a bottom edge
const AO_RIGHT: float   = 0.14   # milder on a right edge
# Gentle top-down light gradient over the whole body (lit from above).
const GRAD_TOP: float   = 0.10   # lighten the crown
const GRAD_BOTTOM: float = 0.16  # darken toward the feet

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f == null:
			push_error("[CharacterBuilder] missing %s" % DATA_PATH)
			return {}
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("[CharacterBuilder] %s is not valid JSON" % DATA_PATH)
	return _data


# ---------------------------------------------------------------- public API

static func build_frames(app: CharacterAppearance) -> SpriteFrames:
	var d := data()
	if d.is_empty():
		return SpriteFrames.new()

	var frames := SpriteFrames.new()
	frames.remove_animation("default")

	var body_key := _body_key(d, app)
	for dir_name in ["front", "back", "side"]:
		var suffix := _suffix(dir_name)
		var set: Dictionary = d[body_key][dir_name]

		_add_anim(frames, "idle_" + suffix, [_render(set["idle"], dir_name, app)], 1.0, true)

		var walk_frames: Array[ImageTexture] = []
		for grid in set["walk"]:
			walk_frames.append(_render(grid, dir_name, app))
		_add_anim(frames, "walk_" + suffix, walk_frames, WALK_FPS, true)
		_add_anim(frames, "run_" + suffix, walk_frames, RUN_FPS, true)

		_add_anim(frames, "carry_" + suffix, [_render(set["carry"], dir_name, app)], 1.0, true)

	return frames


static func preview_texture(app: CharacterAppearance, dir_name: String = "front") -> ImageTexture:
	var d := data()
	if d.is_empty():
		return null
	return _render(d[_body_key(d, app)][dir_name]["idle"], dir_name, app)


# Which body grid set to use: female bodies live under "body_fem" (falls back to
# the male "body" if the fem set isn't present).
static func _body_key(d: Dictionary, app: CharacterAppearance) -> String:
	if app != null and app.body == "fem" and d.has("body_fem"):
		return "body_fem"
	return "body"


static func hair_ids() -> Array:
	return _ids("hair")


static func hat_ids() -> Array:
	return _ids("hats")


static func facial_hair_ids() -> Array:
	return _ids("facial_hair")


static func outfit_ids() -> Array:
	return _ids("outfits")


static func accessory_ids() -> Array:
	return _ids("accessories")


static func options(kind: String) -> Array:
	# kind: "hair" | "hats" | "facial_hair" | "outfits"
	var d := data()
	return d.get(kind, [])


static func swatches(kind: String) -> Array:
	# kind: "shirt" | "apron" | "pants" | "shoes" | "accent" | "highlight"
	var d := data()
	if not d.has("palettes"):
		return []
	return d["palettes"].get(kind, [])


static func hair_swatches() -> Array:
	var d := data()
	if not d.has("palettes"):
		return []
	return d["palettes"].get("hair", [])


# ---------------------------------------------------------------- internals

static func _ids(kind: String) -> Array:
	var out := []
	for o in options(kind):
		out.append(o.get("id", ""))
	return out


static func _suffix(dir_name: String) -> String:
	match dir_name:
		"front": return "down"
		"back": return "up"
		_: return "side"


static func _add_anim(frames: SpriteFrames, name: String, texs: Array, fps: float, loop: bool) -> void:
	frames.add_animation(name)
	frames.set_animation_speed(name, fps)
	frames.set_animation_loop(name, loop)
	for t in texs:
		if t != null:
			frames.add_frame(name, t)


static func _find(kind: String, id: String) -> Dictionary:
	for o in options(kind):
		if o.get("id", "") == id:
			return o
	return {}


static func _render(grid: Array, dir_name: String, app: CharacterAppearance) -> ImageTexture:
	var d := data()
	var img := Image.create(FRAME_W, FRAME_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var pal: Dictionary = d.get("palette", {})
	var cloth := _cloth_palette(app)

	# --- body layer (outfit rules recolour it in place) ---
	for r in grid.size():
		var row: String = grid[r]
		for c in row.length():
			var ch := row[c]
			if ch == ".":
				continue
			ch = _apply_outfit(ch, r, c, app.outfit)
			var col := _colour_for(ch, cloth, pal)
			if col.a > 0.0:
				_put(img, c, r, col)

	# --- facial hair (female bodies wear none) ---
	if app.body != "fem":
		var beard := _find("facial_hair", app.facial_hair)
		if not beard.is_empty():
			_draw_overlay(img, beard.get(dir_name, {}), _tint_palette(app.effective_beard_color()), pal, {}, Color(0, 0, 0, 0))

	# --- hat coverage: where a hat is worn it hides the hair beneath it, so no
	# hair (e.g. the top of a mohawk) pokes through or above the hat. For each
	# column the hat occupies, record its lowest row = the brim; hair at or above
	# that row in that column is clipped. Hair hanging BELOW the brim (ponytail,
	# braids, dreads, long hair) still shows. ---
	var hat := _find("hats", app.hat)
	var hat_map: Dictionary = hat.get(dir_name, {}) if not hat.is_empty() else {}
	var hair_clip: Dictionary = {}
	if not hat_map.is_empty():
		for k in hat_map.keys():
			var rr := int(k)
			var hrow: String = hat_map[k]
			for cc in hrow.length():
				if hrow[cc] != "." and (not hair_clip.has(cc) or rr > int(hair_clip[cc])):
					hair_clip[cc] = rr

	# --- hair (with highlights), clipped under the hat ---
	var hair := _find("hair", app.hairstyle)
	if not hair.is_empty():
		var map: Dictionary = hair.get(dir_name, {})
		var hl := _highlight_cells(map, app.highlight_style)
		_draw_overlay(img, map, _tint_palette(app.hair_color), pal, hl, app.effective_highlight_color(), hair_clip)

	# --- hat last, always its own fixed colours ---
	if not hat_map.is_empty():
		_draw_overlay(img, hat_map, {}, pal, {}, Color(0, 0, 0, 0))

	# --- accessories: over hair AND hat, fixed palette colours (never tinted) ---
	var acc := _find("accessories", app.accessory)
	if not acc.is_empty():
		_draw_overlay(img, acc.get(dir_name, {}), {}, pal, {}, Color(0, 0, 0, 0))

	if volume_shading:
		_apply_volume_shading(img)

	var tex := ImageTexture.create_from_image(img)
	return tex


## Bevel the composited sprite for a voxel-like read: lighten top-left silhouette
## edges (rim light), darken bottom-right edges (ambient occlusion / grounding).
## Reads a precomputed opacity mask so pixels can be recoloured in place safely.
static func _apply_volume_shading(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var op: Array = []
	op.resize(h)
	for y in h:
		var row: Array = []
		row.resize(w)
		for x in w:
			row[x] = img.get_pixel(x, y).a > 0.0
		op[y] = row
	# Vertical extent of the figure, for the top-down light gradient.
	var y_min := h
	var y_max := 0
	for y in h:
		for x in w:
			if op[y][x]:
				y_min = mini(y_min, y)
				y_max = maxi(y_max, y)
				break
	var span: float = maxf(1.0, float(y_max - y_min))
	for y in h:
		var above: Array = op[y - 1] if y > 0 else []
		var here: Array = op[y]
		var below: Array = op[y + 1] if y < h - 1 else []
		# Body gradient: +GRAD_TOP at the crown → -GRAD_BOTTOM at the feet.
		var grad: float = lerpf(GRAD_TOP, -GRAD_BOTTOM, clampf(float(y - y_min) / span, 0.0, 1.0))
		for x in w:
			if not here[x]:
				continue
			var delta: float = grad
			if y == 0 or not above[x]:
				delta += RIM_TOP
			if x == 0 or not here[x - 1]:
				delta += RIM_LEFT
			if y == h - 1 or not below[x]:
				delta -= AO_BOTTOM
			if x == w - 1 or not here[x + 1]:
				delta -= AO_RIGHT
			if is_zero_approx(delta):
				continue
			var col := img.get_pixel(x, y)
			var a := col.a
			var out: Color
			if delta > 0.0:
				out = CharacterAppearance.lighten(col, minf(delta, 0.6))
			else:
				out = CharacterAppearance.darken(col, clampf(1.0 + delta, 0.25, 1.0))
			out.a = a
			img.set_pixel(x, y, out)
	return


static func _put(img: Image, c: int, r: int, col: Color) -> void:
	var y := r + PAD_TOP
	if c < 0 or c >= FRAME_W or y < 0 or y >= FRAME_H:
		return
	img.set_pixel(c, y, col)


static func _draw_overlay(img: Image, map: Dictionary, tint: Dictionary, pal: Dictionary,
		highlight: Dictionary, hl_col: Color, clip_cols: Dictionary = {}) -> void:
	if map.is_empty():
		return
	# JSON object keys are strings, including negative rows like "-13".
	var keys := map.keys()
	keys.sort_custom(func(a, b): return int(a) < int(b))
	for k in keys:
		var r := int(k)
		var row: String = map[k]
		for c in row.length():
			var ch := row[c]
			if ch == ".":
				continue
			# Clip: hidden where a hat covers this column down to its brim row.
			if not clip_cols.is_empty() and clip_cols.has(c) and r <= int(clip_cols[c]):
				continue
			var col := _colour_for(ch, tint, pal)
			if col.a <= 0.0:
				continue
			if not highlight.is_empty() and (ch == "X" or ch == "x") and highlight.has("%d,%d" % [r, c]):
				col = CharacterAppearance.darken(hl_col, 0.78) if ch == "x" else hl_col
			_put(img, c, r, col)


static func _colour_for(ch: String, override: Dictionary, pal: Dictionary) -> Color:
	if override.has(ch):
		return override[ch]
	if pal.has(ch):
		return Color("#" + String(pal[ch]).trim_prefix("#"))
	return Color(0, 0, 0, 0)


static func _tint_palette(base: Color) -> Dictionary:
	return {"X": base, "x": CharacterAppearance.darken(base, 0.66)}


static func _cloth_palette(app: CharacterAppearance) -> Dictionary:
	return {
		"S": app.skin_color, "s": CharacterAppearance.darken(app.skin_color, 0.86),
		"B": app.shirt_color, "b": CharacterAppearance.darken(app.shirt_color, 0.7),
		"A": app.apron_color, "a": CharacterAppearance.darken(app.apron_color, 0.72),
		"P": app.pants_color, "p": CharacterAppearance.darken(app.pants_color, 0.6),
		"O": app.shoe_color,  "d": CharacterAppearance.darken(app.shoe_color, 0.6),
		"E": app.accent_color, "e": CharacterAppearance.darken(app.accent_color, 0.7),
	}


# Outfits are recolour rules over the body pixels, so they apply to every
# direction, walk frame and the keg carry with no extra artwork.
static func _apply_outfit(ch: String, r: int, c: int, outfit: String) -> String:
	match outfit:
		"tee":
			if ch == "A":
				return "B"
		"striped":
			if ch == "A":
				ch = "B"
			if ch == "B" and r % 2 == 1:
				return "E"
		"flannel":
			if ch == "A":
				ch = "B"
			if ch == "B" and (r % 3 == 0 or (r + c) % 5 == 0):
				return "E"
		"tank":
			if ch == "A":
				ch = "B"
			if ch == "B" and r >= 15 and r <= 17 and (c <= 8 or c >= 15):
				return "S"
		"overalls":
			if ch == "B" and r >= 21:
				return "A"
			if ch == "B" and r == 15 and ((c >= 9 and c <= 10) or (c >= 13 and c <= 14)):
				return "A"
		"vest":
			if ch == "A" and r >= 21:
				return "B"
		"hoodie":
			if ch == "A":
				ch = "B"
			if ch == "B" and r >= 16 and r <= 18 and c >= 11 and c <= 12:
				return "E"
			if ch == "B" and r >= 21 and r <= 22:
				return "b"
		"blouse":
			if r <= 20 and ch == "A":
				return "E"
		"workjacket":
			if ch == "A":
				ch = "B"
			if ch == "B" and r >= 21:
				return "b"
			if ch == "B" and r == 16 and (c <= 9 or c >= 14):
				return "E"
		"bibapron":
			if ch == "B" and r == 15:
				return "E"
			if ch == "A" and r == 16:
				return "E"
		"printshirt":
			if ch == "A":
				ch = "B"
			if ch == "B" and (r + c) % 4 == 0:
				return "E"
		"henley":
			if ch == "A":
				ch = "B"
			if ch == "B" and r >= 16 and r <= 20 and c >= 11 and c <= 12:
				return "E"
		"barncoat":
			if ch == "A":
				ch = "B"
			if ch == "B" and r >= 20:
				return "b"
		"chefapron":
			if ch == "B" and r >= 17 and r <= 20:
				return "A"
			if ch == "A" and r == 21:
				return "E"
	return ch


# Highlights are derived from each style's own pixel mass, so all 11
# hairstyles get them without per-style artwork.
static func _highlight_cells(map: Dictionary, style: String) -> Dictionary:
	var cells := {}
	if map.is_empty() or style == "none":
		return cells

	var keys := map.keys()
	keys.sort_custom(func(a, b): return int(a) < int(b))

	if style == "streaks":
		for k in keys:
			var row: String = map[k]
			for c in row.length():
				if row[c] == ".":
					continue
				if c % 5 == 1 or c % 5 == 2:
					cells["%d,%d" % [int(k), c]] = true
		return cells

	var first := {}
	var last := {}
	for k in keys:
		var r := int(k)
		var row: String = map[k]
		for c in row.length():
			if row[c] == ".":
				continue
			if not first.has(c):
				first[c] = r
			last[c] = r

	if style == "sheen":
		for c in first.keys():
			var r: int = first[c]
			if r <= 7:
				cells["%d,%d" % [r, c]] = true
				if c % 2 == 0:
					cells["%d,%d" % [r + 1, c]] = true
	elif style == "tips":
		for c in last.keys():
			var r: int = last[c]
			if r >= 5:
				cells["%d,%d" % [r, c]] = true
				cells["%d,%d" % [r - 1, c]] = true

	return cells
