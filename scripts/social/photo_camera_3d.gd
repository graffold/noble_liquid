class_name PhotoCamera3D
extends PhotoCamera
## The CAMERA on the road — a photo of your car mid-delivery. Same viewfinder,
## shutter and camera roll as PhotoCamera, but the view is a 3D orbit camera
## around the car: swing it a full 360°, tilt from bumper-low to bird's-eye,
## zoom in or out, or jump between ready-made angles. The world pauses while you
## frame it (photo mode).
##   PhotoCamera3D.open_car(tree) → over the current driving map
## Keys: WASD/arrows orbit + tilt · wheel or Q/E zoom · Tab / Shift+Tab angles ·
##       Space/Enter snap · Esc close.   Pad: left stick orbit · LT/RT zoom ·
##       D-pad ◀▶ / LB RB angles · D-pad ▲▼ zoom · A snap · B close.
##       Mouse: drag to orbit, wheel zoom.

const ORBIT_SPEED: float = 1.9          # rad / s at full stick
const TILT_MIN: float = 0.03
const TILT_MAX: float = 1.45
const ANGLES := [                       # [label, yaw from the car's nose (rad), tilt, zoom]
	["Front three-quarter", 0.75, 0.18, 1.0],
	["Side profile", PI * 0.5, 0.08, 0.9],
	["Rear three-quarter", PI - 0.75, 0.20, 1.0],
	["Straight on", 0.0, 0.10, 1.1],
	["Low hero", 0.55, 0.035, 1.35],
	["Bird's eye", 0.9, 1.25, 0.75],
]

var _car: Node3D = null
var _cam3: Camera3D
var _yaw: float = 0.75                  # around the car, 0 = in front of its nose
var _tilt: float = 0.18
var _t_yaw: float = 0.75
var _t_tilt: float = 0.18
var _angle_i: int = 0
var _aabb: AABB = AABB(Vector3(-1, 0, -2), Vector3(2, 1.4, 4))
var _radius: float = 2.5


static func open_car(tree: SceneTree) -> PhotoCamera:
	var cam := PhotoCamera3D.new()
	var host: Node = tree.current_scene if tree.current_scene else tree.root
	host.add_child(cam)
	return cam

## The player's car on this driving map (null off the road).
static func find_car(tree: SceneTree) -> Node3D:
	var s: Node = tree.current_scene
	if s == null:
		return null
	var v = s.get("_van")
	if v is Node3D and is_instance_valid(v):
		return v
	return null

static func car_available(tree: SceneTree) -> bool:
	return tree.root.get_camera_3d() != null and find_car(tree) != null


func _ready() -> void:
	layer = 108
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_scene_tag = "road"
	_car = PhotoCamera3D.find_car(get_tree())
	_measure_car()
	_min_zoom = 0.35
	_max_zoom = 4.0        # 3D stays sharp at any zoom — this is just "bumper close"
	_target_zoom = 1.0
	_zoom = 1.0
	_build()
	_apply_angle(0, true)


func _measure_car() -> void:
	if _car == null:
		return
	var body = _car.get("_body")
	var root3: Node3D = body if body is Node3D else _car
	var inv: Transform3D = _car.global_transform.affine_inverse()
	var have := false
	var box := AABB()
	for m in root3.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var b: AABB = (inv * mi.global_transform) * mi.get_aabb()
		if b.size.length() > 30.0:
			continue                    # skid / smoke helpers, not the car
		box = b if not have else box.merge(b)
		have = true
	if have:
		_aabb = box
	_radius = maxf(1.2, _aabb.size.length() * 0.5)


func _make_view() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(OUT_PX, OUT_PX)
	_vp.world_3d = get_tree().root.find_world_3d()
	_vp.transparent_bg = false
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_cam3 = Camera3D.new()
	var drive_cam: Camera3D = get_tree().root.get_camera_3d()
	_cam3.fov = 50.0
	_cam3.near = 0.05
	_cam3.far = drive_cam.far if drive_cam else 4000.0
	if drive_cam and drive_cam.environment:
		_cam3.environment = drive_cam.environment
	_vp.add_child(_cam3)
	_cam3.current = true
	_hide_road_helpers()
	_place_cam()


# ── Keep the driving helpers out of the shot ──────────────────────────────────
## The green "load here" box on the car, the guide arrow over it and the glowing
## stop markers help you drive, they aren't part of the photo: they move to a
## render layer this camera doesn't see (the driving camera still does).
const HIDE_LAYER_3D: int = 1 << 19
var _hidden3: Array = []                # [[VisualInstance3D, old layers]]

func _hide_road_helpers() -> void:
	var roots: Array = []
	if _car != null:
		var lm = _car.get("_load_markers")
		if lm is Array:
			roots.append_array(lm)
	var stack: Array = [get_tree().current_scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null:
			continue
		var sc = n.get_script()
		if sc is Script and (sc as Script).resource_path.ends_with("_route_driver.gd"):
			if n.get("_arrow") is Node3D:
				roots.append(n.get("_arrow"))
			var mk = n.get("_markers")
			if mk is Dictionary:
				roots.append_array((mk as Dictionary).values())
			continue
		stack.append_array(n.get_children())
	for r in roots:
		if not (r is Node) or not is_instance_valid(r):
			continue
		var vis: Array = (r as Node).find_children("*", "VisualInstance3D", true, false)
		if r is VisualInstance3D:
			vis.append(r)
		for v in vis:
			var vi := v as VisualInstance3D
			_hidden3.append([vi, vi.layers])
			vi.layers = HIDE_LAYER_3D
	_cam3.cull_mask = 0xFFFFF & ~HIDE_LAYER_3D

func _exit_tree() -> void:
	for h in _hidden3:
		if is_instance_valid(h[0]):
			(h[0] as VisualInstance3D).layers = int(h[1])
	_hidden3 = []

func _button_specs() -> Array:
	return [["◀ Angle", func(): _step_subject(-1)], ["Angle ▶", func(): _step_subject(1)],
		["－ Wider", func(): _zoom_by(1.0 / 1.2)],
		["＋ Closer", func(): _zoom_by(1.2)],
		["📸  SNAP", _snap], ["Done", _close]]

func _help_text() -> String:
	return "Swing 360°: WASD / stick / drag · Zoom: wheel / Q E / triggers · Angles: Tab / D-pad · Snap: Space / A · Done: Esc / B"


# ── Orbit ─────────────────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): v.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): v.y += 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): v.y -= 1
	var js := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if js.length() > 0.2:
		v += js
	var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), -Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if rs.length() > 0.2:
		v += rs
	if v != Vector2.ZERO:
		v = v.limit_length(1.0)
		_t_yaw += v.x * ORBIT_SPEED * delta
		_t_tilt = clampf(_t_tilt + v.y * ORBIT_SPEED * 0.6 * delta, TILT_MIN, TILT_MAX)
		_mark_free()
	var zin: float = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)
	if Input.is_key_pressed(KEY_E): zin += 1.0
	if Input.is_key_pressed(KEY_Q): zin -= 1.0
	if absf(zin) > 0.15:
		_zoom_by(exp(zin * 1.2 * delta))
	var k: float = 1.0 - exp(-9.0 * delta)
	_yaw = lerp_angle(_yaw, _t_yaw, k)
	_tilt = lerpf(_tilt, _t_tilt, k)
	_zoom = lerpf(_zoom, _target_zoom, k)
	_place_cam()

func _place_cam() -> void:
	if _cam3 == null or _car == null or not is_instance_valid(_car):
		return
	var xf: Transform3D = _car.global_transform
	var centre: Vector3 = xf * _aabb.get_center()
	var nose: Vector3 = -xf.basis.z.normalized()          # cars drive along -Z
	var up := Vector3.UP
	var side: Vector3 = nose.cross(up).normalized()
	var dir: Vector3 = (nose * cos(_yaw) + side * sin(_yaw)) * cos(_tilt) + up * sin(_tilt)
	var dist: float = _radius * 2.6 / maxf(0.2, _zoom)
	var pos: Vector3 = centre + dir * dist
	pos.y = maxf(pos.y, xf.origin.y + 0.12)              # never under the road
	_cam3.global_position = pos
	if pos.distance_to(centre) > 0.01:
		_cam3.look_at(centre, Vector3.UP)

func _on_preview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(1.1)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(1.0 / 1.1)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_t_yaw -= mm.relative.x * 0.008
		_t_tilt = clampf(_t_tilt + mm.relative.y * 0.006, TILT_MIN, TILT_MAX)
		_yaw = _t_yaw
		_tilt = _t_tilt
		_mark_free()

func _settle() -> void:
	_yaw = _t_yaw
	_tilt = _t_tilt
	_zoom = _target_zoom
	_place_cam()

# Tab / D-pad walk the ready-made angles.
func _step_subject(dir: int) -> void:
	_apply_angle(posmod(_angle_i + dir, ANGLES.size()) if _angle_i >= 0 else (0 if dir > 0 else ANGLES.size() - 1), false)

func _apply_angle(i: int, snap_now: bool) -> void:
	_angle_i = i
	var a: Array = ANGLES[i]
	# keep turning the short way round from where the camera is now
	_t_yaw = _yaw + wrapf(float(a[1]) - _yaw, -PI, PI)
	_t_tilt = float(a[2])
	_target_zoom = float(a[3])
	if snap_now:
		_settle()
	_update_subject_label()

func _mark_free() -> void:
	if _angle_i != -1:
		_angle_i = -1
		_update_subject_label()

func _update_subject_label() -> void:
	if _subject_lbl == null:
		return
	var car: String = _car_name()
	if _angle_i >= 0:
		_subject_lbl.text = "🚗  %s — %s   (%d/%d)" % [car, str(ANGLES[_angle_i][0]), _angle_i + 1, ANGLES.size()]
	else:
		_subject_lbl.text = "🚗  %s — your angle" % car

func _toggle_player() -> void:
	_flash_status("You're behind the wheel — the car is the star here.")

func _car_name() -> String:
	if _car != null:
		var veh = _car.get("vehicle")
		if veh != null and veh.get("vehicle_name") != null and str(veh.vehicle_name) != "":
			return str(veh.vehicle_name)
	return "Your car"

func _map_name() -> String:
	var s: Node = get_tree().current_scene
	var p: String = s.scene_file_path.get_file() if s else ""
	return {"heights2.tscn": "The Heights", "new_heights.tscn": "New Heights",
		"heights_campus.tscn": "the campus", "crystal_oasis.tscn": "Crystal Oasis",
		"dirt_lesson.tscn": "Maple Meadows", "maple_meadows.tscn": "Maple Meadows",
		"delivery_test_track_3d.tscn": "the test track"}.get(p, "the road")


# ── What's in the shot ────────────────────────────────────────────────────────
func _describe(img: Image) -> Dictionary:
	var notes: Array = []
	var q: float = 0.72
	# where the car's box lands in the frame
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var behind := false
	var xf: Transform3D = _car.global_transform if _car else Transform3D.IDENTITY
	for i in 8:
		var c: Vector3 = xf * _aabb.get_endpoint(i)
		if _cam3.is_position_behind(c):
			behind = true
			continue
		var s: Vector2 = _cam3.unproject_position(c) / float(OUT_PX)
		lo = Vector2(minf(lo.x, s.x), minf(lo.y, s.y))
		hi = Vector2(maxf(hi.x, s.x), maxf(hi.y, s.y))
	if behind or lo.x == INF:
		q -= 0.25
		notes.append({ "text": "The car's barely in it", "good": false })
	else:
		var box := Rect2(lo, hi - lo)
		var vis: Rect2 = box.intersection(Rect2(0, 0, 1, 1))
		var fill: float = vis.get_area()
		var cut: float = 1.0 - vis.get_area() / maxf(0.0001, box.get_area())
		if cut > 0.18:
			q -= 0.14 if fill < 0.75 else 0.04
			notes.append({ "text": "The car's cut off at the edge", "good": false } if fill < 0.75 else { "text": "Tight crop — all car", "good": true })
		if fill < 0.06:
			q -= 0.14
			notes.append({ "text": "The car's tiny — get closer", "good": false })
		elif fill > 0.18 and fill < 0.6:
			q += 0.05
			notes.append({ "text": "Car fills the frame nicely", "good": true })
		var c2: Vector2 = vis.get_center()
		if minf(absf(c2.x - 1.0 / 3.0), absf(c2.x - 2.0 / 3.0)) < 0.07:
			q += 0.07
			notes.append({ "text": "Rule of thirds — nice framing", "good": true })
	if _tilt < 0.08:
		q += 0.05
		notes.append({ "text": "Low angle — the car looks fast", "good": true })
	elif _tilt > 1.0:
		notes.append({ "text": "Bird's eye — shows the load", "good": true })
	var small: Image = img.duplicate()
	small.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	var luma: float = 0.0
	for y in 16:
		for x in 16:
			luma += small.get_pixel(x, y).get_luminance()
	luma /= 256.0
	var label: String = "%s in %s" % [_car_name(), _map_name()]
	notes.push_front({ "text": label, "good": true })
	var tags: Array = ["road"]
	if _map_name() in ["The Heights", "New Heights", "the campus"]:
		tags.append("heights")        # counts as shot in the Heights (SocialMediaState HEIGHTS_*)
	return { "label": label, "tags": tags, "subject_score": clampf(q, 0.05, 1.0), "notes": notes,
		"luma": snappedf(luma, 0.01), "beer": "", "detail": "the delivery car", "scene": "road" }

func _limit_note() -> String:
	return "🔍 That's as close as the camera gets to the car."
