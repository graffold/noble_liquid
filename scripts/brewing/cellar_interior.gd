# cellar_interior.gd — renders the tank-farm cellar from its MODULE set: floor per
# module, DERIVED perimeter walls (open interior between modules), 6 hanging cones
# per module, and TWO doors on the connect module: NORTH → the OG brewery interior
# (arriving at the spot the wing attaches to), SOUTH → back outside (to the wing).
# Cone tanks have NO collision — the player walks under them.
extends Node2D

## Built modules (integer grid coords). The first is the brewery-connected one.
@export var modules: Array[Vector2i] = [Vector2i(0, 0)]
## The module whose edges hold the two doors.
@export var door_module: Vector2i = Vector2i(0, 0)

const WALL: float = 12.0
const DOOR_W: float = 150.0
const WALL_COLOR: Color = Color(0.20, 0.21, 0.24, 1.0)
const FLOOR_COLOR: Color = Color(0.32, 0.33, 0.36, 1.0)
const CONE_TILES: float = 3.7
const CONE_LEN: float = 6.5
const BREW_FALLBACK: Vector2 = Vector2(1000, 120)
const OUT_FALLBACK: Vector2 = Vector2(3300, 175)   # outside the sour warehouse (moved north 11-30)

func _ready() -> void:
	rebuild()

func add_module(m: Vector2i) -> void:
	if m in modules:
		return
	modules.append(m)
	rebuild()

func rebuild() -> void:
	for c in get_children():
		c.queue_free()
	for m in modules:
		var r: Rect2 = CellarLayout.module_rect(m)
		var f := ColorRect.new()
		f.position = r.position
		f.size = r.size
		f.color = FLOOR_COLOR
		f.z_index = -20
		add_child(f)
	var n_edge := _edge(door_module, "N")
	var s_edge := _edge(door_module, "S")
	for e in CellarLayout.perimeter_edges(modules):
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		if _same(a, b, n_edge):
			_wall_with_gap(a, b)
			_spawn_door((a + b) * 0.5, "res://scenes/main.tscn", _brew_spawn(), "↑ BREWERY")
		elif _same(a, b, s_edge):
			_wall_with_gap(a, b)
			_spawn_door((a + b) * 0.5, "res://scenes/outside.tscn", _out_spawn(), "↓ OUTSIDE")
		else:
			_wall_seg(a, b)
	for m in modules:
		var positions: Array = CellarLayout.cone_positions(m)
		for i in range(positions.size()):
			_spawn_slot(m, i, positions[i])

func _edge(m: Vector2i, side: String) -> Array:
	var r: Rect2 = CellarLayout.module_rect(m)
	match side:
		"N": return [r.position, r.position + Vector2(r.size.x, 0.0)]
		"S": return [r.position + Vector2(0.0, r.size.y), r.position + r.size]
		"W": return [r.position, r.position + Vector2(0.0, r.size.y)]
		"E": return [r.position + Vector2(r.size.x, 0.0), r.position + r.size]
	return []

func _same(a: Vector2, b: Vector2, edge: Array) -> bool:
	return edge.size() == 2 and a.is_equal_approx(edge[0]) and b.is_equal_approx(edge[1])

func _brew_spawn() -> Vector2:
	if TankFarmPlacer.door_infos.size() > 0:
		return TankFarmPlacer.door_infos[0]["pos"]
	return BREW_FALLBACK

func _out_spawn() -> Vector2:
	if TankFarmPlacer.placements.size() > 0:
		var tl: Vector2 = TankFarmPlacer.placements[0]
		return tl + Vector2(TankFarmPlacer.MOD_W * 0.5, TankFarmPlacer.MOD_H + 70.0)
	return OUT_FALLBACK

func _wall_seg(a: Vector2, b: Vector2) -> void:
	var w := ColorRect.new()
	if is_equal_approx(a.y, b.y):
		w.position = Vector2(minf(a.x, b.x) - WALL * 0.5, a.y - WALL * 0.5)
		w.size = Vector2(absf(b.x - a.x) + WALL, WALL)
	else:
		w.position = Vector2(a.x - WALL * 0.5, minf(a.y, b.y) - WALL * 0.5)
		w.size = Vector2(WALL, absf(b.y - a.y) + WALL)
	w.color = WALL_COLOR
	w.z_index = -10
	add_child(w)
	var body := StaticBody2D.new()
	body.position = w.position + w.size * 0.5
	var col := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = w.size
	col.shape = rs
	body.add_child(col)
	add_child(body)

func _wall_with_gap(a: Vector2, b: Vector2) -> void:
	var cx: float = (a.x + b.x) * 0.5
	var x0: float = minf(a.x, b.x)
	var x1: float = maxf(a.x, b.x)
	_wall_seg(Vector2(x0, a.y), Vector2(cx - DOOR_W * 0.5, a.y))
	_wall_seg(Vector2(cx + DOOR_W * 0.5, a.y), Vector2(x1, a.y))

func _spawn_door(pos: Vector2, target: String, spawn: Vector2, label: String) -> void:
	var vis := ColorRect.new()
	vis.position = pos - Vector2(DOOR_W * 0.5, WALL * 0.5)
	vis.size = Vector2(DOOR_W, WALL)
	vis.color = Color(0.6, 0.45, 0.2, 1.0)
	vis.z_index = -8
	add_child(vis)
	var d := Area2D.new()
	d.name = "Door_" + label
	d.set_script(load("res://scripts/player/door.gd"))
	d.position = pos
	d.set("target_scene", target)
	d.set("spawn_position", spawn)
	var col := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(DOOR_W, 30.0)
	col.shape = rs
	d.add_child(col)
	add_child(d)
	var lbl := Label.new()
	lbl.text = label
	lbl.position = pos + Vector2(-46.0, 8.0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.9, 0.7, 0.3, 1.0))
	add_child(lbl)

func _spawn_slot(m: Vector2i, i: int, p: Vector2) -> void:
	var t := CellarSlots.get_type(m, i)
	if t == "fv":
		_spawn_tank("res://scripts/brewing/fermentor_tank.gd",
			"res://scripts/brewing/fermentor_interaction.gd", "fermentor_tanks", m, i, p, 3.6, 3.5)
	elif t == "bbt":
		_spawn_tank("res://scripts/brewing/bright_tank.gd",
			"res://scripts/brewing/bright_tank_interaction.gd", "bright_tanks", m, i, p, 3.6, 0.4)
	else:
		_spawn_empty(m, i, p)

func _spawn_empty(m: Vector2i, i: int, p: Vector2) -> void:
	var ring := Polygon2D.new()
	ring.polygon = _ellipse_pts(p, 64.0, 32.0)
	ring.color = Color(0.50, 0.53, 0.58, 0.32)
	ring.z_index = -6
	add_child(ring)
	var lbl := Label.new()
	lbl.text = "+ tank"
	lbl.position = p + Vector2(-22.0, -9.0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.82, 0.85, 0.9, 0.9))
	lbl.z_index = -5
	add_child(lbl)
	var slot := CellarSlotBuy.new()
	slot.setup(m, i, self)
	slot.position = p
	add_child(slot)

func _spawn_tank(scr: String, inter: String, grp: String, m: Vector2i, i: int, p: Vector2, ftiles: float, cone: float) -> void:
	var t := StaticBody2D.new()
	t.set_script(load(scr))
	t.set("ceiling_mount", true)
	t.set("capacity_bbl", float(CellarSlots.slot_size(m, i)))
	t.set("footprint_tiles", ftiles)
	t.set("cone_drop_ft", cone)
	t.set("tank_id", CellarSlots.slot_id(m, i))
	t.add_to_group(grp)
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.color = Color(0, 0, 0, 0)
	t.add_child(vis)
	var col := CollisionShape2D.new()
	col.name = "Col"
	var rs := RectangleShape2D.new()
	rs.size = Vector2(40, 40)
	col.shape = rs
	t.add_child(col)
	var inter_node := Node.new()
	inter_node.set_script(load(inter))
	inter_node.name = "Inter"
	t.add_child(inter_node)
	t.position = p
	t.z_index = int(p.y)
	add_child(t)

func _ellipse_pts(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(24):
		var a := TAU * k / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts
