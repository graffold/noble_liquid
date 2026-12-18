# enzyme_pour_minigame.gd
# Shared liquid-pour mini-game for dosing any brewing enzyme additive (and CIP
# caustic).
#
# Plays like the hop scale, but for a liquid: HOLD to pour into a GRADUATED
# measuring vessel, W/S to change the flow rate, release near the target line,
# then Confirm. Accuracy (how close to the target) becomes the enzyme's strength.
#
# The vessel has a FIXED capacity with real graduations (numbers up the side),
# so the target line sits wherever that amount really is — dial more or less and
# the line moves. Small doses use a graduated cylinder; big doses a measuring
# pitcher (tapered, so its marks crowd together toward the wider top).
#
# Launched from a brewing stage (knockout, mash-in, whirlpool, fermentor, CIP).
# It does NOT touch get_tree().paused — the launching stage owns pause state —
# and runs PROCESS_MODE_WHEN_PAUSED so it ticks whether or not the tree is paused.
#
# start(config) keys: target_oz, batch_bbl, available_oz, title, subtitle,
# accent (Color or html string), rate_per_bbl.
# Optional: pour_speed_base, pour_speed_max, vessel ("cylinder"/"pitcher"),
# capacity_oz, ref_oz + ref_label (a faint reference line, e.g. the standard),
# target_text (replaces the oz/bbl target line), tolerance_scale (×oz windows),
# readout (Callable(oz) -> String shown live under the poured amount).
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

# Measuring vessels. Cylinders for small doses (fl oz), pitchers past that (gal).
const CYLINDER_CAPS: Array = [5.0, 10.0, 20.0, 40.0, 60.0, 80.0, 100.0, 120.0]
const PITCHER_GALS: Array = [1.0, 2.0, 3.0, 4.0, 5.0]
const OZ_PER_GAL: float = 128.0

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
var _tol_scale: float = 1.0
var _readout: Callable = Callable()
var _target_text: String = ""

# Vessel
var _vessel_kind: String = ""
var _capacity_oz: float = 0.0
var _ref_oz: float = -1.0
var _ref_label: String = ""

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
var _vessel: MeasureVessel
var _pour_button: Button
var _confirm_button: Button
var _cancel_button: Button

## Pick the measuring vessel for a dose that needs to hold `need_oz`:
## { kind: "cylinder"/"pitcher", capacity_oz }. Up to 120 oz → graduated
## cylinder; bigger → measuring pitcher in whole gallons (5-gal steps past 5).
static func pick_vessel(need_oz: float) -> Dictionary:
	for c in CYLINDER_CAPS:
		if need_oz <= float(c):
			return {"kind": "cylinder", "capacity_oz": float(c)}
	for g in PITCHER_GALS:
		if need_oz <= float(g) * OZ_PER_GAL:
			return {"kind": "pitcher", "capacity_oz": float(g) * OZ_PER_GAL}
	var gal: float = ceilf(need_oz / OZ_PER_GAL / 5.0) * 5.0
	return {"kind": "pitcher", "capacity_oz": gal * OZ_PER_GAL}

## Configure the pour. See the header for accepted keys.
func start(config: Dictionary) -> void:
	_target_oz    = maxf(float(config.get("target_oz", 25.0)), 0.1)
	_batch_bbl    = float(config.get("batch_bbl", 5.0))
	_available_oz = maxf(float(config.get("available_oz", 0.0)), 0.0)
	_rate_per_bbl = float(config.get("rate_per_bbl", 5.0))
	_title_text   = String(config.get("title", "Pour Enzyme"))
	_subtitle_text = String(config.get("subtitle", ""))
	_target_text  = String(config.get("target_text", ""))
	var acc = config.get("accent", _accent)
	if acc is Color:
		_accent = acc
	elif acc is String:
		_accent = Color.html(String(acc))
	# Optional per-launch flow tuning (CIP pours faster than enzyme micro-doses).
	_pour_speed = maxf(float(config.get("pour_speed_base", POUR_SPEED_BASE)), POUR_SPEED_MIN)
	_speed_max = maxf(float(config.get("pour_speed_max", POUR_SPEED_MAX)), _pour_speed)
	_tol_scale = maxf(float(config.get("tolerance_scale", 1.0)), 0.1)
	var ro = config.get("readout", null)
	if ro is Callable:
		_readout = ro
	# Vessel: explicit capacity, else sized so the target sits below the brim.
	_capacity_oz = float(config.get("capacity_oz", 0.0))
	_vessel_kind = String(config.get("vessel", ""))
	if _capacity_oz <= 0.0:
		var v: Dictionary = pick_vessel(_target_oz * 1.3)
		_capacity_oz = float(v["capacity_oz"])
		if _vessel_kind == "":
			_vessel_kind = String(v["kind"])
	if _vessel_kind == "":
		_vessel_kind = String(pick_vessel(_capacity_oz)["kind"])
	_ref_oz = float(config.get("ref_oz", -1.0))
	_ref_label = String(config.get("ref_label", ""))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 110   # above the always-on clock HUD (layer 100) so buttons aren't covered
	if _capacity_oz <= 0.0:   # start() never called — size off the default target
		start({})
	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.08, 0.96)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	preload("res://scripts/ui/nl_style.gd").dress_backdrop(bg)   # 12-08 chalkboard look instead of a black screen

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 600)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -300; panel.offset_right = 300
	panel.offset_top = -300; panel.offset_bottom = 300
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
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
	if _target_text != "":
		_target_label.text = _target_text
	else:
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

	# ── Graduated measuring vessel (cylinder or pitcher) ──
	var vessel_center := CenterContainer.new()
	vessel_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(vessel_center)
	_vessel = MeasureVessel.new()
	_vessel.kind = _vessel_kind
	_vessel.capacity_oz = _capacity_oz
	_vessel.target_oz = _target_oz
	_vessel.ref_oz = _ref_oz
	_vessel.ref_label = _ref_label
	_vessel.accent = _accent
	_vessel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vessel_center.add_child(_vessel)

	_current_label = Label.new()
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

	_update_visual()

func _process(delta: float) -> void:
	if _phase != Phase.POURING:
		return
	# W/S (or left stick up/down — tilt further to change faster) adjust flow
	var stick_y: float = PadUI.stick(false).y
	if Input.is_key_pressed(KEY_W) or stick_y < 0.0:
		var rate: float = 1.0 if Input.is_key_pressed(KEY_W) else -stick_y
		_pour_speed = minf(_pour_speed + FLOW_CHANGE_RATE * maxf(_speed_max / POUR_SPEED_MAX, 1.0) * rate * delta, _speed_max)
		_update_flow_label()
	elif Input.is_key_pressed(KEY_S) or stick_y > 0.0:
		var rate: float = 1.0 if Input.is_key_pressed(KEY_S) else stick_y
		_pour_speed = maxf(_pour_speed - FLOW_CHANGE_RATE * maxf(_speed_max / POUR_SPEED_MAX, 1.0) * rate * delta, POUR_SPEED_MIN)
		_update_flow_label()

	var want_pour: bool = _pour_button_held or Input.is_action_pressed("interact")
	if want_pour:
		_do_pour(delta)
	elif _pouring:
		_stop_pour()

func _do_pour(delta: float) -> void:
	_pouring = true
	# Can't pour more than what's in stock — or more than the vessel holds.
	var limit: float = minf(_available_oz, _capacity_oz)
	if _current_oz >= limit:
		_current_oz = limit
		if _available_oz <= _capacity_oz:
			_instruction_label.text = "Jug empty — that's all you have."
		else:
			_instruction_label.text = "Full to the brim — can't hold any more."
	else:
		_current_oz = minf(_current_oz + _pour_speed * delta, limit)
	_update_visual()

func _stop_pour() -> void:
	_pouring = false
	_pour_button_held = false
	_confirm_button.disabled = false
	var acc: float = accuracy_for(_current_oz)
	_accuracy_label.visible = true
	_accuracy_label.text = "%s   (%.1f oz, %.0f%% on target)" % [_grade(acc), _current_oz, acc * 100.0]
	_accuracy_label.add_theme_color_override("font_color", _grade_color(acc))
	_instruction_label.text = "Pour more, or Confirm to lock it in."

func _do_confirm() -> void:
	if _phase != Phase.POURING:
		return
	_phase = Phase.COMPLETE
	pour_complete.emit(accuracy_for(_current_oz), _current_oz)
	queue_free()

func _do_cancel() -> void:
	if _phase == Phase.COMPLETE:
		return
	_phase = Phase.COMPLETE
	pour_cancelled.emit()
	queue_free()

## Accuracy of a pour of `oz`, with the oz windows scaled for big doses
## (1 oz off a 300 oz pitcher pour is nothing).
func accuracy_for(oz: float) -> float:
	return _calc_accuracy(absf(oz - _target_oz) / _tol_scale)

func _update_visual() -> void:
	var txt: String = "Poured: %.1f oz" % _current_oz
	if _readout.is_valid():
		txt += "   " + String(_readout.call(_current_oz))
	_current_label.text = txt
	if _vessel:
		_vessel.fill_oz = _current_oz
		_vessel.queue_redraw()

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


# ═════════════════════════════════════════════════════════════════════════════
# MeasureVessel — a drawn graduated cylinder or measuring pitcher.
# Fixed capacity; liquid level, target line and graduations all come from the
# same volume→height map, so the numbers on the side are true. The pitcher is
# tapered (wider at the top, round cross-section), so equal volumes take less
# height up top and its marks bunch together like a real one.
# ═════════════════════════════════════════════════════════════════════════════
class MeasureVessel extends Control:
	var kind: String = "cylinder"
	var capacity_oz: float = 40.0
	var fill_oz: float = 0.0
	var target_oz: float = 0.0
	var ref_oz: float = -1.0
	var ref_label: String = ""
	var accent: Color = Color(0.95, 0.75, 0.35)

	const TOP_PAD: float = 16.0
	const BODY_H: float = 300.0     # bottom of the glass → rim
	const HEADROOM: float = 22.0    # rim sits this far above the capacity mark
	const GLASS := Color(0.80, 0.90, 1.0, 0.85)
	const GLASS_FILL := Color(0.70, 0.82, 0.95, 0.10)
	const TICK := Color(0.92, 0.95, 1.0, 0.80)
	const TARGET_COL := Color(1.0, 0.85, 0.3, 0.95)
	const REF_COL := Color(0.55, 0.95, 0.65, 0.75)

	func _init() -> void:
		custom_minimum_size = Vector2(430, TOP_PAD + BODY_H + 46)

	# ── Geometry ──
	func _cx() -> float: return size.x * 0.5 if size.x > 0.0 else custom_minimum_size.x * 0.5
	func _bottom_y() -> float: return TOP_PAD + BODY_H
	func _rim_y() -> float: return TOP_PAD
	func _w_bottom() -> float: return 120.0 if kind == "pitcher" else 74.0
	func _w_top() -> float: return 160.0 if kind == "pitcher" else 74.0
	func _taper_k() -> float: return (_w_top() - _w_bottom()) / BODY_H   # width gained per px of height

	## Interior width at height h (px above the bottom).
	func width_at_h(h: float) -> float:
		return _w_bottom() + _taper_k() * h

	## Volume (arbitrary units, ∝ ∫ w² dh — round cross-section) from 0 to h.
	func _vol_to_h(h: float) -> float:
		var k: float = _taper_k()
		var w0: float = _w_bottom()
		if absf(k) < 1e-6:
			return w0 * w0 * h
		return (pow(w0 + k * h, 3.0) - pow(w0, 3.0)) / (3.0 * k)

	## Height (px above the bottom) of a level holding `oz`.
	func h_for_oz(oz: float) -> float:
		var cap_h: float = BODY_H - HEADROOM
		var v: float = clampf(oz / maxf(capacity_oz, 0.001), 0.0, 1.05) * _vol_to_h(cap_h)
		var k: float = _taper_k()
		var w0: float = _w_bottom()
		if absf(k) < 1e-6:
			return v / (w0 * w0)
		return (pow(pow(w0, 3.0) + 3.0 * k * v, 1.0 / 3.0) - w0) / k

	## Screen y of a level holding `oz`.
	func y_for_oz(oz: float) -> float:
		return _bottom_y() - h_for_oz(oz)

	func half_w_at_y(y: float) -> float:
		return width_at_h(_bottom_y() - y) * 0.5

	# ── Graduations ──
	## Major/minor step (oz) for the left-hand oz scale.
	func oz_steps() -> Vector2:
		if kind == "pitcher":
			var major: float = 16.0
			while capacity_oz / major > 8.0:
				major *= 2.0
			return Vector2(major, major / 4.0)
		for m in [1.0, 2.0, 5.0, 10.0, 20.0, 25.0, 50.0]:
			if capacity_oz / m <= 10.0:
				var minor: float = m / 4.0 if (m == 2.0 or m == 20.0) else m / 5.0
				return Vector2(m, minor)
		return Vector2(100.0, 20.0)

	## Right-hand pitcher scale: quarts up to 2 gal, then ½-gal / gal / 5-gal marks.
	## Returns [step_oz, unit] where unit is "qt" or "gal".
	func pitcher_right_step() -> Array:
		var gal: float = capacity_oz / 128.0
		if gal <= 2.0:
			return [32.0, "qt"]
		if gal <= 5.0:
			return [64.0, "gal"]
		if gal <= 10.0:
			return [128.0, "gal"]
		return [640.0, "gal"]

	static func _fmt_num(v: float) -> String:
		return str(int(roundf(v))) if absf(v - roundf(v)) < 0.01 else "%.1f" % v

	# ── Drawing ──
	func _draw() -> void:
		var font: Font = get_theme_default_font()
		var cx: float = _cx()
		var by: float = _bottom_y()
		var ry: float = _rim_y()
		var hb: float = _w_bottom() * 0.5
		var ht: float = _w_top() * 0.5
		var bl := Vector2(cx - hb, by)
		var br := Vector2(cx + hb, by)
		var tl := Vector2(cx - ht, ry)
		var tr := Vector2(cx + ht, ry)

		# Base / handle (behind the glass)
		if kind == "pitcher":
			var hx0: float = tr.x - 2.0
			var handle := PackedVector2Array([
				Vector2(hx0, ry + 30), Vector2(hx0 + 30, ry + 34), Vector2(hx0 + 40, ry + 70),
				Vector2(hx0 + 34, ry + 150), Vector2(hx0 + 14, ry + 196), Vector2(cx + width_at_h(by - (ry + 206)) * 0.5, ry + 206)])
			draw_polyline(handle, GLASS, 7.0, true)
		else:
			var foot := PackedVector2Array([
				Vector2(cx - hb - 26, by + 14), Vector2(cx - hb - 10, by + 2), Vector2(cx + hb + 10, by + 2),
				Vector2(cx + hb + 26, by + 14), Vector2(cx - hb - 26, by + 14)])
			draw_colored_polygon(foot, Color(0.55, 0.70, 0.85, 0.35))
			draw_polyline(foot, GLASS, 2.0, true)

		# Glass interior
		draw_colored_polygon(PackedVector2Array([bl, tl, tr, br]), GLASS_FILL)

		# Liquid
		if fill_oz > 0.0:
			var fy: float = y_for_oz(fill_oz)
			var fh: float = half_w_at_y(fy)
			var liq := Color(accent.r, accent.g, accent.b, 0.82)
			draw_colored_polygon(PackedVector2Array([bl, Vector2(cx - fh, fy), Vector2(cx + fh, fy), br]), liq)
			# meniscus highlight
			draw_line(Vector2(cx - fh + 2, fy), Vector2(cx + fh - 2, fy), accent.lightened(0.45), 2.0)

		# Graduations — oz on the left
		var st: Vector2 = oz_steps()
		var n_minor: int = int(roundf(capacity_oz / st.y))
		for i in range(1, n_minor + 1):
			var oz: float = st.y * i
			var y: float = y_for_oz(oz)
			var lx: float = cx - half_w_at_y(y)
			var is_major: bool = absf(fmod(oz + 0.001, st.x)) < 0.01
			var tick_len: float = 16.0 if is_major else 8.0
			draw_line(Vector2(lx + 2, y), Vector2(lx + 2 + tick_len, y), TICK, 2.0 if is_major else 1.0)
			if is_major:
				draw_string(font, Vector2(lx + 21, y + 5), _fmt_num(oz), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TICK)
		# "oz" unit tag at the top of the scale
		var ycap: float = y_for_oz(capacity_oz)
		draw_string(font, Vector2(cx - half_w_at_y(ycap) + 21, ycap - 9), "oz", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(TICK, 0.6))

		# Pitcher: quarts / gallons on the right wall
		if kind == "pitcher":
			var rs: Array = pitcher_right_step()
			var step_oz: float = float(rs[0])
			var n: int = int(floorf(capacity_oz / step_oz + 0.001))
			for i in range(1, n + 1):
				var oz: float = step_oz * i
				var y: float = y_for_oz(oz)
				var rx: float = cx + half_w_at_y(y)
				draw_line(Vector2(rx - 2, y), Vector2(rx - 16, y), TICK, 2.0)
				var lab: String
				if String(rs[1]) == "qt":
					lab = ("%s gal" % _fmt_num(oz / 128.0)) if fmod(oz, 128.0) < 0.01 else ("%d qt" % int(roundf(oz / 32.0)))
				else:
					var g: float = oz / 128.0
					lab = ("½ gal" if absf(g - 0.5) < 0.01 else "%s gal" % _fmt_num(g))
				var tw: float = font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_string(font, Vector2(rx - 20 - tw, y + 5), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TICK)

		# Reference (standard) line — faint dashed, label on the right
		if ref_oz > 0.0 and ref_oz <= capacity_oz * 1.05:
			var yr: float = y_for_oz(ref_oz)
			var hw: float = half_w_at_y(yr)
			draw_dashed_line(Vector2(cx - hw, yr), Vector2(cx + hw + 8, yr), REF_COL, 2.0, 6.0)
			var rx_lab: float = cx + ht + (54.0 if kind == "pitcher" else 14.0)
			draw_string(font, Vector2(rx_lab, yr + 5), ref_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, REF_COL)

		# Target line — gold, full width, with an arrow + amount on the left
		if target_oz > 0.0:
			var yt: float = y_for_oz(minf(target_oz, capacity_oz * 1.05))
			var hwt: float = half_w_at_y(yt)
			draw_line(Vector2(cx - hwt - 10, yt), Vector2(cx + hwt, yt), TARGET_COL, 3.0)
			var ax: float = cx - ht - 12.0
			draw_colored_polygon(PackedVector2Array([Vector2(ax, yt - 6), Vector2(ax + 9, yt), Vector2(ax, yt + 6)]), TARGET_COL)
			var tl_txt: String = "%s oz" % _fmt_num(target_oz) if target_oz < 100.0 else "%d oz" % int(roundf(target_oz))
			var tw2: float = font.get_string_size(tl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(font, Vector2(ax - 6 - tw2, yt + 5), tl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, TARGET_COL)

		# Glass outline + rim + spout (drawn last so walls sit over the liquid)
		draw_line(bl, tl, GLASS, 3.0, true)
		draw_line(br, tr, GLASS, 3.0, true)
		draw_line(bl, br, GLASS, 3.0, true)
		draw_line(tl + Vector2(-3, 0), tr + Vector2(3, 0), GLASS, 3.0, true)
		draw_polyline(PackedVector2Array([tl + Vector2(0, 8), tl + Vector2(-12, -4), tl + Vector2(-3, 0)]), GLASS, 2.5, true)

		# Vessel name under it
		var name_txt: String
		if kind == "pitcher":
			name_txt = "Measuring pitcher · %s gal" % _fmt_num(capacity_oz / 128.0)
		else:
			name_txt = "Graduated cylinder · %s oz" % _fmt_num(capacity_oz)
		var nw: float = font.get_string_size(name_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, Vector2(cx - nw * 0.5, by + 34), name_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.7, 0.75, 0.8))
