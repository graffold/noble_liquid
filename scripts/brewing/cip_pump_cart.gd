# cip_pump_cart.gd — the portable CIP pump, a wheeled stainless cart in the brewery.
# ─────────────────────────────────────────────────────────────────────────────
# Look (from the user's reference photo of a hand-truck sanitary pump):
#   • tubular stainless frame — two big rubber wheels at the back, handle rising
#     up/back to about the player's BELLY (cart ≈ 32 px tall vs the ~56 px player)
#   • flat base plate carrying a horizontal stainless motor (yellow arrow decal)
#     and a centrifugal pump head with tri-clamp inlet (front) + outlet (top)
#   • white speed-control box on the handle (dial + buttons + status light),
#     black power cord coiled around the handle, grey conduit down to the motor
#   • bent-tube front feet
#
# It's a movable fixture (FixtureMover "CipPump": E → Use / Move / Close).
# A CIP can only start on a tank the pump is wheeled up to (within HOSE_REACH)
# and only one tank at a time — see CipSupplies.can_cip. While it's hooked to a
# tank (any CIP stage, incl. waiting for rinse) it can't be moved; the tank's
# CipTankFx draws the hoses from the tank to this cart's ports.
extends Node2D
class_name CipPumpCart

## Max distance (px) from a tank's floor footprint edge to the pump.
const HOSE_REACH: float = 130.0
## Drawing scale. The art is authored ~34 px tall. Sized to the NEWER characters
## (AI-turnaround sheets, CharacterSheets.TARGET_H = 60 px, real proportions):
## their belly sits ~28 px off the floor → K = 0.82. (The old chibi brewer's belly
## is lower, ~23 px, because of the big head — don't size to that.)
## User then asked for it BIGGER so players can spot it → K = 1.15 (~39 px).
## Ports, footprint and the E-zone all scale from K.
const K: float = 1.15

const STEEL      := Color(0.80, 0.82, 0.85)
const STEEL_DARK := Color(0.52, 0.55, 0.59)
const STEEL_HI   := Color(0.97, 0.98, 1.0)
const TIRE       := Color(0.10, 0.10, 0.11)
const BOX        := Color(0.95, 0.95, 0.93)

var _t: float = 0.0

func _ready() -> void:
	add_to_group("cip_pump")
	add_to_group("pumps")
	add_to_group("movable_fixtures")
	_build_children()

func _build_children() -> void:
	# Invisible footprint rect — VesselMoveManager's ghost + placement checks use it.
	if get_node_or_null("Visual") == null:
		var v := ColorRect.new()
		v.name = "Visual"
		v.position = Vector2(-16, -10) * K
		v.size = Vector2(32, 12) * K
		v.color = Color(1, 1, 1, 0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(v)
	if get_node_or_null("PumpInteraction") == null:
		var a := Area2D.new()
		a.name = "PumpInteraction"
		a.set_script(load("res://scripts/brewing/cip_pump_interaction.gd"))
		var cs := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = Vector2(70, 50) * maxf(K, 1.0)
		cs.shape = sh
		cs.position = Vector2(0, -12) * K
		a.add_child(cs)
		add_child(a)

## +1 = pump front (volute/inlet) faces right, -1 = faces left. Turns to face the
## tank it's hooked to; keeps its last facing when free.
var _face: float = 1.0

# ── Walking it around (push mode) ────────────────────────────────────────────
# E on the cart grabs the handle; the cart then ROLLS along in front of the
# player as they walk (a bit slower, wheels turning). E again parks it where it
# stands and the spot is saved. Not like the tank ghost-move — you walk it there.
const PUSH_SPEED := 0.80          # player walk speed multiplier while pushing
const PUSH_AHEAD := 30.0          # cart sits this far in front of the player
const PUSH_FOLLOW := 14.0         # how snappily it rolls to its spot (higher = tighter)

var pushed_by: Node2D = null
var _roll: float = 0.0            # wheel angle from distance rolled
var _push_dir: Vector2 = Vector2.DOWN

func is_pushed() -> bool:
	return pushed_by != null and is_instance_valid(pushed_by)

## Grab the handle. Returns "" on success, else why not.
func start_push(player: Node2D) -> String:
	var why := move_block_reason()
	if why != "":
		return why
	if player == null:
		return "No player."
	pushed_by = player
	if "speed_modifier" in player:
		player.speed_modifier = PUSH_SPEED
	var to_cart := global_position - player.global_position
	_push_dir = to_cart.normalized() if to_cart.length() > 1.0 else Vector2.DOWN
	return ""

## Let go — the cart stays where it is and the spot is remembered.
func stop_push() -> void:
	if pushed_by != null and is_instance_valid(pushed_by) and "speed_modifier" in pushed_by:
		pushed_by.speed_modifier = 1.0
	pushed_by = null
	var fm = get_node_or_null("/root/FixtureMover")
	if fm and fm.has_method("_on_vessel_moved"):
		fm._on_vessel_moved(self)        # persist the parked spot (same store as other fixtures)

func _exit_tree() -> void:
	if is_pushed() and "speed_modifier" in pushed_by:
		pushed_by.speed_modifier = 1.0

func _physics_process(delta: float) -> void:
	if not is_pushed():
		return
	var pm = get_node_or_null("/root/PlayerMover")
	var dir: Vector2 = _push_dir
	if pm != null and pm.get("last_facing") is Vector2 and (pm.last_facing as Vector2).length() > 0.1:
		dir = (pm.last_facing as Vector2).normalized()
	_push_dir = dir
	var target: Vector2 = pushed_by.global_position + dir * PUSH_AHEAD + Vector2(0, 8)
	var before := global_position
	global_position = global_position.lerp(target, clampf(PUSH_FOLLOW * delta, 0.0, 1.0))
	var moved := global_position - before
	_roll += moved.length() / (4.6 * K)            # wheel radius in px
	if absf(moved.x) > 0.05:
		_face = signf(moved.x)                    # pump end leads the way

func _process(delta: float) -> void:
	_t += delta
	var tk = bound_tank()
	if tk != null:
		var target: Vector2 = tk.global_position
		var g := CipArm.geometry(tk)
		if bool(g["valid"]):
			target = tk.to_global(g["port"])
		var dx: float = target.x - global_position.x
		if absf(dx) > 2.0:
			_face = signf(dx)
	queue_redraw()

## The tank node this pump is hooked to (null = free / not in this scene).
func bound_tank() -> Node2D:
	var id := bound_tank_id()
	if id < 0 or get_tree() == null:
		return null
	for grp in ["fermentor_tanks", "bright_tanks"]:
		for t in get_tree().get_nodes_in_group(grp):
			if CipSupplies.reg_id(t) == id:
				return t
	return null

func facing() -> float:
	return _face

# ── state ────────────────────────────────────────────────────────────────────
## tank_id this pump is hooked to (-1 = free). One pump = one tank at a time.
func bound_tank_id() -> int:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs == null or not (cs.active_cips is Dictionary) or cs.active_cips.is_empty():
		return -1
	var ids: Array = cs.active_cips.keys().filter(func(id): return int(cs.active_cips[id].get("path", 0)) == 0)   # the rest are on pathways
	ids.sort()
	return int(ids[0]) if not ids.is_empty() else -1

## PumpState id + service menu (seal / gaskets).
func pump_id() -> String:
	return "cip_pump"

## In use = hooked to a tank (any CIP stage, incl. waiting for a rinse).
func pump_in_use() -> bool:
	return bound_tank_id() >= 0

func open_pump_service() -> void:
	PumpServiceMenu.open(pump_id(), Callable(self, "pump_in_use"))

func is_running() -> bool:
	var cs = get_node_or_null("/root/CipSupplies")
	var id := bound_tank_id()
	if cs == null or id < 0:
		return false
	var ph: String = String(cs.active_cips[id].get("phase", ""))
	return ph == "caustic_running" or ph == "sani_running"

func bound_tank_name() -> String:
	var cs = get_node_or_null("/root/CipSupplies")
	var id := bound_tank_id()
	if cs == null or id < 0:
		return ""
	return String(cs.active_cips[id].get("name", "FV %d" % id))

## Empty string = may be moved; else the reason it can't.
func move_block_reason() -> String:
	if bound_tank_id() >= 0:
		return "The CIP pump is hooked up to %s — finish that CIP first." % bound_tank_name()
	return ""

## Is `tank` within hose reach of this cart?
func in_reach_of(tank: Node2D) -> bool:
	if tank == null:
		return false
	var feet_y: float = float(tank.get("_feet_local_y")) if tank.get("_feet_local_y") != null else 0.0
	var feet: Vector2 = tank.to_global(Vector2(0, feet_y))
	var radius: float = 30.0
	var v := tank.get_node_or_null("Visual") as Control
	if v:
		radius = v.size.x * 0.5
	return global_position.distance_to(feet) <= radius + HOSE_REACH

## Hose ports in GLOBAL coords (for the tank's hose drawing).
func outlet_global() -> Vector2:
	return to_global(_art_to_local(Vector2(10, -19) + _shake()))

func inlet_global() -> Vector2:
	return to_global(_art_to_local(Vector2(13.5, -10.5) + _shake()))

## Art units → node-local (scale + mirror for facing).
func _art_to_local(p: Vector2) -> Vector2:
	return Vector2(p.x * K * _face, p.y * K)

func _shake() -> Vector2:
	if not is_running():
		return Vector2.ZERO
	return Vector2(sin(_t * 70.0), cos(_t * 53.0)) * 0.45

# ── drawing (origin = floor contact, centre of the cart) ─────────────────────
func _draw() -> void:
	var running := is_running()
	var s := _shake()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(K * _face, K))   # belly-high cart, front toward its tank
	# floor shadow
	draw_colored_polygon(_ellipse(Vector2(1, 0), 17.0, 3.2), Color(0, 0, 0, 0.22))

	# ── back (far-side) frame tubes, darker for depth ──
	_tube([Vector2(-6.5, -5), Vector2(-9.5, -31.5)], STEEL_DARK, 1.6)
	_tube([Vector2(-6.5, -5), Vector2(9, -5.5), Vector2(12, -2), Vector2(12.5, -0.3)], STEEL_DARK, 1.5)
	# far wheel
	draw_circle(Vector2(-6, -4.2), 4.3, TIRE.lightened(0.05))

	# ── base plate ──
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -7.5), Vector2(10, -7.5), Vector2(12.5, -5.5), Vector2(-5, -5.5)]), STEEL)
	draw_line(Vector2(-5, -5.5), Vector2(12.5, -5.5), STEEL_DARK, 0.8)

	# ── motor (horizontal stainless can) + pump head ──
	var m0 := Vector2(-3.5, -13.5) + s
	draw_rect(Rect2(m0, Vector2(10.5, 6.2)), STEEL)
	draw_rect(Rect2(m0 + Vector2(0, 0.8), Vector2(10.5, 1.3)), STEEL_HI)     # highlight
	draw_rect(Rect2(m0 + Vector2(0, 4.6), Vector2(10.5, 1.6)), STEEL_DARK)   # underside
	draw_colored_polygon(_ellipse(m0 + Vector2(0, 3.1), 1.2, 3.1), STEEL_DARK)  # back cap
	draw_colored_polygon(PackedVector2Array([m0 + Vector2(5, 1.6), m0 + Vector2(7.5, 1.6), m0 + Vector2(8.3, 2.4), m0 + Vector2(7.5, 3.2), m0 + Vector2(5, 3.2)]), Color(1.0, 0.85, 0.1))  # yellow arrow decal
	draw_line(m0 + Vector2(5.4, 2.4), m0 + Vector2(7.6, 2.4), Color(0.1, 0.1, 0.1), 0.6)
	# motor feet on the plate
	draw_rect(Rect2(m0 + Vector2(1, 6.2), Vector2(2, 0.8)), STEEL_DARK)
	draw_rect(Rect2(m0 + Vector2(6.5, 6.2), Vector2(2, 0.8)), STEEL_DARK)
	# adapter / clamp band
	draw_rect(Rect2(m0 + Vector2(10.5, 0.6), Vector2(1.4, 5.0)), STEEL_DARK)
	# volute
	var vc := Vector2(10.5, -10.2) + s
	draw_circle(vc, 4.2, STEEL)
	draw_arc(vc, 4.2, PI * 0.9, PI * 1.9, 14, STEEL_HI, 0.9)
	draw_arc(vc, 4.2, -0.2, PI * 0.8, 14, STEEL_DARK, 0.8)
	# front inlet (tri-clamp ferrule, faces us)
	draw_circle(Vector2(13.5, -10.5) + s, 1.9, STEEL_HI)
	draw_circle(Vector2(13.5, -10.5) + s, 1.0, Color(0.25, 0.27, 0.3))
	# top outlet: short elbow up + flange
	draw_line(Vector2(10, -14) + s, Vector2(10, -18.3) + s, STEEL, 2.4)
	draw_colored_polygon(_ellipse(Vector2(10, -18.6) + s, 2.0, 0.8), STEEL_HI)

	# ── near frame: upright tube from axle to handle + front foot ──
	_tube([Vector2(-5, -4.5), Vector2(-8, -31)], STEEL, 1.8)
	_tube([Vector2(-8, -31), Vector2(-8.6, -33.2), Vector2(-6.4, -34), Vector2(-9.6, -33.6)], STEEL, 1.6)  # rounded top loop
	_tube([Vector2(-5, -5.5), Vector2(9.5, -5.8), Vector2(13, -2.2), Vector2(13.6, 0)], STEEL, 1.6)          # bent front foot
	draw_line(Vector2(-7.6, -30), Vector2(-5.4, -6), STEEL_HI, 0.5)

	# ── coiled black power cord around the handle (behind the box) ──
	for k in range(3):
		draw_arc(Vector2(-8.5, -24 + k * 0.6), 5.2 - k * 0.4, 0.0, TAU, 20, TIRE, 0.9)
	# dangling plug
	draw_polyline(_bez(Vector2(-4, -21), Vector2(0, -18), Vector2(1, -15), Vector2(1.5, -16.5)), TIRE, 0.9)
	draw_rect(Rect2(Vector2(0.8, -17.5), Vector2(1.6, 1.6)), Color(0.2, 0.2, 0.22))

	# ── speed-control box on the handle ──
	var b0 := Vector2(-13, -31)
	draw_colored_polygon(PackedVector2Array([b0, b0 + Vector2(8.5, 0.6), b0 + Vector2(8.5, 9.2), b0 + Vector2(0, 8.8)]), BOX)
	draw_colored_polygon(PackedVector2Array([b0 + Vector2(8.5, 0.6), b0 + Vector2(9.6, 1.4), b0 + Vector2(9.6, 9.6), b0 + Vector2(8.5, 9.2)]), Color(0.78, 0.78, 0.76))
	draw_circle(b0 + Vector2(4.3, 3.0), 1.3, Color(0.12, 0.12, 0.12))              # speed dial
	draw_line(b0 + Vector2(4.3, 3.0), b0 + Vector2(4.3, 3.0) + Vector2(cos(_t * 2.0 if running else -0.8), sin(_t * 2.0 if running else -0.8)) * 1.0, BOX, 0.4)
	for bx in [2.2, 4.3, 6.4]:
		draw_circle(b0 + Vector2(bx, 6.0), 0.55, Color(0.15, 0.15, 0.15))          # buttons
	draw_rect(Rect2(b0 + Vector2(0.8, 7.6), Vector2(2.2, 0.6)), Color(0.15, 0.4, 0.8))  # badge
	var light := Color(0.3, 1.0, 0.4) if running else (Color(1.0, 0.75, 0.25) if bound_tank_id() >= 0 else Color(0.35, 0.35, 0.35))
	var blink := 1.0 if running else (0.4 + 0.6 * absf(sin(_t * 2.5)) if bound_tank_id() >= 0 else 1.0)
	draw_circle(b0 + Vector2(7.4, 1.6), 0.6, Color(light, blink))
	# grey conduit + black cord from the box down to the motor
	draw_polyline(_bez(b0 + Vector2(3.0, 9.0), b0 + Vector2(4, 13), m0 + Vector2(-1, -2), m0 + Vector2(0.5, 1.5)), Color(0.72, 0.72, 0.70), 1.2)
	draw_polyline(_bez(b0 + Vector2(6.0, 9.2), b0 + Vector2(9, 12), Vector2(-6, -18), Vector2(-10.5, -21)), TIRE, 0.8)

	# ── near wheel (in front of everything at the back) ──
	draw_circle(Vector2(-4.5, -4.5), 4.6, TIRE)
	draw_arc(Vector2(-4.5, -4.5), 3.6, 0.0, TAU, 18, Color(0.2, 0.2, 0.22), 0.7)  # tread line
	# rim spokes — spin as the cart rolls
	for sp in range(3):
		var a := _roll * _face + TAU * float(sp) / 3.0
		draw_line(Vector2(-4.5, -4.5), Vector2(-4.5, -4.5) + Vector2(cos(a), sin(a)) * 3.2, Color(0.32, 0.33, 0.36), 0.7)
	draw_circle(Vector2(-4.5, -4.5), 1.6, STEEL)
	draw_circle(Vector2(-4.5, -4.5), 0.6, STEEL_DARK)

func _tube(pts: Array, col: Color, w: float) -> void:
	draw_polyline(PackedVector2Array(pts), col, w, true)

static func _ellipse(c: Vector2, rx: float, ry: float, steps: int = 18) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(steps):
		var a := TAU * float(i) / float(steps)
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return out

static func _bez(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int = 10) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var u := 1.0 - t
		out.append(p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t)
	return out
