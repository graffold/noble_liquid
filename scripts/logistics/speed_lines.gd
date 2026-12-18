# speed_lines.gd — "rushing air" streaks for a sense of speed. Streaks stream from
# a vanishing point up at the horizon (the FRONT of the car) outward and down past
# the viewer (the BACK) — front-to-back airflow. The car + the ground right behind
# it are kept clear, and nothing streaks straight up (that reads as moving forward).
class_name SpeedLines
extends Control

const N : int = 150                 # streak count
const BASE_LEN : float = 8.0        # streak length at the threshold
const MAX_LEN  : float = 90.0       # extra length at top speed

var _t : float = 0.0
var _intensity : float = 0.0        # 0..1 (0 below the speed threshold, 1 at top)
var _streaks : Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260902
	for i in N:
		_streaks.append({
			"ang": rng.randf() * TAU,          # direction from the vanishing point
			"phase": rng.randf(),              # where along the flow it starts
			"spd": 0.6 + rng.randf() * 0.7,    # per-streak flow speed
			"w": 1.0 + rng.randf() * 1.4,      # thickness
			"len": 0.6 + rng.randf() * 0.8,    # length multiplier
		})

## Call each frame with 0..1 (already thresholded by the driver).
func set_intensity(x: float) -> void:
	_intensity = clampf(x, 0.0, 1.0)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

## Distance from `o` to the screen rectangle [0..sz] boundary along unit `dir`.
func _ray_to_rect(o: Vector2, dir: Vector2, sz: Vector2) -> float:
	var tx : float = INF
	var ty : float = INF
	if dir.x > 1e-4:
		tx = (sz.x - o.x) / dir.x
	elif dir.x < -1e-4:
		tx = (0.0 - o.x) / dir.x
	if dir.y > 1e-4:
		ty = (sz.y - o.y) / dir.y
	elif dir.y < -1e-4:
		ty = (0.0 - o.y) / dir.y
	return minf(tx, ty)

func _draw() -> void:
	if _intensity <= 0.02:
		return
	# real viewport size so the effect is centred on the SCREEN, not this Control's rect
	var sz : Vector2 = get_viewport_rect().size
	if sz.x < 1.0 or sz.y < 1.0:
		return
	var vp : Vector2 = Vector2(sz.x * 0.5, sz.y * 0.06)   # vanishing point near the TOP so streaks fan down the whole screen (more up top)
	var car : Vector2 = Vector2(sz.x * 0.5, sz.y * 0.62)  # keep the car + just behind it clear
	var cax : float = sz.x * 0.30                          # clear-oval half-axes around the car
	var cay : float = sz.y * 0.30
	var mind : float = minf(sz.x, sz.y)
	var start_r : float = mind * 0.05
	var flow : float = 0.35 + _intensity * 1.1            # outward (front->back) flow rate
	for s in _streaks:
		var dir : Vector2 = Vector2(cos(s["ang"]), sin(s["ang"]))
		if dir.y < -0.02:
			continue                                      # nothing streaks UP (reads as moving forward)
		var r_edge : float = _ray_to_rect(vp, dir, sz)
		if r_edge <= start_r:
			continue
		var p : float = fmod(s["phase"] + _t * s["spd"] * flow, 1.0)
		var length : float = (BASE_LEN + MAX_LEN * _intensity) * s["len"]
		var r0 : float = lerpf(start_r, r_edge, p)
		var r1 : float = minf(r0 + length, r_edge + 24.0)
		if r1 <= r0:
			continue
		var a_pt : Vector2 = vp + dir * r0
		var b_pt : Vector2 = vp + dir * r1
		# fade out where a streak enters the clear oval around the car (keep the car readable)
		var ex : float = (a_pt.x - car.x) / cax
		var ey : float = (a_pt.y - car.y) / cay
		var ellip : float = ex * ex + ey * ey                        # <1 inside the oval
		var clear_fade : float = clampf((ellip - 1.0) / 0.4, 0.0, 1.0)
		# fade in near the vanishing point so streaks don't spray from a single dot
		var vp_fade : float = clampf((r0 - start_r) / (mind * 0.12), 0.0, 1.0)
		var a : float = _intensity * 0.6 * clear_fade * vp_fade
		if a <= 0.01:
			continue
		draw_line(a_pt, b_pt, Color(0.95, 0.97, 1.0, a), s["w"])
