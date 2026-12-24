# route_arrow.gd — the see-through gold 3D arrow that points the driver at a delivery stop.
# Shared by both delivery routes (delivery_route_driver.gd, nh_route_driver.gd) so they look and move the same.
# Call point_at() every frame from _process; hide it with `visible = false`.
extends Node3D

const HEIGHT: float = 4.0      # over the van's origin — only used when there is no camera
# (2026-10-31, user) the arrow rides the TOP-CENTRE of the screen, a fixed distance in front of the chase cam
const SCREEN_Y: float = 0.14   # 0 = top edge, 1 = bottom edge
const CAM_DIST: float = 9.0    # metres in front of the camera
const SCREEN_SIZE: float = 0.14  # scale per half screen height, so it stays one size as the view widens with speed
const TILT: float = 0.38       # radians its top leans toward the camera: low, so it lies flat like a road marking (more reads as "up")
const TURN_SPEED: float = 8.0  # how quickly it swings to a new heading
const ALPHA: float = 0.55      # see-through (2026-10-31, user)
const HALF_THICK: float = 0.09
# the arrow seen from above (x, z), tip toward -Z: one outline, so the see-through head and shaft never overlap
const OUTLINE: Array[Vector2] = [Vector2(0, -1.85), Vector2(0.9, -0.35), Vector2(0.35, -0.35), Vector2(0.35, 1.85),
	Vector2(-0.35, 1.85), Vector2(-0.35, -0.35), Vector2(-0.9, -0.35)]
const RIM: float = 0.09        # width of the dark edge line

var _yaw: float = 0.0          # smoothed heading to the stop, relative to the camera (0 = straight ahead)

func _init() -> void:
	# placed from the DRAWN camera every frame: if physics interpolation also smoothed it, the two fought and the
	# arrow hopped up and down (user 2026-11-02 "jumps up and down a lot ... looks janky")
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.78, 0.15)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.05)
	mat.emission_energy_multiplier = 1.0
	mat.roughness = 0.9                           # lit, so its faces shade and it reads as a 3D arrow
	mat.no_depth_test = true                      # stays visible through the roof / a pallet
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA   # see-through so it never hides the road ahead
	mat.albedo_color.a = ALPHA
	mat.render_priority = 2
	var edge := mat.duplicate() as StandardMaterial3D
	edge.albedo_color = Color(0.12, 0.06, 0.0, ALPHA)
	edge.emission_enabled = false
	edge.cull_mode = BaseMaterial3D.CULL_DISABLED
	edge.render_priority = 1
	_add_mesh(_body_mesh(), mat)
	_add_mesh(_rim_mesh(), edge)
	visible = false

func _add_mesh(mesh: Mesh, m: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## One flat-shaded solid: the outline as top and bottom faces, joined by side walls.
static func _body_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var h := Vector3(0, HALF_THICK, 0)
	for tri in [[0, 1, 6], [2, 3, 4], [2, 4, 5]]:      # head, then the two halves of the shaft
		for i in tri:
			st.add_vertex(_at(OUTLINE[i]) + h)
		for i in [tri[0], tri[2], tri[1]]:
			st.add_vertex(_at(OUTLINE[i]) - h)
	for i in OUTLINE.size():
		var a: Vector3 = _at(OUTLINE[i])
		var b: Vector3 = _at(OUTLINE[(i + 1) % OUTLINE.size()])
		for v in [a + h, a - h, b + h, b + h, a - h, b - h]:
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()

## A thin flat band just outside the outline.
static func _rim_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var outer: PackedVector2Array = Geometry2D.offset_polygon(PackedVector2Array(OUTLINE), RIM, Geometry2D.JOIN_MITER)[0]
	# offset_polygon may start at another corner: pair each inner corner with its nearest outer one
	var pair: Array[Vector2] = []
	for p in OUTLINE:
		var best: Vector2 = outer[0]
		for q in outer:
			if q.distance_to(p) < best.distance_to(p):
				best = q
		pair.append(best)
	var up := Vector3(0, HALF_THICK, 0)
	for i in OUTLINE.size():
		var j: int = (i + 1) % OUTLINE.size()
		for v in [OUTLINE[i], pair[i], OUTLINE[j], OUTLINE[j], pair[i], pair[j]]:
			st.add_vertex(_at(v) + up)
	return st.commit()

static func _at(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)

## Show the arrow and turn it toward `target`. Returns the ground distance from the van in metres.
func point_at(van: Node3D, target: Vector3) -> float:
	var vp: Vector3 = van.get_global_transform_interpolated().origin
	var d := Vector3(target.x - vp.x, 0.0, target.z - vp.z)
	var bob: float = sin(Time.get_ticks_msec() / 1000.0 * 2.0)      # a slow, small bob
	var heading: float = atan2(-d.x, -d.z)
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		transform = Transform3D(Basis(Vector3.UP, heading), vp + Vector3(0, HEIGHT + bob * 0.05, 0))
		visible = true
		return d.length()
	# the camera moves in physics and draws interpolated (Heights) — follow the DRAWN camera or the arrow judders
	var ct: Transform3D = cam.get_global_transform_interpolated()
	var want: float = heading - atan2(ct.basis.z.x, ct.basis.z.z)
	if visible:
		_yaw = lerp_angle(_yaw, want, 1.0 - exp(-TURN_SPEED * get_process_delta_time()))
	else:
		_yaw = want                               # just appeared: no swing from an old heading
	visible = true
	var half: float = tan(deg_to_rad(cam.fov) * 0.5) * CAM_DIST      # half the screen height, in metres, at the arrow
	var lift: float = half * (1.0 - 2.0 * SCREEN_Y)
	var lean: float = atan2(lift, CAM_DIST) + TILT
	var turn := Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, _yaw)
	transform = ct * Transform3D(turn.scaled(Vector3.ONE * half * SCREEN_SIZE), Vector3(0.0, lift + bob * 0.03, -CAM_DIST))
	return d.length()
