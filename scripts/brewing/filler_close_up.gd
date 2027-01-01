# filler_close_up.gd — inside the filler, in 3D: is every bottle or can under its head?
#   FillerCloseUp.open(line)
# Shows LineSim's filler as it is, with what HeadAlign says about each head: a ring at every
# mouth is green when the head will hit and red when it'll miss. The settings are beside it.
# While the line runs this is the real thing. Stopped, it tries it out with spare ones.
# Drag to look round, wheel (or triggers) to zoom. 1 unit = 100 mm.
class_name FillerCloseUp
extends CanvasLayer

const KIT := "res://assets/brewery/filler3d/filler_kit.glb"
const VIEWS := {"purge": "Purge", "fill": "Fill", "cap": "Close", "all": "Whole filler"}
const LIFT := {"purge": 0.75, "fill": 2.15, "cap": 0.55}      # how far each kind of head goes up
const GOOD := Color("52e07a")
const BAD := Color("ff5148")
const IDLE := Color("9aa3ad")
const MOVES := 7.0                 # how quick they slide along, units a second

var line: PackagingLine
var sim: LineSim
var test: LineSim                  # the same filler, tried out with spare ones
var slow := false
var view := "fill"
var down := false                  # looking down the tubes
var _under: CanvasLayer
var _box: SubViewportContainer
var _port: SubViewport
var _root: Node3D
var _cam: Camera3D
var _kit := {}                     # name → mesh
var _parts: Node3D                 # the machine; built again when it changes
var _built := ""
var _heads := {}                   # kind → [{at, head, ring, dot, line, stream, led}]
var _stars: Array = []              # [node, whose row, how many went past]
var _blades: Array = []            # [node, kind]
var _ones: Array = []              # every bottle, front first: {node, beer, cap, bad, level}
var _came := 0
var _threw := 0
var _shown: LineSim                # whose bottles those are
var _yaw := 12.0
var _pitch := -10.0
var _yaw_most := 75.0
var _far := 9.0
var _look := Vector3.ZERO
var _turning := false
var _t := 0.0
var _side: VBoxContainer           # (while building: the page being filled)
var _pages := {}                   # name → [its button, its page]
var _strokes := {}                 # kind → how far down its heads are, 0 to 1
var _drives: Array = []            # each motor in use: {m, y, cams, light, rows: [[kind, bar, rod]]}
var _live: Array[Callable] = []
var _views := {}
var _controls := {}                # what a click in the view picks → its control
var _say: Label
var _msg: Label
var _hint: Label
var _slow_btn: Button

static func open(pl: PackagingLine, under: CanvasLayer = null) -> FillerCloseUp:
	var scene := pl.get_tree().current_scene
	if not pl.is_own() or scene == null or scene.get_node_or_null("FillerCloseUp") != null:
		return null
	var m: FillerCloseUp = load("res://scripts/brewing/ring_close_up.gd").new() if RingFiller.is_on(pl.own) else FillerCloseUp.new()
	m.name = "FillerCloseUp"
	m.line = pl
	m._under = under
	scene.add_child(m)
	return m

func _ready() -> void:
	layer = 93
	process_mode = Node.PROCESS_MODE_ALWAYS
	sim = line.own_art().sim
	_set_up()
	if _under != null:
		_under.visible = false
	get_node("/root/MenuStack").push()
	_restart()
	_build_ui()
	_build_world()
	var first := "fill" if views().has("fill") else "all"
	_look_at(first)
	(_views[first] as Button).grab_focus.call_deferred()

## Lines from before players could set these.
func _set_up() -> void:
	if sim.align().is_empty():
		line.own["align"] = HeadAlign.fresh(sim.is_bottle).merged({"pitch": HeadAlign.width(sim.is_bottle), "side": 0.0}, true)
	if sim.drive().is_empty():
		a()["drive"] = HeadDrive.fresh()

# What another kind of filler has of its own (RingCloseUp).
func views() -> Dictionary:
	return VIEWS

func pages() -> Array:
	return [["Lining up", _build_side], ["Motors", _build_motors]]

func _counts(r: HBoxContainer) -> void:
	for h: String in LineSim.HEADS:
		_heads_row(r, h)

## When this changes the machine is built again.
func _looks() -> String:
	return str([a(), sim.heads("purge"), sim.heads("fill"), sim.heads("cap")])

func _all_well(s: LineSim) -> String:
	return "All lined up. The filler can do %.0f a minute." % s.per_minute(s.top_speed("filler"))

func a() -> Dictionary:
	return line.own["align"]

func shown() -> LineSim:
	return sim if line._run.is_running else test

## Try it out from empty: the same filler and settings, with everything round it quick.
func _restart() -> void:
	var own := {"belts": line.own["belts"].duplicate(true), "heads": line.own.get("heads", {}).duplicate(), "align": a(), "stacker": true,
		"levels": {"unload": 2, "labeler": 6, "packer": 2}}
	own["belts"][1]["across"] = 3
	test = LineSim.new(own, sim.is_bottle)

# ── The screen ────────────────────────────────────────────────────

func _title() -> String:
	return "Inside the filler"

func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -626; panel.offset_right = 626
	panel.offset_top = -350; panel.offset_bottom = 350
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var h := _row(v)
	_label(h, _title(), 22, NLStyle.GOLD).add_theme_font_override("font", NLStyle.title_font())
	_say = _label(h, "", 15)
	_say.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h = _row(v)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_theme_constant_override("separation", 14)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 800
	h.add_child(left)
	_box = SubViewportContainer.new()
	_box.stretch = true
	_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box.gui_input.connect(_on_view)
	_box.tooltip_text = "Drag to look round, wheel to zoom"
	left.add_child(_box)
	var r := _row(left)
	for k: String in views():
		_views[k] = _button(r, views()[k], _look_at.bind(k))
	_views["down"] = _button(r, "Look down the tubes", func() -> void:
		down = not down
		_look_at(view))
	r = _row(left)
	_counts(r)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	h.add_child(scroll)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(side)
	var tabs := _row(side)
	for page: Array in pages():
		_side = VBoxContainer.new()
		_side.add_theme_constant_override("separation", 4)
		_side.visible = _pages.is_empty()
		side.add_child(_side)
		_pages[page[0]] = [_button(tabs, page[0], _show_page.bind(page[0])), _side]
		page[1].call()
	_msg = _label(v, "", 13, NLStyle.GOLD)
	_hint = _label(v, "", 14, NLStyle.PEACH)
	_hint.custom_minimum_size.y = 40
	h = _row(v)
	_slow_btn = _button(h, "", func() -> void: slow = not slow)
	_button(h, "Back to the line", _close)

func _build_side() -> void:
	var one := sim.thing(false)
	_label(_side, "Stop them", 16, NLStyle.GOLD)
	var two := GridContainer.new()
	two.columns = 2
	_side.add_child(two)
	for n in HeadAlign.GATES.size():
		var g: Dictionary = HeadAlign.GATES[n]
		var b := _button(two, "", _buy.bind("gate", n))
		b.tooltip_text = g["about"]
		if n == 1:
			_controls["gate"] = b
		_live.append(func() -> void:
			var mine := int(a()["gate"]) == n
			b.text = "%s  %s" % [g["name"], "(fitted)" if mine else ("$%d" % g["price"] if g["price"] > 0 else "free")]
			b.modulate.a = 1.0 if mine else 0.7)
	var about := _label(_side, "", 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void: about.text = HeadAlign.GATES[int(a()["gate"])]["about"])
	_label(_side, "Line them up", 16, NLStyle.GOLD)
	var wide := HeadAlign.width(sim.is_bottle)
	_controls["pitch"] = _knob("pitch", wide - HeadAlign.OFF_MOST, wide + HeadAlign.OFF_MOST, 0.25, func(x: float) -> String: return "Heads %.2f mm apart. A %s is %d mm wide." % [x, one, wide])
	_controls["side"] = _knob("side", -HeadAlign.OFF_MOST, HeadAlign.OFF_MOST, 0.25, func(x: float) -> String: return "Railings: right in the middle" if x == 0.0 else "Railings: %.2f mm too far %s" % [absf(x), "forward" if x > 0.0 else "back"])
	_controls["settle"] = _knob("settle", 0.0, HeadAlign.SETTLE_MOST, 0.05, func(x: float) -> String: return "Stand still for %.2f s first" % x)
	(_controls["settle"] as Control).tooltip_text = "Too short and they still wobble. Too long and the filler slows down."
	_label(_side, "Cap on foam", 16, NLStyle.GOLD)
	_controls["foam"] = _knob("foam", 0.0, HeadAlign.FOAM_MOST, 0.05, _foam_words)
	_controls["jet"] = _extra("jet", "foam jet", HeadAlign.JET_PRICE, "Water, thin as a hair, makes it foam again right before it's closed.")
	_label(_side, "Don't keep them waiting", 16, NLStyle.GOLD)
	for w: Array in [["wait_t", "Purged, waiting for beer", HeadAlign.PURGE_HOLDS], ["foam_t", "Full, waiting for a cap", HeadAlign.OPEN_HOLDS]]:
		var l := _label(_side, "", 13)
		_live.append(func() -> void:
			var t := float(shown().live.get(w[0], 0.0))
			l.text = "%s: %.1f s. Fine up to %d s." % [w[1], t, w[2]]
			l.add_theme_color_override("font_color", GOOD if t <= w[2] else BAD))
	_label(_side, "After that air creeps in. The green inside a purged one is its CO2: it sinks and turns red as the air gets in.", 12, NLStyle.CHALK_SOFT)
	_label(_side, "Make sure", 16, NLStyle.GOLD)
	_label(_side, "Sensors that hold the heads back until a %s stands in place:" % one, 12, NLStyle.CHALK_SOFT)
	var three := _row(_side)
	for n in HeadAlign.EYES.size():
		var e: Dictionary = HeadAlign.EYES[n]
		var pick := _button(three, "", _buy.bind("eyes", n))
		if n == 1:
			_controls["eyes"] = pick
		_live.append(func() -> void:
			var mine := int(a()["eyes"]) == n
			pick.text = "%s\n%s" % [e["name"], "(fitted)" if mine else ("$%d" % e["price"] if n > 0 else "free")]
			pick.modulate.a = 1.0 if mine else 0.7)
	var sees := _label(_side, "", 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void: sees.text = str(HeadAlign.EYES[int(a()["eyes"])]["about"]).replace("%s", one))
	_controls["guides"] = _extra("guides", "centering guides", HeadAlign.GUIDES_PRICE, "A soft bell on each head that nudges the mouth into line. Forgives 4 mm more.")

## How many heads of one kind, bought and taken off here.
func _heads_row(r: HBoxContainer, h: String) -> void:
	var words := _label(r, "", 13)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	words.autowrap_mode = TextServer.AUTOWRAP_OFF
	var less := _button(r, "–", _set_heads.bind(h, -1))
	less.tooltip_text = "Take one off"
	var more := _button(r, "", _set_heads.bind(h, 1))
	more.tooltip_text = LineSim.HEADS[h]["about"]
	for b: Button in [less, more]:
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
	less.custom_minimum_size.x = 34
	more.custom_minimum_size.x = 76
	_live.append(func() -> void:
		var n := sim.heads(h)
		words.text = "%s: %d" % [sim.head_name(h), n]
		words.add_theme_color_override("font_color", NLStyle.GOLD if h == sim.slowest_heads() else NLStyle.CHALK)
		less.disabled = n <= 1
		more.disabled = n >= int(LineSim.HEADS[h]["max"])
		more.text = "+  $%d" % LineSim.HEADS[h]["price"] if n >= int(LineSim.HEADS[h]["start"]) else "+")

func _set_heads(h: String, by: int) -> void:
	var n := sim.heads(h)
	sim.set_heads(h, n + by)
	if not OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		sim.set_heads(h, n)
		_msg.text = "You can't afford that yet."
		return
	_restart()
	_shown = null
	_look_at(view if view == "all" else h)

func _foam_words(x: float) -> String:
	if a().get("jet", false):
		return "Close them right away: the jet makes the foam"
	var at := x + sim.head_takes("cap")
	var how := "just as it reaches the top" if at >= HeadAlign.FOAM_UP * 0.92 and at <= HeadAlign.FOAM_UP + HeadAlign.FOAM_STAYS + 0.08 else ("before the foam is up" if at < HeadAlign.FOAM_UP else "after the foam has dropped")
	return "Close them %.2f s after filling: %s" % [at, how]

func _show_page(which: String) -> void:
	for k: String in _pages:
		_pages[k][1].visible = k == which
	_look_at(view)

const CO2 := Color(0.05, 1.0, 0.75)
const STALE := Color(1.0, 0.25, 0.25)
const COLORS := [Color("e8b04a"), Color("4fc3b0"), Color("e2705a")]

## What moves the heads: each row picks one of three motors, and each motor what it is.
func _build_motors() -> void:
	_label(_side, "Pressing caps on takes real power, and more for every capper. Heads on the same motor go down together: fewer motors to mend, but they wait for each other.", 12, NLStyle.CHALK_SOFT)
	for h: String in LineSim.HEADS:
		var r := _row(_side)
		_label(r, sim.head_name(h), 14)
		for m in 3:
			var b := _button(r, "Motor %d" % (m + 1), _set_motor.bind(h, m))
			for st: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
				b.add_theme_color_override(st, COLORS[m])
			_live.append(func() -> void: b.modulate.a = 1.0 if HeadDrive.motor(sim.drive(), h) == m else 0.45)
	for m in 3:
		var box := VBoxContainer.new()
		_side.add_child(box)
		_label(box, "Motor %d" % (m + 1), 16, COLORS[m])
		var r := _row(box)
		for n in HeadDrive.KINDS.size():
			var k: Dictionary = HeadDrive.KINDS[n]
			var b := _button(r, "", _set_kind.bind(m, n))
			b.tooltip_text = k["about"]
			_live.append(func() -> void:
				var mine := int(sim.drive()["kinds"][m]) == n
				b.text = "%s  %s" % [k["short"], "(fitted)" if mine else ("$%d" % k["price"] if k["price"] > 0 else "free")]
				b.modulate.a = 1.0 if mine else 0.7)
		var words := _label(box, "", 12)
		_live.append(func() -> void:
			var d := sim.drive()
			var mine := HeadDrive.rows(d, m)
			box.visible = not mine.is_empty()
			if mine.is_empty():
				return
			var load_ := sim.strain(mine[0])
			words.text = "%s Uses %d%% of its power. %d%% worn." % [HeadDrive.kind(d, m)["about"], roundi(load_ * 100.0), roundi(float(shown().live.get("wear", {}).get(str(m), 0.0)) * 100.0)]
			words.add_theme_color_override("font_color", NLStyle.CHALK_SOFT if load_ <= 1.0 else NLStyle.PEACH))

func _set_motor(h: String, m: int) -> void:
	_change_drive(func(d: Dictionary) -> void: d[h] = m)

func _set_kind(m: int, n: int) -> void:
	_change_drive(func(d: Dictionary) -> void:
		d["kinds"][m] = n)

func _change_drive(how: Callable) -> void:
	var was: Dictionary = sim.drive().duplicate(true)
	how.call(sim.drive())
	if not OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		a()["drive"] = was
		_msg.text = "You can't afford that yet."
		return
	for s: LineSim in [sim, test]:
		s.live["loose"] = 0.0
	test.live["broke"] = {}
	test.live["wear"] = {}
	_changed()

func _knob(key: String, from: float, upto: float, step: float, words: Callable) -> HSlider:
	var l := _label(_side, "", 13)
	var s := HSlider.new()
	s.min_value = from
	s.max_value = upto
	s.step = step
	s.custom_minimum_size = Vector2(120, 20)
	s.value = float(a().get(key, 0.0))
	s.value_changed.connect(func(x: float) -> void:
		a()[key] = x
		_changed())
	_side.add_child(s)
	_live.append(func() -> void: l.text = words.call(float(a().get(key, 0.0))))
	return s

func _extra(key: String, what: String, price: int, about: String) -> Button:
	var b := _button(_side, "", func() -> void: _buy(key, not a().get(key, false)))
	_label(_side, about, 12, NLStyle.CHALK_SOFT)
	_live.append(func() -> void: b.text = "Take off the %s" % what if a().get(key, false) else "Fit %s%s  $%d" % ["a " if key == "jet" else "", what, price])
	return b

func _label(to: Control, text: String, size: int, col := NLStyle.CHALK) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	to.add_child(l)
	return l

func _row(to: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	to.add_child(h)
	return h

func _button(to: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 30)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(func() -> void:
		_msg.text = ""
		action.call())
	to.add_child(b)
	return b

func _buy(key: String, v: Variant) -> void:
	var was: Variant = a().get(key, false)
	a()[key] = v
	if OwnLineBuilder.settle(line.own, get_node("/root/EconomyManager")):
		_changed()
	else:
		a()[key] = was
		_msg.text = "You can't afford that yet."

## What went wrong before doesn't count any more, and the spare ones in it now get another go.
func _changed() -> void:
	if shown() == test:
		for h: String in LineSim.HEADS:
			test.row(h)["miss"] = []
		for o: Dictionary in _ones:
			o["bad"] = false
	for s: LineSim in [sim, test]:
		for k: String in ["waste", "air", "cap_air", "wait_air", "slip"]:
			s.live[k] = 0.0
		for h: String in LineSim.HEADS:
			s.row(h)["blind"] = false
			if int(s.row(h)["work"]) == 0:
				s.row(h)["still"] = 0.0

# ── The machine ───────────────────────────────────────────────────

func _build_world() -> void:
	_port = SubViewport.new()
	_port.own_world_3d = true
	_port.msaa_3d = Viewport.MSAA_4X
	_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_box.add_child(_port)
	_root = Node3D.new()
	_port.add_child(_root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2b2119")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cfd8e6")
	env.ambient_light_energy = 0.3
	var we := WorldEnvironment.new()
	we.environment = env
	_root.add_child(we)
	for l: Array in [[Vector3(-48, -32, 0), 0.55, Color("fff1d8")], [Vector3(-20, 140, 0), 0.15, Color("c4d6ff")]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		sun.light_specular = 0.5
		sun.light_color = l[2]
		sun.shadow_enabled = l[1] > 0.5
		sun.shadow_opacity = 0.6
		_root.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 34.0
	_root.add_child(_cam)
	var kit: Node = load(KIT).instantiate()
	for m: Node in kit.find_children("*", "MeshInstance3D", true, false):
		_kit[str(m.name)] = (m as MeshInstance3D).mesh
	kit.free()

func _wide() -> float:
	return HeadAlign.width(sim.is_bottle) * 0.01

func _tall() -> float:
	return 2.30 if sim.is_bottle else 1.22

## Where the first of each row stands; they go on to the left from there.
func _front(h: String) -> float:
	var w := _wide()
	match h:
		"cap": return 0.0
		"fill": return -(sim.heads("cap") + 1.6) * w
	return _front("fill") - (sim.heads("fill") * 2.4 + 1.0) * w

func _put(key: String, to: Node3D, at := Vector3.ZERO, mat: Material = null) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _kit.get(key)
	m.position = at
	m.material_override = mat
	to.add_child(m)
	return m

static func _glow(col: Color, clear := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	if clear:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _shape(mesh: Mesh, to: Node3D, at: Vector3, col: Color, clear := false) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = at
	m.material_override = _glow(col, clear)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(m)
	return m

static func _rod(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	return c

func _build_machine() -> void:
	if is_instance_valid(_parts):
		_parts.queue_free()
	_parts = Node3D.new()
	_root.add_child(_parts)
	_heads.clear()
	_blades.clear()
	_stars.clear()
	var w := _wide()
	var from := _front("purge") - (sim.heads("purge") + 3.0) * w
	var tall := (_tall() + 3.6) / 4.0
	var x := from
	while x < 4.0 * w:
		_put("bed", _parts, Vector3(x + 0.5, 0, 0))
		var mid := x + 0.5
		var kind := "purge" if mid < _front("purge") + w else ("fill" if mid < _front("fill") + w else "cap")
		_put("back_" + kind, _parts, Vector3(mid, 0, 0)).scale.y = tall
		for s: float in [-1.0, 1.0]:                    # railings: they carry the row to one side
			_put("rail", _parts, Vector3(mid, 0.45, s * (w * 0.5 + 0.05) + float(a()["side"]) * 0.01))
		x += 1.0
	for h: String in LineSim.HEADS:
		_heads[h] = []
		var key := "head_" + ("seam" if h == "cap" and not sim.is_bottle else h)
		for k in sim.heads(h):
			var at := Vector3(_front(h) - k * (float(a()["pitch"]) * 0.01), _tall(), 0)
			var head := Node3D.new()
			head.position = at + Vector3(0, LIFT[h], 0)
			_parts.add_child(head)
			var body := _put(key, head)
			var bell: MeshInstance3D = _put("bell", head) if a()["guides"] else null
			var ring := TorusMesh.new()
			ring.inner_radius = 0.17 if sim.is_bottle else 0.30
			ring.outer_radius = ring.inner_radius + 0.035
			var d := {"at": at, "head": head, "body": body, "bell": bell,
				"ring": _shape(ring, _parts, at + Vector3(0, 0.03, 0), IDLE),
				"dot": _shape(_rod(0.055, 0.02), _parts, at + Vector3(0, 0.06, 0), IDLE),
				"line": _shape(_rod(0.008, LIFT[h] + 0.1), _parts, at + Vector3(0, LIFT[h] * 0.5, 0), IDLE),
				"stream": _shape(_rod(0.045, _tall()), _parts, at - Vector3(0, _tall() * 0.5, 0), Color(0.97, 0.68, 0.18) if h == "fill" else Color(0.9, 0.95, 1.0, 0.45), h != "fill")}
			d["stream"].visible = false
			if h != "cap" and HeadAlign.watched(a(), k, sim.heads(h)):
				_put("eye", _parts, Vector3(at.x, 0, 0))
				var led := SphereMesh.new()
				led.radius = 0.05
				led.height = 0.1
				d["led"] = _shape(led, _parts, Vector3(at.x, 1.18, 0.90), IDLE)
			_heads[h].append(d)
	_build_drives()
	var gate := int(a()["gate"])
	for h: String in ["purge", "fill"]:
		if gate >= 1:
			_gate(h, _front(h) + w * 0.5, gate)
		if gate >= 3:
			if gate == HeadAlign.STAR:
				_star(h, _front(h) - sim.heads(h) * w)
			else:
				_gate(h, _front(h) - (sim.heads(h) - 0.5) * w - 0.12, gate)
	if a().get("jet", false):
		for p: Dictionary in _heads["cap"]:
			_put("jet", _parts, p["at"] + Vector3(-w * 0.5, 0, 0))

## Each motor turns a shaft above the rows it moves, and a cam on it pushes each row's bar down.
func _build_drives() -> void:
	_drives.clear()
	var w := _wide()
	for m in 3:
		var mine := HeadDrive.rows(sim.drive(), m)
		if mine.is_empty():
			continue
		var y := _tall() + 3.5 + (0.5 if mine == ["purge", "cap"] else 0.0)   # over the one between them
		var paint := StandardMaterial3D.new()
		paint.albedo_color = COLORS[m]
		paint.roughness = 0.4
		var from := INF
		var upto := -INF
		var d := {"m": m, "y": y, "cams": [], "rows": []}
		for h: String in mine:
			var mid := _front(h) - (sim.heads(h) - 1) * w * 0.5
			from = minf(from, mid)
			upto = maxf(upto, _front(h) + w * 0.5)
			var bar := _put("rail", _parts, Vector3(mid, y, -0.36), paint)
			bar.scale = Vector3(sim.heads(h) * w, 2.0, 2.0)
			var rod := _put("rail", _parts, Vector3(mid, y, -0.36), paint)
			rod.rotation.z = PI / 2.0
			d["rows"].append([h, bar, rod])
			var cam := _put("cam", _parts, Vector3(mid, y, -0.36))
			cam.scale = Vector3(1.6, 1.6, 1.6)
			d["cams"].append(cam)
		upto += 0.45
		var shaft := _put("rail", _parts, Vector3((from + upto) * 0.5, y, -0.36))
		shaft.scale = Vector3(upto - from, 2.2, 2.2)
		_put(["motor_air", "motor_electric", "motor_press"][int(sim.drive()["kinds"][m])], _parts, Vector3(upto, y, -0.36))
		var ball := SphereMesh.new()
		ball.radius = 0.09
		ball.height = 0.18
		d["light"] = _shape(ball, _parts, Vector3(upto + 0.2, y + 0.62, -0.1), GOOD)
		_drives.append(d)

func _show_drives(s: LineSim) -> void:
	for d: Dictionary in _drives:
		var down_ := 0.0
		for r: Array in d["rows"]:
			var h: String = r[0]
			down_ = maxf(down_, _strokes.get(h, 0.0))
			var top: float = _heads[h][0]["head"].position.y + (1.2 if h == "cap" else 0.95)
			r[1].position.y = top
			r[1].visible = not down
			r[2].position.y = (top + d["y"]) * 0.5
			r[2].scale = Vector3(maxf(d["y"] - top, 0.05), 1.6, 1.6)
			r[2].visible = not down
		for c: Node3D in d["cams"]:
			c.rotation.x = PI - down_ * PI
			c.visible = not down
		var out := float(s.live.get("broke", {}).get(str(d["m"]), 0.0)) > 0.0
		(d["light"].material_override as StandardMaterial3D).albedo_color = BAD if out and fmod(_t, 0.6) < 0.4 else (IDLE if out else GOOD)

## Its motor goes down for another row: it goes along, whether there's anything under it or not.
func _along_with(h: String) -> float:
	var out := 0.0
	for o: String in HeadDrive.rows(sim.drive(), HeadDrive.motor(sim.drive(), h)):
		out = maxf(out, _strokes.get(o + "_own", 0.0))
	return out

## Ten pockets, each as wide as a bottle: it stands in front of the row and turns them past.
func _star(h: String, x: float) -> void:
	var r := 10.0 * _wide() / TAU
	var n := _put("star", _parts, Vector3(x, 0.62, r))
	n.scale = Vector3(r, 1, r)
	_put("star_post", _parts, Vector3(x, 0, r))
	_stars.append([n, h, -1.0])

func _gate(h: String, x: float, kind: int) -> void:
	_put("gate", _parts, Vector3(x, 0, 0))
	_blades.append([_put("blade", _parts, Vector3(x, 0, 0)), h])
	if kind >= 2:                                        # it counts: an eye beside it
		_put("eye", _parts, Vector3(x + 0.36, -0.35, 0))

# ── The bottles ───────────────────────────────────────────────────

func _new_one(x: float) -> Dictionary:
	var n := Node3D.new()
	n.position = Vector3(x, 0, 0)
	_root.add_child(n)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.55, 0.30, 0.12, 0.42) if sim.is_bottle else Color(0.80, 0.86, 0.92, 0.40)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.roughness = 0.12
	glass.metallic_specular = 0.8
	var beer := StandardMaterial3D.new()
	beer.albedo_color = Color(0.97, 0.66, 0.16)
	beer.emission_enabled = true
	beer.emission = Color(0.45, 0.24, 0.02)
	var gas := StandardMaterial3D.new()
	gas.albedo_color = CO2
	gas.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var out := {"node": n, "bad": false, "level": 0.0, "co2": 0.0, "mist": gas,
		"gas": _put("beer_bottle" if sim.is_bottle else "beer_can", n, Vector3.ZERO, gas),
		"beer": _put("beer_bottle" if sim.is_bottle else "beer_can", n, Vector3.ZERO, beer),
		"glass": _put("bottle" if sim.is_bottle else "can", n, Vector3.ZERO, glass),
		"cap": _put("crown" if sim.is_bottle else "lid", n), "age": -1.0,
		"foam": _put("foam_bottle" if sim.is_bottle else "foam_can", n, Vector3(0, 1.98 if sim.is_bottle else 1.08, 0)),
		"head": _put("froth_bottle" if sim.is_bottle else "froth_can", n, Vector3(0, _tall(), 0))}
	out["foam"].visible = false
	out["head"].visible = false
	out["cap"].visible = false
	out["beer"].visible = false
	out["gas"].visible = false
	return out

## The CO2 in a purged one, sinking as air gets back in.
func _gas(o: Dictionary) -> void:
	var c := float(o["co2"])
	o["gas"].visible = c > 0.03 and o["level"] <= 0.03
	o["gas"].scale = Vector3(1, maxf(c, 0.03), 1)
	(o["mist"] as StandardMaterial3D).albedo_color = STALE.lerp(CO2, smoothstep(0.3, 0.95, c))

func _held(s: LineSim) -> int:
	return s.held("cap") + s.held("fill") + s.held("purge")

## As many here as the filler holds: new ones come in on the left, the front ones go.
func _match(s: LineSim) -> void:
	var came := int(s.live.get("came", 0))
	var threw := int(s.live.get("rejects", 0))
	if _shown != s or came < _came or came - _came > 40:
		for o: Dictionary in _ones:
			o["node"].queue_free()
		_ones.clear()
		_shown = s
		_came = came
		_threw = threw
	for n in came - _came:
		_ones.append(_new_one(_front("purge") - (s.heads("purge") + 3.0) * _wide()))
	_came = came
	for n in threw - _threw:
		for o: Dictionary in _ones:
			if o["bad"]:
				_ones.erase(o)
				_throw(o["node"])
				break
	_threw = threw
	while _ones.size() > _held(s):
		var o: Dictionary = _ones.pop_front()
		var t := create_tween()
		t.tween_property(o["node"], "position:x", 4.0 * _wide(), 0.35)
		t.tween_callback(o["node"].queue_free)
	while _ones.size() < _held(s):
		var o := _new_one(0.0)
		o["new"] = true
		_ones.append(o)

## Up the neck, over the top, and down again.
func _foam(o: Dictionary) -> void:
	var t := float(o["age"])
	var up := HeadAlign.foam(t) if t >= 0.0 else 0.0
	var over := clampf((t - HeadAlign.FOAM_UP * 0.85) / 0.15, 0.0, 1.0) * clampf((HeadAlign.FOAM_UP + HeadAlign.FOAM_STAYS + 0.1 - t) / 0.12, 0.0, 1.0)
	o["foam"].visible = up > 0.02 and not o["bad"]
	o["foam"].scale = Vector3(1, maxf(up, 0.02), 1)
	o["head"].visible = over > 0.02 and not o["bad"]
	o["head"].scale = Vector3.ONE * maxf(over, 0.02) * (0.75 if o["cap"].visible else 1.0)

## How much is left in the `k`th one waiting for beer.
func _co2(s: LineSim, k: int) -> float:
	var w := s.purged()
	return 1.0 - HeadAlign.leaked(w[k]) if k < w.size() else 1.0

## Into the bin at the front.
func _throw(n: Node3D) -> void:
	var t := create_tween().set_parallel()
	t.tween_property(n, "position", n.position + Vector3(0.2, 0.5, 1.6), 0.25)
	t.tween_property(n, "rotation:x", 1.4, 0.5)
	t.chain().tween_property(n, "position", n.position + Vector3(0.3, -5.0, 2.2), 0.45)
	t.chain().tween_callback(n.queue_free)

func _place(o: Dictionary, to: Vector3, d: float) -> void:
	var n: Node3D = o["node"]
	n.position = to if o.has("new") else n.position.move_toward(to, MOVES * d * maxf(1.0, absf(to.x - n.position.x)))
	o.erase("new")

func _show_row(s: LineSim, h: String, from: int, d: float) -> int:
	var r := s.row(h)
	var on: int = int(r["work"]) + int(r["out"])
	var under: int = on if on > 0 else mini(int(r["in"]), s.heads(h))
	var off: Array = r.get("off", [])
	var miss: Array = r.get("miss", [])
	var still := float(r.get("still", 0.0))
	var set_ := on > 0 or still > 0.0                     # they've stopped: say how they stand
	var busy: bool = int(r["work"]) > 0
	var u := clampf(1.0 - (float(r["t"]) - s.between()) / s.head_takes(h), 0.0, 1.0) if busy else (1.0 if int(r["out"]) > 0 else 0.0)
	var w := _wide()
	for k in s.heads(h):
		var p: Dictionary = _heads[h][k]
		var here := k < under and from + k < _ones.size()
		var bad: bool = here and set_ and k < miss.size() and miss[k]
		if here:
			var o: Dictionary = _ones[from + k]
			var x: float = p["at"].x + float(off[k]) * 0.01 if set_ and k < off.size() else _front(h) - k * w
			_place(o, Vector3(x, 0, float(a()["side"]) * 0.01), d)
			var swing := HeadAlign.wobble(a(), s.is_bottle, float(s.belt(0)["speed"]), still) if still > 0.0 and h != "cap" else 0.0
			o["node"].rotation.z = sin(_t * 26.0 + k * 2.0) * swing * 0.012
			if h == "purge" and on > 0:
				o["co2"] = 0.0 if bad else (u if busy else _co2(s, int(s.row("fill")["in"]) + k))
			elif h == "fill" and on == 0:
				o["co2"] = minf(o["co2"], _co2(s, k))
			if busy and h != "purge":
				o["bad"] = o["bad"] or bad
			if h == "fill":
				o["level"] = smoothstep(0.2, 0.8, u) * (0.35 if bad else 1.0)
				if int(r["out"]) > 0:
					o["age"] = float(r.get("since", 0.0))
			elif h == "cap":
				o["level"] = maxf(o["level"], 1.0 if not o["bad"] else 0.35)
				if not o["cap"].visible:                   # closed: the foam stays as it was
					o["age"] = float(s.row("fill").get("since", 0.0)) if not a().get("jet", false) else (HeadAlign.FOAM_UP + 0.12 if on > 0 else o["age"])
				if on > 0 and here and not bad and HeadAlign.air_in(a(), float(s.row("fill").get("since", 0.0))) > 0.3:
					bad = true
				o["cap"].visible = o["cap"].visible or u > 0.6
				o["cap"].rotation.z = 0.35 if bad else 0.0
		var col := IDLE if not here or not set_ else (BAD if bad else GOOD)
		for q: String in ["ring", "dot", "line"]:
			(p[q].material_override as StandardMaterial3D).albedo_color = col
		p["ring"].position.x = _ones[from + k]["node"].position.x if here else p["at"].x
		p["ring"].position.z = _ones[from + k]["node"].position.z if here else 0.0
		p["body"].visible = not down
		if p["bell"] != null:
			p["bell"].visible = not down
		p["line"].visible = not down and not busy
		# down, its work, and up again; one that misses only gets as far as the shoulder
		var low: float = 0.0 if not bad or h == "purge" else (2.0 if h == "fill" else 0.12)
		var stroke := (smoothstep(0.0, 0.5, u) if h == "cap" else smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.75, 1.0, u))) if busy else 0.0
		if k == 0:
			_strokes[h + "_own"] = stroke if busy else maxf(float(_strokes.get(h + "_own", 0.0)) - d * 4.0, 0.0)
			_strokes[h] = maxf(_strokes[h + "_own"], _along_with(h))
		p["head"].position.y = _tall() + lerpf(LIFT[h], low, _strokes[h])
		p["stream"].visible = busy and bad and h != "cap" and not down
		if p.has("led"):
			(p["led"].material_override as StandardMaterial3D).albedo_color = GOOD if here and set_ and k < off.size() and Vector2(off[k], a()["side"]).length() <= HeadAlign.SEES else IDLE
	var spare := int(r["in"]) - (under if on == 0 else 0)
	var room := s.heads("fill") * 1.3 * w
	for j in spare:
		if from + under + j < _ones.size():
			if h == "fill":
				_ones[from + under + j]["co2"] = minf(_ones[from + under + j]["co2"], _co2(s, (under if on == 0 else 0) + j))
			_place(_ones[from + under + j], Vector3(_front(h) - s.heads(h) * w - 0.3 - j * minf(w, room / spare), 0, 0), d)
	return from + under + spare

func _process(real: float) -> void:
	if not is_instance_valid(line) or not line.is_own():
		return
	var s := shown()
	var d := real * (0.25 if slow and s == test else 1.0)
	_t += d
	if s == test:
		test.step(minf(d, 0.2))
	var now := _looks()
	if now != _built:
		_built = now
		_build_machine()
	_show(s, d)
	_move_camera(real)
	_words(s)

func _show(s: LineSim, d: float) -> void:
	_match(s)
	var n := _show_row(s, "cap", 0, d)
	n = _show_row(s, "fill", n, d)
	_show_row(s, "purge", n, d)
	for o: Dictionary in _ones:
		o["beer"].visible = o["level"] > 0.03
		_foam(o)
		_gas(o)
		o["beer"].scale = Vector3(1, maxf(o["level"], 0.03), 1)
	for b: Array in _blades:                               # shut while its row is held
		var r := s.row(b[1])
		b[0].position.z = move_toward(b[0].position.z, 0.75 if int(r["out"]) > 0 else 0.0, d * 6.0)
	_show_drives(s)
	for w: Array in _stars:                                # one pocket on for each that goes in
		var r := s.row(w[1])
		var on: int = int(r["work"]) + int(r["out"])
		var waiting: int = int(r["in"]) - (0 if on > 0 else mini(int(r["in"]), s.heads(w[1])))
		var past: int = _came - waiting - (s.held("purge") if w[1] == "fill" else 0)
		w[2] = float(past) if w[2] < 0.0 or absf(past - w[2]) > 30.0 else move_toward(w[2], past, d * MOVES / _wide())
		w[0].rotation.y = -w[2] * TAU / 10.0

func _words(s: LineSim) -> void:
	for c in _live:
		c.call()
	for k: String in _pages:
		_pages[k][0].modulate.a = 1.0 if _pages[k][1].visible else 0.65
	for k: String in _views:
		_views[k].modulate.a = 1.0 if k == view or (k == "down" and down) else 0.65
	_slow_btn.text = "Full speed" if slow else "Slow it down to watch"
	_slow_btn.disabled = s == sim
	_say.text = "%s  Lost lately: %d%%. Air left in: %d%%." % ["The real thing, running." if s == sim else "Trying it out with spare %s." % s.thing(), roundi(float(s.live.get("waste", 0.0)) * 100.0), roundi(s.air_share() * 100.0)]
	_hint.text = s.align_hint(true)
	_hint.add_theme_color_override("font_color", NLStyle.CHALK if _hint.text == "" else NLStyle.PEACH)
	if _hint.text == "":
		_hint.text = _all_well(s)

# ── Looking round ─────────────────────────────────────────────────

func _middle(k: String) -> Vector3:
	var w := _wide()
	var y := _tall() * 0.5 + (0.9 if not _pages["Motors"][1].visible else (1.6 if k == "all" else 2.2))
	if k == "all":
		return Vector3((_front("purge") - (sim.heads("purge") - 1) * w) * 0.5 + 1.2 * w, y, 0)
	return Vector3(_front(k) - (sim.heads(k) - 1) * w * 0.5, y, 0)

func _look_at(k: String) -> void:
	view = k
	var w := _wide()
	var span := (-_front("purge") + sim.heads("purge") * w) if k == "all" else sim.heads(k) * w
	_pitch = -86.0 if down else -9.0
	_yaw = 0.0 if down else (4.0 if k == "all" else 14.0)
	if _pages["Motors"][1].visible and not down:             # the motors are up on top
		span += 0.0 if k == "all" else 4.4
	_far = maxf(span * 1.15 + (4.0 if k == "all" else 1.5), 5.0 if down else 8.5)

func _move_camera(d: float) -> void:
	for dev in Input.get_connected_joypads():
		var pull := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
		if absf(pull) > 0.12:
			_zoom(exp(-pull * 1.6 * d))
	var to := _middle(view)
	if down:
		to.y = _tall()
	_look = to if _look == Vector3.ZERO else _look.lerp(to, minf(d * 7.0, 1.0))
	_cam.rotation_degrees = Vector3(_pitch, _yaw, 0)
	_cam.position = _look + _cam.basis.z * _far

func _zoom(by: float) -> void:
	_far = clampf(_far * by, 2.0, 40.0)

func _on_view(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom(0.89)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom(1.12)
		elif e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			_turning = e.pressed
			if e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_pick(e.position)
	elif e is InputEventMouseMotion and _turning:
		_yaw = clampf(_yaw - e.relative.x * 0.3, -_yaw_most, _yaw_most)
		_pitch = clampf(_pitch - e.relative.y * 0.3, -88.0, 20.0)

## Click a part: go to what sets it.
func _pick(at: Vector2) -> void:
	var best := ""
	var near := 34.0
	var spots: Array = _blades.map(func(b: Array) -> Array: return ["gate", b[0].position + Vector3(0.1, 0.5, 1.0)])
	for h: String in _heads:
		for p: Dictionary in _heads[h]:
			spots.append(["pitch", p["head"].position + Vector3(0, 0.5, 0)])
			if p.has("led"):
				spots.append(["eyes", p["led"].position])
	for s: Array in spots:
		if not _cam.is_position_behind(s[1]) and _cam.unproject_position(s[1]).distance_to(at) < near:
			near = _cam.unproject_position(s[1]).distance_to(at)
			best = s[0]
	if best != "":
		(_controls[best] as Control).grab_focus()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _close() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	line._store_tier_state()
	get_node("/root/MenuStack").pop()
	if is_instance_valid(_under):
		_under.visible = true
		_under.call("back_from_table", "filler")
	queue_free()
