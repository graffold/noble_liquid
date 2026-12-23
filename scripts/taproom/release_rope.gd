# release_rope.gd — the rope between the brewery and the taproom while a bottle release
# is on. The player stays on the brewery side (so the view never does its 90° turn) and
# whoever's tending bar has the taproom. ReleaseDay puts it up and takes it down.
extends StaticBody2D
class_name ReleaseRope

const X := TaproomView.ZONE_X - 6.0
const TOP := 20.0
const BOTTOM := 1200.0
const POST_EVERY := 96.0

func _ready() -> void:
	name = "ReleaseRope"
	z_index = 1
	for s in _spans():
		var shape := RectangleShape2D.new()
		shape.size = Vector2(12.0, s.y - s.x)
		var col := CollisionShape2D.new()
		col.shape = shape
		col.position = Vector2(X, (s.x + s.y) * 0.5)
		add_child(col)
	_bring_back(true)
	_bring_jack()

## Can the player get to this spot while the rope's up? (The walk-in cooler counts.)
static func reachable(tree: SceneTree, p: Vector2) -> bool:
	return p.x < X or tree.root.get_node("TaproomView").in_cold_box(p)

## The pallet jack has to be on your side, or the next pallet never gets to the table.
func _bring_jack() -> void:
	var jacks := get_tree().get_nodes_in_group("pallet_jacks")
	if jacks.is_empty() or jacks.any(func(j): return reachable(get_tree(), j.global_position)):
		return
	for y in [900.0, 800.0, 700.0, 600.0]:
		var at := Vector2(X - 60.0, y)
		if not ReleaseLine.obstacles(get_tree()).any(func(r): return Rect2(r).grow(30.0).has_point(at)):
			jacks[0].global_position = at
			return

## The stretches of floor to rope off (top, bottom): all of it but the walk-in cooler,
## where the kegs are.
func _spans() -> Array:
	var cold: Rect2 = get_node("/root/SiteGrid").cold_box_rect()
	if not cold.has_area() or X < cold.position.x or X > cold.end.x:
		return [Vector2(TOP, BOTTOM)]
	return [Vector2(TOP, cold.position.y), Vector2(cold.end.y + 30.0, BOTTOM)].filter(func(s): return s.y - s.x > 24.0)

## In the taproom when it starts (or out of the cooler's far door): back to the table.
func _bring_back(starting: bool = false) -> void:
	var pm = get_node_or_null("/root/PlayerMover")
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	var table := get_tree().get_first_node_in_group("folding_table") as FoldingTable
	if pl == null or table == null or pl.global_position.x <= X or (pm and pm.mode != pm.Mode.WALKING) \
			or get_node("/root/TaproomView").in_cold_box(pl.global_position, 40.0):
		return
	pl.global_position = table.global_position - table.front_vec() * 45.0
	if not starting:
		get_node("/root/GameManager").show_toast("The taproom's in good hands. You're on the bottle release!", 3.0)

func _physics_process(_delta: float) -> void:
	_bring_back()

func _draw() -> void:
	for s in _spans():
		var n := maxi(1, ceili((s.y - s.x) / POST_EVERY))
		var last := Vector2.ZERO
		for i in n + 1:
			var p := Vector2(X, lerpf(s.x, s.y, float(i) / n))
			if i > 0:
				draw_line(last + Vector2(0, -ReleaseLine.POST_H * 0.86), p + Vector2(0, -ReleaseLine.POST_H * 0.86), ReleaseLine.BELT, 5.0)
			draw_circle(p, 6.0, Color(0, 0, 0, 0.25))
			draw_line(p, p + Vector2(0, -ReleaseLine.POST_H), ReleaseLine.POST, 5.0)
			last = p
