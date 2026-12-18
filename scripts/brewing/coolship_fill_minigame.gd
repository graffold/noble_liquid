# coolship_fill_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Hot knockout to the Sour Warehouse coolship (12-14, user asked).
#
# Sour wort is NOT chilled: it is pumped off the boil kettle near boiling, out
# through the Outside Transfer Panel, across the yard and into the open
# coolship in the OTHER building, where it cools overnight. The player starts
# the KO in the brewery, so this is a split, cut-away view:
#
#   BREWERY (kettle → pump → transfer panel in the wall)
#   → YARD (the transfer line between buildings)
#   → SOUR WAREHOUSE (louvred loft, coolship filling and steaming)
#
# The player runs the pump. Too fast and the hot wort splashes over the shallow
# pan's rim (lost wort); slower is safe but the pan sits longer and cools a
# little more during the fill. Finishes when the kettle is empty.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name CoolshipFillMinigame

signal fill_complete(result: Dictionary)
signal fill_cancelled

enum Phase { READY, PUMPING, DONE }

# ─── Tuning ──────────────────────────────────────────────────────────────────
## Real seconds to empty the kettle with the pump wide open.
const FULL_SPEED_SEC: float = 16.0
## Pump fraction above which hot wort starts splashing over the pan rim.
const SPLASH_AT: float = 0.8
## Share of the flow lost at a wide-open pump.
const SPLASH_MAX_LOSS: float = 0.12
const IDEAL_MIN: float = 0.45
const IDEAL_MAX: float = 0.75
## Wort leaves the kettle just off the boil.
const KETTLE_START_F: float = 205.0
## Kettle cools slowly with the lid open while it empties (°F / s).
const KETTLE_COOL_F_PER_SEC: float = 0.15
## Heat the transfer line loses crossing the yard.
const LINE_DROP_F: float = 4.0
## Open shallow pan heat loss to the room air (fraction of ΔT per second).
const PAN_COOL_K: float = 0.004

# ─── State ───────────────────────────────────────────────────────────────────
var phase: int = Phase.READY
var _recipe_name: String = ""
var _wort_color: Color = Color(0.85, 0.55, 0.15)
var _total_gal: float = 155.0
var kettle_gal: float = 155.0
var pan_gal: float = 0.0
var lost_gal: float = 0.0
var kettle_temp_f: float = KETTLE_START_F
var pan_temp_f: float = 0.0
var _air_f: float = 55.0
var pump: float = 0.0          # 0..1
var _fill_sec: float = 0.0

# ─── UI ──────────────────────────────────────────────────────────────────────
var _view: _FillView
var _dial: _PumpDial
var _kb_dials: Array = []
var _flow_lbl: Label
var _kettle_lbl: Label
var _pan_lbl: Label
var _level_lbl: Label
var _loss_lbl: Label
var _hint_lbl: Label
var _start_btn: Button
var _cancel_btn: Button


func start(config: Dictionary) -> void:
	_recipe_name = str(config.get("recipe_name", "Sour wort"))
	_total_gal = maxf(1.0, float(config.get("bbl", 5.0)) * 31.0)
	kettle_gal = _total_gal
	_wort_color = KoPathwayOverlay._srm_color(float(config.get("wort_srm", 6.0)))
	_air_f = float(config.get("air_temp_f", 55.0))
	_build_ui()
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	get_tree().paused = true
	_start_btn.grab_focus.call_deferred()


# ─── UI build ────────────────────────────────────────────────────────────────
func _build_ui() -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	name = "CoolshipFillMinigame"

	var bg := ColorRect.new()
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	NLStyle.dress_backdrop(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -600; panel.offset_right = 600
	panel.offset_top = -345; panel.offset_bottom = 345
	add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "Hot Knockout → Coolship — %s" % _recipe_name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	NLStyle.chalk_label(title, NLStyle.header_font(), 24, NLStyle.GOLD)
	vb.add_child(title)

	var sub := Label.new()
	sub.text = "No chilling — the wort runs out hot through the Outside Transfer Panel to the Sour Warehouse and cools overnight in the open pan."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", NLStyle.CHALK_SOFT)
	vb.add_child(sub)

	_view = _FillView.new()
	_view.game = self
	_view.custom_minimum_size = Vector2(1160, 400)
	vb.add_child(_view)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)

	# Pump dial
	var pump_col := VBoxContainer.new()
	pump_col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(pump_col)
	var pl := Label.new()
	pl.text = "Kettle Pump"
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pl.add_theme_color_override("font_color", Color(0.95, 0.6, 0.25))
	pump_col.add_child(pl)
	_dial = _PumpDial.new()
	_dial.turned.connect(func(v: float): pump = v if phase == Phase.PUMPING else 0.0)
	pump_col.add_child(_dial)
	var ph := Label.new()
	ph.text = "▲▼ / wheel / stick"
	ph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ph.add_theme_font_size_override("font_size", 10)
	ph.add_theme_color_override("font_color", NLStyle.CHALK_SOFT)
	pump_col.add_child(ph)
	_kb_dials = [_dial]
	_dial.set_selected(true)

	# Readouts
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 2)
	row.add_child(grid)
	_flow_lbl = _readout(grid, "Flow")
	_kettle_lbl = _readout(grid, "Kettle")
	_pan_lbl = _readout(grid, "Coolship")
	_level_lbl = _readout(grid, "In the pan")
	_loss_lbl = _readout(grid, "Splashed out")

	# Buttons + hint
	var bcol := VBoxContainer.new()
	bcol.add_theme_constant_override("separation", 6)
	bcol.custom_minimum_size = Vector2(360, 0)
	row.add_child(bcol)
	_hint_lbl = Label.new()
	_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_lbl.custom_minimum_size = Vector2(360, 54)
	_hint_lbl.add_theme_font_size_override("font_size", 14)
	bcol.add_child(_hint_lbl)
	_start_btn = Button.new()
	_start_btn.text = "Open Kettle Valve — Start Pump"
	_start_btn.custom_minimum_size = Vector2(0, 40)
	_start_btn.pressed.connect(_on_start_pressed)
	bcol.add_child(_start_btn)
	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.pressed.connect(_cancel)
	bcol.add_child(_cancel_btn)
	_refresh_labels()


func _readout(grid: GridContainer, name_txt: String) -> Label:
	var k := Label.new()
	k.text = name_txt
	k.add_theme_font_size_override("font_size", 13)
	k.add_theme_color_override("font_color", NLStyle.CHALK_SOFT)
	grid.add_child(k)
	var v := Label.new()
	v.custom_minimum_size = Vector2(120, 0)
	v.add_theme_font_size_override("font_size", 16)
	grid.add_child(v)
	return v


# ─── Flow ────────────────────────────────────────────────────────────────────
func _on_start_pressed() -> void:
	match phase:
		Phase.READY:
			phase = Phase.PUMPING
			_cancel_btn.visible = false
			_start_btn.visible = false
			pump = _dial.value
		Phase.DONE:
			_finish()

## Gallons per real second at the current pump setting.
func flow_gps() -> float:
	if phase != Phase.PUMPING:
		return 0.0
	return _total_gal / FULL_SPEED_SEC * pump

## Share of the flow splashing over the rim right now (0..SPLASH_MAX_LOSS).
func splash_share() -> float:
	if pump <= SPLASH_AT or pan_gal <= 0.0:
		return 0.0
	return SPLASH_MAX_LOSS * clampf((pump - SPLASH_AT) / (1.0 - SPLASH_AT), 0.0, 1.0)

## 0..1 how hot the wort in the pan is (drives the steam).
func pan_heat() -> float:
	return clampf((pan_temp_f - 110.0) / 95.0, 0.0, 1.0) if pan_gal > 0.0 else 0.0

func kettle_heat() -> float:
	return clampf((kettle_temp_f - 110.0) / 95.0, 0.0, 1.0) if kettle_gal > 0.5 else 0.0

func pan_fraction() -> float:
	return clampf(pan_gal / _total_gal, 0.0, 1.0)

## Simulation step — public so a headless test can drive it without frames.
func step(dt: float) -> void:
	# Pan always loses heat to the room once it holds wort.
	if pan_gal > 0.0:
		pan_temp_f -= (pan_temp_f - _air_f) * PAN_COOL_K * dt
	if phase != Phase.PUMPING:
		return
	_fill_sec += dt
	kettle_temp_f = maxf(_air_f, kettle_temp_f - KETTLE_COOL_F_PER_SEC * dt)
	var dg: float = minf(kettle_gal, flow_gps() * dt)
	if dg <= 0.0:
		return
	kettle_gal -= dg
	var lose: float = dg * splash_share()
	lost_gal += lose
	var land: float = dg - lose
	var in_f: float = kettle_temp_f - LINE_DROP_F
	if pan_gal <= 0.0:
		pan_temp_f = in_f
	else:
		pan_temp_f = (pan_temp_f * pan_gal + in_f * land) / (pan_gal + land)
	pan_gal += land
	if kettle_gal <= 0.01:
		kettle_gal = 0.0
		_on_kettle_empty()

func _on_kettle_empty() -> void:
	phase = Phase.DONE
	pump = 0.0
	_start_btn.text = "Leave It to Cool Overnight"
	_start_btn.visible = true
	_start_btn.grab_focus()


func _process(delta: float) -> void:
	var pad = get_node_or_null("/root/PadUI")
	if pad:
		pad.drive_dials(_kb_dials, delta)
	step(delta)
	_refresh_labels()
	if _view:
		_view.tick(delta)


func _refresh_labels() -> void:
	if _flow_lbl == null:
		return
	# Shown as a real-world rate: wide open empties the kettle in ~5 minutes.
	_flow_lbl.text = ("%d gal/min" % roundi(_total_gal / 5.0 * pump)) if phase == Phase.PUMPING else "pump off"
	_kettle_lbl.text = ("%d °F · %d gal" % [roundi(kettle_temp_f), roundi(kettle_gal)]) if kettle_gal > 0.0 else "empty"
	_pan_lbl.text = ("%d °F" % roundi(pan_temp_f)) if pan_gal > 0.0 else "cold & empty"
	_level_lbl.text = "%d gal (%d%%)" % [roundi(pan_gal), roundi(pan_fraction() * 100.0)]
	_loss_lbl.text = "%.1f gal" % lost_gal
	_loss_lbl.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if lost_gal > 0.05 else NLStyle.CHALK)
	_pan_lbl.add_theme_color_override("font_color", Color(1.0, 0.62, 0.25) if pan_gal > 0.0 else NLStyle.CHALK)
	var hint := ""
	var col: Color = NLStyle.CHALK
	match phase:
		Phase.READY:
			hint = "The kettle is hosed to the Outside Transfer Panel. Open the valve, then turn the pump up — hot wort splashes in a shallow pan."
		Phase.PUMPING:
			if pump <= 0.01:
				hint = "Turn the pump up (▲) to send the wort across the yard."
			elif pump > SPLASH_AT:
				hint = "Too fast! Hot wort is splashing over the coolship rim."
				col = Color(1.0, 0.45, 0.4)
			elif pump < IDEAL_MIN:
				hint = "Slow and gentle — safe, but the pan cools as it fills."
				col = NLStyle.SKY
			else:
				hint = "Good steady fill — watch the steam roll up to the louvres."
				col = NLStyle.MINT
		Phase.DONE:
			hint = "Kettle empty. %d gal steaming in the coolship at %d °F — it cools overnight with the louvres open." % [roundi(pan_gal), roundi(pan_temp_f)]
			col = NLStyle.GOLD
	_hint_lbl.text = hint
	_hint_lbl.add_theme_color_override("font_color", col)


# ─── Input ───────────────────────────────────────────────────────────────────
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	var key := event as InputEventKey
	match key.keycode:
		KEY_UP, KEY_W:
			_dial.nudge(1)
			get_viewport().set_input_as_handled()
		KEY_DOWN, KEY_S:
			_dial.nudge(-1)
			get_viewport().set_input_as_handled()


# ─── Close ───────────────────────────────────────────────────────────────────
func result() -> Dictionary:
	return {
		"lost_gal": lost_gal,
		"pan_gal": pan_gal,
		"pan_temp_f": pan_temp_f,
		"fill_seconds": _fill_sec,
	}

func _close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	get_tree().paused = false
	queue_free()

func _finish() -> void:
	var r := result()
	_close()
	fill_complete.emit(r)

func _cancel() -> void:
	if phase != Phase.READY:
		return
	_close()
	fill_cancelled.emit()


# ═════════════════════════════════════════════════════════════════════════════
# Pump dial
# ═════════════════════════════════════════════════════════════════════════════
class _PumpDial extends Control:
	signal turned(v: float)
	const STEP: float = 0.05
	var value: float = 0.0
	var selected: bool = false
	var _blink: float = 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(96, 96)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_selected(v: bool) -> void:
		selected = v
		queue_redraw()

	func nudge(dir: int) -> void:
		value = clampf(value + float(dir) * STEP, 0.0, 1.0)
		turned.emit(value)
		queue_redraw()

	func _process(delta: float) -> void:
		_blink += delta
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				nudge(1); accept_event()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				nudge(-1); accept_event()

	func _draw() -> void:
		var c := size / 2.0
		var r: float = minf(size.x, size.y) / 2.0 - 6.0
		draw_circle(c, r + 2.0, Color(0.12, 0.11, 0.10))
		draw_arc(c, r, 0.0, TAU, 48, Color(0.3, 0.28, 0.24), 2.0)
		# Ideal band (green) and splash band (red) round the rim.
		var a0: float = -PI / 2.0
		draw_arc(c, r - 3.0, a0 + TAU * CoolshipFillMinigame.IDEAL_MIN, a0 + TAU * CoolshipFillMinigame.IDEAL_MAX, 16, Color(0.45, 0.8, 0.5, 0.55), 6.0)
		draw_arc(c, r - 3.0, a0 + TAU * CoolshipFillMinigame.SPLASH_AT, a0 + TAU, 16, Color(0.95, 0.35, 0.3, 0.55), 6.0)
		var ang: float = a0 + TAU * value
		if value > 0.005:
			draw_arc(c, r - 12.0, a0, ang, 32, Color(0.95, 0.6, 0.25), 4.0)
		draw_line(c, c + Vector2(cos(ang), sin(ang)) * (r - 10.0), Color(0.98, 0.9, 0.8), 3.0)
		draw_circle(c, 5.0, Color(0.98, 0.9, 0.8))
		var f := ThemeDB.fallback_font
		draw_string(f, c + Vector2(-20, r * 0.55), "%d%%" % roundi(value * 100.0), HORIZONTAL_ALIGNMENT_CENTER, 40, 13, Color(0.95, 0.9, 0.8))
		if selected:
			var a: float = clampf(0.55 + 0.4 * sin(_blink * 7.0), 0.12, 0.95)
			draw_arc(c, r + 4.0, 0.0, TAU, 48, Color(1.0, 0.9, 0.2, a), 3.0)


# ═════════════════════════════════════════════════════════════════════════════
# Cut-away view: brewery | yard | sour warehouse
# ═════════════════════════════════════════════════════════════════════════════
class _FillView extends Control:
	var game: CoolshipFillMinigame
	var _t: float = 0.0
	var _flow_off: float = 0.0
	var _steam: Array = []      # {p: Vector2, v: Vector2, r0, r1, age, life, a}
	var _drops: Array = []      # splash droplets {p, v, age}
	var _rng := RandomNumberGenerator.new()
	var _ship_tex: Texture2D = null

	# Layout (view is 1160 × 400)
	const W := 1160.0
	const H := 400.0
	const WALL_A := 340.0       # brewery east wall
	const WALL_B := 520.0       # sour warehouse west wall
	const FLOOR_Y := 360.0
	const KETTLE := Rect2(60, 150, 150, 190)
	const PANEL_RECT := Rect2(300, 238, 34, 56)
	const SHIP_SCALE := 0.98
	# Coolship texture (537×399) pan interior, texture pixels.
	const PAN_TEX := Rect2(24, 122, 466, 196)
	const PAN_FLOOR_TOP := 150.0   # where the floor meets the inner back wall (tex y)
	const INLET_TEX := Vector2(70, 156)
	const LOFT_Y := 62.0         # transfer line along the warehouse loft
	const DROP := 58.0           # hose end height above the pan floor

	func _ready() -> void:
		_rng.seed = 1214
		var path := "res://assets/sour_equipment/coolship_idle.png"
		if ResourceLoader.exists(path):
			_ship_tex = load(path)
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ── geometry helpers ────────────────────────────────────────────────────
	func _ship_origin() -> Vector2:
		# Coolship art sits on the warehouse floor, centred in the warehouse.
		var w: float = 537.0 * SHIP_SCALE
		var h: float = 399.0 * SHIP_SCALE
		return Vector2(WALL_B + (W - WALL_B - w) / 2.0 + 10.0, FLOOR_Y + 22.0 - h)

	func _tex_to_view(p: Vector2) -> Vector2:
		return _ship_origin() + p * SHIP_SCALE

	func _pan_rect() -> Rect2:
		var a := _tex_to_view(PAN_TEX.position)
		return Rect2(a, PAN_TEX.size * SHIP_SCALE)

	func _inlet() -> Vector2:
		return _tex_to_view(INLET_TEX)

	## Transfer line, kettle outlet → pan inlet.
	func _pipe_path() -> PackedVector2Array:
		var inlet := _inlet()
		return PackedVector2Array([
			Vector2(KETTLE.end.x - 10, KETTLE.end.y - 22),   # kettle outlet
			Vector2(250, KETTLE.end.y - 22),                 # pump
			Vector2(250, 266), Vector2(PANEL_RECT.position.x, 266),   # up to the panel
			Vector2(WALL_A + 8, 266),                        # through the wall
			Vector2(WALL_A + 40, 266), Vector2(WALL_A + 40, LOFT_Y),   # yard riser
			Vector2(WALL_B + 30, LOFT_Y),                    # into the loft
			Vector2(inlet.x, LOFT_Y), Vector2(inlet.x, inlet.y - DROP),   # hose drops to the pan
		])

	# ── animation ───────────────────────────────────────────────────────────
	func tick(dt: float) -> void:
		_t += dt
		if game == null:
			return
		var flowing: bool = game.flow_gps() > 0.0
		if flowing:
			_flow_off += dt * (40.0 + 220.0 * game.pump)
		var pan := _pan_rect()
		var cover: Rect2 = _cover_rect()
		# Steam off the pan (more surface & heat → more steam).
		var rate: float = game.pan_heat() * (3.0 + 18.0 * clampf(cover.get_area() / pan.get_area(), 0.0, 1.0))
		var at_pan := func() -> Vector2: return Vector2(_rng.randf_range(cover.position.x, cover.end.x), _rng.randf_range(cover.position.y, cover.end.y))
		_emit(rate * dt, at_pan, 1.0)
		# Steam where the hot stream hits the pan.
		if flowing:
			var at_inlet := func() -> Vector2: return _inlet() + Vector2(_rng.randf_range(-12, 12), -6)
			_emit(10.0 * dt, at_inlet, 0.8)
		# Kettle breathing through its open manway.
		var at_kettle := func() -> Vector2: return Vector2(KETTLE.get_center().x + _rng.randf_range(-30, 30), KETTLE.position.y - 4)
		_emit(game.kettle_heat() * 6.0 * dt, at_kettle, 0.9)
		# Plume out of the warehouse louvres, outside.
		var at_louvre := func() -> Vector2: return Vector2(WALL_B + 6, 40 + _rng.randf_range(-6, 6))
		_emit(game.pan_heat() * 3.0 * dt, at_louvre, 0.7)
		# Splash droplets when the pump is too fast.
		if game.splash_share() > 0.0:
			for i in int(ceil(game.splash_share() * 120.0 * dt + _rng.randf())):
				var front := Vector2(_rng.randf_range(pan.position.x + 30, pan.end.x - 30), pan.end.y - 4)
				_drops.append({"p": front, "v": Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-140, -60)), "age": 0.0})
		for s in _steam:
			var sv: Vector2 = s["v"]
			sv.x += sin(_t * 1.3 + float(s["r1"])) * 6.0 * dt
			s["v"] = sv
			s["age"] = float(s["age"]) + dt
			s["p"] = (s["p"] as Vector2) + sv * dt
		_steam = _steam.filter(func(s): return s["age"] < s["life"])
		for d in _drops:
			var dv: Vector2 = d["v"]
			dv.y += 420.0 * dt
			d["v"] = dv
			d["age"] = float(d["age"]) + dt
			d["p"] = (d["p"] as Vector2) + dv * dt
		_drops = _drops.filter(func(d): return d["age"] < 0.8)
		queue_redraw()

	func _emit(n: float, where: Callable, strength: float) -> void:
		var count: int = int(n) + (1 if _rng.randf() < fmod(n, 1.0) else 0)
		for i in count:
			if _steam.size() > 260:
				return
			_steam.append({
				"p": where.call(),
				"v": Vector2(_rng.randf_range(-8, 8), _rng.randf_range(-34, -18)),
				"r0": _rng.randf_range(5, 10), "r1": _rng.randf_range(20, 38),
				"age": 0.0, "life": _rng.randf_range(2.0, 3.6), "a": 0.32 * strength,
			})

	## The part of the pan floor the wort has spread over (grows from the inlet).
	func _cover_rect() -> Rect2:
		var pan := _pan_rect()
		var f: float = game.pan_fraction() if game else 0.0
		if f <= 0.0:
			return Rect2(_inlet(), Vector2.ZERO)
		var spread: float = clampf(sqrt(f / 0.3), 0.0, 1.0)
		var inlet := _inlet()
		var r := Rect2(inlet - Vector2(20, 10), Vector2(40, 20))
		r = r.expand(inlet + (pan.end - inlet) * spread)
		r = r.expand(inlet + (pan.position - inlet) * spread)
		return r.intersection(pan)

	# ── drawing ─────────────────────────────────────────────────────────────
	func _draw() -> void:
		if game == null:
			return
		_draw_rooms()
		_draw_kettle()
		_draw_pipe()
		_draw_coolship()
		_draw_steam()
		for d in _drops:
			draw_circle(d["p"], 2.2, Color(game._wort_color, clampf(0.9 - float(d["age"]), 0.0, 1.0)))
		_draw_labels()

	func _draw_rooms() -> void:
		# Brewery interior
		draw_rect(Rect2(0, 0, WALL_A, H), Color(0.20, 0.22, 0.25))
		draw_rect(Rect2(0, FLOOR_Y, WALL_A, H - FLOOR_Y), Color(0.33, 0.34, 0.36))
		# Yard (dusk sky + gravel)
		draw_rect(Rect2(WALL_A, 0, WALL_B - WALL_A, H), Color(0.27, 0.32, 0.46))
		draw_rect(Rect2(WALL_A, FLOOR_Y + 6, WALL_B - WALL_A, H - FLOOR_Y), Color(0.30, 0.27, 0.22))
		for i in 18:
			draw_circle(Vector2(WALL_A + 8 + i * 10, FLOOR_Y + 14 + (i % 3) * 7), 1.6, Color(0.45, 0.41, 0.34))
		# Sour warehouse interior
		draw_rect(Rect2(WALL_B, 0, W - WALL_B, H), Color(0.24, 0.21, 0.19))
		draw_rect(Rect2(WALL_B, FLOOR_Y, W - WALL_B, H - FLOOR_Y), Color(0.36, 0.31, 0.26))
		# Louvre band over the coolship (night air in, steam out)
		var lv := Rect2(WALL_B + 40, 14, W - WALL_B - 80, 34)
		draw_rect(lv, Color(0.14, 0.17, 0.24))
		var y: float = lv.position.y + 4
		while y < lv.end.y:
			draw_line(Vector2(lv.position.x, y), Vector2(lv.end.x, y + 5), Color(0.5, 0.45, 0.38), 3.0)
			y += 8.0
		# Walls
		draw_rect(Rect2(WALL_A - 6, 0, 12, H), Color(0.52, 0.48, 0.44))
		draw_rect(Rect2(WALL_B - 6, 0, 12, H), Color(0.50, 0.40, 0.33))
		# Outside Transfer Panel on the brewery wall
		draw_rect(PANEL_RECT, Color(0.72, 0.74, 0.78))
		draw_rect(PANEL_RECT, Color(0.25, 0.26, 0.3), false, 2.0)
		for k in 3:
			draw_circle(PANEL_RECT.position + Vector2(17, 12 + k * 16), 4.5, Color(0.35, 0.36, 0.4))

	func _draw_kettle() -> void:
		var k := KETTLE
		var steel := Color(0.74, 0.76, 0.80)
		draw_rect(k, steel)
		draw_rect(Rect2(k.position.x, k.position.y, 18, k.size.y), Color(0.86, 0.88, 0.92))
		draw_rect(Rect2(k.end.x - 22, k.position.y, 22, k.size.y), Color(0.58, 0.60, 0.65))
		# Dome + open manway
		draw_colored_polygon(_ellipse(Vector2(k.get_center().x, k.position.y), k.size.x / 2.0, 22.0, PI, TAU), steel)
		draw_rect(Rect2(k.get_center().x - 26, k.position.y - 20, 52, 10), Color(0.25, 0.26, 0.3))
		# Legs
		draw_rect(Rect2(k.position.x + 10, k.end.y, 10, FLOOR_Y - k.end.y), Color(0.45, 0.46, 0.5))
		draw_rect(Rect2(k.end.x - 20, k.end.y, 10, FLOOR_Y - k.end.y), Color(0.45, 0.46, 0.5))
		# Sight window: the level drains as you pump.
		var win := Rect2(k.position.x + 34, k.position.y + 24, 30, k.size.y - 48)
		draw_rect(win, Color(0.1, 0.1, 0.12))
		var lvl: float = clampf(game.kettle_gal / game._total_gal, 0.0, 1.0)
		var lh: float = (win.size.y - 4) * lvl
		var wc: Color = game._wort_color.lerp(Color(1.0, 0.55, 0.2), 0.25 * game.kettle_heat())
		draw_rect(Rect2(win.position.x + 2, win.end.y - 2 - lh, win.size.x - 4, lh), wc)
		draw_rect(win, Color(0.3, 0.3, 0.34), false, 2.0)
		# Outlet valve + pump
		var pump_c := Vector2(250, KETTLE.end.y - 22)
		draw_circle(pump_c, 15, Color(0.35, 0.36, 0.42))
		var spin: float = _flow_off * 0.06
		for i in 3:
			var a: float = spin + i * TAU / 3.0
			draw_line(pump_c, pump_c + Vector2(cos(a), sin(a)) * 11, Color(0.9, 0.9, 0.95), 2.0)

	func _draw_pipe() -> void:
		var pts := _pipe_path()
		var hot := game.kettle_heat()
		for i in pts.size() - 1:
			draw_line(pts[i], pts[i + 1], Color(0.18, 0.18, 0.2), 11.0)
			draw_line(pts[i], pts[i + 1], Color(0.70, 0.72, 0.76).lerp(Color(0.95, 0.55, 0.3), 0.18 * hot), 7.0)
		# Moving wort through the line while the pump runs.
		if game.flow_gps() > 0.0 or game.phase == CoolshipFillMinigame.Phase.PUMPING:
			var dist: float = 0.0
			var wc: Color = game._wort_color.lerp(Color(1.0, 0.6, 0.25), 0.3)
			for i in pts.size() - 1:
				var a := pts[i]
				var b := pts[i + 1]
				var L: float = a.distance_to(b)
				if game.flow_gps() > 0.0:
					var s: float = fposmod(-_flow_off + dist, 22.0) - 22.0
					while s < L:
						var s0: float = maxf(s, 0.0)
						var s1: float = minf(s + 12.0, L)
						if s1 > s0:
							draw_line(a.lerp(b, s0 / L), a.lerp(b, s1 / L), wc, 4.0)
						s += 22.0
				dist += L
		# Falling stream from the hose into the pan.
		var inlet := _inlet()
		var hose_end := Vector2(inlet.x, inlet.y - DROP)
		draw_rect(Rect2(hose_end.x - 7, hose_end.y - 4, 14, 8), Color(0.25, 0.25, 0.28))
		if game.flow_gps() > 0.0:
			var w: float = 3.0 + 7.0 * game.pump
			var wob: float = sin(_t * 30.0) * 1.2
			draw_line(hose_end, inlet + Vector2(wob, 0), game._wort_color.lerp(Color(1, 0.7, 0.3), 0.3), w)
			# Ripples where it lands.
			for i in 3:
				var ph: float = fposmod(_t * 1.6 + i / 3.0, 1.0)
				draw_arc(inlet, 6.0 + ph * 34.0, 0, TAU, 24, Color(1, 0.9, 0.75, 0.5 * (1.0 - ph)), 1.5)

	func _draw_coolship() -> void:
		if _ship_tex:
			draw_texture_rect(_ship_tex, Rect2(_ship_origin(), Vector2(537, 399) * SHIP_SCALE), false)
		else:
			draw_rect(_pan_rect().grow(8), Color(0.55, 0.36, 0.22))
		var f: float = game.pan_fraction()
		if f <= 0.0:
			return
		var cover := _cover_rect()
		var depth: float = clampf((f - 0.3) / 0.7, 0.0, 1.0)
		var base := game._wort_color
		var heat := game.pan_heat()
		var col := base.lerp(Color(1.0, 0.62, 0.25), 0.22 * heat)
		col.a = lerpf(0.55, 0.93, clampf(f / 0.6, 0.0, 1.0))
		var blob := _puddle()
		draw_colored_polygon(blob, col)
		# Surface shimmer
		var y: float = cover.position.y + 10.0
		var i: int = 0
		while y < cover.end.y - 4.0:
			var xo: float = sin(_t * 1.5 + i) * 18.0
			var x0: float = cover.position.x + 20 + xo + (i % 3) * 30
			var x1: float = minf(cover.end.x - 20, x0 + 70 + (i % 2) * 50)
			if x1 > x0:
				draw_line(Vector2(x0, y), Vector2(x1, y), Color(1, 0.95, 0.8, 0.16), 2.0)
			y += 16.0
			i += 1
		# Leading edge of the spreading wort
		if depth <= 0.0:
			var edge := blob.duplicate()
			edge.append(blob[0])
			draw_polyline(edge, Color(1, 0.9, 0.7, 0.35), 2.0)

	func _draw_steam() -> void:
		for s in _steam:
			var t: float = s["age"] / s["life"]
			var r: float = lerpf(s["r0"], s["r1"], t)
			var a: float = s["a"] * sin(t * PI)
			draw_circle(s["p"], r, Color(1, 1, 1, a * 0.35))
			draw_circle(s["p"] + Vector2(r * 0.25, -r * 0.2), r * 0.7, Color(1, 1, 1, a * 0.45))
			draw_circle(s["p"] + Vector2(-r * 0.2, r * 0.1), r * 0.45, Color(1, 1, 1, a * 0.55))

	func _draw_labels() -> void:
		var f: Font = NLStyle.header_font()
		draw_string(f, Vector2(14, 30), "BREWERY", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, NLStyle.CHALK)
		draw_string(f, Vector2(WALL_A + 14, H - 10), "YARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, NLStyle.CHALK_SOFT)
		draw_string(f, Vector2(WALL_B + 14, H - 12), "SOUR WAREHOUSE — coolship loft", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, NLStyle.CHALK)
		var uf := ThemeDB.fallback_font
		draw_string(uf, Vector2(KETTLE.position.x, KETTLE.end.y + 16), "Boil kettle  %d °F" % roundi(game.kettle_temp_f), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, NLStyle.CHALK)
		draw_string(uf, Vector2(PANEL_RECT.position.x - 50, PANEL_RECT.position.y - 8), "Transfer Panel", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, NLStyle.CHALK_SOFT)
		if game.pan_gal > 0.0:
			var pr := _pan_rect()
			var col: Color = Color(1.0, 0.7, 0.35) if game.pan_temp_f > 150.0 else NLStyle.SKY
			var tp := Vector2(pr.get_center().x - 40, pr.end.y + 40)
			draw_string_outline(f, tp, "%d °F" % roundi(game.pan_temp_f), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color(0.1, 0.08, 0.07, 0.9))
			draw_string(f, tp, "%d °F" % roundi(game.pan_temp_f), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, col)

	## The wort on the pan floor: a wobbly pool spreading out from the inlet,
	## clipped to the pan; once it covers the floor, its surface climbs the
	## inner back wall as the pan deepens.
	func _puddle() -> PackedVector2Array:
		var pan := _pan_rect()
		var f: float = game.pan_fraction()
		var spread: float = clampf(sqrt(f / 0.3), 0.0, 1.0)
		var depth: float = clampf((f - 0.3) / 0.7, 0.0, 1.0)
		var floor_top: float = _tex_to_view(Vector2(0, PAN_FLOOR_TOP)).y
		var top: float = lerpf(floor_top, pan.position.y + 4.0, depth)
		var c := _inlet()
		var rx: float = maxf(16.0, pan.size.x * 1.35 * spread)
		var ry: float = maxf(9.0, pan.size.y * 1.35 * spread)
		var pts := PackedVector2Array()
		for i in 48:
			var a: float = TAU * i / 48.0
			var wob: float = 1.0 + (0.06 * sin(a * 5.0 + _t * 1.7) + 0.04 * sin(a * 9.0 - _t * 2.3)) * (1.0 - spread * 0.7)
			var p := c + Vector2(cos(a) * rx, sin(a) * ry) * wob
			p.x = clampf(p.x, pan.position.x + 2.0, pan.end.x - 2.0)
			p.y = clampf(p.y, top, pan.end.y - 2.0)
			if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 0.5:
				pts.append(p)
		return pts

	# ── shape helpers ───────────────────────────────────────────────────────
	func _ellipse(c: Vector2, rx: float, ry: float, a0: float, a1: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i in 25:
			var a: float = lerpf(a0, a1, i / 24.0)
			pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
		return pts

	func _rounded(r: Rect2, rad: float, closed: bool = false) -> PackedVector2Array:
		var pts := PackedVector2Array()
		rad = minf(rad, minf(r.size.x, r.size.y) / 2.0)
		var corners := [
			[r.position + Vector2(rad, rad), PI, PI * 1.5],
			[Vector2(r.end.x - rad, r.position.y + rad), PI * 1.5, TAU],
			[r.end - Vector2(rad, rad), 0.0, PI * 0.5],
			[Vector2(r.position.x + rad, r.end.y - rad), PI * 0.5, PI],
		]
		for c in corners:
			for i in 7:
				var a: float = lerpf(c[1], c[2], i / 6.0)
				pts.append(c[0] + Vector2(cos(a), sin(a)) * rad)
		if closed:
			pts.append(pts[0])
		return pts
