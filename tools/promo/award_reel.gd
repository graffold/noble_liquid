# award_reel.gd — an Instagram Reel (1080x1920, 30 fps, 28.8 s) of the awards spinning, cut to
# the beat of award_reel_audio.py (100 a minute = 18 frames a beat). Writes frames; `award_reel.sh`
# runs the lot and makes the mp4.
#   godot --path . --resolution 1080x1920 -s res://tools/promo/award_reel.gd -- <out dir> <first> <last>
# Instagram covers the top ~250 px, the bottom ~350 px and a strip on the right: words stay clear.
extends SceneTree

const SHOW := [["Irish FEST", "Won", "Blarney Stoned"], ["OktoFEST", "Won", "Wurst Case Seenario"], ["Czech FEST", "Won", "Czeck is in the Mail"],
	["Xmas FEST", "Won", "War on X-mas"], ["Wood & Barrel-Aged Beer", "Silver", "Midnight Express"]]
const BEAT := 0.6
const EACH := 8                  # beats per prize
const FPS := 30

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var a := OS.get_cmdline_user_args()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for i in 3:
		await process_frame
	var cover := CanvasLayer.new()
	cover.layer = 120
	root.add_child(cover)
	var pic := Reel.new()
	pic.size = Vector2(1080, 1920)
	cover.add_child(pic)
	for w in SHOW:
		var m := Award3D.make(w[0], w[1], w[2], 1)
		m.size = Vector2i(1080, 1350)
		m.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(m)
		pic.models.append(m)
	for f in range(int(a[1]), int(a[2])):
		pic.at(f / float(FPS))
		await RenderingServer.frame_post_draw
		if f == int(a[1]):                         # the very first picture needs a second go
			pic.at(f / float(FPS))
			await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg("%s/f%04d.jpg" % [a[0], f], 0.96)
	print("REEL ok ", a[1], "-", a[2])
	quit()


class Reel extends Control:
	const GLOW := {"Won": Color("#ffc65a"), "Silver": Color("#cfdcf2")}
	const CREAM := Color("#fff1d2")
	var models: Array = []
	var bits: Array = []
	var t := 0.0
	var slab: Font = Award3D.font_with_fallback()

	func _init() -> void:
		var r := RandomNumberGenerator.new()
		r.seed = 5
		for i in 120:
			bits.append([r.randf(), r.randf_range(-1.1, 0.0), r.randf_range(0.2, 0.42), r.randf_range(12, 24), r.randf() * TAU, r.randf_range(-4, 4), i % 5])

	func at(sec: float) -> void:
		t = sec
		var beat := t / BEAT
		var i := int(beat / EACH)
		for k in models.size():
			var m: Award3D = models[k]
			var on := k == i or i >= models.size()
			m.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
			if i < models.size():
				m.angle = turn(fmod(beat, EACH))
			else:
				m.angle = (beat - EACH * i - 1.0 - k * 0.2) * TAU / 7.0
				m.angle = lerpf(-TAU, m.angle, clampf((beat - EACH * i) / (1.0 + k * 0.2), 0, 1)) if beat - EACH * i < 1.0 + k * 0.2 else m.angle
		queue_redraw()

	## Whirl in (beat 1: DING, facing you), drift, turn (beat 4: shimmer, the back), drift, whip out.
	static func turn(b: float) -> float:
		if b < 1.0:
			return -0.14 - TAU * 2.0 * pow(1.0 - b, 2.4)
		if b < 3.0:
			return lerpf(-0.14, 0.16, (b - 1.0) / 2.0)
		if b < 4.0:
			return lerpf(0.16, PI - 0.16, smoothstep(0.0, 1.0, b - 3.0))
		if b < 7.3:
			return PI + lerpf(-0.16, 0.14, (b - 4.0) / 3.3)
		return PI + 0.14 + pow((b - 7.3) / 0.7, 2.0) * PI * 1.2

	static func pop(x: float) -> float:
		var u := clampf(x, 0.0, 1.0) - 1.0
		return 1.0 + 2.7 * u * u * u + 1.7 * u * u

	func _word(s: String, y: float, px: int, c: Color, k := 1.0, room := 940.0) -> void:
		if k <= 0.0:
			return
		var w := slab.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		if w > room:
			px = int(px * room / w)
			w = slab.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_set_transform(Vector2(540, y), 0.0, Vector2(k, k))
		draw_string_outline(slab, Vector2(-w * 0.5, px * 0.36 + 5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 20, Color(0.08, 0.04, 0.02, 0.85))
		draw_string(slab, Vector2(-w * 0.5, px * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _prize(m: Award3D, c: Vector2, h: float) -> void:
		var r := Rect2(c - Vector2(h * 0.4, h * 0.5), Vector2(h * 0.8, h))
		draw_texture_rect(m.get_texture(), Rect2(r.position + Vector2(10, 16), r.size), false, Color(0, 0, 0, 0.35))
		draw_texture_rect(m.get_texture(), r, false)

	func _draw() -> void:
		var beat := t / BEAT
		var i := int(beat / EACH)
		var b := fmod(beat, EACH)
		var end := i >= models.size()
		var glow: Color = GLOW["Won"] if end else GLOW[SHOW[i][1]]
		var c := Vector2(540, 850)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.1, 0.06, 0.045))
		var thump := exp(-fmod(beat, 1.0) * 4.0)                 # everything breathes with the beat
		for k in 14:
			var a := TAU * k / 14.0 + t * 0.16
			draw_polygon(PackedVector2Array([c, c + Vector2.from_angle(a - 0.1) * 1500, c + Vector2.from_angle(a + 0.1) * 1500]),
					PackedColorArray([Color(glow, 0.34 + 0.1 * thump), Color(glow, 0.05), Color(glow, 0.05)]))
		for k in 14:
			draw_circle(c, 640 - k * 40, Color(glow, 0.028 + 0.008 * thump))
		if end:
			for k in models.size():
				var g := pop((b - 0.6 - k * 0.2) / 0.7) if b > 0.6 + k * 0.2 else 0.0
				if g > 0.0:
					_prize(models[k], Vector2(540, 1075) if k == 4 else Vector2(162 + 252 * k, 610), (720.0 if k == 4 else 405.0) * g)
			_confetti()
			_word("NOBLE LIQUID", 330, 128, CREAM, pop(b / 0.7))
			_word("a cozy brewing sandbox", 1445, 64, glow, pop((b - 2.0) / 0.6) if b > 2.0 else 0.0)
		else:
			var s: Array = SHOW[i]
			var cup := AwardArt.is_cup(s[0])
			var ding := maxf(exp(-(b - 1.0) * 5.0) if b >= 1.0 else 0.0, exp(-(b - 4.0) * 5.0) if b >= 4.0 else 0.0)
			var out := 1.0 - pow(clampf((b - 7.5) / 0.5, 0, 1), 2.0)
			for k in 10:                                      # a flash ring on each ding
				var q := (b - (4.0 if b >= 4.0 else 1.0))
				if q >= 0.0 and q < 1.2:
					draw_arc(c, 300 + q * 620 + k * 4, 0, TAU, 72, Color(glow, 0.09 * (1.2 - q)), 6.0)
			_prize(models[i], c + Vector2(0, 5), 1010.0 * pop(b / 0.8) * (1.0 + 0.045 * ding) * lerpf(0.55, 1.0, out))
			_confetti()
			var words := pop((b - 1.0) / 0.5) if b > 1.0 else 0.0
			words *= clampf((8.0 - b) / 0.25, 0, 1)
			_word("SILVER!" if s[1] == "Silver" else "FEST WINNER!", 305, 118, glow, words)
			_word(s[0], 1412, 84, CREAM, words)
			_word(s[2], 1510, 64, glow, (pop((b - 4.0) / 0.5) if b > 4.0 else 0.0) * clampf((8.0 - b) / 0.25, 0, 1))

	func _confetti() -> void:
		for q in bits:
			var y := fposmod(q[1] + q[2] * t * 0.75, 1.15) - 0.05
			draw_set_transform(Vector2((q[0] + sin(t * 1.4 + q[4]) * 0.012) * 1080, y * 1920), q[4] + q[5] * t, Vector2(1.0, 0.35 + 0.65 * absf(cos(t * 3.0 + q[4]))))
			draw_rect(Rect2(-q[3] * 0.5, -q[3] * 0.3, q[3], q[3] * 0.6), AwardWinScreen.Stage.CONFETTI[q[6]])
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
