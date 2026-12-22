# release_fixture.gd — shared base for bottle-release gear that comes out while a
# release is booked (FoldingTable, ReleaseStation): a solid movable footprint, a
# walk-up zone all the way round, and plain-shape art that stays upright when the
# open taproom turns the view.
extends RotatableFixture
class_name ReleaseFixture

var _art: Node2D = null
var menu_label := "Release gear"

func _ready() -> void:
	add_to_group("movable_fixtures")
	solid_path = "Solid"
	_build_nodes()
	apply_facing()
	facing_changed.connect(func(_f): _rebuild_art())
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		tv.view_swapped.connect(func(_t): _rebuild_art())
	_rebuild_art()

func _build_nodes() -> void:
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vis)
	var solid := StaticBody2D.new()
	solid.name = "Solid"
	var col := CollisionShape2D.new()
	col.name = "Col"
	solid.add_child(col)
	add_child(solid)
	var a := Area2D.new()
	a.name = "InteractArea"
	var ac := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = Vector2.ONE * (footprint_ns.x + 70.0)
	ac.shape = r
	a.add_child(ac)
	add_child(a)
	a.body_entered.connect(_on_body.bind(true))
	a.body_exited.connect(_on_body.bind(false))

func _on_body(body: Node2D, entered: bool) -> void:
	if not body.is_in_group("player"):
		return
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim == null:
		return
	if entered:
		vim.register(self, self, menu_label)
	else:
		vim.unregister(self)

func _exit_tree() -> void:
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim:
		vim.unregister(self)

## Keep `script` out in the brewery as `node_name` while a release is booked, and put
## it away afterwards. Returns the fixture (null when it isn't out).
static func ensure_out(main: Node, node_name: String, make: Callable) -> ReleaseFixture:
	var parent := main.get_node_or_null("World/Brewery")
	if parent == null:
		parent = main.get_node_or_null("World")
	if parent == null:
		return null
	var have := parent.get_node_or_null(node_name) as ReleaseFixture
	var tes = main.get_node_or_null("/root/TaproomEventsState")
	if tes == null or tes.bottle_release.is_empty():
		if have != null:
			have.name = node_name + "_away"
			have.queue_free()
		return null
	if have != null:
		return have
	var n: ReleaseFixture = make.call()
	n.name = node_name
	parent.add_child(n)
	n.global_position = _clear_spot(main, n)
	var fm = main.get_node_or_null("/root/FixtureMover")
	if fm:
		fm.apply_saved_spot(n)       # back where the player had it last time
	return n

## First clear stretch of floor near the front door.
static func _clear_spot(main: Node, who: ReleaseFixture) -> Vector2:
	var door := main.get_node_or_null("World/DoorToOutside") as Node2D
	var d: Vector2 = door.global_position if door else Vector2(1000, 1204)
	var taken := ReleaseLine.obstacles(main.get_tree(), who)
	for dy in [-150.0, -230.0, -310.0, -390.0]:
		for dx in [-150.0, 150.0, -280.0, 280.0, -410.0]:
			var p := d + Vector2(dx, dy)
			var r := Rect2(p - who.footprint_ns * 0.5, who.footprint_ns).grow(12.0)
			if not taken.any(func(o): return r.intersects(o)):
				return p
	return d + Vector2(-150, -150)

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 4.0)

# ── Art (plain shapes, so the move ghost can copy it) ────────────────────────

func _process(_d: float) -> void:
	if _art == null:
		return
	var tv := get_node_or_null("/root/TaproomView")
	var up: float = float(tv.angle) if tv else 0.0
	_art.rotation = up - global_rotation
	# Someone behind it (up-screen) is hidden by it; someone in front isn't.
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	if pl != null:
		var behind: bool = (pl.global_position - global_position).rotated(-up).y < 0.0
		_art.z_index = pl.z_index + 1 if behind else 0

func _rebuild_art() -> void:
	if _art != null:
		remove_child(_art)
		_art.queue_free()
	_art = Node2D.new()
	_art.name = "Art"
	add_child(_art)
	var tv := get_node_or_null("/root/TaproomView")
	var s := footprint()
	if tv != null and bool(tv.turned):
		s = Vector2(s.y, s.x)
	_draw_art(s)

## Subclasses add their shapes with _rect(); `s` is the footprint as seen on screen.
func _draw_art(_s: Vector2) -> void:
	pass

func _rect(r: Rect2, c: Color) -> void:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	p.color = c
	_art.add_child(p)
