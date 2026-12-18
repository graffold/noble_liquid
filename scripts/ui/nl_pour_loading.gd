class_name NLPourLoading
extends CanvasLayer
const NLS = preload("res://scripts/ui/nl_style.gd")
## Loading screen (Noble Liquid look): a big pint fills as the next scene loads,
## the foam head forms when it's ready, and a Brewer's Tip shows on the side.
##
##   NLPourLoading.go_to(get_tree(), "res://scenes/main.tscn")
##
## It sits on the root (not the current scene), so it stays up while the scene
## changes underneath, then fades away.

const MIN_SHOW := 1.6   # seconds, so the pour is always seen even on a fast load
const FADE := 0.45
const CREEP_TOP := 0.92   # the clock-fill heads for this (never past it) until the load is done
const CREEP_TAU := 2.2    # seconds — bigger = slower fill
const FILL_SPEED := 0.45  # glass levels per second the shown pint can rise (smooth, unhurried)

var _path: String = ""
var _shown: float = 0.0
var _progress: float = 0.0
var _done: bool = false
var _full_frames: int = 0
var _pouring: Label = null
var _root: Control = null
var _glass: _LoadGlass = null


static func go_to(tree: SceneTree, path: String) -> void:
	var l = load("res://scripts/ui/nl_pour_loading.gd").new()
	l._path = path
	tree.root.add_child(l)


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	var err := ResourceLoader.load_threaded_request(_path)
	if err != OK:
		push_warning("[NLPourLoading] couldn't start loading %s — changing scene directly" % _path)
		_done = true
		get_tree().call_deferred("change_scene_to_file", _path)
		call_deferred("queue_free")


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	NLS.dress_backdrop(bg)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 70)
	_root.add_child(row)

	_glass = _LoadGlass.new()
	row.add_child(_glass)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	col.custom_minimum_size = Vector2(560, 0)
	row.add_child(col)

	var head := Label.new()
	head.text = "Brewer's Tip"
	NLS.chalk_label(head, NLS.header_font(), 56, NLS.GOLD)
	col.add_child(head)

	var tip := Label.new()
	tip.text = NLS.TIPS[randi() % NLS.TIPS.size()]
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(560, 0)
	NLS.chalk_label(tip, NLS.note_font(), 40)
	col.add_child(tip)

	var sub := Label.new()
	sub.text = "a new tip every time a brewery loads"
	NLS.chalk_label(sub, NLS.note_font(), 26, NLS.CHALK_SOFT)
	col.add_child(sub)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 30)
	col.add_child(gap)

	var pouring := Label.new()
	pouring.text = "Pouring your brewery..."
	_pouring = pouring
	NLS.chalk_label(pouring, NLS.hand_font(), 34)
	col.add_child(pouring)


func _process(delta: float) -> void:
	_shown += delta
	if _done:
		return
	var arr: Array = []
	var st := ResourceLoader.load_threaded_get_status(_path, arr)
	if arr.size() > 0:
		_progress = maxf(_progress, float(arr[0]))
	# Godot's load progress sits near 0.5 for most of the load and then jumps, so the
	# pint used to fill halfway and stall (user 12-13). The glass now fills on a steady
	# clock that slows as it nears the top (never quite reaching it), and only the
	# real "loaded" finishes the pour — so it's always moving, slowly, never stuck.
	var creep: float = CREEP_TOP * (1.0 - exp(-_shown / CREEP_TAU))
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		_glass.fill = 1.0
		# Swap only once the glass is visibly full (+ the head shown for a frame):
		# the scene swap itself blocks for a moment, so it happens on a full pint.
		if _shown >= MIN_SHOW and _glass.is_full():
			_full_frames += 1
			if _pouring:
				_pouring.text = "Opening the doors..."
			if _full_frames >= 2:
				_finish(ResourceLoader.load_threaded_get(_path) as PackedScene)
	elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_warning("[NLPourLoading] threaded load failed for %s — changing scene directly" % _path)
		_done = true
		get_tree().change_scene_to_file(_path)
		queue_free()
	else:
		_glass.fill = maxf(creep, _progress * 0.5)


func _finish(ps: PackedScene) -> void:
	_done = true
	_glass.fill = 1.0
	_glass.head = true
	if ps:
		get_tree().change_scene_to_packed(ps)
	else:
		get_tree().change_scene_to_file(_path)
	var tw := create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(queue_free)


## The big pint on the loading screen. fill 0..1 is the load progress.
class _LoadGlass extends Control:
	var fill: float = 0.0
	var head: bool = false
	var _shown_fill: float = 0.0
	var _head_h: float = 0.0
	var _t: float = 0.0
	var _bubbles: Array = []

	const TOP := 40.0
	const BOT := 400.0
	const GL := 20.0
	const GR := 240.0
	const INSET := 14.0

	func _ready() -> void:
		custom_minimum_size = Vector2(310, 420)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for i in 12:
			_bubbles.append([randf(), randf(), randf_range(3.0, 6.0)])

	func _process(delta: float) -> void:
		_t += delta
		_shown_fill = move_toward(_shown_fill, fill, delta * FILL_SPEED)
		var want_head := 34.0 if (head or _shown_fill > 0.97) else 10.0
		_head_h = move_toward(_head_h, want_head, delta * 60.0)
		queue_redraw()

	func is_full() -> bool:
		return _shown_fill >= 0.995 and _head_h >= 30.0

	func _lx(y: float) -> float:
		return lerpf(GL + INSET, GL, (BOT - y) / (BOT - TOP))

	func _rx(y: float) -> float:
		return lerpf(GR - INSET, GR, (BOT - y) / (BOT - TOP))

	func _draw() -> void:
		var chalk := NLS.CHALK
		var level := 0.86 * _shown_fill
		var yf := BOT - (BOT - TOP) * level
		if level > 0.005:
			draw_colored_polygon(PackedVector2Array([
				Vector2(_lx(yf), yf), Vector2(_rx(yf), yf),
				Vector2(GR - INSET, BOT), Vector2(GL + INSET, BOT)]), NLS.GOLD)
			for b in _bubbles:
				var rise := fmod(_t * 0.3 + float(b[1]), 1.0)
				var bx := lerpf(GL + INSET + 12.0, GR - INSET - 12.0, float(b[0]))
				var by := BOT - 8.0 - rise * maxf(BOT - yf - 14.0, 0.0)
				draw_arc(Vector2(bx, by), float(b[2]), 0.0, TAU, 14, Color(chalk, 1.0 - rise), 2.0, true)
			var y2 := yf - _head_h
			draw_colored_polygon(PackedVector2Array([
				Vector2(_lx(y2), y2), Vector2(_rx(y2), y2),
				Vector2(_rx(yf), yf), Vector2(_lx(yf), yf)]), chalk)
			if _head_h > 20.0:
				var x := _lx(y2) + 18.0
				while x < _rx(y2) - 14.0:
					draw_circle(Vector2(x, y2 + 3.0), 16.0, chalk)
					x += 32.0
		draw_polyline(PackedVector2Array([
			Vector2(GL, TOP), Vector2(GL + INSET, BOT),
			Vector2(GR - INSET, BOT), Vector2(GR, TOP)]), chalk, 6.0, true)
		draw_arc(Vector2(GR - 4.0, TOP + 150.0), 50.0, -PI * 0.5, PI * 0.5, 28, chalk, 6.0, true)
