# cave_back_exit.gd — the cave's BACK EXIT, a rocky hole in a mossy outcrop right
# beside the hidden still (MoonshineState.CAVE_EXIT_POS; spawned by
# forest_scene_controller.gd). A two-way walk-in door: forest → cave (lands you
# one cell below the cave's back exit, CaveState.BACK_EXIT_CELL), and the cave
# side's own door brings you back out here. Haul things to the still through the
# cave without wearing a forest path hikers or the ranger could follow.
#
# Doesn't exist (hidden + no collision) until the cave's limestone spring is
# found (CaveState.spring_found()) — you find it by following the old pipe.
extends Area2D

const CAVE_SCENE := "res://scenes/cave.tscn"
## Where you land in the cave: one square south of CaveState.BACK_EXIT_CELL
## (col 83, depth 78 on Upper Level 2) in the top-down view: GRID_ORIGIN (60,60) +
## ((83-91)·64 + 32, (189-78-132)·64 + 32). cave_water_smoke checks this against the cave controller.
const CAVE_SPAWN := Vector2(-420.0, -1252.0)

var _col: CollisionShape2D = null

func _cs():
	return get_node_or_null("/root/CaveState")

func is_open() -> bool:
	var cs = _cs()
	return cs != null and cs.has_method("spring_found") and bool(cs.spring_found())

func _ready() -> void:
	add_to_group("cave_back_exit")
	_col = CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(56, 34)
	_col.shape = sh
	_col.position = Vector2(0, -6)
	add_child(_col)
	body_entered.connect(_on_body_entered)
	z_index = -1   # ground: the player walks over it (forest_scene_controller.GROUND_Z)
	_sync()

func _sync() -> void:
	var open := is_open()
	visible = open
	monitoring = open
	if _col:
		_col.disabled = not open

func _on_body_entered(body: Node2D) -> void:
	if not (body is CharacterBody2D) or not is_open():
		return
	var pm = get_node_or_null("/root/PlayerMover")
	if pm == null:
		return
	if pm.get("player") != null and body != pm.player:
		return
	if pm.has_method("go_to"):
		var cs = _cs()
		if cs:
			cs.arrive_row = CaveState.BACK_EXIT_CELL.y   # Upper Level 2 (user 12-02)
		pm.go_to(CAVE_SCENE, CAVE_SPAWN)

func _draw() -> void:
	# mossy outcrop
	var rock := Color(0.42, 0.42, 0.4)
	var rock_dark := Color(0.3, 0.3, 0.29)
	draw_circle(Vector2(-30, -10), 30, rock_dark)
	draw_circle(Vector2(28, -12), 32, rock_dark)
	draw_circle(Vector2(0, -26), 38, rock)
	draw_circle(Vector2(-18, -40), 14, Color(0.3, 0.45, 0.22))     # moss
	draw_circle(Vector2(20, -44), 11, Color(0.33, 0.5, 0.24))
	# the dark hole
	var hole := PackedVector2Array()
	for i in 17:
		var a := PI + PI * float(i) / 16.0
		hole.append(Vector2(cos(a) * 26.0, sin(a) * 30.0 + 6.0))
	draw_colored_polygon(hole, Color(0.05, 0.045, 0.05))
	# ladder top poking out
	draw_line(Vector2(-9, 6), Vector2(-9, -16), Color(0.45, 0.32, 0.2), 3.0)
	draw_line(Vector2(9, 6), Vector2(9, -16), Color(0.45, 0.32, 0.2), 3.0)
	draw_line(Vector2(-9, -10), Vector2(9, -10), Color(0.45, 0.32, 0.2), 2.0)
	# the old iron pipe coming out of the rock
	draw_line(Vector2(24, 4), Vector2(24, 22), Color(0.55, 0.36, 0.24), 6.0)
	draw_line(Vector2(22, 4), Vector2(22, 22), Color(0.72, 0.52, 0.36), 1.5)
	draw_rect(Rect2(18, 18, 12, 5), Color(0.72, 0.52, 0.36))
	draw_string(ThemeDB.fallback_font, Vector2(-44, -72), "Cave (back way)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.9, 0.7))
