# mash_minigame.gd — cook the moonshine mash (MoonshineState).
#
# A thermometer needle you steer through three stages:
#   1. COOK     hold 185–195°F  → the corn / potato starch softens
#   2. CONVERT  hold 145–155°F  → the malt's enzymes turn starch into sugar
#   3. COOL     get under 85°F  → ready for the yeast
# Hold UP / RIGHT (W / D, pad stick or d-pad) to stoke the fire, DOWN / LEFT to
# pour in cold water. The pot drifts toward the room temperature on its own.
# Each hold stage needs HOLD_SEC inside the band; the score is how cleanly you
# held it (time in band ÷ time spent) — it sets how much starch converts.
#   MashMinigame.open(on_done: Callable(score: float))   (cancel → score -1)
class_name MashMinigame
extends CanvasLayer

const STAGES := [
	{"name": "Cook",    "lo": 185.0, "hi": 195.0, "hold": 5.0, "tip": "Stoke the fire — get the mash up near boiling and hold it there."},
	{"name": "Convert", "lo": 145.0, "hi": 155.0, "hold": 6.0, "tip": "Cool it to ~150°F and hold — the malt turns starch into sugar."},
	{"name": "Cool",    "lo": 60.0,  "hi": 85.0,  "hold": 0.6, "tip": "Cool it right down for the yeast."},
]
const T_MIN := 50.0
const T_MAX := 215.0
const HEAT_RATE := 26.0      # °F/s with the fire stoked
const COOL_RATE := 32.0      # °F/s pouring cold water
const AMBIENT := 70.0
const DRIFT := 0.06          # pull toward ambient per second (fraction of gap)
const STAGE_TIMEOUT := 25.0

var on_done: Callable = Callable()
var temp: float = 70.0
var stage: int = 0
var _in_band: float = 0.0
var _spent: float = 0.0       # time since FIRST reaching the band (getting there is free)
var _stage_time: float = 0.0  # total time in this stage (for the timeout)
var _reached: bool = false
var _scores: Array = []
var _done: bool = false
var _view: Control = null
var _info: Label = null

static func open(done: Callable) -> MashMinigame:
	var tree := Engine.get_main_loop() as SceneTree
	var m := MashMinigame.new()
	m.name = "MashMinigame"
	m.on_done = done
	tree.current_scene.add_child(m)
	return m

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	add_child(dim)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(dim, true)   # 12-08 chalkboard look instead of a black screen
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_right = 260; panel.offset_top = -230; panel.offset_bottom = 230
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var t := Label.new()
	t.text = "Mash In"
	t.add_theme_font_size_override("font_size", 20)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.9, 0.75, 0.45))
	v.add_child(t)
	_view = Thermo.new()
	_view.game = self
	_view.custom_minimum_size = Vector2(0, 300)
	v.add_child(_view)
	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 13)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info)
	var hint := Label.new()
	hint.text = "Hold ▲ / → to stoke the fire   ·   Hold ▼ / ← to add cold water   ·   B / Esc to stop"
	hint.add_theme_font_size_override("font_size", 11)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.55))
	v.add_child(hint)

func _heat_input() -> float:
	var up := Input.is_action_pressed("ui_up") or Input.is_action_pressed("ui_right") \
			or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_D)
	var down := Input.is_action_pressed("ui_down") or Input.is_action_pressed("ui_left") \
			or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_A)
	return (1.0 if up else 0.0) - (1.0 if down else 0.0)

func _process(delta: float) -> void:
	if _done:
		return
	step(delta, _heat_input())
	_view.queue_redraw()

## One tick of the sim (tests drive this directly). input: +1 fire, -1 water.
func step(delta: float, input: float) -> void:
	if _done:
		return
	if input > 0.0:
		temp += HEAT_RATE * input * delta
	elif input < 0.0:
		temp += COOL_RATE * input * delta
	temp += (AMBIENT - temp) * DRIFT * delta
	temp = clampf(temp, T_MIN, T_MAX)
	var s: Dictionary = STAGES[stage]
	_stage_time += delta
	var inside: bool = temp >= float(s.lo) and temp <= float(s.hi)
	if inside:
		_reached = true
		_in_band += delta
	if _reached:
		_spent += delta
	if _in_band >= float(s.hold) or _stage_time >= STAGE_TIMEOUT:
		_next_stage()
	if _info:
		_info.text = "Stage %d of 3 — %s %.0f–%.0f°F\n%s" % [stage + 1, s.name, s.lo, s.hi, s.tip] if not _done else ""

func _next_stage() -> void:
	var s: Dictionary = STAGES[stage]
	if stage < 2:   # the two hold stages are scored; cooling just has to happen
		var sc: float = clampf(float(s.hold) / maxf(_spent, float(s.hold)), 0.0, 1.0) if _in_band >= float(s.hold) \
				else clampf(_in_band / float(s.hold), 0.0, 1.0) * 0.5
		_scores.append(sc)
	stage += 1
	_in_band = 0.0
	_spent = 0.0
	_stage_time = 0.0
	_reached = false
	if stage >= STAGES.size():
		_finish(score())

## 0–1: the average of how cleanly COOK and CONVERT were held.
func score() -> float:
	if _scores.is_empty():
		return 0.0
	var t := 0.0
	for s in _scores:
		t += float(s)
	return t / float(_scores.size())

func _finish(sc: float) -> void:
	if _done:
		return
	_done = true
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	var cb := on_done
	queue_free()
	if cb.is_valid():
		cb.call(sc)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish(-1.0)

## The thermometer: a tall tube, the target band for this stage, the needle.
class Thermo extends Control:
	var game = null
	func _y(t: float) -> float:
		return lerpf(size.y - 16.0, 16.0, (t - MashMinigame.T_MIN) / (MashMinigame.T_MAX - MashMinigame.T_MIN))
	func _draw() -> void:
		if game == null:
			return
		var f := ThemeDB.fallback_font
		var cx := size.x * 0.5
		var tube := Rect2(cx - 22, 10, 44, size.y - 20)
		draw_rect(tube, Color(0.12, 0.12, 0.13))
		# every stage's band, the current one bright
		for i in MashMinigame.STAGES.size():
			var s: Dictionary = MashMinigame.STAGES[i]
			var y1: float = _y(float(s.hi))
			var y2: float = _y(float(s.lo))
			var cur: bool = i == game.stage
			var col := Color(0.35, 0.8, 0.45, 0.85 if cur else 0.18)
			draw_rect(Rect2(tube.position.x, y1, tube.size.x, y2 - y1), col)
			draw_string(f, Vector2(tube.end.x + 10, (y1 + y2) * 0.5 + 4), "%s %.0f–%.0f°F" % [s.name, s.lo, s.hi],
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 0.9, 0.8) if cur else Color(0.5, 0.5, 0.48))
		# mercury + needle
		var ty: float = _y(game.temp)
		var hot := Color(0.95, 0.35, 0.2)
		draw_rect(Rect2(cx - 8, ty, 16, tube.end.y - ty), hot)
		draw_line(Vector2(tube.position.x - 30, ty), Vector2(tube.end.x + 4, ty), Color.WHITE, 2.0)
		draw_string(f, Vector2(tube.position.x - 120, ty + 5), "%.0f°F" % game.temp,
				HORIZONTAL_ALIGNMENT_RIGHT, 84, 16, Color.WHITE)
		draw_rect(tube, Color(0.8, 0.8, 0.75, 0.8), false, 1.5)
		# hold progress for the current stage
		if game.stage < MashMinigame.STAGES.size():
			var s2: Dictionary = MashMinigame.STAGES[game.stage]
			var p: float = clampf(game._in_band / float(s2.hold), 0.0, 1.0)
			draw_rect(Rect2(20, size.y - 14, 120, 8), Color(0.15, 0.15, 0.15))
			draw_rect(Rect2(20, size.y - 14, 120 * p, 8), Color(0.4, 0.85, 0.5))
			draw_string(f, Vector2(20, size.y - 18), "Hold", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.7, 0.7, 0.65))
