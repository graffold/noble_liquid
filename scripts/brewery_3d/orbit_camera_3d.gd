# orbit_camera_3d.gd
# Third-person orbit camera for the 3D brewery. Follows `target`, orbits (yaw) and
# tilts (pitch) from near top-down to a low side view, and zooms.
#   Mouse: right-drag = orbit/tilt · wheel = zoom
#   Pad:   right stick = orbit/tilt · D-pad up/down = zoom
#   Space toggles between the default 3/4 view and the low SIDE view.
extends Node3D

var target: Node3D = null

var yaw: float = deg_to_rad(18.0)
var pitch: float = deg_to_rad(-36.0)           # negative = looking down
var distance: float = 7.5

const PITCH_TOP := -82.0                       # near top-down
const PITCH_SIDE := -6.0                       # low side view
const DIST_MIN := 2.2
const DIST_MAX := 22.0
const ZOOM_STEP := 1.15
const MOUSE_YAW := 0.006
const MOUSE_PITCH := 0.005
const STICK_YAW := 2.4                          # rad/s at full deflection
const STICK_PITCH := 1.4
const FOLLOW := 10.0
const LOOK_HEIGHT := 1.0                        # aim at the player's chest

var _cam: Camera3D = null
var _dragging := false
var _dist_target := 7.5
var _pitch_target := deg_to_rad(-36.0)
var _side_view := false

func _ready() -> void:
	_cam = Camera3D.new()
	_cam.fov = 45.0
	_cam.near = 0.05
	add_child(_cam)
	_cam.current = true
	_dist_target = distance
	_pitch_target = pitch
	if target:
		global_position = target.global_position + Vector3(0, LOOK_HEIGHT, 0)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-1)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		yaw -= mm.relative.x * MOUSE_YAW
		_pitch_target = clampf(_pitch_target - mm.relative.y * MOUSE_PITCH, deg_to_rad(PITCH_TOP), deg_to_rad(PITCH_SIDE))
	elif event is InputEventJoypadButton and event.pressed:
		var jb := event as InputEventJoypadButton
		if jb.button_index == JOY_BUTTON_DPAD_UP:
			_zoom(-1)
		elif jb.button_index == JOY_BUTTON_DPAD_DOWN:
			_zoom(1)
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_SPACE:
		_side_view = not _side_view
		_pitch_target = deg_to_rad(-8.0) if _side_view else deg_to_rad(-36.0)

func _zoom(dir: int) -> void:
	_dist_target = clampf(_dist_target * pow(ZOOM_STEP, dir), DIST_MIN, DIST_MAX)

func _process(delta: float) -> void:
	# right stick orbit / tilt (actions registered by InputSetup)
	var sx := Input.get_axis("look_left", "look_right") if InputMap.has_action("look_left") else 0.0
	var sy := Input.get_axis("look_up", "look_down") if InputMap.has_action("look_up") else 0.0
	yaw -= sx * STICK_YAW * delta
	_pitch_target = clampf(_pitch_target - sy * STICK_PITCH * delta, deg_to_rad(PITCH_TOP), deg_to_rad(PITCH_SIDE))

	var k := 1.0 - exp(-FOLLOW * delta)
	if target:
		global_position = global_position.lerp(target.global_position + Vector3(0, LOOK_HEIGHT, 0), k)
	pitch = lerpf(pitch, _pitch_target, k)
	distance = lerpf(distance, _dist_target, k)
	rotation = Vector3(pitch, yaw, 0.0)
	_cam.position = Vector3(0, 0, distance)
