# inspection_state.gd — Autoload "InspectionState" (class_name Inspections).
#
# Government inspections of the brewery + taproom (design page "Forest &
# Moonshine Plan" → Brewery inspections).
#
# WHEN
#   • ROUTINE: one surprise health + safety visit a year, on a random day and
#     hour. Unannounced. (User 11-17.)
#   • FOLLOW-UP: a failed visit brings the same inspectors back FOLLOW_UP_DAYS later.
#   • MORE LATER: moonshine (agent fines, strikes) will call schedule_visit()
#     with its own reason, and the federal (TTB) inspector joins once excise
#     tax exists. Nothing here knows about moonshine yet.
#   A visit happens the next time you're in the brewery at/after its day+hour.
#
# WHAT (each check = a stop on the inspector's walk; checked as they arrive,
# so there's no fixing things once they're in the door)
#   HEALTH: empty tanks left dirty · spills on the floor (old/big = major,
#           pests) · beer kegs left outside the cold room · dirty glasses piling
#           up · tap lines over 14 days (TapLineState)
#   SAFETY: gear blocking the walkway from the door to the bar (major) · wet
#           floor on that walkway (major) · loaded pallets stacked 3+ high
#
# RESULT: FAIL on 1 major or MINORS_TO_FAIL minors. A fail charges a fine per
# finding and books a follow-up. Every visit's report is kept (history).
class_name Inspections
extends Node

signal visit_started(visit: Dictionary)
signal visit_finished(report: Dictionary)
signal changed

const MINORS_TO_FAIL: int = 3
const FINE_MINOR: float = 75.0
const FINE_MAJOR: float = 250.0
const FOLLOW_UP_DAYS: int = 7
const VISIT_HOURS: Array = [9, 16]          # inspectors arrive between 9 AM and 4 PM
const DIRTY_GLASS_LIMIT: int = 24
## Glasses left on tables past their grace time before it's written up.
const LOOSE_GLASS_LIMIT: int = 6
## A hose lying on the floor longer than this is a trip hazard (user 11-17: 24 h).
const HOSE_MAX_HOURS: float = 24.0
const STACK_LIMIT: int = 2                   # loaded pallets: 3 high is too high
const WALKWAY_CLEARANCE: float = 26.0
const WET_FLOOR_RANGE: float = 40.0
const HISTORY_MAX: int = 12

## Upcoming visits: { day:int, hour:int, kinds:Array, reason:String }
var visits: Array = []
## Finished reports, newest last.
var history: Array = []
## Routine visits passed in a row.
var pass_streak: int = 0
## The last year a routine visit was booked for (so it's once a year).
var routine_year_booked: int = 0

var _active: Dictionary = {}     # the visit being walked right now
var _poll: float = 0.0

# ── Clock ─────────────────────────────────────────────────────────────────────

func _tm():
	return get_node_or_null("/root/TimeManager")

func today() -> int:
	var tm = _tm()
	return int(tm.total_day_count()) if tm else 1

func _hour() -> int:
	var tm = _tm()
	return int(tm.hour) if tm else 12

func _year() -> int:
	var tm = _tm()
	return int(tm.year) if tm else 1

func _days_per_year() -> int:
	var tm = _tm()
	return int(tm.TOTAL_DAYS_YEAR) if tm else 364

# ── Scheduling ────────────────────────────────────────────────────────────────

## Book a visit. kinds ⊂ ["health", "safety"] (later "ttb"). Returns the visit.
## Moonshine / strikes will call this (reason "strike", "agent", ...).
func schedule_visit(kinds: Array, day: int, hour: int = -1, reason: String = "routine") -> Dictionary:
	if hour < 0:
		hour = randi_range(int(VISIT_HOURS[0]), int(VISIT_HOURS[1]))
	var v := {"day": day, "hour": hour, "kinds": kinds.duplicate(), "reason": reason}
	visits.append(v)
	visits.sort_custom(func(a, b): return int(a.day) * 24 + int(a.hour) < int(b.day) * 24 + int(b.hour))
	changed.emit()
	return v

## Book this year's surprise routine visit (or next year's if this one is
## nearly over / already had one).
func ensure_routine_booked() -> void:
	var y := _year()
	if routine_year_booked >= y:
		return
	var dpy := _days_per_year()
	var year_start := (y - 1) * dpy + 1
	var first := maxi(today() + 3, year_start)        # never on the day you load in
	var last := year_start + dpy - 1
	if first > last:
		return   # too late this year — next year books itself
	routine_year_booked = y
	schedule_visit(["health", "safety"], randi_range(first, last), -1, "routine")

func next_visit() -> Dictionary:
	return visits[0] if not visits.is_empty() else {}

func _due_visit() -> int:
	for i in visits.size():
		var v: Dictionary = visits[i]
		if int(v.day) < today() or (int(v.day) == today() and _hour() >= int(v.hour)):
			return i
	return -1

func is_running() -> bool:
	return not _active.is_empty()

# ── Trigger ───────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 1.0:
		return
	_poll = 0.0
	ensure_routine_booked()
	if is_running():
		return
	var i := _due_visit()
	if i < 0:
		return
	var scene := get_tree().current_scene
	if scene == null or scene.get_node_or_null("World/DoorToOutside") == null:
		return   # not in the brewery right now — they'll catch you next time
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("is_open") and ms.is_open():
		return
	# Not on a bottle release day (the beer has to stand out by the table): they come tomorrow.
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.bottle_release_today() != "":
		return
	var v: Dictionary = visits[i]
	visits.remove_at(i)
	start_visit(v)

## Start the walk now (also used by tests / a future "inspector arrives" cutscene).
func start_visit(v: Dictionary) -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	_active = v.duplicate(true)
	_active["stops"] = run_checks(scene, v.get("kinds", ["health", "safety"]))
	visit_started.emit(_active)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("A %s inspector just walked in!" % _kinds_text(v.get("kinds", [])), 3.0)
	var walk = load("res://scripts/core/inspection_walk.gd").new()
	walk.name = "InspectionWalk"
	walk.visit = _active
	scene.add_child(walk)
	return walk

static func _kinds_text(kinds: Array) -> String:
	var names := {"health": "health", "safety": "safety (OSHA)", "ttb": "federal alcohol (TTB)"}
	var parts: PackedStringArray = []
	for k in kinds:
		parts.append(names.get(k, str(k)))
	return " & ".join(parts)

# ── Checks ────────────────────────────────────────────────────────────────────

func _stop(kind: String, pos: Vector2, what: String, ok: bool, severity: String = "", note: String = "") -> Dictionary:
	return {"kind": kind, "pos": pos, "what": what, "ok": ok, "severity": severity if not ok else "", "note": note}

## Every stop the inspectors will make, already graded, in walking order
## (from the door, nearest next). Pure read of the scene — changes nothing.
func run_checks(scene: Node, kinds: Array) -> Array:
	var tree := scene.get_tree()
	var stops: Array = []
	var door := _door_pos(scene)
	if "health" in kinds:
		# Tanks: an EMPTY tank that hasn't been cleaned
		for g in ["fermentor_tanks", "bright_tanks"]:
			for t in tree.get_nodes_in_group(g):
				if not (t is Node2D) or t.get("is_clean") == null:
					continue
				var empty: bool = int(t.get("state")) == 0
				var dirty: bool = empty and not bool(t.get("is_clean"))
				var nm := "Fermenter" if g == "fermentor_tanks" else "Bright tank"
				stops.append(_stop("health", (t as Node2D).global_position, nm, not dirty, "minor",
						"Empty and never cleaned"))
		# Floor spills (old or big ones draw pests). A liquid spill ON the guests'
		# walkway is written up once, by safety, as a wet floor (when safety's here).
		var route_h := walkway_route(scene) if "safety" in kinds else []
		for m in tree.get_nodes_in_group("messes"):
			if not (m is Node2D):
				continue
			if int(m.get("kind")) == 0 and _near_route((m as Node2D).global_position, route_h):
				continue
			var big: bool = int(m.get("age_days")) >= 2 or float(m.get("size")) >= 1.5
			stops.append(_stop("health", (m as Node2D).global_position, str(m.get("label")), false,
					"major" if big else "minor", "Old spill — pests" if big else "Spill on the floor"))
		# Kegs of beer left outside the cold room
		var cold := _cold_rect()
		for k in tree.get_nodes_in_group("beer_kegs"):
			if not (k is Node2D) or not (k as Node2D).is_visible_in_tree():
				continue
			if bool(k.get("is_on_tap")) or float(k.get("pints_in_keg")) <= 0.0 or k.has_meta("patio_bay"):
				continue
			var p := (k as Node2D).global_position
			if cold.size.x > 0.0 and cold.has_point(p):
				continue
			var warm_nights: int = int(k.get("nights_warm")) if k.get("nights_warm") != null else 0
			stops.append(_stop("health", p, "Keg of beer", false, "major" if warm_nights >= 2 else "minor",
					"Left out of the cooler" + (" for %d nights" % warm_nights if warm_nights > 0 else "")))
		# Dirty glasses
		var fi = get_node_or_null("/root/FloorInventory")
		if fi and fi.get("dirty_glasses") is Dictionary:
			var n := 0
			for v in (fi.dirty_glasses as Dictionary).values():
				n += int(v)
			var gpos := door
			var gs := tree.get_first_node_in_group("glass_staging")
			if gs is Node2D:
				gpos = (gs as Node2D).global_position
			stops.append(_stop("health", gpos, "Glassware", n <= DIRTY_GLASS_LIMIT, "minor",
					"%d dirty glasses piling up" % n))
		# Tap lines
		var tls = get_node_or_null("/root/TapLineState")
		for t in tree.get_nodes_in_group("tap_handles"):
			if not (t is Node2D) or t.get("back_bar") != true:
				continue
			var over: bool = tls != null and tls.is_overdue(String(t.name))
			stops.append(_stop("health", (t as Node2D).global_position, TapLines.tap_label(String(t.name)) + " line",
					not over, "minor", "Not cleaned in %d days" % (tls.days_since_clean(String(t.name)) if tls else 0)))
		# Cold room can't keep beer cold
		var sg = get_node_or_null("/root/SiteGrid")
		if sg and sg.has_method("cold_is_cooled") and cold.size.x > 0.0:
			stops.append(_stop("health", cold.get_center(), "Cold room", bool(sg.cold_is_cooled()), "major",
					"Not enough cooling to keep beer cold"))
		# Spent grain left in the mash tun from an EARLIER day (today's brew is fine)
		for vsl in tree.get_nodes_in_group("vessels"):
			if not (vsl is Node2D) or vsl.get("spent_grain_lbs") == null:
				continue
			var left: float = float(vsl.get("spent_grain_lbs")) - float(vsl.get("spent_grain_removed_lbs"))
			if left > 1.0:
				var gday: int = int(vsl.get("spent_grain_day")) if vsl.get("spent_grain_day") != null else -1
				var from_today: bool = gday == today()
				var age_d: int = today() - gday if gday >= 0 else 1
				stops.append(_stop("health", (vsl as Node2D).global_position, "Mash tun", from_today, "minor",
						"%d lb of spent grain left in it %s — pests" % [int(left),
						("since yesterday" if age_d == 1 else "for %d days" % age_d)]))
		# A tank holding beer after a poor or skipped clean
		for t in tree.get_nodes_in_group("fermentor_tanks"):
			if not (t is Node2D) or t.get("last_cip_band") == null or int(t.get("state")) == 0:
				continue
			var band := str(t.get("last_cip_band"))
			if band == "poor" or band == "skipped":
				stops.append(_stop("health", (t as Node2D).global_position, "Fermenter", false, "minor",
						"Filled after a %s clean" % band))
		# Cleaning chemicals on hand
		var cs = get_node_or_null("/root/CipSupplies")
		if cs:
			var missing: PackedStringArray = []
			if not cs.has_sani():
				missing.append("sanitizer")
			if not cs.has_caustic():
				missing.append("caustic")
			var cpos := door
			var cart := tree.get_first_node_in_group("cip_pump")
			if cart is Node2D:
				cpos = (cart as Node2D).global_position
			stops.append(_stop("health", cpos, "Cleaning chemicals", missing.is_empty(), "minor",
					"No %s on hand" % " or ".join(missing)))
		# Packaged beer (case pallets) outside the cold room
		for pl in tree.get_nodes_in_group("pallets"):
			if not (pl is Node2D) or not pl.has_meta("packaged_beer_data") or not (pl as Node2D).is_visible_in_tree():
				continue
			var pp := (pl as Node2D).global_position
			if cold.size.x > 0.0 and not cold.has_point(pp):
				stops.append(_stop("health", pp, "Packaged beer", false, "minor", "Pallet of cases left out of the cooler"))
		# The yeast keg belongs in the cooler
		for yk in tree.get_nodes_in_group("yeast_kegs"):
			if not (yk is Node2D) or not (yk as Node2D).is_visible_in_tree() or bool(yk.get("is_being_carried")):
				continue
			if int(yk.get("state")) == 0:
				continue   # empty
			var yp := (yk as Node2D).global_position
			if cold.size.x > 0.0 and not cold.has_point(yp):
				stops.append(_stop("health", yp, "Yeast keg", false, "minor", "Yeast left out of the cooler"))
		# Glasses customers left on the tables
		if fi and fi.has_method("neglected_glass_count"):
			var left_out: int = int(fi.neglected_glass_count())
			if left_out > 0:
				var lg: Array = fi.get("loose_glasses")
				var lpos := door
				if not lg.is_empty():
					lpos = Vector2(float(lg[0].get("x", door.x)), float(lg[0].get("y", door.y)))
				stops.append(_stop("health", lpos, "Tables", left_out < LOOSE_GLASS_LIMIT, "minor",
						"%d empty glasses left on the tables" % left_out))
	if "safety" in kinds:
		# Every pump (wort, CIP cart, DE filter skids): a failed or leaking seal / gaskets
		var pst = get_node_or_null("/root/PumpState")
		for pmp in tree.get_nodes_in_group("pumps"):
			if not (pmp is Node2D) or not pmp.has_method("pump_id") or pst == null:
				continue
			var pid: String = str(pmp.pump_id())
			var failed: bool = bool(pst.is_failed(pid))
			var leaking: bool = bool(pst.is_leaking(pid))
			var note := "Worn out and still in service" if failed else "Leaking seals"
			stops.append(_stop("safety", (pmp as Node2D).global_position, Pumps.part_label(pid),
					not (failed or leaking), "minor", note))
		# Hoses left lying across the floor for over a day (trip hazard)
		for hg in tree.get_nodes_in_group("ground_hoses"):
			if not (hg is Node2D) or not hg.has_method("minutes_on_floor"):
				continue
			var mins: float = float(hg.minutes_on_floor())
			if mins > HOSE_MAX_HOURS * 60.0:
				var pts: PackedVector2Array = hg.get("path_points")
				var hp := (hg as Node2D).global_position
				if pts.size() > 0:
					hp = pts[pts.size() / 2]   # path_points are world positions
				stops.append(_stop("safety", hp, "Hose", false, "minor",
						"Left across the floor for %d hours" % int(mins / 60.0)))
		var route := walkway_route(scene)
		# Gear in the walkway
		var blocked: Array = []
		var cold_r := _cold_rect()
		for o in walkway_obstacles(tree):
			var p: Vector2 = o["pos"]
			if cold_r.size.x > 0.0 and cold_r.has_point(p):
				continue   # stored in the cold room, not in anyone's way
			for i in range(route.size() - 1):
				var c := Geometry2D.get_closest_point_to_segment(p, route[i], route[i + 1])
				if c.distance_to(p) < float(o["r"]) + WALKWAY_CLEARANCE:
					blocked.append(o)
					break
		for o in blocked:
			stops.append(_stop("safety", o["pos"], "Walkway", false, "major", "Blocked by %s" % o["label"]))
		if blocked.is_empty() and route.size() >= 2:
			stops.append(_stop("safety", (route[0] as Vector2).lerp(route[route.size() - 1], 0.5), "Walkway", true))
		# Wet floor on the walkway
		for m in tree.get_nodes_in_group("messes"):
			if not (m is Node2D) or int(m.get("kind")) != 0:   # Mess.Kind.LIQUID
				continue
			var p := (m as Node2D).global_position
			if _near_route(p, route):
				stops.append(_stop("safety", p, "Wet floor", false, "major", "Slip hazard where guests walk"))
		# Loaded pallets stacked too high
		for pl in tree.get_nodes_in_group("pallets"):
			if not (pl is Node2D) or pl.get("stacked_above") != null:
				continue   # count each chain once, from its top
			var h := 1
			var below = pl.get("stacked_on")
			while below != null and is_instance_valid(below) and h < 12:
				h += 1
				below = below.get("stacked_on")
			if h > 1:
				stops.append(_stop("safety", (pl as Node2D).global_position, "Pallet stack", h <= STACK_LIMIT,
						"minor", "Stacked %d high (max %d)" % [h, STACK_LIMIT]))
	return _walk_order(stops, door)

static func _near_route(p: Vector2, route: Array) -> bool:
	for i in range(route.size() - 1):
		if Geometry2D.get_closest_point_to_segment(p, route[i], route[i + 1]).distance_to(p) < WET_FLOOR_RANGE:
			return true
	return false

## Nearest-next order from the door (a believable walk, no doubling back far).
static func _walk_order(stops: Array, start: Vector2) -> Array:
	var left := stops.duplicate()
	var out: Array = []
	var cur := start
	while not left.is_empty():
		var bi := 0
		var bd := INF
		for i in left.size():
			var d: float = cur.distance_to(left[i]["pos"])
			if d < bd:
				bd = d
				bi = i
		cur = left[bi]["pos"]
		out.append(left[bi])
		left.remove_at(bi)
	return out

func _door_pos(scene: Node) -> Vector2:
	var door := scene.get_node_or_null("World/DoorToOutside") as Node2D
	return door.global_position if door else Vector2(1650, 700)

func _cold_rect() -> Rect2:
	var sg = get_node_or_null("/root/SiteGrid")
	if sg and sg.has_method("cold_box_rect"):
		return sg.cold_box_rect()
	return Rect2()

## The guests' path: in the door, up to the middle of the bar.
func walkway_route(scene: Node) -> Array:
	var door := _door_pos(scene)
	var bar := Vector2(1600, 258)
	var sc = scene.get_script()
	if sc:
		var cm: Dictionary = sc.get_script_constant_map()
		if cm.has("BAR_SEAT_X") and cm.has("BAR_SEAT_Y"):
			var xs: Array = cm["BAR_SEAT_X"]
			bar = Vector2((float(xs[0]) + float(xs[xs.size() - 1])) * 0.5, float(cm["BAR_SEAT_Y"]))
	return [door, door + Vector2(0, -46), bar]

## Heavy gear that shouldn't be in the guests' path (same list customers gripe about).
static func walkway_obstacles(tree: SceneTree) -> Array:
	var out: Array = []
	for g in [["fermentor_tanks", 34.0, "a fermenter"], ["bright_tanks", 34.0, "a bright tank"],
			["cip_pump", 22.0, "the CIP cart"], ["pallet_jacks", 22.0, "a pallet jack"],
			["forklifts", 40.0, "a forklift"], ["pallets", 26.0, "a pallet"]]:
		for n in tree.get_nodes_in_group(g[0]):
			if n is Node2D and (n as Node2D).is_visible_in_tree():
				out.append({"pos": (n as Node2D).global_position, "r": float(g[1]), "label": str(g[2])})
	return out

# ── Result ────────────────────────────────────────────────────────────────────

## Grade a finished walk → report (also charges fines + books the follow-up).
func finish_visit() -> Dictionary:
	if _active.is_empty():
		return {}
	var stops: Array = _active.get("stops", [])
	var minors := 0
	var majors := 0
	for s in stops:
		if not bool(s.ok):
			if str(s.severity) == "major":
				majors += 1
			else:
				minors += 1
	var passed := majors == 0 and minors < MINORS_TO_FAIL
	var fine := 0.0
	if not passed:
		fine = FINE_MINOR * minors + FINE_MAJOR * majors
		var em = get_node_or_null("/root/EconomyManager")
		if em:
			em.money = float(em.money) - fine   # fines are owed even if it puts you negative
			if em.has_signal("money_changed"):
				em.money_changed.emit(em.money)
	var report := {
		"day": today(), "reason": _active.get("reason", "routine"), "kinds": _active.get("kinds", []),
		"passed": passed, "minors": minors, "majors": majors, "fine": fine,
		"findings": [], "follow_up_day": -1,
	}
	for s in stops:
		if not bool(s.ok):
			report.findings.append({"kind": s.kind, "what": s.what, "severity": s.severity, "note": s.note})
	if passed:
		if str(report.reason) == "routine":
			pass_streak += 1
	else:
		pass_streak = 0
		var fu := schedule_visit(_active.get("kinds", ["health", "safety"]), today() + FOLLOW_UP_DAYS, -1, "follow_up")
		report.follow_up_day = int(fu.day)
	history.append(report)
	while history.size() > HISTORY_MAX:
		history.pop_front()
	_active = {}
	visit_finished.emit(report)
	changed.emit()
	return report

# ── Save ──────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"visits": visits.duplicate(true), "history": history.duplicate(true),
			"pass_streak": pass_streak, "routine_year_booked": routine_year_booked}

func load_save_data(data: Dictionary) -> void:
	visits = []
	for v in data.get("visits", []):
		if v is Dictionary:
			var d: Dictionary = (v as Dictionary).duplicate(true)
			d["day"] = int(d.get("day", 0)); d["hour"] = int(d.get("hour", 12))
			visits.append(d)
	history = (data.get("history", []) as Array).duplicate(true) if data.get("history", []) is Array else []
	pass_streak = int(data.get("pass_streak", 0))
	routine_year_booked = int(data.get("routine_year_booked", 0))
	_active = {}
	changed.emit()

func reset() -> void:
	visits.clear()
	history.clear()
	pass_streak = 0
	routine_year_booked = 0
	_active = {}
	changed.emit()
