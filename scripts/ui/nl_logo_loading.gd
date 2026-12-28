class_name NLLogoLoading
extends CanvasLayer
## The loading screen between naming your brewery and designing its logo: your new
## name gets chalked onto a blank brewery sign, then the round spot for the logo is
## sketched in under it.
##
##   NLLogoLoading.show_for(host, "Liquid Bliss", open_the_editor)
##
## The logo editor takes a moment to build itself, so it is opened UNDER this screen
## once the sign is nearly done. Then the last bit fills and the screen fades away.

const NLS = preload("res://scripts/ui/nl_style.gd")
const EDITOR := "res://scripts/ui/livery/livery_editor.gd"

const FILL_SECS := 2.2    # long enough to see your name written
const READY_AT := 0.9     # the editor opens here; the rest fills once it's up
const MAX_STEP := 0.05    # seconds: one slow frame can't make the sign jump
const FINISH := 0.25
const FADE := 0.4

const TIPS := [
	"Stack simple shapes to build your logo. The top of the layers list is the front.",
	"Every shape can be tinted, resized and turned, so a few go a long way.",
	"Nothing's final. You can redo your logo later from the brewery computer.",
]

var brewery_name: String = ""
var on_ready: Callable = Callable()

var _level: float = 0.0
var _done: bool = false
var _root: Control = null
var _sign: _Sign = null
var _bar: ProgressBar = null
var _bar_label: Label = null


## `then` opens the next screen. Tests run headless and skip straight to it.
static func show_for(host: Node, name_text: String, then: Callable) -> void:
	if DisplayServer.get_name() == "headless":
		then.call()
		return
	var l := NLLogoLoading.new()
	l.brewery_name = name_text
	l.on_ready = then
	host.add_child(l)


func _ready() -> void:
	layer = 120   # over the logo editor (95)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	ResourceLoader.load_threaded_request(EDITOR)


## Nothing underneath should hear a key or button until the screen is gone.
func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	NLS.dress_backdrop(bg)

	_label("next up", NLS.note_font(), 30, NLS.CHALK_SOFT, Vector2(64, 36))
	_label("Your Logo", NLS.title_font(), 64, NLS.CHALK, Vector2(62, 70))

	_sign = _Sign.new()
	_sign.text = brewery_name
	_sign.position = Vector2(90, 170)
	_sign.size = Vector2(700, 490)
	_root.add_child(_sign)

	# Right column, same place as on the other loading screens: a tip, then the bar.
	var right := VBoxContainer.new()
	right.position = Vector2(870, 196)
	right.custom_minimum_size = Vector2(352, 0)
	right.add_theme_constant_override("separation", 10)
	_root.add_child(right)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel",
			NLS.box(Color(0, 0, 0, 0), Color(NLS.CHALK_SOFT, 0.7), 2, 18, 20.0, 16.0))
	right.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)
	var head := Label.new()
	head.text = "Logo Tip"
	NLS.chalk_label(head, NLS.header_font(), 32, NLS.GOLD)
	col.add_child(head)
	var tip := Label.new()
	tip.text = TIPS[randi() % TIPS.size()]
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(312, 0)
	NLS.chalk_label(tip, NLS.note_font(), 26)
	col.add_child(tip)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	right.add_child(gap)
	_bar_label = Label.new()
	_bar_label.text = "chalking up your sign..."
	NLS.chalk_label(_bar_label, NLS.hand_font(), 21, NLS.CHALK_SOFT)
	right.add_child(_bar_label)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(352, 20)
	right.add_child(_bar)


func _label(text: String, font: Font, font_size: int, color: Color, pos: Vector2) -> void:
	var l := Label.new()
	l.text = text
	NLS.chalk_label(l, font, font_size, color)
	l.position = pos
	_root.add_child(l)


func _process(delta: float) -> void:
	if _done:
		return
	if _level >= READY_AT:
		if ResourceLoader.load_threaded_get_status(EDITOR) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_open_next()
		return
	_set_level(minf(READY_AT, _level + minf(delta, MAX_STEP) / FILL_SECS))
	if _level >= READY_AT:
		_bar_label.text = "laying out the paints..."   # drawn before the editor's build can freeze


func _set_level(p: float) -> void:
	_level = p
	_bar.value = p
	_sign.progress = p
	_sign.queue_redraw()


func _open_next() -> void:
	_done = true
	on_ready.call()
	for i in 3:   # the editor's slow first frames pass here
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_method(_set_level, _level, 1.0, FINISH)
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(queue_free)


## A hanging brewery sign in chalk: the name writes itself, then the logo spot.
class _Sign extends Control:
	const BOARD_RECT := Rect2(20, 70, 660, 410)
	const NAME_WIDTH := 580.0
	const SPOT := Vector2(350, 350)
	const SPOT_R := 92.0
	const DASHES := 28

	var text: String = ""
	var progress: float = 0.0
	var _name: Label = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_name = Label.new()
		_name.text = text
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_name.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING   # letters don't shuffle as it writes
		_name.clip_text = true   # a name too long even for the smallest size
		_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_name.position = Vector2(BOARD_RECT.position.x + 40.0, 100)
		_name.size = Vector2(NAME_WIDTH, 130)
		var font := NLS.title_font()
		var font_size := 76
		while font_size > 26 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > NAME_WIDTH - 10.0:
			font_size -= 2
		NLS.chalk_label(_name, font, font_size)
		_name.visible_ratio = 0.0
		add_child(_name)

	func _draw() -> void:
		var chalk := NLS.CHALK
		# the bracket it hangs from, and two chains
		draw_line(Vector2(0, 16), Vector2(700, 16), NLS.WOOD, 12.0, true)
		for x in [130.0, 570.0]:
			for i in 4:
				draw_arc(Vector2(x, 28.0 + i * 12.0), 6.0, 0.0, TAU, 16, NLS.CHALK_SOFT, 2.5, true)
		draw_style_box(NLS.box(NLS.BOARD_DARK, NLS.WOOD, 12, 26), BOARD_RECT)
		_name.visible_ratio = clampf(progress / 0.55, 0.0, 1.0)
		# the logo's spot: a dashed ring, drawn on around the clock
		var ring: float = clampf((progress - 0.5) / 0.5, 0.0, 1.0)
		for i in int(ceil(ring * DASHES)):
			var a: float = -PI * 0.5 + TAU * i / DASHES
			draw_arc(SPOT, SPOT_R, a, a + TAU / DASHES * 0.6, 6, NLS.GOLD, 4.0, true)
		if ring > 0.0:
			var font := NLS.hand_font()
			var faded := Color(chalk, ring)
			draw_string(font, SPOT + Vector2(-SPOT_R, -4), "your logo", HORIZONTAL_ALIGNMENT_CENTER, SPOT_R * 2.0, 28, faded)
			draw_string(font, SPOT + Vector2(-SPOT_R, 28), "goes here", HORIZONTAL_ALIGNMENT_CENTER, SPOT_R * 2.0, 28, faded)
