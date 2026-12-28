# ko_pathway_overlay.gd — in-world pathway visuals during knockout.
#
# While the KO runs, every ConnectablePart on the knockout pathway is tagged
# with a "ko_state" meta that ConnectablePart._draw_ko_overlay() renders ON the
# real pipe in the brewery:
#
#   flowing   see-through pipe, beer moving (dashes run the way the beer goes),
#             pipe band coloured by the outlet temp vs the yeast target
#   dead_leg  amber dashed band, beer sitting still — that beer is LOST
#   blocked   red, empty — past a closed valve, nothing will flow here
#   deadhead  red pulse — pump on and every outlet is shut
#   idle      plain (pump off / kettle valve shut)
#
# Valves get a badge: red X when closed, green ▲ pointing the flow direction
# when open. Flow state comes from the same PipeNetworkSolver the valve
# diagram uses, so the world and the diagram never disagree.
extends Node
class_name KoPathwayOverlay

const META_KEYS := ["ko_state", "ko_dir", "ko_fluid", "ko_wall", "ko_time", "ko_valve", "ko_band", "ko_temp", "ko_target", "ko_tag"]

const BEER_FALLBACK := Color(0.77, 0.48, 0.17)
const WATER_COLOR := Color(0.62, 0.80, 0.95)

var _parts: Array = []
var _vis: VisualValveManager = null
var _drain_part = null
var _beer_color: Color = BEER_FALLBACK
var _time: float = 0.0
## part instance id -> hop distance from the kettle (for flow direction)
var _depth: Dictionary = {}


func setup(parts: Array, vis: VisualValveManager, drain_part, wort_srm: float) -> void:
	_parts = parts.duplicate()
	_vis = vis
	_drain_part = drain_part
	_beer_color = _srm_color(wort_srm)
	_compute_depth()


func _exit_tree() -> void:
	clear()


## fermentor instance id → KoFvMarker floating over it
var _fv_markers: Dictionary = {}


## Mark every fermentor the KO network touches: the one(s) being filled right
## now get FILLING (or SPLIT when more than one is open); the rest "valve shut".
## Every fermentor the KO network touches (for their bottom-valve badges).
var _all_fvs: Array = []


func set_fv_targets(all_fvs: Array, active: Array, progress: float) -> void:
	_active_fvs = active.duplicate()
	_all_fvs = all_fvs.duplicate()
	var keep: Dictionary = {}
	for f in all_fvs:
		if f == null or not is_instance_valid(f):
			continue
		var id: int = f.get_instance_id()
		keep[id] = true
		var m = _fv_markers.get(id)
		if m == null or not is_instance_valid(m):
			m = KoFvMarker.new()
			m.name = "KoFvMarker"
			f.add_child(m)
			_fv_markers[id] = m
		if f in active:
			m.mode = "split" if active.size() > 1 else "filling"
		else:
			m.mode = "hooked"
		m.progress = progress
		m.temp_f = _temp
		m.target_f = _target
	for id in _fv_markers.keys():
		if not keep.has(id):
			var old = _fv_markers[id]
			if is_instance_valid(old):
				old.queue_free()
			_fv_markers.erase(id)


## tank instance id → KoLevelGauge beside it
var _gauges: Dictionary = {}


## Level gauges: the kettle / whirlpool drains, each hooked-up fermentor shows
## what it has received. `fv_gal` = { fermentor instance id: gallons }.
func set_levels(kettle, kettle_gal: float, batch_gal: float, all_fvs: Array,
		active: Array, fv_gal: Dictionary, moving: bool) -> void:
	var keep: Dictionary = {}
	if kettle != null and is_instance_valid(kettle):
		var g := _gauge_for(kettle)
		g.role = "drain"
		g.gallons = kettle_gal
		g.capacity_gal = batch_gal
		g.fluid = _beer_color
		g.active = moving
		keep[kettle.get_instance_id()] = true
	for f in all_fvs:
		if f == null or not is_instance_valid(f):
			continue
		var g := _gauge_for(f)
		g.role = "fill"
		g.gallons = float(fv_gal.get(f.get_instance_id(), 0.0))
		var cap_bbl: float = float(f.get("capacity_bbl")) if f.get("capacity_bbl") != null else 0.0
		g.capacity_gal = maxf(cap_bbl * 31.0, batch_gal)
		g.fluid = _beer_color
		g.active = moving and f in active
		keep[f.get_instance_id()] = true
	for id in _gauges.keys():
		if not keep.has(id):
			if is_instance_valid(_gauges[id]):
				_gauges[id].queue_free()
			_gauges.erase(id)


func _gauge_for(tank) -> KoLevelGauge:
	var id: int = tank.get_instance_id()
	var g = _gauges.get(id)
	if g != null and is_instance_valid(g):
		return g
	g = KoLevelGauge.new()
	g.name = "KoLevelGauge"
	tank.add_child(g)
	g.body = _tank_body(tank)
	_gauges[id] = g
	return g


## The tank's body rect in its local space — the same "Visual" rect the
## filtering / bright-tank fill uses; falls back to the collision footprint.
func _tank_body(tank) -> Rect2:
	var vis = tank.get_node_or_null("Visual")
	if vis is Control and (vis as Control).size.x > 4.0 and (vis as Control).size.y > 4.0:
		return Rect2((vis as Control).position, (vis as Control).size)
	var col = tank.get_node_or_null("Col")
	if col is CollisionShape2D and col.shape is RectangleShape2D:
		var s: Vector2 = (col.shape as RectangleShape2D).size
		return Rect2(col.position - Vector2(s.x * 0.5, s.y * 1.6), Vector2(s.x, s.y * 2.0))
	return Rect2(-28, -60, 56, 100)


## Remove every KO meta so the pipes go back to normal.
func clear() -> void:
	for id in _gauges.keys():
		if is_instance_valid(_gauges[id]):
			_gauges[id].queue_free()
	_gauges.clear()
	for id in _fv_markers.keys():
		var m = _fv_markers[id]
		if is_instance_valid(m):
			m.queue_free()
	_fv_markers.clear()
	for h in _tagged_hoses:
		if is_instance_valid(h):
			_untag_hose(h)
	_tagged_hoses.clear()
	for v in _tagged_valves:
		if is_instance_valid(v):
			_untag_valve(v)
	_tagged_valves.clear()
	for p in _parts:
		if p == null or not is_instance_valid(p):
			continue
		_drop(p)
		for k in META_KEYS:
			if p.has_meta(k):
				p.remove_meta(k)
		p.queue_redraw()


## Called every frame by the KO panel.
func update_state(wort_moving: bool, outlet_temp_f: float, target_f: float,
		pushing_water: bool, deadheading: bool, solved: Dictionary = {}) -> void:
	_time += get_process_delta_time()
	var root = _vis.get("_root_part") if _vis != null else null
	var root_port: int = int(_vis.get("_root_entry_port")) if _vis != null else -1
	var vessel_valve = _vis.get("_vessel_valve") if _vis != null else null
	if vessel_valve == null and bk_vessel != null and is_instance_valid(bk_vessel):
		vessel_valve = bk_vessel.get_node_or_null("OutputValve")
	# Prefer the KO panel's solve (FV hose ports gated by their inlet valves).
	var res: Dictionary = solved if not solved.is_empty() \
		else PipeNetworkSolver.solve_single_source(_parts, root, root_port, vessel_valve)
	var reaches: Dictionary = res["reaches"]
	var passes: Dictionary = res["passes"]
	var dead_ids: Dictionary = {}
	for dp in res["dead_leg_parts"]:
		if is_instance_valid(dp):
			dead_ids[dp.get_instance_id()] = true

	var fluid: Color = WATER_COLOR if pushing_water else _beer_color
	var wall: Color = KnockoutSim.temp_color(outlet_temp_f, target_f)
	_band = KnockoutSim.temp_band(outlet_temp_f, target_f)
	_temp = outlet_temp_f
	_target = target_f
	var part_states: Dictionary = {}
	for p in _parts:
		if p == null or not is_instance_valid(p):
			continue
		var pid: int = p.get_instance_id()
		var state: String = "idle"
		if deadheading and reaches.has(pid):
			state = "deadhead"
		elif dead_ids.has(pid):
			state = "dead_leg"
		elif passes.has(pid):
			state = "flowing" if wort_moving else "idle"
		else:
			# Past a closed valve (or a closed valve flow arrives at): red —
			# this pathway will not flow, even before the pump starts.
			state = "blocked"
		part_states[pid] = state
		p.set_meta("ko_state", state)
		p.set_meta("ko_fluid", fluid)
		p.set_meta("ko_wall", wall)
		p.set_meta("ko_band", _band)
		p.set_meta("ko_time", _time)
		p.set_meta("ko_dir", _flow_dir(p))
		var pdef = PartsDatabase.get_part_by_key(p.part_key)
		if pdef != null and pdef.can_open_close:
			p.set_meta("ko_valve", "open" if p.is_open else "closed")
			_lift(p)
		elif p.has_meta("ko_valve"):
			p.remove_meta("ko_valve")
		p.queue_redraw()

	var vessel_open: bool = vessel_valve == null or bool(vessel_valve.is_open)
	_update_hoses(part_states, wort_moving, vessel_open, deadheading, fluid, wall)


# ── Hoses ───────────────────────────────────────────────────────────────────

## The vessel the KO pumps out of (kettle / whirlpool) — set by the KO panel.
var bk_vessel: Node = null
## Outlet temperature band ("cold"/"ok"/"warm"/"hot") + values for the tag.
var _band: String = "ok"
var _temp: float = 68.0
var _target: float = 68.0
## Fermentors the open path is filling (from the last set_fv_targets call).
var _active_fvs: Array = []
## Hoses currently tagged, so clear() can untag them.
var _tagged_hoses: Array = []


## Tint every ground hose on the KO network: kettle → part, part → part,
## part → FV, or kettle → FV straight. A hose's state comes from what's at its
## two ends (worst wins); its beer runs from the kettle side toward the FV side.
func _update_hoses(part_states: Dictionary, moving: bool, vessel_open: bool,
		deadheading: bool, fluid: Color, wall: Color) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var tagged: Array = []
	var valves_now: Array = []
	for hose in tree.get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var a = _resolve(hose.get("source_owner"), hose.get("source_valve"))
		var b = _resolve(hose.get("target_owner"), hose.get("target_valve"))
		# Only hoses that touch the kettle or a KO pathway part belong to this
		# knockout (an FV → BBT transfer hose must not light up).
		if not (_on_network(a, part_states) or _on_network(b, part_states)):
			continue
		var sa: String = _end_state(a, part_states, moving, vessel_open, deadheading)
		var sb: String = _end_state(b, part_states, moving, vessel_open, deadheading)
		if sa == "" and sb == "":
			continue
		if sa == "":
			sa = sb
		if sb == "":
			sb = sa
		var state: String = "idle"
		for s in ["deadhead", "blocked", "dead_leg"]:
			if sa == s or sb == s:
				state = s
				break
		if state == "idle" and sa == "flowing" and sb == "flowing":
			state = "flowing"
		hose.set_meta("ko_state", state)
		hose.set_meta("ko_fluid", fluid)
		hose.set_meta("ko_wall", wall)
		hose.set_meta("ko_time", _time)
		hose.set_meta("ko_band", _band)
		hose.set_meta("ko_temp", _temp)
		hose.set_meta("ko_target", _target)
		# Temperature tag rides on the hose feeding the tank being filled.
		var feeds_target: bool = state == "flowing" and ((a in _active_fvs) or (b in _active_fvs))
		hose.set_meta("ko_tag", feeds_target)
		var rev: bool = _end_depth(a) > _end_depth(b)
		hose.set_meta("ko_reverse", rev)
		hose.queue_redraw()
		tagged.append(hose)
		# The valves the hose is clamped to (kettle outlet, FV inlet…) become
		# visible, clickable handle valves for the rest of the knockout.
		var pts: PackedVector2Array = hose.path_points
		if pts.size() >= 2:
			var sv = hose.get("source_valve")
			var tv = hose.get("target_valve")
			# Wort leaves the upstream end and arrives at the downstream end.
			var into_hose_from_src: Vector2 = pts[1] - pts[0]
			var into_tgt: Vector2 = pts[pts.size() - 1] - pts[pts.size() - 2]
			if sv is TankValve:
				valves_now.append(sv)
				_tag_valve(sv, -into_hose_from_src if rev else into_hose_from_src)
			if tv is TankValve:
				valves_now.append(tv)
				_tag_valve(tv, -into_tgt if rev else into_tgt)
	for old in _tagged_hoses:
		if is_instance_valid(old) and old not in tagged:
			_untag_hose(old)
	_tagged_hoses = tagged
	# The kettle / whirlpool outlet itself, even before a hose shows up
	if bk_vessel != null and is_instance_valid(bk_vessel):
		var ov = bk_vessel.get_node_or_null("OutputValve")
		if ov is TankValve and ov not in valves_now:
			valves_now.append(ov)
			_tag_valve(ov, Vector2.DOWN)
	# Every fermentor on the KO network shows its bottom valve (X / open ▲)
	for f in _all_fvs:
		if f == null or not is_instance_valid(f):
			continue
		var bv = f.get_node_or_null("FrontValve")
		if bv is TankValve and bv not in valves_now:
			valves_now.append(bv)
			_tag_valve(bv, Vector2.UP)
	for old_v in _tagged_valves:
		if is_instance_valid(old_v) and old_v not in valves_now:
			_untag_valve(old_v)
	_tagged_valves = valves_now


## Valves clamped to KO hoses (TankValve on the kettle / fermentors).
var _tagged_valves: Array = []


## Lift a clickable valve above everything around it for the KO (with the
## viewport's picking sorted by z, the click lands on the valve — not the hose,
## tank or part behind it). Restored by _drop().
func _lift(n, dz: int = 60) -> void:
	if not n.has_meta("ko_z_orig"):
		n.set_meta("ko_z_orig", n.z_index)
		n.z_index = n.z_index + dz


func _drop(n) -> void:
	if n.has_meta("ko_z_orig"):
		n.z_index = int(n.get_meta("ko_z_orig"))
		n.remove_meta("ko_z_orig")


func _tag_valve(v, dir: Vector2) -> void:
	v.set_meta("ko_valve", "open" if v.is_open else "closed")
	v.set_meta("ko_dir", dir)
	_lift(v)
	if v.get_node_or_null("KoBadgeShape") == null:
		# A bigger click target over the badge (the fitting square alone is tiny)
		var cs := CollisionShape2D.new()
		cs.name = "KoBadgeShape"
		var rs := RectangleShape2D.new()
		rs.size = Vector2(30, 30)     # a bigger click target ON the valve
		cs.shape = rs
		cs.position = Vector2.ZERO
		v.add_child(cs)
	v.queue_redraw()


func _untag_valve(v) -> void:
	_drop(v)
	for k in ["ko_valve", "ko_dir"]:
		if v.has_meta(k):
			v.remove_meta(k)
	var cs = v.get_node_or_null("KoBadgeShape")
	if cs:
		cs.queue_free()
	v.queue_redraw()


func _resolve(owner, valve):
	if owner == null or not is_instance_valid(owner):
		return null
	return SwingPanel.resolve_endpoint(owner, valve.valve_id if valve != null and "valve_id" in valve else "")


func _on_network(n, part_states: Dictionary) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	return (bk_vessel != null and n == bk_vessel) or part_states.has(n.get_instance_id())


## State a hose sees at one end ("" = that end isn't on the KO network).
func _end_state(n, part_states: Dictionary, moving: bool, vessel_open: bool, deadheading: bool) -> String:
	if n == null or not is_instance_valid(n):
		return ""
	if bk_vessel != null and n == bk_vessel:
		if deadheading:
			return "deadhead"
		if not vessel_open:
			return "blocked"
		return "flowing" if moving else "idle"
	if part_states.has(n.get_instance_id()):
		return String(part_states[n.get_instance_id()])
	if n is FermentorTank:
		return ("flowing" if moving else "idle") if n in _active_fvs else "blocked"
	return ""


## How far downstream an end is: kettle first, parts by hop count, FVs last.
func _end_depth(n) -> int:
	if n == null or not is_instance_valid(n):
		return 1000
	if bk_vessel != null and n == bk_vessel:
		return -1
	if n is FermentorTank:
		return 100000
	return int(_depth.get(n.get_instance_id(), 500))


func _untag_hose(h) -> void:
	for k in META_KEYS + ["ko_reverse"]:
		if h.has_meta(k):
			h.remove_meta(k)
	h.queue_redraw()


# ── Flow direction ──────────────────────────────────────────────────────────

## BFS hop count from the kettle-side root part, used to tell which port the
## wort enters a part through.
func _compute_depth() -> void:
	_depth.clear()
	var root = _vis.get("_root_part") if _vis != null else null
	if root == null or not is_instance_valid(root):
		return
	var ids: Dictionary = {}
	for p in _parts:
		if is_instance_valid(p):
			ids[p.get_instance_id()] = true
	var queue: Array = [root]
	_depth[root.get_instance_id()] = 0
	while not queue.is_empty():
		var cur = queue.pop_front()
		var d: int = int(_depth[cur.get_instance_id()])
		for port in cur.ports:
			var nb = port.get("connected_to_part")
			if nb == null or not is_instance_valid(nb):
				continue
			var nid: int = nb.get_instance_id()
			if not ids.has(nid) or _depth.has(nid):
				continue
			_depth[nid] = d + 1
			queue.append(nb)


## Local-space unit vector the wort travels through this part.
func _flow_dir(p) -> Vector2:
	var positions: Array = p._get_port_positions()
	if positions.size() < 2:
		return Vector2.RIGHT
	var my_d: int = int(_depth.get(p.get_instance_id(), 0))
	var entry: int = -1
	for i in range(mini(p.ports.size(), positions.size())):
		var nb = p.ports[i].get("connected_to_part")
		if nb != null and is_instance_valid(nb) and int(_depth.get(nb.get_instance_id(), 999)) < my_d:
			entry = i
			break
	if entry < 0:
		# Root part: the kettle feeds the port that ISN'T connected to the next part.
		var root_port: int = int(_vis.get("_root_entry_port")) if _vis != null else -1
		entry = root_port if root_port >= 0 and root_port < positions.size() else 0
	var entry_pos: Vector2 = positions[entry]
	var out_sum := Vector2.ZERO
	for i in range(positions.size()):
		if i != entry:
			out_sum += positions[i]
	var out_avg: Vector2 = out_sum / float(positions.size() - 1)
	var v: Vector2 = out_avg - entry_pos
	return v.normalized() if v.length() > 0.01 else Vector2.RIGHT


## The color to draw a batch: a seltzer's own (real fruit), everything else by its SRM.
static func liquid_color(d: Dictionary, srm: float) -> Color:
	return Seltzer.color_of(d) if Seltzer.is_seltzer(d) else _srm_color(srm)

static func _srm_color(srm: float) -> Color:
	# Pale straw → amber → brown → near-black
	var t: float = clampf((srm - 2.0) / 38.0, 0.0, 1.0)
	if t < 0.25:
		return Color(0.95, 0.78, 0.30).lerp(Color(0.85, 0.55, 0.15), t / 0.25)
	if t < 0.6:
		return Color(0.85, 0.55, 0.15).lerp(Color(0.45, 0.22, 0.08), (t - 0.25) / 0.35)
	return Color(0.45, 0.22, 0.08).lerp(Color(0.12, 0.06, 0.03), (t - 0.6) / 0.4)
