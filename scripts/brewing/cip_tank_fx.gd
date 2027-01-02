# cip_tank_fx.gd — "this tank is being cleaned" animation (CIP), child of a FermentorTank.
# ─────────────────────────────────────────────────────────────────────────────
# Two layers, both drawn procedurally in _draw():
#
#  1. INSIDE THE TANK (an x-ray over the shell — the tank fades a little while a
#     CIP runs so you read it as "inside"). Drawn in TRUE 3D: every Blender-rendered
#     FV carries a "cip3d" meta entry (build_fermentors.py CIP_META=1) = the tank's
#     inside shape in metres (cone tip → cone → cylinder → dished head) + the ortho
#     projection to sprite px. Every jet is RAY-CAST against that inner wall, so
#     sprays, wet trails and drips always land INSIDE — dome, wall and the narrowing
#     cone (user 12-15: nothing outside the tank). Sizes are in metres, so a 250 BBL
#     gets a big head and long jets and a 5 BBL a small one.
#     The head matches the tank's spray device (tank.cip_sprayball):
#       • static   — fixed perforated ball on a drop tube under the top port; many
#                    fine fixed jets, mostly up into the head + upper wall, then the
#                    falling film runs down the wall into the cone.
#       • rotary   — same drop tube, a slotted head SPINNING on the ball: 6 fan jets
#                    sweep round the tank (wet bands trail behind them).
#       • gammajet — rotary jet head on a long lance mid-tank: two opposed nozzles
#                    turn end-over-end (up into the dome, down into the cone) while
#                    the body indexes slowly round — the hit trail draws the net.
#     Horizontal tanks: balls hang under the top (two on long tanks), the gamma head
#     sits on the axis. Chemical charge = a pool in the cone (belly) with ripples.
#     Tint by chemical: caustic = warm pale-yellow (+ hot mist), sani = cool blue.
#
#  2. PUMP + HOSES (outside, on the floor beside the tank)
#     Supply hose pump → CIP arm port, return hose cone dump valve → pump.
#     Running → flow dashes travel along the hoses. Rinse-wait (caustic done, sani
#     not started) → still hooked up, no spray, quiet.
#
# Purely visual — reads tank state, changes nothing. Created/removed by
# FermentorTank._update_cip_fx(). Tanks without a render (ceiling cones / no meta)
# get a stand-in shape built from their drawn body rect.
extends Node2D
class_name CipTankFx

const MAX_DROPS := 110
const ART_PXM := 50.0 / 0.9144       # game px per metre (fallback shape)

var tank: Node2D = null
var _t: float = 0.0
var _dt: float = 1.0 / 60.0

func _ready() -> void:
	z_index = 0          # added after the tank's art, so above it; a tank in front covers it
	z_as_relative = true

func _process(delta: float) -> void:
	if tank == null or not is_instance_valid(tank):
		queue_free()
		return
	_t += delta
	_dt = delta
	_update_geo()
	_tick_trails(delta)
	_tick_drops(delta)
	_tick_mist(delta)
	queue_redraw()

# ── state helpers ────────────────────────────────────────────────────────────
func _phase() -> String:
	return str(tank.get("cip_phase"))

func _running() -> bool:
	var p := _phase()
	return p == "caustic_running" or p == "sani_running"

func _tier() -> String:
	var s = tank.get("cip_sprayball")
	return str(s) if s != null else "static"

func _tint() -> Color:
	if _phase() == "sani_running":
		return Color(0.55, 0.82, 1.0)
	return Color(1.0, 0.93, 0.62)       # caustic

## Body rect (the tank's cylinder) in local coords.
func _body() -> Rect2:
	var v := tank.get_node_or_null("Visual") as Control
	if v:
		return Rect2(v.position, v.size)
	return Rect2(Vector2(-20, -60), Vector2(40, 60))

func _feet_y() -> float:
	var f = tank.get("_feet_local_y")
	return float(f) if f != null else _body().end.y + 20.0

func _horizontal() -> bool:
	return str(tank.get("orientation")) == "horizontal"

## Bottom outlet (cone tip / belly) where the return hose leaves.
func _outlet_pos() -> Vector2:
	return CipArm.geometry(tank)["outlet"]

## The CIP arm's hose port (brewer height, side of the tank).
func _arm_port() -> Vector2:
	var g := CipArm.geometry(tank)
	if bool(g["valid"]):
		return g["port"]
	var b := _body()
	return Vector2(b.end.x + 4.0, b.position.y)   # no arm (ceiling cone) — top edge

# ── the tank's inside, in 3D ─────────────────────────────────────────────────
# Units: metres for rendered tanks; for the stand-in shape the unit is a game px
# and _mpu converts metres → units. x east, y north (away from camera), z up.
var _g: Dictionary = {}          # kind v: R zt zb clear tip dome ztop s | kind h: R zc xe hd ztop s
var _po := Vector2.ZERO          # projection: local px = _po + _px*x + _py*y + _pz*z
var _px := Vector2(1, 0)
var _py := Vector2(0, -0.5)
var _pz := Vector2(0, -1)
var _mpu: float = 1.0            # units per metre
var _sig := ""

func _update_geo() -> void:
	# FVs + BBTs both answer cip3d_frame(): {geo (cip3d meta), o (local px), s (px scale)}
	var fr: Dictionary = {}
	if tank.has_method("cip3d_frame"):
		fr = tank.call("cip3d_frame")
	var g: Dictionary = {}
	if not fr.is_empty():
		var c3: Dictionary = fr["geo"]
		var sc: float = float(fr["s"])
		_po = fr["o"]
		_px = Vector2(float(c3.ex[0]), float(c3.ex[1])) * sc
		_py = Vector2(float(c3.ey[0]), float(c3.ey[1])) * sc
		_pz = Vector2(float(c3.ez[0]), float(c3.ez[1])) * sc
		_mpu = 1.0
		g = c3
	else:
		g = _fallback_geo()
	var sig := "%s|%s|%s|%s" % [str(g.get("R", 0)), str(_po), str(_px), _tier()]
	if sig != _sig:
		_sig = sig
		_static_hits.clear()
		_jets_at = -1.0
		_trails.clear()
		_drops.clear()
	_g = g

## Stand-in shape from the drawn body rect (tanks with no Blender render).
func _fallback_geo() -> Dictionary:
	var b := _body()
	_mpu = ART_PXM
	_px = Vector2(1, 0)
	_py = Vector2(0, -VesselSilhouette.VIEW_DEPTH)
	_pz = Vector2(0, -1)
	if _horizontal():
		var R := b.size.y * 0.5
		_po = Vector2(b.get_center().x, b.get_center().y)
		return { "kind": "h", "R": R, "zc": 0.0, "xe": maxf(b.size.x * 0.5 - R * 0.3, 1.0),
			"hd": R * 0.3, "ztop": R, "s": 1.0 }
	var R2 := b.size.x * 0.5
	_po = Vector2(b.get_center().x, b.end.y)
	var cone := clampf(_feet_y() - b.end.y - 4.0, R2 * 0.4, R2 * 1.2)
	var dome := R2 * 0.26
	return { "kind": "v", "R": R2, "zb": 0.0, "zt": b.size.y, "clear": -cone, "tip": R2 * 0.08,
		"dome": dome, "ztop": b.size.y + dome, "s": 1.0 }

func _vert() -> bool:
	return str(_g.get("kind", "v")) == "v"

func _gf(key: String) -> float:
	return float(_g.get(key, 0.0))

## 3D (tank units) → this node's local px.
func _p(v: Vector3) -> Vector2:
	return _po + _px * v.x + _py * v.y + _pz * v.z

## Screen px per metre (for line widths / head sizes).
func _px_per_m() -> float:
	return _px.length() * _mpu

## Inner radius of an upright tank at height z (cone → cylinder → dished head).
func _rv(z: float) -> float:
	var R := _gf("R")
	var clear := _gf("clear")
	var zb := _gf("zb")
	var zt := _gf("zt")
	var tip := _gf("tip")
	if z <= clear:
		return tip
	if z < zb:
		if str(_g.get("bottom", "cone")) == "dish":      # BBT: shallow ellipsoidal dish
			var w := clampf((zb - z) / maxf(zb - clear, 0.001), 0.0, 1.0)
			return tip + (R - tip) * sqrt(maxf(1.0 - w * w, 0.0))
		return tip + (R - tip) * (z - clear) / maxf(zb - clear, 0.001)
	if z <= zt:
		return R
	var u := clampf((z - zt) / maxf(_gf("dome"), 0.001), 0.0, 1.0)
	return R * sqrt(maxf(1.0 - u * u, 0.0))

## Inner radius of a horizontal tank at position x along its axis (heads dished).
func _rh(x: float) -> float:
	var R := _gf("R")
	var xe := _gf("xe")
	var hd := _gf("hd")
	var ax := absf(x)
	if ax <= xe:
		return R
	if ax >= xe + hd:
		return 0.0
	var u := (ax - xe) / maxf(hd, 0.001)
	return R * sqrt(maxf(1.0 - u * u, 0.0))

const WALL_IN := 0.94          # jets/drips land just inside the shell (never on its outline)

func _inside(p: Vector3) -> bool:
	if _vert():
		if p.z <= _gf("clear") + 0.08 * _mpu or p.z >= _gf("zt") + _gf("dome") * 0.9:
			return false
		var r := _rv(p.z) * WALL_IN
		return p.x * p.x + p.y * p.y < r * r
	if absf(p.x) > _gf("xe") + _gf("hd") * 0.7:
		return false            # the render's dished end thins out at the tip — stay clear of it
	var rh := _rh(p.x) * WALL_IN
	var dz := p.z - _gf("zc")
	return rh > 0.0 and p.y * p.y + dz * dz < rh * rh

## Where a jet from `o` along unit `d` hits the inner wall (march + refine).
func _hit(o: Vector3, d: Vector3) -> Vector3:
	var step := maxf(_gf("R") / 22.0, 0.005)
	var t := 0.0
	for i in range(600):
		if not _inside(o + d * (t + step)):
			break
		t += step
	var lo := t
	var hi := t + step
	for i in range(6):
		var mid := (lo + hi) * 0.5
		if _inside(o + d * mid):
			lo = mid
		else:
			hi = mid
	return o + d * lo

## 1 = wall facing the camera (front, -y), 0 = back wall.
func _near(p: Vector3) -> float:
	var r := Vector2(p.x, p.y).length()
	if not _vert():
		r = Vector2(p.y, p.z - _gf("zc")).length()
	if r < 0.0001:
		return 0.6
	return clampf(0.5 - 0.5 * p.y / r, 0.0, 1.0)

# ── spray heads ──────────────────────────────────────────────────────────────
## Ball (static / rotary) positions: hanging on a drop tube under the top port.
func _balls() -> Array:
	if _vert():
		return [Vector3(0, 0, _gf("zt") + _gf("dome") * 0.12)]
	var zc := _gf("zc")
	var R := _gf("R")
	var xe := _gf("xe")
	if xe > 1.0 * _mpu:             # long horizontal → two balls on an inside manifold
		return [Vector3(-xe * 0.5, 0, zc + R * 0.7), Vector3(xe * 0.5, 0, zc + R * 0.7)]
	return [Vector3(0, 0, zc + R * 0.7)]

## Top of the drop tube / lance (the spray-ball port on the head).
func _port_top() -> Vector3:
	if _vert():
		return Vector3(0, 0, _gf("zt") + _gf("dome") * 0.9)
	return Vector3(0, 0, _gf("zc") + _gf("R") * 0.95)

## Gamma Jet head: on a lance, a bit above mid-tank (upright) / on the axis (horizontal).
func _gamma_head() -> Vector3:
	if _vert():
		return Vector3(0, 0, lerpf(_gf("zb"), _gf("zt"), 0.55))
	return Vector3(0, 0, _gf("zc"))

func _ball_r() -> float:      # head radius in tank units (exaggerated a touch so it reads)
	var s := maxf(_gf("s"), 1.0)
	return (0.065 if _tier() == "static" else 0.075) * s * _mpu

## Fixed jet directions of a static ball: fine holes all round, mostly upward
## (static balls are aimed at the head + upper wall; gravity's film does the rest).
func _static_dirs() -> Array:
	var n := int(18 + 8 * maxf(_gf("s"), 1.0))
	var out: Array = []
	var ga := PI * (3.0 - sqrt(5.0))
	for i in range(n):
		var z := 1.0 - 1.7 * (float(i) + 0.5) / float(n)       # +1 (up) … -0.7 (down)
		var r := sqrt(maxf(1.0 - z * z, 0.0))
		var a := ga * float(i)
		out.append(Vector3(cos(a) * r, sin(a) * r, z))
	return out

var _static_hits: Array = []          # cached [{o, b, near}] for the fixed jets

var _jets_cache: Array = []
var _jets_at := -1.0

## This frame's jets: Array of {a: Vector3 (nozzle), b: Vector3 (wall hit), near}.
## Ray-cast once per frame (trails, drips and drawing all share them).
func _jets() -> Array:
	if _jets_at == _t:
		return _jets_cache
	_jets_at = _t
	_jets_cache = _compute_jets()
	return _jets_cache

func _compute_jets() -> Array:
	var out: Array = []
	match _tier():
		"rotary":
			var spin := _t * 3.2
			var elevs := [0.75, 0.25, -0.35, 0.75, 0.25, -0.35]   # head, upper wall, mid wall
			for o in _balls():
				for i in range(6):
					var az := spin + TAU * float(i) / 6.0
					var el: float = elevs[i]
					var d := Vector3(cos(az) * cos(el), sin(az) * cos(el), sin(el))
					var o2: Vector3 = o + d * _ball_r()
					var hp := _hit(o2, d)
					out.append({ "a": o2, "b": hp, "near": _near(hp), "id": i })
		"gammajet":
			var head := _gamma_head()
			var az2 := _t * 0.45                       # body indexes slowly round
			var psi := _t * 2.6                        # nozzle hub turns end-over-end
			var h := Vector3(cos(az2), sin(az2), 0)
			for k in range(2):                         # two opposed nozzles = two spray lines
				var ps := psi + PI * float(k)
				var d2 := (h * cos(ps) + Vector3(0, 0, 1) * sin(ps)).normalized()
				var o3 := head + d2 * _ball_r() * 1.3
				var hp2 := _hit(o3, d2)
				out.append({ "a": o3, "b": hp2, "near": _near(hp2), "id": k })
		_:
			if _static_hits.is_empty():
				for o in _balls():
					for d3 in _static_dirs():
						var o4: Vector3 = o + d3 * _ball_r()
						var hp3 := _hit(o4, d3)
						_static_hits.append({ "a": o4, "b": hp3, "near": _near(hp3) })
			out = _static_hits
	return out

# ── wet trails (rotary bands / gamma net) ────────────────────────────────────
const TRAIL_SAMPLE := 0.025
var _trails: Dictionary = {}          # jet id → Array of {p: Vector3, near}
var _trail_accum := 0.0

func _trail_len() -> int:
	return 200 if _tier() == "gammajet" else 14

func _tick_trails(delta: float) -> void:
	if not _running() or _tier() == "static":
		_trails.clear()
		return
	_trail_accum += delta
	if _trail_accum < TRAIL_SAMPLE:
		return
	_trail_accum = fmod(_trail_accum, TRAIL_SAMPLE)
	var n := _trail_len()
	var idx := 0
	for j in _jets():
		var key := idx
		idx += 1
		if not _trails.has(key):
			_trails[key] = []
		var tr: Array = _trails[key]
		tr.append({ "p": j["b"], "near": j["near"] })
		while tr.size() > n:
			tr.pop_front()

# ── falling film: drips that run down the INSIDE wall ───────────────────────
var _drops: Array = []        # v: {th, z, v, near} | h: {x, ph, v, near}
var _drop_accum := 0.0

func _drop_rate() -> float:
	var size := 1.0 + _gf("R") / _mpu        # bigger tank → more wall to wet
	match _tier():
		"gammajet": return 26.0 * size
		"rotary":   return 20.0 * size
		_:          return 16.0 * size

func _tick_drops(delta: float) -> void:
	var clear := _gf("clear")
	var keep: Array = []
	for d in _drops:
		d["v"] = minf(float(d["v"]) + 1.6 * _mpu * delta, 1.6 * _mpu)    # film speeds up, then terminal
		if _vert():
			d["z"] = float(d["z"]) - float(d["v"]) * delta
			if float(d["z"]) > clear + 0.1 * _mpu:          # drips stop where the jets do (above the dump valve)
				keep.append(d)
		else:
			var ph: float = float(d["ph"])
			var tgt := -PI * 0.5
			var dang := float(d["v"]) * delta / maxf(_gf("R"), 0.001)
			ph = move_toward(ph, tgt, dang)
			d["ph"] = ph
			if absf(ph - tgt) > 0.05:
				keep.append(d)
	_drops = keep
	if not _running():
		return
	_drop_accum += delta * _drop_rate()
	var jets := _jets()
	while _drop_accum >= 1.0 and not jets.is_empty():
		_drop_accum -= 1.0
		if _drops.size() >= MAX_DROPS:
			continue
		var j: Dictionary = jets[randi() % jets.size()]
		var hp: Vector3 = j["b"]
		if _vert():
			_drops.append({ "th": atan2(hp.y, hp.x) + randf_range(-0.03, 0.03), "z": hp.z,
				"v": randf_range(0.1, 0.5) * _mpu, "near": float(j["near"]) })
		else:
			_drops.append({ "x": hp.x + randf_range(-0.02, 0.02) * _mpu, "ph": atan2(hp.z - _gf("zc"), hp.y),
				"v": randf_range(0.1, 0.5) * _mpu, "near": float(j["near"]) })

## A point on the inside wall for a drip.
func _drop_pos(d: Dictionary, dz: float = 0.0) -> Vector3:
	if _vert():
		var z := float(d["z"]) + dz
		var r := _rv(z) * WALL_IN
		var th := float(d["th"])
		return Vector3(cos(th) * r, sin(th) * r, z)
	var x := float(d["x"])
	var r2 := _rh(x) * WALL_IN
	var ph := float(d["ph"]) + dz / maxf(_gf("R"), 0.001)
	return Vector3(x, cos(ph) * r2, _gf("zc") + sin(ph) * r2)

# ── hot caustic mist under the head ──────────────────────────────────────────
var _mist: Array = []       # {p: Vector3, life, max}

func _tick_mist(delta: float) -> void:
	for m in _mist:
		m["life"] = float(m["life"]) - delta
		var p: Vector3 = m["p"]
		m["p"] = p + Vector3(0, 0, 0.05 * _mpu * delta)
	_mist = _mist.filter(func(m): return float(m["life"]) > 0.0)
	if _phase() != "caustic_running" or _mist.size() > 10:
		return
	if randf() < delta * 3.0:
		var R := _gf("R")
		var z := (_gf("zt") - _gf("dome") * 0.2 - randf() * minf(R * 1.6, (_gf("zt") - _gf("zb")) * 0.5)) if _vert() \
			else _gf("zc") + randf_range(0.0, 0.5) * R
		var a := randf() * TAU
		var rr := randf_range(0.1, 0.6) * R
		var p2 := Vector3(cos(a) * rr, sin(a) * rr * 0.5, z)
		if _inside(p2):
			_mist.append({ "p": p2, "life": 2.5, "max": 2.5 })

# ── drawing ──────────────────────────────────────────────────────────────────
func _draw() -> void:
	if tank == null or not is_instance_valid(tank):
		return
	var cart = _cart()
	if _on_pathway():
		pass                 # its own hoses or pipes are always there (CipLinesArt)
	elif cart != null:
		# The real wheeled pump draws itself; we only run hoses to its ports —
		# and only when it's hooked to THIS tank.
		if int(cart.bound_tank_id()) == get_node("/root/CipSupplies").reg_id(tank):
			_draw_hoses_to(to_local(cart.outlet_global()), to_local(cart.inlet_global()), to_local(cart.global_position).y)
	else:
		_draw_hoses_and_pump()   # no cart in the scene (preview/tests) → built-in stand-in
	if _g.is_empty():
		return
	var running := _running()
	if running:
		_draw_pool(_tint())
	_draw_drops(_tint())
	if running:
		_draw_spray(_tint())
	_draw_head(running)

## The chemical charge sitting in the cone / belly, rippling while it runs.
func _draw_pool(col: Color) -> void:
	var pts := PackedVector2Array()
	var surf := PackedVector2Array()
	var n := 28
	if _vert():
		var clear := _gf("clear")
		var zp := clear + (_gf("zb") - clear) * (0.14 if _dish() else 0.22)   # the charge, low in the cone / dish
		var rp := _rv(zp) * WALL_IN
		var rt := _gf("tip")
		for i in range(n):
			var a := TAU * float(i) / float(n)
			var sp := _p(Vector3(cos(a) * rp, sin(a) * rp, zp))
			surf.append(sp)
			pts.append(sp)
			pts.append(_p(Vector3(cos(a) * rt, sin(a) * rt, clear + 0.01 * _mpu)))
	else:
		var R := _gf("R")
		var zc := _gf("zc")
		var depth := R * 0.12
		var zs := zc - R + depth
		var w := sqrt(maxf(R * R - (R - depth) * (R - depth), 0.0)) * WALL_IN
		var xe := _gf("xe") + _gf("hd") * 0.4
		for i in range(n + 1):
			var x := lerpf(-xe, xe, float(i) / float(n))
			var r := _rh(x) * WALL_IN
			var ww := minf(w, sqrt(maxf(r * r - (R - depth) * (R - depth), 0.0)))
			pts.append(_p(Vector3(x, 0, zc - r)))
			pts.append(_p(Vector3(x, -ww, zs)))
			pts.append(_p(Vector3(x, ww, zs)))
		for i in range(n + 1):
			surf.append(_p(Vector3(lerpf(-xe, xe, float(i) / float(n)), -w, zs)))
		for i in range(n, -1, -1):
			surf.append(_p(Vector3(lerpf(-xe, xe, float(i) / float(n)), w, zs)))
	var hull := Geometry2D.convex_hull(pts)
	if hull.size() >= 3:
		draw_colored_polygon(hull, Color(col.darkened(0.15), 0.14 if _dish() else 0.26))
	if surf.size() >= 3:
		var sh := Geometry2D.convex_hull(surf)
		if sh.size() >= 3:
			draw_colored_polygon(sh, Color(col.lightened(0.2), 0.10 if _dish() else 0.2))
			# ripples where the falling film lands
			var c := Vector2.ZERO
			for q in sh:
				c += q
			c /= float(sh.size())
			for k in range(3):
				var f := fmod(_t * 0.6 + float(k) / 3.0, 1.0)
				var ring := PackedVector2Array()
				for q in sh:
					ring.append(c.lerp(q, 0.15 + 0.75 * f))
				ring.append(ring[0])
				draw_polyline(ring, Color(1, 1, 1, (0.08 if _dish() else 0.16) * (1.0 - f)), 0.8, true)

func _stream_w() -> float:
	return clampf(0.022 * maxf(_gf("s"), 1.0) * _px_per_m(), 0.8, 3.2)

func _draw_spray(col: Color) -> void:
	var w := _stream_w()
	var tier := _tier()
	# wet trails (rotary bands / the Gamma Jet's criss-cross net) on the inside wall
	for key in _trails.keys():
		var tr: Array = _trails[key]
		var n: int = tr.size()
		for i in range(1, n):
			var age := float(i) / float(n)
			var p0: Vector3 = tr[i - 1]["p"]
			var p1: Vector3 = tr[i]["p"]
			if p0.distance_to(p1) > _gf("R") * 1.2:
				continue          # jumped across the tank (head swapped walls) — no chord
			var nr := float(tr[i]["near"])
			var c := Color(col, (0.12 + 0.55 * nr) * (0.2 + 0.8 * age))
			draw_line(_p(p0), _p(p1), c, maxf(w * (0.6 if tier == "gammajet" else 1.6) * (0.5 + 0.5 * age), 0.8), true)
	var jets := _jets()
	var idx := 0
	for j in jets:
		var a: Vector3 = j["a"]
		var b: Vector3 = j["b"]
		var nr := float(j["near"])
		var pa := _p(a)
		var pb := _p(b)
		var alpha := 0.25 + 0.55 * nr
		var ww := w
		match tier:
			"static":
				# fine fixed jets — flicker, with beads of water racing out along them
				alpha *= 0.55 + 0.45 * (0.5 + 0.5 * sin(_t * 9.0 + float(idx) * 1.7))
				ww = w * 0.55
				draw_line(pa, pb, Color(col, alpha * 0.7), ww, true)
				for k in range(2):
					var f := fmod(_t * 2.2 + float(idx) * 0.37 + 0.5 * float(k), 1.0)
					draw_circle(pa.lerp(pb, f), ww * 0.9, Color(col.lightened(0.3), alpha))
			"gammajet":
				# tight, hard-hitting impingement stream
				draw_line(pa, pb, Color(col, alpha), ww * 1.3, true)
				draw_line(pa, pb, Color(1, 1, 1, alpha * 0.5), maxf(ww * 0.4, 0.6), true)
			_:
				# rotary fan jet: spreads as it goes (draw as a thin wedge)
				var dir := (pb - pa)
				var perp := Vector2(-dir.y, dir.x).normalized() * ww * 1.6
				draw_colored_polygon(PackedVector2Array([pa, pb + perp, pb - perp]), Color(col, alpha * 0.55))
				draw_line(pa, pb, Color(col, alpha), ww * 0.6, true)
		# impact splash on the wall
		var sr := ww * (1.0 + 0.6 * sin(_t * 23.0 + float(idx)))
		draw_circle(pb, maxf(sr, 0.8), Color(col.lightened(0.25), 0.25 + 0.5 * nr))
		idx += 1
	# mist (hot caustic)
	for m in _mist:
		var life := float(m["life"]) / float(m["max"])
		var rad := _gf("R") * 0.18 * (1.6 - life)
		var c2 := _p(m["p"])
		draw_circle(c2, rad * _px.length(), Color(1, 1, 1, 0.07 * sin(life * PI)))

func _draw_drops(col: Color) -> void:
	var w := maxf(_stream_w() * 0.4, 0.6)
	var seg := 0.06 * _mpu
	for d in _drops:
		var nr := float(d["near"])
		var p0 := _p(_drop_pos(d))
		var p1 := _p(_drop_pos(d, seg + float(d["v"]) * 0.05))
		draw_line(p0, p1, Color(col, 0.12 + 0.33 * nr), w, true)

## Drop tube / lance + the head itself, sized in metres.
func _draw_head(running: bool) -> void:
	var steel := Color(0.80, 0.82, 0.86, 0.97)
	var steel_dk := Color(0.42, 0.44, 0.48, 0.97)
	var pipe_w := clampf(0.035 * maxf(_gf("s"), 1.0) * _px_per_m(), 1.2, 5.0)
	var r_px := maxf(_ball_r() * _px.length(), 2.0)
	var top := _port_top()
	var tier := _tier()
	if tier == "gammajet":
		var head := _gamma_head()
		var ph := _p(head)
		# lance down from the top port
		draw_line(_p(top), ph, steel_dk, pipe_w + 1.0, true)
		draw_line(_p(top), ph, steel, pipe_w, true)
		# gearbox body under the lance
		draw_rect(Rect2(ph - Vector2(r_px * 0.55, r_px * 1.3), Vector2(r_px * 1.1, r_px * 1.1)), steel_dk)
		draw_rect(Rect2(ph - Vector2(r_px * 0.45, r_px * 1.25), Vector2(r_px * 0.9, r_px * 1.0)), steel)
		# nozzle hub: turns with the body (width follows the azimuth), nozzles point along the jets
		var az := _t * 0.45 if running else 0.0
		var psi := _t * 2.6 if running else 0.0
		var hub_w := r_px * (0.55 + 0.45 * absf(sin(az)))
		draw_circle(ph, r_px * 0.8, steel_dk)
		draw_circle(ph, r_px * 0.62, steel)
		draw_line(ph - Vector2(hub_w, 0), ph + Vector2(hub_w, 0), steel_dk, maxf(r_px * 0.35, 1.0), true)
		var h := Vector3(cos(az), sin(az), 0)
		for k in range(2):
			var ps := psi + PI * float(k)
			var d := (h * cos(ps) + Vector3(0, 0, 1) * sin(ps)).normalized()
			var tip := _p(head + d * _ball_r() * 1.5)
			draw_line(ph, tip, steel_dk, maxf(r_px * 0.5, 1.2), true)
			draw_line(ph, tip, steel, maxf(r_px * 0.3, 0.8), true)
			draw_circle(tip, maxf(r_px * 0.22, 0.8), Color(0.2, 0.22, 0.25))
		return
	for o in _balls():
		var pb := _p(o)
		# drop tube (horizontal tanks: manifold along the top to each ball)
		var pt := _p(top) if _vert() else _p(Vector3(o.x, 0, top.z))
		draw_line(pt, pb, steel_dk, pipe_w + 1.0, true)
		draw_line(pt, pb, steel, pipe_w, true)
		draw_rect(Rect2(pb - Vector2(pipe_w * 0.9, r_px + pipe_w * 0.9), Vector2(pipe_w * 1.8, pipe_w * 0.9)), steel_dk)  # tri-clamp
		# the ball
		draw_circle(pb, r_px + 0.6, steel_dk)
		draw_circle(pb, r_px, steel)
		draw_circle(pb + Vector2(-r_px * 0.3, -r_px * 0.35), r_px * 0.35, Color(1, 1, 1, 0.55))   # highlight
		if tier == "static":
			# drilled holes (fixed)
			for i in range(9):
				var a := TAU * float(i) / 9.0
				var rr := r_px * (0.55 if i % 2 == 0 else 0.3)
				draw_circle(pb + Vector2(cos(a) * rr, sin(a) * rr * 0.8 - r_px * 0.1), maxf(r_px * 0.09, 0.5), Color(0.18, 0.2, 0.22))
		else:
			# slotted rotating head: slots sweep across the face as it spins
			var spin := _t * 3.2 if running else 0.0
			draw_line(pb + Vector2(-r_px, 0), pb + Vector2(r_px, 0), steel_dk, maxf(r_px * 0.18, 0.7), true)   # bearing seam
			for i in range(6):
				var a2 := spin + TAU * float(i) / 6.0
				if cos(a2) < 0.0:
					continue           # slot on the far side
				var sx := sin(a2) * r_px * 0.85
				draw_line(pb + Vector2(sx, -r_px * 0.55), pb + Vector2(sx, r_px * 0.15), Color(0.36, 0.38, 0.42), maxf(r_px * 0.09, 0.5), true)

func _on_pathway() -> bool:
	return tank.get("cip_inputs") is Dictionary and int((tank.get("cip_inputs") as Dictionary).get("path", 0)) > 0

func _cart():
	if get_tree() == null:
		return null
	var carts: Array = get_tree().get_nodes_in_group("cip_pump")
	return carts[0] if not carts.is_empty() else null

## Hook-up, the way it's really plumbed:
##   SUPPLY  pump TOP outlet → hose → CIP arm port (brewer height) → spray ball.
##   RETURN  cone racking/dump valve → hose → pump front inlet.
## Each hose is a HoseRope: real length + weight + stiffness, lies on the floor,
## and leaves each fitting in that fitting's direction — so it droops naturally
## (down out of a spout, sags, lies on the floor, climbs to the next fitting).
## Flow dashes run along both while a stage is running.
var _supply_rope: HoseRope = null
var _return_rope: HoseRope = null

func _draw_hoses_to(pump_out: Vector2, pump_in: Vector2, pump_floor: float, lines: Array = ["out", "back"]) -> void:
	var port := _arm_port()
	var outlet := _outlet_pos()
	var tank_floor := _floor_y()
	var g := CipArm.geometry(tank)
	var port_exit: Vector2 = g.get("port_exit", Vector2(1, 0.35)) if bool(g["valid"]) else Vector2(1, 0.35)
	var to_tank: float = signf(outlet.x - pump_in.x) if absf(outlet.x - pump_in.x) > 0.5 else -1.0
	if _supply_rope == null:
		_supply_rope = HoseRope.new(1.32, 18.0)
	if _return_rope == null:
		_return_rope = HoseRope.new(1.12, 12.0)
	# Each hose gets its own lane on the floor (3/4 view: bigger y = nearer the
	# camera) so they lie side by side instead of on top of each other.
	_supply_rope.step(_dt, pump_out, Vector2(0, -1), port, port_exit, pump_floor - 3.0, tank_floor - 3.0)
	_return_rope.step(_dt, outlet, Vector2(0, 1), pump_in, Vector2(to_tank, 0.15), tank_floor + 5.0, pump_floor + 5.0)
	var supply := _supply_rope.smoothed()
	var ret := _return_rope.smoothed()
	var hose_w: float = 2.4
	var hose_col := Color(0.15, 0.16, 0.18)
	var sheen := Color(0.42, 0.44, 0.48, 0.55)
	var shown: Array = ([ret] if lines.has("back") else []) + ([supply] if lines.has("out") else [])
	for h in shown:
		draw_polyline(h, hose_col, hose_w, true)
		var hi := PackedVector2Array()
		for p in h:
			hi.append(p + Vector2(-0.3, -0.7))
		draw_polyline(hi, sheen, 0.6, true)          # rubber sheen along the top
	if _running():
		var col := _tint()
		if lines.has("out"):
			_draw_flow(supply, Color(col, 0.9), hose_w * 0.45, 1.0)
		if lines.has("back"):
			_draw_flow(ret, Color(col.darkened(0.25), 0.8), hose_w * 0.45, 0.7)
	# tri-clamps where the hoses meet the tank
	var clamp := Color(0.86, 0.88, 0.92)
	if lines.has("out"):
		draw_circle(port, 1.8, clamp)
	if lines.has("back"):
		draw_circle(outlet, 1.8, clamp)

## Floor line just in front of the tank (where a hose lies).
func _floor_y() -> float:
	var b := _body()
	return _feet_y() + b.size.x * 0.5 * VesselSilhouette.VIEW_DEPTH * 0.7

## Stand-in pump (only when there is no pump cart in the scene — previews/tests).
func _draw_hoses_and_pump() -> void:
	var b := _body()
	var floor_y := _floor_y()
	var running := _running()
	var shake := Vector2(sin(_t * 70.0), cos(_t * 53.0)) * (0.6 if running else 0.0)
	var pw: float = 22.0
	var ph: float = 12.0
	var pump := Vector2(b.end.x + 46.0, floor_y - ph * 0.5) + shake
	_draw_hoses_to(pump + Vector2(pw * 0.1, -ph * 0.5), pump + Vector2(-pw * 0.5, ph * 0.15), floor_y)
	draw_rect(Rect2(pump.x - pw * 0.6, pump.y + ph * 0.35, pw * 1.2, ph * 0.18), Color(0.25, 0.26, 0.28))
	draw_rect(Rect2(pump.x - pw * 0.15, pump.y - ph * 0.35, pw * 0.65, ph * 0.7), Color(0.22, 0.42, 0.68))
	draw_circle(pump + Vector2(-pw * 0.32, 0.0), ph * 0.42, Color(0.72, 0.74, 0.78))
	var light := Color(0.3, 1.0, 0.4) if running else Color(1.0, 0.75, 0.25)
	draw_circle(pump + Vector2(pw * 0.38, -ph * 0.42), 1.5, light)

## Moving dashes along a polyline (flow direction = point order).
func _draw_flow(pts: PackedVector2Array, col: Color, w: float, speed: float) -> void:
	var dash := 6.0
	var gap := 7.0
	var period := dash + gap
	var offset := fmod(_t * 60.0 * speed, period)
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var c := pts[i + 1]
		var seg := a.distance_to(c)
		if seg <= 0.001:
			continue
		var s := fmod(acc - offset, period)
		if s < 0.0:
			s += period
		var pos := -s
		while pos < seg:
			var p0 := maxf(pos, 0.0)
			var p1 := minf(pos + dash, seg)
			if p1 > p0:
				draw_line(a.lerp(c, p0 / seg), a.lerp(c, p1 / seg), col, w)
			pos += period
		acc += seg

static func _bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, steps: int = 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var u := 1.0 - t
		out.append(p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t)
	return out

## BBT-style shallow dished bottom (vs an FV cone).
func _dish() -> bool:
	return str(_g.get("bottom", "cone")) == "dish"
