extends Node2D
## Lightweight procedural brewery life: steam, foam, lanterns, mats, bursts.

const GOLD := Color("F2CF7E")
const CHALK := Color("FBF5F0")
const PEACH := Color("F5B5A8")
const WOOD := Color("8B5A3C")

var kind := "steam"
var tint := GOLD
var caption := ""
var _font: Font
var _t := 0.0
var _bits: Array = []
var _life := 0.0


func setup(fx_kind: String, color: Color = GOLD, text: String = "", font: Font = null) -> void:
	kind = fx_kind
	tint = color
	caption = text
	_font = font
	if kind != "sign":
		z_index = 8
	if kind == "burst" or kind == "puff" or kind == "stars" or kind == "foam" or kind == "notes" or kind == "steam_pop" or kind == "perfect":
		_life = 0.9 if kind == "perfect" else (0.7 if kind == "stars" or kind == "notes" else (0.55 if kind == "burst" or kind == "foam" or kind == "steam_pop" else 0.38))
		for i in 12 if kind == "foam" or kind == "notes" else (10 if kind == "burst" else 5):
			_bits.append([
				randf_range(-10.0, 10.0),
				randf_range(-4.0, 6.0),
				randf_range(-28.0, 28.0),
				randf_range(-46.0, -12.0),
				randf_range(2.0, 4.6),
			])
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	if kind == "burst" or kind == "puff" or kind == "stars" or kind == "foam" or kind == "notes" or kind == "steam_pop" or kind == "perfect":
		_life -= delta
		if _life <= 0.0:
			queue_free()
			return
	queue_redraw()


func _draw() -> void:
	match kind:
		"steam":
			for i in 5:
				var rise := fmod(_t * 0.55 + float(i) * 0.19, 1.0)
				var x := sin(_t * 1.7 + float(i)) * 8.0
				var y := -10.0 - rise * 52.0
				draw_rect(Rect2(x, y, 3, 3), Color(CHALK, 0.55 * (1.0 - rise)), true)
				draw_rect(Rect2(x + 2, y - 2, 2, 2), Color(GOLD, 0.35 * (1.0 - rise)), true)
		"glow":
			var pulse := 0.55 + 0.2 * sin(_t * 3.2)
			draw_circle(Vector2.ZERO, 34.0, Color(tint, 0.10 * pulse))
			draw_circle(Vector2.ZERO, 18.0, Color(tint, 0.16 * pulse))
		"motes":
			for i in 10:
				var drift := fmod(_t * 0.18 + float(i) * 0.13, 1.0)
				var x := -80.0 + float(i) * 18.0 + sin(_t + float(i)) * 10.0
				var y := 40.0 - drift * 90.0
				draw_rect(Rect2(x, y, 2, 2), Color(tint, 0.55 * (1.0 - drift)), true)
		"foam":
			for i in 5:
				var bob := sin(_t * 3.2 + float(i) * 0.9) * 3.0
				var x := -16.0 + float(i) * 8.0
				draw_circle(Vector2(x, -6.0 + bob), 6.0 + sin(_t * 4.0 + i) * 1.2, Color(CHALK, 0.78))
			draw_circle(Vector2(sin(_t * 5.0) * 4.0, -16.0), 3.0, Color(GOLD, 0.7))
		"lantern":
			var flicker := 0.55 + 0.25 * sin(_t * 9.0) + 0.12 * sin(_t * 17.0)
			draw_circle(Vector2.ZERO, 16.0, Color(GOLD, 0.10 * flicker))
			draw_circle(Vector2.ZERO, 7.0, Color(GOLD, 0.55 + flicker * 0.3))
			draw_rect(Rect2(-3, -12, 6, 8), WOOD, true)
		"sign":
			var plate := Rect2(-78, -20, 156, 40)
			draw_rect(plate, GOLD, true)
			draw_rect(plate, Color("8B5A3C"), false, 3.0)
			var font := _font if _font else ThemeDB.fallback_font
			if caption != "":
				var fs := 26
				var ts := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
				var origin := Vector2(-ts.x * 0.5, 10.0)
				draw_string(font, origin + Vector2(1, 1), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("8B5A3C"))
				draw_string(font, origin, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("22303A"))
		"mat":
			var pulse := 0.55 + 0.25 * sin(_t * 3.4)
			draw_rect(Rect2(-28, -10, 56, 20), Color(WOOD, 0.85), true)
			draw_rect(Rect2(-24, -7, 48, 14), Color(GOLD, pulse), false, 2.0)
			draw_colored_polygon(PackedVector2Array([
				Vector2(-8, 0), Vector2(8, 0), Vector2(0, -8),
			]), Color(GOLD, pulse))
		"barrel":
			draw_circle(Vector2(0, 8), 18.0, Color("6B4428"))
			draw_rect(Rect2(-16, -16, 32, 28), Color("8B5A3C"), true)
			draw_rect(Rect2(-16, -4, 32, 4), GOLD, true)
			draw_arc(Vector2.ZERO, 16.0, PI, TAU, 16, Color("5A3824"), 2.0, true)
		"burst":
			var fade := clampf(_life / 0.55, 0.0, 1.0)
			for bit in _bits:
				var p := Vector2(float(bit[0]) + float(bit[2]) * (1.0 - fade), float(bit[1]) + float(bit[3]) * (1.0 - fade))
				var s := maxf(2.0, float(bit[4]) * fade)
				draw_rect(Rect2(p, Vector2(s, s)), Color(tint, fade), true)
				draw_rect(Rect2(p + Vector2(1, -1), Vector2(2, 2)), Color(CHALK, fade), true)
		"puff":
			var fade := clampf(_life / 0.38, 0.0, 1.0)
			for bit in _bits:
				var p := Vector2(float(bit[0]) * (1.2 - fade), float(bit[1]) - (1.0 - fade) * 10.0)
				draw_rect(Rect2(p, Vector2(3, 2)), Color(CHALK, 0.45 * fade), true)
		"stars":
			var fade := clampf(_life / 0.7, 0.0, 1.0)
			for i in 5:
				var ang := _t * 6.0 + float(i) * TAU / 5.0
				var p := Vector2(cos(ang), sin(ang)) * (10.0 + (1.0 - fade) * 16.0)
				draw_rect(Rect2(p, Vector2(4, 4)), Color(GOLD, fade), true)
				draw_rect(Rect2(p + Vector2(1, 1), Vector2(2, 2)), Color(CHALK, fade), true)
		"foam":
			var fade := clampf(_life / 0.55, 0.0, 1.0)
			for bit in _bits:
				var p := Vector2(float(bit[0]) * (1.4 - fade), float(bit[1]) - (1.0 - fade) * 22.0)
				draw_circle(p, maxf(2.0, float(bit[4]) * fade), Color(CHALK, 0.86 * fade))
				draw_circle(p + Vector2(1, -1), 1.6, Color(GOLD, 0.55 * fade))
		"steam_pop":
			var fade := clampf(_life / 0.55, 0.0, 1.0)
			for bit in _bits:
				var p := Vector2(float(bit[0]), float(bit[1]) - (1.0 - fade) * 28.0)
				draw_rect(Rect2(p, Vector2(3, 3)), Color(CHALK, 0.7 * fade), true)
				draw_rect(Rect2(p + Vector2(2, -2), Vector2(2, 2)), Color(Color("E89430"), 0.45 * fade), true)
		"notes":
			var fade := clampf(_life / 0.7, 0.0, 1.0)
			for i in 5:
				var p := Vector2(-16.0 + float(i) * 8.0, -8.0 - (1.0 - fade) * 26.0 - sin(_t * 8.0 + i) * 4.0)
				draw_rect(Rect2(p, Vector2(3, 8)), Color(GOLD, fade), true)
				draw_circle(p + Vector2(1, 8), 3.0, Color(GOLD, fade))
		"perfect":
			var fade := clampf(_life / 0.9, 0.0, 1.0)
			var font := _font if _font else ThemeDB.fallback_font
			var caption_text := caption if caption != "" else "PERFECT!"
			var fs := 22
			var ts := font.get_string_size(caption_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var origin := Vector2(-ts.x * 0.5, -18.0 - (1.0 - fade) * 16.0)
			draw_string(font, origin + Vector2(1, 1), caption_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(WOOD, fade))
			draw_string(font, origin, caption_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(GOLD, fade))
		"beat":
			var pulse := 0.45 + 0.55 * absf(sin(_t * tint.r))
			draw_circle(Vector2.ZERO, 22.0 + pulse * 10.0, Color(GOLD, 0.10 * pulse))
			draw_circle(Vector2.ZERO, 8.0, Color(Color("E89430"), 0.35 + pulse * 0.4))
		_:
			pass
