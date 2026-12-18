# delivery_van_3d.gd — the 3D drivable delivery vehicle (Crazy-Taxi feel).
# ─────────────────────────────────────────────────────────────────────────────
# Same handling brain as the 2D van (reads DeliveryVehicle.final_handling()),
# ported to 3D so we get a real chase cam, real airborne jumps, and the sky.
# The van stays upright and only steers around Y (arcade, not a sim); grip snaps
# horizontal velocity to the heading, weight makes it push/oversteer/pull/roll,
# ramps launch it for real.
#
# Handling numbers are REAL units (m/s, m/s^2) from a 0-60 mph model, so the 3D
# world is built at human scale (a car is ~2 x 4 m, 60 mph ~= 27 m/s).
# ─────────────────────────────────────────────────────────────────────────────
extends CharacterBody3D
class_name DeliveryVan3D

# ── Scale: body_size px -> 3D metres (handling numbers are already real m/s) ──
const MESH_SCALE  : float = 0.022    # body_size px -> m (90px -> ~2 m wide)

# ── Feel constants ───────────────────────────────────────────────────────────
const REVERSE_FACTOR  : float = 0.40    # reverse tops ~40% of forward (Camino ~26 mph)
const ENGINE_DRAG     : float = 3.5     # m/s^2 gentle coast-down (momentum carries)
const BASE_STEER_RATE : float = 2.6     # rad/s at full steer
const STEER_REF_SPEED : float = 13.0    # m/s where steering peaks (~29 mph)
# ── Yaw inertia (angular momentum): the car can't snap or reverse its turn ────
# instantly. Steering pushes _yaw_rate toward a target; how fast it can change is
# YAW_ACCEL, which drops from _BASE (nimble, low speed) to _MIN (heavy, at/above
# STEER_REF_SPEED). Reversing against the current spin — the quick left→right
# flick — costs an extra COUNTER_RESIST bite on top, so momentum fights it.
const YAW_ACCEL_BASE  : float = 13.0    # rad/s^2 — build/relax rate when slow (snappy)
const YAW_ACCEL_MIN   : float = 6.0     # rad/s^2 — at speed (heavy: flicks take time)
const COUNTER_RESIST  : float = 0.5     # 0..1 — extra slowdown when reversing the yaw at speed
const ALIGN_K         : float = 6.5     # how fast travel-direction chases heading (= grip)
const DRIFT_SCRUB     : float = 0.15    # tiny speed bleed at full sideways slip (lower = drift lasts)
const MAX_SLIP        : float = 1.15    # ~66 deg — cap the slide angle so you drift, not spin
# ── Drift pocket: once the car is sideways past MIN, grip eases toward _GRIP so ─
# the slide SUSTAINS instead of snapping straight. Deeper slide = less correction.
const DRIFT_POCKET_MIN  : float = 0.16   # rad (~9 deg) slip where the pocket starts
const DRIFT_POCKET_MAX  : float = 0.61   # rad (~35 deg) slip where grip is fully eased
const DRIFT_POCKET_GRIP : float = 0.22   # grip multiplier at full slide (lower = drift holds longer)
# Spin guard: the nose can never point more than SPIN_LIMIT away from the actual
# travel direction while driving forward — tight turns SETTLE into a drift at this
# angle instead of whipping the car around backwards. Higher = wilder/looser.
const SPIN_LIMIT        : float = 1.05   # rad (~60 deg) max nose-vs-travel angle
# Countersteer drifting: while sliding, the tail keeps stepping OUT on its own
# (oversteer, stronger on throttle). The player must COUNTERSTEER to balance it and
# hold a steady angle — that's the skill. Higher = the tail runs away faster.
const DRIFT_OVERSTEER   : float = 3.6    # rad/s^2 of self-deepening yaw while drifting
const DRIFT_ENGAGE      : float = 0.30   # rad (~17 deg) slip before oversteer kicks in (dead band = clean exit)
const DRIFT_YAW_DAMP    : float = 2.5    # 1/s — damps yaw while drifting so it can't tank-slap
const MAX_YAW_RATE      : float = 4.0    # rad/s hard cap on turn rate (safety: never runs away)
# Lopsided-load steering pull: a load heavy to one side tugs the car that way, so
# you must hold opposite lock to track straight. Scaled 0..1 by final_handling from
# the lbs imbalance (starts ~200 lb, maxes ~700 lb). This is the peak yaw pull.
const STEER_PULL_YAW    : float = 0.85   # rad/s of self-steer toward the heavy side at full (700 lb+)
const STEER_ASYM        : float = 0.5    # lopsided load: up to ±this on turn rate — faster toward the heavy side, slower toward the light
# Drift MODE (hysteresis): the car is a normal grippy car until a real provocation
# flips it into drift mode, and it snaps back the instant the slide settles. This
# keeps ordinary cornering grippy and gives a clean entry/exit.
const DRIFT_ENTER_ANGLE : float = 0.35   # rad (~20 deg) slide (or handbrake) needed to ENTER drift mode
const DRIFT_EXIT_ANGLE  : float = 0.14   # rad (~8 deg) slide at/below which we snap back to a normal car
const DRIFT_ENTER_SPEED : float = 6.0    # m/s minimum speed to be in drift mode
const DIRT_GRIP       : float = 0.42    # dirt is much looser — big slides in corners
const DIRT_TOP        : float = 0.82    # slower flat-out on the loose stuff
const DIRT_ACCEL_AWD  : float = 0.85    # AWD hooks up on dirt (rally!) — barely bogs
const DIRT_ACCEL_2WD  : float = 0.62    # RWD/FWD bog & spin on the loose stuff
const DIRT_ROLL       : float = 2.0     # rolling resistance — dirt drags you down (m/s^2)
const GRASS_TOP       : float = 0.55    # off-track grass: caps top speed (slows you road->grass)
const GRASS_GRIP      : float = 0.80    # grass is a little slick/loose
const GRASS_ACCEL     : float = 0.90    # drives nearly normally — just can't reach full speed
const GRASS_ROLL      : float = 0.0     # no sticky drag: grass is drivable, only the top-speed cap slows you
const SWEETSPOT_BONUS : float = 2.2     # boost fills this much faster in the green zone
const PULL_K          : float = 3.2     # lateral drift accel from a lopsided load
const HEADON_BOUNCE    : float = 0.30   # head-on hit: bounce back this fraction of the speed
const HEADON_THRESHOLD : float = 0.55   # how square-on before it counts as a crash vs a graze
const WALL_FRICTION    : float = 0.88   # glancing hits keep sliding, just scrub a little
const GRAVITY         : float = 26.0    # m/s^2 (arcade-heavy)
const MAX_WHEEL_TURN  : float = 0.55    # visual front-wheel steer angle (rad ~31 deg)

# ── Suspension / clearance (raycast wheels ride the car on springs) ───────────
const SUSP_TRAVEL   : float = 0.30    # how far the springs can compress/extend (m)
const SUSP_STIFF    : float = 240.0   # spring stiffness EMPTY (snappy); weight softens toward a boat
const SUSP_DAMP     : float = 30.0    # spring damping EMPTY (settles fast); weight slows it
const CLEAR_EXTRA   : float = 0.13    # climbable height above ride height (front-bumper clearance)
const RAY_UP        : float = 0.8     # how far above the wheel the ground-ray starts
const PITCH_INPUT_K : float = 0.11    # nose-up on gas / dive on brake
const ROLL_INPUT_K  : float = 0.10    # body lean in a turn
const LOAD_LEAN_K   : float = 0.34    # static body lean toward the heavier side of the load
const LOAD_LEAN_MAX : float = 0.24    # cap the load lean (~14 deg)
const TERRAIN_TILT_K: float = 0.9     # follow ground slope across the wheels
const TILT_STIFF    : float = 130.0   # pitch/roll spring EMPTY (snappy); weight softens it
const TILT_DAMP     : float = 22.0

# ── Boost / style meter (risky driving = speed) ──────────────────────────────
const BOOST_TOPSPEED_BONUS : float = 0.50   # +50% top speed at full boost
const BOOST_ACCEL_BONUS    : float = 0.60   # +60% accel at full boost
const BOOST_DRAIN          : float = 0.22   # meter bleeds per second
const DRIFT_FILL           : float = 1.00   # meter/sec at a big slide
const NEARMISS_FILL        : float = 0.85   # meter/sec while skimming a wall
const WRONGSIDE_FILL       : float = 0.40   # meter/sec on the wrong side
const HANDBRAKE_GRIP       : float = 0.12   # grip while the handbrake is yanked (lower = hold the slide longer)
const HANDBRAKE_TOP        : float = 7.0    # m/s speed cap while the handbrake is held (keeps donuts/turns TIGHT: radius = speed/yaw)
const HANDBRAKE_SCRUB      : float = 16.0   # m/s^2 how fast speed bleeds down to that cap (a fast entry scrubs off)
const HANDBRAKE_STEER      : float = 1.35   # sharper turn-in while sliding
const DRIFT_SLIP_MIN       : float = 3.0    # m/s sideways to count as a drift

# ── Camera feel ──────────────────────────────────────────────────────────────
const CAM_DIST     : float = 7.0
const CAM_HEIGHT   : float = 3.4
const CAM_LOOKAHEAD: float = 6.0
const CAM_LERP     : float = 6.0
const CAM_FOV_BASE : float = 68.0
const CAM_FOV_MAX  : float = 85.0    # widens with speed+boost (half the old sweep = closer feel)
const DRIFT_CAM_BIAS : float = 0.45  # 0 = always behind heading, 1 = fully behind travel

var vehicle : DeliveryVehicle = null
var _h : Dictionary = {}

var _camera   : Camera3D = null
var _body     : Node3D   = null
var _near_area : Area3D  = null
var _land_shake : float = 0.0
var _cam_dir  : Vector3 = Vector3.FORWARD   # smoothed direction the camera sits behind
var _look_orbit : float = 0.0               # right-stick free-look orbit angle
var _wheel_fl : Node3D = null               # front wheels (steer visually)
var _wheel_fr : Node3D = null
var _wheel_turn : float = 0.0
var _spin_wheels : Array = []               # imported wheels that roll: {node, axis, r, sgn, base, ang}
# engine-bay animation for imported models: nodes named EngSpin_<part>_r<ratio x100 vs crank> spin about
# their local X; EngBelt_<name>_s<crank radius mm> belts (u = arc length in m) get scrolling ribs.
const ENG_IDLE_TPS : float = 0.6              # crank turns/sec SHOWN at idle (visual scale, not real rpm)
const ENG_MAX_TPS  : float = 6.0              # ...at top speed (kept low so the eye can follow it — no strobing)
const ENG_REV_TPS  : float = 2.0              # extra on the gas (revs even at a standstill)
const ENG_RESPONSE : float = 4.0              # how fast the revs chase their target (1/s)
const BELT_RIB_SPACING : float = 0.045        # metres between the moving marks on a belt
var _eng_spins : Array = []                   # {node, base, ratio, ang}
var _eng_belts : Array = []                   # {mat, r, off}
# EngValve_<name>_a<deg>: throttle butterflies (e.g. a blower scoop) — turn about their shaft (Blender local Y =
# glTF/Godot local Z) by gas x deg, closed at idle.
const VALVE_RESPONSE : float = 8.0            # how fast the butterflies chase the pedal (1/s)
var _eng_valves : Array = []                  # {node, base, max}
var _valve_open : float = 0.0
var _eng_tps   : float = 0.0
var _belt_shader_res : Shader = null
var _yaw_rate   : float = 0.0               # current turn rate (rad/s) — has momentum, can't snap
var _drift_active : bool = false            # true = drift mode (loose); false = normal grippy car
var _brake_mats : Array = []                 # brake-light materials (model lens or fallback boxes) to glow
var _smoke      : Array = []                 # CPUParticles3D at the rear wheels (handbrake)
var _mesh_aabb  : AABB = AABB()              # imported model's bounds in _body space (for light placement)
var _drift_hold : float = 0.0               # grace window keeping the slide alive after handbrake release
var _bed_y   : float = 0.0                   # local Y of the load-bed floor (for cargo)
var _cargo_z : float = 0.0                   # local Z the pallet rides at
var _load_markers : Array = []               # green load envelopes (one per pallet spot in use)
var _speed_fx : SpeedLines = null            # rushing-air streak overlay

# suspension state
var _susp_vel   : float = 0.0   # vertical spring velocity
var _pitch      : float = 0.0   # body pitch (squat/dive/terrain)
var _pitch_vel  : float = 0.0
var _roll       : float = 0.0   # body roll (lean/terrain)
var _roll_vel   : float = 0.0
var _prev_fwd   : float = 0.0   # for longitudinal-accel pitch
var _ground_ok  : bool  = false # wheels found ground last sample
var _ground_y   : float = 0.0   # target car Y from the wheels
var _front_y    : float = 0.0   # avg ground under front wheels
var _rear_y     : float = 0.0
var _left_y     : float = 0.0
var _right_y    : float = 0.0
var _pitch_tgt  : float = 0.0
var _roll_tgt   : float = 0.0
var _jump_lock  : float = 0.0   # forces airborne briefly after a ramp launch
var _susp_travel : float = 0.30 # current allowed shock travel (half empty .. full loaded)

# live style state (read by the HUD)
var boost        : float = 0.0     # 0..1
var drifting     : bool  = false
var near_missing : bool  = false
var wrong_side_active : bool = false   # set by the environment (needs road data)
var on_dirt      : bool  = false   # last floor was a "dirt" body (looser feel)
var on_grass     : bool  = false   # off the asphalt (set by the environment) — slow
# drift sweet-spot guide (degrees)
var slip_deg       : float = 0.0   # where the back of the car actually is
var target_slip_deg: float = 0.0   # the ideal angle for this speed + turn
var slip_tol_deg   : float = 9.0   # half-width of the green zone
var in_sweet_spot  : bool  = false

signal handling_changed(h: Dictionary)
signal jumped()
signal landed(air_time: float)

var _air_time : float = 0.0


func _ready() -> void:
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.6
	if vehicle == null:
		vehicle = DeliveryVehicle.new("Velvet Bubble")
	refresh()
	_build_visual()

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

	var forward : Vector3 = -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right : Vector3 = Vector3.UP.cross(forward).normalized()

	_sample_wheels()                      # raycast the 4 wheels
	_jump_lock = maxf(_jump_lock - delta, 0.0)
	var grounded : bool = _ground_ok and _jump_lock <= 0.0
	# boost (from stylish driving) supercharges top speed + accel
	var top   : float = _h["top_speed"]   * (1.0 + boost * BOOST_TOPSPEED_BONUS)
	var accel : float = _h["accel_force"] * (1.0 + boost * BOOST_ACCEL_BONUS)
	if on_dirt:
		top *= DIRT_TOP
	if on_grass:
		top *= GRASS_TOP

	var hvel : Vector3 = Vector3(velocity.x, 0.0, velocity.z)

	if grounded:
		var throttle : float = Input.get_axis("brake", "gas")            # RT gas / LT brake
		var steer    : float = Input.get_axis("move_right", "move_left")  # stick / A,D
		var handbrake : bool = Input.is_action_pressed("handbrake")
		var speed : float = hvel.length()

		# keep the slide alive briefly after the handbrake is released
		if handbrake and drifting:
			_drift_hold = 0.45
		else:
			_drift_hold = maxf(_drift_hold - delta, 0.0)

		# ── DRIFT MODE (hysteresis): normal grippy car until provoked, snaps back
		#    to normal the instant the slide settles. Enter on handbrake or a big
		#    slide at speed; exit when nearly straight and off the handbrake. ──
		var _slip_now : float = 0.0
		if speed > 1.0:
			_slip_now = forward.angle_to(hvel / speed)
		if _drift_active:
			if not handbrake and (_slip_now < DRIFT_EXIT_ANGLE or speed < DRIFT_ENTER_SPEED * 0.4):
				_drift_active = false
		else:
			if handbrake or (speed > DRIFT_ENTER_SPEED and _slip_now > DRIFT_ENTER_ANGLE):
				_drift_active = true

		# ── DRIVETRAIN CHARACTER ──
		# RWD: power-on OVERSTEER (tail steps out), lower grip, launch wheelspin.
		# FWD: power-on UNDERSTEER (nose pushes wide), grippy-straight, torque-steer.
		# AWD: planted, highest grip, neutral — hard to upset.
		var dtrain : String = vehicle.spec().drivetrain
		var dt_grip : float = 0.90                          # RWD default
		var power_bal : float = 0.55 * maxf(throttle, 0.0)  # + = oversteer on power
		if dtrain == "AWD":
			dt_grip = 1.20
			power_bal = -0.10 * maxf(throttle, 0.0)
		elif dtrain == "FWD":
			dt_grip = 1.05
			power_bal = -0.55 * maxf(throttle, 0.0)         # - = understeer on power
		var eff_balance : float = _h["balance"] + power_bal
		# RWD lights up the rears off the line (a beat of launch wheelspin)
		if dtrain == "RWD" and speed < 6.0 and throttle > 0.5:
			accel *= 0.72
		# dirt bogs the power down — AWD hooks up, 2WD spins (the rally payoff)
		if on_dirt:
			accel *= (DIRT_ACCEL_AWD if dtrain == "AWD" else DIRT_ACCEL_2WD)
		if on_grass:
			accel *= GRASS_ACCEL

		# ── steer (while rolling); handbrake sharpens turn-in ──
		if speed > 0.4:
			var speed_factor : float = clampf(speed / STEER_REF_SPEED, 0.22, 1.0)
			# handbrake keeps strong turn-in even when nearly stopped, so you can whip
			# the car around tight at low speed (handbrake pivots / aggressive slow drift).
			if handbrake:
				speed_factor = maxf(speed_factor, 0.85)
			var balance_gain : float = 1.0 + eff_balance * 0.6
			var hb_steer : float = HANDBRAKE_STEER if handbrake else 1.0
			var target_rate : float = steer * BASE_STEER_RATE * _h["steer_response"] * speed_factor * balance_gain * hb_steer
			# lopsided load: turn FASTER toward the heavy side, SLOWER toward the light one.
			var _la : float = _h.get("load_asym", 0.0)   # + = heavy right
			if absf(_la) > 0.001 and steer != 0.0:
				var _toward_heavy : float = -signf(_la) * signf(steer)   # +1 toward heavy, -1 toward light
				target_rate *= (1.0 + _toward_heavy * absf(_la) * STEER_ASYM)
			# yaw inertia: ease toward the target turn rate, heavier the faster we go;
			# reversing against the current spin (the flick) costs the most.
			var speed_t2 : float = clampf(speed / STEER_REF_SPEED, 0.0, 1.0)
			var yaw_accel : float = lerpf(YAW_ACCEL_BASE, YAW_ACCEL_MIN, speed_t2)
			if absf(_yaw_rate) > 0.05 and signf(target_rate) != 0.0 and signf(target_rate) != signf(_yaw_rate):
				yaw_accel *= (1.0 - COUNTER_RESIST * speed_t2)
			if handbrake:
				yaw_accel = YAW_ACCEL_BASE            # handbrake breaks momentum on purpose
			_yaw_rate = move_toward(_yaw_rate, target_rate, yaw_accel * delta)
			# COUNTERSTEER DRIFTING: once we are sliding, the tail keeps stepping OUT on
			# its own (oversteer, stronger on throttle/handbrake). This deepens the slide
			# so the player has to countersteer to balance it and hold a steady angle.
			var _tvel0 : Vector3 = Vector3(hvel.x, 0.0, hvel.z)
			if _tvel0.length() > 5.0:
				var _tdir0 : Vector3 = _tvel0.normalized()
				var _slip0 : float = forward.angle_to(_tdir0)          # 0..PI, unsigned
				if _drift_active:
					var _slip_sign : float = signf(forward.cross(_tdir0).y)
					var _taper : float = clampf((SPIN_LIMIT - _slip0) / 0.35, 0.0, 1.0)   # ease off near the cap
					var _provoke : float = maxf(maxf(throttle, 0.0), 1.0 if handbrake else 0.0)
					_yaw_rate += -_slip_sign * DRIFT_OVERSTEER * (0.35 + 0.65 * _provoke) * _taper * delta
					_yaw_rate -= _yaw_rate * DRIFT_YAW_DAMP * delta   # damp so it cannot tank-slap on exit
			_yaw_rate = clampf(_yaw_rate, -MAX_YAW_RATE, MAX_YAW_RATE)   # safety: never let yaw run away
			var moving_dir : float = signf(hvel.dot(forward))
			if moving_dir == 0.0:
				moving_dir = 1.0
			rotation.y += _yaw_rate * delta * moving_dir
			# spin guard: keep the nose within SPIN_LIMIT of the travel direction while
			# driving forward, so tight turns/drifts settle at an angle instead of
			# whipping the car around backwards.
			var tvel : Vector3 = Vector3(hvel.x, 0.0, hvel.z)
			if tvel.length() > 4.0:
				var head : Vector3 = -global_transform.basis.z
				head.y = 0.0
				head = head.normalized()
				var tdir : Vector3 = tvel.normalized()
				if head.dot(tdir) > -0.1:
					var ang : float = head.angle_to(tdir)
					if ang > SPIN_LIMIT:
						rotation.y += signf(head.cross(tdir).y) * (ang - SPIN_LIMIT)
						_yaw_rate *= 0.5
		else:
			_yaw_rate = move_toward(_yaw_rate, 0.0, YAW_ACCEL_BASE * delta)

		# FWD torque-steer: a subtle wander under hard throttle at low-mid speed
		if dtrain == "FWD" and throttle > 0.4 and speed > 1.0 and speed < top * 0.6:
			var tq : float = Time.get_ticks_msec() / 1000.0
			rotation.y += sin(tq * 9.0) * 0.006 * throttle

		# trailer sway
		if _h["sway"] > 0.01 and speed > 2.5:
			var t : float = Time.get_ticks_msec() / 1000.0
			rotation.y += sin(t * 5.0) * _h["sway"] * 0.02 * (speed / max(top, 0.1))

		# lopsided-load steering pull: the heavy side tugs the nose that way, so you
		# hold opposite lock to track straight (0 under ~200 lb, max past ~700 lb).
		var _sp : float = _h.get("steer_pull", 0.0)
		if absf(_sp) > 0.001 and speed > 2.0:
			rotation.y += -_sp * STEER_PULL_YAW * clampf(speed / 8.0, 0.3, 1.0) * delta

		# ── ARCADE DRIFT MODEL ──
		# Momentum is ROTATED toward the heading, never scrubbed, so a slide KEEPS
		# its speed. Grip sets how fast the travel-direction chases where you point:
		# high grip snaps straight (no drift); the handbrake drops grip so you hold
		# a long slide at full speed, then snap out when you release.
		var nf : Vector3 = -global_transform.basis.z
		nf.y = 0.0
		nf = nf.normalized()
		var nr : Vector3 = nf.cross(Vector3.UP)

		# throttle pushes along the heading (keeps momentum up even mid-drift);
		# brake bleeds speed; coasting bleeds gently
		if throttle > 0.05:
			hvel += nf * (accel * throttle * delta)
		elif throttle < -0.05:
			# use SIGNED forward speed so we can tell braking-while-forward from reversing
			if hvel.dot(nf) > 1.5:
				hvel = hvel.move_toward(Vector3.ZERO, _h["brake_decel"] * -throttle * delta)
			else:
				hvel += nf * (accel * REVERSE_FACTOR * throttle * delta)   # drive backward
		else:
			hvel = hvel.move_toward(Vector3.ZERO, ENGINE_DRAG * delta)

		# rolling resistance off the asphalt — dirt drags, grass drags harder. It FADES
		# to zero near a standstill (scaled by speed) so it slows you when moving but
		# never cancels acceleration from a stop — you can always pull away off-road.
		var _roll_fade : float = clampf(hvel.length() / 3.0, 0.0, 1.0)
		if on_dirt:
			hvel = hvel.move_toward(Vector3.ZERO, DIRT_ROLL * _roll_fade * delta)
		if on_grass:
			hvel = hvel.move_toward(Vector3.ZERO, GRASS_ROLL * _roll_fade * delta)

		# slope gravity (downhill builds speed, uphill saps)
		var fn : Vector3 = get_floor_normal()
		if fn.dot(Vector3.UP) < 0.999:
			var g_vec : Vector3 = Vector3(0, -GRAVITY, 0)
			hvel += (g_vec - fn * g_vec.dot(fn)) * delta

		# cap forward speed at top, and reverse at its own (lower) top
		var fwd_comp : float = hvel.dot(nf)
		if fwd_comp > top:
			hvel -= nf * (fwd_comp - top)
		var rev_top : float = top * REVERSE_FACTOR
		if fwd_comp < -rev_top:
			hvel -= nf * (fwd_comp + rev_top)

		# HANDBRAKE speed cap: the broken-loose rear keeps the car SLOW, so donuts and
		# handbrake turns stay tight (radius = speed / yaw). Gas then just sustains the
		# spin instead of driving out into a wide arc. Bleeds down so a fast entry scrubs.
		if handbrake and hvel.length() > HANDBRAKE_TOP:
			hvel = hvel.move_toward(hvel.normalized() * HANDBRAKE_TOP, HANDBRAKE_SCRUB * delta)

		# grip: drivetrain, power-balance, ride height, dirt, handbrake all shape it
		var rh_factor : float = clampf(1.0 - (vehicle.spec().ride_height_m - 0.15) * 0.9, 0.85, 1.08)
		var grip_eff : float = _h["grip"] * (1.0 - maxf(eff_balance, 0.0) * 0.2) * dt_grip * rh_factor
		# a lopsided load also loosens grip — the more it leans, the twitchier it is
		grip_eff *= (1.0 - clampf(absf(_h["side_pull"]) * 0.18, 0.0, 0.28))
		if on_dirt:
			grip_eff *= DIRT_GRIP
		if on_grass:
			grip_eff *= GRASS_GRIP
		if handbrake:
			grip_eff *= HANDBRAKE_GRIP
		elif _drift_hold > 0.0:
			grip_eff *= lerpf(1.0, 0.30, _drift_hold / 0.45)   # grace: slide lingers

		# rotate travel direction toward heading, PRESERVING magnitude
		var mag : float = hvel.length()
		var lat_speed : float = 0.0
		if mag > 0.5:
			var vdir : Vector3 = hvel / mag
			var tgt : Vector3 = nf if vdir.dot(nf) >= -0.4 else -nf
			# DRIFT POCKET: once sideways past MIN, ease off the auto-straightening so
			# the slide sustains itself instead of snapping the nose back to straight.
			var cur_slip : float = vdir.angle_to(tgt)
			if _drift_active and mag > 5.0:
				var dp : float = clampf((cur_slip - DRIFT_POCKET_MIN) / (DRIFT_POCKET_MAX - DRIFT_POCKET_MIN), 0.0, 1.0)
				grip_eff *= lerpf(1.0, DRIFT_POCKET_GRIP, dp)
			var align : float = clampf(grip_eff * ALIGN_K * delta, 0.0, 1.0)
			var ndir : Vector3 = vdir.slerp(tgt, align)
			# clamp the slide angle so you hold a drift instead of spinning out
			var slip_ang : float = ndir.angle_to(tgt)
			if slip_ang > MAX_SLIP:
				ndir = tgt.slerp(ndir, MAX_SLIP / slip_ang)
			mag *= (1.0 - (1.0 - absf(vdir.dot(tgt))) * DRIFT_SCRUB * delta)
			hvel = ndir * mag
			lat_speed = hvel.dot(nr)

		# lopsided load pull
		hvel += nr * _h["side_pull"] * PULL_K * delta

		velocity.x = hvel.x
		velocity.z = hvel.z

		# ── SUSPENSION: spring the car up onto its wheels (climbs curbs/bumps,
		#    bounces on landing). Heavier load = softer + slower springs. ──
		var lr : float = _h.get("load_ratio", 0.0)
		# travel: HALF when empty, full when loaded (the shocks move more under weight)
		var tf : float = 0.5 + 0.5 * clampf(lr, 0.0, 1.0)
		_susp_travel = SUSP_TRAVEL * tf
		var stiff : float = SUSP_STIFF / (1.0 + lr * 1.0)   # full load ~= half stiffness (boat)
		var damp  : float = SUSP_DAMP  / (1.0 + lr * 1.1)
		var err : float = clampf(_ground_y - global_position.y, -_susp_travel - 0.6, _susp_travel + 1.2)
		_susp_vel += (stiff * err - damp * _susp_vel) * delta
		velocity.y = clampf(_susp_vel, -22.0, 14.0)

		# ── tilt targets: squat on gas (nose UP) / dive on brake, lean, follow slope ──
		# tilt travel scales with load the same way (empty = tighter)
		_pitch_tgt = clampf(throttle * PITCH_INPUT_K, -0.08 * tf, 0.08 * tf) \
			+ clampf((_front_y - _rear_y) * TERRAIN_TILT_K, -0.12 * tf, 0.12 * tf)
		_roll_tgt = clampf(steer * clampf(speed / 14.0, 0.0, 1.0) * ROLL_INPUT_K, -0.08 * tf, 0.08 * tf) \
			+ clampf((_left_y - _right_y) * TERRAIN_TILT_K, -0.12 * tf, 0.12 * tf)
		# lean toward the HEAVIER side of the load (present even at a standstill);
		# the more lopsided, the more it leans. side_pull > 0 = heavy right, and a
		# positive body-roll leans LEFT, so the heavy-right lean is a NEGATIVE roll.
		_roll_tgt += clampf(-_h["side_pull"] * LOAD_LEAN_K, -LOAD_LEAN_MAX, LOAD_LEAN_MAX)

		# ── DRIFT SWEET SPOT: the ideal slide angle grows with steer + speed ──
		slip_deg = rad_to_deg(acos(clampf(nf.dot(hvel.normalized()), -1.0, 1.0))) if hvel.length() > 1.0 else 0.0
		var steer_mag : float = absf(steer)
		var speed_ratio : float = clampf(speed / max(top, 1.0), 0.0, 1.0)
		target_slip_deg = clampf((13.0 + steer_mag * 34.0) * (0.6 + 0.45 * speed_ratio), 8.0, 52.0)
		in_sweet_spot = drifting and absf(slip_deg - target_slip_deg) < slip_tol_deg

		# ── STYLE -> BOOST: drift (x more in the sweet spot), near-miss, wrong-side ──
		drifting = speed > 6.0 and absf(lat_speed) > DRIFT_SLIP_MIN
		near_missing = _check_near_miss(speed)
		var fill : float = 0.0
		if drifting:
			var precise : float = SWEETSPOT_BONUS if in_sweet_spot else 1.0
			fill += DRIFT_FILL * clampf(absf(lat_speed) / 8.0, 0.0, 1.0) * precise
		if near_missing:
			fill += NEARMISS_FILL
		if wrong_side_active and speed > 5.0:
			fill += WRONGSIDE_FILL
		boost = clampf(boost - BOOST_DRAIN * delta + fill * delta, 0.0, 1.0)

		if _air_time > 0.15:
			_land_shake = clampf(_air_time, 0.0, 1.0)
			landed.emit(_air_time)
		_air_time = 0.0
	else:
		# airborne: heading LOCKED, just fall; level the body out in the air
		velocity.y -= GRAVITY * delta
		_susp_vel = velocity.y
		_pitch_tgt = 0.0
		_roll_tgt = 0.0
		_air_time += delta

	# ── apply the body tilt spring (pitch/roll on its shocks) ──
	var lr2 : float = _h.get("load_ratio", 0.0)
	var tstiff : float = TILT_STIFF / (1.0 + lr2 * 1.0)
	var tdamp  : float = TILT_DAMP  / (1.0 + lr2 * 1.0)
	_pitch_vel += (tstiff * (_pitch_tgt - _pitch) - tdamp * _pitch_vel) * delta
	_pitch += _pitch_vel * delta
	_roll_vel += (tstiff * (_roll_tgt - _roll) - tdamp * _roll_vel) * delta
	_roll += _roll_vel * delta
	if _body:
		_body.rotation.x = _pitch
		_body.rotation.z = _roll

	var pre_hvel : Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	move_and_slide()

	# wall response — angle-based: a graze deflects and keeps you MOVING (just
	# scrubs speed); only a head-on hit kills momentum, bounces back, and blows boost
	for i in range(get_slide_collision_count()):
		var c = get_slide_collision(i)
		if c and absf(c.get_normal().y) < 0.5:      # a vertical-ish wall, not the floor
			var n : Vector3 = c.get_normal()
			var pspeed : float = pre_hvel.length()
			if pspeed < 1.0:
				break
			var head_on : float = -pre_hvel.normalized().dot(n)   # 0 graze .. 1 square-on
			if head_on > HEADON_THRESHOLD:
				# crash: bounce back off the wall and scrub most of the speed
				var back : Vector3 = n * pspeed * HEADON_BOUNCE
				velocity.x = back.x
				velocity.z = back.z
				boost *= 0.3
			else:
				# graze: move_and_slide already deflected us along the wall — keep it,
				# just take a little speed off so contact still costs something
				velocity.x *= WALL_FRICTION
				velocity.z *= WALL_FRICTION
			break

	# ── ANTI-SINK + travel cap: stay on the ground, and don't bob higher than the
	#    allowed shock travel (which is smaller when empty) ──
	if _ground_ok:
		if global_position.y < _ground_y:
			global_position.y = _ground_y
			_susp_vel = maxf(_susp_vel, 0.0)
			velocity.y = maxf(velocity.y, 0.0)
		elif global_position.y > _ground_y + _susp_travel:
			global_position.y = _ground_y + _susp_travel
			_susp_vel = minf(_susp_vel, 0.0)

	# (on_dirt is set by the environment/map zone; _update_surface() is available
	#  as a collider-group fallback for maps that mark dirt bodies directly)

	# ── steer the front wheels visually (positive input = left) ──
	if _wheel_fl and _wheel_fr:
		var s : float = Input.get_axis("move_right", "move_left")
		_wheel_turn = lerpf(_wheel_turn, s * MAX_WHEEL_TURN, clampf(12.0 * delta, 0.0, 1.0))
		_wheel_fl.rotation.y = _wheel_turn
		_wheel_fr.rotation.y = _wheel_turn

	# ── roll the imported wheels with the car's speed ──
	if not _spin_wheels.is_empty():
		var fwd_speed : float = velocity.dot(forward)
		for sw in _spin_wheels:
			var wn : Node3D = sw["node"]
			if sw["sgn"] == 0.0:   # first frame in the tree: pick the roll direction once
				var ax_w : Vector3 = (wn.global_transform.basis * sw["axis"]).normalized()
				sw["sgn"] = 1.0 if ax_w.dot(Vector3.UP.cross(forward)) >= 0.0 else -1.0
			sw["ang"] = fmod(sw["ang"] + fwd_speed * delta / sw["r"], TAU)
			var b : Basis = sw["base"]
			wn.basis = b * Basis(sw["axis"], sw["ang"] * sw["sgn"])

	# ── engine bay: pulleys + belts turn with the revs (faster car = faster belts) ──
	if not _eng_spins.is_empty() or not _eng_belts.is_empty() or not _eng_valves.is_empty():
		var top_s : float = maxf(_h.get("top_speed", 25.0), 1.0)
		var spd_t : float = clampf(absf(velocity.dot(forward)) / top_s, 0.0, 1.0)
		var gas : float = maxf(Input.get_axis("brake", "gas"), 0.0)
		var eng_tgt : float = ENG_IDLE_TPS + (ENG_MAX_TPS - ENG_IDLE_TPS) * spd_t + ENG_REV_TPS * gas
		_eng_tps = lerpf(_eng_tps, eng_tgt, clampf(ENG_RESPONSE * delta, 0.0, 1.0))
		var crank_w : float = TAU * _eng_tps          # crank rad/s
		for es in _eng_spins:
			es["ang"] = fmod(es["ang"] + crank_w * es["ratio"] * delta, TAU)
			var en : Node3D = es["node"]
			var eb0 : Basis = es["base"]
			en.basis = eb0 * Basis(Vector3.RIGHT, es["ang"])
		for eb in _eng_belts:
			eb["off"] = fmod(eb["off"] + crank_w * eb["r"] * delta, BELT_RIB_SPACING)
			var bm : ShaderMaterial = eb["mat"]
			bm.set_shader_parameter("scroll", eb["off"])
		_valve_open = lerpf(_valve_open, gas, clampf(VALVE_RESPONSE * delta, 0.0, 1.0))
		for ev in _eng_valves:
			var vn : Node3D = ev["node"]
			var vb0 : Basis = ev["base"]
			vn.basis = vb0 * Basis(Vector3.BACK, ev["max"] * _valve_open)

	# brake lights + handbrake tyre smoke (read input directly so they work airborne too)
	var _braking : bool = Input.get_axis("brake", "gas") < -0.05
	var _hb : bool = Input.is_action_pressed("handbrake")
	var _spd : float = Vector3(velocity.x, 0.0, velocity.z).length()
	_update_fx(_braking or _hb, _drift_active and _spd > 3.0)
	_update_camera(delta)


## Raycast the ground under all 4 wheels so the car can ride/climb terrain.
func _sample_wheels() -> void:
	var v = vehicle.spec()
	if v == null:
		_ground_ok = false
		return
	var hw : float = v.width_m / 2.0 - 0.1
	var hl : float = v.wheelbase_m / 2.0
	var clearance : float = v.ride_height_m + CLEAR_EXTRA
	# the ray only looks up to the CLEARANCE above the wheel — a curb taller than
	# that isn't seen as climbable ground, so the raised collider blocks it instead
	var ray_up : float = clearance + 0.04
	var reach : float = clearance + SUSP_TRAVEL + 0.5
	var b := global_transform.basis
	var o := global_position
	var offs := {
		"fl": Vector3(-hw, 0, -hl), "fr": Vector3(hw, 0, -hl),
		"rl": Vector3(-hw, 0,  hl), "rr": Vector3(hw, 0,  hl),
	}
	var space := get_world_3d().direct_space_state
	var hits := {}
	var any := false
	var sum := 0.0
	var n := 0
	for k in offs:
		var wpos : Vector3 = o + b * offs[k]
		var q := PhysicsRayQueryParameters3D.create(
			Vector3(wpos.x, o.y + ray_up, wpos.z),
			Vector3(wpos.x, o.y - reach, wpos.z))
		q.exclude = [get_rid()]
		q.collision_mask = 1
		var r := space.intersect_ray(q)
		if r.is_empty():
			hits[k] = null
		else:
			hits[k] = r.position.y
			any = true
			sum += r.position.y
			n += 1
	_ground_ok = any
	if not any:
		return
	var avg : float = sum / float(n)
	var fl : float = hits["fl"] if hits["fl"] != null else avg
	var fr : float = hits["fr"] if hits["fr"] != null else avg
	var rl : float = hits["rl"] if hits["rl"] != null else avg
	var rr : float = hits["rr"] if hits["rr"] != null else avg
	_front_y = (fl + fr) * 0.5
	_rear_y  = (rl + rr) * 0.5
	_left_y  = (fl + rl) * 0.5
	_right_y = (fr + rr) * 0.5
	_ground_y = max(max(fl, fr), max(rl, rr))   # sit above the highest wheel — nothing clips


## Detect what we're driving on: a floor body in group "dirt" = looser feel.
func _update_surface() -> void:
	on_dirt = false
	for i in range(get_slide_collision_count()):
		var c = get_slide_collision(i)
		if c and c.get_normal().y > 0.6:            # a floor contact
			var col = c.get_collider()
			if col and col.is_in_group("dirt"):
				on_dirt = true
			return


## True when a wall is skimming close by at speed WITHOUT a collision this frame.
func _check_near_miss(speed: float) -> bool:
	if _near_area == null or speed < 8.0:
		return false
	for i in range(get_slide_collision_count()):
		var c = get_slide_collision(i)
		if c and absf(c.get_normal().y) < 0.5:
			return false                      # actually scraped = a hit, not a miss
	for b in _near_area.get_overlapping_bodies():
		if b.is_in_group("wall"):
			return true
	return false


## Called by a ramp (Area3D in group "ramp") — boosted launch.
func launch(power: float = 1.0) -> void:
	var speed : float = Vector3(velocity.x, 0, velocity.z).length()
	if speed < 4.0:
		return
	var top : float = _h["top_speed"]
	velocity.y = clampf(speed / max(top, 0.1), 0.3, 1.2) * 12.0 * power
	_susp_vel = velocity.y
	_jump_lock = 0.35            # escape the suspension so the jump actually launches
	jumped.emit()


# ═════════════════════════════════════════════════════════════════════════════
#  DYNAMIC CHASE CAM
# ═════════════════════════════════════════════════════════════════════════════

func _update_camera(delta: float) -> void:
	if _camera == null:
		return
	var forward : Vector3 = -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var speed : float = Vector3(velocity.x, 0, velocity.z).length()
	var top   : float = maxf(_h.get("top_speed", 25.0), 0.1)
	var speed_t : float = clampf(speed / top, 0.0, 1.0)
	# rushing-air streaks fade in over the top ~40% of speed, full at top speed
	if _speed_fx:
		_speed_fx.set_intensity(clampf((speed_t - 0.6) / 0.4, 0.0, 1.0))
	var airborne : bool = not is_on_floor()

	# ── DRIFT CAM: follow the TRAVEL direction (not the heading), so a slide
	#    shows the car's SIDE and wheels. Normally travel ≈ heading (view is
	#    straight behind); mid-drift the yawed body reads at an angle. ──
	var travel : Vector3 = Vector3(velocity.x, 0, velocity.z)
	var follow : Vector3 = forward
	if not airborne and travel.length() > 4.0 and travel.normalized().dot(forward) > 0.2:
		follow = forward.slerp(travel.normalized(), DRIFT_CAM_BIAS)   # only lean partway
	if _cam_dir.length() < 0.1:
		_cam_dir = forward
	_cam_dir = _cam_dir.slerp(follow, clampf(5.0 * delta, 0.0, 1.0)).normalized()

	# ── RIGHT-STICK FREE-LOOK: orbit the camera to look sides / behind ──
	var lx : float = Input.get_axis("look_left", "look_right")
	var ly : float = Input.get_axis("look_up", "look_down")
	var target_orbit : float = 0.0
	if Vector2(lx, ly).length() > 0.25:
		target_orbit = atan2(lx, -ly)     # stick down = look back, left/right = side views
	_look_orbit = lerp_angle(_look_orbit, target_orbit, clampf(9.0 * delta, 0.0, 1.0))
	var look_dir : Vector3 = _cam_dir.rotated(Vector3.UP, _look_orbit)

	# CLOSE IN with speed — the camera pulls to HALF its resting distance at top
	# speed (FOV sells the rush too); a bit further only when airborne to show the jump
	var rush : float = clampf(speed_t + boost * 0.6, 0.0, 1.3)
	var dist   : float = CAM_DIST * (1.0 - 0.5 * speed_t) + (3.0 if airborne else 0.0)
	var height : float = CAM_HEIGHT - (1.6 if airborne else 0.0)

	var desired : Vector3 = global_position - look_dir * dist + Vector3.UP * height
	# high-speed / boosting / landing shake
	if rush > 0.7 or _land_shake > 0.01:
		var mag : float = maxf((rush - 0.7) * 0.6, _land_shake * 0.4)
		desired += Vector3(randf_range(-mag, mag), randf_range(-mag, mag), randf_range(-mag, mag))
		_land_shake = move_toward(_land_shake, 0.0, delta * 3.0)
	# dirt rumble (pronounced — you feel the loose ground)
	if on_dirt and speed > 3.0:
		var d : float = 0.13 + speed_t * 0.17
		desired += Vector3(randf_range(-d, d), randf_range(-d, d), randf_range(-d, d))

	_camera.global_position = _camera.global_position.lerp(desired, clampf(CAM_LERP * delta, 0.0, 1.0))
	var look : Vector3 = global_position + look_dir * CAM_LOOKAHEAD + Vector3.UP * 1.2
	_camera.look_at(look, Vector3.UP)

	# FOV widens with speed + boost — the biggest cheap "feels fast" cue
	var want_fov : float = CAM_FOV_BASE + rush * (CAM_FOV_MAX - CAM_FOV_BASE)
	_camera.fov = lerpf(_camera.fov, want_fov, clampf(5.0 * delta, 0.0, 1.0))


# ═════════════════════════════════════════════════════════════════════════════
#  VISUAL (placeholder)
# ═════════════════════════════════════════════════════════════════════════════

func _build_visual() -> void:
	var v = vehicle.spec()
	var w  : float = v.width_m
	var l  : float = v.length_m
	var ht : float = v.height_m
	var rh : float = v.ride_height_m
	var wb : float = v.wheelbase_m
	var load_ratio : float = _h.get("load_ratio", 0.0)
	var squat : float = clampf(load_ratio, 0.0, 1.0) * 0.12   # sags under load

	# collision: box that starts ABOVE the clearance line, so curbs/bumps under the
	# clearance pass beneath it (the wheel rays climb them) and only real walls block.
	var clearance : float = rh + CLEAR_EXTRA
	var col_h : float = maxf(ht - clearance, 0.4)
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(w, col_h, l)
	col.shape = box
	col.position = Vector3(0, clearance + col_h / 2.0, 0)
	add_child(col)

	# near-miss sensor (WALL layer only, bit 3), sized to the car + margin
	_near_area = Area3D.new()
	_near_area.collision_layer = 0
	_near_area.collision_mask = 4
	var nacol = CollisionShape3D.new()
	var nbox = BoxShape3D.new()
	nbox.size = Vector3(w + 5.0, ht + 1.0, l + 5.0)
	nacol.shape = nbox
	nacol.position = Vector3(0, ht / 2.0, 0)
	_near_area.add_child(nacol)
	add_child(_near_area)

	# body group — lifted by ride height, drops by squat under load. Everything on it
	# (boxes OR the imported model) rides the suspension: springs up/down, pitches on
	# gas/brake, and leans/rolls with a lopsided load.
	_body = Node3D.new()
	_body.name = "Body"
	_body.position.y = rh - squat
	add_child(_body)

	var body_h : float = ht - rh

	var glb = _load_glb(v)
	if glb != null:
		_mount_glb(v, glb, w, l, ht, rh, wb, body_h)
	else:
		_build_procedural_body(v, w, l, ht, rh, wb, body_h)

	_build_load_marker(v, w, l, body_h)
	if _brake_mats.is_empty():        # model had no red lens — add fallback boxes
		_build_brake_lights(v, w, l, body_h)
	_build_wheel_smoke(v, w, wb, rh)

	# chase camera
	_camera = Camera3D.new()
	_camera.fov = CAM_FOV_BASE
	_camera.position = Vector3(0, CAM_HEIGHT, CAM_DIST)
	add_child(_camera)
	_camera.make_current()

	# speed-streak overlay DISABLED for now — _speed_fx stays null so _update_camera
	# skips it. To re-enable: recreate the CanvasLayer + SpeedLines here.


# ── procedural placeholder body (used when a car has no imported model) ──────
func _build_procedural_body(v, w: float, l: float, ht: float, rh: float, wb: float, body_h: float) -> void:
	_build_procedural_wheels(w, rh, wb)
	var chassis = MeshInstance3D.new()
	var cm = BoxMesh.new()
	cm.size = Vector3(w, body_h * 0.6, l * 0.9)
	chassis.mesh = cm
	chassis.position = Vector3(0, body_h * 0.3, 0)
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.80, 0.30, 0.22)
	chassis.material_override = mat
	_body.add_child(chassis)
	var cab = MeshInstance3D.new()
	var cabm = BoxMesh.new()
	cabm.size = Vector3(w * 0.9, body_h * 0.55, l * 0.34)
	cab.mesh = cabm
	cab.position = Vector3(0, body_h * 0.75, -l * 0.16)
	var cmat = StandardMaterial3D.new()
	cmat.albedo_color = Color(0.30, 0.55, 0.78)
	cab.material_override = cmat
	_body.add_child(cab)

## Four visible steering-capable wheels at the axle lines (children of the van, so
## they stay planted while the body leans). Front two go into _wheel_fl/_wheel_fr.
func _build_procedural_wheels(w: float, rh: float, wb: float) -> void:
	var wheel_r : float = clampf(rh + 0.18, 0.28, 0.45)
	for zc in [-wb / 2.0, wb / 2.0]:
		for xc in [-(w / 2.0 - 0.12), (w / 2.0 - 0.12)]:
			var pivot = Node3D.new()
			pivot.position = Vector3(xc, wheel_r, zc)
			add_child(pivot)
			var wheel = MeshInstance3D.new()
			var wm = BoxMesh.new()
			wm.size = Vector3(0.26, wheel_r * 2.0, wheel_r * 2.2)
			wheel.mesh = wm
			var wmat = StandardMaterial3D.new()
			wmat.albedo_color = Color(0.08, 0.08, 0.09)
			wheel.material_override = wmat
			pivot.add_child(wheel)
			if zc < 0.0:
				if xc < 0.0: _wheel_fl = pivot
				else:        _wheel_fr = pivot


# ── imported model (GLB from Claude Design) ──────────────────────────────────

func _load_glb(v):
	var p : String = v.mesh_path
	if p == "" or not ResourceLoader.exists(p):
		return null
	var res = load(p)
	if res is PackedScene:                      # GLB/glTF → a scene
		return res.instantiate()
	if res is Mesh:                             # OBJ → an ArrayMesh (materials from its MTL)
		var mi := MeshInstance3D.new()
		mi.mesh = res
		return mi
	return null

## Mount the imported model on the suspension body: auto-scale to length, face it
## forward, sit it on the ground, and turn its front wheels when steering.
func _mount_glb(v, inst: Node3D, w: float, l: float, ht: float, rh: float, wb: float, body_h: float) -> void:
	inst.rotation.y = deg_to_rad(v.mesh_yaw_deg)
	# auto-scale so the model's longest horizontal axis == the car's real length
	var raw := _scene_aabb(inst, inst.transform)
	var span : float = maxf(raw.size.x, raw.size.z)
	var sc : float = (l / span) if span > 0.01 else 1.0
	inst.scale = Vector3(sc, sc, sc)
	_body.add_child(inst)
	# drop it so the wheels/underside sit on the ground (world y=0 = _body-local -rh)
	var ab := _scene_aabb(inst, inst.transform)
	inst.position.y += (-rh) - ab.position.y
	_mesh_aabb = _scene_aabb(inst, inst.transform)   # bounds in _body space (rear = +Z)
	_apply_glb_look(inst, v)
	_eng_spins = []
	_eng_belts = []
	_eng_valves = []
	_collect_engine_parts(inst)
	if not _eng_spins.is_empty() or not _eng_belts.is_empty() or not _eng_valves.is_empty():
		print("[DeliveryVan3D] engine bay: ", _eng_spins.size(), " spinning parts, ", _eng_belts.size(), " belts, ",
			_eng_valves.size(), " throttle valves")

	# find wheel nodes in the model; steer the two front ones (Option B)
	var wheels : Array = []
	_collect_wheels(inst, wheels)
	print("[DeliveryVan3D] GLB '", v.display_name, "' mounted scale=", "%.3f" % sc,
		" size=", ab.size, " wheels_found=", wheels.size())
	if wheels.size() >= 2:
		wheels.sort_custom(func(a, b): return a.global_position.z < b.global_position.z)
		# most-forward two are the fronts (front = -Z); wrap each in a Y pivot to steer
		var fronts : Array = [wheels[0], wheels[1]]
		fronts.sort_custom(func(a, b): return a.global_position.x < b.global_position.x)
		_wheel_fl = _make_steer_pivot(fronts[0])
		_wheel_fr = _make_steer_pivot(fronts[1])
		# every wheel also rolls (fronts spin inside their steer pivots)
		_spin_wheels = []
		for wn in wheels:
			_register_spin_wheel(wn, sc)
		# brake calipers (nodes named Caliper_*) never roll, but a front one must steer with its wheel
		var calipers : Array = []
		_collect_prefixed(inst, "Caliper_", calipers)
		for cal in calipers:
			for pv in [_wheel_fl, _wheel_fr]:
				if pv != null and pv.get_parent() == cal.get_parent() and (pv as Node3D).position.distance_to((cal as Node3D).position) < 0.8:
					var t : Transform3D = (pv as Node3D).transform.affine_inverse() * (cal as Node3D).transform
					cal.get_parent().remove_child(cal)
					pv.add_child(cal)
					(cal as Node3D).transform = t
					break
	# else: the model is one merged mesh (wheels baked in). Leave _wheel_fl/_wheel_fr
	# null so steering just skips them — no extra box wheels doubled on top.

## Work out a wheel's axle (its thinnest local axis) and rolling radius from its
## own bounds, so any imported wheel can spin without per-model setup.
func _register_spin_wheel(wn: Node3D, sc: float) -> void:
	var s : Vector3 = _scene_aabb(wn, Transform3D.IDENTITY).size
	if s == Vector3.ZERO:
		return
	var ai : int = 0
	if s.y < s[ai]: ai = 1
	if s.z < s[ai]: ai = 2
	var axes : Array = [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var r : float = maxf(maxf(s.x, s.y), s.z) * 0.5 * sc
	_spin_wheels.append({"node": wn, "axis": axes[ai], "r": maxf(r, 0.05), "sgn": 0.0,
		"base": wn.basis, "ang": 0.0})

## Find the model's animated engine parts (see ENG_* above). Runs after _apply_glb_look so the
## belt's scrolling-rib material replaces the toon one.
func _collect_engine_parts(node: Node) -> void:
	var n : String = String(node.name)
	if node is Node3D and n.begins_with("EngSpin_"):
		var ratio : float = _name_number(n, "_r") / 100.0
		_eng_spins.append({"node": node, "base": (node as Node3D).basis, "ratio": ratio if ratio > 0.0 else 1.0, "ang": 0.0})
	elif node is Node3D and n.begins_with("EngValve_"):
		var deg : float = _name_number(n, "_a")
		_eng_valves.append({"node": node, "base": (node as Node3D).basis, "max": deg_to_rad(deg if deg > 0.0 else 80.0)})
	elif node is MeshInstance3D and n.begins_with("EngBelt_"):
		var mi := node as MeshInstance3D
		var r : float = maxf(_name_number(n, "_s") / 1000.0, 0.01)
		for s in mi.mesh.get_surface_count():
			var src = mi.mesh.surface_get_material(s)
			if src != null and String(src.resource_name).contains("belt"):
				var bm := ShaderMaterial.new()
				bm.shader = _belt_shader()
				bm.set_shader_parameter("spacing", BELT_RIB_SPACING)
				mi.set_surface_override_material(s, bm)
				_eng_belts.append({"mat": bm, "r": r, "off": 0.0})
	for c in node.get_children():
		_collect_engine_parts(c)

func _collect_prefixed(node: Node, prefix: String, out: Array) -> void:
	if node is Node3D and String(node.name).begins_with(prefix):
		out.append(node)
	for c in node.get_children():
		_collect_prefixed(c, prefix, out)

## The digits right after the LAST `key` in a node name ("EngSpin_Alt_r271", "_r" → 271).
static func _name_number(n: String, key: String) -> float:
	var i : int = n.rfind(key)
	if i < 0:
		return 0.0
	var digits : String = ""
	for ch in n.substr(i + key.length()):
		if ch >= "0" and ch <= "9":
			digits += ch
		else:
			break
	return float(digits) if digits != "" else 0.0

## Toon belt with light ribs every BELT_RIB_SPACING m along u; `scroll` slides them round the loop.
func _belt_shader() -> Shader:
	if _belt_shader_res == null:
		_belt_shader_res = Shader.new()
		_belt_shader_res.code = """
shader_type spatial;
render_mode diffuse_toon, specular_disabled;
uniform vec3 base_col : source_color = vec3(0.035, 0.035, 0.04);
uniform vec3 rib_col : source_color = vec3(0.34, 0.34, 0.37);
uniform float spacing = 0.045;
uniform float rib = 0.3;
uniform float scroll = 0.0;
void fragment() {
	float f = fract((UV.x - scroll) / spacing);
	ALBEDO = f < rib ? rib_col : base_col;
	ROUGHNESS = 0.8;
}
"""
	return _belt_shader_res

## Re-parent a wheel node under a Y-pivot at its own centre so rotating the pivot
## steers the wheel about its axis.
func _make_steer_pivot(wheel: Node3D) -> Node3D:
	var parent := wheel.get_parent()
	var wpos : Vector3 = wheel.position
	var pivot := Node3D.new()
	pivot.position = wpos
	parent.add_child(pivot)
	parent.remove_child(wheel)
	wheel.position = Vector3.ZERO
	pivot.add_child(wheel)
	return pivot

## Fix up the imported model's look: HIDE any pallet baked into it (the game adds
## its own branded pallet), brighten MTL colours from linear to sRGB so they don't
## render muddy, and tint a bare (material-less) mesh with the vehicle body colour.
func _apply_glb_look(node: Node, v) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var hidden := 0
			var tinted := 0
			for s in mi.mesh.get_surface_count():
				var m = mi.get_active_material(s)
				var nm : String = m.resource_name if m != null else ""
				# hide the baked pallet (game supplies its own) and the toon-outline shell
				# (exported as solid geometry, it wraps the car in grey and hides the paint)
				if nm.begins_with("wood_pallet") or nm.begins_with("toon_outline"):
					mi.set_surface_override_material(s, _hidden_material())
					hidden += 1
				elif _is_brake_lens(nm):
					# the model already has red tail-light geometry — glow IT on braking
					var lm := StandardMaterial3D.new()
					var lc : Color = (m as BaseMaterial3D).albedo_color.linear_to_srgb() if m is BaseMaterial3D else Color(0.5, 0.02, 0.02)
					lm.albedo_color = lc
					lm.emission_enabled = true
					lm.emission = Color(1.0, 0.05, 0.05)
					lm.emission_energy_multiplier = 0.15
					mi.set_surface_override_material(s, lm)
					_brake_mats.append(lm)
					tinted += 1
				elif v.toon_shading and m is BaseMaterial3D:
					mi.set_surface_override_material(s, _toon_material(m as BaseMaterial3D, nm, v.paint_finish))
					tinted += 1
				elif m is BaseMaterial3D:
					var sm : StandardMaterial3D = m.duplicate()
					sm.albedo_color = (m as BaseMaterial3D).albedo_color.linear_to_srgb()
					mi.set_surface_override_material(s, sm)
					tinted += 1
				else:
					var sm2 := StandardMaterial3D.new()   # bare mesh → paint it
					sm2.albedo_color = v.body_color
					sm2.vertex_color_use_as_albedo = true
					mi.set_surface_override_material(s, sm2)
					tinted += 1
			print("[DeliveryVan3D] look: ", mi.mesh.get_surface_count(), " surfaces, hid ", hidden, ", coloured ", tinted)
	for c in node.get_children():
		_apply_glb_look(c, v)

## Toon look for Blender-toon models (e.g. the Scoobaru STu): cel-banded paint,
## flat ink for the outline hulls/panel lines, flat bright lamps + window shine,
## and real mirror chrome. glTF colours are already sRGB here (no extra conversion).
func _toon_material(m: BaseMaterial3D, nm: String, finish: String = "") -> StandardMaterial3D:
	var t : StandardMaterial3D = m.duplicate()
	var n : String = nm.to_lower()
	var gloss : bool = finish == "gloss"
	var satin : bool = finish == "satin" or gloss       # gloss = satin's glass/shine handling + a shiny metallic paint
	if n.contains("outline") or n.contains("_ink"):
		t.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		t.albedo_color = Color(0.02, 0.02, 0.04)          # keeps the hull's back-face culling
		if n.contains("outline_white"):                    # white toon outlines (e.g. Velvet Bubble's black roof)
			t.albedo_color = Color(0.95, 0.95, 0.93)
			t.emission_enabled = false
	elif n.contains("lens_cover"):
		# see-through tinted lamp cover (real tail-light plastic): the bulb cells glow through it on braking
		t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		t.albedo_color = Color(t.albedo_color.r, t.albedo_color.g, t.albedo_color.b, clampf(t.albedo_color.a, 0.2, 0.6))
		t.roughness = 0.05
		t.metallic_specular = 0.8
		t.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif gloss and n.contains("paint"):
		# SHINY metallic car paint (e.g. the F&F-style silver): smooth shading, metallic flake base, full glossy clear coat
		t.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
		t.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		t.metallic = 0.55
		t.roughness = 0.25
		t.clearcoat_enabled = true
		t.clearcoat = 1.0
		t.clearcoat_roughness = 0.05
	elif satin and n.contains("paint"):
		# real satin paint: smooth (non-banded) shading, fairly rough base, soft low clear coat
		t.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
		t.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		t.metallic = 0.0
		t.roughness = 0.55
		t.clearcoat_enabled = true
		t.clearcoat = 0.35
		t.clearcoat_roughness = 0.45
	elif satin and n.contains("glass_shine"):
		t.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # streaks sit behind the pane (moved in the export)
		t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		t.albedo_color = Color(t.albedo_color.r, t.albedo_color.g, t.albedo_color.b, 0.55)
	elif satin and n.contains("glass"):
		# see-through, lightly tinted, glossy glass (the cab interior shows through)
		t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		t.albedo_color = Color(0.12, 0.15, 0.17, 0.32)
		t.metallic = 0.0
		t.roughness = 0.05
	elif n.contains("glass_shine") or n.contains("headlight") or n.contains("foglight"):
		t.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	elif n.contains("ti_chrome"):
		# heat-coloured titanium: the temper gradient lives in the vertex colours (COLOR_0) — tinted polished metal
		t.vertex_color_use_as_albedo = true
		t.albedo_color = Color(1, 1, 1)
		t.metallic = 0.9
		t.roughness = 0.2
	elif n.contains("chrome"):
		t.metallic = 1.0
		t.roughness = 0.08
	else:
		t.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		t.specular_mode = BaseMaterial3D.SPECULAR_TOON
		t.roughness = maxf(t.roughness, 0.6)
		t.metallic = 0.0
	return t

func _hidden_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0, 0, 0, 0)
	return m

func _collect_wheels(node: Node, out: Array) -> void:
	var n : String = node.name.to_lower()
	if node is Node3D and (n.contains("wheel") or n.contains("tire") or n.contains("tyre") or n.contains("rim")):
		out.append(node)
		return                     # don't descend into a wheel's own parts
	for c in node.get_children():
		_collect_wheels(c, out)

## Combined AABB of every VisualInstance3D under `node`, in the space of `xform`.
func _scene_aabb(node: Node, xform: Transform3D) -> AABB:
	var acc : AABB = AABB()
	var has := false
	if node is VisualInstance3D:
		acc = xform * (node as VisualInstance3D).get_aabb()
		has = true
	for c in node.get_children():
		if not (c is Node3D):
			continue
		var cab := _scene_aabb(c, xform * (c as Node3D).transform)
		if cab.size == Vector3.ZERO:
			continue
		if has:
			acc = acc.merge(cab)
		else:
			acc = cab
			has = true
	return acc


## The GREEN load envelope: where the pallet rides + the MAX height it can reach.
## Front for a front-trunk truck, on the bed for a ute, on a trailer behind for
## the trailer cars.
func _build_load_marker(v, w: float, l: float, body_h: float) -> void:
	# Pallet loads LONG-WAYS: 48" runs into the truck (depth Z), 40" across (width X).
	var env_w : float = minf(w * 0.86, 40.0 * 0.0254)   # 40" pallet width across
	var env_d : float = 48.0 * 0.0254                    # 48" pallet length into the truck
	var env_h : float = 1.23                    # ten 12-oz cans tall (the max)
	var z_pos : float = v.mount_offset * (l * 0.30)   # -front .. +back (trailer well back)
	if v.pallet_view_z != 0.0:
		z_pos = v.pallet_view_z   # per-truck visual placement into the real bed
	# bed_y is the pallet FLOOR, in _body-local metres. Default is a guess from the
	# body height; an imported model can pin it exactly via bed_height_m (world Y),
	# converted to _body space (the body sits at ~ride_height above the ground).
	var bed_y : float = body_h * 0.55
	if v.bed_height_m > 0.0:
		bed_y = v.bed_height_m - v.ride_height_m

	# trailer cars get a low trailer bed + a tongue back to the car
	if v.pallet_mount == "trailer":
		var trailer = MeshInstance3D.new()
		var tm = BoxMesh.new()
		tm.size = Vector3(env_w + 0.3, 0.16, env_d + 0.4)
		trailer.mesh = tm
		trailer.position = Vector3(0, -v.ride_height_m + 0.16, z_pos)
		var tmat = StandardMaterial3D.new()
		tmat.albedo_color = Color(0.20, 0.20, 0.22)
		trailer.material_override = tmat
		_body.add_child(trailer)
		var tongue = MeshInstance3D.new()
		var gm = BoxMesh.new()
		gm.size = Vector3(0.12, 0.10, absf(z_pos - l * 0.45))
		tongue.mesh = gm
		tongue.position = Vector3(0, -v.ride_height_m + 0.14, (z_pos + l * 0.45) / 2.0)
		tongue.material_override = _body.get_child(0).material_override
		_body.add_child(tongue)
		bed_y = -v.ride_height_m + 0.24

	var green = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(env_w, env_h, env_d)
	green.mesh = box
	green.position = Vector3(0, bed_y + env_h / 2.0, z_pos)
	var gmat = StandardMaterial3D.new()
	gmat.albedo_color = Color(0.20, 0.90, 0.30, 0.30)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	green.material_override = gmat
	_body.add_child(green)
	_load_markers = [green]

	_bed_y = bed_y            # remember where cargo sits, for render_cargo()
	_cargo_z = z_pos
	_layout_pallets()         # a 2-pallet car already carrying both → move to the 2-slot spots


## Where pallet `slot` rides (body-local Z). One pallet uses the single spot (_cargo_z); a multi-pallet car
## that's actually CARRYING several moves them to its per-slot spots (VehicleType.pallet_view_zs).
func _slot_z(slot: int) -> float:
	var v = vehicle.spec() if vehicle != null else null
	var n : int = vehicle.pallets.size() if vehicle != null else 1
	if v != null and n >= 2 and slot < v.pallet_view_zs.size():
		return float(v.pallet_view_zs[slot])
	return _cargo_z

## Put one green load envelope on each pallet spot in use (1 normally, 2 when two pallets are loaded).
func _layout_pallets() -> void:
	if _load_markers.is_empty():
		return
	var v = vehicle.spec() if vehicle != null else null
	var n : int = 1
	if v != null and vehicle.pallets.size() >= 2 and v.pallet_view_zs.size() >= 2:
		n = mini(vehicle.pallets.size(), v.pallet_view_zs.size())
	while _load_markers.size() < n:
		var extra : MeshInstance3D = (_load_markers[0] as MeshInstance3D).duplicate()
		_body.add_child(extra)
		_load_markers.append(extra)
	for i in _load_markers.size():
		var mk : Node3D = _load_markers[i]
		mk.visible = i < n
		mk.position.z = _slot_z(i)


# ── Cargo visual: draw a packed PalletStack of beer brands on the bed ─────────
const _IN2M   : float = 0.0254
const _BRANDS := preload("res://scripts/data/beer_brand_database.gd")
const _CDB    := preload("res://scripts/data/delivery_cargo_database.gd")

## Render the branded cargo from a PalletStack onto the van bed (rides with it).
## Weight/balance still flow through DeliveryVehicle.add_pallet(stack). `brands` is
## an optional {id: {color, logo_symbol, logo_color}} map for recipe-based brands
## that aren't in the built-in test database. `slot` = which pallet (0 = first); on a
## 2-pallet car carrying two, each goes to its own spot (see _slot_z).
func render_cargo(stack, brands: Dictionary = {}, slot: int = 0) -> void:
	if _body == null or stack == null:
		return
	_layout_pallets()
	var cz : float = _slot_z(slot)
	var holder := Node3D.new()
	_body.add_child(holder)
	for it in stack.items:
		var s = _CDB.find(it.cargo_var)
		if s == null:
			continue
		var bcol : Color = s.color
		var blogo : String = ""
		var blogo_col : Color = Color.WHITE
		var blogo_tex : Texture2D = null
		if brands.has(it.brand_id):
			bcol = brands[it.brand_id]["color"]
			blogo = brands[it.brand_id]["logo_symbol"]
			blogo_col = brands[it.brand_id]["logo_color"]
			blogo_tex = brands[it.brand_id].get("logo_texture")
		else:
			var brand = _BRANDS.find(it.brand_id)
			if brand != null:
				bcol = brand.color
				blogo = brand.logo_symbol
				blogo_col = brand.logo_color
		var base_col : Color = bcol
		# LONG-WAYS: deck X (48") runs front↔back along Z (px=0 is FRONT = forward/-Z);
		# deck Y (40") runs left↔right along X. deck Y=0 = pallet RIGHT = truck right (+X),
		# deck Y=DECK_D = pallet LEFT = truck left (-X).
		var lx : float = (_CDB.DECK_D_IN * 0.5 - it.pos.y) * _IN2M
		var lz : float = cz + (it.pos.x - _CDB.DECK_W_IN * 0.5) * _IN2M
		var ly : float = _bed_y + (it.z + stack.item_height(it) * 0.5) * _IN2M
		var mi := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = base_col
		mi.material_override = mat
		if s.shape == "circle" and it.orient == "up":
			var cy := CylinderMesh.new()
			cy.top_radius = s.radius_in() * _IN2M
			cy.bottom_radius = cy.top_radius
			cy.height = s.height_in * _IN2M
			mi.mesh = cy
		elif s.shape == "circle":
			var cy2 := CylinderMesh.new()
			cy2.top_radius = s.radius_in() * _IN2M
			cy2.bottom_radius = cy2.top_radius
			cy2.height = s.height_in * _IN2M
			mi.mesh = cy2
			# deck X→world Z, so a keg lying along deck X lies along Z (rotate about X)
			mi.rotation = Vector3(deg_to_rad(90), 0, 0)
			if it.side_rot90:
				mi.rotation = Vector3(0, 0, deg_to_rad(90))
		else:
			var bx := BoxMesh.new()
			var e = stack.fp_ext(it)
			# deck Y → world X, deck X → world Z
			bx.size = Vector3(e.y * 2.0 * _IN2M, s.height_in * _IN2M, e.x * 2.0 * _IN2M)
			mi.mesh = bx
		mi.position = Vector3(lx, ly, lz)
		holder.add_child(mi)
		if s.shape != "circle":
			var logo_y : float = ly + s.height_in * 0.5 * _IN2M + 0.02
			if blogo_tex != null:            # real player-made logo, as a billboard quad
				var lq := MeshInstance3D.new()
				var qm := QuadMesh.new()
				qm.size = Vector2(0.12, 0.12)
				lq.mesh = qm
				var lmat := StandardMaterial3D.new()
				lmat.albedo_texture = blogo_tex
				lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				lmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
				lq.material_override = lmat
				lq.position = Vector3(lx, logo_y, lz)
				holder.add_child(lq)
			elif blogo != "":
				var lg := Label3D.new()      # fallback: symbol billboard
				lg.text = blogo
				lg.modulate = blogo_col
				lg.font_size = 64
				lg.pixel_size = 0.0016
				lg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				lg.position = Vector3(lx, logo_y, lz)
				holder.add_child(lg)


# ── Brake lights + handbrake tyre smoke ──────────────────────────────────────
func _build_brake_lights(v, w: float, l: float, body_h: float) -> void:
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.35, 0.02, 0.02)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.05, 0.05)
	bmat.emission_energy_multiplier = 0.15   # dim tail-light when off
	_brake_mats.append(bmat)
	# sit the panels on the model's REAL rear face (from its bounds) and poke them
	# out, so they are visible instead of buried inside a differently-centred mesh.
	var z : float
	var y : float
	var half_x : float
	var lh : float = body_h * 0.16
	if _mesh_aabb.size.z > 0.1:
		z = _mesh_aabb.position.z + _mesh_aabb.size.z      # rear face (+Z back)
		y = _mesh_aabb.position.y + _mesh_aabb.size.y * 0.36
		half_x = minf(_mesh_aabb.size.x, w) * 0.32
		lh = _mesh_aabb.size.y * 0.14
	else:
		z = l * 0.46
		y = body_h * 0.42
		half_x = w * 0.34
	for xc in [-half_x, half_x]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w * 0.16, lh, 0.14)
		mi.mesh = bm
		mi.material_override = bmat
		mi.position = Vector3(xc, y, z + 0.02)             # nudge out past the surface
		_body.add_child(mi)

func _build_wheel_smoke(v, w: float, wb: float, rh: float) -> void:
	_smoke = []
	var z : float = wb / 2.0                         # rear axle line (+Z)
	for xc in [-(w / 2.0 - 0.1), (w / 2.0 - 0.1)]:
		var p := CPUParticles3D.new()
		p.emitting = false
		p.amount = 20
		p.lifetime = 0.7
		p.local_coords = false            # puffs stay in the world and trail behind
		p.direction = Vector3(0, 1, 0)
		p.spread = 45.0
		p.initial_velocity_min = 0.6
		p.initial_velocity_max = 1.8
		p.gravity = Vector3(0, 0.4, 0)
		p.scale_amount_min = 0.5
		p.scale_amount_max = 1.3
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		p.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.85, 0.85, 0.88, 0.55)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		p.material_override = mat
		p.position = Vector3(xc, rh * 0.5 + 0.1, z)
		add_child(p)                      # on the chassis (stays down, does not lean)
		_smoke.append(p)

## Toggle the brake-light glow and the handbrake tyre smoke each frame.
func _update_fx(lights_on: bool, smoke_on: bool) -> void:
	for bm in _brake_mats:
		bm.emission_energy_multiplier = 6.0 if lights_on else 0.15
	for p in _smoke:
		if p.emitting != smoke_on:
			p.emitting = smoke_on

## True if a material name looks like a red brake/tail lens on the imported model.
func _is_brake_lens(nm: String) -> bool:
	var n := nm.to_lower()
	if n.contains("clear") or n.contains("reverse"):
		return false
	return n.contains("lens_red") or n.contains("brake") or n.contains("tail")
