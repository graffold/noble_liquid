# ring_close_up.gd — the ring filler (RingFiller) in 3D: they get on, ride up under a valve, are
# purged and filled on the way round, and go by star wheel to the cappers.
# Everything around it (camera, buttons, trying it out with spare ones) is FillerCloseUp's.
# Seen from above, the ring turns so that its back goes to the right; they get on and off at the front.
class_name RingCloseUp
extends FillerCloseUp

const RIDE := 0.5                  # how far a bottle is lifted under its valve
const ROOMY := 1.12                # pockets are this much wider than a bottle
const ON := 90.0                   # where on the ring they get on, degrees (0 = right, 90 = front)
const PRESS := 0.55                # how far the cappers come down

var _by_id := {}                   # item id → its bottle
var _valves: Array = []            # {node, lift, ring, light}
var _caps: Array = []              # nodes
var _table: Node3D
var _turret: Node3D
var _wheels: Array = []            # the two star wheels
var _queue: Array = []             # those still on the belt
var _leaving: Array = []           # closed ones on their way out: [bottle, pockets]
var _was := 0                      # valves and cappers, when it last started over
var _over: Array = []              # what would be in the way from above

func a() -> Dictionary:
	return line.own["ring"]

func _set_up() -> void:
	_yaw_most = 360.0

func _title() -> String:
	return "Inside the ring filler"

func views() -> Dictionary:
	return {"all": "Whole ring", "star": "Star wheel and foam", "cap": "Cappers", "on": "Getting on"}

func pages() -> Array:
	return [["The way round", _build_round]]

func _looks() -> String:
	return str([a()["valves"], a()["caps"], a()["purge"], a()["reach"], a()["jet"]])

func _all_well(s: LineSim) -> String:
	return "Every step gets its time. The ring can do %.0f a minute." % s.per_minute(s.top_speed("filler"))

func _restart() -> void:
	var own := {"belts": line.own["belts"].duplicate(true), "ring": a(), "stacker": true, "levels": {"unload": 2, "labeler": 6, "packer": 2}}
	own["belts"][0] = LineSim.new_belt([[0, 0], [150, 0]], 3)         # a short way, so they're there soon
	own["belts"][0]["speed"] = 100.0
	own["belts"][0]["eye"] = true
	own["belts"][1]["across"] = 3
	test = LineSim.new(own, sim.is_bottle)

# ── Settings ──────────────────────────────────────────────────────

func _build_round() -> void:
	_label(_side, "It never stops, so how fast it turns decides how long every step gets.", 12, NLStyle.CHALK_SOFT)
	_controls["speed"] = _knob("speed", RingFiller.SPEED_MIN, RingFiller.SPEED_MAX, 0.5, func(x: float) -> String: return "%.1f turns a minute" % x)
	_controls["purge"] = _knob("purge", 0.15, 0.8, 0.01, func(x: float) -> String: return "Purge for the first %d%% of the way, then fill" % roundi(x * 100.0))
	_controls["reach"] = _knob("reach", RingFiller.REACH_MIN, RingFiller.REACH_MAX, 5.0, func(x: float) -> String: return "Cappers %d° round the star wheel" % roundi(x))
	_label(_side, "How long each step gets", 16, NLStyle.GOLD)
	for k: String in ["purge", "fill", "foam", "press"]:
		var l := _label(_side, "", 14)
		_live.append(func() -> void:
			var has: float = RingFiller.times(a())[k]
			var needs: float = {"purge": RingFiller.needs_purge(sim), "fill": RingFiller.needs_fill(sim), "foam": HeadAlign.FOAM_UP, "press": RingFiller.PRESS_S}[k]
			var ok := has >= needs * 0.96
			l.text = "%s: %.2f s, needs %.2f" % [{"purge": "Purge", "fill": "Fill", "press": "Press the cap on"}.get(k, ""), has, needs]
			if k == "foam":
				ok = a()["jet"] or HeadAlign.foam(has) > 0.9
				l.text = "Foam: the jet makes it" if a()["jet"] else "To the cappers: %.2f s. Foam is up from %.2f to %.2f" % [has, needs, needs + HeadAlign.FOAM_STAYS]
			l.add_theme_color_override("font_color", GOOD if ok else BAD))
	_controls["jet"] = _extra("jet", "foam jet", HeadAlign.JET_PRICE, "Water, thin as a hair, makes them foam again right before they're closed.")
	_label(_side, "One big motor turns the whole ring, so everything's always lined up and there's only one thing to mend.", 12, NLStyle.CHALK_SOFT)

func _counts(r: HBoxContainer) -> void:
	for it: Array in [["valves", "Valves", RingFiller.VALVES, 6], ["caps", "Cappers", RingFiller.CAPS, 1]]:
		var words := _label(r, "", 13)
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		words.autowrap_mode = TextServer.AUTOWRAP_OFF
		var less := _button(r, "–", _more.bind(it[0], -it[3]))
		var more := _button(r, "", _more.bind(it[0], it[3]))
		for b: Button in [less, more]:
			b.size_flags_horizontal = Control.SIZE_SHRINK_END
		less.custom_minimum_size.x = 34
		more.custom_minimum_size.x = 96
		_live.append(func() -> void:
			var n := int(a()[it[0]])
			words.text = "%s: %d" % [it[1], n]
			less.disabled = n <= (6 if it[0] == "valves" else 1)
			more.disabled = n >= int(it[2]["max"])
			more.text = "+%d  $%d" % [it[3], int(it[2]["price"]) * int(it[3])])

func _more(what: String, by: int) -> void:
	_buy(what, int(a()[what]) + by)

func _changed() -> void:
	for s: LineSim in [sim, test]:
		for k: String in ["waste", "air", "cap_air", "wait_air"]:
			s.live[k] = 0.0
	if shown() == test and int(a()["valves"]) * 100 + int(a()["caps"]) != _was:
		_was = int(a()["valves"]) * 100 + int(a()["caps"])
		_restart()

# ── Where things are ──────────────────────────────────────────────

func _pocket() -> float:
	return _wide() * ROOMY

func _ring_r() -> float:
	return maxf(int(a()["valves"]) * _pocket() / TAU, 0.85)

func _star_r() -> float:
	return RingFiller.STAR * _pocket() / TAU

func _cap_r() -> float:
	return maxf(int(a()["caps"]) * _pocket() * 1.35 / TAU, 0.62)

static func _way(deg: float) -> Vector3:
	return Vector3(cos(deg_to_rad(deg)), 0, sin(deg_to_rad(deg)))

func _in_at() -> Vector3:
	return _way(ON) * (_ring_r() + _star_r())

func _out_angle() -> float:
	return ON + 360.0 * RingFiller.ROUND

func _out_at() -> Vector3:
	return _way(_out_angle()) * (_ring_r() + _star_r())

## Which way the cappers are from the second star wheel.
func _cap_angle() -> float:
	return _out_angle() + 180.0 - float(a()["reach"])

func _caps_at() -> Vector3:
	return _out_at() + _way(_cap_angle()) * (_star_r() + _cap_r())

## Where one stands that has come this many pockets.
func _spot(p: float) -> Vector3:
	var n := int(a()["valves"])
	var off := RingFiller.off_ring(a())
	var close_ := RingFiller.at_caps(a())
	if p < 0.0:                                          # on the belt, up to the first star wheel
		return _spot(0.0) + Vector3(p * _pocket(), 0, 0)
	if p < RingFiller.LEAD:
		return _in_at() + _way(ON - 180.0 + (RingFiller.LEAD - p) * 60.0) * _star_r()
	if p < off:
		var q := p - RingFiller.LEAD
		return _way(ON + q * 360.0 / n) * _ring_r() + Vector3(0, _lifted(p), 0)
	if p < close_:
		return _out_at() + _way(_out_angle() + 180.0 - (p - off) * 60.0) * _star_r()
	var last := RingFiller.way_out(a())
	var c := int(a()["caps"])
	if p <= last:
		return _caps_at() + _way(_cap_angle() + 180.0 + (p - close_) * 360.0 / c) * _cap_r()
	var round_ := _last_turn()                           # a third star wheel, and off to the right
	if p < last + round_:
		return _last_at() + _way(_last_angle() + 180.0 - (p - last) * 60.0) * _star_r()
	return _last_at() + Vector3((p - last - round_) * _pocket(), 0, _star_r())

## Which way the last star wheel is from the cappers, where, and how many pockets round it they go.
func _last_angle() -> float:
	return _cap_angle() + 180.0 + RingFiller.PRESSED * 360.0

func _last_at() -> Vector3:
	return _caps_at() + _way(_last_angle()) * (_cap_r() + _star_r())

func _last_turn() -> float:
	return fposmod(_last_angle() + 90.0, 360.0) / 60.0

func _lifted(p: float) -> float:
	var on := p - RingFiller.LEAD
	var left := RingFiller.off_ring(a()) - p
	return RIDE * smoothstep(0.1, 1.0, on) * smoothstep(0.1, 1.0, left)

# ── The machine ───────────────────────────────────────────────────

func _sized(key: String, at: Vector3, r: float) -> MeshInstance3D:
	var m := _put(key, _parts, at)
	m.scale = Vector3(r, 1, r)
	return m

## A flat piece of a ring, to show which part of the way round is for what.
func _arc(r0: float, r1: float, from: float, upto: float, y: float, col: Color) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(int((upto - from) / 4.0), 2)
	for k in steps:
		var p := _way(lerpf(from, upto, k / float(steps)))
		var q := _way(lerpf(from, upto, (k + 1.0) / steps))
		for v: Vector3 in [p * r0, p * r1, q * r1, p * r0, q * r1, q * r0]:
			st.add_vertex(v + Vector3(0, y, 0))
	var m := _shape(st.commit(), _parts, Vector3.ZERO, col)
	(m.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED

func _build_machine() -> void:
	if is_instance_valid(_parts):
		_parts.queue_free()
	_parts = Node3D.new()
	_root.add_child(_parts)
	_heads.clear()
	_valves.clear()
	_caps.clear()
	for o: Node3D in _queue:
		o.queue_free()
	_queue.clear()
	var r := _ring_r()
	var top := _tall() + RIDE
	_table = _sized("ring_table", Vector3(0, -0.12, 0), r + 0.42)
	_over = [_sized("ring_bowl", Vector3(0, top + 0.95, 0), (r + 0.1) / 0.98)]
	_put("ring_post", _parts, Vector3(0, -1.2, 0)).scale = Vector3(1, top + 2.4, 1)
	var press := _put("motor_press", _parts, Vector3(0, top + 2.35, 0))
	press.rotation.z = -PI / 2.0
	press.scale = Vector3.ONE * 0.8
	_over.append(press)
	var turn := 360.0 * RingFiller.ROUND
	var part := ON + turn * float(a()["purge"])
	_arc(r - 0.42, r + 0.40, ON, part, -0.10, Color("5fae70"))
	_arc(r - 0.42, r + 0.40, part, ON + turn, -0.10, Color("e0a040"))
	for k in int(a()["valves"]):
		var ring := TorusMesh.new()
		ring.inner_radius = 0.17 if sim.is_bottle else 0.30
		ring.outer_radius = ring.inner_radius + 0.035
		_valves.append({"node": _put("valve", _parts), "lift": _put("lift", _parts), "ring": _shape(ring, _parts, Vector3.ZERO, IDLE)})
	_wheels = [_sized("star6", _in_at() + Vector3(0, 0.45, 0), _star_r()), _sized("star6", _out_at() + Vector3(0, 0.45, 0), _star_r()), _sized("star6", _last_at() + Vector3(0, 0.45, 0), _star_r())]
	for at: Vector3 in [_in_at(), _out_at(), _last_at()]:
		_sized("ring_table", at + Vector3(0, -0.02, 0), _star_r() + 0.34)
	var c := _cap_r()
	_sized("ring_table", _caps_at() + Vector3(0, -0.01, 0), c + 0.36)
	_put("ring_post", _parts, _caps_at() + Vector3(0, -1.0, 0)).scale = Vector3(0.7, _tall() + 2.8, 0.7)
	_turret = _sized("turret", _caps_at() + Vector3(0, _tall() + 1.45, 0), c + 0.28)
	for k in int(a()["caps"]):
		_caps.append(_put("small_head" if sim.is_bottle else "head_seam", _parts))
	if a()["jet"]:
		var j := _put("jet", _parts, _spot(RingFiller.at_caps(a()) - 0.4) + Vector3(0, _tall(), 0))
		j.rotation.y = -deg_to_rad(_cap_angle()) + PI / 2.0
	var from := _spot(0.0)
	for k in 8:                                          # the belt in, and the belt out
		_put("bed", _parts, from - Vector3(k + 0.1, 0, 0))
	for k in 6:
		_put("bed", _parts, _last_at() + Vector3(k + 0.3, -0.005, _star_r()))
	for k in 7:
		_queue.append(_new_one(0.0)["node"])

# ── What's going round ────────────────────────────────────────────

func _held(s: LineSim) -> int:
	return RingFiller.state(s)["items"].size()

func _show(s: LineSim, d: float) -> void:
	var st := RingFiller.state(s)
	if _shown != s:
		for id: int in _by_id:
			_by_id[id]["node"].queue_free()
		_by_id.clear()
		_shown = s
	var ahead: float = s.between() * RingFiller.rate(a()) if st["runs"] else 0.0
	var phase := float(st["turn"]) + ahead
	var seen := {}
	var at := {}                                         # valve pockets → bottle
	for it: Dictionary in st["items"]:
		var id := int(it["id"])
		seen[id] = true
		if not _by_id.has(id):
			_by_id[id] = _new_one(0.0)
		var o: Dictionary = _by_id[id]
		var p := float(it["p"]) + ahead
		o["p"] = p
		o["node"].position = _spot(p)
		o["level"] = smoothstep(0.0, 1.0, float(it["f"]) / RingFiller.needs_fill(s)) if it["beer"] else 0.0
		if not o["cap"].visible:
			o["age"] = float(it["w"]) if float(it["w"]) > 0.0 else -1.0
			if a()["jet"] and p > RingFiller.at_caps(a()) - 0.3:
				o["age"] = HeadAlign.FOAM_UP + 0.1
		o["cap"].visible = o["cap"].visible or (it["beer"] and p > RingFiller.at_caps(a()) + int(a()["caps"]) * RingFiller.PRESSED * 0.4)
		at[roundi(p - phase)] = [o, it]
	for id: int in _by_id.keys():
		if not seen.has(id):
			var o: Dictionary = _by_id[id]
			_by_id.erase(id)
			if o["p"] < RingFiller.way_out(a()) - 0.6:
				_throw(o["node"])
			else:
				_leaving.append([o["node"], o["p"]])
	for l: Array in _leaving.duplicate():
		l[1] += d * RingFiller.rate(a())
		l[0].position = _spot(l[1])
		if l[1] > RingFiller.way_out(a()) + _last_turn() + 5.0 / _pocket():
			_leaving.erase(l)
			l[0].queue_free()
	for id: int in _by_id:
		var o: Dictionary = _by_id[id]
		o["beer"].visible = o["level"] > 0.03
		o["beer"].scale = Vector3(1, maxf(o["level"], 0.03), 1)
		_foam(o)
	for k in _queue.size():
		_queue[k].position = _spot(phase - 1.0 - k)
		_queue[k].visible = k < s.on_belt(0).size()
	_show_valves(s, phase, at)
	_show_caps(phase)
	_wheels[0].rotation.y = deg_to_rad(phase * 60.0) + deg_to_rad(180.0 - 90.0 - (RingFiller.LEAD - 0.0) * 60.0 - ON + 180.0)
	_wheels[1].rotation.y = deg_to_rad(-90.0 - _out_angle() - 180.0 + (phase - RingFiller.off_ring(a())) * 60.0)
	_wheels[2].rotation.y = deg_to_rad(90.0 - _last_angle() + (phase - RingFiller.way_out(a())) * 60.0)
	for o: Node3D in _over:
		o.visible = not down
	_table.rotation.y = -deg_to_rad(phase * 360.0 / int(a()["valves"]))

## A pocket is a whole number of pockets behind the one just coming in: so is each valve.
func _show_valves(s: LineSim, phase: float, at: Dictionary) -> void:
	var n := _valves.size()
	var first := ceili(RingFiller.LEAD - phase)
	var full := RingFiller.needs_fill(s)
	for k in n:
		var p := first + k + phase
		var v: Dictionary = _valves[k]
		var deg := ON + (p - RingFiller.LEAD) * 360.0 / n
		var spot_ := _way(deg) * _ring_r()
		var riding := p < RingFiller.off_ring(a())
		v["node"].position = spot_ + Vector3(0, _tall() + RIDE + 0.02, 0)
		v["node"].rotation.y = -deg_to_rad(deg - 90.0)
		v["node"].visible = not down
		v["lift"].position = spot_ + Vector3(0, _lifted(p) if riding else 0.0, 0)
		v["ring"].position = spot_ + Vector3(0, _tall() + RIDE, 0)
		var col := IDLE
		if riding and at.has(first + k):
			var it: Dictionary = at[first + k][1]
			var filling: bool = it["beer"]
			col = Color("e0a040") if filling else Color("5fae70")
			if filling and float(it["f"]) >= full * 0.95:
				col = GOOD
			elif filling and float(it["s"]) < RingFiller.needs_purge(s) * 0.9 or (p > RingFiller.off_ring(a()) - 0.7):
				col = BAD
		(v["ring"].material_override as StandardMaterial3D).albedo_color = col

func _show_caps(phase: float) -> void:
	var c := _caps.size()
	var close_ := RingFiller.at_caps(a())
	var first := ceili(close_ - phase)
	for k in c:
		var q := first + k + phase - close_
		var press := sin(clampf(q / (c * RingFiller.PRESSED), 0.0, 1.0) * PI)
		_caps[k].position = _caps_at() + _way(_cap_angle() + 180.0 + q * 360.0 / c) * _cap_r() + Vector3(0, _tall() + PRESS * (1.0 - pow(press, 0.5)), 0)
		_caps[k].visible = not down
	_turret.visible = not down

# ── Looking round ─────────────────────────────────────────────────

func _middle(k: String) -> Vector3:
	var y := _tall() * 0.6
	match k:
		"star": return _out_at() + Vector3(0, y + 0.5, 0.3)
		"cap": return _caps_at() + Vector3(0, y + 0.8, 0)
		"on": return _in_at() + Vector3(-0.3, y, 0)
	return _caps_at() * 0.5 + Vector3(0, y + (0.5 if not down else 0.0), 0.3)

func _look_at(k: String) -> void:
	view = k
	_pitch = -88.0 if down else (-36.0 if k == "all" else -28.0)
	_yaw = 0.0 if down else {"star": 72.0, "on": -14.0}.get(k, 8.0)
	_far = (2.0 * (_ring_r() + _star_r() + _cap_r()) + 7.5) * (1.1 if down else 1.0) if k == "all" else 8.0

func _pick(_at: Vector2) -> void:
	pass
