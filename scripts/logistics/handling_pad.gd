# handling_pad.gd  (class_name HandlingPad)
# ─────────────────────────────────────────────────────────────────────────────
# The turning test area for the delivery test track: a big flat asphalt pad with
# four magazine-style stations. Each times itself and reports what the load did.
#   1 SKIDPAD      200 ft circle — lap time → steady cornering g; max tip %
#   2 SLALOM       8 cones, 60 ft apart — time gate to gate; cones hit
#   3 LANE CHANGE  ISO 3888-style swerve-and-back ("moose test") — entry speed; clean or cones hit
#   4 HAIRPIN      straight into a tightening 180° right-hander with a BRAKE box in the turn —
#                  entry / min / exit speed, lane departures, spins (the light-tail test)
# All stations start heading -Z. The test track places/updates it; tools/_handling_test.gd drives it.
# ─────────────────────────────────────────────────────────────────────────────
extends Node3D
class_name HandlingPad

const CENTER    := Vector3(-340.0, 0.0, 0.0)
const HALF      : float = 150.0
const MPH       : float = 2.23694
const NAMES     := ["", "SKIDPAD", "SLALOM", "LANE CHANGE", "HAIRPIN"]

# ── station geometry (world) ──
const SKID_C    := Vector3(-420.0, 0.0, -70.0)    # skidpad centre
const SKID_R    : float = 30.48                   # 100 ft radius = the standard 200 ft pad
const SKID_LANE : float = 2.0                     # half-width of the driving lane
const SLA_X     : float = -280.0
const SLA_Z0    : float = 60.0                    # first cone
const SLA_GAP   : float = 18.29                   # 60 ft
const SLA_N     : int   = 8
const LC_X      : float = -220.0
const LC_Z0     : float = 60.0                    # lane-change entry
const LC_OFFSET : float = -3.5                    # the swerve lane sits 3.5 m to the LEFT (-X)
const HP_X      : float = -360.0
const HP_Z_TURN : float = 20.0                    # turn-in point after the approach straight
const HP_HALF   : float = 3.0                     # lane half-width
const RUNUP_Z   : float = 140.0                   # every station spawns here (heading -Z)

var station : int = 0                             # 0 = not on the pad
var _lbl : Label = null
var _cones : Array = []                           # {pos: Vector3, node, station, hit}
var _hp_path : Array = []                         # hairpin centre-line (world, ~1 m apart)
var _hp_turn_i : int = 0                          # index where the turn starts
var _hp_brake_end_i : int = 0
var _van = null
var _spills : int = 0
var results : Dictionary = {}                     # per-station last result (read by the test tool)
# run state
var _st_running := false
var _st_t := 0.0
var _st_data : Dictionary = {}

func _ready() -> void:
	_build_ground()
	_build_hairpin_path()
	_build_skidpad()
	_build_slalom()
	_build_lane_change()
	_build_hairpin()
	var layer := CanvasLayer.new()
	add_child(layer)
	_lbl = Label.new()
	_lbl.position = Vector2(16, 300)
	_lbl.add_theme_font_size_override("font_size", 18)
	_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_lbl.add_theme_constant_override("outline_size", 6)
	_lbl.visible = false
	layer.add_child(_lbl)

# ── public API ───────────────────────────────────────────────────────────────
func in_zone(px: float, pz: float) -> bool:
	return absf(px - CENTER.x) < HALF and absf(pz - CENTER.z) < HALF

## Where a station starts: {pos, yaw}. Everything heads -Z.
func spawn_for(st: int) -> Dictionary:
	match st:
		1: return {"pos": SKID_C + Vector3(SKID_R, 1.0, 0.0), "yaw": 0.0}
		2: return {"pos": Vector3(SLA_X + 3.0, 1.0, RUNUP_Z), "yaw": 0.0}
		3: return {"pos": Vector3(LC_X, 1.0, RUNUP_Z), "yaw": 0.0}
		4: return {"pos": Vector3(HP_X, 1.0, RUNUP_Z), "yaw": 0.0}
	return {"pos": CENTER + Vector3(0, 1, 0), "yaw": 0.0}

## The ideal line through a station (world points ~1-2 m apart) — for the autopilot.
func ideal_line(st: int) -> Array:
	var pts : Array = []
	match st:
		1:
			for i in 361:
				var a : float = deg_to_rad(float(i))
				pts.append(SKID_C + Vector3(cos(a), 0, -sin(a)) * SKID_R)   # counter-clockwise seen from above = a LEFT-hander heading -Z
		2:
			# heading -Z, +X is the driver's RIGHT: pass right of cone 0, left of cone 1, ...
			pts.append(Vector3(SLA_X + 2.6, 0, RUNUP_Z))
			for i in SLA_N:
				pts.append(Vector3(SLA_X + (2.6 if i % 2 == 0 else -2.6), 0, SLA_Z0 - SLA_GAP * float(i)))
			pts.append(Vector3(SLA_X, 0, SLA_Z0 - SLA_GAP * float(SLA_N + 2)))
		3:
			# entry lane straight, a 13.5 m swerve into the offset lane, hold it, 12.5 m back, exit lane
			for z in [RUNUP_Z, LC_Z0, LC_Z0 - 12.0, LC_Z0 - 25.5, LC_Z0 - 36.5, LC_Z0 - 49.0, LC_Z0 - 61.0, LC_Z0 - 90.0]:
				var x : float = LC_X
				if z <= LC_Z0 - 25.5 and z >= LC_Z0 - 36.5:
					x = LC_X + LC_OFFSET
				pts.append(Vector3(x, 0, z))
		4:
			pts = _hp_path.duplicate()
	return pts

func set_van(v) -> void:
	if _van != null and is_instance_valid(_van) and _van.load_spilled.is_connected(_on_spill):
		_van.load_spilled.disconnect(_on_spill)
	_van = v
	if _van != null:
		_van.load_spilled.connect(_on_spill)

func select(st: int) -> void:
	station = st
	reset_station()

func reset_station() -> void:
	_st_running = false
	_st_t = 0.0
	_st_data = {}
	_spills = 0
	for c in _cones:
		c["hit"] = false
		c["node"].rotation = Vector3.ZERO
		c["node"].position = c["pos"]

func _on_spill(_sev: float) -> void:
	_spills += 1

# ── per-frame ────────────────────────────────────────────────────────────────
func update(delta: float) -> void:
	if _van == null or not is_instance_valid(_van):
		return
	var p : Vector3 = _van.global_position
	var on_pad : bool = in_zone(p.x, p.z)
	_lbl.visible = on_pad and station > 0
	if not on_pad:
		return
	_check_cones()
	var v : Vector3 = Vector3(_van.velocity.x, 0, _van.velocity.z)
	var mph : float = v.length() * MPH
	var lines : Array = ["%s   [H] next station   [R] restart" % NAMES[station]]
	match station:
		1: _upd_skidpad(delta, p, mph, lines)
		2: _upd_gates(delta, p, mph, lines, SLA_Z0 + SLA_GAP, SLA_Z0 - SLA_GAP * SLA_N, SLA_X, "slalom")
		3: _upd_gates(delta, p, mph, lines, LC_Z0, LC_Z0 - 61.0, LC_X, "lane")
		4: _upd_hairpin(delta, p, v, mph, lines)
	lines.append("speed %.0f mph   cornering %.2f g   tip %d%%%s" % [mph, _van.lat_accel / 9.81, int(_van.tip_risk * 100.0), "   LOAD SPILLED!" if _van.spill_flash > 0.0 else ""])
	_lbl.text = "\n".join(lines)

func _hits(st: int) -> int:
	var n := 0
	for c in _cones:
		if c["station"] == st and c["hit"]:
			n += 1
	return n

func _check_cones() -> void:
	var spec = _van.vehicle.spec()
	var hl : float = spec.length_m * 0.5
	var hw : float = spec.width_m * 0.5
	var inv : Transform3D = _van.global_transform.affine_inverse()
	for c in _cones:
		if c["hit"] or c["station"] != station:
			continue
		var lp : Vector3 = inv * c["pos"]
		if absf(lp.x) < hw + 0.08 and absf(lp.z) < hl + 0.08:   # body over the cone base
			c["hit"] = true
			c["node"].rotation = Vector3(deg_to_rad(80.0), randf() * TAU, 0.0)   # knocked flat
			c["node"].position = c["pos"] + Vector3(0, 0.15, 0)

# ── SKIDPAD: steady-state circle; a full clean lap in the lane gives real g ──
func _upd_skidpad(delta: float, p: Vector3, mph: float, lines: Array) -> void:
	var rel : Vector3 = p - SKID_C
	var dist : float = Vector2(rel.x, rel.z).length()
	var in_lane : bool = absf(dist - SKID_R) <= SKID_LANE
	var ang : float = atan2(-rel.z, rel.x)
	if not _st_running:
		if in_lane and mph > 5.0:
			_st_running = true
			_st_t = 0.0
			_st_data = {"prev": ang, "sum": 0.0, "clean": true, "max_tip": 0.0, "laps": results.get("skidpad", {}).get("laps", [])}
	else:
		_st_t += delta
		var d : float = wrapf(ang - _st_data["prev"], -PI, PI)
		_st_data["sum"] += d
		_st_data["prev"] = ang
		_st_data["max_tip"] = maxf(_st_data["max_tip"], _van.tip_risk)
		if not in_lane:
			_st_data["clean"] = false
		if absf(_st_data["sum"]) >= TAU:
			var lap_t : float = _st_t
			var g : float = 4.0 * PI * PI * SKID_R / (lap_t * lap_t) / 9.81
			results["skidpad"] = {"lap_s": lap_t, "g": g, "clean": _st_data["clean"], "max_tip": _st_data["max_tip"], "spills": _spills}
			_st_running = false
	var r : Dictionary = results.get("skidpad", {})
	lines.append("Drive a lap in the lane (counter-clockwise).  lane: %s" % ("IN" if in_lane else "OUT"))
	lines.append("lap %.2f s" % _st_t if _st_running else "lap -")
	if not r.is_empty():
		lines.append("LAST LAP %.2f s = %.2f g %s · max tip %d%% · spills %d" % [r["lap_s"], r["g"], "(clean)" if r["clean"] else "(left the lane - not valid)", int(r["max_tip"] * 100.0), r["spills"]])

# ── SLALOM / LANE CHANGE: timed gate to gate along -Z; cones count ──
func _upd_gates(delta: float, p: Vector3, mph: float, lines: Array, z_start: float, z_end: float, x_c: float, key: String) -> void:
	var in_lane_x : bool = absf(p.x - x_c) < 12.0
	if not _st_running:
		if in_lane_x and p.z <= z_start and p.z > z_start - 3.0 and mph > 3.0:
			_st_running = true
			_st_t = 0.0
			_spills = 0
			for c in _cones:
				if c["station"] == station:
					c["hit"] = false
					c["node"].rotation = Vector3.ZERO
					c["node"].position = c["pos"]
			_st_data = {"entry_mph": mph, "max_tip": 0.0}
	else:
		_st_t += delta
		_st_data["max_tip"] = maxf(_st_data["max_tip"], _van.tip_risk)
		if p.z <= z_end:
			results[key] = {"time_s": _st_t, "entry_mph": _st_data["entry_mph"], "exit_mph": mph, "cones": _hits(station), "max_tip": _st_data["max_tip"], "spills": _spills}
			_st_running = false
		elif not in_lane_x or p.z > z_start + 5.0:
			_st_running = false
	var r : Dictionary = results.get(key, {})
	if key == "lane":
		lines.append("Hit the entry lane at speed, swerve LEFT through the offset lane, back right.")
	else:
		lines.append("Weave the cones: right of the first, left of the second...")
	lines.append(("time %.2f s · cones %d" % [_st_t, _hits(station)]) if _st_running else "waiting at the start gate")
	if not r.is_empty():
		lines.append("LAST RUN %.2f s · in %.0f mph → out %.0f mph · cones %d %s · max tip %d%% · spills %d" % [
			r["time_s"], r["entry_mph"], r["exit_mph"], r["cones"], "CLEAN" if r["cones"] == 0 else "", int(r["max_tip"] * 100.0), r["spills"]])

# ── HAIRPIN: approach, brake inside the turn, hold the lane, don't spin ──
func _upd_hairpin(delta: float, p: Vector3, v: Vector3, mph: float, lines: Array) -> void:
	var near := _nearest_hp(p)
	var off : float = near["dist"]
	var idx : int = near["i"]
	if not _st_running:
		if idx >= _hp_turn_i - 2 and idx <= _hp_turn_i + 2 and mph > 5.0:
			_st_running = true
			_st_t = 0.0
			_spills = 0
			_st_data = {"entry_mph": mph, "min_mph": mph, "off": 0, "was_off": false, "spun": false, "max_tip": 0.0}
	else:
		_st_t += delta
		_st_data["min_mph"] = minf(_st_data["min_mph"], mph)
		_st_data["max_tip"] = maxf(_st_data["max_tip"], _van.tip_risk)
		var is_off : bool = off > HP_HALF + 0.3
		if is_off and not _st_data["was_off"]:
			_st_data["off"] += 1
		_st_data["was_off"] = is_off
		var fwd : Vector3 = -_van.global_transform.basis.z
		fwd.y = 0.0
		if v.length() > 4.0 and fwd.normalized().angle_to(v.normalized()) > deg_to_rad(50.0):
			_st_data["spun"] = true
		if idx >= _hp_path.size() - 3:
			results["hairpin"] = {"time_s": _st_t, "entry_mph": _st_data["entry_mph"], "min_mph": _st_data["min_mph"], "exit_mph": mph,
				"off_lane": _st_data["off"], "spun": _st_data["spun"], "max_tip": _st_data["max_tip"], "spills": _spills}
			_st_running = false
		elif off > 15.0:
			# went off the course — that IS a result (too hot / spun out), so record it
			results["hairpin"] = {"time_s": _st_t, "entry_mph": _st_data["entry_mph"], "min_mph": _st_data["min_mph"], "exit_mph": mph,
				"off_lane": _st_data["off"], "spun": _st_data["spun"], "max_tip": _st_data["max_tip"], "spills": _spills, "off_course": true}
			_st_running = false
	var r : Dictionary = results.get("hairpin", {})
	lines.append("Hard approach, BRAKE in the yellow box (mid-turn), stay in the lane.")
	lines.append(("in the turn %.2f s · lane %s" % [_st_t, "OK" if off <= HP_HALF else "OFF"]) if _st_running else "approach the turn")
	if not r.is_empty():
		lines.append("LAST RUN in %.0f → min %.0f → out %.0f mph · %.2f s · off-lane %d · %s%s · max tip %d%% · spills %d" % [
			r["entry_mph"], r["min_mph"], r["exit_mph"], r["time_s"], r["off_lane"], "SPUN" if r["spun"] else "held it",
			" · WENT OFF THE COURSE" if r.get("off_course", false) else "", int(r["max_tip"] * 100.0), r["spills"]])

func _nearest_hp(p: Vector3) -> Dictionary:
	var best := INF
	var bi := 0
	for i in _hp_path.size():
		var q : Vector3 = _hp_path[i]
		var d : float = Vector2(p.x - q.x, p.z - q.z).length_squared()
		if d < best:
			best = d
			bi = i
	return {"i": bi, "dist": sqrt(best)}

# ── building ─────────────────────────────────────────────────────────────────
func _build_ground() -> void:
	var ground := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(HALF * 2.0 + 20.0, 1.0, HALF * 2.0 + 20.0)
	col.shape = box
	ground.add_child(col)
	ground.position = CENTER + Vector3(0, -0.5, 0)
	add_child(ground)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(HALF * 2.0 + 20.0, 1.0, HALF * 2.0 + 20.0)
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.11, 0.11, 0.12)
	mat.roughness = 0.9
	mi.material_override = mat
	mi.position = CENTER + Vector3(0, -0.5, 0)
	add_child(mi)
	for s in [[Vector3(0, 0.6, -HALF), Vector3(HALF * 2.0, 1.2, 0.6)], [Vector3(0, 0.6, HALF), Vector3(HALF * 2.0, 1.2, 0.6)],
			[Vector3(-HALF, 0.6, 0), Vector3(0.6, 1.2, HALF * 2.0)], [Vector3(HALF, 0.6, 0), Vector3(0.6, 1.2, HALF * 2.0)]]:
		var w := StaticBody3D.new()
		var wc := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		wb.size = s[1]
		wc.shape = wb
		w.add_child(wc)
		var wm := MeshInstance3D.new()
		var wbm := BoxMesh.new()
		wbm.size = s[1]
		wm.mesh = wbm
		var wmat := StandardMaterial3D.new()
		wmat.albedo_color = Color(0.75, 0.75, 0.72)
		wm.material_override = wmat
		w.add_child(wm)
		w.position = CENTER + s[0]
		add_child(w)
	_sign("HANDLING PAD", CENTER + Vector3(0, 4.0, HALF - 10.0), 0.06)

func _paint(pts: Array, half_w: float, color: Color, closed: bool = false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n : int = pts.size()
	var segs : int = n if closed else n - 1
	for i in segs:
		var a : Vector3 = pts[i]
		var b : Vector3 = pts[(i + 1) % n]
		var dir : Vector3 = (b - a)
		dir.y = 0.0
		if dir.length() < 0.001:
			continue
		var side : Vector3 = dir.normalized().cross(Vector3.UP) * half_w
		var y := Vector3(0, 0.02, 0)
		st.add_vertex(a - side + y); st.add_vertex(b - side + y); st.add_vertex(b + side + y)
		st.add_vertex(a - side + y); st.add_vertex(b + side + y); st.add_vertex(a + side + y)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	add_child(mi)

func _cone(pos: Vector3, st: int) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.16
	cm.height = 0.46
	mi.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.42, 0.05)
	mi.material_override = mat
	var at := Vector3(pos.x, 0.23, pos.z)
	mi.position = at
	add_child(mi)
	_cones.append({"pos": at, "node": mi, "station": st, "hit": false})

func _sign(text: String, pos: Vector3, px: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 64
	l.outline_size = 12
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = pos
	add_child(l)

func _circle(c: Vector3, r: float, n: int) -> Array:
	var pts : Array = []
	for i in n:
		var a : float = TAU * float(i) / float(n)
		pts.append(c + Vector3(cos(a), 0, sin(a)) * r)
	return pts

func _build_skidpad() -> void:
	_paint(_circle(SKID_C, SKID_R + SKID_LANE, 120), 0.12, Color(0.95, 0.95, 0.95), true)
	_paint(_circle(SKID_C, SKID_R - SKID_LANE, 120), 0.12, Color(0.95, 0.95, 0.95), true)
	_paint(_circle(SKID_C, SKID_R, 120), 0.05, Color(1.0, 0.82, 0.15), true)
	_paint([SKID_C + Vector3(SKID_R - SKID_LANE, 0, 0), SKID_C + Vector3(SKID_R + SKID_LANE, 0, 0)], 0.2, Color(0.3, 1.0, 0.4))
	for i in 24:
		var a : float = TAU * float(i) / 24.0
		_cone(SKID_C + Vector3(cos(a), 0, sin(a)) * (SKID_R + SKID_LANE + 0.6), 1)
	_sign("SKIDPAD  200 ft", SKID_C + Vector3(0, 3.0, 0), 0.05)

func _build_slalom() -> void:
	for i in SLA_N:
		_cone(Vector3(SLA_X, 0, SLA_Z0 - SLA_GAP * float(i)), 2)
	for z in [SLA_Z0 + SLA_GAP, SLA_Z0 - SLA_GAP * SLA_N]:
		_paint([Vector3(SLA_X - 7.0, 0, z), Vector3(SLA_X + 7.0, 0, z)], 0.18, Color(0.3, 1.0, 0.4))
	_sign("SLALOM  60 ft", Vector3(SLA_X, 3.0, SLA_Z0 + SLA_GAP + 4.0), 0.05)

func _lane_cones(x: float, z0: float, length: float, half_w: float) -> void:
	var n : int = int(length / 3.0) + 1
	for i in n:
		var z : float = z0 - length * float(i) / float(max(n - 1, 1))
		_cone(Vector3(x - half_w, 0, z), 3)
		_cone(Vector3(x + half_w, 0, z), 3)

func _build_lane_change() -> void:
	# ISO 3888-2 proportions sized for our widest (~2.05 m) cars: entry 12 m (2.8 m wide) · gap 13.5 · offset lane 11 m (3.3 m wide,
	# 3.5 m left) · gap 12.5 · exit 12 m (3.2 m wide)
	_lane_cones(LC_X, LC_Z0, 12.0, 1.4)
	_lane_cones(LC_X + LC_OFFSET, LC_Z0 - 25.5, 11.0, 1.65)
	_lane_cones(LC_X, LC_Z0 - 49.0, 12.0, 1.6)
	for z in [LC_Z0, LC_Z0 - 61.0]:
		_paint([Vector3(LC_X - 5.0, 0, z), Vector3(LC_X + 5.0, 0, z)], 0.18, Color(0.3, 1.0, 0.4))
	_sign("LANE CHANGE  (moose test)", Vector3(LC_X, 3.0, LC_Z0 + 5.0), 0.05)

func _build_hairpin_path() -> void:
	_hp_path = []
	var pos := Vector3(HP_X, 0, RUNUP_Z)
	while pos.z > HP_Z_TURN:
		_hp_path.append(pos)
		pos.z -= 1.0
	_hp_turn_i = _hp_path.size()
	# a tightening 180° RIGHT-hander: radius 30 m → 14 m
	var heading := 0.0                     # radians turned so far
	var dir := Vector3(0, 0, -1)
	while heading < PI:
		_hp_path.append(pos)
		var r : float = lerpf(30.0, 14.0, heading / PI)
		var dh : float = 1.0 / r
		heading += dh
		dir = dir.rotated(Vector3.UP, -dh)    # right turn
		pos += dir * 1.0
		if heading < PI * 0.35:
			_hp_brake_end_i = _hp_path.size()
	for i in 40:
		_hp_path.append(pos)
		pos += dir * 1.0

func _offset_line(pts: Array, off: float) -> Array:
	var out : Array = []
	for i in pts.size():
		var a : Vector3 = pts[max(i - 1, 0)]
		var b : Vector3 = pts[min(i + 1, pts.size() - 1)]
		var d : Vector3 = (b - a)
		d.y = 0.0
		var side : Vector3 = d.normalized().cross(Vector3.UP)
		out.append(pts[i] + side * off)
	return out

func _build_hairpin() -> void:
	_paint(_offset_line(_hp_path, -HP_HALF), 0.12, Color(0.95, 0.95, 0.95))
	_paint(_offset_line(_hp_path, HP_HALF), 0.12, Color(0.95, 0.95, 0.95))
	_paint(_hp_path.slice(_hp_turn_i, _hp_brake_end_i), HP_HALF - 0.3, Color(0.95, 0.75, 0.1, 1.0))
	var outer : Array = _offset_line(_hp_path, -(HP_HALF + 0.7))
	var inner : Array = _offset_line(_hp_path, HP_HALF + 0.7)
	for i in range(_hp_turn_i, _hp_path.size() - 20, 6):
		_cone(outer[i], 4)
		_cone(inner[i], 4)
	_sign("HAIRPIN  — brake in the yellow box", _hp_path[_hp_turn_i] + Vector3(0, 3.0, 6.0), 0.05)
