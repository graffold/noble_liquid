# car_select_screen.gd — "Which car are you taking?" before a delivery.
#
# The whole fleet on a slow turntable, one car at a time, with its stats beside it.
#   Left / Right, LB / RB, or the ◀ ▶ buttons   next / previous car
#   A / Enter, or the big button                 pick it
#   B / Esc, or "Back"                           leave without changing cars
#   "Paint"                                      its colours and finish (kept in DeliveryRoutes.car_paint)
#   "Lights"                                     its headlight colour and underglow (kept there too)
#   "Windows"                                    its window tint and how much the glass reflects (kept there too)
#   "Upgrades"                                   buy motor and handling levels (DeliveryRoutes.car_upgrades)
#
#   open(index, packed_pallets, take_text)   index = the car to start on (DeliveryVehicleDatabase),
#                                 packed_pallets = pallets already loaded, so a car that
#                                 can't carry them all can say so
#                                 take_text = what the big button says
#   picked(index) / cancelled
# It only shows the cars you own (DeliveryRoutes.owned_cars).
#
# At the garage it's the same screen with every car on it, open_garage(): the big button buys
# the one on show, or makes it your delivery car. Paint and upgrades need a car that's yours.
class_name CarSelectScreen
extends CanvasLayer

signal picked(index: int)
signal cancelled

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")
const NLS := preload("res://scripts/ui/nl_style.gd")
const SPIN_SPEED := 0.55             # radians a second: a full turn in ~11 s
const START_YAW := 2.5               # nose toward the camera, three-quarter view
const PANEL_W := 400.0
const TURNTABLE_R := 3.0

## Every bar runs from the weakest car in the fleet to the strongest one with every upgrade.
const STATS := [["speed", "Top speed"], ["quick", "Quick off the line"], ["haul", "How much it hauls"],
	["steady", "Steady with a full pallet"]]

const FULL_UPGRADES := { "motor": VDB.MAX_UPGRADE, "handling": VDB.MAX_UPGRADE }
const BUY_AGAIN_MSEC := 400          # so one eager double press doesn't buy two levels

## A typical packed pallet, for the "steady with a full pallet" stat.
class SamplePallet:
	func total_weight() -> float:
		return 1000.0
	func center_of_mass() -> Dictionary:
		return { "weight": 1000.0, "x_bias": 0.0, "y_bias": 0.0, "height": 0.35 }

var garage := false                  # the garage: every car, and the big button buys
var index: int = 0
var _shown: Array = []               # the cars you can flip through (places in the database)
var _title: Label = null
var _back: Button = null
var _packed: int = 0
var _pushed: bool = false
var _table: Node3D = null
var _cars: Dictionary = {}           # index -> car already built, so flipping back is instant
var _fleet: Array = []               # stats per car, with the upgrades you own
var _range: Array = []               # stats of every car, stock and fully upgraded: what the bars run between
var _name: Label = null
var _count: Label = null
var _blurb: Label = null
var _facts: Label = null
var _warn: Label = null
var _bars: Dictionary = {}           # stat key -> { bar, value }
var _take: Button = null
var _card: PanelContainer = null
var _pager: HBoxContainer = null
var _paint_btn: Button = null
var _lights_btn: Button = null
var _windows_btn: Button = null
var _upgrades_btn: Button = null
var _paint_card: PanelContainer = null       # open while painting, choosing lights or windows, or buying upgrades
var _bought_at := -1000              # when you last bought an upgrade (msec)
var _paint_from: Button = null               # the button that opened it

func open(start_index: int, packed_pallets: int = 0, take_text: String = "Take this car") -> void:
	layer = 60                       # above outside-map HUDs (watershed buttons sit at 55)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_packed = packed_pallets
	MenuStack.push()
	_pushed = true
	for v in VDB.all_types():
		_fleet.append(stats_for(v, DeliveryRoutes.car_upgrades.get(v.display_name, {})))
		_range.append(stats_for(v))
		_range.append(stats_for(v, FULL_UPGRADES))
	_shown = range(_fleet.size()).filter(func(i): return garage or DeliveryRoutes.owns_car(VDB.at(i).display_name))
	_build_stage()
	_build_ui()
	_take.text = take_text
	_show_car(start_index if _shown.has(start_index) else int(_shown[0]))
	_take.grab_focus()

func open_garage() -> void:
	garage = true
	open(DeliveryRoutes.van_vehicle, (DeliveryRoutes.van_pallets as Array).size())
	_title.text = "Your garage"
	_back.text = "Close"

## The numbers on the card. They come from the same handling code the drive uses.
## upgrades = { "motor": level, "handling": level }.
static func stats_for(v, upgrades: Dictionary = {}) -> Dictionary:
	var dv := DeliveryVehicle.new(v.display_name)
	dv.wear_upgrades(upgrades)
	var empty: Dictionary = dv.final_handling()
	dv.add_pallet(SamplePallet.new())
	var loaded: Dictionary = dv.final_handling()
	return { "speed": float(empty["top_mph"]), "quick": float(empty["zero_to_sixty"]),
		"haul": v.capacity * v.pallet_slots, "steady": float(loaded["ssf"]),
		"power": v.base_power * (1.0 + VDB.POWER_PER_LEVEL * dv.power_level), "grip": float(empty["grip"]),
		"stop_ft": pow(60.0 * 0.44704, 2.0) / (2.0 * float(empty["brake_decel"])) / 0.3048 }

## 0..1 of the way from the fleet's weakest to its strongest.
func _score(key: String, i: int) -> float:
	var all: Array = _range.map(func(f): return f[key])
	var lo: float = all.min()
	var hi: float = all.max()
	var t: float = inverse_lerp(lo, hi, _fleet[i][key]) if hi > lo else 1.0
	return 1.0 - t if key == "quick" else t      # fewer seconds to 60 is better

# ── the turntable ────────────────────────────────────────────────────────────

func _build_stage() -> void:
	var box := SubViewportContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_4X
	box.add_child(sv)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = NLS.BOARD_DARK.darkened(0.25)
	var sky := Sky.new()             # not seen, but the paint and chrome reflect it
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.55, 0.66, 0.78)
	sm.sky_horizon_color = Color(0.95, 0.88, 0.76)
	sm.ground_horizon_color = Color(0.50, 0.42, 0.36)
	sm.ground_bottom_color = Color(0.22, 0.20, 0.20)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.45  # kept low with the lights below: brighter washes the paint out,
	                                 # and the car must match the colour you picked
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var key := DirectionalLight3D.new()          # house look: warm key, cool fill
	key.rotation = Vector3(deg_to_rad(-48), deg_to_rad(35), 0)
	key.light_color = Color(1.0, 0.94, 0.84)
	key.light_energy = 0.65
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 25.0
	sv.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-25), deg_to_rad(-120), 0)
	fill.light_color = Color(0.80, 0.88, 1.0)
	fill.light_energy = 0.25
	sv.add_child(fill)
	_table = Node3D.new()
	sv.add_child(_table)
	_table.rotation.y = START_YAW
	_disc(TURNTABLE_R + 0.12, 0.10, -0.07, NLS.GOLD.darkened(0.45))
	_disc(TURNTABLE_R, 0.10, -0.05, NLS.WOOD.darkened(0.35))
	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.position = Vector3(0, 3.1, 9.6)
	sv.add_child(cam)
	cam.look_at(Vector3(0, 0.55, 0))
	cam.h_offset = 1.45              # slide the car left, clear of the stats card
	cam.make_current()

func _disc(radius: float, height: float, y: float, col: Color) -> void:
	var d := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 96
	d.mesh = m
	d.position.y = y
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.7
	d.material_override = mat
	_table.add_child(d)

func _process(delta: float) -> void:
	if _table != null:
		_table.rotation.y += SPIN_SPEED * delta

# ── the card ─────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var title := Label.new()
	_title = title
	title.text = "Which car are you taking?"
	title.position = Vector2(40, 24)
	NLS.chalk_label(title, NLS.hand_font(), 38, NLS.GOLD)
	add_child(title)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", NLS.box(NLS.BOARD, NLS.WOOD, 4, 14, 20.0, 16.0))
	panel.position = Vector2(1280.0 - PANEL_W - 32.0, 32)
	panel.custom_minimum_size = Vector2(PANEL_W, 0)
	add_child(panel)
	_card = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	_name = _text(col, 34, NLS.GOLD)
	_name.add_theme_font_override("font", NLS.hand_font())
	_blurb = _text(col, 17, NLS.CHALK)
	_blurb.custom_minimum_size.y = 72.0          # three lines, so the card doesn't jump between cars
	col.add_child(HSeparator.new())
	for s in STATS:
		var row := HBoxContainer.new()
		col.add_child(row)
		var lbl := Label.new()
		lbl.text = s[1]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var val := Label.new()
		val.add_theme_color_override("font_color", NLS.GOLD)
		row.add_child(val)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 14)
		bar.max_value = 1.0
		bar.step = 0.0
		col.add_child(bar)
		_bars[s[0]] = { "bar": bar, "value": val }
	col.add_child(HSeparator.new())
	_facts = _text(col, 16, NLS.CHALK_SOFT)
	_facts.custom_minimum_size.y = 84.0
	_warn = _text(col, 15, NLS.PEACH)
	_warn.visible = _packed > 1                  # its space stays put, so the buttons don't jump
	_warn.custom_minimum_size.y = 48.0
	_take = Button.new()
	_take.text = "Take this car"
	_take.custom_minimum_size = Vector2(0, 48)
	_take.add_theme_font_size_override("font_size", 20)
	_take.pressed.connect(_big_button)
	col.add_child(_take)
	var custom := HBoxContainer.new()
	custom.add_theme_constant_override("separation", 8)
	col.add_child(custom)
	_paint_btn = _custom_button(custom, "Paint", _open_paint)
	_lights_btn = _custom_button(custom, "Lights", _open_lights)
	_windows_btn = _custom_button(custom, "Windows", _open_windows)
	_upgrades_btn = _custom_button(custom, "Upgrades", _open_upgrades)
	var back := Button.new()
	_back = back
	back.text = "Back"
	back.custom_minimum_size = Vector2(0, 38)
	back.pressed.connect(_cancel)
	col.add_child(back)

	var pager := HBoxContainer.new()
	pager.position = Vector2(250, 628)
	pager.add_theme_constant_override("separation", 16)
	add_child(pager)
	_pager = pager
	_pager_button(pager, "◀", -1)
	_count = Label.new()
	_count.custom_minimum_size = Vector2(190, 0)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count.add_theme_font_size_override("font_size", 20)
	pager.add_child(_count)
	_pager_button(pager, "▶", 1)

func _text(parent: Control, size: int, color: Color) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = PANEL_W - 48.0
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _custom_button(parent: Control, text: String, open_card: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(open_card)
	parent.add_child(b)
	return b

func _pager_button(parent: Control, text: String, dir: int) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(72, 48)
	b.add_theme_font_size_override("font_size", 22)
	b.focus_mode = Control.FOCUS_NONE            # Left / Right does this on keys and pad
	b.pressed.connect(_step.bind(dir))
	parent.add_child(b)

func _show_car(i: int) -> void:
	index = i
	var v = VDB.at(i)
	if not _cars.has(i):
		_cars[i] = CarDisplay.make(_table, v.display_name)
	for k in _cars:
		_cars[k].visible = k == i
	_name.text = v.display_name
	_blurb.text = v.blurb
	var mine: bool = DeliveryRoutes.owns_car(v.display_name)
	_count.text = "Car %d of %d" % [_shown.find(i) + 1, _shown.size()] + (("  ·  yours" if mine else "  ·  for sale") if garage else "")
	for b in [_paint_btn, _lights_btn, _windows_btn, _upgrades_btn]:
		b.disabled = not mine
	if garage:
		_show_price(v.display_name, mine)
	var st: Dictionary = _fleet[i]
	var words := { "speed": "%d mph" % roundi(st["speed"]), "quick": "0-60 in %.1f s" % st["quick"],
		"haul": "%d lb" % roundi(st["haul"]), "steady": "" }
	for key in _bars:
		var t: float = _score(key, i)
		_bars[key]["bar"].value = lerpf(0.12, 1.0, t)       # the weakest car still shows a sliver
		_bars[key]["value"].text = words[key]
	_bars["steady"]["value"].text = "leans" if _score("steady", i) < 0.34 else ("okay" if _score("steady", i) < 0.67 else "solid")
	var drive: String = { "RWD": "Rear-wheel drive: the back wheels push",
		"FWD": "Front-wheel drive: the front wheels pull", "AWD": "All-wheel drive: all four wheels grip" }[v.drivetrain]
	_facts.text = "• %d pallet%s, %s\n• %s\n• %d horsepower, %d lb empty" % [v.pallet_slots,
		"" if v.pallet_slots == 1 else "s", "up front" if v.pallet_mount == "front_trunk" else "in the back",
		drive, roundi(st["power"]), roundi(v.empty_weight)]
	_warn.modulate.a = 1.0 if _packed > v.pallet_slots else 0.0
	_warn.text = "You have %d pallets packed and this car carries %d. The extra beer goes back to be packed again." % [
		_packed, v.pallet_slots]

func _step(dir: int) -> void:
	_show_car(_shown[posmod(_shown.find(index) + dir, _shown.size())])

func _show_price(car: String, mine: bool) -> void:
	_take.disabled = false
	if mine:
		_take.text = "This is your delivery car ✔" if index == int(DeliveryRoutes.van_vehicle) else "Make this your delivery car"
		return
	var price: float = VDB.price_of(car)
	var short: float = price - EconomyManager.money
	_take.disabled = short > 0.0
	_take.text = "Buy it for $%s" % _dollars(price) if short <= 0.0 else "$%s ($%s short)" % [_dollars(price), _dollars(ceilf(short))]

## Take the car on show. At the garage: buy it, or make it your delivery car.
func _big_button() -> void:
	if not garage:
		_close()
		picked.emit(index)
		return
	if Time.get_ticks_msec() - _bought_at < BUY_AGAIN_MSEC:
		return
	var car: String = VDB.at(index).display_name
	if DeliveryRoutes.owns_car(car):
		DeliveryRoutes.set_van_vehicle(index)
	elif DeliveryRoutes.buy_car(car):
		_bought_at = Time.get_ticks_msec()
	_show_car(index)

# ── paint ────────────────────────────────────────────────────────────────────

## Swap the stats card for another one. The car keeps turning, and changes as you pick.
func _open_side_card(title_text: String, help: String, from: Button) -> VBoxContainer:
	_paint_from = from
	_card.visible = false
	_pager.visible = false
	_paint_card = PanelContainer.new()
	_paint_card.add_theme_stylebox_override("panel", NLS.box(NLS.BOARD, NLS.WOOD, 4, 14, 20.0, 16.0))
	_paint_card.position = _card.position
	_paint_card.custom_minimum_size = Vector2(PANEL_W, 0)
	add_child(_paint_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	_paint_card.add_child(col)
	var title := _text(col, 34, NLS.GOLD)
	title.add_theme_font_override("font", NLS.hand_font())
	title.text = title_text
	_text(col, 17, NLS.CHALK).text = help
	return col

func _done_button(col: Control) -> void:
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(0, 48)
	done.add_theme_font_size_override("font_size", 20)
	done.pressed.connect(_close_paint)
	col.add_child(done)

func _open_paint() -> void:
	var v = VDB.at(index)
	var col := _open_side_card("Paint the " + v.display_name,
		"Pick a part to choose its colour. Click a finish, or press left and right on it, to change it.", _paint_btn)
	var swatches := {}
	for slot in v.paint_slots:
		var row := HBoxContainer.new()
		col.add_child(row)
		var lbl := Label.new()
		lbl.text = slot[1]
		lbl.add_theme_font_size_override("font_size", 20)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var sw := ColorSwatchButton.new()
		sw.custom_minimum_size = Vector2(150, 48)
		sw.dialog_title = slot[1] + " colour"
		sw.dialog_beside = true
		sw.color = _paint_color(slot[0])
		sw.color_changed.connect(func(c: Color): _paint(slot[0], c))
		row.add_child(sw)
		swatches[slot[0]] = sw
	col.add_child(HSeparator.new())
	var finishes := [_finish_row(col, "Body finish", "finish"), _finish_row(col, "Wheel finish", "wheel_finish")]
	var reset := Button.new()
	reset.text = "Factory look"
	reset.custom_minimum_size = Vector2(0, 38)
	reset.pressed.connect(func():
		for key in swatches:
			swatches[key].color = _cars[index].factory_color(key)
			_paint(key, swatches[key].color)
		for b in finishes:
			_set_finish(b, ""))
	col.add_child(reset)
	_done_button(col)
	swatches.values()[0].grab_focus()

func _close_paint() -> void:
	_paint_card.queue_free()
	_paint_card = null
	_card.visible = true
	_pager.visible = true
	_paint_from.grab_focus()

# ── lights ───────────────────────────────────────────────────────────────────

func _open_lights() -> void:
	var col := _open_side_card("Light up the " + VDB.at(index).display_name,
		"Pick a colour for each. Mix makes any colour you like.", _lights_btn)
	var first := _color_chips(col, "Headlights", "headlight", "Stock", DeliveryVan3D.CarLights.COLORS)
	col.add_child(HSeparator.new())
	_color_chips(col, "Underglow", "underglow", "Off", DeliveryVan3D.CarLights.COLORS)
	col.add_child(HSeparator.new())
	_done_button(col)
	first.grab_focus()

## Ready-made colours for one thing, with "none" first and a mix-your-own last.
## on_change(picked) runs after every pick, or with false when a mix is cancelled. Returns the first button.
func _color_chips(parent: Control, text: String, key: String, none: String, colors: Array, on_change := Callable()) -> Button:
	var head := _text(parent, 20, NLS.CHALK)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	var mix := ColorSwatchButton.new()
	var show_pick := func():
		var now: String = _choice(key)
		var its_name: String = none if now == "" else "Your own mix"
		for c in colors:
			if c[1] == now:
				its_name = c[0]
		head.text = "%s: %s" % [text, its_name]
	var pick := func(value: String):
		_remember(key, value)
		if on_change.is_valid():
			on_change.call(true)
		show_pick.call()
	var off := Button.new()
	off.text = none
	off.add_theme_font_size_override("font_size", 15)
	_tint_chip(off, NLS.BOARD_DARK)
	off.pressed.connect(pick.bind(""))
	_chip(grid, off, none)
	for c in colors:
		var b := Button.new()
		_tint_chip(b, Color(c[1]))
		b.pressed.connect(func():
			mix.color = Color(c[1])          # mixing starts from the colour you have
			pick.call(c[1]))
		_chip(grid, b, c[0])
	mix.text = "Mix"
	mix.add_theme_font_size_override("font_size", 15)
	mix.add_theme_color_override("font_outline_color", Color.BLACK)
	mix.add_theme_constant_override("outline_size", 5)
	mix.dialog_title = text + " colour"
	mix.dialog_beside = true
	mix.color = Color.from_string(_choice(key), Color.WHITE)
	mix.color_changed.connect(func(c: Color): pick.call("#" + c.to_html(false)))
	mix.pressed.connect(func():              # cancelling puts back what was there, even "none"
		var before: Dictionary = DeliveryRoutes.car_paint.get(VDB.at(index).display_name, {}).duplicate()
		mix._dialog.cancelled.connect(func():
			DeliveryRoutes.car_paint[VDB.at(index).display_name] = before
			_remember(key, str(before.get(key, "")))
			show_pick.call()
			if on_change.is_valid():
				on_change.call(false)))
	_chip(grid, mix, "Mix your own")
	show_pick.call()
	return off

func _chip(grid: Control, b: Button, tip: String) -> void:
	b.custom_minimum_size = Vector2(54, 48)
	b.tooltip_text = tip
	grid.add_child(b)

func _tint_chip(b: Button, c: Color) -> void:
	for s: String in ["normal", "hover", "pressed", "focus"]:
		var lit: bool = s == "focus" or s == "hover"
		b.add_theme_stylebox_override(s, NLS.box(c, Color.WHITE if lit else Color(0, 0, 0, 0.5), 3 if lit else 1, 6, 4.0))

# ── windows ──────────────────────────────────────────────────────────────────

func _open_windows() -> void:
	var col := _open_side_card("Tint the " + VDB.at(index).display_name,
		"Pick how dark, what colour, and how much the glass reflects.", _windows_btn)
	var glass := DeliveryVan3D.CarWindows
	var shade := _choice_chips(col, "Shade", "window_shade", glass.SHADES)
	col.add_child(HSeparator.new())
	_color_chips(col, "Colour", "window_tint", "Smoke", glass.COLORS, func(picked_one: bool):
		if picked_one and _choice("window_shade") == "":     # stock glass has no tint to colour
			_remember("window_shade", "medium")
		shade["refresh"].call())
	col.add_child(HSeparator.new())
	_choice_chips(col, "Reflection", "window_shine", glass.SHINES)
	col.add_child(HSeparator.new())
	_done_button(col)
	shade["first"].grab_focus()

## One row of named choices, "Stock" first. options = { id: [name, ...] }.
## Returns { first button, refresh = shows the choice again after something else changed it }.
func _choice_chips(parent: Control, text: String, key: String, options: Dictionary) -> Dictionary:
	var head := _text(parent, 20, NLS.CHALK)
	var refresh := func():
		head.text = "%s: %s" % [text, options.get(_choice(key), ["Stock"])[0]]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	for id in [""] + options.keys():
		var b := Button.new()
		b.text = options.get(id, ["Stock"])[0]
		b.add_theme_font_size_override("font_size", 15)
		_tint_chip(b, NLS.BOARD_DARK)
		b.pressed.connect(func():
			_remember(key, id)
			refresh.call())
		_chip(row, b, b.text)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refresh.call()
	return { "first": row.get_child(0), "refresh": refresh }

# ── upgrades ─────────────────────────────────────────────────────────────────

func _open_upgrades() -> void:
	var v = VDB.at(index)
	var col := _open_side_card("Upgrade the " + v.display_name, "Upgrades stay on this car for good.", _upgrades_btn)
	var cash := _text(col, 20, NLS.GOLD)
	var rows: Array = []
	for kind in VDB.UPGRADES:
		col.add_child(HSeparator.new())
		rows.append(_upgrade_row(col, kind))
	var refresh := func():
		cash.text = "You have $" + _dollars(EconomyManager.money)
		for r in rows:
			_show_upgrade(r)
	for r in rows:
		r["buy"].pressed.connect(func():
			if Time.get_ticks_msec() - _bought_at < BUY_AGAIN_MSEC or not DeliveryRoutes.buy_upgrade(v.display_name, r["kind"]):
				return
			_bought_at = Time.get_ticks_msec()
			_fleet[index] = stats_for(v, DeliveryRoutes.car_upgrades[v.display_name])
			_show_car(index)                 # its bars, for when you go back
			refresh.call())
	refresh.call()
	col.add_child(HSeparator.new())
	_done_button(col)
	rows[0]["buy"].grab_focus()

func _upgrade_row(parent: Control, kind: String) -> Dictionary:
	var row := { "kind": kind, "pips": [] }
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	parent.add_child(top)
	row["head"] = Label.new()
	row["head"].add_theme_font_size_override("font_size", 20)
	row["head"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(row["head"])
	for i in VDB.MAX_UPGRADE:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(30, 14)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(pip)
		row["pips"].append(pip)
	row["what"] = _text(parent, 16, NLS.CHALK)
	row["what"].custom_minimum_size.y = 72.0        # three lines, so nothing jumps when you buy
	row["buy"] = Button.new()
	row["buy"].custom_minimum_size = Vector2(0, 44)
	parent.add_child(row["buy"])
	return row

func _show_upgrade(row: Dictionary) -> void:
	var v = VDB.at(index)
	var kind: String = row["kind"]
	var level: int = DeliveryRoutes.upgrade_level(v.display_name, kind)
	row["head"].text = "%s: %s" % [VDB.UPGRADES[kind], VDB.UPGRADE_NAMES[level]]
	for i in VDB.MAX_UPGRADE:
		row["pips"][i].add_theme_stylebox_override("panel", NLS.box(NLS.GOLD if i < level else NLS.BOARD_DARK, NLS.GOLD, 1, 4))
	var now: Dictionary = _fleet[index]
	var cost: float = DeliveryRoutes.upgrade_cost(v.display_name, kind)
	var owned: Dictionary = DeliveryRoutes.car_upgrades.get(v.display_name, {}).duplicate()
	owned[kind] = mini(level + 1, VDB.MAX_UPGRADE)
	var next: Dictionary = stats_for(v, owned)
	if kind == "motor":
		row["what"].text = "Top speed: %s mph\n0-60: %s s\nPower: %s hp" % [_change(now["speed"], next["speed"]),
			_change(now["quick"], next["quick"], "%.1f"), _change(now["power"], next["power"])]
	else:
		var stock: float = _range[index * 2]["grip"]
		row["what"].text = "Extra corner grip: %s%%\nStops from 60 mph in: %s ft\nSteadier with a full pallet" % [
			_change((now["grip"] / stock - 1.0) * 100.0, (next["grip"] / stock - 1.0) * 100.0), _change(now["stop_ft"], next["stop_ft"])]
	var short: float = cost - EconomyManager.money
	row["buy"].disabled = cost <= 0.0 or short > 0.0
	if cost <= 0.0:
		row["buy"].text = "Fully upgraded"
	elif short > 0.0:
		row["buy"].text = "%s: $%s ($%s short)" % [VDB.UPGRADE_NAMES[level + 1], _dollars(cost), _dollars(ceilf(short))]
	else:
		row["buy"].text = "Buy %s for $%s" % [VDB.UPGRADE_NAMES[level + 1], _dollars(cost)]

## "118 → 124", or just "124" when there's nothing left to buy.
static func _change(now: float, next: float, form: String = "%.0f") -> String:
	var a: String = form % now
	var b: String = form % next
	return a if a == b else a + " → " + b

static func _dollars(amount: float) -> String:
	var s := str(int(amount))
	for i in range(s.length() - 3, 0, -3):
		s = s.insert(i, ",")
	return s

func _paint_color(slot: String) -> Color:
	var mine: Dictionary = DeliveryRoutes.car_paint.get(VDB.at(index).display_name, {})
	var stock: Color = _cars[index].factory_color(slot)
	return Color.from_string(str(mine[slot]), stock) if mine.has(slot) else stock

## A finish button: A / click = the next one, left / right = back and forth.
func _finish_row(parent: Control, text: String, key: String) -> Button:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 20)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var b := Button.new()
	b.custom_minimum_size = Vector2(190, 44)
	b.set_meta("key", key)
	b.pressed.connect(_step_finish.bind(b, 1))
	b.gui_input.connect(func(e: InputEvent):
		var dir: int = int(_pressed(e, "ui_right")) - int(_pressed(e, "ui_left"))
		if dir != 0:
			_step_finish(b, dir)
		if dir != 0 or e.is_action("ui_left") or e.is_action("ui_right"):
			b.accept_event())            # keep left / right from moving to another button
	row.add_child(b)
	_set_finish(b, str(DeliveryRoutes.car_paint.get(VDB.at(index).display_name, {}).get(key, "")))
	return b

func _step_finish(b: Button, dir: int) -> void:
	var ids: Array = [""] + DeliveryVan3D.FINISHES.keys()
	_set_finish(b, ids[posmod(ids.find(b.get_meta("id")) + dir, ids.size())])

func _set_finish(b: Button, id: String) -> void:
	b.set_meta("id", id)
	b.text = "◀  %s  ▶" % DeliveryVan3D.FINISHES.get(id, "Factory")
	_remember(b.get_meta("key"), id)

## Paint one part of the car on show. Its factory colour = not repainted.
func _paint(slot: String, c: Color) -> void:
	_remember(slot, "" if c.is_equal_approx(_cars[index].factory_color(slot)) else "#" + c.to_html(false))

## What this car wears for one key ("" = factory).
func _choice(key: String) -> String:
	return str(DeliveryRoutes.car_paint.get(VDB.at(index).display_name, {}).get(key, ""))

## Keep one paint choice ("" = factory) and show it on the car.
func _remember(key: String, value: String) -> void:
	var car_name: String = VDB.at(index).display_name
	var mine: Dictionary = DeliveryRoutes.car_paint.get(car_name, {})
	if value == "":
		mine.erase(key)
	else:
		mine[key] = value
	if mine.is_empty():
		DeliveryRoutes.car_paint.erase(car_name)
	else:
		DeliveryRoutes.car_paint[car_name] = mine
	_cars[index].apply_paint(mine)

# ── input ────────────────────────────────────────────────────────────────────

func _input(e: InputEvent) -> void:
	if _paint_card != null:
		return                       # Left / Right belong to the colours now
	var dir := 0
	if _pressed(e, "ui_left") or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_LEFT_SHOULDER):
		dir = -1
	elif _pressed(e, "ui_right") or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_RIGHT_SHOULDER):
		dir = 1
	if dir != 0:
		_step(dir)
		get_viewport().set_input_as_handled()

## A stick sends many events while it's held over: only the first one counts.
func _pressed(e: InputEvent, action: String) -> bool:
	if e is InputEventJoypadMotion:
		return e.is_action_pressed(action) and Input.is_action_just_pressed(action)
	return e.is_action_pressed(action)

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel") or e.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if _paint_card != null:
			_close_paint()
		else:
			_cancel()

func _cancel() -> void:
	_close()
	cancelled.emit()

func _close() -> void:
	_pop()
	queue_free()

func _pop() -> void:
	if _pushed:
		_pushed = false
		MenuStack.pop()

func _exit_tree() -> void:
	_pop()
	DeliveryRoutes.cars_changed.emit()
