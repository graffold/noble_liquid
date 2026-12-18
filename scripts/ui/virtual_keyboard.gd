# virtual_keyboard.gd  (class_name VirtualKeyboard)
# ─────────────────────────────────────────────────────────────────────────────
# A reusable on-screen keyboard so a CONTROLLER can enter text anywhere a
# LineEdit is used (brewery name, recipe names, etc.). Navigate the key grid
# with the D-pad / left stick, A types the highlighted key, X backspaces, B is a
# space, LB / RB (or SHIFT) flip capitals — the keys show lower case when off — and a
# Done key (or Start / keyboard Enter) confirms. A physical keyboard still types
# straight into it, so it works for both input types.
#
#   var vk = VirtualKeyboard.open(host, "Liquid Bliss", "Name Your Brewery")
#   vk.confirmed.connect(func(text): line_edit.text = text)
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name VirtualKeyboard

signal confirmed(text: String)
signal cancelled()

const ROWS := [
	"1234567890",
	"QWERTYUIOP",
	"ASDFGHJKL",
	"ZXCVBNM-'&",
	".,!?#/():",
]
var max_len: int = 40

var _buffer : String = ""
var _title  : String = "Enter Text"
var _caps   : bool = true
var _label  : Label = null
var _first_key : Button = null
var _letter_keys : Array = []   # A-Z buttons, relabelled when SHIFT flips
var _shift_btn : Button = null


static func open(host: Node, initial: String, title: String) -> VirtualKeyboard:
	var vk = VirtualKeyboard.new()
	vk._buffer = initial
	vk._title = title
	host.add_child(vk)
	return vk


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 120
	# Pause gameplay while typing (also counts as a menu for PadUI).
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build()


func _exit_tree() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.04, 0.9)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	root.anchor_left = 0.5
	root.anchor_top = 0.5
	root.anchor_right = 0.5
	root.anchor_bottom = 0.5
	root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(root)

	var title := Label.new()
	title.text = _title
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	# current text buffer
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 46)
	root.add_child(panel)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 24)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_label)

	# letter/number grid
	var grid := GridContainer.new()
	grid.columns = 10
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	root.add_child(grid)
	for row in ROWS:
		for ch in row:
			var b := _key_button(ch)
			b.pressed.connect(_type.bind(ch))
			grid.add_child(b)
			if ch.to_lower() != ch.to_upper():
				_letter_keys.append(b)
			if _first_key == null:
				_first_key = b
		# pad short rows so the grid stays aligned
		for _i in range(10 - row.length()):
			var spacer := Control.new()
			spacer.custom_minimum_size = Vector2(48, 48)
			grid.add_child(spacer)

	# action row
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(actions)
	_shift_btn = _action("SHIFT", actions)
	_shift_btn.pressed.connect(_toggle_caps)
	_action("SPACE", actions, Vector2(160, 52)).pressed.connect(_type.bind(" "))
	_action("BACK  <", actions).pressed.connect(_backspace)
	_action("CANCEL", actions).pressed.connect(_cancel)
	_action("DONE  >", actions).pressed.connect(_confirm)

	var hint := Label.new()
	hint.text = "D-pad/stick move  ·  A type  ·  X backspace  ·  B space  ·  LB/RB shift  ·  Start done"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)

	_refresh()
	if _first_key:
		_first_key.call_deferred("grab_focus")


func _key_button(ch: String) -> Button:
	var b := Button.new()
	b.text = ch
	b.custom_minimum_size = Vector2(48, 48)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 20)
	return b

func _action(text: String, parent: Node, size := Vector2(96, 52)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.focus_mode = Control.FOCUS_ALL
	parent.add_child(b)
	return b


# ── editing ──────────────────────────────────────────────────────────────────

func _type(ch: String) -> void:
	if _buffer.length() >= max_len:
		return
	_buffer += (ch.to_upper() if _caps else ch.to_lower()) if ch != " " else " "
	_refresh()

func _backspace() -> void:
	if _buffer.length() > 0:
		_buffer = _buffer.substr(0, _buffer.length() - 1)
	_refresh()

func _toggle_caps() -> void:
	_caps = not _caps
	_refresh()

func _refresh() -> void:
	if _label:
		_label.text = _buffer if _buffer != "" else "…"
	# the keys show what they'll type: capitals with SHIFT on, lower case off
	for b in _letter_keys:
		b.text = b.text.to_upper() if _caps else b.text.to_lower()
	if _shift_btn:
		_shift_btn.text = "SHIFT  ON" if _caps else "shift  off"

func _confirm() -> void:
	confirmed.emit(_buffer.strip_edges())
	queue_free()

func _cancel() -> void:
	cancelled.emit()
	queue_free()


# ── controller / keyboard shortcuts that aren't the focused key ──────────────

func _input(e: InputEvent) -> void:
	# a physical keyboard can type straight into the buffer too
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_BACKSPACE:
			_backspace(); _handled(); return
		if e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER:
			_confirm(); _handled(); return
		if e.keycode == KEY_ESCAPE:
			_cancel(); _handled(); return
		if e.unicode >= 32 and e.unicode < 127:
			if _buffer.length() < max_len:
				_buffer += char(e.unicode)
				_refresh()
			_handled()
			return
	# controller: Start confirms, X / Y backspace, B space, LB/RB shift
	# (B here is a space, not "back" — CANCEL / Esc leave without typing)
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_START:
				_confirm(); _handled()
			JOY_BUTTON_X, JOY_BUTTON_Y:
				_backspace(); _handled()
			JOY_BUTTON_B:
				_type(" "); _handled()
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				_toggle_caps(); _handled()

func _handled() -> void:
	var vp := get_viewport()
	if vp:
		vp.set_input_as_handled()
