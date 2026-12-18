# Turns marks the user drew on the plan_uh_aerial screenshot into world xz (Union Hill ground is flat at y = 0):
#   Godot --path . -s res://tools/_marks_to_world.gd
extends SceneTree
var _s = null
var _f := 0
const MARKS := {          # pixels on the 1280x720 still (the user's screenshot showed it at ~0.585 scale, offset (29, 13))
	"red_A": Vector2(528, 435), "red_B": Vector2(831, 613), "red_C": Vector2(583, 738), "red_D": Vector2(993, 191),
	"blue_E": Vector2(494, 396), "blue_F": Vector2(938, 456), "blue_G": Vector2(569, 644)}
func _initialize() -> void:
	root.size = Vector2i(1600, 1000)
	_s = load("res://scenes/heights_campus.tscn").instantiate()
	_s.set("skip_dressing", true)
	root.add_child(_s)
func _process(_d: float) -> bool:
	_f += 1
	if _f < 5: return false
	var uh = null
	for a in _s.plan_areas:
		if a.area_name == "Union Hill": uh = a
	var uc := Vector3(uh.bbox.get_center().x, 0, uh.bbox.get_center().y)
	var cam := Camera3D.new()
	cam.fov = 50.0
	_s.add_child(cam)
	cam.position = uc + Vector3(80, 230, 260)
	cam.look_at(uc, Vector3.UP)
	cam.make_current()
	for k in MARKS:
		var m : Vector2 = MARKS[k]
		var th := tan(deg_to_rad(50.0) * 0.5)
		var ndc := Vector2(m.x / 1280.0 * 2.0 - 1.0, 1.0 - m.y / 720.0 * 2.0)
		var bas := cam.global_transform.basis
		var d := (-bas.z + bas.x * ndc.x * th * (1280.0 / 720.0) + bas.y * ndc.y * th).normalized()
		var o := cam.global_position
		var t := -o.y / d.y
		var w := o + d * t
		var p := Vector2(w.x, w.z)
		var near_road := 1e9
		for sg in _s._segs:
			near_road = minf(near_road, Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1]).distance_to(p))
		print("MARK %s world (%.0f, %.0f)  nearest road %.0f m" % [k, p.x, p.y, near_road])
		for e in _s.dead_ends():
			if (e["w"] as Vector2).distance_to(p) < 45.0:
				print("    dead end %s at (%.0f, %.0f) %.0f m away; nearest other road %.0f m at (%.0f, %.0f)" % [e["kind"], e["w"].x, e["w"].y, (e["w"] as Vector2).distance_to(p), e["any_d"], e["any_p"].x, e["any_p"].y])
	var W := float(root.get_visible_rect().size.x)
	var Hh := float(root.get_visible_rect().size.y)
	print("VIEW ", W, "x", Hh)
	for nm in [["mid roundabout", Vector3(-716, 0, 356)], ["circle R", Vector3(-572, 0, 196)], ["church green", Vector3(-562, 0, 424)], ["park", Vector3(-667, 0, 160)]]:
		var lp : Vector3 = cam.global_transform.affine_inverse() * (nm[1] as Vector3)
		var th2 := tan(deg_to_rad(50.0) * 0.5)
		var nx := lp.x / (-lp.z * th2 * (W / Hh))
		var ny := lp.y / (-lp.z * th2)
		print("LANDMARK %s ndc (%.3f, %.3f)" % [nm[0], nx, ny])
	quit()
	return true
