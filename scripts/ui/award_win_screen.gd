# award_win_screen.gd
# The big moment: one of your beers won a trophy or medal. Shows the prize on its own,
# spinning so you can read the back (Award3D), with turning light rays, confetti and the beer's can / bottle. Several prizes at once
# are shown one at a time, best last.
#
# It opens ON TOP of whatever announced the result (the end-of-day report, or the awards
# at a fest) as that screen's child, so it never holds up the night.
#   AwardWinScreen.celebrate(host_screen)              shows every win not shown yet
#   AwardWinScreen.show_fest(host_screen, fest)        the medal someone else won, and how you did
#   AwardWinScreen.show_cup(host_screen, cup_result)   the trophy you were up for
#   any key, pad button or a click on the button = next, then back to the screen underneath
extends CanvasLayer
class_name AwardWinScreen

signal closed

const RANK := {"Bronze": 0, "Silver": 1, "Won": 2, "Gold": 3}
const GLOW := {"Gold": Color(1.0, 0.78, 0.3), "Silver": Color(0.8, 0.87, 0.97), "Bronze": Color(0.93, 0.6, 0.36), "Won": Color(1.0, 0.72, 0.32)}
const TITLE := {"Gold": "GOLD!", "Silver": "SILVER!", "Bronze": "BRONZE!", "Won": "FEST WINNER!"}
const READY_SEC := 0.6             # ignore presses this long, so nobody skips it by accident

var wins: Array = []
var grand_cup := ""                # the cup this brewery was GRAND WINNER of tonight
var idx := -1
var _age := 0.0
var _stage: Stage
var _title: Label
var _event: Label
var _beer: Label
var _hint: Label
var _next: Button
var _focus_before: Control = null

## Show the wins that haven't been shown yet. Null when there are none.
static func celebrate(host: Node, p_grand_cup := "") -> AwardWinScreen:
	var bs := host.get_node_or_null("/root/BeerStats")
	if bs == null:
		return null
	var rows: Array = bs.take_new_wins()
	if rows.is_empty():
		return null
	rows.sort_custom(func(a, b): return int(RANK.get(a["medal"], 0)) < int(RANK.get(b["medal"], 0)))
	var s := AwardWinScreen.new()
	s.wins = rows
	s.grand_cup = p_grand_cup
	host.add_child(s)
	return s

## The medal goes to somebody else: still worth a good look. Null when you won it, or the
## fest hasn't been judged.
static func show_fest(host: Node, fest: String) -> AwardWinScreen:
	var fh := host.get_node_or_null("/root/FestHosts")
	var lr: Dictionary = fh.last_result.get(fest, {}) if fh else {}
	if lr.is_empty() or str(lr["winner"]) == fh.PLAYER:
		return null
	var place := int(lr["place"])
	var hint := "You didn't enter a beer this year. Next time?"
	if place > 0:
		var medal: String = {2: "Silver", 3: "Bronze"}.get(place, "")
		hint = "%s You came %s of %d with %.1f. The winner had %.1f." % ["Your beer takes %s!" % medal if medal != "" else "So close." if float(lr["score"]) - float(lr["player_q"]) < 2.0 else "Not this year.",
			fh.ordinal(place), int(lr["field_n"]), float(lr["player_q"]), float(lr["score"])]
	return _show_off(host, {"event": fest, "medal": "Won", "beer": str(lr["winner"]), "year": int(lr["year"]),
		"title": "AND THE WINNER IS…", "line": str(lr["winner"]), "hint": hint})

## A CUP you entered without a medal: the gold trophy, and how far off you were.
static func show_cup(host: Node, res: Dictionary) -> AwardWinScreen:
	var rows: Array = res.get("medals", [])
	if rows.is_empty() or rows.any(func(m): return str(m["medal"]) != ""):
		return null
	var best: Dictionary = rows[0]
	for m in rows:
		if float(m["score"]) > float(best["score"]):
			best = m
	var tm := host.get_node_or_null("/root/TimeManager")
	return _show_off(host, {"event": str(res["cup"]), "medal": "Gold", "beer": str(res["cup"]), "year": int(tm.year) if tm else 1,
		"title": "NEXT TIME!", "line": "This is what you were playing for.",
		"hint": "Your best, %s, scored %.1f. Bronze starts at %d." % [best["brand"], float(best["score"]), int(load("res://scripts/beer/cup_tracker.gd").BRONZE)]})

static func _show_off(host: Node, row: Dictionary) -> AwardWinScreen:
	row["art"] = AwardArt.art_id(row["event"], row["medal"])
	if row["art"] == "":
		return null
	var s := AwardWinScreen.new()
	s.wins = [row]
	host.add_child(s)
	return s

func _ready() -> void:
	layer = 106                          # over the clock (100), which sat on the button
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_show(0)
	_take_focus.call_deferred()        # after the screen underneath has set its own

func _take_focus() -> void:
	_focus_before = get_viewport().gui_get_focus_owner()
	_next.grab_focus()

func _build() -> void:
	_stage = Stage.new()
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_stage)
	_title = _label(0.035, 58)
	_event = _label(0.715, 30)
	_beer = _label(0.775, 20)
	_hint = _label(0.822, 15)
	_hint.add_theme_color_override("font_color", Color(0.78, 0.72, 0.6))
	_next = Button.new()
	_next.custom_minimum_size = Vector2(240, 48)
	_next.anchor_left = 0.5
	_next.anchor_right = 0.5
	_next.anchor_top = 0.885
	_next.anchor_bottom = 0.885
	_next.offset_left = -120
	_next.offset_right = 120
	_next.pressed.connect(advance)
	_stage.add_child(_next)

func _label(y: float, px: int) -> Label:
	var l := Label.new()
	l.anchor_right = 1.0
	l.anchor_top = y
	l.anchor_bottom = y
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(l)
	return l

func _show(i: int) -> void:
	idx = i
	_age = 0.0
	var w: Dictionary = wins[i]
	var medal := str(w["medal"])
	var event := str(w["event"])
	_title.text = str(w.get("title", TITLE.get(medal, "WINNER!")))
	_title.add_theme_color_override("font_color", GLOW.get(medal, Color.WHITE))
	_event.text = event + ("   ·   GRAND WINNER" if event == grand_cup else "")
	_beer.text = str(w.get("line", "%s, Year %d" % [w["beer"], int(w["year"])]))
	_hint.text = str(w["hint"]) if w.has("hint") else "This %s is yours! Add it to the label, or hang it in your taproom." % ("trophy" if AwardArt.is_cup(event) else "medal")
	var last := i == wins.size() - 1
	_next.text = "Cheers!" if last else "Next prize  (%d of %d)" % [i + 1, wins.size()]
	_stage.start(AwardArt.texture(str(w["art"])), GLOW.get(medal, Color.WHITE))
	if DisplayServer.get_name() != "headless":
		_stage.set_model(Award3D.make(event, medal, str(w["beer"]), int(w["year"])))
	if not w.has("hint"):
		_load_container(i, str(w["beer"]))

## The beer's own can / bottle stands beside its prize (if it has a label).
func _load_container(i: int, beer: String) -> void:
	var liv := TaproomWallDecor.recipe_livery(beer)
	if liv.is_empty() or DisplayServer.get_name() == "headless":
		return
	var tex: Texture2D = await LiveryLogoLibrary.rasterize_container(liv, 440)
	if is_inside_tree() and idx == i and tex != null:
		_stage.container = tex
		_stage.container_age = 0.0

func advance() -> void:
	if _age < READY_SEC or is_queued_for_deletion():
		return
	if idx < wins.size() - 1:
		_show(idx + 1)
		return
	closed.emit()
	if is_instance_valid(_focus_before) and _focus_before.is_inside_tree():
		_focus_before.grab_focus()
	queue_free()

func _process(dt: float) -> void:
	_age += dt

## Keys and pad buttons all mean "next" here and never reach the screen underneath.
func _input(ev: InputEvent) -> void:
	if ev is InputEventKey or ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()
		if not (ev is InputEventJoypadMotion) and ev.is_pressed() and not ev.is_echo():
			advance()


## The picture: backdrop, light rays, the prize popping in, confetti.
class Stage extends Control:
	const CONFETTI := [Color("f2c14e"), Color("e4572e"), Color("4fa3a5"), Color("fff4d8"), Color("8fb356")]
	var prize: Texture2D = null
	var model: Award3D = null          # the same prize in 3D; without it the flat picture is shown
	var container: Texture2D = null
	var container_age := 0.0
	var glow := Color.WHITE
	var t := 0.0
	var bits: Array = []

	func start(tex: Texture2D, c: Color) -> void:
		prize = tex
		container = null
		glow = c
		t = 0.0
		bits.clear()
		for i in 90:
			bits.append({"x": randf(), "y": randf_range(-1.3, -0.05), "v": randf_range(0.16, 0.34), "s": randf_range(5.0, 11.0),
					"a": randf() * TAU, "w": randf_range(-4.0, 4.0), "c": CONFETTI[i % CONFETTI.size()]})
		queue_redraw()

	func set_model(m: Award3D) -> void:
		if model:
			model.queue_free()
		model = m
		if m:
			add_child(m)
			m.angle = spin(0.0)

	## Whirls in, lands facing you, then keeps turning, slowest at the front and the back so
	## both can be read.
	const WHIRL := 1.5
	const TURN_SEC := 6.5
	static func spin(at: float) -> float:
		if at < WHIRL:
			return -TAU * 2.0 * pow(1.0 - at / WHIRL, 2.6)
		var a := (at - WHIRL) * TAU / TURN_SEC
		return a - 0.4 * sin(2.0 * a)

	func _process(dt: float) -> void:
		t += dt
		if model:
			model.angle = spin(t)
		container_age += dt
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.06, 0.045))
		var c := Vector2(size.x * 0.5, size.y * 0.435)
		var reach := size.length()
		for i in 14:                                   # slow turning rays, fading outwards
			var a := TAU * i / 14.0 + t * 0.08
			draw_polygon(PackedVector2Array([c, c + Vector2.from_angle(a - 0.1) * reach, c + Vector2.from_angle(a + 0.1) * reach]),
					PackedColorArray([Color(glow, 0.3), Color(glow, 0.0), Color(glow, 0.0)]))
		for i in 12:
			draw_circle(c, size.y * (0.36 - i * 0.022), Color(glow, 0.03))
		var pic: Texture2D = model.get_texture() if model else prize
		if pic:
			var k := _pop(t / 0.55)
			var h := size.y * (0.56 if model else 0.52) * k
			var w := h * pic.get_width() / pic.get_height()
			var at := c
			if container:                              # make room: prize left, beer right
				var ease_in := smoothstep(0.0, 0.35, container_age)
				at.x -= size.x * 0.07 * ease_in
				var ch := size.y * 0.36
				var cw := ch * container.get_width() / container.get_height()
				draw_texture_rect(container, Rect2(c.x + size.x * 0.115 - cw * 0.5, c.y + size.y * 0.26 - ch, cw, ch), false, Color(1, 1, 1, ease_in))
			var r := Rect2(at - Vector2(w, h) * 0.5, Vector2(w, h))
			draw_texture_rect(pic, Rect2(r.position + Vector2(5, 8), r.size), false, Color(0, 0, 0, 0.35))
			draw_texture_rect(pic, r, false)
		for b in bits:
			var y: float = b["y"] + b["v"] * t
			if y < -0.05 or y > 1.05:
				continue
			var p := Vector2((b["x"] + sin(t * 1.4 + b["a"]) * 0.012) * size.x, y * size.y)
			draw_set_transform(p, b["a"] + b["w"] * t, Vector2(1.0, 0.35 + 0.65 * absf(cos(t * 3.0 + b["a"]))))
			draw_rect(Rect2(-b["s"] * 0.5, -b["s"] * 0.3, b["s"], b["s"] * 0.6), b["c"])
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## 0 → 1 with a little overshoot.
	static func _pop(x: float) -> float:
		var u := clampf(x, 0.0, 1.0) - 1.0
		return 1.0 + 2.7 * u * u * u + 1.7 * u * u
