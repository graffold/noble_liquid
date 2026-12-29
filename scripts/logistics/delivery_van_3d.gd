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

const CarLights := preload("res://scripts/logistics/car_lights.gd")
const CarWindows := preload("res://scripts/logistics/car_windows.gd")

# ── Scale: body_size px -> 3D metres (handling numbers are already real m/s) ──
const MESH_SCALE  : float = 0.022    # body_size px -> m (90px -> ~2 m wide)

# ── Feel constants ───────────────────────────────────────────────────────────
const REVERSE_FACTOR  : float = 0.40    # reverse tops ~40% of forward (Camino ~26 mph)
const REVERSE_ACCEL   : float = 0.60    # reverse pulls away with 60% of first-gear push (was 40%, felt sluggish)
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
const DRIFT_SCRUB     : float = 0.15    # (unused since 2026-10-27 — see SLIDE_DECEL)
const SLIDE_DECEL     : float = 6.0     # m/s^2 speed lost sliding fully SIDEWAYS (x sin of the slide angle): a slide runs out of momentum
const SLIDE_GAS_FIGHT : float = 0.35    # full gas cancels this share of the slide scrub (sustain a drift, but it still bleeds)
const MAX_SLIP        : float = 1.15    # ~66 deg — cap the slide angle so you drift, not spin
# ── Drift pocket: once the car is sideways past MIN, grip eases toward _GRIP so ─
# the slide SUSTAINS instead of snapping straight. Deeper slide = less correction.
const DRIFT_POCKET_MIN  : float = 0.16   # rad (~9 deg) slip where the pocket starts
const DRIFT_POCKET_MAX  : float = 0.61   # rad (~35 deg) slip where grip is fully eased
const DRIFT_POCKET_GRIP : float = 0.22   # grip multiplier at full slide (lower = drift holds longer)
const DRIFT_LIFT_POCKET : float = 0.30   # share of the pocket left when you LIFT off (0 = lifting snaps grip straight back)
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
# (2026-10-31, user: letting go snapped back too fast) letting go of the drift button no longer ends the drift — the
# slide CARRIES: grip comes back over DRIFT_CARRY_TIME and you drive out by countersteering / straightening up
const DRIFT_CARRY_TIME  : float = 1.1    # s for the rear to fully bite again after the drift button is released
const DRIFT_CARRY_GRIP  : float = 0.45   # grip multiplier right after release (eases to 1.0 over the carry)
# (2026-11-23, user: getting out of a drift and back on the power took too long) once the drift button is
# released, steering TOWARD where the car is going = catching it. While you catch, gas stops feeding the
# slide (no oversteer push, no grip pocket) and instead makes the rear bite back: the carry burns down
# CATCH_BITE x faster at full gas + full catch. Steering INTO the slide on gas still holds it (skill drift).
# (2026-11-24, user: "as soon as you let off the drift button the drift stops") — true: letting go ends drift
# mode on the spot and the tyres HOOK: the nose stays where it is, the spin stops, and the car goes the way
# it's pointing (user: not a snap back). false = the old carry (the slide keeps going and you catch it; the
# CATCH_* knobs below only matter then).
const DRIFT_ENDS_ON_RELEASE : bool = true
const RELEASE_HOOK_RATE  : float = 8.0    # rad/s the travel line bends onto the nose (~0.15 s from 70 deg; higher = snappier)
const RELEASE_HOOK_LOSS  : float = 0.35   # speed scrubbed by a full sideways hook (x (1 - cos angle): 70 deg ~23%, 30 deg ~5%)
const RELEASE_DONE_ANGLE : float = 0.05   # rad (~3 deg) close enough: hooked up
# (2026-11-24, user: carrying a lot of speed, the tyres should take a beat to grip) the hook waits this long
# first — none at/below RELEASE_DELAY_FROM, ramping to RELEASE_DELAY_MAX at RELEASE_DELAY_FULL. Meanwhile the
# car slides on its momentum (nose still put, spin still stopped).
const RELEASE_DELAY_MAX  : float = 0.15   # s before the tyres bite at high speed (higher = longer slide-on)
const RELEASE_DELAY_FROM : float = 13.4   # m/s (~30 mph) no delay at or below this
const RELEASE_DELAY_FULL : float = 35.8   # m/s (~80 mph) full delay at or above this
const CATCH_BITE        : float = 4.0   # extra carry burn-down per second at full gas + full countersteer
const CATCH_CENTRE_BAND : float = 0.35   # wheel within this much of centre also counts as catching (full at dead centre)
const CATCH_SELF_ALIGN  : float = 2.5    # rad/s of nose swing toward travel per rad of slide, wheel centred (higher = snappier)
const DIRT_GRIP       : float = 0.42    # dirt is much looser — big slides in corners
const DIRT_TOP        : float = 0.82    # slower flat-out on the loose stuff
const DIRT_ACCEL_AWD  : float = 0.85    # AWD hooks up on dirt (rally!) — barely bogs
const DIRT_ACCEL_2WD  : float = 0.62    # RWD/FWD bog & spin on the loose stuff
const DIRT_ROLL       : float = 2.0     # rolling resistance — dirt drags you down (m/s^2)
## RALLY (opt-in per map, see `rally`): what each loose surface does. top = share of top speed, grip = share of road
## grip, roll = drag (m/s^2), pull = share of the engine that reaches the ground (AWD, then two-wheel drive).
const LOOSE := {
	"dirt":   {"top": 0.90, "grip": 0.50, "roll": 1.0, "pull": [0.95, 0.75], "dust": Color(0.74, 0.58, 0.40, 0.75)},
	"gravel": {"top": 0.84, "grip": 0.38, "roll": 2.2, "pull": [0.88, 0.62], "dust": Color(0.78, 0.76, 0.72, 0.75)},
	"mud":    {"top": 0.66, "grip": 0.30, "roll": 4.0, "pull": [0.80, 0.50], "dust": Color(0.34, 0.24, 0.16, 0.85)},
	"water":  {"top": 0.60, "grip": 0.55, "roll": 9.0, "pull": [0.85, 0.70], "dust": Color(0.82, 0.92, 0.97, 0.75)},
}
const RALLY_FLICK_SPEED : float = 9.0     # m/s: from this speed, lifting off (or braking) and steering starts a slide
const RALLY_FLICK_STEER : float = 0.45    # how far the stick has to be over
const RALLY_YAW         : float = 3.5     # how much faster than the grip allows the car can turn while it slides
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
const TERRAIN_TILT_MAX: float = 0.75  # the body lies on the ground plane under its 4 wheels up to ~43 deg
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
const HANDBRAKE_DONUT_SPEED: float = 9.0    # m/s (~20 mph): only BELOW this does the handbrake hold you to HANDBRAKE_TOP (donuts)
const HANDBRAKE_DRAG       : float = 4.0    # m/s^2 (~0.4 g) the locked rears drag while yanked at speed — kicks the tail, keeps the pace
const HANDBRAKE_STEER      : float = 1.35   # sharper turn-in while sliding
const DRIFT_SLIP_MIN       : float = 3.0    # m/s sideways to count as a drift

# ── Per-drivetrain drift (current model) ─────────────────────────────────────
# RWD swings furthest sideways and throttle kicks the tail out; AWD holds a medium
# angle and wants to pull straight; FWD barely rotates (handbrake only — throttle
# drags the nose straight). With DeliveryVehicle.USE_OLD_DRIVING_OG every car uses
# the shared OLD DO NOT USE DRIVING OG constants above instead.
#   spin  = max nose-vs-travel angle (rad)   slip = slide-angle clamp (rad)
#   over  = self-deepening yaw (rad/s^2)     pocket = grip at full slide (lower = holds longer)
#   throttle = does gas provoke the slide (else only the handbrake does)
const DRIFT_TUNE := {
	"RWD": {"spin": 1.31, "slip": 1.40, "over": 4.4, "pocket": 0.16, "throttle": true},    # ~75 deg
	"AWD": {"spin": 0.96, "slip": 1.05, "over": 3.0, "pocket": 0.26, "throttle": true},    # ~55 deg
	"FWD": {"spin": 0.70, "slip": 0.79, "over": 2.0, "pocket": 0.40, "throttle": false},   # ~40 deg
}

# ── AIR (arcade, active rotation) ────────────────────────────────────────────
# Airborne the player SPINS the car flat with stick left/right (360s, 720s…). The
# travel path is untouched — only the heading turns — and the car stays level.
# Landing is graded on heading vs travel: CLEAN pays boost per spin, SKETCHY
# (sideways) costs some speed, CRASH (backwards) kills speed + boost.
# Heavier loads spin slower (inertia). OLD DO NOT USE DRIVING OG = heading locked.
const AIR_GRAVITY_UP   : float = 17.0   # m/s^2 while rising  (floaty hang time)
const AIR_GRAVITY_DOWN : float = 24.0   # m/s^2 while falling (still lands with weight)
const AIR_CONTROL_DELAY: float = 0.10   # s airborne before the stick spins the car (bumps don't count)
const AIR_SPIN_RATE    : float = 6.5    # rad/s max flat spin
const AIR_ROT_ACCEL    : float = 28.0   # rad/s^2 how fast the stick spins it up
const AIR_ROT_DAMP     : float = 6.0    # 1/s spin bleed when the stick is released (coasts ~60 deg after a full-rate spin)
const AIR_LOAD_INERTIA : float = 0.6    # full load = spin rate / (1 + this)
const LAND_CLEAN_YAW   : float = 0.80   # rad (~45 deg) heading vs travel still clean
const LAND_CRASH_YAW   : float = 1.90   # rad (~110 deg) past this (i.e. backwards) = crash
const LAND_SKETCHY_KEEP: float = 0.80   # speed kept on a sketchy landing
const LAND_CRASH_KEEP  : float = 0.35   # speed kept on a crash landing
const TRICK_TURN       : float = 0.85   # fraction of a full turn that counts as one trick
const TRICK_BOOST      : float = 0.20   # boost per trick on a clean landing
const BIG_AIR_TIME     : float = 0.80   # s of air for a bonus on a clean landing
const BIG_AIR_BOOST    : float = 0.10

# ── Camera feel ──────────────────────────────────────────────────────────────
const CAM_DIST     : float = 6.5    # chase cam "B2": higher, looking down ~24° (user pick 2026-10-18)
const CAM_HEIGHT   : float = 5.0
const CAM_LOOKAHEAD: float = 2.5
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
## Player-picked chase views, close/low → high/far: [behind, height, look-ahead, look-at y].
## D-pad up / "=" = closer, D-pad down / "-" = higher. Static so the pick survives respawns + scenes.
const CAM_VIEWS := [
	[4.5,  3.4, 2.0, 1.0],
	[5.5,  4.4, 2.0, 1.0],
	[CAM_DIST, CAM_HEIGHT, CAM_LOOKAHEAD, 1.1],   # default "B2"
	[9.0,  6.5, 3.0, 1.2],
	[9.0,  9.5, 2.0, 1.0],
	[8.0, 13.0, 2.0, 0.8],
]
const CAM_VIEW_DEFAULT := 2
static var cam_view : int = CAM_VIEW_DEFAULT
## Live chase-camera rig — eases toward CAM_VIEWS[cam_view]
var cam_dist      : float = CAM_DIST
var cam_height    : float = CAM_HEIGHT
var cam_lookahead : float = CAM_LOOKAHEAD
var cam_look_y    : float = 1.1
var _look_orbit : float = 0.0               # right-stick free-look orbit angle
var _wheel_fl : Node3D = null               # front wheels (steer visually)
var _wheel_fr : Node3D = null
var _wheel_turn : float = 0.0
var _spin_wheels : Array = []               # imported wheels that roll: {node, axis, r, sgn, base, ang}
# engine-bay animation for imported models: nodes named EngSpin_<part>_r<ratio x100 vs crank> spin about
# the model's X (nose to tail), however the part itself is turned; EngBelt_<name>_s<crank radius mm> belts (u = arc length in m) get scrolling ribs.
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
# live drift tuning (set in refresh() from DRIFT_TUNE, or the OG shared constants)
var _spin_limit      : float = SPIN_LIMIT
var _max_slip        : float = MAX_SLIP
var _drift_oversteer : float = DRIFT_OVERSTEER
var _pocket_grip     : float = DRIFT_POCKET_GRIP
var _throttle_drift  : bool  = true
# air rotation state (angles are on the visual body, spin is the real heading)
var _air_yaw_vel   : float = 0.0     # rad/s air spin
var _air_spin_sum  : float = 0.0     # total yaw turned this jump (for trick count)
var last_air_result : String = ""    # "CLEAN" / "SKETCHY" / "CRASH" (read by the HUD)
var last_air_tricks : Array = []     # e.g. ["BACKFLIP", "360 SPIN"]
var _lights : CarLights = null                 # custom headlights + underglow (null = no imported model)
var _windows: CarWindows = null              # the glass, and its tint
var _paint_parts : Dictionary = {}            # paint slot -> [{mesh, surface, factory material}] (see apply_paint)
var _brake_mats : Array = []                 # brake-light materials (model lens or fallback boxes) to glow
var _smoke      : Array = []                 # CPUParticles3D at the rear wheels (handbrake)
var _mesh_aabb  : AABB = AABB()              # imported model's bounds in _body space (for light placement)
var _drift_hold : float = 0.0               # carry window (s) keeping the slide alive after the drift button is released
var _catch_amt  : float = 0.0               # 0..1 how hard you're steering out of the slide (drift button up), see CATCH_BITE
var _releasing  : bool = false              # drift button just let go: travel line hooking onto the nose
var _hook_delay : float = 0.0               # s left before the tyres bite after letting go (fast = longer, see RELEASE_DELAY_MAX)
var _bed_y   : float = 0.0                   # local Y of the load-bed floor (for cargo)
var _cargo_z : float = 0.0                   # local Z the pallet rides at
var _load_markers : Array = []               # green load envelopes (one per pallet spot in use)
var _speed_fx : SpeedLines = null            # rushing-air streak overlay
var gauge : CarGauge = null                  # bottom-right tach / speedo / boost cluster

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
var _axle_len   : float = 3.0   # wheelbase between the sampled axles (m)
var _track      : float = 1.6   # track between the sampled left/right wheels (m)
var _cols       : Array = []    # the body boxes {node, pos0}: tilt WITH the body so their corners never dig into a slope
const APPROACH_LIFT : float = 0.30   # nose / tail boxes sit this much higher than the cabin box (approach angle)
var _tyres      : Array = []    # {node, p0}: each wheel's holder + its rest position in car space — tyres stay on the
                                # ground plane while the BODY alone squats / dives / leans (input + load tilt)
var _contact    : Dictionary = {"fl": false, "fr": false, "rl": false, "rr": false}   # tyre touching the ground?
var debug_contact : Dictionary = {}   # tests: force a wheel's contact (e.g. {"fl": false, "fr": false})
var drive_frac  : float = 1.0   # share of the DRIVEN wheels on the ground this frame (0..1) — scales engine power
const CONTACT_TOL : float = 0.12   # a tyre counts as touching when the ground is within this of its tread
var _corner_rel : Dictionary = {"fl": 0.0, "fr": 0.0, "rl": 0.0, "rr": 0.0}   # last frame's ground at each wheel vs the car
var _ground_vel : float = 0.0   # how fast the ground under the car rises / falls (m/s) — the spring follows it
var _prev_gy    : float = INF
const SLOPE_ACCEPT : float = 1.0  # a fallback hit counts as ground only up to this rise/run (45 deg); steeper = a wall
var _corner_y   : Dictionary = {"fl": 0.0, "fr": 0.0, "rl": 0.0, "rr": 0.0}   # ground height at each wheel ray
var _ray_hw     : float = 0.8   # where the wheel rays were cast (car frame)
var _ray_hl     : float = 1.3
var _terr_pitch : float = 0.0   # the ground plane under the wheels THIS frame (no spring lag)
var _terr_roll  : float = 0.0
const WHEEL_TRAVEL : float = 0.45  # how far a tyre may sit off its body position (visual suspension travel)
var _pin_tgt    : float = 0.0   # body-only (input + load) part of the pitch / roll targets
var _rin_tgt    : float = 0.0
var _pin        : float = 0.0
var _rin        : float = 0.0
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
## RALLY (opt-in per map): on loose ground the car slides when you lift off and turn, holds the slide on the gas, and
## drives out of it when you straighten up. No drift button needed. `loose` = which LOOSE surface is under it.
var rally        : bool  = false
var loose        : String = "dirt"
## ROAD-HUGGING (opt-in per map — the campus zone turns it on): cresting a hill or dropping down a slope no
## longer turns into a floaty stunt jump. While airborne and NOT launched by a ramp, if solid ground is within
## STICK_REACH below, a strong downforce pulls the car back onto it so the wheels follow the ground.
var stick_to_ground : bool = false
const STICK_REACH   : float = 4.0    # m — ground closer than this below the car counts as "still on the road"
const STICK_GRAVITY : float = 95.0   # m/s^2 downforce while hugging
# ── TIPPING (height of the weight) ──
# lateral load = how hard the travel direction is actually bending (m/s^2), compared
# with what THIS truck can take before it tips: its static stability (half-track over
# the CG height, which a high bed and a tall stack both raise) x roll stiffness.
# Real-world rule: a vehicle tips when its lateral g reaches its static stability factor
# (half-track / CG height). With real tyre grip (~0.9 g) only a tall / high-bed load can get there.
const TIP_G_K        : float = 1.0
# ── REAL TYRE GRIP (cornering) ──
# The path can only bend as hard as the tyres hold: lateral accel <= TIRE_MU x g x grip.
# Street tyres ~0.8-0.95 g; grip (drivetrain, load, surface, handbrake) scales it.
const TIRE_MU        : float = 0.80
const LAT_GRIP_MAX   : float = 1.3
# How far steering may ask past the grip limit before it's wasted: FWD pushes wide
# (understeer), AWD a little more, RWD lets the tail come round (oversteer).
const STEER_OVER_LIMIT := {"FWD": 0.15, "AWD": 0.35, "RWD": 0.7}
var _lat_cap   : float = 99.0      # m/s^2 the tyres can hold this frame (from last frame's grip)
const TIP_LIGHT_AT   : float = 0.75   # risk where the inside wheels start going light (grip drops, more lean)
const TIP_SPILL_TIME : float = 0.35   # s held over 1.0 before the load lets go
const PITCH_LOAD_MAX : float = 0.09   # rad (~5 deg) most squat / dive a load can add
const ROLL_LOAD_GAIN_MAX : float = 2.0
const SPILL_SPEED_KEEP : float = 0.65
var lat_accel  : float = 0.0      # smoothed m/s^2 (read by the HUD / tests)
var tip_risk   : float = 0.0      # 0..1+ ; >1 = tipping
var spill_flash: float = 0.0      # s left on the "LOAD SPILLED" HUD flash
var _tip_over  : float = 0.0
var _spill_cool: float = 0.0
var _prev_vdir : Vector3 = Vector3.ZERO
var _sim_t     : float = 0.0      # accumulated physics time (wobbles use this, never the wall clock)
signal load_spilled(severity: float)   # cargo lost/broken in a tip (severity 0..1); the scene decides what's lost
# drift sweet-spot guide (degrees)
var slip_deg       : float = 0.0   # where the back of the car actually is
var target_slip_deg: float = 0.0   # the ideal angle for this speed + turn
var slip_tol_deg   : float = 9.0   # half-width of the green zone
var in_sweet_spot  : bool  = false

signal handling_changed(h: Dictionary)
signal jumped()
signal landed(air_time: float)
signal air_landing(result: String, tricks: Array)   # graded landing after real air

var _air_time : float = 0.0


func _ready() -> void:
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.6
	if vehicle == null:
		vehicle = DeliveryVehicle.new("Velvet Bubble")
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr != null:
		vehicle.wear_upgrades(dr.car_upgrades.get(vehicle.vehicle_name, {}))
	refresh()
	_build_visual()
	# dash cluster (tach / MPH / gear / boost), bottom-right corner
	var dash := CanvasLayer.new()
	dash.layer = 5
	add_child(dash)
	gauge = CarGauge.new()
	gauge.van = self
	dash.add_child(gauge)

## Re-read the handling from the load. Call it whenever the pallets change (loading, a delivery taking beer
## off, a re-pack): speed, accel, brakes, grip, balance, side pull, CG height and tipping all come from `_h`,
## and the body's resting sag is re-set here too (it used to be fixed when the car was built).
func refresh() -> void:
	if vehicle:
		_h = vehicle.final_handling()
		_apply_drift_tune()
		if _body != null and vehicle.spec() != null:
			_body.position.y = vehicle.spec().ride_height_m - _load_sag()
		handling_changed.emit(_h)

## How far the body sits down on its springs under the load (m).
func _load_sag() -> float:
	return clampf(_h.get("load_ratio", 0.0), 0.0, 1.0) * 0.12

func _apply_drift_tune() -> void:
	var spec = vehicle.spec() if vehicle else null
	if DeliveryVehicle.USE_OLD_DRIVING_OG or spec == null or not DRIFT_TUNE.has(spec.drivetrain):
		# OLD DO NOT USE DRIVING OG — one shared drift for every drivetrain
		_spin_limit = SPIN_LIMIT; _max_slip = MAX_SLIP
		_drift_oversteer = DRIFT_OVERSTEER; _pocket_grip = DRIFT_POCKET_GRIP; _throttle_drift = true
		return
	var t : Dictionary = DRIFT_TUNE[spec.drivetrain]
	_spin_limit = t["spin"]; _max_slip = t["slip"]
	_drift_oversteer = t["over"]; _pocket_grip = t["pocket"]; _throttle_drift = t["throttle"]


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

	_sim_t += delta
	spill_flash = maxf(spill_flash - delta, 0.0)
	_sample_wheels()                      # raycast the 4 wheels
	_jump_lock = maxf(_jump_lock - delta, 0.0)
	var grounded : bool = _ground_ok and _jump_lock <= 0.0
	# boost (from stylish driving) supercharges top speed + accel
	var top   : float = _h["top_speed"]   * (1.0 + boost * BOOST_TOPSPEED_BONUS)
	var slippy : Dictionary = LOOSE[loose] if rally and on_dirt else {}
	if on_dirt:
		top *= slippy.get("top", DIRT_TOP)
	if on_grass:
		top *= GRASS_TOP

	var hvel : Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	# accel curve: launch grip from weight on the driven wheels, fading toward top
	# (OLD DO NOT USE DRIVING OG = flat accel_force all the way to the cap)
	var accel : float = DeliveryVehicle.accel_curve(_h, hvel.length(), top) * (1.0 + boost * BOOST_ACCEL_BONUS)

	if grounded:
		var throttle : float = Input.get_axis("brake", "gas")            # RT gas / LT brake
		var steer    : float = Input.get_axis("move_right", "move_left")  # stick / A,D
		var handbrake : bool = Input.is_action_pressed("handbrake")
		var speed : float = hvel.length()
		# hard braking while rolling forward: the weight surges forward and the tail goes light
		var brake_amt : float = clampf(-throttle, 0.0, 1.0) if (speed > 6.0 and hvel.dot(forward) > 0.0) else 0.0
		var rear_light : float = _h.get("rear_light", 0.0) * brake_amt * clampf(speed / 15.0, 0.0, 1.0)

		# keep the slide alive after the drift button is released (the carry)
		if handbrake:
			_drift_hold = DRIFT_CARRY_TIME
		else:
			# catching it on the gas: the rear hooks up sooner so the power goes into driving forward
			var _bite : float = 1.0 + CATCH_BITE * _catch_amt * clampf(throttle, 0.0, 1.0)
			_drift_hold = maxf(_drift_hold - delta * _bite, 0.0)
		# rally: off the gas + steering = the weight goes forward and the light tail comes round
		var flick : bool = not slippy.is_empty() and speed > RALLY_FLICK_SPEED and throttle < 0.1 and absf(steer) > RALLY_FLICK_STEER
		if flick:
			_drift_hold = DRIFT_CARRY_TIME

		# ── DRIFT MODE starts with the drift button. Let go and the slide CARRIES (2026-10-31): the rear bites back
		#    over DRIFT_CARRY_TIME and the car stays in drift mode until you drive it straight (slide under
		#    DRIFT_EXIT_ANGLE) or it slows right down. A slide without the button is just a normal car sliding. ──
		var _slip_now : float = 0.0
		if speed > 1.0:
			_slip_now = forward.angle_to(hvel / speed)
		if _drift_active:
			if not slippy.is_empty() and speed > 2.4:
				if not handbrake and _drift_hold <= 0.0 and _slip_now < DRIFT_EXIT_ANGLE:
					_drift_active = false          # rally: the slide is over when the car runs straight again
			elif not handbrake and (DRIFT_ENDS_ON_RELEASE or _slip_now < DRIFT_EXIT_ANGLE or speed < 2.4):
				_drift_active = false
				_drift_hold = 0.0
				# let go mid-slide: the tyres HOOK — the nose stays put, the spin stops, and the car takes off
				# the way it's pointing (travel bends onto the nose at RELEASE_HOOK_RATE, see the drift model)
				_releasing = DRIFT_ENDS_ON_RELEASE and _slip_now > RELEASE_DONE_ANGLE and speed > 2.4
				if _releasing:
					_yaw_rate = 0.0
					_hook_delay = RELEASE_DELAY_MAX * clampf((speed - RELEASE_DELAY_FROM) / (RELEASE_DELAY_FULL - RELEASE_DELAY_FROM), 0.0, 1.0)
		elif handbrake or flick:
			_drift_active = true
		if handbrake or speed < 2.4:
			_releasing = false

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
		# (current model: launch grip comes from weight over the drive axle instead)
		if DeliveryVehicle.USE_OLD_DRIVING_OG and dtrain == "RWD" and speed < 6.0 and throttle > 0.5:
			accel *= 0.72
		# dirt bogs the power down — AWD hooks up, 2WD spins (the rally payoff)
		if on_dirt:
			var pull : Array = slippy.get("pull", [DIRT_ACCEL_AWD, DIRT_ACCEL_2WD])
			accel *= pull[0] if dtrain == "AWD" else pull[1]
		if on_grass:
			accel *= GRASS_ACCEL
		# POWER goes through the DRIVEN wheels only: FWD = fronts, RWD = rears, AWD = all four. A driven tyre off the
		# ground just spins — an FWD with its nose over a crest (or an RWD with its tail in the air) gets no push.
		var driven : Array = ["fl", "fr"] if dtrain == "FWD" else (["rl", "rr"] if dtrain == "RWD" else ["fl", "fr", "rl", "rr"])
		var on_n : int = 0
		for k in driven:
			if _contact[k]:
				on_n += 1
		drive_frac = float(on_n) / float(driven.size())
		accel *= drive_frac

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
			# drift button up + wheel near centre: the nose swings back toward where the car is going on its
			# own (self-aligning), so straighten-and-floor-it drives out instead of sliding on (2026-11-23)
			if _drift_active and not handbrake and _slip_now > 0.0:
				var _centre : float = clampf(1.0 - absf(steer) / CATCH_CENTRE_BAND, 0.0, 1.0)
				target_rate += signf(forward.cross(hvel / speed).y) * _slip_now * CATCH_SELF_ALIGN * _centre
			# real tyres: turning faster than the grip can bend the path is wasted (understeer),
			# except the RWD tail can come round a bit (oversteer); the handbrake breaks the rule on purpose.
			# EXCEPT a countersteer mid-drift (turning the nose back toward where the car is going): capping
			# that throttled it to ~0.2 rad/s, so a drift could never be steered out of (2026-10-27).
			var _catching : bool = false
			if _drift_active and hvel.length() > 1.0 and absf(target_rate) > 0.01:
				var _to_travel : float = signf(forward.cross(hvel.normalized()).y)   # + = travel is to the nose's left
				_catching = signf(target_rate) == _to_travel
			# a near-centred wheel counts too: let go + straighten + floor it = drive out (it used to keep
			# sliding / spin round); only steering properly INTO the slide keeps it fed on the gas
			_catch_amt = 0.0
			if _drift_active and not handbrake:
				_catch_amt = maxf(absf(steer) if _catching else 0.0, clampf(1.0 - absf(steer) / CATCH_CENTRE_BAND, 0.0, 1.0))
			if not handbrake and not _catching and speed > 6.0:
				var yaw_lim : float = _lat_cap / speed * (1.0 + STEER_OVER_LIMIT.get(dtrain, 0.3))
				if _drift_active and not slippy.is_empty():
					yaw_lim *= RALLY_YAW
				target_rate = clampf(target_rate, -yaw_lim, yaw_lim)
			# yaw inertia: ease toward the target turn rate, heavier the faster we go;
			# reversing against the current spin (the flick) costs the most.
			var speed_t2 : float = clampf(speed / STEER_REF_SPEED, 0.0, 1.0)
			var yaw_accel : float = lerpf(YAW_ACCEL_BASE, YAW_ACCEL_MIN, speed_t2)
			if absf(_yaw_rate) > 0.05 and signf(target_rate) != 0.0 and signf(target_rate) != signf(_yaw_rate):
				yaw_accel *= (1.0 - COUNTER_RESIST * speed_t2)
			if handbrake or _catch_amt > 0.0:
				yaw_accel = YAW_ACCEL_BASE            # handbrake breaks momentum on purpose; a catch isn't a flick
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
					var _taper : float = clampf((_spin_limit - _slip0) / 0.35, 0.0, 1.0)   # ease off near the cap
					var _gas : float = (maxf(throttle, 0.0) if _throttle_drift else 0.0) * (1.0 - _catch_amt)   # catching: gas drives out, not round
					var _provoke : float = maxf(_gas, 1.0 if handbrake else 0.5 * _drift_hold / DRIFT_CARRY_TIME)
					_yaw_rate += -_slip_sign * _drift_oversteer * (0.35 + 0.65 * _provoke) * _taper * delta
					_yaw_rate -= _yaw_rate * DRIFT_YAW_DAMP * delta   # damp so it cannot tank-slap on exit
			_yaw_rate = clampf(_yaw_rate, -MAX_YAW_RATE, MAX_YAW_RATE)   # safety: never let yaw run away
			var moving_dir : float = signf(hvel.dot(forward))
			if moving_dir == 0.0:
				moving_dir = 1.0
			rotation.y += _yaw_rate * delta * moving_dir
			# braking mid-turn with a light tail: the rear steps out, so the car rotates MORE into the turn
			if rear_light > 0.01:
				rotation.y += _yaw_rate * delta * moving_dir * 0.45 * rear_light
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
					if ang > _spin_limit:
						rotation.y += signf(head.cross(tdir).y) * (ang - _spin_limit)
						_yaw_rate *= 0.5
		else:
			_yaw_rate = move_toward(_yaw_rate, 0.0, YAW_ACCEL_BASE * delta)
			_catch_amt = 0.0

		# FWD torque-steer: a subtle wander under hard throttle at low-mid speed
		if dtrain == "FWD" and throttle > 0.4 and speed > 1.0 and speed < top * 0.6:
			var tq : float = _sim_t   # game time, not the wall clock (frame-rate independent)
			rotation.y += sin(tq * 9.0) * 0.006 * throttle

		# trailer sway
		if _h["sway"] > 0.01 and speed > 2.5:
			var t : float = _sim_t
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
			# brakes hold all the way to a STOP (a real car on the brakes stops dead); only
			# once it is stopped does holding brake turn into reverse. (Was 1.5 m/s, which
			# left the car creeping forward on the weak reverse push for seconds.)
			if hvel.dot(nf) > 0.15:
				hvel = hvel.move_toward(Vector3.ZERO, _h["brake_decel"] * -throttle * delta)
			else:
				hvel += nf * (accel * REVERSE_ACCEL * throttle * delta)   # drive backward
		else:
			hvel = hvel.move_toward(Vector3.ZERO, ENGINE_DRAG * delta)

		# rolling resistance off the asphalt — dirt drags, grass drags harder. It FADES
		# to zero near a standstill (scaled by speed) so it slows you when moving but
		# never cancels acceleration from a stop — you can always pull away off-road.
		var _roll_fade : float = clampf(hvel.length() / 3.0, 0.0, 1.0)
		if on_dirt:
			hvel = hvel.move_toward(Vector3.ZERO, slippy.get("roll", DIRT_ROLL) * _roll_fade * delta)
		if on_grass:
			hvel = hvel.move_toward(Vector3.ZERO, GRASS_ROLL * _roll_fade * delta)

		# slope gravity (downhill builds speed, uphill saps)
		# (2026-10-31) the car rides its own suspension, so it is usually NOT is_on_floor() and the floor normal is
		# ZERO — that used to add a full -g straight down into hvel, which the slide scrub below then read as
		# sliding sideways and bled off the speed (reverse crawled at ~1 mph). Skip a missing normal, keep hvel flat.
		var fn : Vector3 = get_floor_normal()
		if fn.length() > 0.5 and fn.dot(Vector3.UP) < 0.999:
			var g_vec : Vector3 = Vector3(0, -GRAVITY, 0)
			hvel += (g_vec - fn * g_vec.dot(fn)) * delta
			hvel.y = 0.0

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
		# (2026-10-27, user: drifts cost too much speed) only when already slow — at speed the handbrake just
		# drags lightly, so a 70 mph handbrake entry no longer dumps you to ~16 mph.
		if handbrake and hvel.length() > HANDBRAKE_TOP:
			if hvel.length() < HANDBRAKE_DONUT_SPEED:
				hvel = hvel.move_toward(hvel.normalized() * HANDBRAKE_TOP, HANDBRAKE_SCRUB * delta)
			else:
				hvel = hvel.move_toward(Vector3.ZERO, HANDBRAKE_DRAG * delta)

		# grip: drivetrain, power-balance, ride height, dirt, handbrake all shape it
		var rh_factor : float = clampf(1.0 - (vehicle.spec().ride_height_m - 0.15) * 0.9, 0.85, 1.08)
		var grip_eff : float = _h["grip"] * (1.0 - maxf(eff_balance, 0.0) * 0.2) * dt_grip * rh_factor
		# a lopsided load also loosens grip — the more it leans, the twitchier it is
		grip_eff *= (1.0 - clampf(absf(_h["side_pull"]) * 0.18, 0.0, 0.28))
		# braking with a light tail loosens the rear; a truck near tipping has its inside wheels going light
		grip_eff *= (1.0 - 0.45 * rear_light)
		if tip_risk > TIP_LIGHT_AT:
			grip_eff *= (1.0 - 0.45 * clampf((tip_risk - TIP_LIGHT_AT) / (1.0 - TIP_LIGHT_AT), 0.0, 1.0))
		if on_dirt:
			grip_eff *= slippy.get("grip", DIRT_GRIP)
		if on_grass:
			grip_eff *= GRASS_GRIP
		# what the tyres can actually hold sideways (sliding rubber still grips): the handbrake, drift grace and
		# drift pocket below only loosen how fast the slide straightens, not how hard the path can bend
		var tyre_grip : float = grip_eff * (0.5 if handbrake else 1.0)
		if handbrake:
			grip_eff *= HANDBRAKE_GRIP
		elif _drift_active and _drift_hold > 0.0:
			grip_eff *= lerpf(1.0, DRIFT_CARRY_GRIP, _drift_hold / DRIFT_CARRY_TIME)   # carry: the rear bites back gradually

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
				# the pocket only holds while you PROVOKE it (gas, handbrake, or just off the handbrake):
				# lift and the tyres bite again, so the slide straightens out instead of lingering forever
				var _hold : float = maxf((maxf(throttle, 0.0) if _throttle_drift else 0.0) * (1.0 - _catch_amt), 1.0 if handbrake else _drift_hold / DRIFT_CARRY_TIME)
				dp *= lerpf(DRIFT_LIFT_POCKET, 1.0, _hold)
				grip_eff *= lerpf(1.0, _pocket_grip, dp)
			var align : float = clampf(grip_eff * ALIGN_K * delta, 0.0, 1.0)
			var ndir : Vector3 = vdir.slerp(tgt, align)
			# REAL TYRE GRIP: the path can only bend as hard as the tyres hold (v^2 / r <= mu g).
			# Past that the car slides — the nose points in but the truck keeps going wide.
			# (dt_grip is drift feel, not tyre grip — AWD/FWD do not corner harder on the same tyres)
			_lat_cap = TIRE_MU * 9.81 * clampf(tyre_grip / dt_grip, 0.05, LAT_GRIP_MAX)
			var bend : float = vdir.angle_to(ndir)
			var bend_max : float = _lat_cap / maxf(mag, 0.1) * delta
			if bend > bend_max:
				ndir = vdir.slerp(ndir, bend_max / bend)
			# clamp the slide angle so you hold a drift instead of spinning out
			var slip_ang : float = ndir.angle_to(tgt)
			if slip_ang > _max_slip:
				ndir = tgt.slerp(ndir, _max_slip / slip_ang)
			# sliding sideways scrubs speed (more sideways = faster): off the gas a slide runs out of momentum,
			# on the gas you can carry it longer but it still bleeds
			var side : float = sqrt(maxf(0.0, 1.0 - vdir.dot(tgt) * vdir.dot(tgt)))
			mag = maxf(0.0, mag - SLIDE_DECEL * side * (1.0 - SLIDE_GAS_FIGHT * clampf(throttle, 0.0, 1.0)) * delta)
			# HOOK-UP after letting go of the drift button: the travel line bends onto the nose fast (the tyres
			# bite), past the usual tyre-grip limit. Speed lost = RELEASE_HOOK_LOSS x (1 - cos angle) over the
			# whole hook, so a small angle keeps nearly everything and a sideways slide scrubs a chunk.
			if _releasing and _hook_delay > 0.0:
				_hook_delay -= delta                    # fast: a beat of slide before the tyres bite
			elif _releasing:
				var _a0 : float = ndir.angle_to(tgt)
				var _a1 : float = maxf(_a0 - RELEASE_HOOK_RATE * delta, 0.0)
				if _a0 > 0.0001:
					ndir = tgt.slerp(ndir, _a1 / _a0)
				mag *= maxf(0.0, 1.0 - RELEASE_HOOK_LOSS * (cos(_a1) - cos(_a0)))
				if _a1 <= RELEASE_DONE_ANGLE:
					_releasing = false
			hvel = ndir * mag
			lat_speed = hvel.dot(nr)

		# lopsided load pull
		hvel += nr * _h["side_pull"] * PULL_K * delta

		# ── TIPPING: how hard is the path actually bending, vs what THIS truck can take ──
		var _ka : float = clampf(8.0 * delta, 0.0, 1.0)
		if speed > 3.0:
			var _vd : Vector3 = hvel.normalized()
			if _prev_vdir != Vector3.ZERO:
				lat_accel = lerpf(lat_accel, (_vd - _prev_vdir).length() / maxf(delta, 0.0001) * speed, _ka)
			_prev_vdir = _vd
		else:
			lat_accel = lerpf(lat_accel, 0.0, _ka)
			_prev_vdir = Vector3.ZERO
		var tip_cap : float = TIP_G_K * 9.81 * _h.get("ssf", 1.3) * vehicle.spec().roll_stiffness
		tip_risk = lat_accel / maxf(tip_cap, 1.0)
		_spill_cool = maxf(_spill_cool - delta, 0.0)
		if tip_risk > 1.0 and _h.get("load_ratio", 0.0) > 0.05:
			_tip_over += delta
			if _tip_over >= TIP_SPILL_TIME and _spill_cool <= 0.0:
				hvel *= SPILL_SPEED_KEEP
				boost = 0.0
				spill_flash = 1.6
				_spill_cool = 2.5
				_tip_over = 0.0
				load_spilled.emit(clampf(tip_risk - 0.7, 0.0, 1.0))
		else:
			_tip_over = maxf(_tip_over - 2.0 * delta, 0.0)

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
		_susp_vel += (stiff * err - damp * (_susp_vel - _ground_vel)) * delta
		velocity.y = clampf(_susp_vel, -22.0, 14.0)

		# ── tilt targets: squat on gas (nose UP) / dive on brake, lean, follow slope ──
		# tilt travel scales with load the same way (empty = tighter)
		# the ground plane under the wheels: nose up when the front axle is higher; a positive roll drops the LEFT
		# side, so ground higher on the right = positive roll
		var terr_pitch : float = clampf(atan2(_front_y - _rear_y, _axle_len), -TERRAIN_TILT_MAX, TERRAIN_TILT_MAX)
		var terr_roll : float = clampf(atan2(_right_y - _left_y, _track), -TERRAIN_TILT_MAX, TERRAIN_TILT_MAX)
		# a HIGH load (tall stack and/or a high bed) dives, squats and leans harder; a
		# nose-heavy load dives deeper, a tail-heavy one squats deeper and sits nose-up.
		var pg : float = _h.get("pitch_gain", 1.0)
		var db : float = _h.get("dive_bias", 0.0)
		var pdir : float = (1.0 + 0.6 * maxf(db, 0.0)) if throttle < 0.0 else (1.0 + 0.5 * maxf(-db, 0.0))
		# capped: the hit boxes tilt with the body, so too much squat digs the tail in and lifts the wheels
		var pcap : float = minf(0.08 * tf * pg, PITCH_LOAD_MAX)
		_pin_tgt = clampf(throttle * PITCH_INPUT_K * pg * pdir, -pcap, pcap) + _h.get("static_pitch", 0.0)
		var rg : float = minf(1.0 + 1.6 * _h.get("cg_rise", 0.0), ROLL_LOAD_GAIN_MAX)
		# near the tipping point the body heels over further (inside wheels going light)
		rg *= 1.0 + 0.8 * clampf((tip_risk - TIP_LIGHT_AT) / (1.0 - TIP_LIGHT_AT), 0.0, 1.0)
		_rin_tgt = clampf(steer * clampf(speed / 14.0, 0.0, 1.0) * ROLL_INPUT_K * rg, -0.08 * tf * rg, 0.08 * tf * rg)
		_pitch_tgt = _pin_tgt + terr_pitch
		_terr_pitch = terr_pitch
		_terr_roll = terr_roll
		_roll_tgt = _rin_tgt + terr_roll
		# lean toward the HEAVIER side of the load (present even at a standstill);
		# the more lopsided, the more it leans. side_pull > 0 = heavy right, and a
		# positive body-roll leans LEFT, so the heavy-right lean is a NEGATIVE roll.
		var load_lean : float = clampf(-_h["side_pull"] * LOAD_LEAN_K * (1.0 + _h.get("cg_rise", 0.0)), -LOAD_LEAN_MAX, LOAD_LEAN_MAX)
		_roll_tgt += load_lean
		_rin_tgt += load_lean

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
			if not DeliveryVehicle.USE_OLD_DRIVING_OG:
				_grade_landing(nf)
			landed.emit(_air_time)
		_air_time = 0.0
	elif DeliveryVehicle.USE_OLD_DRIVING_OG:
		# OLD DO NOT USE DRIVING OG — airborne: heading LOCKED, just fall; level the body out
		velocity.y -= GRAVITY * delta
		_susp_vel = velocity.y
		_pitch_tgt = 0.0
		_roll_tgt = 0.0
		_air_time += delta
	else:
		# airborne (arcade): floaty up, heavier down; the player spins / flips / rolls
		if stick_to_ground and _jump_lock <= 0.0 and _ground_below(STICK_REACH):
			velocity.y = minf(velocity.y, 0.0) - STICK_GRAVITY * delta   # hug the ground over crests / down slopes
		else:
			velocity.y -= (AIR_GRAVITY_UP if velocity.y > 0.0 else AIR_GRAVITY_DOWN) * delta
		_susp_vel = velocity.y
		_pitch_tgt = 0.0
		_roll_tgt = 0.0
		_air_time += delta
		_air_control(delta)

	# ── apply the body tilt spring (pitch/roll on its shocks) ──
	var lr2 : float = _h.get("load_ratio", 0.0)
	var tstiff : float = TILT_STIFF / (1.0 + lr2 * 1.0)
	var tdamp  : float = TILT_DAMP  / (1.0 + lr2 * 1.0)
	# far behind the ground (a sharp crease at speed)? the body catches up harder — normal driving feel unchanged
	var catch_p : float = 1.0 + 3.0 * clampf((absf(_pitch_tgt - _pitch) - 0.10) / 0.15, 0.0, 1.0)
	var catch_r : float = 1.0 + 3.0 * clampf((absf(_roll_tgt - _roll) - 0.10) / 0.15, 0.0, 1.0)
	_pitch_vel += (tstiff * catch_p * (_pitch_tgt - _pitch) - tdamp * sqrt(catch_p) * _pitch_vel) * delta
	_pitch += _pitch_vel * delta
	_roll_vel += (tstiff * catch_r * (_roll_tgt - _roll) - tdamp * sqrt(catch_r) * _roll_vel) * delta
	_roll += _roll_vel * delta
	if _body:
		_body.rotation.x = _pitch
		_body.rotation.z = _roll
		var piv := Vector3(0.0, _body.position.y, 0.0)
		var rb := Basis.from_euler(Vector3(_pitch, 0.0, _roll))
		for cc in _cols:
			cc["node"].transform = Transform3D(rb, piv + rb * (cc["pos0"] - piv))
		# tyres ride the ground plane; only the body adds squat / dive / lean on top
		if not grounded:
			_pin_tgt = 0.0
			_rin_tgt = 0.0
		var kk : float = clampf(TILT_STIFF / 13.0 * delta, 0.0, 1.0)
		_pin = lerpf(_pin, _pin_tgt, kk)
		_rin = lerpf(_rin, _rin_tgt, kk)
		if not _tyres.is_empty():
			var piv2 := Vector3(0.0, _body.position.y, 0.0)
			# grounded: the tyres sit on THIS frame's ground plane (the wheels' own rays) while the body's tilt spring
			# lags behind — the gap between them is the suspension working, capped at WHEEL_TRAVEL. In the air the
			# wheels just hang with the body.
			var rb2 := Basis.from_euler(Vector3(_pitch, 0.0, _roll))
			var cos_t : float = maxf(cos(_terr_pitch) * cos(_terr_roll), 0.5)
			for ty in _tyres:
				var tn : Node3D = ty["node"]
				if is_instance_valid(tn):
					var on_body : Vector3 = piv2 + rb2 * (ty["p0"] - piv2)       # where the body carries it (car frame)
					var off : float = 0.0
					if grounded:
						var want_y : float = _ground_at_local(on_body.x, on_body.z) - global_position.y + float(ty["r"]) / cos_t
						off = clampf(want_y - on_body.y, -WHEEL_TRAVEL, WHEEL_TRAVEL)
					tn.global_position = global_transform * (on_body + Vector3(0.0, off, 0.0))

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
		# the travel cap trims small bobs only — never a jump (it used to flatten every launch to ~17 cm)
		elif global_position.y > _ground_y + _susp_travel and global_position.y < _ground_y + _susp_travel + 0.25 and _jump_lock <= 0.0 and velocity.y <= 0.5:
			global_position.y = _ground_y + _susp_travel
			_susp_vel = minf(_susp_vel, 0.0)

	# (on_dirt is set by the environment/map zone; _update_surface() is available
	#  as a collider-group fallback for maps that mark dirt bodies directly)

	if _lights != null:
		var road_y : float = _ground_y + _ground_vel * delta      # where the road is NOW: the wheels felt it before this frame's move
		_lights.follow_ground(global_position.y - road_y if _ground_ok else INF, Basis.from_euler(Vector3(_terr_pitch, 0.0, _terr_roll)))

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
			en.basis = Basis(Vector3.RIGHT, es["ang"]) * eb0    # about the ENGINE's X: some parts are modelled lying on their side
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
	var _dusty : bool = rally and on_dirt and _ground_ok and _spd > 5.0
	if _dusty:
		for p in _smoke:
			p.material_override.albedo_color = LOOSE[loose]["dust"]
	_update_fx(_braking or _hb, _dusty or (_drift_active and _spd > 3.0))
	_update_cargo_rattle(delta)
	_update_camera(delta)


## Ground height (world y) under a point in the car's frame: bilinear between the 4 wheel-ray hits (front = -Z,
## left = -X), extrapolating a little past the axles.
func _ground_at_local(lx: float, lz: float) -> float:
	var u : float = clampf((lx + _ray_hw) / maxf(_ray_hw * 2.0, 0.01), -0.3, 1.3)
	var w : float = clampf((lz + _ray_hl) / maxf(_ray_hl * 2.0, 0.01), -0.3, 1.3)
	var top : float = lerpf(float(_corner_y["fl"]), float(_corner_y["fr"]), u)
	var bot : float = lerpf(float(_corner_y["rl"]), float(_corner_y["rr"]), u)
	return lerpf(top, bot, w)

## Raycast the ground under all 4 wheels so the car can ride/climb terrain.
## Is there solid ground (layer 1) within `reach` metres straight below the car?
func _ground_below(reach: float) -> bool:
	var o := global_position
	var q := PhysicsRayQueryParameters3D.create(o + Vector3(0, 0.3, 0), o - Vector3(0, reach, 0))
	q.exclude = [get_rid()]
	q.collision_mask = 1
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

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
	# each wheel's ray starts CLEARANCE above the ground it stood on last frame (not above the car's centre): on a
	# steep hill the uphill wheels' ground is higher than the centre + clearance, and a ray starting below it saw
	# nothing — the car read the hill as flat and wouldn't tilt onto it.
	# pass 1: each wheel's ray starts CLEARANCE above the ground it stood on last frame (not above the car's
	# centre) — on a steep hill the uphill wheels' ground is higher than centre + clearance
	var wpos_k := {}
	for k in offs:
		var wpos : Vector3 = o + b * offs[k]
		wpos_k[k] = wpos
		var base_y : float = o.y + float(_corner_rel[k])
		var q := PhysicsRayQueryParameters3D.create(
			Vector3(wpos.x, base_y + ray_up, wpos.z),
			Vector3(wpos.x, base_y - reach, wpos.z))
		q.exclude = [get_rid()]
		q.collision_mask = 1
		var r := space.intersect_ray(q)
		hits[k] = null if r.is_empty() else r.position.y
	# pass 2: a wheel that found nothing searches well above and below, and keeps the hit only if it is a drivable
	# slope (<= 45 deg) from the wheels that DID find ground (or from the car's centre if none did) — an uphill
	# wheel finds its slope, a downhill one still finds the ground when the car is perched on a bank, while a
	# wall above or a drop below stays a miss
	var span : float = hl * 2.0 * SLOPE_ACCEPT + 0.5
	for k in offs:
		if hits[k] != null:
			continue
		var wpos : Vector3 = wpos_k[k]
		var q2 := PhysicsRayQueryParameters3D.create(Vector3(wpos.x, o.y + span, wpos.z), Vector3(wpos.x, o.y - span - reach, wpos.z))
		q2.exclude = [get_rid()]
		q2.collision_mask = 1
		var r2 := space.intersect_ray(q2)
		if r2.is_empty():
			continue
		var y2 : float = r2.position.y
		var ok2 := false
		var refs := 0
		for k2 in offs:
			if hits[k2] == null or k2 == k:
				continue
			refs += 1
			var run : float = Vector2(offs[k].x - offs[k2].x, offs[k].z - offs[k2].z).length()
			if absf(y2 - float(hits[k2])) <= run * SLOPE_ACCEPT + 0.3:
				ok2 = true
		if refs == 0:
			ok2 = absf(y2 - o.y) <= Vector2(offs[k].x, offs[k].z).length() * SLOPE_ACCEPT + ray_up
		if ok2:
			hits[k] = y2
	for k in offs:
		if hits[k] != null:
			any = true
			sum += float(hits[k])
			n += 1
	_ground_ok = any
	if not any:
		_prev_gy = INF
		for k in _corner_rel:
			_corner_rel[k] = 0.0
		for k in _contact:
			_contact[k] = debug_contact.get(k, false)
		return
	var avg : float = sum / float(n)
	var fl : float = hits["fl"] if hits["fl"] != null else avg
	var fr : float = hits["fr"] if hits["fr"] != null else avg
	var rl : float = hits["rl"] if hits["rl"] != null else avg
	var rr : float = hits["rr"] if hits["rr"] != null else avg
	_corner_y = {"fl": fl, "fr": fr, "rl": rl, "rr": rr}
	_ray_hw = hw
	_ray_hl = hl
	_front_y = (fl + fr) * 0.5
	_rear_y  = (rl + rr) * 0.5
	_left_y  = (fl + rl) * 0.5
	_right_y = (fr + rr) * 0.5
	_axle_len = hl * 2.0
	_track = hw * 2.0
	# ride the PLANE through the 4 contacts: its height under the car's centre is their mean, and the body tilts
	# onto it (pitch/roll below) so all four tyres touch. (Was: the HIGHEST wheel — that left the downhill pair
	# hanging in the air on every slope.)
	_ground_y = (fl + fr + rl + rr) * 0.25
	# per-wheel contact: where each tyre's tread sits (car height + the ground plane at that corner) vs the ground
	# its ray found. A missed ray, or ground further below than CONTACT_TOL (airborne, a wheel over a dip or a
	# ledge, the car tipped onto two wheels), means that tyre is NOT touching.
	for k in _corner_rel:
		_corner_rel[k] = clampf((float(hits[k]) if hits[k] != null else _ground_y) - _ground_y, -hl * 2.0, hl * 2.0)
	var dt_phys : float = get_physics_process_delta_time()      # right in slow motion and in sped-up tests too
	_ground_vel = 0.0 if _prev_gy == INF else clampf((_ground_y - _prev_gy) / dt_phys, -40.0, 40.0)
	_prev_gy = _ground_y
	var lift : float = o.y - _ground_y
	var plane := {"fl": _ground_y + (_front_y - _rear_y) * 0.5 + (_left_y - _right_y) * 0.5,
		"fr": _ground_y + (_front_y - _rear_y) * 0.5 - (_left_y - _right_y) * 0.5,
		"rl": _ground_y - (_front_y - _rear_y) * 0.5 + (_left_y - _right_y) * 0.5,
		"rr": _ground_y - (_front_y - _rear_y) * 0.5 - (_left_y - _right_y) * 0.5}
	for k in _contact:
		var hk = hits[k]
		_contact[k] = hk != null and (plane[k] + lift) - float(hk) <= CONTACT_TOL
		if debug_contact.has(k):
			_contact[k] = debug_contact[k]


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


## Airborne stick control: left/right spins the car flat (its REAL heading); the
## travel path is untouched.
func _air_control(delta: float) -> void:
	if _air_time < AIR_CONTROL_DELAY:
		return
	var inertia : float = 1.0 + AIR_LOAD_INERTIA * clampf(_h.get("load_ratio", 0.0), 0.0, 1.0)
	var spin_in : float = Input.get_axis("move_right", "move_left")   # + = left
	if absf(spin_in) > 0.15:
		_air_yaw_vel = move_toward(_air_yaw_vel, spin_in * AIR_SPIN_RATE / inertia, AIR_ROT_ACCEL / inertia * delta)
	else:
		_air_yaw_vel -= _air_yaw_vel * minf(AIR_ROT_DAMP * delta, 1.0)
	rotation.y += _air_yaw_vel * delta
	_air_spin_sum += _air_yaw_vel * delta
	_yaw_rate = 0.0

## Touchdown after real air: count the spins, grade the landing, pay out / penalise.
func _grade_landing(nf: Vector3) -> void:
	var tricks : Array = []
	var spins : int = int(absf(_air_spin_sum) / (TAU * TRICK_TURN))
	if spins > 0:
		tricks.append("%d SPIN" % (spins * 360))

	var hv : Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var yaw_err : float = nf.angle_to(hv.normalized()) if hv.length() > 4.0 else 0.0

	var result := "SKETCHY"
	if yaw_err > LAND_CRASH_YAW:
		result = "CRASH"
	elif yaw_err < LAND_CLEAN_YAW:
		result = "CLEAN"

	match result:
		"CLEAN":
			var pay : float = TRICK_BOOST * tricks.size() + (BIG_AIR_BOOST if _air_time > BIG_AIR_TIME else 0.0)
			boost = clampf(boost + pay, 0.0, 1.0)
		"SKETCHY":
			velocity.x *= LAND_SKETCHY_KEEP
			velocity.z *= LAND_SKETCHY_KEEP
			boost = clampf(boost + TRICK_BOOST * 0.5 * tricks.size(), 0.0, 1.0)
		"CRASH":
			velocity.x *= LAND_CRASH_KEEP
			velocity.z *= LAND_CRASH_KEEP
			boost = 0.0
			_land_shake = 1.0
			if hv.length() > 1.0:   # slam back onto its wheels facing the way it's going
				rotation.y = atan2(-hv.x, -hv.z)
			_yaw_rate = 0.0

	_air_yaw_vel = 0.0
	_air_spin_sum = 0.0

	last_air_result = result
	last_air_tricks = tricks
	air_landing.emit(result, tricks)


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

## keep the chase camera out of walls: sweep a small sphere from just above the car to where the camera wants to be;
## if it hits a building / wall / tree, the camera stops in front of it (and eases back out once the view is clear)
const CAM_RADIUS : float = 0.35
var _cam_shape : SphereShape3D = null
func _cam_unblock(want: Vector3) -> Vector3:
	var from : Vector3 = global_position + Vector3.UP * 1.6
	var motion : Vector3 = want - from
	if motion.length() < 0.05:
		return want
	if _cam_shape == null:
		_cam_shape = SphereShape3D.new()
		_cam_shape.radius = CAM_RADIUS
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _cam_shape
	q.transform = Transform3D(Basis(), from)
	q.motion = motion
	q.exclude = [get_rid()]
	q.collision_mask = 1
	var r : PackedFloat32Array = get_world_3d().direct_space_state.cast_motion(q)
	if r.size() == 0 or r[0] >= 1.0:
		return want
	return from + motion * maxf(r[0] - 0.02, 0.0)

## Step the chase view: D-pad up / "=" closer, D-pad down / "-" higher.
## Raw D-pad buttons only — ui_up/ui_down also fire from the left stick (steering).
func _unhandled_input(e: InputEvent) -> void:
	if get_tree().paused or get_viewport().gui_get_focus_owner() != null:
		return
	var step := 0
	if e is InputEventJoypadButton and e.pressed:
		if e.button_index == JOY_BUTTON_DPAD_UP:
			step = -1
		elif e.button_index == JOY_BUTTON_DPAD_DOWN:
			step = 1
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_EQUAL or e.keycode == KEY_KP_ADD:
			step = -1
		elif e.keycode == KEY_MINUS or e.keycode == KEY_KP_SUBTRACT:
			step = 1
	if step != 0:
		cam_view = clampi(cam_view + step, 0, CAM_VIEWS.size() - 1)
		get_viewport().set_input_as_handled()

func _update_camera(delta: float) -> void:
	if _camera == null:
		return
	# ease toward the picked view (no snap)
	var cv : Array = CAM_VIEWS[cam_view]
	var ck : float = clampf(5.0 * delta, 0.0, 1.0)
	cam_dist      = lerpf(cam_dist,      cv[0], ck)
	cam_height    = lerpf(cam_height,    cv[1], ck)
	cam_lookahead = lerpf(cam_lookahead, cv[2], ck)
	cam_look_y    = lerpf(cam_look_y,    cv[3], ck)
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
	var dist   : float = cam_dist * (1.0 - 0.5 * speed_t) + (3.0 if airborne else 0.0)
	var height : float = cam_height - (1.6 if airborne else 0.0)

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
	_camera.global_position = _cam_unblock(_camera.global_position)
	var look : Vector3 = global_position + look_dir * cam_lookahead + Vector3.UP * cam_look_y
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
	var squat : float = _load_sag()   # sags under load

	# collision: box that starts ABOVE the clearance line, so curbs/bumps under the
	# clearance pass beneath it (the wheel rays climb them) and only real walls block.
	var clearance : float = rh + CLEAR_EXTRA
	var col_h : float = maxf(ht - clearance, 0.4)
	# three boxes like a real car's approach / departure angles: the cabin box between the axles sits at the
	# clearance line, the nose and tail overhangs sit APPROACH_LIFT higher — they still hit walls, trees and
	# kerbs, but no longer catch the crease where a steep bank meets flat ground (that lifted the car)
	var mid_l : float = minf(wb + 0.5, l)
	var over_l : float = maxf((l - mid_l) * 0.5, 0.05)
	_cols = []
	for part in [[0.0, mid_l, clearance], [-(mid_l + over_l) * 0.5, over_l, clearance + APPROACH_LIFT], [(mid_l + over_l) * 0.5, over_l, clearance + APPROACH_LIFT]]:
		var bottom : float = part[2]
		var hh : float = maxf(ht - bottom, 0.3)
		var col = CollisionShape3D.new()
		var box = BoxShape3D.new()
		box.size = Vector3(w, hh, part[1])
		col.shape = box
		col.position = Vector3(0, bottom + hh / 2.0, part[0])
		add_child(col)
		_cols.append({"node": col, "pos0": col.position})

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
	_paint_parts = {}
	_collect_paint(inst, v.paint_slots, false)
	_windows = CarWindows.new()
	_windows.setup(inst)
	_lights = CarLights.new()
	add_child(_lights)
	_lights.setup(inst, _body, _mesh_aabb)
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr != null:
		apply_paint(dr.car_paint.get(v.display_name, {}))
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
		# sort in the CAR's own frame (front = -Z, left = -X). Sorting by WORLD z picked one side's pair as the
		# "fronts" whenever the car spawned facing sideways — the left front + left rear steered.
		wheels.sort_custom(func(a, b): return to_local(a.global_position).z < to_local(b.global_position).z)
		var fronts : Array = [wheels[0], wheels[1]]
		fronts.sort_custom(func(a, b): return to_local(a.global_position).x < to_local(b.global_position).x)
		_wheel_fl = _make_steer_pivot(fronts[0])
		_wheel_fr = _make_steer_pivot(fronts[1])
		# every wheel also rolls (fronts spin inside their steer pivots)
		_spin_wheels = []
		for wn in wheels:
			_register_spin_wheel(wn, sc)
		_tyres = []
		for wn in wheels:
			var holder : Node3D = wn.get_parent() if (wn.get_parent() == _wheel_fl or wn.get_parent() == _wheel_fr) else wn
			var tr : float = 0.3
			for sw in _spin_wheels:
				if sw["node"] == wn: tr = float(sw["r"])
			_tyres.append({"node": holder, "r": tr, "p0": to_local(holder.global_position) + Vector3(0.0, rh - _body.position.y, 0.0)})   # tyres do not sag with the load — the body does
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

## Find every surface the player can repaint (the vehicle's paint_slots) and keep its factory material.
func _collect_paint(node: Node, slots: Array, on_wheel: bool) -> void:
	on_wheel = on_wheel or String(node.name).begins_with("Wheel") or String(node.name).begins_with("Spare")   # a spare matches the set
	if node is MeshInstance3D and node.mesh != null:
		for s in node.mesh.get_surface_count():
			var src: Material = node.mesh.surface_get_material(s)
			for slot in slots:
				if src != null and src.resource_name == slot[2] and (on_wheel or not slot[0].begins_with("wheel")):
					if not _paint_parts.has(slot[0]):
						_paint_parts[slot[0]] = []
					_paint_parts[slot[0]].append({ "mesh": node, "surface": s, "factory": node.get_surface_override_material(s) })
	for c in node.get_children():
		_collect_paint(c, slots, on_wheel)

## The finishes a player can choose (id -> name). None chosen = as it left the factory.
const FINISHES := { "matte": "Matte", "satin": "Satin", "gloss": "Gloss", "metallic": "Metallic",
	"chrome": "Chrome", "toon": "Cartoon" }

## How shiny each finish is: [metallic, roughness, clear coat, clear coat roughness, highlight strength].
const FINISH_LOOK := {
	"matte":    [0.0,  0.95, 0.0,  0.0,  0.15],
	"satin":    [0.0,  0.55, 0.35, 0.45, 0.5],
	"gloss":    [0.0,  0.25, 0.6,  0.05, 0.4],
	"metallic": [0.55, 0.25, 1.0,  0.05, 0.5],
	"chrome":   [0.0,  0.6,  0.0,  0.0,  0.5],
	"toon":     [0.0,  0.6,  0.0,  0.0,  0.5],
}

static func set_finish(m: StandardMaterial3D, finish: String) -> void:
	var look: Array = FINISH_LOOK[finish]
	var toon: bool = finish == "toon"
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON if toon else BaseMaterial3D.DIFFUSE_BURLEY
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON if toon else BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.metallic = look[0]
	m.roughness = look[1]
	m.clearcoat_enabled = look[2] > 0.0
	m.clearcoat = look[2]
	m.clearcoat_roughness = look[3]
	m.metallic_specular = look[4]

## The game's skies are too plain for shiny paint to show, so gloss, metallic and chrome carry their
## own reflection, drawn over the paint. It is lit like everything else, so it dims at night.
const SHINE_CODE := """
shader_type spatial;
render_mode %s, depth_draw_never, diffuse_lambert, specular_disabled;
uniform vec3 tint : source_color = vec3(1.0);
uniform float streak = 0.0;
uniform float flake = 0.0;
varying vec3 spot;
void vertex() {
	spot = VERTEX;
}
void fragment() {
	vec3 r = normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz);
	float wave = r.y + 0.05 * sin(atan(r.x, r.z) * 3.0);     // hills on the horizon, so it slides as the car turns
	%s
	ROUGHNESS = 1.0;
}
"""
const SHINE_STREAKS := """
	float slant = fract((wave + r.x * 0.35) * 2.2);           // a wide streak and a thin one, over and over
	float lamp = smoothstep(0.30, 0.32, slant) * (1.0 - smoothstep(0.42, 0.44, slant))
			+ smoothstep(0.48, 0.49, slant) * (1.0 - smoothstep(0.52, 0.53, slant));
	lamp *= smoothstep(0.02, 0.10, wave);                    // only on what faces the sky
	float line = smoothstep(-0.30, -0.28, wave) * (1.0 - smoothstep(-0.22, -0.20, wave));
	vec3 cell = floor(spot * 90.0);
	float speck = fract(sin(dot(cell, vec3(12.99, 78.23, 37.72))) * 43758.55);
	float glint = pow(max(0.0, sin(speck * 40.0 + r.x * 9.0 + r.y * 7.0)), 4.0) * step(0.72, speck);
	ALBEDO = vec3(max(lamp, line * 0.7) * streak) + mix(tint, vec3(1.0), 0.5) * glint * flake;
	ALPHA = 1.0;
"""
const SHINE_MIRROR := """
	float sky = mix(1.25, 0.55, smoothstep(0.0, 0.75, wave));
	float ground = mix(0.22, 0.95, smoothstep(0.0, 0.55, -wave));
	float mirror = mix(ground, sky, smoothstep(-0.015, 0.015, wave));
	float glare = smoothstep(0.0, 0.02, wave) * (1.0 - smoothstep(0.10, 0.22, wave));
	ALBEDO = mix(tint, vec3(1.0), 0.12) * mirror + vec3(0.35) * glare;
	ALPHA = 1.0;
"""
static var _shine_shaders := {}

## The reflection layer for a finish painted `color`, or null for the ones that don't shine.
static func _shine(finish: String, color: Color) -> ShaderMaterial:
	if not finish in ["gloss", "metallic", "chrome"]:
		return null
	var mirror: bool = finish == "chrome"
	if not _shine_shaders.has(mirror):
		var sh := Shader.new()
		sh.code = SHINE_CODE % (["blend_mix", SHINE_MIRROR] if mirror else ["blend_add", SHINE_STREAKS])
		_shine_shaders[mirror] = sh
	var m := ShaderMaterial.new()
	m.shader = _shine_shaders[mirror]
	m.render_priority = -1               # before the glass
	m.set_shader_parameter("tint", color)
	m.set_shader_parameter("streak", 0.32 if finish == "gloss" else 0.08)
	m.set_shader_parameter("flake", 0.5 if finish == "metallic" else 0.0)
	return m

## Which finish a paint slot uses: the wheels have their own, the bodywork shares one.
static func finish_key(slot: String) -> String:
	return "wheel_finish" if slot.begins_with("wheel") else "finish"

## Paint the car: { slot: "#rrggbb", "finish": id, "wheel_finish": id }, and its lights:
## { "headlight": "#rrggbb", "underglow": "#rrggbb" }, and its windows (see car_windows.gd). Anything that isn't in there keeps its factory look.
func apply_paint(colors: Dictionary) -> void:
	if _lights != null:
		_lights.dull()
	for slot in _paint_parts:
		var finish: String = str(colors.get(finish_key(slot), ""))
		var painted := {}                    # one new material per factory one
		for part in _paint_parts[slot]:
			var mat: StandardMaterial3D = part["factory"]
			if colors.has(slot) or FINISHES.has(finish):
				if not painted.has(mat):
					var m: StandardMaterial3D = mat.duplicate()
					m.albedo_color = Color.from_string(str(colors.get(slot, "")), mat.albedo_color)
					if FINISHES.has(finish):
						set_finish(m, finish)
						m.next_pass = _shine(finish, m.albedo_color)
					elif m.metallic > 0.9:   # chrome only mirrors the sky: tone it down so the colour shows
						m.metallic = 0.4
						m.roughness = 0.3
					painted[mat] = m
				mat = painted[mat]
			part["mesh"].set_surface_override_material(part["surface"], mat)
	if _windows != null:
		_windows.apply(colors)
	if _lights != null:
		_lights.apply(colors)                # after the paint: shiny parts reflect the headlights

## The colour a slot left the factory with.
func factory_color(slot: String) -> Color:
	return _paint_parts[slot][0]["factory"].albedo_color if _paint_parts.has(slot) else Color.WHITE

## Toon look for Blender-toon models (e.g. the Scoobaru STu): cel-banded paint,
## flat ink for the outline hulls/panel lines, flat bright lamps + window shine,
## and real mirror chrome. glTF colours are already sRGB here (no extra conversion).
func _toon_material(m: BaseMaterial3D, nm: String, finish: String = "") -> StandardMaterial3D:
	var t : StandardMaterial3D = m.duplicate()
	var n : String = nm.to_lower()
	var gloss : bool = finish == "gloss"
	var satin : bool = finish == "satin" or gloss       # gloss = satin's glass/shine handling + a shiny metallic paint
	var real_glass : bool = satin or finish == "glass"  # "glass" = keep the cel-shaded TOON paint, but real see-through windows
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
		set_finish(t, "metallic")
	elif satin and n.contains("paint"):
		# real satin paint: smooth (non-banded) shading, fairly rough base, soft low clear coat
		set_finish(t, "satin")
	elif real_glass and n.contains("glass_shine"):
		t.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # streaks sit behind the pane (moved in the export)
		t.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		t.albedo_color = Color(t.albedo_color.r, t.albedo_color.g, t.albedo_color.b, 0.55)
	elif real_glass and n.contains("glass"):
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
var _cargo_holders : Array = []       # one Node3D per render_cargo() call (clear_cargo frees them)

## Remove the drawn cargo (before re-drawing a pallet that changed — a delivery took beer off it).
func clear_cargo() -> void:
	for h in _cargo_holders:
		if is_instance_valid(h):
			h.queue_free()
	_cargo_holders.clear()
	_rattle.clear()

func render_cargo(stack, brands: Dictionary = {}, slot: int = 0) -> void:
	if _body == null or stack == null:
		return
	_layout_pallets()
	var cz : float = _slot_z(slot)
	var holder := Node3D.new()
	_body.add_child(holder)
	_cargo_holders.append(holder)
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
		var ih : float = stack.item_height(it) * _IN2M
		var bottom_y : float = _bed_y + it.z * _IN2M
		# each piece hangs off a pivot at its BASE so the rattle can rock it in place
		var pivot := Node3D.new()
		pivot.position = Vector3(lx, bottom_y, lz)
		holder.add_child(pivot)
		var piece : Node3D
		if s.shape == "circle":
			piece = _CARGO_LOOK.make_keg(s.radius_in() * _IN2M, s.height_in * _IN2M, base_col, "tint",
				{"texture": blogo_tex, "symbol": blogo, "color": blogo_col})
			if it.orient != "up":
				# deck X→world Z, so a keg lying along deck X lies along Z (rotate about X)
				piece.rotation = Vector3(deg_to_rad(90), 0, 0)
				if it.side_rot90:
					piece.rotation = Vector3(0, 0, deg_to_rad(90))
		else:
			var e = stack.fp_ext(it)
			# deck Y → world X, deck X → world Z
			piece = _CARGO_LOOK.make_case(Vector3(e.y * 2.0 * _IN2M, s.height_in * _IN2M, e.x * 2.0 * _IN2M), base_col)
			piece.rotation.y = deg_to_rad(randf_range(-1.2, 1.2))   # hand-stacked, not laser-aligned
		piece.position.y = ih * 0.5
		pivot.add_child(piece)
		_rattle_add(pivot, it.z * _IN2M + ih)
		var ly : float = ih * 0.5
		lx = 0.0
		lz = 0.0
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
				pivot.add_child(lq)
			elif blogo != "":
				var lg := Label3D.new()      # fallback: symbol billboard
				lg.text = blogo
				lg.modulate = blogo_col
				lg.font_size = 64
				lg.pixel_size = 0.0016
				lg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				lg.position = Vector3(lx, logo_y, lz)
				pivot.add_child(lg)


# ── Cargo rattle: pieces shake and rock under G-forces, but NEVER fall ────────
# Purely visual. Each piece is a damped spring around its packed spot, pushed by the
# body's acceleration (inertia lags it: brake → slides forward, turn → leans out)
# plus a fast chatter that grows with G and road jolts. Offsets are hard-clamped to a
# few mm / degrees so nothing ever leaves the stack.
const RATTLE_SHIFT_MAX : float = 0.010    # m — horizontal slide in place
const RATTLE_HOP_MAX   : float = 0.006    # m — jolt lift (never below the packed spot)
const RATTLE_TILT_MAX  : float = 0.045    # rad (~2.6°) — rock on its base
const RATTLE_SHIFT_K   : float = 0.0011   # m of slide per m/s² (×height factor)
const RATTLE_TILT_K    : float = 0.0045   # rad of rock per m/s²
const RATTLE_CHATTER_K : float = 0.00035  # m of chatter per m/s² of total jolt
const RATTLE_STIFF     : float = 260.0
const RATTLE_DAMP      : float = 11.0
const _CARGO_LOOK := preload("res://scripts/logistics/cargo_look.gd")
var _rattle : Array = []                  # [{node, base, h, k, off, vel, tilt, tvel, ph}]
var _rattle_prev_v : Vector3 = Vector3.ZERO
var _rattle_acc : Vector3 = Vector3.ZERO  # smoothed body-local accel (m/s²)
var _rattle_prev_sv : float = 0.0
var _rattle_t : float = 0.0

func _rattle_add(pivot: Node3D, top_m: float) -> void:
	_rattle.append({
		"node": pivot, "base": pivot.position,
		"h": clampf(0.5 + top_m / 0.9, 0.5, 2.0),           # higher in the stack = more sway
		"k": randf_range(0.8, 1.25),                          # each piece its own spring → not in lockstep
		"off": Vector3.ZERO, "vel": Vector3.ZERO,
		"tilt": Vector2.ZERO, "tvel": Vector2.ZERO,
		"ph": randf() * TAU,
	})

func _update_cargo_rattle(delta: float) -> void:
	if _rattle.is_empty() or _body == null or delta <= 0.0:
		_rattle_prev_v = velocity
		return
	# body-local acceleration: X = right, Y = up, Z = back
	var a_w : Vector3 = (velocity - _rattle_prev_v) / delta
	_rattle_prev_v = velocity
	var a_l : Vector3 = (_body.global_basis.inverse() * a_w).limit_length(40.0)
	_rattle_acc = _rattle_acc.lerp(a_l, clampf(14.0 * delta, 0.0, 1.0))
	# road jolts from the springs (suspension velocity change)
	var jolt : float = absf(_susp_vel - _rattle_prev_sv) / delta
	_rattle_prev_sv = _susp_vel
	var g_mag : float = Vector2(_rattle_acc.x, _rattle_acc.z).length()
	var chatter_amp : float = RATTLE_CHATTER_K * (g_mag + minf(jolt, 60.0) * 0.5 + _land_shake * 30.0)
	_rattle_t += delta
	var gone : Array = []
	for r in _rattle:
		var n = r["node"]
		if not is_instance_valid(n):
			gone.append(r)
			continue
		var hf : float = r["h"]
		var k : float = r["k"]
		var ph : float = r["ph"]
		# inertia: the load lags the body → offset opposite the acceleration
		var tgt := Vector3(-_rattle_acc.x, 0.0, -_rattle_acc.z) * RATTLE_SHIFT_K * hf
		var chat := Vector3(sin(_rattle_t * 71.0 * k + ph), 0.0, sin(_rattle_t * 63.0 * k + ph * 1.7)) * chatter_amp * hf
		var off : Vector3 = r["off"]
		var vel : Vector3 = r["vel"]
		vel += (RATTLE_STIFF * k * (tgt + chat - off) - RATTLE_DAMP * vel) * delta
		off += vel * delta
		off.x = clampf(off.x, -RATTLE_SHIFT_MAX, RATTLE_SHIFT_MAX)
		off.z = clampf(off.z, -RATTLE_SHIFT_MAX, RATTLE_SHIFT_MAX)
		# hop: only ever UP off its spot, from jolts / chatter
		off.y = clampf(absf(sin(_rattle_t * 39.0 * k + ph)) * chatter_amp * 0.8, 0.0, RATTLE_HOP_MAX)
		r["off"] = off
		r["vel"] = vel
		# rock on the base: braking (accel +Z) tips the top forward, turning tips it to the outside
		var tilt : Vector2 = r["tilt"]
		var tvel : Vector2 = r["tvel"]
		var ttgt := Vector2(-_rattle_acc.z, _rattle_acc.x) * RATTLE_TILT_K * hf
		ttgt += Vector2(sin(_rattle_t * 47.0 * k + ph), cos(_rattle_t * 53.0 * k + ph)) * chatter_amp * 3.0
		tvel += (RATTLE_STIFF * 0.6 * k * (ttgt - tilt) - RATTLE_DAMP * 0.8 * tvel) * delta
		tilt += tvel * delta
		tilt.x = clampf(tilt.x, -RATTLE_TILT_MAX, RATTLE_TILT_MAX)
		tilt.y = clampf(tilt.y, -RATTLE_TILT_MAX, RATTLE_TILT_MAX)
		r["tilt"] = tilt
		r["tvel"] = tvel
		n.position = (r["base"] as Vector3) + off
		n.rotation = Vector3(tilt.x, 0.0, tilt.y)
	for r in gone:
		_rattle.erase(r)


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
		sm.radial_segments = 10          # a puff the size of a fist: the default ball is 4,000 triangles, times every puff
		sm.rings = 5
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
