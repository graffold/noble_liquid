# hose_ground.gd — Persistent hose lying on the ground between two valves
# After the player drags a hose and connects it, this node stays in the world.
# It draws the hose path and provides collision so that:
#   - Players can WALK OVER hoses (player doesn't collide with layer 4)
#   - Forklifts and pallet jacks are BLOCKED by hoses (they mask layer 4)
#
# Collision layer setup:
#   Layer 1 = player, forklifts, pallets, tanks (default)
#   Layer 4 = hoses on the ground (blocks vehicles, not players)
#
# FLOW VISUALIZATION:
#   When FlowVisualizer tags this hose with "flow_active" metadata,
#   the hose draws with a green glow and animated moving dots showing
#   the direction liquid flows. "flow_blocked" draws red dashed.
#   This gives the player a clear visual guideline of the active pathway.
#
# The hose can be disconnected by clicking on it or through a menu.
extends Node2D
class_name HoseGround

signal hose_disconnected(hose)

## The recorded path the player walked while dragging
var path_points: PackedVector2Array = PackedVector2Array()

## References to the connected valves and their owners (TankValve or PartPortProxy)
var source_valve: Node = null
var target_valve: Node = null
var source_owner: Node = null
var target_owner: Node = null

## If true, this hose connection is flagged as a bad idea (e.g. boil kettle → BBT).
## Draws the hose in red with a warning label.
var is_bad_idea: bool = false

## Visual settings
const HOSE_COLOR := Color(0.30, 0.30, 0.33, 0.85)
const HOSE_COLOR_BAD := Color(0.65, 0.20, 0.15, 0.90)
const HOSE_WIDTH: float = 5.0
const HOSE_OUTLINE_COLOR := Color(0.20, 0.20, 0.22, 0.6)
const HOSE_OUTLINE_COLOR_BAD := Color(0.45, 0.10, 0.08, 0.7)
const HOSE_OUTLINE_WIDTH: float = 7.0

## Flow visualization settings
const FLOW_GLOW_COLOR := Color(0.25, 0.75, 0.40, 0.30)    # green glow behind active flow
const FLOW_GLOW_WIDTH: float = 12.0
const FLOW_ACTIVE_COLOR := Color(0.25, 0.75, 0.40, 0.90)   # bright green for active hose
const FLOW_DOT_COLOR := Color(0.40, 0.90, 0.55, 0.95)      # moving dots (flow direction)
const FLOW_DOT_SPACING: float = 24.0                        # pixels between dots
const FLOW_DOT_RADIUS: float = 3.0
const FLOW_DOT_SPEED: float = 60.0                          # pixels per second
const FLOW_BLOCKED_COLOR := Color(0.70, 0.25, 0.20, 0.80)  # red for blocked path
const FLOW_BLOCKED_GLOW := Color(0.70, 0.25, 0.20, 0.20)   # dim red glow

## Animated flow dot offset (moves over time for flow direction animation)
var _flow_dot_offset: float = 0.0

## Collision bodies along the hose path (block forklifts/pallet jacks)
var _collision_bodies: Array = []

## Game-minute clock when this hose was laid on the floor (InspectionState: a hose
## left across the floor for over HOSE_MAX_HOURS is a trip hazard). -1 = set on _ready.
var laid_gm: float = -1.0

## Minutes this hose has been lying on the floor.
func minutes_on_floor() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or laid_gm < 0.0:
		return 0.0
	return float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day) - laid_gm

func _ready() -> void:
	# Draw below tanks but above the floor
	z_index = 0
	add_to_group("ground_hoses")
	if laid_gm < 0.0:
		var tm = get_node_or_null("/root/TimeManager")
		if tm:
			laid_gm = float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)

func _process(delta: float) -> void:
	# Animate the flow dots when flow is active
	if has_meta("flow_active") and get_meta("flow_active"):
		_flow_dot_offset += FLOW_DOT_SPEED * delta
		if _flow_dot_offset > FLOW_DOT_SPACING:
			_flow_dot_offset -= FLOW_DOT_SPACING
		queue_redraw()

## Set up the hose with its path and connection info.
## Call this right after creating the node, before adding to the scene tree.
func setup(points: PackedVector2Array, src_valve: Node, tgt_valve: Node,
		   src_owner: Node, tgt_owner: Node) -> void:
	path_points = points
	source_valve = src_valve
	target_valve = tgt_valve
	source_owner = src_owner
	target_owner = tgt_owner

	# Build collision segments after we're in the tree
	call_deferred("_build_collision")

## Create StaticBody2D segments along the hose path to block vehicles.
## Uses collision layer 4 so only vehicles that mask layer 4 are blocked.
func _build_collision() -> void:
	if path_points.size() < 2:
		return

	# Place collision rectangles along each segment of the path
	for i in range(path_points.size() - 1):
		var from_world = path_points[i]
		var to_world = path_points[i + 1]
		var segment_vec = to_world - from_world
		var segment_len = segment_vec.length()

		if segment_len < 2.0:
			continue  # skip tiny segments

		var body = StaticBody2D.new()
		body.name = "HoseSeg_%d" % i

		# Set collision to layer 4 ONLY (not layer 1)
		# This means players (who mask layer 1) walk right over it,
		# but forklifts/pallet jacks (who we'll add layer 4 to their mask) get blocked.
		body.collision_layer = 8  # layer 4 (layers are 1-indexed, bits are 0-indexed: layer 4 = bit 3 = value 8)
		body.collision_mask = 0   # static body doesn't need to detect anything

		var col_shape = CollisionShape2D.new()
		var shape = RectangleShape2D.new()
		# Width of the hose, length of this segment
		shape.size = Vector2(segment_len, HOSE_WIDTH + 4.0)
		col_shape.shape = shape

		body.add_child(col_shape)

		# Position at the midpoint of the segment, rotated to match
		var midpoint = (from_world + to_world) / 2.0
		body.global_position = midpoint
		body.rotation = segment_vec.angle()

		add_child(body)
		_collision_bodies.append(body)

func _draw() -> void:
	if path_points.size() < 2:
		return

	# Convert world positions to local positions for drawing
	var local_points = PackedVector2Array()
	for wp in path_points:
		local_points.append(to_local(wp))

	# Knockout running in the brewery: see-through hose coloured by flow state
	# (set by KoPathwayOverlay — same language as the pipes).
	if has_meta("ko_state") and String(get_meta("ko_state")) != "idle":
		_draw_ko(local_points)
		return

	# Check flow state (set by FlowVisualizer via metadata)
	var is_flow_active: bool = has_meta("flow_active") and get_meta("flow_active")
	var is_flow_blocked: bool = has_meta("flow_blocked") and get_meta("flow_blocked")

	# ── Flow Active: green glow + animated directional dots ──
	if is_flow_active:
		# Glow behind the hose (wide, soft green)
		draw_polyline(local_points, FLOW_GLOW_COLOR, FLOW_GLOW_WIDTH, true)
		# Bright green hose
		draw_polyline(local_points, FLOW_ACTIVE_COLOR, HOSE_WIDTH, true)
		# Green connection dots at each end
		draw_circle(local_points[0], 5.0, FLOW_ACTIVE_COLOR)
		draw_circle(local_points[local_points.size() - 1], 5.0, FLOW_ACTIVE_COLOR)

		# ── Animated flow dots (show direction) ──
		_draw_flow_dots(local_points)
		return

	# ── Flow Blocked: red dashed line ──
	if is_flow_blocked:
		# Dim red glow
		draw_polyline(local_points, FLOW_BLOCKED_GLOW, FLOW_GLOW_WIDTH, true)
		# Red dashed hose (using segments)
		_draw_dashed_line(local_points, FLOW_BLOCKED_COLOR, HOSE_WIDTH, 8.0, 5.0)
		# Red end dots
		draw_circle(local_points[0], 5.0, FLOW_BLOCKED_COLOR)
		draw_circle(local_points[local_points.size() - 1], 5.0, FLOW_BLOCKED_COLOR)

		# Draw X at the first point (near the closed valve)
		var block_pos = local_points[0]
		var x_size = 6.0
		draw_line(block_pos + Vector2(-x_size, -x_size), block_pos + Vector2(x_size, x_size),
			Color(0.85, 0.20, 0.15), 2.5)
		draw_line(block_pos + Vector2(x_size, -x_size), block_pos + Vector2(-x_size, x_size),
			Color(0.85, 0.20, 0.15), 2.5)
		return

	# ── Normal (no flow): default grey appearance ──
	var in_sour: bool = get_tree().current_scene != null and get_tree().current_scene.name == "SourWarehouse"
	var outline_col = HOSE_OUTLINE_COLOR_BAD if is_bad_idea else HOSE_OUTLINE_COLOR
	var hose_col = HOSE_COLOR_BAD if is_bad_idea else (Color(0.95, 0.45, 0.10, 0.9) if in_sour else HOSE_COLOR)
	var end_col = Color(0.7, 0.20, 0.15) if is_bad_idea else Color(0.45, 0.42, 0.35)

	# Draw outline first (slightly wider, darker)
	draw_polyline(local_points, outline_col, HOSE_OUTLINE_WIDTH, true)
	# Draw the hose on top
	draw_polyline(local_points, hose_col, HOSE_WIDTH, true)

	# Draw connection circles at each end
	if local_points.size() >= 2:
		draw_circle(local_points[0], 5.0, end_col)
		draw_circle(local_points[local_points.size() - 1], 5.0, end_col)

	# Draw red warning label at the midpoint of the hose
	if is_bad_idea and local_points.size() >= 2:
		var mid_idx: int = local_points.size() / 2
		var mid_pos = local_points[mid_idx]
		draw_string(ThemeDB.fallback_font,
			Vector2(mid_pos.x - 40, mid_pos.y - 10),
			"Not a Good Idea",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color(0.95, 0.20, 0.15, 0.95))

## Knockout look (see KoFx): a clear hose you can see the beer through.
##   flowing   neutral clear wall, beer dashes marching the way it flows,
##             steam if too hot / frost if too cold, temp tag on the FV feed
##   dead_leg  amber dashed wall, beer sitting still (lost)
##   blocked   red dashed, EMPTY
##   deadhead  pulsing red wall, beer trapped
func _draw_ko(pts: PackedVector2Array) -> void:
	var state: String = String(get_meta("ko_state"))
	var t: float = float(get_meta("ko_time", 0.0))
	var fluid: Color = get_meta("ko_fluid", Color(0.77, 0.48, 0.17))
	var reverse: bool = bool(get_meta("ko_reverse", false))
	var band: String = String(get_meta("ko_band", "ok"))
	match state:
		"flowing":
			# Clear hose, beer moving. The outline stays NEUTRAL — temperature is
			# shown by steam / frost and the tag, never by red.
			draw_polyline(pts, Color(0.15, 0.15, 0.17, 0.55), HOSE_OUTLINE_WIDTH + 3.0, true)
			draw_polyline(pts, KoFx.GLASS, HOSE_OUTLINE_WIDTH + 1.0, true)
			_draw_ko_dashes(pts, Color(fluid.r, fluid.g, fluid.b, 0.95), t, reverse)
			for i in range(pts.size() - 1):
				KoFx.temp_effect(self, pts[i], pts[i + 1], band, t)
			# (The temperature tag rides on the FILLING marker over the tank —
			# hoses draw under tanks, so a tag here could get hidden.)
		"dead_leg":
			draw_polyline(pts, Color(0.15, 0.15, 0.17, 0.4), HOSE_OUTLINE_WIDTH + 3.0, true)
			_draw_dashed_line(pts, KoFx.DEAD_LEG, HOSE_OUTLINE_WIDTH, 6.0, 4.0)
			draw_polyline(pts, Color(fluid.r, fluid.g, fluid.b, 0.55), 3.0, true)
		"blocked":
			# Empty, dashed — no symbol (the closed valve is the cause)
			_draw_dashed_line(pts, KoFx.BLOCKED, HOSE_OUTLINE_WIDTH, 8.0, 5.0)
		"deadhead":
			draw_polyline(pts, Color(0.15, 0.15, 0.17, 0.55), HOSE_OUTLINE_WIDTH + 3.0, true)
			var pulse: float = 0.35 + 0.45 * (0.5 + 0.5 * sin(t * 12.0))
			draw_polyline(pts, Color(0.89, 0.29, 0.29, pulse), HOSE_OUTLINE_WIDTH + 2.0, true)
			draw_polyline(pts, Color(fluid.r, fluid.g, fluid.b, 0.7), 3.0, true)
	draw_circle(pts[0], 4.0, Color(0.45, 0.42, 0.35))
	draw_circle(pts[pts.size() - 1], 4.0, Color(0.45, 0.42, 0.35))


## Beer dashes travelling along the hose (source → target, or reversed).
func _draw_ko_dashes(pts: PackedVector2Array, col: Color, t: float, reverse: bool) -> void:
	var cum: Array = [0.0]
	var total: float = 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
		cum.append(total)
	if total < 1.0:
		return
	var period: float = 12.0
	var dash: float = 7.0
	var shift: float = fmod(t * 45.0, period)
	var s: float = shift - period
	while s < total:
		var s0: float = maxf(s, 0.0)
		var s1: float = minf(s + dash, total)
		if s1 > s0:
			var d0: float = total - s1 if reverse else s0
			var d1: float = total - s0 if reverse else s1
			draw_line(_point_at_distance(pts, cum, d0), _point_at_distance(pts, cum, d1), col, 3.5)
		s += period


## Draw animated dots along the hose path to show flow direction.
## Dots move from source → target, giving a clear visual of which way liquid goes.
func _draw_flow_dots(local_points: PackedVector2Array) -> void:
	if local_points.size() < 2:
		return

	# Calculate cumulative distances along the path
	var cumulative_dist: Array = [0.0]
	var total_dist: float = 0.0
	for i in range(1, local_points.size()):
		var seg_len = local_points[i].distance_to(local_points[i - 1])
		total_dist += seg_len
		cumulative_dist.append(total_dist)

	if total_dist < FLOW_DOT_SPACING:
		# Hose is too short for dots — just draw one at the middle
		var mid = (local_points[0] + local_points[local_points.size() - 1]) / 2.0
		draw_circle(mid, FLOW_DOT_RADIUS, FLOW_DOT_COLOR)
		return

	# Place dots at regular intervals, offset by the animated _flow_dot_offset
	var dist = _flow_dot_offset
	while dist < total_dist:
		var pos = _point_at_distance(local_points, cumulative_dist, dist)
		draw_circle(pos, FLOW_DOT_RADIUS, FLOW_DOT_COLOR)

		# Draw a tiny arrow head to make direction clearer
		if dist + 4.0 < total_dist:
			var ahead = _point_at_distance(local_points, cumulative_dist, dist + 4.0)
			var dir = (ahead - pos).normalized()
			var perp = Vector2(-dir.y, dir.x)
			var arrow_size = 2.5
			draw_line(pos - dir * arrow_size + perp * arrow_size, pos + dir * 2.0,
				FLOW_DOT_COLOR, 1.5)
			draw_line(pos - dir * arrow_size - perp * arrow_size, pos + dir * 2.0,
				FLOW_DOT_COLOR, 1.5)

		dist += FLOW_DOT_SPACING

## Get the 2D position at a given distance along the polyline.
func _point_at_distance(points: PackedVector2Array, cumulative: Array, dist: float) -> Vector2:
	for i in range(1, points.size()):
		if cumulative[i] >= dist:
			var seg_start = cumulative[i - 1]
			var seg_len = cumulative[i] - seg_start
			if seg_len < 0.001:
				return points[i]
			var t = (dist - seg_start) / seg_len
			return points[i - 1].lerp(points[i], t)
	return points[points.size() - 1]

## Draw a dashed polyline (for blocked flow paths).
func _draw_dashed_line(points: PackedVector2Array, color: Color, width: float,
		dash_len: float, gap_len: float) -> void:
	if points.size() < 2:
		return

	var drawing: bool = true
	var remaining: float = dash_len
	var i: int = 0
	var t: float = 0.0  # position within segment [0, 1]

	while i < points.size() - 1:
		var seg_start = points[i].lerp(points[i + 1], t)
		var seg_end = points[i + 1]
		var seg_vec = seg_end - seg_start
		var seg_len = seg_vec.length()

		if seg_len < 0.5:
			i += 1
			t = 0.0
			continue

		if remaining <= seg_len:
			# This segment is longer than what's left of the dash/gap
			var end_point = seg_start + seg_vec.normalized() * remaining
			if drawing:
				draw_line(seg_start, end_point, color, width)
			t += remaining / points[i].distance_to(points[i + 1])
			drawing = not drawing
			remaining = dash_len if drawing else gap_len
		else:
			# Draw the rest of this segment
			if drawing:
				draw_line(seg_start, seg_end, color, width)
			remaining -= seg_len
			i += 1
			t = 0.0

## Disconnect and remove this hose from the world.
func disconnect_hose() -> void:
	# Detach from valves
	if source_valve and is_instance_valid(source_valve):
		source_valve.detach_hose()
	if target_valve and is_instance_valid(target_valve):
		target_valve.detach_hose()

	# Unregister from HoseSystem
	_unregister_from_hose_system()

	hose_disconnected.emit(self)
	print("[HoseGround] Disconnected hose: %s → %s" % [
		source_owner.name if source_owner else "?",
		target_owner.name if target_owner else "?"])
	queue_free()

func _unregister_from_hose_system() -> void:
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return
	var hs = hs_nodes[0]

	# Only disconnect the specific ports used by THIS hose connection.
	# We match by owner + valve_id to avoid nuking other connections on multi-port parts.
	var src_valve_id = source_valve.valve_id if source_valve and is_instance_valid(source_valve) and "valve_id" in source_valve else ""
	var tgt_valve_id = target_valve.valve_id if target_valve and is_instance_valid(target_valve) and "valve_id" in target_valve else ""

	if source_owner and is_instance_valid(source_owner):
		var owner_ports = hs.get_ports_for_owner(source_owner)
		for port in owner_ports:
			if port.is_occupied and (src_valve_id == "" or port.valve_id == src_valve_id):
				hs.disconnect_port(port.port_id)
				break  # Only disconnect this one port
	if target_owner and is_instance_valid(target_owner):
		var owner_ports = hs.get_ports_for_owner(target_owner)
		for port in owner_ports:
			if port.is_occupied and (tgt_valve_id == "" or port.valve_id == tgt_valve_id):
				hs.disconnect_port(port.port_id)
				break  # Only disconnect this one port
