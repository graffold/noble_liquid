# hose_rope.gd — a tiny verlet "rope" so CIP hoses hang like real hoses.
# ─────────────────────────────────────────────────────────────────────────────
# A hose has a fixed LENGTH (a bit longer than the gap, so it has slack), weight
# (gravity), some stiffness (it doesn't kink — bending is smoothed) and it lies
# on the FLOOR where it touches down (with friction so it doesn't slide). Both
# ends are clamped to their fittings AND leave them in the fitting's direction
# (e.g. straight down out of a valve spout, straight up out of the pump's top
# outlet) — that's what gives the natural droop-then-curve shape.
extends RefCounted
class_name HoseRope

const N := 26                 # points along the hose
const GRAVITY := 900.0        # px/s²
const DAMP := 0.93            # velocity kept per step (air drag)
const ITER := 24              # constraint passes per step
const STIFF := 0.30           # bending resistance (0 = rope, higher = stiffer hose)
const STEP := 1.0 / 60.0      # fixed sim step (frame-rate independent)
const EXIT_POINTS := 2        # points held straight out of each fitting

var pts: PackedVector2Array = PackedVector2Array()
var _prev: PackedVector2Array = PackedVector2Array()
var length: float = 0.0
var slack: float = 1.2        # length = gap × slack + extra
var extra: float = 16.0
var _accum: float = 0.0

func _init(slack_mult: float = 1.2, extra_px: float = 16.0) -> void:
	slack = slack_mult
	extra = extra_px

func _reset(a: Vector2, b: Vector2) -> void:
	length = a.distance_to(b) * slack + extra
	pts.resize(N)
	_prev.resize(N)
	for i in range(N):
		var t := float(i) / float(N - 1)
		var p := a.lerp(b, t) + Vector2(0, sin(t * PI) * length * 0.25)   # start sagged
		pts[i] = p
		_prev[i] = p

## Advance the hose. a/b = fitting positions, a_dir/b_dir = the way the hose
## leaves each fitting (unit), floor_a/floor_b = floor height under each end
## (interpolated along the hose).
func step(delta: float, a: Vector2, a_dir: Vector2, b: Vector2, b_dir: Vector2,
		floor_a: float, floor_b: float) -> void:
	var gap := a.distance_to(b)
	if pts.size() != N or gap > length * 0.97 or gap * slack + extra < length * 0.6:
		_reset(a, b)
	_accum = minf(_accum + delta, STEP * 6.0)
	while _accum >= STEP:
		_accum -= STEP
		_sim(a, a_dir.normalized(), b, b_dir.normalized(), floor_a, floor_b)

func _sim(a: Vector2, ad: Vector2, b: Vector2, bd: Vector2, fa: float, fb: float) -> void:
	var seg := length / float(N - 1)
	var g := Vector2(0, GRAVITY * STEP * STEP)
	var lo := EXIT_POINTS             # first free point index
	var hi := N - 1 - EXIT_POINTS     # last free point index
	# integrate (weight pulls it down)
	for i in range(lo, hi + 1):
		var p := pts[i]
		var v := (p - _prev[i]) * DAMP
		_prev[i] = p
		pts[i] = p + v + g
	# STIFFNESS (bending resistance) — ONCE per step, gently, so gravity still
	# wins and the hose droops; it just can't fold into a tight kink.
	for i in range(lo, hi + 1):
		var mid := (pts[i - 1] + pts[i + 1]) * 0.5
		pts[i] += (mid - pts[i]) * STIFF
	for _k in range(ITER):
		_pin(a, ad, b, bd, seg)
		# segment lengths
		for i in range(N - 1):
			var d := pts[i + 1] - pts[i]
			var l := d.length()
			if l < 0.0001:
				continue
			var corr := d * (0.5 * (l - seg) / l)
			var pin_i := i < lo
			var pin_j := i + 1 > hi
			if pin_i and pin_j:
				continue
			elif pin_i:
				pts[i + 1] -= corr * 2.0
			elif pin_j:
				pts[i] += corr * 2.0
			else:
				pts[i] += corr
				pts[i + 1] -= corr
		# floor (with friction so lying hose doesn't creep)
		for i in range(lo, hi + 1):
			var fy := lerpf(fa, fb, float(i) / float(N - 1))
			if pts[i].y > fy:
				pts[i].y = fy
				_prev[i].x = lerpf(_prev[i].x, pts[i].x, 0.6)
				_prev[i].y = fy
	_pin(a, ad, b, bd, seg)

## Pin both ends and hold the hose STRAIGHT out of each fitting for a few points
## (a real hose leaves a clamp straight, then bends gently).
func _pin(a: Vector2, ad: Vector2, b: Vector2, bd: Vector2, seg: float) -> void:
	for e in range(EXIT_POINTS + 1):
		pts[e] = a + ad * seg * float(e)
		pts[N - 1 - e] = b + bd * seg * float(e)

## The hose as a smooth curve for drawing (Chaikin corner-cutting, ends kept on
## the fittings) — so even the sim's small segments never show a corner.
func smoothed(passes: int = 3) -> PackedVector2Array:
	var cur := pts
	for _p in range(passes):
		if cur.size() < 3:
			break
		var nxt := PackedVector2Array()
		nxt.append(cur[0])
		for i in range(cur.size() - 1):
			var p := cur[i]
			var q := cur[i + 1]
			nxt.append(p.lerp(q, 0.25))
			nxt.append(p.lerp(q, 0.75))
		nxt.append(cur[cur.size() - 1])
		cur = nxt
	return cur
