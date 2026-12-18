# Which diagonal does HeightMapShape3D split its cells on?  Godot --headless --path . -s res://tools/_hm_diag_probe.gd
# 2x2 map, only the (1,1) corner raised to 4. Diagonal 00-11 vs 10-01 give different heights inside the cell.
extends SceneTree
var _f := 0
func _initialize() -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = 2
	shape.map_depth = 2
	shape.map_data = PackedFloat32Array([0.0, 0.0, 0.0, 4.0])
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var space = root.get_world_3d().direct_space_state
	for fp in [Vector2(0.6, 0.3), Vector2(0.3, 0.6), Vector2(0.8, 0.7)]:
		var x : float = fp.x - 0.5
		var z : float = fp.y - 0.5
		var r = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 10, z), Vector3(x, -10, z)))
		var d00_11 : float = 4.0 * minf(fp.x, fp.y)
		var d10_01 : float = 4.0 * maxf(fp.x + fp.y - 1.0, 0.0)
		print("[diag] at %s hit=%s   if 00-11: %.2f   if 10-01: %.2f" % [fp, (str(snappedf(r.position.y, 0.01)) if r else "NONE"), d00_11, d10_01])
	return true
