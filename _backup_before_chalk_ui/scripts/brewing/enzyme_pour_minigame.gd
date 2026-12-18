# enzyme_pour_minigame.gd
# Shared liquid-pour mini-game for dosing any brewing enzyme additive.
#
# Plays like the hop scale, but for a liquid: HOLD to pour enzyme into the
# measuring beaker, W/S to change the flow rate, release near the target line,
# then Confirm. Accuracy (how close to the target) becomes the enzyme's strength.
#
# Launched from a brewing stage (knockout, mash-in, whirlpool, fermentor). It does
# NOT touch get_tree().paused — the launching stage owns pause state — and runs
# PROCESS_MODE_WHEN_PAUSED so it ticks whether or not the tree is paused.
#
# start(config) keys: target_oz, batch_bbl, available_oz, title, subtitle,
# accent (Color or html string), rate_per_bbl.
extends CanvasLayer
class_name EnzymePourMinigame

## accuracy 0–1, oz actually poured
signal pour_complete(accuracy: float, oz_poured: float)
signal pour_cancelled

# Pour feel
const POUR_SPEED_BASE: float  = 3.0    # oz/sec
const POUR_SPEED_MIN: float   = 0.5
const POUR_SPEED_MAX: float   = 10.0
const FLOW_CHANGE_RATE: float = 6.0    # oz/sec per second of W/S held

# Accuracy tolerances (oz off target)
const PERFECT_OZ: float = 1.0
const GOOD_OZ: float    = 3.0
const MAX_PEN_OZ: float = 8.0

enum Phase { POURING, DONE_WAIT, COMPLETE }
var _phase: int = Phase.POURING

var _target_oz: float    = 25.0
var _available_oz: float = 0.0
var _batch_bbl: float    = 5.0
var _rate_per_bbl: float = 5.0
var _current_oz: float   = 0.0
var _pour_speed: float   = POUR_SPEED_BASE
var _speed_max: float    = POUR_SPEED_MAX   # per-launch override (see start config)
var _pouring: bool        = false
var _pour_button_held: bool = false

# Theming
var _title_text: String    = "Pour Enzyme"
var _subtitle_text: String = ""
var _accent: Color         = Color(0.75, 0.85, 0.35)

# UI
var _target_label: Label
var _current_label: Label
var _flow_label: Label
var _instruction_label: Label
var _accuracy_label: Label
var _beaker_fill: ColorRect
var _target_marker: ColorRect
var _beaker_inner_h: float = 300.0
var _pour_button: Button
var _confirm_button: Button
var _cancel_button: Button

## Configure the pour. See the header for accepted keys.
func start(config: Dictionary) -> void:
	_target_oz    = maxf(float(config.get("target_oz", 25.0)), 0.1)
	_batch_bbl    = float(config.get("batch_bbl", 5.0))
	_available_oz = maxf(float(config.get("available_oz", 0.0)), 0.0)
	_rate_per_bbl = float(config.get("rate_per_bbl", 5.0))
	_title_text   = String(config.get("title", "Pour Enzyme"))
	_subtitle_text = String(config.get("subtitle", ""))
	var acc = config.get("accent", _accent)
	if acc is Color:
		_accent = acc
	elif acc is String:
		_accent = Color.html(String(acc))
	# Optional per-launch flow tuning (CIP pours faster than enzyme micro-doses).
	_pour_speed = maxf(float(config.get("pour_speed_base", POUR_SPEED_BASE)), POUR_SPEED_MIN)
	_speed_max = maxf(float(config.get("pour_speed_max", POUR_SPEED_MAX)), _pour_speed)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 110   # above the always-on clock HUD (layer 100) so buttons aren't covered
	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 0.96)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 520)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -280; panel.offset_right = 280
	panel.offset_top = -260; panel.offset_bottom = 260
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = _title_text
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", _accent)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	if _subtitle_text != "":
		var subtitle := Label.new()
		subtitle.text = _subtitle_text
		subtitle.add_theme_font_size_override("font_size", 12)
		subtitle.add_theme_color_override("font_color", Color(0.7, 0.72, 0.6))
		subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(subtitle)

	_target_label = Label.new()
	_target_label.text = "Target: %.1f oz   (%.0f oz/bbl × %.1f BBL)" % [_target_oz, _rate_per_bbl, _batch_bbl]
	_target_label.add_theme_font_size_override("font_size", 14)
	_target_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
	_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_target_label)

	var stock_label := Label.new()
	stock_label.text = "In stock: %.0f oz" % _available_oz
	stock_label.add_theme_font_size_override("font_size", 12)
	stock_label.add_theme_color_override("font_color", Color(0.6, 0.65, 0.55))
	stock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(stock_label)

	# ── Beaker (fills from the bottom; target line marks the goal) ──
	var beaker_center := CenterContainer.new()
	beaker_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(beaker_center)

	var beaker_outer := ColorRect.new()
	beaker_outer.color = Color(0.10, 0.13, 0.16, 1.0)
	beaker_outer.custom_minimum_size = Vector2(160, _beaker_inner_h + 16)
	beaker_center.add_child(beaker_outer)

	var inner := ColorRect.new()
	inner.color = Color(0.05, 0.07, 0.09, 1.0)
	inner.position = Vector2(8, 8)
	inner.size = Vector2(144, _beaker_inner_h)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	beaker_outer.add_child(inner)

	# Liquid fill (anchored to the bottom of the inner beaker), tinted per enzyme
	_beaker_fill = ColorRect.new()
	_beaker_fill.color = Color(_accent.r, _accent.g, _accent.b, 0.9)
	_beaker_fill.position = Vector2(0, _beaker_inner_h)
	_beaker_fill.size = Vector2(144, 0)
	_beaker_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(_beaker_fill)

	# Target line — drawn at target height (capped to beaker's full scale)
	_target_marker = ColorRect.new()
	_target_marker.color = Color(1.0, 0.85, 0.3, 0.95)
	_target_marker.size = Vector2(144, 3)
	_target_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var target_frac: float = clampf(_target_oz / _full_scale_oz(), 0.0, 1.0)
	_target_marker.position = Vector2(0, _beaker_inner_h - target_frac * _beaker_inner_h)
	inner.add_child(_target_marker)

	_current_label = Label.new()
	_current_label.text = "Poured: 0.0 oz"
	_current_label.add_theme_font_size_override("font_size", 18)
	_current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_current_label)

	_flow_label = Label.new()
	_flow_label.add_theme_font_size_override("font_size", 12)
	_flow_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.85))
	_flow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_flow_label)
	_update_flow_label()

	_instruction_label = Label.new()
	_instruction_label.text = "HOLD to pour   •   W / S to adjust flow   •   release near the line"
	_instruction_label.add_theme_font_size_override("font_size", 12)
	_instruction_label.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	_instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_instruction_label)

	_accuracy_label = Label.new()
	_accuracy_label.add_theme_font_size_override("font_size", 16)
	_accuracy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_accuracy_label.visible = false
	vbox.add_child(_accuracy_label)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	_pour_button = Button.new()
	_pour_button.text = "Hold to Pour"
	_pour_button.custom_minimum_size = Vector2(160, 46)
	_pour_button.button_down.connect(func(): _pour_button_held = true)
	_pour_button.button_up.connect(func(): _pour_button_held = false)
	btn_row.add_child(_pour_button)

	_confirm_button = Button.new()
	_confirm_button.text = "Confirm Dose"
	_confirm_button.custom_minimum_size = Vector2(150, 46)
	_confirm_button.disabled = true
	_confirm_button.pressed.connect(_do_confirm)
	btn_row.add_child(_confirm_button)

	_cancel_button = Button.new()
	_cancel_button.text = "Cancel"
	_cancel_button.custom_minimum_size = Vector2(100, 46)
	_cancel_button.pressed.connect(_do_cancel)
	btn_row.add_child(_cancel_button)

## The beaker's full-height scale in oz. A little above target so a perfect pour
## sits comfortably below the rim, but never less than what the player can pour.
func _full_scale_oz() -> float:
	return maxf(_target_oz * 1.3, 1.0)

func _process(delta: float) -> void:
	if _phase != Phase.POURING:
		return
	# W/S (or left stick up/down — tilt further to change faster) adjust flow
	var stick_y: float = PadUI.stick(false).y
	if Input.is_key_pressed(KEY_W) or stick_y < 0.0:
		var rate: float = 1.0 if Input.is_key_pressed(KEY_W) else -stick_y
		_pour_speed = minf(_pour_speed + FLOW_CHANGE_RATE * rate * delta, _speed_max)
		_update_flow_label()
	elif Input.is_key_pressed(KEY_S) or stick_y > 0.0:
		var rate: float = 1.0 if Input.is_key_pressed(KEY_S) else stick_y
		_pour_speed = maxf(_pour_speed - FLOW_CHANGE_RATE * rate * delta, POUR_SPEED_MIN)
		_update_flow_label()

	var want_pour: bool = _pour_button_held or Input.is_action_pressed("interact")
	if want_pour:
		_do_pour(delta)
	elif _pouring:
		_stop_pour()

func _do_pour(delta: float) -> void:
	_pouring = true
	# Can't pour more than what's in stock
	var room: float = _available_oz - _current_oz
	if room <= 0.0:
		_current_oz = _available_oz
		_instruction_label.text = "Jug empty — that's all you have."
	else:
		_current_oz = minf(_current_oz + _pour_speed * delta, _available_oz)
	_update_visual()

func _stop_pour() -> void:
	_pouring = false
	_pour_button_held = false
	_confirm_button.disabled = false
	var diff: float = absf(_current_oz - _target_oz)
	var acc: float = _calc_accuracy(diff)
	_accuracy_label.visible = true
	_accuracy_label.text = "%s   (%.1f oz, %.0f%% on target)" % [_grade(acc), _current_oz, acc * 100.0]
	_accuracy_label.add_theme_color_override("font_color", _grade_color(acc))
	_instruction_label.text = "Pour more, or Confirm to lock it in."

func _do_confirm() -> void:
	if _phase != Phase.POURING:
		return
	_phase = Phase.COMPLETE
	var diff: float = absf(_current_oz - _target_oz)
	var acc: float = _calc_accuracy(diff)
	pour_complete.emit(acc, _current_oz)
	queue_free()

func _do_cancel() -> void:
	if _phase == Phase.COMPLETE:
		return
	_phase = Phase.COMPLETE
	pour_cancelled.emit()
	queue_free()

func _update_visual() -> void:
	_current_label.text = "Poured: %.1f oz" % _current_oz
	var frac: float = clampf(_current_oz / _full_scale_oz(), 0.0, 1.0)
	var h: float = frac * _beaker_inner_h
	_beaker_fill.position = Vector2(0, _beaker_inner_h - h)
	_beaker_fill.size = Vector2(144, h)

func _update_flow_label() -> void:
	_flow_label.text = "Flow: %.1f oz/s  (W / stick up faster, S / stick down slower)" % _pour_speed

func _input(event: InputEvent) -> void:
	# Swallow W/S while pouring so they don't leak to anything underneath
	if _phase == Phase.POURING and event is InputEventKey:
		if event.keycode == KEY_W or event.keycode == KEY_S:
			get_viewport().set_input_as_handled()
	# ...and the left stick, so it doesn't also walk the menu focus around
	if _phase == Phase.POURING and event is InputEventJoypadMotion \
			and (event.axis == JOY_AXIS_LEFT_X or event.axis == JOY_AXIS_LEFT_Y):
		get_viewport().set_input_as_handled()

static func _calc_accuracy(diff: float) -> float:
	if diff <= PERFECT_OZ:
		return 1.0
	if diff <= GOOD_OZ:
		return lerpf(1.0, 0.7, (diff - PERFECT_OZ) / (GOOD_OZ - PERFECT_OZ))
	if diff <= MAX_PEN_OZ:
		return lerpf(0.7, 0.0, (diff - GOOD_OZ) / (MAX_PEN_OZ - GOOD_OZ))
	return 0.0

static func _grade(acc: float) -> String:
	if acc >= 0.95: return "PERFECT POUR!"
	if acc >= 0.70: return "Good pour"
	if acc >= 0.40: return "Off target"
	return "Way off"

static func _grade_color(acc: float) -> Color:
	if acc >= 0.95: return Color(0.4, 1.0, 0.4)
	if acc >= 0.70: return Color(1.0, 0.9, 0.3)
	if acc >= 0.40: return Color(1.0, 0.6, 0.3)
	return Color(1.0, 0.4, 0.3)
