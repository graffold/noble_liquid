# auto_forklift.gd — Automated pallet mover (AGV) for the auto pallet cells.
#
# A low robot that drives UNDER a pallet, lifts it and carries it. It serves every
# automated packaging line (50 BBL tiers +, PackagingLineSpec "auto"):
#
#   OUTFEED → COOLER   Full case pallets on a line's outfeed conveyor go into the
#                      cold box. They STACK 2 high on another case pallet there
#                      (same beer first), else take a free floor spot.
#   STORAGE → INFEED   Free spots on a line's empties infeed conveyor get a pallet
#                      of the right empties (cans / bottles) from the Keg / Can /
#                      Bottle Storage row; the storage home spot restocks at once.
#
# It routes around walls and equipment on a grid (AStarGrid2D built from the
# physics world), so it finds the cold room door by itself. Jobs go to whatever is
# most urgent (a backed-up outfeed or a line about to run out of empties). When
# there's nothing to do it parks at its dock.
#
# Several AGVs share the work: pallets and conveyor spots are CLAIMED so two robots
# never chase the same job. Owned AGVs + docks persist in FixtureMover.agvs.
extends Node2D
class_name AutoForklift

const SPEED := 360.0          # px / real second
const TURN := 10.0            # heading lerp rate
const CELL := 20.0            # path grid
const INFLATE := 24.0         # obstacle clearance (half the robot + a little)
const LIFT_TIME := 0.45       # s to lift / set down
const BODY := Vector2(44, 58)
const JOB_POLL := 0.5

enum State { IDLE, TO_PICK, LIFTING, TO_DROP, LOWERING }

var speed := SPEED
var dock: Vector2 = Vector2.ZERO
var state: int = State.IDLE
var job: Dictionary = {}
var carried: Pallet = null
var status_text: String = "Idle"

var _path: PackedVector2Array = PackedVector2Array()
var _heading: float = 0.0
var _timer: float = 0.0
var _poll: float = 0.0
var _blink: float = 0.0

## Global claims so robots don't double up: pallet instance id / "line_id:x:y" spot keys.
static var _claims: Dictionary = {}

## Jobs this robot couldn't route to: key -> msec when it may retry. Stops it from
## picking up / setting down the same pallet forever when an aisle is blocked.
const BLOCKED_RETRY_MS := 10000
var _blocked: Dictionary = {}

func _job_key(kind: String, line) -> String:
	return "%s:%d" % [kind, line.get_instance_id()]

func _is_blocked(kind: String, line) -> bool:
	var k := _job_key(kind, line)
	return _blocked.has(k) and Time.get_ticks_msec() < int(_blocked[k])

func _block_job(why: String) -> void:
	if job.is_empty() or job.get("line") == null:
		return
	_blocked[_job_key(job.kind, job.line)] = Time.get_ticks_msec() + BLOCKED_RETRY_MS
	status_text = "Can't reach %s (%s) — check the aisles" % [job.line.line_name, why]
	print("[AGV] %s: %s" % [name, status_text])


func _ready() -> void:
	add_to_group("auto_forklifts")
	z_index = 3
	if dock == Vector2.ZERO:
		dock = global_position


func _physics_process(delta: float) -> void:
	_blink += delta
	match state:
		State.IDLE:
			_poll -= delta
			if _poll <= 0.0:
				_poll = JOB_POLL
				if not _pick_job():
					if not status_text.begins_with("Can't reach") and not status_text.begins_with("Cooler full"):
						status_text = "Idle at dock"
					elif _blocked.values().all(func(t): return Time.get_ticks_msec() >= int(t)) \
							and not status_text.begins_with("Cooler full"):
						status_text = "Idle at dock"
					if global_position.distance_to(dock) > 4.0 and _path.is_empty():
						if not _set_path_to(dock):
							_poll = 3.0   # dock boxed in — don't re-plan every half second
			_follow_path(delta)
		State.TO_PICK:
			if not _job_still_valid():
				_abort("job gone")
			elif _follow_path(delta):
				state = State.LIFTING
				_timer = LIFT_TIME
		State.LIFTING:
			_timer -= delta
			if _timer <= 0.0:
				_lift()
		State.TO_DROP:
			_carry_pallet()
			if _follow_path(delta):
				state = State.LOWERING
				_timer = LIFT_TIME
		State.LOWERING:
			_carry_pallet()
			_timer -= delta
			if _timer <= 0.0:
				_set_down()
	queue_redraw()


# ─────────────────────────────────────────────────────────────────────────────
# Jobs
# ─────────────────────────────────────────────────────────────────────────────

func _auto_lines() -> Array:
	var out: Array = []
	for pl in get_tree().get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and pl.is_automated() and pl._run != null:
			out.append(pl)
	return out


## Choose the most urgent job and start it. Returns true if one started.
func _pick_job() -> bool:
	var best: Dictionary = {}
	var best_u := 0.0
	for line in _auto_lines():
		var outs: Array = line._lanes.filter(func(l): return l.is_output)
		var ins: Array = line._lanes.filter(func(l): return not l.is_output)
		var full := outs.filter(func(l): return l.pallet != null).size()
		# Outfeed → cooler: urgency grows as the outfeed backs up
		for l in outs:
			if _is_blocked("outfeed", line):
				break
			var p = l.pallet
			if p == null or not is_instance_valid(p) or p.is_being_moved or _claimed(p):
				continue
			# a backed-up outfeed is what STOPS a line, so it outranks topping up empties
			var u := 1.0 + 1.5 * float(full) / maxf(1.0, float(outs.size()))
			if u > best_u:
				best_u = u
				best = {"kind": "outfeed", "line": line, "pallet": p}
			break
		# Storage → infeed: urgency grows as the line runs short of empties
		var staged := ins.filter(func(l): return l.pallet != null).size()
		var on_pads: int = line._seated(false).size()
		for l in ins:
			if _is_blocked("infeed", line):
				break
			if l.pallet != null or _claimed(_spot_key(line, l.offset)):
				continue
			var src = _find_empties(line._run.expected_empties_var())
			if src == null:
				break
			var u2 := 0.6 + (1.0 - float(staged) / maxf(1.0, float(ins.size())))
			if on_pads == 0:
				u2 += 1.0
			if u2 > best_u:
				best_u = u2
				best = {"kind": "infeed", "line": line, "pallet": src, "spot": l.offset}
			break
	if best.is_empty():
		return false
	if best.kind == "outfeed":
		var dest := _cooler_destination(best.pallet)
		if dest.is_empty():
			status_text = "Cooler full — can't take pallets"
			return false
		best.merge(dest)
	_start(best)
	return true


func _start(j: Dictionary) -> void:
	job = j
	_claim(j.pallet)
	if j.has("spot"):
		_claim(_spot_key(j.line, j.spot))
	if j.has("stack_on") and j.stack_on != null:
		_claim(j.stack_on)
	if j.has("drop_pos"):
		_claim(_pos_key(j.drop_pos))
	if not _set_path_to(j.pallet.global_position, j.pallet):
		_block_job("no route to the pallet")
		_abort("no route to pallet")
		return
	state = State.TO_PICK
	status_text = ("Taking full pallet to the cooler" if j.kind == "outfeed"
		else "Bringing empties to %s" % j.line.line_name)


func _job_still_valid() -> bool:
	return not job.is_empty() and job.pallet != null and is_instance_valid(job.pallet) \
		and not job.pallet.is_being_moved


func _lift() -> void:
	var p: Pallet = job.pallet
	if p == null or not is_instance_valid(p) or p.is_being_moved:
		_abort("pallet gone")
		return
	p = p.top_of_stack()
	p.unstack_from_below()
	carried = p
	p.is_being_moved = true      # lines / lanes release it
	p.carried_by = self
	p.sync_to_physics = false
	for c in p.get_children():
		if c is CollisionShape2D:
			c.disabled = true
	p.z_index = z_index + 1
	var to: Vector2 = job.drop_pos if job.kind == "outfeed" else job.line.global_position + job.spot
	if job.kind == "outfeed" and job.get("stack_on") != null and is_instance_valid(job.stack_on):
		to = job.stack_on.global_position
	if not _set_path_to(to, job.get("stack_on")):
		_block_job("no route to the drop spot")
		var keep := status_text
		_drop_here()
		status_text = keep
		return
	state = State.TO_DROP


func _set_down() -> void:
	var p := carried
	if p == null or not is_instance_valid(p):
		_finish()
		return
	if job.kind == "infeed":
		# Spot taken meanwhile? Use another free infeed spot on that line, else here.
		var spot: Vector2 = job.spot
		var lane = _lane_at(job.line, spot)
		if lane == null or lane.pallet != null:
			lane = null
			for l in job.line._lanes:
				if not l.is_output and l.pallet == null:
					lane = l
					break
		_release_carried(lane.offset + job.line.global_position if lane != null else global_position)
		# The storage row's home spot is now empty → it restocks straight away
		# (normally it only refills on the hour).
		var km = get_tree().get_first_node_in_group("keg_storage_manager")
		if km and km.has_method("_check_and_respawn"):
			km._check_and_respawn()
	else:
		var bottom = job.get("stack_on")
		if bottom != null and is_instance_valid(bottom) and bottom.top_of_stack().can_take_beer_stack(p):
			_release_carried(bottom.global_position)
			p.stack_on(bottom.top_of_stack())
		else:
			_release_carried(job.drop_pos)
	_finish()


func _drop_here() -> void:
	_release_carried(global_position)
	_finish()


func _release_carried(at: Vector2) -> void:
	var p := carried
	carried = null
	if p == null or not is_instance_valid(p):
		return
	p.global_position = at
	p.rotation = 0.0
	p.z_index = 0
	p.is_being_moved = false
	p.carried_by = null
	p.sync_to_physics = true
	for c in p.get_children():
		if c is CollisionShape2D:
			c.set_deferred("disabled", false)


func _finish() -> void:
	_unclaim_job()
	job = {}
	_path = PackedVector2Array()
	state = State.IDLE
	status_text = "Idle"
	_poll = 0.0


func _abort(why: String) -> void:
	if carried != null:
		_drop_here()
		return
	print("[AGV] %s: job dropped (%s)" % [name, why])
	_finish()


func _carry_pallet() -> void:
	if carried != null and is_instance_valid(carried):
		carried.global_position = global_position + Vector2(0, -12)   # sits on the lift deck


# ─────────────────────────────────────────────────────────────────────────────
# Finding things
# ─────────────────────────────────────────────────────────────────────────────

## Nearest free pallet of `cargo` empties that isn't already on a line.
func _find_empties(cargo: String) -> Variant:
	var best = null
	var best_d := INF
	for node in get_tree().get_nodes_in_group("pallets"):
		var p := node as Pallet
		if p == null or p.is_being_moved or p.cargo_var != cargo or p.is_empty() or _claimed(p):
			continue
		if _on_any_line(p):
			continue
		var d := global_position.distance_to(p.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


func _on_any_line(p) -> bool:
	for pl in get_tree().get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and (pl._seated_slot(p) != null or pl._on_lane(p)):
			return true
	return false


## Where a full case pallet goes in the cooler: {"stack_on": Pallet} on top of a
## case pallet already there (same beer preferred), else {"drop_pos": Vector2} on a
## free floor spot. {} when the cooler is full.
func _cooler_destination(p: Pallet) -> Dictionary:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg == null or not sg.has_method("cold_box_rect"):
		return {}
	var room: Rect2 = sg.cold_box_rect()
	var beer := _beer_of(p)
	var fallback = null
	for node in get_tree().get_nodes_in_group("pallets"):
		var b := node as Pallet
		if b == null or b == p or b.is_being_moved or _claimed(b) or not room.has_point(b.global_position):
			continue
		if b.stacked_on != null or not b.can_take_beer_stack(p):
			continue
		if _beer_of(b) == beer:
			return {"stack_on": b, "drop_pos": b.global_position}
		if fallback == null:
			fallback = b
	# Prefer a free floor spot over mixing beers in one stack.
	var spot = _free_cooler_spot(room)
	if spot != null:
		return {"stack_on": null, "drop_pos": spot}
	if fallback != null:
		return {"stack_on": fallback, "drop_pos": fallback.global_position}
	return {}


func _beer_of(p) -> String:
	if p.has_meta("packaged_beer_data"):
		var d = p.get_meta("packaged_beer_data")
		if d is Dictionary:
			return str(d.get("recipe_name", ""))
	return ""


## A clear pallet-sized floor spot inside the cold room (rows from the back wall).
func _free_cooler_spot(room: Rect2) -> Variant:
	var space := get_world_2d().direct_space_state
	var shape := RectangleShape2D.new()
	shape.size = Vector2(Pallet.PALLET_WIDTH + 10, Pallet.PALLET_DEPTH + 10)
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.collision_mask = 1
	q.collide_with_areas = false
	var comp = get_tree().get_first_node_in_group("competition_entry_zone")
	var inner := room.grow(-12.0)
	var y := inner.position.y + shape.size.y * 0.5
	while y + shape.size.y * 0.5 <= inner.end.y:
		var x := inner.position.x + shape.size.x * 0.5
		while x + shape.size.x * 0.5 <= inner.end.x:
			var c := Vector2(x, y)
			x += 10.0
			if comp != null and is_instance_valid(comp) and comp.global_position.distance_to(c) < 110.0:
				continue   # never drop beer on the competition entry spot
			if _claimed(_pos_key(c)) or _near_claimed_pos(c):
				continue
			q.transform = Transform2D(0.0, c)
			if space.intersect_shape(q, 1).is_empty():
				return c
		y += 10.0
	return null


func _lane_at(line, offset: Vector2) -> Variant:
	for l in line._lanes:
		if l.offset == offset:
			return l
	return null


# ─────────────────────────────────────────────────────────────────────────────
# Claims (shared between robots)
# ─────────────────────────────────────────────────────────────────────────────

func _spot_key(line, offset: Vector2) -> String:
	return "%d:%d:%d" % [line.get_instance_id(), int(offset.x), int(offset.y)]

func _pos_key(p: Vector2) -> String:
	return "pos:%d:%d" % [int(p.x), int(p.y)]

func _key(thing) -> String:
	if thing is String:
		return thing
	return "id:%d" % thing.get_instance_id()

func _claim(thing) -> void:
	if thing != null:
		_claims[_key(thing)] = get_instance_id()

func _claimed(thing) -> bool:
	if thing == null:
		return false
	var k := _key(thing)
	return _claims.has(k) and _claims[k] != get_instance_id()

func _near_claimed_pos(c: Vector2) -> bool:
	for k in _claims:
		if str(k).begins_with("pos:"):
			var parts := str(k).split(":")
			if Vector2(float(parts[1]), float(parts[2])).distance_to(c) < 95.0:
				return true
	return false

func _unclaim_job() -> void:
	var mine := get_instance_id()
	for k in _claims.keys():
		if _claims[k] == mine:
			_claims.erase(k)

func _exit_tree() -> void:
	_unclaim_job()


# ─────────────────────────────────────────────────────────────────────────────
# Routing (AStarGrid2D over the physics world)
# ─────────────────────────────────────────────────────────────────────────────

## Plan a route to `goal`. `ignore` = a pallet that may sit on the goal (the one
## we're fetching / stacking on). Returns false when there's no way there.
func _set_path_to(goal: Vector2, ignore = null) -> bool:
	var region := _route_region()
	var cols := int(ceil(region.size.x / CELL))
	var rows := int(ceil(region.size.y / CELL))
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, cols, rows)
	grid.cell_size = Vector2(CELL, CELL)
	grid.offset = region.position + Vector2(CELL, CELL) * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var space := get_world_2d().direct_space_state
	var shape := RectangleShape2D.new()
	shape.size = Vector2(CELL + INFLATE * 2.0, CELL + INFLATE * 2.0)
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.collision_mask = 1
	q.collide_with_areas = false
	for cy in rows:
		for cx in cols:
			var c := grid.offset + Vector2(cx, cy) * CELL
			q.transform = Transform2D(0.0, c)
			for hit in space.intersect_shape(q, 8):
				var col = hit.get("collider")
				if col == null or col == carried or col == ignore or col is CharacterBody2D:
					continue
				if col is Pallet and ignore != null and (col as Pallet).global_position.distance_to(goal) < 8.0:
					continue
				grid.set_point_solid(Vector2i(cx, cy), true)
				break
	var a := _cell_of(global_position, region, cols, rows)
	var b := _cell_of(goal, region, cols, rows)
	# The robot drives UNDER pallets: right after setting one down it is standing
	# beneath it, and a pick-up / stack goal is a pallet. Clear a pallet-sized patch
	# around both ends so it can drive out from under / in under.
	for end in [a, b]:
		for dy in range(-3, 4):
			for dx in range(-2, 3):
				var cc: Vector2i = end + Vector2i(dx, dy)
				if grid.is_in_boundsv(cc):
					grid.set_point_solid(cc, false)
	var pts := grid.get_point_path(a, b)
	if pts.is_empty():
		_path = PackedVector2Array()
		return false
	pts[0] = global_position
	pts.append(goal)
	_path = pts
	return true


func _route_region() -> Rect2:
	var r := Rect2(global_position - Vector2(400, 400), Vector2(800, 800))
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm and vmm.has_method("brewery_bounds"):
		r = vmm.brewery_bounds().grow(40.0)
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("cold_box_rect"):
		r = r.merge(sg.cold_box_rect().grow(40.0))
	for pl in get_tree().get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine:
			var rr: Rect2 = pl.reserved_rect()
			r = r.merge(Rect2(pl.global_position + rr.position, rr.size).grow(60.0))
	return r.merge(Rect2(global_position, Vector2.ONE)).merge(Rect2(dock, Vector2.ONE))


func _cell_of(p: Vector2, region: Rect2, cols: int, rows: int) -> Vector2i:
	var c := ((p - region.position) / CELL).floor()
	return Vector2i(clampi(int(c.x), 0, cols - 1), clampi(int(c.y), 0, rows - 1))


## Advance along the route. Returns true once the end is reached.
func _follow_path(delta: float) -> bool:
	if _path.is_empty():
		return true
	var step := speed * delta
	while step > 0.0 and not _path.is_empty():
		var tgt: Vector2 = _path[0]
		var to := tgt - global_position
		var d := to.length()
		if d > 0.5:
			_heading = lerp_angle(_heading, to.angle() + PI * 0.5, minf(1.0, TURN * delta))
		if d <= step:
			global_position = tgt
			step -= d
			_path.remove_at(0)
		else:
			global_position += to / d * step
			step = 0.0
	return _path.is_empty()


# ─────────────────────────────────────────────────────────────────────────────
# Look: a low blue AGV with yellow/black bumpers, lidar puck and a beacon
# ─────────────────────────────────────────────────────────────────────────────

## Blender sprites (art work/packaging 3d/build_packaging.py → agv_0..7): frame i
## faces i*45° clockwise from north. Anchored on the floor point under its centre.
const ART_DIR := "res://assets/brewery/packaging/"
static var _agv_tex: Array = []
static var _agv_meta: Dictionary = {}

static func _load_agv_art() -> void:
	if not _agv_tex.is_empty():
		return
	var f := FileAccess.open(ART_DIR + "packaging_meta.json", FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			_agv_meta = d
	for i in 8:
		var p := ART_DIR + "agv_%d.png" % i
		_agv_tex.append(load(p) if ResourceLoader.exists(p) else null)

func _draw() -> void:
	_load_agv_art()
	var i := posmod(int(round(_heading / (PI / 4.0))), 8)
	var t: Texture2D = _agv_tex[i] if i < _agv_tex.size() else null
	var m: Dictionary = _agv_meta.get("agv_%d" % i, {})
	if t != null and not m.is_empty():
		var anc := Vector2(float(m["anchor"][0]), float(m["anchor"][1])) * 0.5
		draw_texture_rect(t, Rect2(-anc, t.get_size() * 0.5), false)
		# beacon: orange flashing while working, steady green when idle
		var moving := state != State.IDLE or not _path.is_empty()
		var lit := (fmod(_blink, 0.6) < 0.3) if moving else true
		var b := Vector2(0.30, 0.43).rotated(_heading) * 54.68     # rear-right corner (screen y = south), metres → px
		var bp := Vector2(b.x, b.y) + Vector2(0, -17.0)
		var bc := Color(1.0, 0.6, 0.1) if moving else Color(0.3, 0.9, 0.4)
		if lit:
			draw_circle(bp, 3.2, Color(bc, 0.35))
			draw_circle(bp, 1.8, bc)
		return
	draw_set_transform(Vector2.ZERO, _heading, Vector2.ONE)
	var r := Rect2(-BODY * 0.5, BODY)
	draw_rect(Rect2(r.position + Vector2(2, 3), r.size), Color(0, 0, 0, 0.35))   # shadow
	draw_rect(r, Color(0.13, 0.33, 0.62))
	draw_rect(r.grow(-4.0), Color(0.86, 0.88, 0.90))
	draw_rect(Rect2(r.position + Vector2(8, 10), r.size - Vector2(16, 20)), Color(0.20, 0.42, 0.72))
	# bumpers front + back
	for yb in [r.position.y, r.end.y - 4.0]:
		var x := r.position.x
		var on := true
		while x < r.end.x:
			var x2 := minf(x + 6.0, r.end.x)
			draw_rect(Rect2(x, yb, x2 - x, 4.0), Color(0.95, 0.80, 0.15) if on else Color(0.1, 0.1, 0.1))
			on = not on
			x = x2
	# lidar puck (spinning sweep)
	var lp := Vector2(0, r.position.y + 9)
	draw_circle(lp, 5.0, Color(0.12, 0.12, 0.14))
	var a := _blink * 6.0
	draw_line(lp, lp + Vector2(cos(a), sin(a)) * 5.0, Color(0.4, 0.95, 1.0), 1.5)
	# beacon: orange flashing while working, steady green when idle
	var moving := state != State.IDLE or not _path.is_empty()
	var lit := (fmod(_blink, 0.6) < 0.3) if moving else true
	var bc := Color(1.0, 0.6, 0.1) if moving else Color(0.3, 0.9, 0.4)
	draw_circle(Vector2(0, r.end.y - 10), 4.0, bc if lit else bc.darkened(0.6))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ─────────────────────────────────────────────────────────────────────────────
# Fleet: spawn owned robots in the brewery, buy more
# ─────────────────────────────────────────────────────────────────────────────

const PRICE := 60_000.0
const MAX_FLEET := 4

## Spawn the robots FixtureMover says the player owns (once per scene load).
static func ensure_fleet(tree: SceneTree) -> void:
	var fm = tree.root.get_node_or_null("FixtureMover")
	var scene := tree.current_scene
	if fm == null or scene == null or not ("agvs" in fm):
		return
	var have := tree.get_nodes_in_group("auto_forklifts").size()
	for i in range(have, fm.agvs.size()):
		var d = fm.agvs[i]
		var agv := AutoForklift.new()
		agv.name = "AutoForklift%d" % (i + 1)
		var pos := Vector2(float(d[0]), float(d[1]))
		agv.position = pos
		agv.dock = pos
		scene.add_child(agv)


## Buy one more robot: docks just south of the first automated line's outfeed.
static func buy(tree: SceneTree) -> String:
	var fm = tree.root.get_node_or_null("FixtureMover")
	if fm == null or not ("agvs" in fm):
		return "No fleet storage."
	if fm.agvs.size() >= MAX_FLEET:
		return "You already have %d auto forklifts." % MAX_FLEET
	var anchor = null
	for pl in tree.get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and pl.is_automated():
			anchor = pl
			break
	if anchor == null:
		return "Auto forklifts need a line with an auto pallet cell (50 BBL tier)."
	var rr: Rect2 = anchor.reserved_rect()
	var dock: Vector2 = anchor.global_position + Vector2(rr.end.x + 50.0 + 60.0 * fm.agvs.size(), rr.end.y - 40.0)
	# Park inside the brewery (never out on the taproom floor).
	var vmm = tree.root.get_node_or_null("VesselMoveManager")
	if vmm and vmm.has_method("brewery_bounds"):
		var b: Rect2 = vmm.brewery_bounds().grow(-40.0)
		dock = Vector2(clampf(dock.x, b.position.x, b.end.x), clampf(dock.y, b.position.y, b.end.y))
	fm.agvs.append([dock.x, dock.y])
	ensure_fleet(tree)
	return ""
