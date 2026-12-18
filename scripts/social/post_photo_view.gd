class_name PostPhotoView
extends Control
## Draws a social-post PHOTO (a PostPhoto dict): the place, the light at that time
## of day, the beer in its glass, the can / bottle with its real label, and the
## caption. With `editable` on, the player drags the glass / can / caption around
## and scrolls the wheel to size them.
##
## How it's built: the scene (backdrop + subjects) is drawn into a SubViewport and
## shown through the photo-grade shader (exposure / warmth / vignette — the light
## hits everything in the shot the same way); the caption + selection box draw on
## top, un-graded, like text added in a phone app.

signal photo_changed
signal selection_changed(which: String)

const GRADE_SHADER := preload("res://scripts/social/post_photo_grade.gdshader")
const AMBIENT := {
	"dawn": Color(0.98, 0.84, 0.84), "morning": Color(1.0, 0.99, 0.96), "noon": Color(1.0, 1.0, 1.0),
	"golden": Color(1.0, 0.86, 0.68), "dusk": Color(0.80, 0.66, 0.76), "night": Color(0.42, 0.48, 0.70),
}

var photo: Dictionary = {}
var editable: bool = false
var render_px: int = 720
var selected: String = ""          # an item key ("i0", "i1", …), "caption" or ""

var _vp: SubViewport
var _scene: _SceneDraw
var _tex: TextureRect
var _mat: ShaderMaterial
var _overlay: _Overlay
var _dragging: bool = false
var _drag_off: Vector2 = Vector2.ZERO

static var _pkg_cache: Dictionary = {}     # livery hash → ImageTexture (real can / bottle art)
var _pkg_wait: Dictionary = {}             # livery hash → true while it renders
static var _logo_tex: Texture2D = null     # the brewery logo, embossed (hand-blown glasses)
static var _logo_key: String = ""


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_vp = SubViewport.new()
	_vp.transparent_bg = false
	_vp.disable_3d = true
	_vp.size = Vector2i(render_px, render_px)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_vp)
	_scene = _SceneDraw.new()
	_scene.view = self
	_vp.add_child(_scene)
	_tex = TextureRect.new()
	_tex.texture = _vp.get_texture()
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = GRADE_SHADER
	_tex.material = _mat
	add_child(_tex)
	_overlay = _Overlay.new()
	_overlay.view = self
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)


func set_render_px(px: int) -> void:
	render_px = px
	_vp.size = Vector2i(px, px)
	refresh()


func set_photo(p: Dictionary) -> void:
	photo = p
	refresh()


## Redraws everything (call after changing `photo`).
func refresh() -> void:
	if photo.is_empty():
		return
	_load_art()
	var t_id: String = str(photo.get("time", "noon"))
	var shot: bool = PostPhoto.is_shot(photo)
	var rendered: bool = not shot and PostPhoto.photo_texture(photo) != null
	if rendered:
		# the Blender render already carries this hour's light — only the
		# player's exposure / warmth fix goes on top (+ a touch of the hour's
		# tint so the glass sits in the same light)
		var t: Dictionary = PostPhoto.TIMES.get(t_id, PostPhoto.TIMES["noon"])
		_mat.set_shader_parameter("brightness", pow(2.0, float(photo.get("exposure", 0.0))))
		_mat.set_shader_parameter("warmth", clampf(float(photo.get("warmth", 0.0)) + 0.25 * float(t["warm"]), -1.2, 1.2))
	else:
		_mat.set_shader_parameter("brightness", PostPhoto.brightness(photo))
		_mat.set_shader_parameter("warmth", clampf(PostPhoto.warmth_total(photo), -1.2, 1.2))
	if shot:
		_mat.set_shader_parameter("contrast", 1.0)
		_mat.set_shader_parameter("saturation", 1.0)
		_mat.set_shader_parameter("vignette", 0.15)
	else:
		_mat.set_shader_parameter("contrast", 1.12 if t_id == "noon" else 1.0)
		_mat.set_shader_parameter("saturation", 0.85 if t_id == "night" else 1.05)
		_mat.set_shader_parameter("vignette", 0.38 if t_id in ["dusk", "night"] else 0.22)
	_scene.queue_redraw()
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_overlay.queue_redraw()


## Start rendering any label art / logo the lineup needs that isn't ready yet.
func _load_art() -> void:
	var want_logo: bool = false
	for it in PostPhoto.items(photo):
		if str(it.get("kind", "")) == "package":
			var liv: Dictionary = _livery_of(it)
			if liv.is_empty():
				continue
			var key: String = str(hash(JSON.stringify(liv)))
			if _pkg_cache.has(key):
				it["aspect"] = float((_pkg_cache[key] as Texture2D).get_width()) / maxf(1.0, float((_pkg_cache[key] as Texture2D).get_height()))
			elif not _pkg_wait.has(key):
				_pkg_wait[key] = true
				_fetch_pkg(key, liv)
		elif PostPhoto.is_blown(str(it.get("glass_id", ""))):
			want_logo = true
	if want_logo:
		_load_logo()


static func _livery_of(it: Dictionary) -> Dictionary:
	var b: Dictionary = it.get("beer", {})
	return b.get("livery", {}) if b.get("livery") is Dictionary else {}


## The real can / bottle art for an item (null while it renders).
func pkg_tex(it: Dictionary) -> Texture2D:
	var liv: Dictionary = _livery_of(it)
	if liv.is_empty():
		return null
	return _pkg_cache.get(str(hash(JSON.stringify(liv))), null)


func _fetch_pkg(key: String, liv: Dictionary) -> void:
	var tex: ImageTexture = await LiveryLogoLibrary.rasterize_container(liv, 520)
	if not is_instance_valid(self):
		return
	_pkg_wait.erase(key)
	if tex == null:
		return
	_pkg_cache[key] = tex
	refresh()
	photo_changed.emit()     # the rect (and so the score) can shift once the real art arrives


## The brewery logo pressed into the player's own glasses (same look as the pour).
func _load_logo() -> void:
	var gm: Node = get_node_or_null("/root/GameManager")
	var logo: Dictionary = gm.get("brewery_logo") if gm != null and gm.get("brewery_logo") is Dictionary else {}
	if logo.is_empty():
		return
	var key: String = str(hash(JSON.stringify(logo)))
	if key == _logo_key:
		return
	_logo_key = key
	var raw: Texture2D = await LiveryLogoLibrary.rasterize(logo)
	if raw == null or not is_instance_valid(self):
		return
	_logo_tex = GlassRelief.make(raw)
	refresh()


# ── Coordinates ───────────────────────────────────────────────────────────────
func _to_frame(p: Vector2) -> Vector2:
	return Vector2(p.x / maxf(1.0, size.x), p.y / maxf(1.0, size.y))

func _hit(fp: Vector2) -> String:
	if bool((photo.get("caption", {}) as Dictionary).get("text", "") != "") \
			and PostPhoto.caption_rect(photo).grow(0.015).has_point(fp):
		return "caption"
	# front-most subject first (the one standing lower in the frame is in front)
	var order: Array = _subject_order()
	order.reverse()
	for w: String in order:
		if PostPhoto.subject_rect(photo, w).has_point(fp):
			return w
	return ""

## Item keys back → front (lower in the frame = nearer the camera).
func _subject_order() -> Array:
	var its: Array = PostPhoto.items(photo)
	var idx: Array = range(its.size())
	idx.sort_custom(func(a: int, b: int) -> bool:
		var ya: float = float((its[a] as Dictionary).get("y", 0.0))
		var yb: float = float((its[b] as Dictionary).get("y", 0.0))
		return ya < yb if absf(ya - yb) > 0.0001 else a < b)
	var out: Array = []
	for i in idx:
		out.append(PostPhoto.item_key(int(i)))
	return out


func select(which: String) -> void:
	if which == selected:
		return
	selected = which
	_overlay.queue_redraw()
	selection_changed.emit(which)


func _gui_input(event: InputEvent) -> void:
	if not editable or photo.is_empty():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var fp: Vector2 = _to_frame(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var w: String = _hit(fp)
				select(w)
				if w != "":
					var d: Dictionary = PostPhoto.element(photo, w)
					_drag_off = fp - Vector2(float(d.get("x", 0.5)), float(d.get("y", 0.5)))
					_dragging = true
			else:
				_dragging = false
			accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var w2: String = _hit(fp)
			if w2 == "":
				w2 = selected
			if w2 != "":
				select(w2)
				nudge_size(w2, 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
			accept_event()
	elif event is InputEventMouseMotion and _dragging and selected != "":
		var mm := event as InputEventMouseMotion
		var fp2: Vector2 = _to_frame(mm.position) - _drag_off
		var d2: Dictionary = PostPhoto.element(photo, selected)
		if d2.is_empty():
			return
		d2["x"] = clampf(fp2.x, -0.1, 1.1)
		d2["y"] = clampf(fp2.y, 0.0, 1.25)
		refresh()
		photo_changed.emit()
		accept_event()


## Grow / shrink an element one step (wheel, or the editor's +/- buttons).
func nudge_size(which: String, dir: float) -> void:
	var s: Dictionary = PostPhoto.element(photo, which)
	if s.is_empty():
		return
	if which == "caption":
		s["size"] = clampf(float(s.get("size", 64.0)) + 4.0 * dir, 18.0, 160.0)
	else:
		s["scale"] = clampf(float(s.get("scale", 0.4)) * (1.0 + 0.05 * dir), 0.06, 0.95)
	refresh()
	photo_changed.emit()

## Move an element by a frame-unit step (editor arrow buttons / D-pad).
func nudge_pos(which: String, step: Vector2) -> void:
	var d: Dictionary = PostPhoto.element(photo, which)
	if d.is_empty():
		return
	d["x"] = clampf(float(d.get("x", 0.5)) + step.x, -0.1, 1.1)
	d["y"] = clampf(float(d.get("y", 0.5)) + step.y, 0.0, 1.25)
	refresh()
	photo_changed.emit()


# ══════════════════════════════════════════════════════════════════════════════
# The scene (drawn in render pixels inside the SubViewport)
# ══════════════════════════════════════════════════════════════════════════════
class _SceneDraw:
	extends Node2D
	var view: PostPhotoView
	var S: float = 720.0
	var amb: Color = Color.WHITE
	var t: Dictionary = {}
	var sun_left: bool = true

	func _draw() -> void:
		var p: Dictionary = view.photo
		if p.is_empty():
			return
		S = float(view.render_px)
		t = PostPhoto.TIMES.get(str(p.get("time", "noon")), PostPhoto.TIMES["noon"])
		amb = PostPhotoView.AMBIENT.get(str(p.get("time", "noon")), Color.WHITE)
		sun_left = bool(p.get("sun_left", true))
		var bd: String = str(p.get("backdrop", "plain"))
		var pic: Texture2D = PostPhoto.photo_texture(p)
		if PostPhoto.is_shot(p):
			# a real camera-roll photo of the player's own brewery / farm
			amb = Color.WHITE
			if pic != null:
				draw_texture_rect(pic, Rect2(0, 0, S, S), false)
			else:
				draw_rect(Rect2(0, 0, S, S), Color(0.2, 0.2, 0.22))
		elif pic != null:
			# the Blender render of this place at this time of day (sun on the left;
			# mirrored when the player puts the sun on the right)
			if sun_left:
				draw_texture_rect(pic, Rect2(0, 0, S, S), false)
			else:
				draw_set_transform(Vector2(S, 0), 0.0, Vector2(-1, 1))
				draw_texture_rect(pic, Rect2(0, 0, S, S), false)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			amb = amb.lerp(Color.WHITE, 0.6)    # the render already carries the light
		else:
			match bd:
				"mountain": _bg_mountain()
				"river": _bg_river()
				"sunset": _bg_meadow()
				"bar": _bg_bar()
				_: _bg_taproom()
		if TaproomBackdrop.uses_wall(p):
			# your own taproom wall (decor + taps) above the table / bar top, and the
			# chalkboard tap list for the "board" place
			TaproomBackdrop.draw_wall(self, p, S, Callable(view, "refresh"))
			if bd == "board":
				TaproomBackdrop.draw_board(self, p["board"] if p.get("board") is Array else TaproomBackdrop.board_lines(), S)
		var surf: float = -1.0 if PostPhoto.is_shot(p) else float((PostPhoto.BACKDROPS.get(bd, PostPhoto.BACKDROPS["plain"]) as Dictionary)["surface"])
		for w: String in view._subject_order():
			var it: Dictionary = PostPhoto.element(p, w)
			_shadow(it, surf)
			if str(it.get("kind", "glass")) == "package":
				_package(it)
			else:
				_glass(it)

	# ── small helpers ──
	func _c(c: Color) -> Color:          # a base colour lit by the time of day's ambient
		return Color(c.r * amb.r, c.g * amb.g, c.b * amb.b, c.a)

	func _vgrad(y0: float, y1: float, c0: Color, c1: Color) -> void:
		draw_polygon(PackedVector2Array([Vector2(0, y0 * S), Vector2(S, y0 * S), Vector2(S, y1 * S), Vector2(0, y1 * S)]),
			PackedColorArray([c0, c0, c1, c1]))

	func _ridge(rng: RandomNumberGenerator, base_y: float, lo: float, hi: float, n: int, col: Color, jag: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		pts.append(Vector2(0, base_y * S))
		var x: float = 0.0
		var step: float = 1.0 / float(n)
		while x <= 1.0001:
			var y: float = rng.randf_range(lo, hi)
			pts.append(Vector2(x * S, y * S))
			if jag > 0.0:
				pts.append(Vector2((x + step * 0.5) * S, (y + rng.randf_range(0.0, jag)) * S))
			x += step
		pts.append(Vector2(S, base_y * S))
		draw_colored_polygon(pts, col)
		return pts

	func _sky(horizon: float) -> void:
		var night: bool = str(view.photo.get("time", "")) == "night"
		_vgrad(0.0, horizon, t["sky_top"], t["sky_bot"])
		var sx: float = (0.22 if sun_left else 0.78) * S
		var sy: float = float(t["sun_y"]) * S
		var sc: Color = t["sun"]
		if night:
			var rng := RandomNumberGenerator.new()
			rng.seed = 77
			for i in 70:
				var p := Vector2(rng.randf() * S, rng.randf() * horizon * S * 0.9)
				draw_circle(p, rng.randf_range(0.6, 1.8) * S / 720.0, Color(1, 1, 0.95, rng.randf_range(0.4, 0.95)))
			_glow(Vector2(sx, sy), S * 0.16, Color(sc, 0.35))
			draw_circle(Vector2(sx, sy), S * 0.035, sc)
			draw_circle(Vector2(sx + S * 0.012, sy - S * 0.006), S * 0.03, Color(t["sky_top"] as Color, 0.9))
		else:
			if sy < horizon * S:
				_glow(Vector2(sx, sy), S * 0.42, Color(sc, 0.55))
				_glow(Vector2(sx, sy), S * 0.12, Color(sc.lightened(0.3), 0.8))
				draw_circle(Vector2(sx, sy), S * 0.045, Color(sc.lightened(0.4), 1.0))
			# a few soft clouds — flat-bottomed puffs, lit from the sun's side
			var rng2 := RandomNumberGenerator.new()
			rng2.seed = 31
			for i in 4:
				var cx: float = rng2.randf_range(0.05, 0.95) * S
				var cy: float = rng2.randf_range(0.06, horizon * 0.6) * S
				var cw: float = rng2.randf_range(0.10, 0.18) * S
				var lit: Color = Color(1, 1, 1, 0.70).lerp(Color(sc, 0.75), 0.35)
				var shade: Color = lit.darkened(0.18)
				_ellipse_fill(Vector2(cx, cy), cw * 0.5, cw * 0.11, shade)
				_ellipse_fill(Vector2(cx - cw * 0.18, cy - cw * 0.07), cw * 0.22, cw * 0.14, lit)
				_ellipse_fill(Vector2(cx + cw * 0.12, cy - cw * 0.10), cw * 0.20, cw * 0.17, lit)
				_ellipse_fill(Vector2(cx + cw * 0.32, cy - cw * 0.03), cw * 0.14, cw * 0.09, lit)

	## Soft radial glow (one gradient sprite — no banding rings).
	static var _glow_tex: GradientTexture2D = null
	func _glow(c: Vector2, r: float, col: Color) -> void:
		if _glow_tex == null:
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 1))
			g.set_color(1, Color(1, 1, 1, 0))
			g.add_point(0.35, Color(1, 1, 1, 0.45))
			_glow_tex = GradientTexture2D.new()
			_glow_tex.gradient = g
			_glow_tex.fill = GradientTexture2D.FILL_RADIAL
			_glow_tex.fill_from = Vector2(0.5, 0.5)
			_glow_tex.fill_to = Vector2(1.0, 0.5)
			_glow_tex.width = 128
			_glow_tex.height = 128
		draw_texture_rect(_glow_tex, Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

	func _ellipse_fill(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 28:
			var a: float = TAU * float(i) / 28.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

	# ── places ──
	func _bg_mountain() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		_sky(0.66)
		var haze: Color = (t["sky_bot"] as Color).lerp(Color(0.55, 0.62, 0.75), 0.5)
		var far: PackedVector2Array = _ridge(rng, 0.66, 0.30, 0.42, 5, _c(haze), 0.08)
		# snow on the far peaks — follows the real slopes down from each summit
		for i in range(2, far.size() - 2):
			var pk: Vector2 = far[i]
			if pk.y < 0.37 * S and pk.y < far[i - 1].y and pk.y < far[i + 1].y:
				var a: Vector2 = pk.lerp(far[i - 1], 0.35)
				var b: Vector2 = pk.lerp(far[i + 1], 0.35)
				var m: Vector2 = (a + b) * 0.5 + Vector2(0, -S * 0.006)
				draw_colored_polygon(PackedVector2Array([pk, b, m.lerp(b, 0.5) + Vector2(0, S * 0.012), m, m.lerp(a, 0.5) + Vector2(0, S * 0.01), a]),
					_c(Color(0.95, 0.96, 1.0, 0.92)))
		_ridge(rng, 0.70, 0.44, 0.52, 7, _c(Color(0.30, 0.40, 0.42)), 0.05)
		_vgrad(0.60, 0.86, _c(Color(0.30, 0.48, 0.28)), _c(Color(0.22, 0.38, 0.20)))
		for i in 26:
			var x: float = rng.randf() * S
			var y: float = rng.randf_range(0.58, 0.74) * S
			var h: float = rng.randf_range(0.05, 0.10) * S
			var c: Color = _c(Color(0.10, 0.24, 0.16).lerp(Color(0.16, 0.30, 0.18), rng.randf()))
			for k in 3:
				var ky: float = y - h * (0.30 * k)
				var kw: float = h * (0.36 - 0.08 * k)
				draw_colored_polygon(PackedVector2Array([Vector2(x - kw, ky), Vector2(x + kw, ky), Vector2(x, ky - h * 0.55)]), c)
		_rock_ledge(0.82)

	func _bg_river() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 23
		_sky(0.48)
		_ridge(rng, 0.50, 0.36, 0.42, 6, _c((t["sky_bot"] as Color).lerp(Color(0.45, 0.55, 0.62), 0.6)), 0.03)
		# far tree line
		for i in 40:
			var x: float = rng.randf() * S
			var r: float = rng.randf_range(0.025, 0.05) * S
			draw_circle(Vector2(x, 0.47 * S - r * 0.4), r, _c(Color(0.16, 0.32, 0.20).lerp(Color(0.24, 0.40, 0.22), rng.randf())))
		_vgrad(0.47, 0.52, _c(Color(0.30, 0.42, 0.24)), _c(Color(0.26, 0.36, 0.22)))
		# water: reflects the sky, darker toward us
		var wt: Color = (t["sky_bot"] as Color).lerp(Color(0.20, 0.40, 0.48), 0.45)
		var wb: Color = (t["sky_top"] as Color).lerp(Color(0.08, 0.20, 0.26), 0.65)
		_vgrad(0.52, 1.0, _c(wt), _c(wb))
		# sun glitter path
		var sx: float = (0.22 if sun_left else 0.78) * S
		var sc: Color = t["sun"]
		for i in 60:
			var y: float = rng.randf_range(0.53, 0.95)
			var spread: float = (y - 0.5) * 0.35 * S
			var x: float = sx + rng.randf_range(-spread, spread)
			var w: float = rng.randf_range(0.01, 0.04) * S
			draw_line(Vector2(x - w, y * S), Vector2(x + w, y * S), Color(sc, rng.randf_range(0.25, 0.7)), maxf(1.0, S / 500.0))
		for i in 40:
			var y2: float = rng.randf_range(0.54, 0.98)
			var x2: float = rng.randf() * S
			var w2: float = rng.randf_range(0.02, 0.07) * S
			draw_line(Vector2(x2 - w2, y2 * S), Vector2(x2 + w2, y2 * S), Color(1, 1, 1, 0.12), maxf(1.0, S / 600.0))
		# reeds at the edges
		for i in 26:
			var left: bool = i % 2 == 0
			var bx: float = (rng.randf_range(0.0, 0.12) if left else rng.randf_range(0.88, 1.0)) * S
			var by: float = rng.randf_range(0.80, 1.0) * S
			var lean: float = rng.randf_range(-0.03, 0.03) * S
			draw_line(Vector2(bx, by), Vector2(bx + lean, by - rng.randf_range(0.10, 0.22) * S), _c(Color(0.32, 0.46, 0.20)), maxf(2.0, S / 260.0))
		_rock_ledge(0.84)

	func _bg_meadow() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 37
		_sky(0.60)
		_hills(rng, 0.58, 0.48, _c((t["sky_bot"] as Color).lerp(Color(0.48, 0.58, 0.48), 0.6)))
		_hills(rng, 0.66, 0.54, _c(Color(0.42, 0.58, 0.30)))
		_vgrad(0.62, 1.0, _c(Color(0.46, 0.66, 0.30)), _c(Color(0.30, 0.48, 0.20)))
		var flowers: Array[Color] = [Color(0.98, 0.85, 0.25), Color(0.95, 0.45, 0.55), Color(0.98, 0.98, 0.95), Color(0.62, 0.55, 0.95)]
		for i in 140:
			var y: float = rng.randf_range(0.64, 0.98)
			var x: float = rng.randf() * S
			draw_circle(Vector2(x, y * S), (0.002 + 0.006 * (y - 0.6)) * S, _c(flowers[rng.randi() % flowers.size()]))
		# the picnic-table top the beer stands on
		_planks(0.83, Color(0.62, 0.44, 0.28))

	func _hills(rng: RandomNumberGenerator, base_y: float, top: float, col: Color) -> void:
		var pts := PackedVector2Array()
		pts.append(Vector2(0, base_y * S + S * 0.2))
		var ph: float = rng.randf() * TAU
		var fq: float = rng.randf_range(1.5, 3.0)
		for i in 41:
			var x: float = float(i) / 40.0
			pts.append(Vector2(x * S, (top + 0.04 * sin(ph + x * TAU * fq * 0.5)) * S))
		pts.append(Vector2(S, base_y * S + S * 0.2))
		draw_colored_polygon(pts, col)

	func _bg_bar() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 41
		_vgrad(0.0, 0.78, _c(Color(0.22, 0.14, 0.10)), _c(Color(0.30, 0.19, 0.12)))
		# back-bar shelves with bottles
		for shelf_y: float in [0.30, 0.56]:
			draw_rect(Rect2(0, shelf_y * S, S, S * 0.018), _c(Color(0.45, 0.30, 0.18)))
			var x: float = rng.randf_range(0.0, 0.03)
			while x < 1.0:
				var bw: float = rng.randf_range(0.025, 0.04)
				var bh: float = rng.randf_range(0.10, 0.16)
				var bc: Color = [Color(0.35, 0.20, 0.08), Color(0.15, 0.35, 0.18), Color(0.55, 0.40, 0.15), Color(0.25, 0.25, 0.30)][rng.randi() % 4]
				var bx: float = x * S
				var by: float = shelf_y * S
				draw_rect(Rect2(bx, by - bh * S * 0.65, bw * S, bh * S * 0.65), _c(bc))
				draw_rect(Rect2(bx + bw * S * 0.32, by - bh * S, bw * S * 0.36, bh * S * 0.36), _c(bc))
				draw_rect(Rect2(bx + bw * S * 0.12, by - bh * S * 0.5, bw * S * 0.18, bh * S * 0.35), Color(1, 1, 1, 0.12))
				x += bw + rng.randf_range(0.01, 0.03)
		_bokeh(rng, 0.0, 0.70, 22)
		_wood_counter(0.78, Color(0.40, 0.24, 0.13))

	func _bg_taproom() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 53
		# brick wall
		_vgrad(0.0, 0.80, _c(Color(0.52, 0.27, 0.20)), _c(Color(0.42, 0.22, 0.17)))
		var bh: float = 0.045
		var row: int = 0
		var y: float = 0.0
		while y < 0.80:
			var off: float = 0.0 if row % 2 == 0 else 0.06
			var x: float = -off
			while x < 1.0:
				var c: Color = Color(0.55, 0.29, 0.21).lerp(Color(0.62, 0.36, 0.25), rng.randf())
				draw_rect(Rect2(x * S + 2, y * S + 2, 0.12 * S - 4, bh * S - 4), _c(c))
				x += 0.12
			y += bh
			row += 1
		# a window — shows the actual sky at that time of day
		var wr := Rect2(0.62 * S, 0.10 * S, 0.30 * S, 0.40 * S)
		draw_rect(wr.grow(S * 0.012), _c(Color(0.20, 0.16, 0.12)))
		var top: Color = t["sky_top"]
		var bot: Color = t["sky_bot"]
		draw_polygon(PackedVector2Array([wr.position, Vector2(wr.end.x, wr.position.y), wr.end, Vector2(wr.position.x, wr.end.y)]),
			PackedColorArray([top, top, bot, bot]))
		draw_line(Vector2(wr.get_center().x, wr.position.y), Vector2(wr.get_center().x, wr.end.y), _c(Color(0.20, 0.16, 0.12)), S * 0.01)
		draw_line(Vector2(wr.position.x, wr.get_center().y), Vector2(wr.end.x, wr.get_center().y), _c(Color(0.20, 0.16, 0.12)), S * 0.01)
		# chalkboard
		var cb := Rect2(0.08 * S, 0.14 * S, 0.34 * S, 0.30 * S)
		draw_rect(cb.grow(S * 0.012), _c(Color(0.45, 0.30, 0.18)))
		draw_rect(cb, _c(Color(0.13, 0.16, 0.14)))
		for i in 5:
			var ly: float = cb.position.y + cb.size.y * (0.2 + 0.16 * i)
			var lw: float = cb.size.x * rng.randf_range(0.45, 0.8)
			draw_line(Vector2(cb.position.x + cb.size.x * 0.1, ly), Vector2(cb.position.x + cb.size.x * 0.1 + lw, ly), Color(0.9, 0.9, 0.85, 0.55), maxf(1.5, S / 360.0))
		# string lights along the top
		var night_ish: bool = str(view.photo.get("time", "")) in ["dusk", "night"]
		for i in 12:
			var bx: float = (float(i) + 0.5) / 12.0 * S
			var by: float = (0.04 + 0.025 * sin(float(i) * 1.3)) * S
			var glow: float = 0.22 if night_ish else 0.08
			_glow(Vector2(bx, by), S * 0.06, Color(1.0, 0.85, 0.55, glow * 2.5))
			draw_circle(Vector2(bx, by), S * 0.008, Color(1.0, 0.92, 0.70))
		_planks(0.80, Color(0.66, 0.50, 0.32))

	func _bokeh(rng: RandomNumberGenerator, y0: float, y1: float, n: int) -> void:
		var night_ish: bool = str(view.photo.get("time", "")) in ["dusk", "night"]
		var a: float = 0.22 if night_ish else 0.10
		for i in n:
			var p := Vector2(rng.randf() * S, rng.randf_range(y0, y1) * S)
			var r: float = rng.randf_range(0.02, 0.05) * S
			var c: Color = [Color(1.0, 0.78, 0.40), Color(1.0, 0.60, 0.35), Color(0.95, 0.90, 0.70)][rng.randi() % 3]
			draw_circle(p, r, Color(c, a))
			draw_circle(p, r * 0.75, Color(c, a * 0.6))

	func _rock_ledge(top: float) -> void:
		var pts := PackedVector2Array([Vector2(-S * 0.05, S * 1.05), Vector2(-S * 0.05, (top + 0.03) * S),
			Vector2(0.08 * S, (top - 0.005) * S), Vector2(0.50 * S, (top - 0.012) * S), Vector2(0.92 * S, (top - 0.004) * S),
			Vector2(S * 1.05, (top + 0.04) * S), Vector2(S * 1.05, S * 1.05)])
		draw_colored_polygon(pts, _c(Color(0.46, 0.43, 0.40)))
		_vgrad(top + 0.03, 1.0, _c(Color(0.42, 0.39, 0.36, 0.0)), _c(Color(0.22, 0.20, 0.19, 0.9)))
		draw_polyline(PackedVector2Array([pts[1], pts[2], pts[3], pts[4], pts[5]]), _c(Color(0.70, 0.67, 0.62)), maxf(2.0, S / 240.0))
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in 18:
			var p := Vector2(rng.randf() * S, rng.randf_range(top + 0.04, 0.98) * S)
			draw_line(p, p + Vector2(rng.randf_range(0.02, 0.07) * S, rng.randf_range(-0.01, 0.01) * S), _c(Color(0.30, 0.28, 0.26, 0.6)), maxf(1.0, S / 500.0))

	func _planks(top: float, wood: Color) -> void:
		_vgrad(top, 1.0, _c(wood.lightened(0.08)), _c(wood.darkened(0.35)))
		var n: int = 4
		for i in range(1, n):
			var y: float = (top + (1.0 - top) * float(i) / float(n)) * S
			draw_line(Vector2(0, y), Vector2(S, y), _c(wood.darkened(0.5)), maxf(1.5, S / 360.0))
		var rng := RandomNumberGenerator.new()
		rng.seed = 9
		for i in 30:
			var y2: float = rng.randf_range(top + 0.01, 0.99) * S
			var x2: float = rng.randf() * S
			draw_line(Vector2(x2, y2), Vector2(x2 + rng.randf_range(0.05, 0.2) * S, y2 + rng.randf_range(-0.004, 0.004) * S), _c(Color(wood.darkened(0.25), 0.5)), maxf(1.0, S / 600.0))
		draw_line(Vector2(0, top * S), Vector2(S, top * S), _c(wood.lightened(0.35)), maxf(2.0, S / 280.0))

	func _wood_counter(top: float, wood: Color) -> void:
		_vgrad(top, 0.90, _c(wood.lightened(0.15)), _c(wood))
		draw_line(Vector2(0, top * S), Vector2(S, top * S), _c(wood.lightened(0.45)), maxf(2.0, S / 280.0))
		_vgrad(0.90, 1.0, _c(wood.darkened(0.45)), _c(wood.darkened(0.65)))
		draw_line(Vector2(0, 0.90 * S), Vector2(S, 0.90 * S), _c(wood.lightened(0.25)), maxf(1.5, S / 360.0))

	# ── the subjects ──
	func _shadow(it: Dictionary, surf: float) -> void:
		var r: Rect2 = PostPhoto.item_rect(it)
		var base := Vector2(r.get_center().x * S, r.end.y * S)
		var hw: float = r.size.x * S * 0.5
		var floating: bool = surf >= 0.0 and r.end.y < surf - 0.06
		var a: float = 0.18 if floating else 0.42
		# contact shadow
		_ellipse(base + Vector2(0, S * 0.004), hw * 1.05, hw * 0.16, Color(0, 0, 0, a))
		# cast shadow, away from the sun, longer when the sun is low
		var L: float = float(t.get("shadow", 1.0)) * r.size.y * S * 0.45
		if L > 1.0 and not floating:
			var dir: float = 1.0 if sun_left else -1.0
			var pts := PackedVector2Array([base + Vector2(-hw * 0.8, 0), base + Vector2(hw * 0.8, 0),
				base + Vector2(hw * 0.6 + dir * L, -hw * 0.10), base + Vector2(-hw * 0.6 + dir * L, -hw * 0.10)])
			var c0 := Color(0, 0, 0, 0.30)
			var c1 := Color(0, 0, 0, 0.0)
			draw_polygon(pts, PackedColorArray([c0, c0, c1, c1]))

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 24:
			var a: float = TAU * float(i) / 24.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_colored_polygon(pts, col)

	## A poured pint: a standard glass (its Blender sprite over the beer) or one the
	## player blew (their outline, colour dip and embossed logo, drawn here).
	func _glass(it: Dictionary) -> void:
		var gid: String = str(it.get("glass_id", "shaker_pint"))
		var design: Dictionary = PostPhoto.blown_design(gid)
		var key: String = PostPhoto.base_glass(gid)
		var r: Rect2 = PostPhoto.item_rect(it)
		var rr := Rect2(r.position * S, r.size * S)
		var tex: Texture2D = null
		var meta: Dictionary = {}
		var bx: float
		var by: float
		var ch: float
		var wall: float
		if not design.is_empty():
			bx = rr.get_center().x
			ch = rr.size.y * (0.93 if bool(design.get("has_foot", false)) else 0.97)
			by = rr.end.y - rr.size.y * (0.06 if bool(design.get("has_foot", false)) else 0.02)
			wall = rr.size.y * 0.016
		else:
			tex = GlassProfiles.sprite(key)
			meta = GlassProfiles.sprite_meta(key)
			if tex == null or meta.is_empty():
				draw_rect(rr, Color(0.9, 0.95, 1.0, 0.3))
				return
			var k: float = rr.size.y / maxf(1.0, float(meta.get("h", 424)))
			bx = rr.position.x + float(meta.get("base_x", 123)) * k
			by = rr.position.y + float(meta.get("base_y", 392)) * k
			ch = float(meta.get("cavity_h", 370)) * k
			wall = float(meta.get("wall_px", 7)) * k
		var half := func(f: float) -> float:
			return PostPhoto.blown_half_width(design, f) if not design.is_empty() else GlassProfiles.half_width_at(key, f)
		var srm: float = float((it.get("beer", {}) as Dictionary).get("srm", 6.0))
		var beer: Color = _c(BarPintRail._srm_to_color(srm))
		var lvl: float = 0.80
		var head: float = 0.12
		var lit_l: float = 0.18 if sun_left else -0.10
		var steps: int = 32
		for i in steps:
			var f0: float = lvl * float(i) / float(steps)
			var f1: float = lvl * float(i + 1) / float(steps)
			var w0: float = maxf(0.0, float(half.call(f0)) * ch - wall)
			var w1: float = maxf(0.0, float(half.call(f1)) * ch - wall)
			var y0: float = by - f0 * ch
			var y1: float = by - f1 * ch
			var edge_l: Color = beer.darkened(0.30 - lit_l)
			var edge_r: Color = beer.darkened(0.30 + lit_l)
			var mid: Color = beer.lightened(0.12)
			draw_polygon(PackedVector2Array([Vector2(bx - w0, y0), Vector2(bx, y0), Vector2(bx, y1), Vector2(bx - w1, y1)]),
				PackedColorArray([edge_l, mid, mid, edge_l]))
			draw_polygon(PackedVector2Array([Vector2(bx, y0), Vector2(bx + w0, y0), Vector2(bx + w1, y1), Vector2(bx, y1)]),
				PackedColorArray([mid, edge_r, edge_r, mid]))
		# bubbles
		var rng := RandomNumberGenerator.new()
		rng.seed = 3 + int(absf(float(it.get("x", 0.5))) * 1000.0)
		for i in 22:
			var f: float = rng.randf_range(0.05, lvl - 0.02)
			var hw: float = float(half.call(f)) * ch - wall
			draw_circle(Vector2(bx + rng.randf_range(-hw * 0.8, hw * 0.8), by - f * ch), maxf(0.8, ch * 0.006), Color(1, 1, 0.9, 0.35))
		# the head
		var foam := _c(Color(0.98, 0.95, 0.87))
		var fpts := PackedVector2Array()
		var fsteps: int = 10
		for i in fsteps + 1:
			var f2: float = lvl + head * float(i) / float(fsteps)
			fpts.append(Vector2(bx - maxf(0.0, float(half.call(minf(f2, 1.0))) * ch - wall), by - f2 * ch))
		var top_w: float = maxf(0.0, float(half.call(minf(lvl + head, 1.0))) * ch - wall)
		for i in 9:
			var a: float = PI * float(i) / 8.0
			fpts.append(Vector2(bx - cos(a) * top_w, by - (lvl + head) * ch - sin(a) * ch * 0.025))
		for i in range(fsteps, -1, -1):
			var f3: float = lvl + head * float(i) / float(fsteps)
			fpts.append(Vector2(bx + maxf(0.0, float(half.call(minf(f3, 1.0))) * ch - wall), by - f3 * ch))
		draw_colored_polygon(fpts, foam)
		var fl: float = by - lvl * ch
		draw_line(Vector2(bx - top_w, fl), Vector2(bx + top_w, fl), Color(foam.darkened(0.12), 0.8), maxf(1.0, ch * 0.01))
		for i in 14:
			var ff: float = rng.randf_range(lvl + 0.01, lvl + head - 0.01)
			var fw: float = float(half.call(ff)) * ch - wall
			draw_circle(Vector2(bx + rng.randf_range(-fw * 0.85, fw * 0.85), by - ff * ch), maxf(0.8, ch * 0.007), foam.darkened(0.10))
		# the glass itself over the beer (reflections, rim, foot)
		if design.is_empty():
			draw_texture_rect(tex, rr, false, Color(_c(Color.WHITE), 0.92))
		else:
			_blown_body(gid, design, bx, by, ch, half)
		# sun-side glint
		var gx: float = bx + (-0.55 if sun_left else 0.55) * maxf(1.0, float(half.call(0.5)) * ch)
		draw_line(Vector2(gx, by - ch * 0.15), Vector2(gx, by - ch * 0.70), Color(1, 1, 1, 0.35), maxf(1.5, ch * 0.02))

	## The player's own blown glass: clear walls on their outline, the colour dip
	## (feather / streak / speckle) and the brewery logo pressed into the glass.
	func _blown_body(gid: String, design: Dictionary, bx: float, by: float, ch: float, half: Callable) -> void:
		var n: int = 28
		var right := PackedVector2Array()
		for i in n + 1:
			var f: float = float(i) / float(n)
			right.append(Vector2(bx + float(half.call(f)) * ch, by - f * ch))
		var outline := PackedVector2Array()
		for i in range(n, -1, -1):
			outline.append(right[i])
		for i in n + 1:
			outline.append(Vector2(2.0 * bx - right[i].x, right[i].y))
		# colour dip
		var sk: Node = PostPhoto._skill()
		var col: Dictionary = sk.call("get_colorant", PostPhoto.base_glass(gid)) if sk != null else {}
		var tint: Color = GlassBlowingMinigame.COLORANT_COLORS.get(str(col.get("metal", "")), Color(0, 0, 0, 0))
		var pattern: String = str(col.get("pattern", ""))
		var glass_c := Color(0.92, 0.97, 1.0, 0.10)
		if tint.a > 0.0 and pattern != "speckle" and pattern != "streak":
			# feather: colour pooled at the base, clear at the rim
			for i in n:
				var f0: float = float(i) / float(n)
				var f1: float = float(i + 1) / float(n)
				var a0: float = 0.70 * pow(1.0 - f0, 0.7)
				var a1: float = 0.70 * pow(1.0 - f1, 0.7)
				var ca := Color(tint, a0)
				var cb := Color(tint, a1)
				var w0: float = float(half.call(f0)) * ch
				var w1: float = float(half.call(f1)) * ch
				draw_polygon(PackedVector2Array([Vector2(bx - w0, by - f0 * ch), Vector2(bx + w0, by - f0 * ch),
					Vector2(bx + w1, by - f1 * ch), Vector2(bx - w1, by - f1 * ch)]), PackedColorArray([ca, ca, cb, cb]))
		else:
			draw_colored_polygon(outline, glass_c)
		if tint.a > 0.0 and (pattern == "streak" or pattern == "speckle"):
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(gid)
			if pattern == "streak":
				for s in 7:
					var fx: float = rng.randf_range(-0.8, 0.8)
					var pts := PackedVector2Array()
					for i in 12:
						var f: float = float(i) / 11.0
						pts.append(Vector2(bx + fx * float(half.call(f)) * ch + sin(f * 5.0 + s) * ch * 0.01, by - f * ch))
					draw_polyline(pts, Color(tint, 0.45), maxf(1.5, ch * 0.025))
			else:
				for i in 70:
					var f: float = rng.randf_range(0.02, 0.98)
					var hw: float = float(half.call(f)) * ch
					draw_circle(Vector2(bx + rng.randf_range(-hw, hw) * 0.95, by - f * ch), maxf(0.8, ch * rng.randf_range(0.006, 0.014)), Color(tint, 0.6))
		# the brewery logo, embossed
		var etch: Dictionary = sk.call("get_etch", PostPhoto.base_glass(gid)) if sk != null else {}
		if PostPhotoView._logo_tex != null and str(etch.get("mode", "embossed")) != "none":
			var lw: float = float(half.call(0.42)) * ch * 1.15
			var ls: Vector2 = PostPhotoView._logo_tex.get_size()
			var lh: float = lw * ls.y / maxf(1.0, ls.x)
			draw_texture_rect(PostPhotoView._logo_tex, Rect2(bx - lw * 0.5, by - 0.42 * ch - lh * 0.5, lw, lh), false, Color(1, 1, 1, 0.85))
		# walls + rim + base
		var edge := Color(0.95, 0.98, 1.0, 0.75)
		var lw2: float = maxf(1.5, ch * 0.014)
		var left := PackedVector2Array()
		for p2 in right:
			left.append(Vector2(2.0 * bx - p2.x, p2.y))
		draw_polyline(right, edge, lw2, true)
		draw_polyline(left, edge, lw2, true)
		var rim_w: float = float(half.call(1.0)) * ch
		_ellipse_line(Vector2(bx, by - ch), rim_w, ch * 0.03, edge, lw2)
		var base_w: float = float(half.call(0.0)) * ch
		draw_line(Vector2(bx - base_w, by), Vector2(bx + base_w, by), Color(0.95, 0.98, 1.0, 0.9), maxf(2.0, ch * 0.03))
		if bool(design.get("has_foot", false)):
			var fw: float = maxf(base_w * 1.6, ch * 0.18)
			draw_line(Vector2(bx, by), Vector2(bx, by + ch * 0.05), edge, maxf(2.0, ch * 0.03))
			_ellipse_line(Vector2(bx, by + ch * 0.055), fw, ch * 0.015, edge, lw2)
		if tint.a > 0.0:
			draw_polyline(right, Color(tint, 0.5), lw2 * 0.6, true)
			draw_polyline(left, Color(tint, 0.5), lw2 * 0.6, true)

	func _ellipse_line(c: Vector2, rx: float, ry: float, col: Color, w: float) -> void:
		var pts := PackedVector2Array()
		for i in 25:
			var a: float = TAU * float(i) / 24.0
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		draw_polyline(pts, col, w, true)

	func _package(it: Dictionary) -> void:
		var r: Rect2 = PostPhoto.item_rect(it)
		var rr := Rect2(r.position * S, r.size * S)
		var tex: Texture2D = view.pkg_tex(it)
		if tex == null:
			# placeholder while the label renders
			draw_rect(rr, _c(Color(0.75, 0.76, 0.78)))
			return
		draw_texture_rect(tex, rr, false, _c(Color.WHITE))
		# sun-side sheen
		var w: float = rr.size.x * 0.18
		var x0: float = rr.position.x + (rr.size.x * 0.12 if sun_left else rr.size.x * 0.70)
		var y0: float = rr.position.y + rr.size.y * (0.45 if str((it.get("beer", {}) as Dictionary).get("package_kind", "")) == "bottle" else 0.10)
		var y1: float = rr.end.y - rr.size.y * 0.06
		var c0 := Color(1, 1, 1, 0.0)
		var c1 := Color(1, 1, 1, 0.16)
		draw_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(x0 + w, y0), Vector2(x0 + w, y1), Vector2(x0, y1)]),
			PackedColorArray([c0, c1, c1, c0]))


# ══════════════════════════════════════════════════════════════════════════════
# Caption + selection (on top, un-graded)
# ══════════════════════════════════════════════════════════════════════════════
class _Overlay:
	extends Control
	var view: PostPhotoView

	func _draw() -> void:
		var p: Dictionary = view.photo
		if p.is_empty():
			return
		var k: float = size.x / PostPhoto.FRAME_PX
		var cap: Dictionary = p.get("caption", {})
		var txt: String = str(cap.get("text", ""))
		if txt.strip_edges() != "":
			var font: Font = LiveryFontLibrary.get_font_weighted(str(cap.get("font", "sans")), float(cap.get("bold", 0.0)))
			var px: int = maxi(6, int(float(cap.get("size", 64.0)) * k))
			var col := Color(str(cap.get("color", "#ffffff")))
			var lines: PackedStringArray = txt.split("\n")
			var lh: float = font.get_height(px)
			var cx: float = float(cap.get("x", 0.5)) * size.x
			var y: float = float(cap.get("y", 0.15)) * size.y - lh * float(lines.size()) * 0.5 + font.get_ascent(px)
			var shadow: bool = bool(cap.get("shadow", false))
			for ln in lines:
				var w: float = font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
				var pos := Vector2(cx - w * 0.5, y)
				if shadow:
					var sc := Color(0, 0, 0, 0.55) if col.get_luminance() > 0.45 else Color(1, 1, 1, 0.55)
					draw_string(font, pos + Vector2(2.5, 3.0) * maxf(1.0, px / 28.0), ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px, sc)
					draw_string_outline(font, pos, ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px, maxi(2, int(px * 0.10)), Color(sc, 0.45))
				draw_string(font, pos, ln, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
				y += lh
		if view.editable and view.selected != "":
			var r: Rect2
			if view.selected == "caption":
				r = PostPhoto.caption_rect(p).grow(0.01)
			else:
				r = PostPhoto.subject_rect(p, view.selected)
			var rr := Rect2(r.position * size, r.size * size)
			var gold := Color(1.0, 0.80, 0.25, 0.95)
			_dash_rect(rr, gold)
			for c: Vector2 in [rr.position, Vector2(rr.end.x, rr.position.y), rr.end, Vector2(rr.position.x, rr.end.y)]:
				draw_rect(Rect2(c - Vector2(4, 4), Vector2(8, 8)), gold)

	func _dash_rect(r: Rect2, col: Color) -> void:
		var corners: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for i in 4:
			draw_dashed_line(corners[i], corners[(i + 1) % 4], col, 2.0, 7.0)
