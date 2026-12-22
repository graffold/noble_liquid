extends RefCounted
class_name TaproomBackdrop
## The player's OWN taproom behind the stock taproom photos (user 12-17: "as the player
## decorates the taproom the background on the stock taproom should change, and show the
## decorations … players should be able to choose what spot is in the background of that
## photo, so scroll left or right, that way they can show off new posters").
##
## How: the whole back wall (TaproomBackWall X0..X1) is drawn ONCE off-screen — the bar
## style's wall tile, the patio door, every decor piece (a real TaproomWallDecor, so
## posters / signs / plants / mosaics / chalkboards are the same art as in the room) and
## the back-wall tap bays — and cached as one image. A photo shows a window of it
## (photo["wall_x"] = room x at the centre), softened like the render's depth of field,
## above the render's table / bar top (EDGE). It re-renders when the decor, style or taps
## change. A posted photo keeps its own crop (freeze → user://photos/wall_*.png), so an
## old post doesn't change when the wall does.
##
## Also the "board" place (user 12-17: "a generic photo background of the chalkboard with
## the current beers on tap … have abv, ibu, and glass style with the beer name"):
## a big chalkboard over the table, one row per beer on tap.

const PLACES := ["plain", "bar", "board"]          # stock places that show your wall
## Frame y where the render's table / bar top starts (the wall goes above it).
const EDGE := {"plain": 0.613, "bar": 0.625, "board": 0.613}
## How soft the wall is (fraction kept before scaling back up) — the render's depth of field.
const SOFT := {"plain": 0.55, "bar": 0.30, "board": 0.45}
const K := 4.0                                     # cache px per room px
const Y0 := TaproomBackWall.TOP_Y
const Y1 := TaproomBackWall.FLOOR_LINE
const X0 := TaproomBackWall.X0
const X1 := TaproomBackWall.X1
const BAY_FRAME := Rect2(-25.0, -50.0, 50.0, 96.0)
## The light of each hour on the wall (the render's own light is baked into the table).
const TINT := {"dawn": Color(0.90, 0.85, 0.82), "morning": Color(1.0, 0.98, 0.95), "noon": Color(1.0, 1.0, 1.0),
	"golden": Color(1.0, 0.90, 0.76), "dusk": Color(0.84, 0.74, 0.70), "night": Color(0.74, 0.64, 0.56)}

static var _img: Image = null                      # the whole wall at K px / room px
static var _key: String = ""
static var _busy: bool = false
static var _waiters: Array = []                    # Callables to call when a render lands
static var _soft: Dictionary = {}                  # "<place>" → ImageTexture (softened whole wall)
static var _frozen: Dictionary = {}                # png path → Texture2D


static func uses_wall(photo: Dictionary) -> bool:
	return not PostPhoto.is_shot(photo) and str(photo.get("backdrop", "")) in PLACES


static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


static func _gm() -> Node:
	var t := _tree()
	return t.root.get_node_or_null("GameManager") if t else null


## The back-wall taps (not the side-wall ones) in the live taproom.
static func wall_taps() -> Array:
	var out: Array = []
	var t := _tree()
	if t == null:
		return out
	for n in t.get_nodes_in_group("tap_handles"):
		if not (n is Node2D) or not n.has_method("_bb_tex"):
			continue
		var par: Node = (n as Node2D).get_parent()
		if par == null or str(par.name) != "Taproom":
			continue
		if absf((n as Node2D).position.y - TaproomBackWall.FLOOR_LINE) > 8.0:
			continue
		if n.has_method("bb_is_side") and bool(n.call("bb_is_side")):
			continue
		out.append(n)
	return out


## What the cached wall depends on — a change re-renders it.
static func _state_key() -> String:
	var gm := _gm()
	var parts: Array = [str(gm.get("bar_style")) if gm else "", JSON.stringify(gm.get("taproom_wall_decor") if gm else [])]
	for t in wall_taps():
		var slot = t.get("tap_slot")
		var nm: String = ""
		if slot != null and is_instance_valid(slot) and slot.has_method("get_beer_name") and slot.get("connected_keg") != null:
			nm = str(slot.call("get_beer_name"))
		parts.append("%d:%s:%s:%s" % [int((t as Node2D).position.x), nm, str(t.get("_bb_handle_color")), str(t.get("_bb_logo_tex") != null)])
	var t2 := _tree()
	var ps: Node = t2.root.get_node_or_null("PatioState") if t2 else null
	parts.append(str(ps.get("floor_kind")) if ps else "")
	return str(JSON.stringify(parts).hash())


# ── The window of the wall a photo shows ─────────────────────────────────────
static func window(photo: Dictionary) -> Rect2:
	var bd: String = str(photo.get("backdrop", "plain"))
	var h: float = Y1 - Y0
	var w: float = h / float(EDGE.get(bd, 0.613))
	var cx: float = clampf(float(photo.get("wall_x", default_x(bd))), X0 + w * 0.5, X1 - w * 0.5)
	return Rect2(cx - w * 0.5, Y0, w, h)


## Where a new photo looks first: at the bar, your taps; elsewhere your first decor piece
## (else a tap, else the middle).
static func default_x(bd: String = "plain") -> float:
	if bd == "bar":
		var taps0 := wall_taps()
		if not taps0.is_empty():
			var sx: float = 0.0
			for t in taps0:
				sx += (t as Node2D).position.x
			return sx / float(taps0.size())     # the middle of the tap row
	var gm := _gm()
	var decor: Array = gm.get("taproom_wall_decor") if gm and gm.get("taproom_wall_decor") is Array else []
	for it in decor:
		if it is Dictionary and (it as Dictionary).has("x"):
			return float(it["x"])
	var taps := wall_taps()
	if not taps.is_empty():
		return (taps[0] as Node2D).position.x
	return (X0 + TaproomBackWall.DOOR_X0) * 0.5


## Slide the window by `steps` (± half a window each), clamped to the wall.
static func nudge(photo: Dictionary, steps: float) -> void:
	var r := window(photo)
	photo["wall_x"] = clampf(r.get_center().x + steps * r.size.x * 0.5, X0 + r.size.x * 0.5, X1 - r.size.x * 0.5)
	photo.erase("wall_png")


static func range_x(photo: Dictionary) -> Vector2:
	var r := window(photo)
	return Vector2(X0 + r.size.x * 0.5, X1 - r.size.x * 0.5)


## Decor pieces in the window: [kind words] (for the studio's critique).
static func decor_in_view(photo: Dictionary) -> Array:
	var out: Array = []
	var gm := _gm()
	if gm == null or not (gm.get("taproom_wall_decor") is Array):
		return out
	var r := window(photo)
	for it in gm.get("taproom_wall_decor"):
		if not (it is Dictionary):
			continue
		var x: float = float(it.get("x", -9999.0))
		if x > r.position.x + 12.0 and x < r.end.x - 12.0:
			var kind: String = str(it.get("kind", "piece"))
			out.append({"poster": "poster", "sign": "logo sign", "chalkboard": "chalkboard", "plant": "plant",
				"greenwall": "living wall", "mosaic": "wood mosaic", "award": "award"}.get(kind, kind))
	return out


# ── Drawing (called from PostPhotoView's scene draw) ─────────────────────────
## Draws the wall above the table. `redraw` is called once a render this needs lands.
static func draw_wall(ci: CanvasItem, photo: Dictionary, S: float, redraw: Callable) -> void:
	var bd: String = str(photo.get("backdrop", "plain"))
	var edge: float = float(EDGE.get(bd, 0.613))
	var tint: Color = TINT.get(str(photo.get("time", "noon")), Color.WHITE)
	var dst := Rect2(0, 0, S, edge * S)
	var png: String = str(photo.get("wall_png", ""))
	if png != "":
		var ft: Texture2D = _frozen_tex(png)
		if ft != null:
			ci.draw_texture_rect(ft, dst, false, tint)
			_edge_shadow(ci, S, edge)
			return
	var tex: Texture2D = soft_texture(bd, redraw)
	if tex == null:
		return                       # first render still on its way: the stock render shows meanwhile
	var r := window(photo)
	var sx: float = float(tex.get_width()) / (X1 - X0)
	var sy: float = float(tex.get_height()) / (Y1 - Y0)
	var src := Rect2((r.position.x - X0) * sx, 0.0, r.size.x * sx, r.size.y * sy)
	ci.draw_texture_rect_region(tex, dst, src, tint)
	_edge_shadow(ci, S, edge)


static func _edge_shadow(ci: CanvasItem, S: float, edge: float) -> void:
	var y1: float = edge * S
	var y0: float = y1 - 0.05 * S
	ci.draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(S, y0), Vector2(S, y1), Vector2(0, y1)]),
		PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0.32), Color(0, 0, 0, 0.32)]))


## The whole wall, softened for this place (null while it renders; starts it).
static func soft_texture(bd: String, redraw: Callable = Callable()) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null
	var key: String = _state_key()
	if _img != null and key == _key:
		if not _soft.has(bd):
			_soft[bd] = ImageTexture.create_from_image(_soften(_img, float(SOFT.get(bd, 0.5))))
		return _soft[bd]
	if redraw.is_valid():
		_waiters.append(redraw)
	if not _busy:
		_render(key)
	return _soft.get(bd, null) if _img != null else null      # the old wall until the new one lands


static func _soften(img: Image, keep: float) -> Image:
	var out := img.duplicate() as Image
	var w: int = out.get_width()
	var h: int = out.get_height()
	out.resize(maxi(8, int(w * keep)), maxi(8, int(h * keep)), Image.INTERPOLATE_LANCZOS)
	out.resize(w, h, Image.INTERPOLATE_CUBIC)
	return out


# ── The off-screen render ────────────────────────────────────────────────────
static func _render(key: String) -> void:
	var tree := _tree()
	if tree == null:
		return
	_busy = true
	var vp := SubViewport.new()
	vp.name = "TaproomBackdropRender"
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.size = Vector2i(int((X1 - X0) * K), int((Y1 - Y0) * K))
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var stage := Node2D.new()
	stage.scale = Vector2(K, K)
	stage.position = -Vector2(X0, Y0) * K
	vp.add_child(stage)
	_build_stage(stage)
	tree.root.add_child(vp)
	# wait for the decor's label / logo bakes (shared with the room) to land
	for i in 240:
		await tree.process_frame
		if i >= 4 and TaproomWallDecor._pending.is_empty():
			break
	await tree.process_frame
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	vp.queue_free()
	if img != null and not img.is_empty():
		img.convert(Image.FORMAT_RGBA8)
		_img = img
		_key = key
		_soft.clear()
	_busy = false
	var w := _waiters.duplicate()
	_waiters.clear()
	for c: Callable in w:
		if c.is_valid():
			c.call()
	if _state_key() != _key and not w.is_empty():
		_render(_state_key())         # something changed while it rendered


static func _build_stage(stage: Node2D) -> void:
	var gm := _gm()
	var style: String = str(gm.get("bar_style")) if gm else "industrial"
	var bg := ColorRect.new()
	bg.color = Color(0.20, 0.17, 0.14)
	bg.position = Vector2(X0, Y0)
	bg.size = Vector2(X1 - X0, Y1 - Y0)
	stage.add_child(bg)
	var face := TextureRect.new()
	face.stretch_mode = TextureRect.STRETCH_TILE
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	face.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	face.texture = TaproomBackWall.style_tex(style)
	face.position = Vector2(X0, Y0)
	face.scale = Vector2(0.5, 0.5)
	face.size = Vector2(X1 - X0, Y1 - Y0) * 2.0
	stage.add_child(face)
	# the patio doorway, as in the room
	var gap := ColorRect.new()
	gap.color = Color(0.24, 0.20, 0.17)
	gap.position = Vector2(TaproomBackWall.DOOR_X0, Y0)
	gap.size = Vector2(TaproomBackWall.DOOR_X1 - TaproomBackWall.DOOR_X0, Y1 - Y0)
	stage.add_child(gap)
	var dp := "res://assets/taproom/patio/door_%s.png" % style
	if ResourceLoader.exists(dp):
		var door := Sprite2D.new()
		door.centered = false
		door.scale = Vector2(0.5, 0.5)
		door.texture = load(dp)
		door.position = Vector2((TaproomBackWall.DOOR_X0 + TaproomBackWall.DOOR_X1) * 0.5, TaproomBackWall.FLOOR_LINE)
		door.offset = -_door_anchor(style)
		stage.add_child(door)
	var shade := TextureRect.new()                 # the ceiling's shadow along the top
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.55))
	g.set_color(1, Color(0, 0, 0, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 64
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.position = Vector2(X0, Y0)
	shade.size = Vector2(X1 - X0, 26.0)
	stage.add_child(shade)
	var decor := TaproomWallDecor.new()
	stage.add_child(decor)
	var bays := _Bays.new()
	stage.add_child(bays)


static func _door_anchor(style: String) -> Vector2:
	var f := FileAccess.open("res://assets/taproom/patio/patio_meta.json", FileAccess.READ)
	if f == null:
		return Vector2.ZERO
	var m = JSON.parse_string(f.get_as_text())
	var a = m.get("door_" + style, {}).get("anchor", [0, 0]) if m is Dictionary else [0, 0]
	return Vector2(float(a[0]), float(a[1]))


## The back-wall tap bays, drawn from the live taps' own art (handle colour, logo, shelf).
class _Bays:
	extends Node2D
	func _draw() -> void:
		for t in TaproomBackdrop.wall_taps():
			var p: Vector2 = (t as Node2D).position
			draw_set_transform(p, 0.0, Vector2.ONE)
			var has_keg: bool = t.get("tap_slot") != null and t.tap_slot.get("connected_keg") != null
			if t.has_method("_bb_art_ok"):
				t.call("_bb_art_ok")         # the bay art loads on first use
			var bay: Texture2D = t.call("_bb_tex", "bay_bg")
			if bay != null:
				draw_texture_rect(bay, BAY_FRAME, false)
			if t.has_method("bb_shelf_art"):
				for item: Dictionary in t.call("bb_shelf_art"):
					var tex: Texture2D = item["tex"]
					var ts: Vector2 = tex.get_size()
					var h: float = float(item["h"])
					var w: float = h * ts.x / ts.y
					var cx: float = -17.5 if bool(item["bottle"]) else 17.0
					draw_texture_rect(tex, Rect2(cx - w * 0.5, -17.6 - h, w, h), false)
			for layer in ["faucet", "handle_ferrule"]:
				var lt: Texture2D = t.call("_bb_tex", layer)
				if lt != null:
					draw_texture_rect(lt, BAY_FRAME, false)
			var body: Texture2D = t.call("_bb_tex", "handle_body")
			if body != null:
				draw_texture_rect(body, BAY_FRAME, false, t.get("_bb_handle_color"))
			if has_keg:
				var ft: Texture2D = t.call("_bb_tex", "handle_face")
				if ft != null:
					draw_texture_rect(ft, BAY_FRAME, false)
				var logo: Texture2D = t.get("_bb_logo_tex")
				if logo != null:
					var face := Rect2(-7.5, -43.29, 15.0, 16.53).grow(-1.0)
					var ls: Vector2 = logo.get_size()
					var s: float = minf(face.size.x / ls.x, face.size.y / ls.y)
					draw_texture_rect(logo, Rect2(face.get_center() - ls * s * 0.5, ls * s), false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ── Posting: keep this photo's wall as it was ────────────────────────────────
static func freeze(photo: Dictionary) -> void:
	if not uses_wall(photo):
		return
	if str(photo.get("backdrop", "")) == "board" and not photo.has("board"):
		photo["board"] = board_lines()
	if str(photo.get("wall_png", "")) != "":
		return
	var bd: String = str(photo.get("backdrop", "plain"))
	var tex: Texture2D = soft_texture(bd)
	if tex == null:
		return
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return
	var r := window(photo)
	var sx: float = float(img.get_width()) / (X1 - X0)
	var crop := img.get_region(Rect2i(int((r.position.x - X0) * sx), 0, int(r.size.x * sx), img.get_height()))
	crop.resize(maxi(16, crop.get_width() / 2), maxi(16, crop.get_height() / 2), Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute("user://photos")
	var path := "user://photos/wall_%d_%d.png" % [Time.get_ticks_msec(), randi() % 100000]
	if crop.save_png(path) == OK:
		photo["wall_png"] = path


static func _frozen_tex(path: String) -> Texture2D:
	if _frozen.has(path):
		return _frozen[path]
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_frozen[path] = tex
	return tex


# ── The chalkboard tap list ──────────────────────────────────────────────────
## Beers on the taps now, in tap order: [{n, name, style, abv, ibu, glass}] (one row a beer).
static func board_lines() -> Array:
	var tree := _tree()
	var out: Array = []
	if tree == null:
		return out
	var taps: Array = tree.get_nodes_in_group("tap_handles")
	taps.sort_custom(func(a, b): return TaproomWallDecor._tap_num(a) < TaproomWallDecor._tap_num(b))
	var seen := {}
	for t in taps:
		var slot = t.get("tap_slot")
		if slot == null or not is_instance_valid(slot):
			continue
		var keg = slot.get("connected_keg")
		if keg == null or not is_instance_valid(keg):
			continue
		var nm: String = str(slot.call("get_beer_name")) if slot.has_method("get_beer_name") else str(keg.get("beer_name"))
		if nm == "" or nm == "Unknown" or nm == "<null>" or seen.has(nm):
			continue
		seen[nm] = true
		var rec: Dictionary = _recipe(nm)
		var bd = keg.get("batch_data")
		var batch: Dictionary = bd if bd is Dictionary else {}
		var style: String = str(keg.get("beer_style")) if keg.get("beer_style") != null else ""
		if style == "":
			style = str(rec.get("style", batch.get("style", "")))
		var abv: float = float(t.call("_bb_abv")) if t.has_method("_bb_abv") else 0.0
		if abv <= 0.0:
			abv = _num([batch, rec], ["actual_abv", "abv", "est_abv", "target_abv"])
		var ibu: float = _num([batch, rec], ["actual_ibu", "ibu", "est_ibu", "target_ibu"])
		out.append({"n": TaproomWallDecor._tap_num(t), "name": nm, "style": style, "abv": snappedf(abv, 0.1),
			"ibu": int(round(ibu)), "glass": PostPhoto.glass_label(PostPhoto.best_glass(style))})
	return out


static func _recipe(nm: String) -> Dictionary:
	var tree := _tree()
	var lib: Node = tree.root.get_node_or_null("RecipeLibrary") if tree else null
	if lib != null and lib.get("recipes") is Array:
		for r in lib.get("recipes"):
			if r is Dictionary and str(r.get("name", "")) == nm:
				return r
	return {}


static func _num(dicts: Array, keys: Array) -> float:
	for d: Dictionary in dicts:
		for k: String in keys:
			if d.has(k) and str(d[k]).to_float() > 0.0:
				return str(d[k]).to_float()
	return 0.0


const CHALK := Color(0.96, 0.95, 0.90)
const CHALK_Y := Color(0.98, 0.88, 0.50)
const CHALK_DIM := Color(0.80, 0.82, 0.80)

## The board over the table: wood frame, slate, chalk. `lines` from board_lines() (or the
## photo's frozen copy).
static func draw_board(ci: CanvasItem, lines: Array, S: float) -> void:
	var font: Font = TaproomWallDecor.chalk_font()
	var R := Rect2(0.07 * S, 0.035 * S, 0.86 * S, 0.54 * S)
	ci.draw_rect(Rect2(R.position + Vector2(0.012, 0.016) * S, R.size).grow(0.022 * S), Color(0, 0, 0, 0.35))    # wall shadow
	ci.draw_rect(R.grow(0.022 * S), Color(0.40, 0.25, 0.13))                    # oak frame
	ci.draw_rect(R.grow(0.022 * S), Color(0.22, 0.13, 0.06), false, 0.004 * S)
	ci.draw_rect(R.grow(0.006 * S), Color(0.27, 0.16, 0.08))
	ci.draw_rect(R, Color(0.12, 0.15, 0.14))                                   # slate
	var rng := RandomNumberGenerator.new()                                     # old chalk, wiped
	rng.seed = 909
	for i in 14:
		var c := Vector2(rng.randf_range(R.position.x, R.end.x), rng.randf_range(R.position.y, R.end.y))
		var rx: float = rng.randf_range(0.04, 0.12) * S
		var pts := PackedVector2Array()
		for k in 20:
			var a: float = TAU * k / 20.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * rx * 0.35))
		ci.draw_colored_polygon(pts, Color(1, 1, 1, 0.025))
	var head_px: float = 0.07 * S
	var title: String = "ON TAP" if not lines.is_empty() else "FRESH BEER SOON"
	_chalk(ci, font, title, Vector2(R.get_center().x, R.position.y + head_px * 1.05), head_px, R.size.x * 0.8, CHALK_Y, 0)
	var uy: float = R.position.y + head_px * 1.32
	ci.draw_line(Vector2(R.get_center().x - R.size.x * 0.18, uy), Vector2(R.get_center().x + R.size.x * 0.18, uy), Color(CHALK, 0.5), 0.003 * S)
	if lines.is_empty():
		return
	# columns: # | beer (+ style) | ABV | IBU | glass
	var cx := [0.035, 0.09, 0.57, 0.69, 0.79]
	var x := func(i: int) -> float: return R.position.x + R.size.x * float(cx[i])
	var hy: float = uy + 0.04 * S
	var hp: float = 0.026 * S
	for spec in [[1, "BEER"], [2, "ABV"], [3, "IBU"], [4, "GLASS"]]:
		_chalk(ci, font, str(spec[1]), Vector2(x.call(int(spec[0])), hy), hp, R.size.x * 0.2, Color(CHALK_DIM, 0.8), -1)
	var top: float = hy + 0.012 * S
	var n: int = mini(lines.size(), 12)
	var row_h: float = minf((R.end.y - 0.015 * S - top) / float(n), 0.085 * S)
	var with_style: bool = row_h > 0.05 * S
	for i in n:
		var b: Dictionary = lines[i]
		var y: float = top + row_h * i
		var px: float = row_h * (0.50 if with_style else 0.72)
		var base: float = y + row_h * (0.52 if with_style else 0.78)
		var col: Color = [CHALK, Color(0.97, 0.75, 0.75), Color(0.74, 0.89, 0.98), Color(0.86, 0.95, 0.74)][i % 4]
		_chalk(ci, font, str(b.get("n", i + 1)), Vector2(x.call(0), base), px, R.size.x * 0.05, Color(CHALK_DIM, 0.9), -1)
		_chalk(ci, font, str(b.get("name", "")), Vector2(x.call(1), base), px, R.size.x * 0.46, col, -1)
		if with_style and str(b.get("style", "")) != "":
			_chalk(ci, font, str(b.get("style", "")), Vector2(x.call(1) + 0.01 * S, base + row_h * 0.36), row_h * 0.30, R.size.x * 0.44, Color(CHALK_DIM, 0.75), -1)
		var abv: float = float(b.get("abv", 0.0))
		_chalk(ci, font, ("%.1f%%" % abv) if abv > 0.0 else "—", Vector2(x.call(2), base), px * 0.9, R.size.x * 0.11, CHALK, -1)
		var ibu: int = int(b.get("ibu", 0))
		_chalk(ci, font, str(ibu) if ibu > 0 else "—", Vector2(x.call(3), base), px * 0.9, R.size.x * 0.09, CHALK, -1)
		_chalk(ci, font, str(b.get("glass", "")), Vector2(x.call(4), base), px * 0.8, R.size.x * 0.19, Color(CHALK_Y, 0.95), -1)
	if lines.size() > n:
		_chalk(ci, font, "+ %d more on tap" % (lines.size() - n), Vector2(R.end.x - 0.02 * S, R.end.y - 0.012 * S), 0.025 * S, R.size.x * 0.3, Color(CHALK_DIM, 0.8), 1)


## One chalk line shrunk to fit `max_w`; align -1 left / 0 centre / 1 right of `at`.
static func _chalk(ci: CanvasItem, font: Font, txt: String, at: Vector2, px: float, max_w: float, col: Color, align: int) -> void:
	var fs: int = maxi(int(round(px)), 6)
	var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w > max_w and w > 0.0:
		fs = maxi(int(floor(fs * max_w / w)), 6)
		w = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := Vector2(at.x - (w * 0.5 if align == 0 else (w if align == 1 else 0.0)), at.y)
	ci.draw_string(font, p + Vector2(0.6, 0.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, 0.22))
	ci.draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, col.a * 0.93))
