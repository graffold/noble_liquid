# barrel_fill_minigame.gd
# ─────────────────────────────────────────────────────────────────────────────
# Fill barrels by hand, straight off a finished fermenter (user 12-28).
#
# The tool is a Bulldog: a steel wand that seats in the barrel's bung hole, with the hose from
# the fermenter on top. Hook up the hose, seat the Bulldog, open the valve. You can't see into a
# barrel, so foam coming out of the bung is how you know it's full. Close the valve, bung it, and
# move the Bulldog to the next one. Leave the valve open and the beer foams away on the floor;
# close it early and the barrel is short. Stop whenever you like: the rest stays in the fermenter.
#
# The 3D barrel, Bulldog, hose and foam are assets/props/barrel_filling.glb.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer
class_name BarrelFillMinigame

signal finished(gals: Array, lost_gal: float)

enum Phase { HOOK, SEAT, CLOSED, OPEN, MOVING, DONE }

# ─── Tuning ──────────────────────────────────────────────────────────────────
const FILL_SEC := 7.0              # real seconds to fill one barrel
const FILL_SEC_MANY := 4.0         # …when there's a long row of them
const MANY := 9
const FOAM_GRACE_SEC := 1.5        # it foams this long before you lose real beer
const FOAM_LOSS_GPS := 1.0         # gal a second on the floor after that
const MOVE_SEC := 0.7
const SPACING := 1.3               # m between barrels
const LOOK := preload("res://scripts/logistics/cargo_look.gd")
const MODEL := "res://assets/props/barrel_filling.glb"
const SEATED := 0.07               # how far the Bulldog goes down into the bung hole
const WAND_TOP := 1.23
const HOSE_END := Vector3(0.895, 0.018 + SEATED, -1.1)
const HOSE_R := 0.016
const HOSE_RED := Color(0.62, 0.16, 0.13)
const BUNG := Vector3(0, 0.775, 0)

# ─── State ───────────────────────────────────────────────────────────────────
var phase: int = Phase.HOOK
var tank_gal := 0.0
var barrels := 1                   # empty barrels on hand
var filled: Array = []             # gallons in each finished barrel
var gal := 0.0                     # in the barrel under the Bulldog
var lost_gal := 0.0
var foam_sec := 0.0
var _name := "Beer"
var _move_t := 0.0
var _t := 0.0

# ─── UI ──────────────────────────────────────────────────────────────────────
var _hint: Label
var _meter: Label
var _tank_lbl: Label
var _count: Label
var _lost: Label
var _main_btn: Button
var _bung_btn: Button
var _stop_btn: Button

# ─── 3D ──────────────────────────────────────────────────────────────────────
var _row: Node3D                   # the barrels, sliding past the Bulldog
var _rig: Node3D                   # Bulldog + hose
var _handle: Node3D
var _stream: Node3D
var _foam: Array = []              # the foam at the bung
var _drips: Array = []             # [mesh, start delay, side] running down the staves
var _models := {}                  # barrel number → its model


## config: { recipe_name, srm, tank_gal, barrels, tank_art (Texture2D) }
func start(config: Dictionary) -> void:
	_name = str(config.get("recipe_name", "Beer"))
	tank_gal = float(config.get("tank_gal", 0.0))
	barrels = maxi(1, int(config.get("barrels", 1)))
	_build_ui(KoPathwayOverlay._srm_color(float(config.get("srm", 35.0))), config.get("tank_art"))
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	get_tree().paused = true
	_refresh()
	_main_btn.grab_focus.call_deferred()


func _build_ui(beer: Color, tank_art: Texture2D) -> void:
	layer = 91
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "Filling Barrels: %s" % _name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", NLStyle.GOLD)
	vb.add_child(title)

	var box := SubViewportContainer.new()
	box.stretch = true
	box.custom_minimum_size = Vector2(1160, 440)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(box)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.handle_input_locally = false
	box.add_child(vp)
	_build_world(vp, beer, tank_art)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 2)
	row.add_child(grid)
	_count = _readout(grid, "Barrel")
	_meter = _readout(grid, "Flow meter")
	_tank_lbl = _readout(grid, "In the fermenter")
	_lost = _readout(grid, "Foamed away")
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(400, 60)
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 15)
	row.add_child(_hint)
	var btns := VBoxContainer.new()
	btns.custom_minimum_size = Vector2(330, 0)
	btns.add_theme_constant_override("separation", 6)
	row.add_child(btns)
	_main_btn = _button(btns, 44, _on_main)
	_bung_btn = _button(btns, 34, _bung)
	_stop_btn = _button(btns, 34, _finish)


func _readout(grid: GridContainer, text: String) -> Label:
	var k := Label.new()
	k.text = text
	k.add_theme_font_size_override("font_size", 13)
	k.add_theme_color_override("font_color", NLStyle.CHALK_SOFT)
	grid.add_child(k)
	var v := Label.new()
	v.custom_minimum_size = Vector2(110, 0)
	v.add_theme_font_size_override("font_size", 16)
	grid.add_child(v)
	return v


func _button(parent: Node, h: float, what: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, h)
	b.pressed.connect(what)
	parent.add_child(b)
	return b


# ─── The cellar floor in 3D ──────────────────────────────────────────────────
func _build_world(vp: SubViewport, beer: Color, tank_art: Texture2D) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.20, 0.17, 0.15)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.72, 0.76, 0.88)
	env.environment.ambient_light_energy = 0.4
	vp.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, -32, 0)
	key.light_color = Color(1.0, 0.93, 0.82)
	key.light_energy = 0.62
	key.shadow_enabled = true
	vp.add_child(key)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.5, 1.5, 3.5), Vector3(0.5, 0.74, 0))
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(16, 8)
	floor_mesh.mesh = plane
	floor_mesh.material_override = LOOK._toon(Color(0.36, 0.33, 0.31))
	vp.add_child(floor_mesh)
	if tank_art:                                  # the fermenter the hose runs to
		var fv := Sprite3D.new()
		fv.texture = tank_art
		fv.pixel_size = 2.6 / tank_art.get_height()
		fv.position = Vector3(1.85, 1.25, -1.5)
		fv.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vp.add_child(fv)
	_row = Node3D.new()
	vp.add_child(_row)
	_rig = Node3D.new()
	vp.add_child(_rig)

	var whole: Node3D = (load(MODEL) as PackedScene).instantiate()
	for n in whole.find_children("*", "MeshInstance3D", true, false):
		var part := str(n.name)
		if not _is_rig(part):
			continue
		n.owner = null
		n.get_parent().remove_child(n)
		_rig.add_child(n)
		_dress(n, beer)
		if part == "Fill_Valve_Handle":
			_handle = n
		elif part == "Fill_Hose":      # squash it a little, so it lies on the floor with the Bulldog seated
			var k := (WAND_TOP - SEATED) / WAND_TOP
			n.scale.y = k
			n.position.y = WAND_TOP * (1.0 - k)
		elif part == "Beer_Stream":
			_stream = n
		elif part.begins_with("Foam"):
			n.position.y += SEATED      # it stays at the bung hole
			_foam.append(n)
	whole.free()
	_rig.add_child(_hose_to_tank())
	var ball := SphereMesh.new()
	ball.radius = 0.034
	ball.height = 0.05
	ball.radial_segments = 16
	ball.rings = 8
	for i in 60:
		var d := MeshInstance3D.new()
		d.mesh = ball
		d.material_override = _foam_mat()
		vp.add_child(d)
		_drips.append([d, i * 0.045, sin(i * 2.4) * 0.07])
	for i in mini(barrels, 3):
		_model(i)
	_animate(0.0)


## The model's hose stops on the floor behind the barrel: carry it on to the fermenter's valve.
func _hose_to_tank() -> MeshInstance3D:
	var path := Curve3D.new()
	path.add_point(HOSE_END, Vector3.ZERO, Vector3(0.3, 0, 0))
	path.add_point(Vector3(1.72, 0.72, -1.45), Vector3(0, -0.6, 0.1), Vector3.ZERO)
	var pts := path.tessellate_even_length(5, 0.04)
	var tube := SurfaceTool.new()
	tube.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := func(i: int, k: int) -> Array:
		var dir := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := dir.cross(Vector3.BACK if absf(dir.y) > 0.9 else Vector3.UP).normalized()
		var out := side.rotated(dir, TAU * k / 10.0)
		return [pts[i] + out * HOSE_R, out]
	for i in pts.size() - 1:
		for k in 10:
			for c in [[i, k], [i + 1, k], [i, k + 1], [i, k + 1], [i + 1, k], [i + 1, k + 1]]:
				var v: Array = ring.call(c[0], c[1])
				tube.set_normal(v[1])
				tube.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = tube.commit()
	var m: StandardMaterial3D = LOOK._toon(HOSE_RED)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi


static func _is_rig(part: String) -> bool:
	return part.begins_with("Fill_") or part.begins_with("Foam") or part == "Beer_Stream"


static func _foam_mat() -> StandardMaterial3D:
	return LOOK._toon(Color(0.93, 0.85, 0.70))


## The model's wood and steel were painted inside Blender and don't come along, so give each part
## the same colours as the game's other barrels.
static func _dress(n: MeshInstance3D, beer: Color) -> void:
	var part := str(n.name)
	var m: StandardMaterial3D
	if part.begins_with("Barrel_Staves"):
		m = LOOK._toon(Color(0.62, 0.39, 0.19))
		m.albedo_texture = _grain()
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(0.25, 3.0, 3.0)      # long grain, the length of the stave
	elif part.begins_with("Barrel_Head"):
		m = LOOK._toon(Color(0.70, 0.48, 0.27))
	elif part.begins_with("Barrel_Hoop"):
		m = LOOK._toon(Color(0.30, 0.29, 0.31))
	elif part.begins_with("Cradle"):
		m = LOOK._toon(Color(0.50, 0.32, 0.16))
	elif part == "Fill_Hose":
		m = LOOK._toon(HOSE_RED)
	elif part == "Fill_Valve_Handle":
		m = LOOK._toon(Color(0.85, 0.2, 0.15))
	elif part.begins_with("Fill"):
		m = LOOK.steel()
	elif part == "Beer_Stream":
		m = LOOK._toon(beer)
	elif part.begins_with("Foam"):
		m = _foam_mat()
	elif part.begins_with("Bung_Stopper"):
		m = LOOK._toon(Color(0.85, 0.80, 0.72))
	else:
		m = LOOK._toon(Color(0.25, 0.15, 0.08))
	n.material_override = m


static func _grain() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.03
	noise.fractal_octaves = 4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.68, 0.68, 0.68))
	ramp.set_color(1, Color.WHITE)
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.noise = noise
	t.color_ramp = ramp
	return t


## Barrel number `i`, standing in the row. Only the ones near the Bulldog exist.
func _model(i: int) -> void:
	if i < 0 or i >= barrels or _models.has(i):
		return
	var b: Node3D = (load(MODEL) as PackedScene).instantiate()
	for n in b.find_children("*", "MeshInstance3D", true, false):
		if _is_rig(str(n.name)):
			n.get_parent().remove_child(n)
			n.free()
		else:
			_dress(n, Color.WHITE)
	b.position.x = i * SPACING
	_row.add_child(b)
	_models[i] = b


func _animate(dt: float) -> void:
	_t += dt
	var at := float(filled.size())
	if phase == Phase.MOVING:
		at -= 1.0 - smoothstep(0.0, 1.0, _move_t / MOVE_SEC)
	_row.position.x = -at * SPACING
	_rig.visible = phase != Phase.HOOK
	var up := -SEATED if phase in [Phase.CLOSED, Phase.OPEN] else 0.25      # else lifted out of the bung
	_rig.position.y = move_toward(_rig.position.y, up, dt * 1.2) if dt > 0.0 else up
	_handle.rotation.y = lerp_angle(_handle.rotation.y, PI / 2.0 if phase == Phase.OPEN else 0.0, minf(1.0, dt * 12.0))
	_stream.visible = pouring()
	var foam := clampf(foam_sec / 0.6, 0.0, 1.0)
	for i in _foam.size():
		var f: Node3D = _foam[i]
		f.visible = foam > 0.0 and phase in [Phase.OPEN, Phase.CLOSED]
		f.scale = Vector3.ONE * foam * (1.5 + 0.25 * sin(_t * 9.0 + i * 1.7))
	for d in _drips:      # over the top and down the front of the barrel
		var run := foam_sec - float(d[1])
		var m: MeshInstance3D = d[0]
		m.visible = run > 0.0 and phase in [Phase.OPEN, Phase.CLOSED]
		var a := clampf(run * 0.6 * (0.55 + 0.45 * absf(cos(float(d[1]) * 37.0))), 0.0, 1.5)
		m.position = Vector3(float(d[2]) * (0.4 + a), 0.44 + 0.325 * cos(a), 0.325 * sin(a))
		m.scale = Vector3.ONE * clampf(run * 3.0, 0.1, 1.0) * (0.65 + 0.5 * absf(cos(float(d[1]) * 91.0)))


# ─── Filling ─────────────────────────────────────────────────────────────────
func fill_gps() -> float:
	return BeerBarrels.SIZE / (FILL_SEC_MANY if barrels >= MANY else FILL_SEC)

func pouring() -> bool:
	return phase == Phase.OPEN and tank_gal > 0.0

func full() -> bool:
	return gal >= BeerBarrels.SIZE - 0.01

## Another barrel, and enough beer to put in it?
func more() -> bool:
	return filled.size() < barrels and tank_gal >= BeerBarrels.MIN_GAL

## Simulation step: public so a headless test can drive it without frames.
func step(dt: float) -> void:
	if phase == Phase.MOVING:
		_move_t += dt
		if _move_t >= MOVE_SEC:
			phase = Phase.CLOSED
			_refresh()
	if not pouring():
		return
	if not full():
		var g := minf(minf(fill_gps() * dt, tank_gal), BeerBarrels.SIZE - gal)
		gal += g
		tank_gal -= g
	else:
		foam_sec += dt
		if foam_sec > FOAM_GRACE_SEC:
			var spill := minf(FOAM_LOSS_GPS * dt, tank_gal)
			tank_gal -= spill
			lost_gal += spill
	if tank_gal <= 0.001:
		tank_gal = 0.0
		phase = Phase.CLOSED
		_refresh()


func _process(dt: float) -> void:
	step(dt)
	_animate(dt)
	_readouts()


# ─── Buttons ─────────────────────────────────────────────────────────────────
func _on_main() -> void:
	match phase:
		Phase.HOOK:
			phase = Phase.SEAT
		Phase.SEAT:
			phase = Phase.CLOSED
		Phase.CLOSED:
			if full() or tank_gal <= 0.0:
				_bung()
				return
			phase = Phase.OPEN
		Phase.OPEN:
			phase = Phase.CLOSED
		Phase.DONE:
			_finish()
			return
	_refresh()

## Bung this barrel and move the Bulldog to the next one.
func _bung() -> void:
	if phase != Phase.CLOSED:
		return
	if gal < BeerBarrels.MIN_GAL:      # not worth a barrel: back in the fermenter
		tank_gal += gal
		gal = 0.0
		phase = Phase.DONE
		_refresh()
		return
	var here: Node3D = _models[filled.size()]
	var plug := here.find_child("Bung_Stopper", true, false) as Node3D
	if plug:
		plug.position = BUNG
	filled.append(gal)
	gal = 0.0
	foam_sec = 0.0
	if more():
		phase = Phase.MOVING
		_move_t = 0.0
		_model(filled.size() + 1)
		if _models.has(filled.size() - 3):
			_models[filled.size() - 3].queue_free()
			_models.erase(filled.size() - 3)
	else:
		phase = Phase.DONE
	_refresh()


func _readouts() -> void:
	_count.text = "%d of %d" % [mini(filled.size() + (0 if phase == Phase.DONE else 1), barrels), barrels]
	_meter.text = "%.0f gal" % gal
	_tank_lbl.text = "%.0f gal" % tank_gal
	_lost.text = "%.1f gal" % lost_gal
	_lost.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if lost_gal > 0.05 else NLStyle.CHALK)
	var col: Color = NLStyle.CHALK
	match phase:
		Phase.HOOK:
			_hint.text = "Run a hose from the fermenter and put the Bulldog on the end. That's the steel wand that fills a barrel through its bung hole."
		Phase.SEAT:
			_hint.text = "Seat the Bulldog in the bung hole of the first barrel."
		Phase.OPEN:
			if not full():
				_hint.text = "Beer's running in. You can't see inside, so watch the bung: foam means it's full."
			elif lost_gal > 0.0:
				_hint.text = "Good beer is running onto the floor! Close the valve."
				col = Color(1.0, 0.45, 0.4)
			else:
				_hint.text = "It's foaming over, so it's full! Close the valve."
				col = NLStyle.GOLD
		Phase.CLOSED:
			if full():
				_hint.text = "Full to the bung. On to the next one."
				col = NLStyle.MINT
			elif tank_gal <= 0.0:
				_hint.text = "The fermenter is empty."
			elif gal > 0.0:
				_hint.text = "This one isn't full yet. Open the valve again, or bung it as it is."
			else:
				_hint.text = "The Bulldog is in. Open the valve to start filling."
		Phase.MOVING:
			_hint.text = "Bunged. Moving the Bulldog over."
		Phase.DONE:
			_hint.text = "%d barrel%s filled. %s" % [filled.size(), "" if filled.size() == 1 else "s",
				"%.0f gal stay in the fermenter." % tank_gal if tank_gal >= 1.0 else "The fermenter is empty."]
			col = NLStyle.MINT
	_hint.add_theme_color_override("font_color", col)


func _refresh() -> void:
	match phase:
		Phase.HOOK: _main_btn.text = "Connect the Hose and Bulldog"
		Phase.SEAT: _main_btn.text = "Seat the Bulldog"
		Phase.OPEN: _main_btn.text = "Close the Valve"
		Phase.DONE: _main_btn.text = "Unhook and Finish"
		_:
			if full() or tank_gal <= 0.0:
				_main_btn.text = "Bung It" if filled.size() + 1 >= barrels or tank_gal < BeerBarrels.MIN_GAL else "Bung It, Next Barrel"
			else:
				_main_btn.text = "Open the Valve"
	_main_btn.disabled = phase == Phase.MOVING
	var short := phase == Phase.CLOSED and not full() and tank_gal > 0.0 and gal >= BeerBarrels.MIN_GAL
	_bung_btn.visible = short
	_bung_btn.text = "Bung It at %.0f gal" % gal
	_stop_btn.visible = phase in [Phase.HOOK, Phase.SEAT] or (phase == Phase.CLOSED and gal <= 0.0)
	_stop_btn.text = "Close" if filled.is_empty() else "Close: that's enough barrels"
	if is_inside_tree() and not _main_btn.disabled:
		_main_btn.grab_focus.call_deferred()
	_readouts()


func _finish() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	get_tree().paused = false
	finished.emit(filled, lost_gal)
	queue_free()
