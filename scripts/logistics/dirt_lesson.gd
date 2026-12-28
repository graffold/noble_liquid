# dirt_lesson.gd: a short loop that teaches Maple Meadows' dirt driving, one thing at a time.
# Loose dirt, a slide, mud, gravel, a jump and a creek: a tip comes up before each one and is ticked off when you do it.
# No clock and nothing to fail; go round as often as you like. The car, pause menu and keys come from the Test Track.
# The handling itself is DeliveryVan3D's `rally` mode; this file only says which surface is under the car.
extends "res://scripts/logistics/delivery_test_track_3d.gd"

const KIT := preload("res://assets/maple_meadows/farm_kit.glb")
const HALF_W : float = 5.0          # half the road's width (m)
const VERGE : float = 2.5           # loose dirt either side before the grass starts
const CHUNK : float = 40.0          # corn is drawn in squares this big, so what is behind you costs nothing
const CORN_BAND : float = 20.0      # how deep the corn stands beside the road

## The road's bends (x, z); the curve through them closes on itself. The start line is at the first point, facing -Z.
const BENDS := [Vector2(0, 40), Vector2(0, -20), Vector2(0, -80), Vector2(28, -125), Vector2(80, -128), Vector2(108, -92),
	Vector2(106, -48), Vector2(140, -14), Vector2(188, -32), Vector2(214, -82), Vector2(262, -98), Vector2(300, -55),
	Vector2(292, 18), Vector2(240, 52), Vector2(165, 56), Vector2(110, 78), Vector2(92, 128), Vector2(46, 146), Vector2(6, 110)]
## [from, to, surface]: metres round the lap. Everywhere else is packed dirt.
const PATCHES := [[285.0, 345.0, "mud"], [420.0, 520.0, "gravel"], [715.0, 735.0, "water"]]
const JUMP_AT : float = 610.0
## In road order. The tip shows from `at` until the next one; `do` is what ticks it off (see _did).
const LESSONS := [
	{"at": 0.0, "do": "speed", "name": "Loose dirt", "tip": "Hold the gas. The tyres take longer to bite than they do on tarmac."},
	{"at": 120.0, "do": "slide", "name": "Slide", "tip": "Let off the gas and steer into the bend. The back swings round. Then gas, and straighten up."},
	{"at": 268.0, "do": "mud", "name": "Mud", "tip": "It drags. Stay on the gas and steer gently, and don't stop."},
	{"at": 395.0, "do": "gravel", "name": "Gravel", "tip": "The slipperiest corner. Slow down first and start your slide early."},
	{"at": 545.0, "do": "jump", "name": "Jump", "tip": "Point the car straight before the ramp and stay on the gas."},
	{"at": 670.0, "do": "water", "name": "Creek", "tip": "Water slows you hard. Hit it straight with some speed, then pull away."},
	{"at": 790.0, "do": "", "name": "All yours", "tip": "Link the last bends in one long slide, or cut through the corn."},
]
const SURFACE_LOOK := {
	"dirt":   [Color("a77b4e"), [Color("b98d5e"), Color("946a41"), Color("c49a6b")]],
	"gravel": [Color("a39b8d"), [Color("bdb5a6"), Color("857d70"), Color("cfc8ba"), Color("736c60")]],
	"mud":    [Color("5a4029"), [Color("4a3320"), Color("6b4e34")]],
	"water":  [Color("5f9fb0"), [Color("78b4c2"), Color("a9d3da")]],
}

var progress : float = 0.0          # metres round the loop
var length : float = 0.0
var done : Dictionary = {}          # lesson "do" -> true

var _line : PackedVector2Array = []  # one point about every 2 m
var _at : PackedFloat32Array = []    # metres round the lap at each point
var _slid : bool = false             # slid on the gravel this time through
var _was : String = "dirt"           # the surface a moment ago
var _corn : Dictionary = {}          # chunk -> {"mm": MultiMesh, "spots": [Vector2]}
var _tip_lbl : Label = null
var _done_lbl : Label = null
var _parts : Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_vehicle_index = 1               # the Gale Force-AWD, a proper rally car
	_load_mode = 0
	_trace_road()
	_start = Vector3(_line[0].x, 1.0, _line[0].y)
	_start_yaw = _yaw_at(0)
	_begin_drive()


func _begin_drive() -> void:
	_build_environment()
	_build_ground()
	_build_road()
	_build_jump()
	_dress()
	_build_hud()
	_build_pause_menu()
	_spawn_van()


func _spawn_van() -> void:
	super()
	_van.rally = true
	progress = 0.0
	_van.landed.connect(func(air: float): if air > 0.25 and absf(progress - JUMP_AT) < 60.0: done["jump"] = true)


# ── the road ─────────────────────────────────────────────────────────────────

func _trace_road() -> void:
	var n := BENDS.size()
	for i in n:
		var a : Vector2 = BENDS[i]
		var b : Vector2 = BENDS[(i + 1) % n]
		var steps : int = int(ceil(a.distance_to(b) / 2.0))
		for k in steps:
			_line.append(_catmull(BENDS[(i - 1 + n) % n], a, b, BENDS[(i + 2) % n], float(k) / steps))
	for i in _line.size():
		_at.append(length)
		length += _line[i].distance_to(_line[(i + 1) % _line.size()])


func _dir_at(i: int) -> Vector2:
	var n := _line.size()
	return (_line[(i + 1) % n] - _line[(i - 1 + n) % n]).normalized()


func _yaw_at(i: int) -> float:
	var d := _dir_at(i)
	return atan2(-d.x, -d.y)


func _index_at(metres: float) -> int:
	return clampi(_at.bsearch(fposmod(metres, length)), 0, _line.size() - 1)


func surface_at(metres: float) -> String:
	for p in PATCHES:
		if metres >= p[0] and metres <= p[1]:
			return p[2]
	return "dirt"


## How sharply the road turns at a point: 1 / radius, + = to the right.
func _bend(i: int) -> float:
	var n := _line.size()
	var a := _dir_at((i - 2 + n) % n)
	var b := _dir_at((i + 2) % n)
	var d := _line[(i - 2 + n) % n].distance_to(_line[(i + 2) % n])
	return a.angle_to(b) / maxf(d, 0.1)


## [index of the nearest road point, metres from it].
func _nearest(p: Vector2) -> Array:
	var best := 0
	var best_d := INF
	for i in _line.size():
		var d := p.distance_squared_to(_line[i])
		if d < best_d:
			best_d = d
			best = i
	return [best, sqrt(best_d)]


# ── building it ──────────────────────────────────────────────────────────────

func _build_ground() -> void:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1400, 2, 1400)
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(150, -1, 0)
	add_child(body)
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1400, 1400)
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _speckle_texture(Color("8fa653"), [Color("7f9848"), Color("a3b563"), Color("c2b765")], 1500)
	mat.uv1_scale = Vector3(230, 230, 1)
	mi.material_override = mat
	mi.position = Vector3(150, 0, 0)
	add_child(mi)


func _build_road() -> void:
	_ribbon(0.0, length, HALF_W + VERGE, 0.02, Color("b59a62"), [Color("a78c55"), Color("c4aa72")])
	var from := 0.0
	for p in PATCHES + [[length, length, ""]]:
		_ribbon(from, p[0], HALF_W, 0.05, SURFACE_LOOK["dirt"][0], SURFACE_LOOK["dirt"][1])
		if p[2] != "":
			_ribbon(p[0], p[1], HALF_W + (VERGE if p[2] == "water" else 0.0), 0.05, SURFACE_LOOK[p[2]][0], SURFACE_LOOK[p[2]][1])
		from = p[1]
	for side in [-1.4, 1.4]:                       # the two ruts everyone drives in
		_ribbon(0.0, PATCHES[0][0], 0.35, 0.08, Color("8f6740"), [Color("83603c")], side)
		_ribbon(PATCHES[0][1], PATCHES[1][0], 0.35, 0.08, Color("8f6740"), [Color("83603c")], side)


## A flat strip of road from one distance round the lap to another, `side` metres right of the middle.
func _ribbon(from: float, to: float, half: float, y: float, base: Color, flecks: Array, side: float = 0.0) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := []
	var n := _line.size()
	for i in n + 1:
		var at : float = _at[i] if i < n else length
		if at < from - 2.5 or at > to + 0.01:
			continue
		var d := _dir_at(i % n)
		var right := Vector2(-d.y, d.x)
		var row := []
		for s in [side - half, side + half]:
			var p : Vector2 = _line[i % n] + right * s
			row.append([Vector3(p.x, y, p.y), Vector2(s / 4.0, at / 4.0)])
		if not last.is_empty():
			for v in [last[0], row[0], row[1], last[0], row[1], last[1]]:
				st.set_normal(Vector3.UP)
				st.set_uv(v[1])
				st.add_vertex(v[0])
		last = row
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _speckle_texture(base, flecks, 1400)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)


func _build_jump() -> void:
	var i := _index_at(JUMP_AT)
	var d := _dir_at(i)
	var size := Vector3(HALF_W * 2.0, 0.5, 9.0)
	_slope(Vector3(_line[i].x, 0.55, _line[i].y), size, 10.0)
	var ramp : Node3D = get_child(get_child_count() - 1)
	ramp.rotation.y = _yaw_at(i)
	ramp.get_child(0).material_override.albedo_color = Color("96683d")
	var area := Area3D.new()
	area.add_to_group("ramp")
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, 4, 3)
	col.shape = shape
	area.add_child(col)
	area.position = Vector3(_line[i].x + d.x * 4.4, 2.2, _line[i].y + d.y * 4.4)
	area.rotation.y = _yaw_at(i)
	add_child(area)
	area.body_entered.connect(func(b): if b is DeliveryVan3D: b.launch(0.55))
	for s in [-1.0, 1.0]:                          # bales mark the lip from a distance
		var p : Vector2 = _line[i] + Vector2(-d.y, d.x) * s * (HALF_W + 1.4) + d * 3.0
		_stand("RoundBale", p, _yaw_at(i), 0.9)


func _dress() -> void:
	var kit := KIT.instantiate()
	for m in kit.find_children("*", "MeshInstance3D", true, false):
		_parts[str(m.name)] = m.mesh
	kit.free()
	for m in get_tree().get_nodes_in_group("kit_later"):
		m.mesh = _parts[m.get_meta("part")]
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	_stand("RallyArch", _line[4], _yaw_at(4), 0.0)
	for s in [-5.0, 5.0]:
		_block(_line[4] + Vector2(s, 0), 0.5)
	var sign_ := Label3D.new()
	sign_.text = "MAPLE MEADOWS"
	sign_.font_size = 96
	sign_.pixel_size = 0.0085
	sign_.modulate = Color("a83c2c")
	sign_.outline_modulate = Color("fbf5f0")
	sign_.position = Vector3(_line[4].x, 5.75, _line[4].y + 0.45)
	add_child(sign_)
	_plant_corn(rng)
	var n := _line.size()
	for i in range(0, n, 3):                       # bales on the outside of the sharp corners
		if absf(_bend(i)) > 1.0 / 36.0 and surface_at(_at[i]) != "water":
			var d := _dir_at(i)
			var p : Vector2 = _line[i] - Vector2(-d.y, d.x) * signf(_bend(i)) * (HALF_W + VERGE + 1.0)
			_stand("SquareBale" if i % 2 else "RoundBale", p, _yaw_at(i), 0.7)
	for i in 230:
		var p := Vector2(rng.randf_range(-130, 430), rng.randf_range(-240, 260))
		var gap : float = _nearest(p)[1]
		if gap > HALF_W + 12.0 and not _in_corn(p):
			_stand(["Maple", "MapleGold", "Oak"][rng.randi() % 3], p, rng.randf() * TAU, 0.5, rng.randf_range(0.8, 1.25))
	var fence := _index_at(PATCHES[2][1] + 15.0)
	var last := -INF
	for i in range(fence, n):
		if _at[i] - last >= 4.0:
			last = _at[i]
			var d := _dir_at(i)
			_stand("Fence", _line[i] + Vector2(-d.y, d.x) * (HALF_W + VERGE + 2.0), _yaw_at(i) + PI / 2.0, 0.0)


## Put one thing from the farm kit on the ground; `solid` > 0 gives it a round collider that wide.
func _stand(part: String, p: Vector2, yaw: float, solid: float, size: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _parts.get(part)
	if mi.mesh == null:                            # the jump is built before the kit is opened
		mi.set_meta("part", part)
		mi.add_to_group("kit_later")
	mi.position = Vector3(p.x, 0, p.y)
	mi.rotation.y = yaw
	mi.scale = Vector3.ONE * size
	mi.visibility_range_end = 320.0
	add_child(mi)
	if solid > 0.0:
		_block(p, solid)


func _block(p: Vector2, radius: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4                   # the near-miss sensor sees it too
	body.add_to_group("wall")
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 3.0
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(p.x, 1.5, p.y)
	add_child(body)


## Corn lines the first part of the lap, up to where the gravel ends.
func _in_corn(p: Vector2) -> bool:
	var near := _nearest(p)
	return near[1] > HALF_W + VERGE + 1.0 and near[1] < CORN_BAND + HALF_W and _at[near[0]] > 60.0 and _at[near[0]] < PATCHES[1][1]


func _plant_corn(rng: RandomNumberGenerator) -> void:
	for gx in range(-40, 245, 3):
		for gz in range(-160, 60, 2):
			var p := Vector2(gx * 1.0, gz * 1.0)
			if _in_corn(p):
				var key := Vector2i((p / CHUNK).floor())
				if not _corn.has(key):
					_corn[key] = {"mm": null, "spots": []}
				_corn[key]["spots"].append(p)
	for key in _corn:
		var spots : Array = _corn[key]["spots"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _parts["CornRow"]
		mm.instance_count = spots.size()
		for i in spots.size():
			var b := Basis(Vector3.UP, rng.randf_range(-0.1, 0.1)).scaled(Vector3(1.0, rng.randf_range(0.8, 1.1), 1.0))
			mm.set_instance_transform(i, Transform3D(b, Vector3(spots[i].x, 0, spots[i].y)))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.visibility_range_end = 220.0
		add_child(node)
		_corn[key]["mm"] = mm


## Corn the car drives over is flattened and stays flat.
func _flatten_corn(p: Vector2) -> void:
	var mid := Vector2i((p / CHUNK).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			var plot : Dictionary = _corn.get(mid + Vector2i(x, y), {})
			if plot.is_empty():
				continue
			for i in plot["spots"].size():
				var s : Vector2 = plot["spots"][i]
				if absf(s.x - p.x) < 2.2 and absf(s.y - p.y) < 1.8:
					var flat := Basis.from_scale(Vector3(1.0, 0.08, 1.3))
					plot["mm"].set_instance_transform(i, Transform3D(flat, Vector3(s.x, 0.02, s.y)))


# ── driving it ───────────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if _paused or _van == null or not is_instance_valid(_van):
		return
	var p := Vector2(_van.position.x, _van.position.z)
	var near := _nearest(p)
	var at : float = _at[near[0]]
	_van.loose = surface_at(at)
	_van.on_dirt = near[1] < HALF_W + VERGE
	_van.on_grass = not _van.on_dirt
	if _van.on_grass:
		_flatten_corn(p)
	# only driving on round the road counts, so turning round at the start doesn't skip ahead
	var step := fposmod(at - progress + length * 0.5, length) - length * 0.5
	if near[1] < 30.0 and step > 0.0 and step < 60.0:
		progress = fposmod(progress + step, length)
	_check_lesson(_van.loose)


## Tick off what the car just did.
func _check_lesson(surface: String) -> void:
	var speed : float = Vector2(_van.velocity.x, _van.velocity.z).length()
	if surface == "dirt" and _van.on_dirt and speed > 13.0:
		done["speed"] = true
	if _van.on_dirt and _van.slip_deg > 18.0 and speed > 6.0:
		if surface == "gravel":
			_slid = true
		elif surface == "dirt":
			done["slide"] = true
	if surface != _was:                            # out of the far side, still moving
		if speed > 5.0 and (_was != "gravel" or _slid):
			done[_was] = true
		_was = surface
		_slid = false


func lesson_at(metres: float) -> Dictionary:
	var now : Dictionary = LESSONS[0]
	for l in LESSONS:
		if metres >= l["at"]:
			now = l
	return now


## Put the car back on the road where it left it.
func _reset_car() -> void:
	var i := _index_at(progress)
	_van.position = Vector3(_line[i].x, 1.0, _line[i].y)
	_van.velocity = Vector3.ZERO
	_van.rotation = Vector3(0.0, _yaw_at(i), 0.0)
	_van.boost = 0.0


func _unhandled_input(e: InputEvent) -> void:
	if not _paused:
		var pad : bool = e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_Y
		if pad or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R):
			_reset_car()
			return
		if e is InputEventKey and e.keycode in [KEY_H, KEY_T, KEY_L]:
			return                                 # the Test Track's pad, drag strip and loads aren't here
	super(e)


# ── on screen ────────────────────────────────────────────────────────────────

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_tip_lbl = _hud_label(layer, Vector2(290, 24), Vector2(700, 110), 24, HORIZONTAL_ALIGNMENT_CENTER)
	_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_done_lbl = _hud_label(layer, Vector2(20, 20), Vector2(240, 240), 18, HORIZONTAL_ALIGNMENT_LEFT)
	var help := _hud_label(layer, Vector2(20, 612), Vector2(420, 90), 16, HORIZONTAL_ALIGNMENT_LEFT)
	help.text = "R / Y: back on the road\nEsc / Start: menu"


func _hud_label(layer: Node, at: Vector2, size: Vector2, font: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.position = at
	l.size = size
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font)
	l.add_theme_color_override("font_color", Color("fff3d6"))
	l.add_theme_color_override("font_outline_color", Color("1c2a3c"))
	l.add_theme_constant_override("outline_size", 8)
	layer.add_child(l)
	return l


func _process(_delta: float) -> void:
	if _van == null or not is_instance_valid(_van) or _van.vehicle == null:
		return
	var now := lesson_at(progress)
	_tip_lbl.text = "%s\n%s" % [now["name"], now["tip"]]
	var list := PackedStringArray()
	for l in LESSONS:
		if l["do"] != "":
			list.append("%s  %s" % ["✓" if done.has(l["do"]) else "○", l["name"]])
	_done_lbl.text = "\n".join(list)
