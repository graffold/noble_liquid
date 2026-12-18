# delivery_van.gd — the drivable delivery vehicle.
# ─────────────────────────────────────────────────────────────────────────────
# Heavy, grounded, arcade driving that READS its numbers from a DeliveryVehicle
# (vehicle personality + upgrades + how the pallet is packed). The feel targets:
#   * Heavy inertia — momentum carries; you don't stop on a dime.
#   * Grounded traction — grip kills sideways slide (tunable per load/vehicle).
#   * Aggressive accel to a STRICT top-speed cap.
#   * Rigid wall hits — smack a wall and velocity dies (small bounce-back to ~0).
#   * Exaggerated jumps — ramps launch you; heading is LOCKED at takeoff, you
#     just fly the arc you set up.
#   * Weight matters — nose-heavy pushes (understeer), tail-heavy steps out
#     (oversteer), a lopsided pallet PULLS to one side, a tall load ROLLS, a
#     trailer SWAYS. All of it eases as you deliver and the load lightens.
#
# Set `vehicle` (a DeliveryVehicle) before/after _ready; call refresh() if you
# change its load or upgrades so the handling re-reads.
# ─────────────────────────────────────────────────────────────────────────────
extends CharacterBody2D
class_name DeliveryVan

# ── Tuning constants (feel; independent of any particular vehicle) ────────────
const REVERSE_FACTOR : float = 0.45   # reverse is slower than forward
const ENGINE_DRAG    : float = 240.0  # coast-down when off throttle (px/s^2)
const BASE_STEER_RATE: float = 2.6    # rad/s at full steer, reference speed
const STEER_REF_SPEED: float = 160.0  # speed where steering is most effective
const GRIP_K         : float = 9.0    # how fast grip snaps velocity to heading
const PULL_K         : float = 90.0   # lateral drift force from a lopsided load
const WALL_BOUNCE    : float = 0.15   # fraction of speed kept, reversed, on a hit
const JUMP_GRAVITY   : float = 2.2    # fake vertical gravity (height units/s^2)

# ── The vehicle this van represents (personality + upgrades + load) ──────────
var vehicle : DeliveryVehicle = null

# cached handling (refreshed on load/upgrade change)
var _h : Dictionary = {}

# ── Airborne (jump) state ────────────────────────────────────────────────────
var _height    : float = 0.0     # 0 = on the ground
var _v_height  : float = 0.0     # vertical speed
var _airborne  : bool  = false

# ── Visual refs ──────────────────────────────────────────────────────────────
var _body   : Node2D = null
var _shadow : ColorRect = null
var _camera : Camera2D  = null

signal handling_changed(h: Dictionary)


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	if vehicle == null:
		vehicle = DeliveryVehicle.new("Velvet Bubble")
	refresh()
	_build_visual()


## Re-read the handling numbers after the load or upgrades change.
func refresh() -> void:
	if vehicle:
		_h = vehicle.final_handling()
		handling_changed.emit(_h)


# ═════════════════════════════════════════════════════════════════════════════
#  DRIVING
# ═════════════════════════════════════════════════════════════════════════════

func _physics_process(delta: float) -> void:
	if _h.is_empty():
		return

	# ── in the air: locked heading, fly the arc, ignore steering & walls ──
	if _airborne:
		_process_jump(delta)
		return

	var throttle : float = Input.get_axis("move_down", "move_up")   # W +1 / S -1
	var steer    : float = Input.get_axis("move_left", "move_right") # A -1 / D +1

	var forward   : Vector2 = Vector2.UP.rotated(rotation)
	var fwd_speed : float   = velocity.dot(forward)
	var top       : float   = _h["top_speed"]

	# ── longitudinal: aggressive accel to a hard cap, heavy coast-down ──
	if throttle > 0.05:
		fwd_speed = min(fwd_speed + _h["accel_force"] * throttle * delta, top)
	elif throttle < -0.05:
		fwd_speed = max(fwd_speed + _h["accel_force"] * REVERSE_FACTOR * throttle * delta,
						-top * REVERSE_FACTOR)
	else:
		fwd_speed = move_toward(fwd_speed, 0.0, ENGINE_DRAG * delta)

	# ── steering (needs to be rolling) with under/oversteer from the load ──
	var speed : float = velocity.length()
	if absf(fwd_speed) > 6.0:
		var speed_factor : float = clampf(speed / STEER_REF_SPEED, 0.15, 1.0)
		# balance >0 = oversteer (rotate MORE), <0 = understeer (rotate LESS)
		var balance_gain : float = 1.0 + _h["balance"] * 0.6
		var rate : float = BASE_STEER_RATE * _h["steer_response"] * speed_factor * balance_gain
		rotation += steer * rate * delta * signf(fwd_speed)

	# trailer sway: a speed-scaled wag that fights you the faster you go
	if _h["sway"] > 0.01 and speed > 40.0:
		var t : float = Time.get_ticks_msec() / 1000.0
		rotation += sin(t * 5.0) * _h["sway"] * 0.02 * (speed / top)

	# ── rebuild velocity: grip snaps it toward the heading; low grip = slide ──
	var new_forward : Vector2 = Vector2.UP.rotated(rotation)
	var target_vel  : Vector2 = new_forward * fwd_speed
	# oversteer bleeds a little grip at speed so the tail keeps stepping out
	var grip_eff : float = _h["grip"] * (1.0 - maxf(_h["balance"], 0.0) * 0.2)
	velocity = velocity.lerp(target_vel, clampf(grip_eff * GRIP_K * delta, 0.0, 1.0))

	# ── lopsided load drags you toward the heavy side ──
	if absf(_h["side_pull"]) > 0.02:
		var right : Vector2 = Vector2.RIGHT.rotated(rotation)
		velocity += right * _h["side_pull"] * PULL_K * delta

	# ── move, then RIGID wall response: kill momentum, tiny bounce-back ──
	move_and_slide()
	if get_slide_collision_count() > 0:
		velocity = -velocity * WALL_BOUNCE


# ═════════════════════════════════════════════════════════════════════════════
#  JUMPS
# ═════════════════════════════════════════════════════════════════════════════

## Called by a ramp (Area2D in group "ramp") when the van drives onto it.
func launch(power: float = 1.0) -> void:
	if _airborne:
		return
	var speed : float = velocity.length()
	if speed < 60.0:
		return                                   # too slow to catch air
	_airborne = true
	# entry speed sets how high/long — heading & velocity are LOCKED now
	_v_height = clampf(speed / _h["top_speed"], 0.3, 1.2) * 90.0 * power


func _process_jump(delta: float) -> void:
	_v_height -= JUMP_GRAVITY * 60.0 * delta
	_height   += _v_height * delta
	# keep flying in whatever direction we launched (no air steering)
	move_and_slide()
	if _height <= 0.0:
		_height = 0.0
		_airborne = false
		# a hard landing scrubs a bit of speed
		velocity *= 0.9
	_apply_height_visual()


func _apply_height_visual() -> void:
	if _body:
		var s : float = 1.0 + _height / 220.0
		_body.scale = Vector2(s, s)
		_body.position = Vector2(0, -_height)   # lift the body, shadow stays down
	if _shadow:
		var sc : float = clampf(1.0 - _height / 300.0, 0.4, 1.0)
		_shadow.scale = Vector2(sc, sc)
		_shadow.modulate.a = clampf(0.5 - _height / 400.0, 0.15, 0.5)


# ═════════════════════════════════════════════════════════════════════════════
#  VISUAL (placeholder) + CAMERA
# ═════════════════════════════════════════════════════════════════════════════

func _build_visual() -> void:
	var v = vehicle.spec()
	var size : Vector2 = v.body_size if v else Vector2(90, 165)

	# collision
	if not _has_collision():
		var shape = RectangleShape2D.new()
		shape.size = size
		var col = CollisionShape2D.new()
		col.shape = shape
		add_child(col)

	# shadow (stays on the ground during jumps)
	_shadow = ColorRect.new()
	_shadow.color = Color(0, 0, 0, 0.35)
	_shadow.size = size
	_shadow.position = -size / 2.0
	_shadow.name = "Shadow"
	add_child(_shadow)

	# body group (scaled/lifted on jumps)
	_body = Node2D.new()
	_body.name = "Body"
	add_child(_body)

	var rect = ColorRect.new()
	rect.color = Color(0.75, 0.35, 0.25)
	rect.size = size
	rect.position = -size / 2.0
	rect.name = "Chassis"
	_body.add_child(rect)

	# cab (front) so you can read facing — front is -Y (up)
	var cab = ColorRect.new()
	cab.color = Color(0.30, 0.55, 0.75)
	cab.size = Vector2(size.x - 12, size.y * 0.32)
	cab.position = Vector2(-(size.x - 12) / 2.0, -size.y / 2.0 + 6)
	_body.add_child(cab)

	# pallet block(s) at the mount, so you SEE where the weight rides
	_draw_pallet_marker(v, size)

	# camera
	_camera = Camera2D.new()
	_camera.zoom = Vector2(0.9, 0.9)
	_camera.position_smoothing_enabled = true
	add_child(_camera)
	_camera.make_current()


func _draw_pallet_marker(v, size: Vector2) -> void:
	if v == null or vehicle.pallets.is_empty():
		return
	var mount_y : float = v.mount_offset * (size.y * 0.32)   # -nose .. +tail
	var pw : Vector2 = Vector2(min(size.x - 10, 80), 44)
	var pal = ColorRect.new()
	pal.color = Color(0.55, 0.4, 0.2)
	pal.size = pw
	pal.position = Vector2(-pw.x / 2.0, mount_y - pw.y / 2.0)
	pal.name = "PalletMarker"
	_body.add_child(pal)


func _has_collision() -> bool:
	for c in get_children():
		if c is CollisionShape2D:
			return true
	return false
