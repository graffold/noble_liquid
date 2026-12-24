# customer_spawner.gd
#
# Decides HOW MANY customers arrive, WHEN they arrive, and WHAT TYPE they are
# for each taproom session. Attach to a Node inside the taproom scene.
#
# ── SCORES THAT DRIVE CUSTOMER TRAFFIC ──────────────────────────────────────
#
#  1. BREWERY REPUTATION (0–100)
#     Rolling average of the last 5 finished batch quality scores.
#     This is the primary volume driver — a bad rep means a quiet taproom.
#       0–29  "Unknown"        → 20% of base crowd. Die-hards only.
#      30–49  "Word Getting Out"→ 40% of base crowd.
#      50–69  "Local Favorite" → 65% of base crowd.
#      70–84  "Popular"        → 85% of base crowd.
#      85–100 "Destination"    → 100% of base crowd + weekend surge.
#
#  2. FLAGSHIP BEERS (FlagshipTracker, 0–5 flagships)
#     Each flagship adds loyal Enthusiasts and Whales who specifically seek you out.
#     Flagship multiplier: 1.0 + (flagship_count * 0.08)  → max 1.40×
#
#  3. DRAFT QUALITY (average quality score of beers currently on tap, 0–100)
#     Word of mouth. Customers who drank here last time tell friends based on
#     how good the beer was. Low draft quality suppresses next session's traffic.
#       < 50: –15% to crowd (word is bad)
#      50–69:   0% modifier
#      70–84:  +10%
#      85+:    +20%
#
#  4. DRAFT LIST DIVERSITY (number of distinct style families on tap)
#     A single-style list only attracts customers from that borough.
#     More variety = broader borough appeal = more total customers.
#       1 family:  –20% (niche appeal)
#       2 families:  0%
#       3 families: +10%
#       4+ families:+20%
#
#  5. BOROUGH AFFINITY (per-borough, 0–100)
#     Each borough's affinity increases when you have their preferred style on tap
#     AND the quality is good. High affinity = more customers from that borough.
#     Stored in save data and decays slowly when their style isn't available.
#
#  6. REGULARITY BONUS (–20% to +15%)
#     Consistent open days/times → customers know when to come.
#     Tracked externally; read from GameManager.taproom_regularity_score (0–1).
#
# ── BASE CROWD SIZE ──────────────────────────────────────────────────────────
#
#  A "full" 4-hour weekday session at max reputation can serve ~100 pints.
#  At 1.6 pints/customer average, that's ~62 customers over 4 hours.
#  A "Big Friday/Saturday" at max reputation: ~155 pints = ~97 customers.
#  Base rate = 62 customers / 14400 seconds = 1 customer per ~232 seconds.
#  Scores multiply this rate up or down.
#
# ── CUSTOMER TYPE DISTRIBUTION ───────────────────────────────────────────────
#
#  Type weights shift based on scores:
#   Regular     — always present; weight grows with regularity bonus
#   Enthusiast  — grows with flagship count and draft quality
#   Casual      — large base weight; drops if quality is low (word gets around)
#   Whale       — grows with flagship count AND borough affinity for their home
#   Flipper     — always rare; only appear for bottle releases (not spawned here)
#   Collector   — grows with overall reputation above 70
#   Tourist     — grows with draft list diversity (they want variety)

extends Node

# ── Tunables ─────────────────────────────────────────────────────────────────

## Customers per 4-hour session at full reputation, no modifiers.
const BASE_CUSTOMERS_4H: int = 62

## Weekend surge multiplier (Friday + Saturday).
const WEEKEND_SURGE: float = 1.55

## Seconds after opening before the guaranteed first Regular spawns.
const FIRST_REGULAR_MAX_SEC: float = 8.0   # first guest within ~8s of opening

## Minimum gap between spawn waves (real seconds). Each wave can bring 1–3 guests.
const MIN_SPAWN_GAP_SEC: float = 3.0

## Maximum simultaneous customers on the floor.
const MAX_FLOOR_CUSTOMERS: int = 48   # seats are the real limit; overflow waits at the door

## Chance a spawn wave is a seated GROUP (2–4 at a table) vs solo bar walk-ins,
## when a table has room.
const PARTY_CHANCE: float = 0.55

# ── Borough affinity ─────────────────────────────────────────────────────────

## Per-borough affinity 0–100. Decays each day beer isn't on tap for them.
var borough_affinity: Dictionary = {
	"Maple Meadows": 10.0,
	"The Heights":   10.0,
	"Clonewood":     10.0,
	"Vista Point":   10.0,
	"Crystal Oasis": 10.0,
}

const AFFINITY_GAIN_PER_SESSION: float  = 8.0    # good quality session on-tap
const AFFINITY_DECAY_PER_DAY:    float  = 3.0    # their style not available
const AFFINITY_MAX:              float  = 100.0

# ── Runtime state ─────────────────────────────────────────────────────────────

var _open_time_sec:     float = 0.0   # seconds since taproom opened
var _first_regular_due: bool  = true  # true until the first Regular is spawned
var _first_regular_at:  float = 0.0   # random time 0–FIRST_REGULAR_MAX_SEC
var _spawn_timer:       float = 0.0   # counts up to next spawn
var _next_spawn_gap:    float = 0.0   # seconds until next spawn (recalculated each time)
var _session_spawned:   int   = 0     # total customers spawned this session
var _session_target:    int   = 0     # target for this session (calculated on open)
var _active_customers:  Array = []    # currently on the floor

## SocialMedia reporting: extra guests today's session target got from
## campaign multipliers + banked REACH bonus, vs. a plain night with no
## social boost. Computed in _calculate_session_target(), reported to
## SocialMediaState in on_taproom_opened().
var _last_social_extra_customers: int = 0

## The scene to instantiate for a customer. Set by taproom_scene.gd.
@export var customer_scene: PackedScene

signal customer_spawned(customer: Node)

# ── Seat management ───────────────────────────────────────────────────────────
# Bar stools are single walk-in seats; tables are groups of seats a PARTY claims
# together. Each seat entry: { "pos": Vector2, "taken": bool }.

var _bar_seats: Array = []   # [{pos,taken}, ...]
var _tables:    Array = []   # [ [{pos,taken}, ...], ... ]  (one inner array per table)

## World position customers walk from (the door).
var _spawn_point: Vector2 = Vector2.ZERO

## World position customers walk to when leaving (also the door, outside).
var _exit_point: Vector2 = Vector2.ZERO

func _ready() -> void:
	# Lets a happy customer (TaproomHospitality WORD OF MOUTH) find this spawner
	# without a hard node-path dependency.
	add_to_group("customer_spawner")

## Register bar-stool positions + table seat groups. Called by main_scene.
func register_tables(bar_positions: Array, table_groups: Array, spawn_pos: Vector2, exit_pos: Vector2, patio_slots: Array = []) -> void:
	_bar_seats = []
	for p in bar_positions:
		_bar_seats.append({ "pos": p, "taken": false })
	_tables = []
	for gi in table_groups.size():
		var group: Array = table_groups[gi]
		var slot: int = int(patio_slots[gi]) if gi < patio_slots.size() else -1
		var seats: Array = []
		for p in group:
			seats.append({ "pos": p, "taken": false, "patio": slot })
		_tables.append(seats)
	_spawn_point = spawn_pos
	_exit_point  = exit_pos

## A patio table guests won't use today (rain, cold without a heater, hot sun with
## no umbrella — PatioState). Indoor tables are never closed.
func _table_closed(t: Array) -> bool:
	if t.is_empty():
		return false
	var slot: int = int((t[0] as Dictionary).get("patio", -1))
	if slot < 0:
		return false
	var ps = get_node_or_null("/root/PatioState")
	return ps != null and not ps.table_usable(slot)

## Back-compat: a flat list of seat nodes becomes bar stools (no tables).
func register_seats(seat_nodes: Array, spawn_pos: Vector2, exit_pos: Vector2) -> void:
	var positions: Array = []
	for s in seat_nodes:
		positions.append(s.global_position)
	register_tables(positions, [], spawn_pos, exit_pos)

## DIRTY SPOTS: nobody sits where a used glass is still waiting to be bussed
## (FloorInventory.loose_glasses) — a stool with a glass on the bar in front of it,
## or a table with ANY glass on it. Forces the player to keep clearing up.
func _loose_glasses() -> Array:
	var fi = get_node_or_null("/root/FloorInventory")
	return fi.loose_glasses if fi != null and "loose_glasses" in fi else []

func _bar_seat_dirty(seat: Vector2) -> bool:
	seat = _room(seat)   # glasses are stored in room coords (TaproomView)
	for e in _loose_glasses():
		var g := Vector2(float(e["x"]), float(e["y"]))
		if g.y < seat.y and seat.y - g.y < 120.0 and absf(g.x - seat.x) < 26.0:   # on the counter in front of this stool (not a patio glass far beyond it)
			return true
	return false

## A patio container-bar stool guests won't use today (PatioState.bar_block_reason).
func _bar_seat_closed(seat: Vector2) -> bool:
	var ps = get_node_or_null("/root/PatioState")
	if ps == null:
		return false
	var sl := _room(seat)
	return ps.is_patio_point(sl) and ps.bar_block_reason(sl) != ""

func _table_dirty(t: Array) -> bool:
	if t.is_empty():
		return false
	var c := Vector2.ZERO
	for s in t:
		c += s["pos"]
	c = _room(c / float(t.size()))
	for e in _loose_glasses():
		if Vector2(float(e["x"]), float(e["y"])).distance_to(c) < 48.0:
			return true
	return false

## World → room-local (World/Taproom is turned; TaproomView). Identity without it.
func _room(p: Vector2) -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	return tv.world_to_room(p) if tv else p

var _dirty_nag_cooldown: float = 0.0

## Is any otherwise-FREE spot blocked by a glass that's past its grace time?
func _blocked_by_neglect() -> bool:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi == null or not fi.has_method("neglected_glass_count") or fi.neglected_glass_count() == 0:
		return false
	var grace: float = fi.GLASS_GRACE_SEC
	var old: Array = _loose_glasses().filter(func(e): return float(e.get("age", 0.0)) >= grace)
	for s in _bar_seats:
		if s["taken"]:
			continue
		var sp := _room(s["pos"] as Vector2)
		for e in old:
			if float(e["y"]) < sp.y and sp.y - float(e["y"]) < 120.0 and absf(float(e["x"]) - sp.x) < 26.0:
				return true
	for t in _tables:
		var free: bool = (t as Array).any(func(s): return not s["taken"])
		if not free:
			continue
		var c := Vector2.ZERO
		for s in t:
			c += s["pos"]
		c = _room(c / float(t.size()))
		for e in old:
			if Vector2(float(e["x"]), float(e["y"])).distance_to(c) < 48.0:
				return true
	return false

## Someone came in and couldn't sit because of dirty glasses → tell the player, and
## once those glasses are past their grace time it costs reputation (TaproomReputation
## "Messy taproom — no clean tables to sit in").
func _nag_dirty() -> void:
	if _loose_glasses().is_empty():
		return
	var neglect := _blocked_by_neglect()
	if neglect:
		var rep = get_node_or_null("/root/TaproomReputation")
		if rep and rep.has_method("record_no_clean_seat"):
			rep.record_no_clean_seat()
	if _dirty_nag_cooldown > 0.0:
		return
	_dirty_nag_cooldown = 20.0
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		if neglect:
			gm.show_toast("A guest left — messy taproom, no clean tables! (hurting your reviews)", 3.0)
		else:
			gm.show_toast("Customers can't sit — dirty glasses on the bar/tables. Bus them to the glass sink!", 3.0)

## Claim one bar stool; fall back to any single free table seat. ZERO if all full.
func _claim_bar_seat(report_fail: bool = true) -> Vector2:
	for s in _bar_seats:
		if not s["taken"] and not _bar_seat_dirty(s["pos"]) and not _bar_seat_closed(s["pos"]):
			s["taken"] = true
			return s["pos"]
	for t in _tables:
		if _table_dirty(t) or _table_closed(t):
			continue
		for s in t:
			if not s["taken"]:
				s["taken"] = true
				return s["pos"]
	if report_fail:
		_nag_dirty()
	return Vector2.ZERO

## Most free seats at any single table (used to size a party to what fits).
func _largest_table_free() -> int:
	var best := 0
	for t in _tables:
		if _table_dirty(t) or _table_closed(t):
			continue
		var free := 0
		for s in t:
			if not s["taken"]:
				free += 1
		best = maxi(best, free)
	return best

## Claim `size` seats at the first table with room. Returns their positions, or [].
func _claim_table(size: int) -> Array:
	for t in _tables:
		if _table_dirty(t) or _table_closed(t):
			continue
		var free: Array = []
		for s in t:
			if not s["taken"]:
				free.append(s)
		if free.size() >= size:
			var out: Array = []
			for i in range(size):
				free[i]["taken"] = true
				out.append(free[i]["pos"])
			return out
	return []

func _release_seat(pos: Vector2) -> void:
	for s in _bar_seats:
		if s["pos"].distance_to(pos) < 4.0:
			s["taken"] = false
			return
	for t in _tables:
		for s in t:
			if s["pos"].distance_to(pos) < 4.0:
				s["taken"] = false
				return

# ── Open / Close ──────────────────────────────────────────────────────────────

func on_taproom_opened() -> void:
	_open_time_sec    = 0.0
	_first_regular_due = true
	_first_regular_at  = randf() * FIRST_REGULAR_MAX_SEC
	_spawn_timer      = 0.0
	_session_spawned  = 0
	_session_target   = _calculate_session_target()
	# The shift runs on its own clock: 4 min on a quiet night, up to 10 on a
	# packed one (user 12-13). The world clock is paced to hit 11 PM at the end.
	shift_real_sec = clampf(float(_session_target) * SHIFT_SEC_PER_GUEST, SHIFT_MIN_SEC, SHIFT_MAX_SEC)
	_apply_shift_choice()
	_last_call_done = false
	_door_line.clear()
	_walked_out = 0
	_plan_rushes()
	var tm_s = get_node_or_null("/root/TimeManager")
	if tm_s and tm_s.has_method("begin_taproom_shift"):
		tm_s.begin_taproom_shift(shift_real_sec)
	_next_spawn_gap   = _base_gap()
	_report_social_reach()
	print("[CustomerSpawner] Session target: %d customers (gap ~%.0fs)" % [_session_target, _next_spawn_gap])

func on_taproom_closed() -> void:
	_update_borough_affinity()
	var tm_c = get_node_or_null("/root/TimeManager")
	if tm_c and tm_c.has_method("end_taproom_shift"):
		tm_c.end_taproom_shift()

# ── Shift length / last call (user 12-13) ────────────────────────────────────
const SHIFT_MIN_SEC: float = 240.0        # 4 real minutes, slow night
const SHIFT_MAX_SEC: float = 600.0        # 10 real minutes, packed night
const SHIFT_SEC_PER_GUEST: float = 5.0     # ≤48 guests = 4 min … 120 = 10 min
const SLOW_NIGHT_MIN_GUESTS: int = 40     # even the quietest night keeps you pouring
const SHIFT_CROWD_MULT: float = 1.6       # BASE_CUSTOMERS_4H was sized for slow 4-hour nights
const MAX_SHIFT_GUESTS: int = 150
const LAST_CALL_FRAC: float = 0.8         # no new guests after this share of the shift
const CLOSE_GRACE_SEC: float = 45.0       # stragglers get this long after closing time
var shift_real_sec: float = SHIFT_MIN_SEC
var _last_call_done: bool = false

## Last call → stop seating; closing time → close once the floor empties (or
## after a short grace). Returns true when the taproom was closed.
func _tick_shift() -> bool:
	if not _last_call_done and _open_time_sec >= shift_real_sec * LAST_CALL_FRAC:
		_last_call_done = true
		_session_target = mini(_session_target, _session_spawned)
		_wave_times.clear()
		var gm_l = get_node_or_null("/root/GameManager")
		if gm_l and gm_l.has_method("show_toast"):
			gm_l.show_toast("🔔 Last call! No new guests tonight.", 3.5)
	if _open_time_sec < shift_real_sec:
		return false
	_active_customers = _active_customers.filter(func(c): return is_instance_valid(c))
	if _active_customers.is_empty() or _open_time_sec >= shift_real_sec + CLOSE_GRACE_SEC:
		var gm_c = get_node_or_null("/root/GameManager")
		if gm_c:
			if gm_c.has_method("show_toast"):
				gm_c.show_toast("Closing time — the taproom is closed for the night.", 4.0)
			gm_c.leave_taproom()
		return true
	return false

# ── Process ───────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_dirty_nag_cooldown = maxf(0.0, _dirty_nag_cooldown - delta)
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or gm.current_state != gm.GameState.TAPROOM:
		return

	_open_time_sec += delta
	_spawn_timer   += delta
	if _tick_shift():
		return

	# Guaranteed first Regular
	if _first_regular_due and _open_time_sec >= _first_regular_at:
		_first_regular_due = false
		_spawn_specific(CustomerBase.CustomerType.REGULAR)
		_spawn_timer = 0.0
		return

	_tick_door_line(delta)
	_tick_rush_banner()

	# Normal wave spawning — only if we haven't hit the session target
	# The arrival plan (_wave_times) IS the night; last call empties it.
	if _wave_times.is_empty() or _open_time_sec < float(_wave_times[0]):
		return
	_wave_times.pop_front()

	_spawn_timer = 0.0
	var party_chance: float = RUSH_PARTY_CHANCE if _in_rush() else PARTY_CHANCE
	# Sometimes a PARTY (2–4) claims a table together; otherwise 1–3 solo walk-ins
	# take bar stools.
	var table_room := _largest_table_free()
	if randf() < party_chance and table_room >= 2 \
			and _active_customers.size() + 2 <= MAX_FLOOR_CUSTOMERS:
		var size := randi_range(2, 4)
		size = mini(size, table_room)
		size = mini(size, MAX_FLOOR_CUSTOMERS - _active_customers.size())
		_spawn_party(size)
	else:
		var burst := randi_range(1, 3)
		for _i in range(burst):
			if _active_customers.size() >= MAX_FLOOR_CUSTOMERS:
				_queue_at_door(_roll_customer_type())
				_session_spawned += 1
				continue
			_spawn_customer()
	_next_spawn_gap = _base_gap() * randf_range(0.7, 1.3)   # ±30% jitter

# ── Rushes + the door line (12-13: "fast paced… rushes where they can get behind") ──
const RUSH_SHARE: float = 0.5           # share of the night's guests that arrive in rushes
const RUSH_MIN_GAP_SEC: float = 1.4
const RUSH_PARTY_CHANCE: float = 0.7
const AVG_WAVE: float = 2.6             # guests per wave (1–3 solos / 2–4 party)
const DOOR_LINE_MAX: int = 10
const DOOR_WAIT_SEC: float = 40.0       # how long someone waits at the door for a clean seat
const RUSH_REASONS: Array = [
	"The game just let out!", "A tour bus pulled up!", "Classes are out — here comes campus!",
	"After-work crowd!", "A birthday party just walked in!", "The trivia crowd is here!",
	"A bike club rolled in!", "The show down the street just ended!",
]
var _rushes: Array = []                 # [{start, end, shown}], real seconds from opening
var _wave_times: Array = []             # planned arrival times (sorted), real seconds from opening
var _door_line: Array = []              # [{type, waited}]
var _walked_out: int = 0
var _line_nag_cd: float = 0.0

## TESTING (12-14): the open card's Short / Mid / Long pick. Keeps tonight's
## crowd PACE (guests per minute) and stretches the night to the picked length.
func _apply_shift_choice() -> void:
	var dp = get_node_or_null("/root/DayPlan")
	var pick: String = str(dp.shift_choice) if dp and "shift_choice" in dp else ""
	var want: float
	match pick:
		"short": want = 240.0
		"mid":   want = 480.0
		"long":
			match _crowd_choice():
				"slow": want = 600.0
				"mid":  want = 750.0
				_:      want = 900.0
		_: return
	var per_sec: float = float(_session_target) / maxf(shift_real_sec, 1.0)
	shift_real_sec = want
	_session_target = clampi(roundi(per_sec * want), 8, MAX_CHOSEN_SHIFT_GUESTS)

const MAX_CHOSEN_SHIFT_GUESTS: int = 240

func _plan_rushes() -> void:
	_rushes.clear()
	# about one rush every 2 min on a packed night, fewer on calmer ones
	var every: float = 120.0
	match _crowd_choice():
		"slow": every = 300.0
		"mid":  every = 180.0
	var n: int = maxi(1, ceili(shift_real_sec / every - 0.05))
	if _crowd_choice() == "packed" and _is_weekend():
		n += 1
	var usable: float = shift_real_sec * LAST_CALL_FRAC
	for i in n:
		# spread the rushes across the open hours, a little random each night
		var centre: float = usable * (0.18 + 0.72 * (float(i) + 0.5) / float(n)) + randf_range(-12.0, 12.0)
		var length: float = randf_range(25.0, 35.0)
		var start: float = clampf(centre - length * 0.5, 20.0, usable - length)
		_rushes.append({ "start": start, "end": start + length, "shown": false })
	# Arrival plan: half the waves packed into the rushes, the rest spread over
	# the calm stretches, right up to last call.
	_wave_times.clear()
	var waves: int = maxi(2, ceili(float(_session_target) / AVG_WAVE))
	var rush_waves: int = roundi(float(waves) * RUSH_SHARE)
	for k in rush_waves:
		var r: Dictionary = _rushes[k % _rushes.size()]
		_wave_times.append(randf_range(float(r.start), float(r.end)))
	var calm: int = waves - rush_waves
	var span: float = usable - 10.0
	for k in calm:
		var at: float = 10.0 + span * (float(k) + randf()) / float(calm)
		for _try in 6:   # nudge out of a rush window so calm stays calm
			if not _rush_at(at):
				break
			at = 10.0 + randf() * span
		_wave_times.append(at)
	_wave_times.sort()

func _rush_at(sec: float) -> bool:
	for r in _rushes:
		if sec >= float(r.start) and sec < float(r.end):
			return true
	return false

func _rush_seconds() -> float:
	var s := 0.0
	for r in _rushes:
		s += float(r.end) - float(r.start)
	return s

func _in_rush() -> bool:
	for r in _rushes:
		if _open_time_sec >= float(r.start) and _open_time_sec < float(r.end):
			return true
	return false

func _tick_rush_banner() -> void:
	for r in _rushes:
		if not r.shown and _open_time_sec >= float(r.start) and not _last_call_done:
			r.shown = true
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast("🍻 RUSH! " + str(RUSH_REASONS.pick_random()), 3.0)

## Guests who came in with no clean seat wait at the door, take the next free
## seat, and walk out if it takes too long — keep bussing or lose the sale.
func _queue_at_door(type: int) -> void:
	if _door_line.size() >= DOOR_LINE_MAX:
		_walked_out += 1
		return
	_door_line.append({ "type": type, "waited": 0.0 })

func _tick_door_line(delta: float) -> void:
	_line_nag_cd = maxf(0.0, _line_nag_cd - delta)
	if _door_line.is_empty():
		return
	var gave_up := 0
	for g in _door_line:
		g.waited = float(g.waited) + delta
	for i in range(_door_line.size() - 1, -1, -1):
		if float(_door_line[i].waited) >= DOOR_WAIT_SEC:
			_door_line.remove_at(i)
			gave_up += 1
	_walked_out += gave_up
	# seat whoever has waited longest, one per frame
	if not _door_line.is_empty() and _active_customers.size() < MAX_FLOOR_CUSTOMERS:
		if _spawn_specific(int(_door_line[0].type), true):
			_door_line.remove_at(0)
	var gm = get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("show_toast"):
		return
	if gave_up > 0:
		gm.show_toast("🚪 %d guest%s gave up waiting for a seat — lost sale%s!" % [gave_up, "" if gave_up == 1 else "s", "" if gave_up == 1 else "s"], 3.0)
		_line_nag_cd = 10.0
	elif _line_nag_cd <= 0.0 and _door_line.size() >= 2:
		gm.show_toast("🚪 %d waiting at the door — bus glasses and turn those seats!" % _door_line.size(), 3.0)
		_line_nag_cd = 12.0

## For the HUD / tests.
func door_line_size() -> int:
	return _door_line.size()

func walked_out_tonight() -> int:
	return _walked_out

# ── Scoring helpers ───────────────────────────────────────────────────────────

## Brewery reputation (0–100), the primary traffic driver. Prefers the persistent,
## experience-driven BreweryReputation score; falls back to the rolling batch-
## quality average if that autoload isn't present.
func _brewery_reputation() -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.get("overall") != null:
		return float(brep.overall)
	var brew_log = get_node_or_null("/root/BrewLog")
	if brew_log == null:
		return 30.0
	var history: Array = brew_log.get_recent_quality_scores_by_months(6)
	if history.is_empty():
		return 30.0
	var total := 0.0
	for q in history:
		total += float(q)
	return total / float(history.size())

## Average quality of beers currently on tap (0–100). Reads from TapSlot nodes.
func _draft_quality() -> float:
	var slots := get_tree().get_nodes_in_group("tap_slot")
	if slots.is_empty():
		return 0.0
	var total := 0.0
	var count := 0
	for slot in slots:
		var keg = slot.connected_keg if slot.get("connected_keg") != null else null
		if keg == null:
			continue
		var q: float = keg.get("quality_score") if keg.get("quality_score") != null else 60.0
		total += q
		count += 1
	return (total / float(count)) if count > 0 else 0.0

## Number of distinct style families on tap.
func _draft_diversity() -> int:
	var slots := get_tree().get_nodes_in_group("tap_slot")
	var families := {}
	for slot in slots:
		var keg = slot.connected_keg if slot.get("connected_keg") != null else null
		if keg == null:
			continue
		var style: String = keg.get("beer_style") if keg.get("beer_style") != null else ""
		if style != "":
			# Map style to a family bucket
			families[_style_family(style)] = true
	return families.size()

## Number of flagship beers the player has earned.
func _flagship_count() -> int:
	var ft = get_node_or_null("/root/FlagshipTracker")
	return ft.flagships.size() if ft else 0

## Taproom regularity score (0–1). Stored in GameManager after tracking last 4 sessions.
func _regularity() -> float:
	var gm = get_node_or_null("/root/GameManager")
	var r: float = float(gm.get("taproom_regularity_score")) if gm and gm.get("taproom_regularity_score") != null else 0.5
	# SocialFeed: every Regular won online nudges the loyal base up a little.
	var sf = get_node_or_null("/root/SocialFeed")
	if sf and sf.has_method("regular_bonus"):
		r = minf(1.0, r + float(sf.regular_bonus()))
	return r

## Is today a weekend day (Saturday or Sunday)?
func _is_weekend() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.is_weekend() if tm and tm.has_method("is_weekend") else false

# ── Session target ────────────────────────────────────────────────────────────

func _calculate_session_target() -> int:
	var rep     := _brewery_reputation()
	var dq      := _draft_quality()
	var div     := _draft_diversity()
	var flags   := _flagship_count()
	var reg     := _regularity()
	var weekend := _is_weekend()

	# 1. Reputation multiplier (primary driver)
	var rep_mult: float
	# (12-13) floors raised: a shift is a few fast minutes, so even a no-name
	# brewery's slow night keeps you pouring.
	if   rep < 30.0:  rep_mult = 0.45
	elif rep < 50.0:  rep_mult = lerp(0.45, 0.55, (rep - 30.0) / 20.0)
	elif rep < 70.0:  rep_mult = lerp(0.55, 0.65, (rep - 50.0) / 20.0)
	elif rep < 85.0:  rep_mult = lerp(0.65, 0.85, (rep - 70.0) / 15.0)
	else:             rep_mult = lerp(0.85, 1.00, (rep - 85.0) / 15.0)

	# 2. Flagship loyalty multiplier
	var ft = get_node_or_null("/root/FlagshipTracker")
	var flag_mult: float = ft.traffic_multiplier() if ft and ft.has_method("traffic_multiplier") else (1.0 + float(flags) * 0.08)   # scope-weighted

	# 3. Draft quality word-of-mouth modifier
	var dq_mod: float
	if   dq < 50.0: dq_mod = -0.15
	elif dq < 70.0: dq_mod =  0.00
	elif dq < 85.0: dq_mod =  0.10
	else:            dq_mod =  0.20

	# 4. Diversity modifier
	var div_mod: float
	match div:
		0, 1: div_mod = -0.20
		2:    div_mod =  0.00
		3:    div_mod =  0.10
		_:    div_mod =  0.20

	# 5. Regularity modifier (–20% to +15%)
	var reg_mod: float = lerp(-0.20, 0.15, reg)

	# Combine all modifiers
	var total_mod: float = 1.0 + dq_mod + div_mod + reg_mod
	total_mod = max(total_mod, 0.05)   # never go below 5%

	var base := float(BASE_CUSTOMERS_4H) * SHIFT_CROWD_MULT
	if weekend:
		base *= WEEKEND_SURGE

	var campaign_mult := _social_campaign_mult()
	var reach_bonus   := _social_reach_bonus()
	var mult := rep_mult * flag_mult * total_mod * _weather_mult() \
			* _events_mult() * campaign_mult
	var result := int(round(base * mult)) + reach_bonus
	# SocialFeed: named accounts who said they'd come by tonight.
	var sfv = get_node_or_null("/root/SocialFeed")
	if sfv and sfv.has_method("extra_guests_today"):
		result += int(sfv.extra_guests_today())
	var trails = get_node_or_null("/root/TrailState")   # people who had your beer at a secret taproom
	if trails:
		result += int(trails.curious_tonight)

	# How many of tonight's guests are attributable to social media: campaign
	# multipliers + the banked REACH bonus, vs. what a plain night would draw.
	var baseline_mult := rep_mult * flag_mult * total_mod * _weather_mult() * _events_mult()
	var baseline := int(round(base * baseline_mult))
	_last_social_extra_customers = max(result - baseline, 0)

	var packed: int = clampi(result, SLOW_NIGHT_MIN_GUESTS, MAX_SHIFT_GUESTS)
	# TESTING (12-14): the open card's Slow / Mid / Packed pick scales the night.
	match _crowd_choice():
		"slow": return maxi(16, roundi(packed * 0.45))
		"mid":  return maxi(26, roundi(packed * 0.7))
	return packed

func _crowd_choice() -> String:
	var dp = get_node_or_null("/root/DayPlan")
	return str(dp.crowd_choice) if dp and "crowd_choice" in dp else "packed"

## SocialMedia REACH: spend any guest bonus a lucky post banked since the
## taproom was last open (see SocialMediaState.consume_bonus_customers()).
func _social_reach_bonus() -> int:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_method("consume_bonus_customers"):
		return int(sm.consume_bonus_customers())
	return 0

## SocialMedia POST TYPES: Style Spotlight / Weekend Event Post / Viral
## Campaign each give a one-day turnout bump when their day arrives. (Borough
## Spotlight instead rides borough_pull(), already read by _borough_weight().)
func _social_campaign_mult() -> float:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_method("campaign_mult_today"):
		return float(sm.campaign_mult_today(_get_styles_on_tap()))
	return 1.0

## Tells SocialMediaState how many of tonight's guests it earned, so the
## Social Media screen can show a post's real-world payoff (see
## SocialMediaState.todays_reach_extra / .todays_reach_day).
func _report_social_reach() -> void:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and ("todays_reach_extra" in sm) and sm.has_method("current_day"):
		sm.todays_reach_extra = _last_social_extra_customers
		sm.todays_reach_day = sm.current_day()

# ── TaproomEvents skill tree ─────────────────────────────────────────────────
## Traffic multiplier from a hosted private event today (Trivia Night through
## Seasonal Festival). A bottle release gets its own smaller, style-savvy bump
## instead of the full event crowd — see _roll_customer_type()'s release bias.
func _events_mult() -> float:
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes == null or not tes.has_method("crowd_mult_today"):
		return 1.0
	var mult: float = tes.crowd_mult_today(_get_styles_on_tap())
	if tes.has_method("bottle_release_today") and str(tes.bottle_release_today()) != "":
		mult *= 1.25
	return mult

# ── Weather ────────────────────────────────────────────────────────────────
## Traffic multiplier from today's weather. Nice days pull a bigger crowd (and
## an extra bump if the brewery has outdoor seating); rain/snow keep people home.
func _weather_mult() -> float:
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null:
		return 1.0
	if wm.has_method("is_nice_for_taproom") and wm.is_nice_for_taproom():
		var mult := 1.20
		if _has_outdoor_seating():
			mult += 0.15   # the patio fills up on a nice day
		return mult
	# Not nice: suppress on rain/snow, near-neutral in drought.
	match int(wm.condition):
		0, 4: return 0.80   # RAINY / SNOW
		3:    return 0.95   # DROUGHT
		_:    return 1.0

## True if the brewery has outdoor seating available. Defaults to true — the
## starting lot includes a patio (see outside.tscn). A GameManager flag can
## override this once outdoor seating becomes an unlockable upgrade.
func _has_outdoor_seating() -> bool:
	var ps = get_node_or_null("/root/PatioState")
	if ps and ps.has_method("usable_table_count"):
		return int(ps.usable_table_count()) > 0   # the patio (user 12-04): open tables today
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.get("has_outdoor_seating") != null:
		return bool(gm.get("has_outdoor_seating"))
	return true

## Average seconds between spawns to hit the session target in 4 hours.
func _base_gap() -> float:
	if _session_target <= 0:
		return 999.0
	# Spread the session's guests across a ~10-minute play session, not 4 real
	# hours. Combined with 1–3 per wave this keeps the taproom feeling alive.
	var rush_sec: float = _rush_seconds()
	if _in_rush():
		var rush_waves: float = maxf(1.0, float(_session_target) * RUSH_SHARE / AVG_WAVE)
		return maxf(RUSH_MIN_GAP_SEC, rush_sec / rush_waves)
	var calm_sec: float = maxf(30.0, shift_real_sec * LAST_CALL_FRAC - rush_sec)
	var calm_waves: float = maxf(1.0, float(_session_target) * (1.0 - RUSH_SHARE) / AVG_WAVE)
	return maxf(MIN_SPAWN_GAP_SEC, calm_sec / calm_waves)

# ── Spawning ──────────────────────────────────────────────────────────────────

func _spawn_customer() -> void:
	var type := _roll_customer_type()
	_spawn_specific(type)

## TaproomHospitality WORD OF MOUTH: a happy customer tells a friend, who
## shows up right behind them. Casual-leaning crowd; a no-op if the floor's
## full or every seat is taken — _spawn_specific already handles that.
func spawn_word_of_mouth_friend() -> void:
	if _active_customers.size() >= MAX_FLOOR_CUSTOMERS:
		return
	var type := _roll_party_type()   # social crowd, not the picky reviewer types
	_spawn_specific(type)

## Someone who missed the bottle release has a pint instead. False after last call.
func welcome_from_release(type: int) -> bool:
	if _last_call_done:
		return false
	if _active_customers.size() >= MAX_FLOOR_CUSTOMERS:
		_queue_at_door(type)
		return true
	_spawn_specific(type)          # no clean seat → they wait at the door like anyone
	return true

func _spawn_specific(type: int, from_line: bool = false) -> bool:
	if customer_scene == null:
		push_warning("[CustomerSpawner] customer_scene not set.")
		return false

	# Need an open seat (solos take a bar stool). None → they wait at the door
	# (counted as tonight's arrival now).
	var seat_pos := _claim_bar_seat(not from_line)
	if seat_pos == Vector2.ZERO:
		if not from_line:
			_queue_at_door(type)
			_session_spawned += 1
		return false

	var npc: Node = customer_scene.instantiate()
	var borough   := _roll_borough_for_type(type)

	if npc.has_method("setup"):
		npc.setup(type, borough)

	# Place at spawn point (door), assign seat + exit positions
	if _spawn_point != Vector2.ZERO:
		npc.global_position = _spawn_point
	if npc.has_method("set_seat"):
		npc.set_seat(seat_pos, _exit_point)
	_apply_bar_reach(npc, seat_pos)
	_assign_seat_badge(npc, seat_pos)

	# Connect signals
	if npc.has_signal("customer_left"):
		npc.customer_left.connect(_on_customer_left)
	if npc.has_signal("togo_purchase"):
		var togo := get_node_or_null("../ToGoManager")
		if togo:
			npc.togo_purchase.connect(togo.process_sale)

	add_child(npc)
	_active_customers.append(npc)
	if not from_line:
		_session_spawned += 1
	customer_spawned.emit(npc)

	print("[CustomerSpawner] Spawned %s from %s (#%d / %d) → seat %s" % [
		CustomerBase.TYPE_NAMES.get(type, "?"),
		_borough_name(borough),
		_session_spawned,
		_session_target,
		seat_pos,
	])
	return true

# ── Party spawning ────────────────────────────────────────────────────────────

## Spawn a group of `size` (2–4) at ONE table: same borough, one shared beer, and
## one spokesperson who orders for everyone (the order is for `size` pints).
func _spawn_party(size: int) -> void:
	if customer_scene == null or size < 2:
		return

	# Seat positions for the group (index [size-1] is the spokesperson/orderer).
	# In "order at the bar" mode the spokesperson stands at the BAR to order for
	# everyone while the rest sit at the table; in table service the whole group sits.
	var order_at_bar := _is_order_at_bar()
	var positions: Array = []
	if order_at_bar:
		var bar_spot := _claim_bar_seat(false)   # the party falls back to tables — report once, below
		if bar_spot == Vector2.ZERO:
			order_at_bar = false   # bar's full — fall back to table service
		else:
			var member_seats: Array = _claim_table(size - 1) if size > 1 else []
			if (size - 1) > 0 and member_seats.is_empty():
				_release_seat(bar_spot)   # no table room; give the bar spot back
				order_at_bar = false
			else:
				positions = member_seats
				positions.append(bar_spot)   # orderer (last) stands at the bar
	if not order_at_bar:
		positions = _claim_table(size)
		if positions.is_empty():
			_nag_dirty()
			return   # no table with room

	var borough := _roll_borough_for_type(0)
	var style := _group_style_for_borough(borough)

	var members: Array = []
	for i in range(size):
		# Parties skew social (Regular/Casual/Tourist), not the picky reviewer types.
		var type := _roll_party_type()
		var npc: Node = customer_scene.instantiate()
		if npc.has_method("setup"):
			npc.setup(type, borough)
		if _spawn_point != Vector2.ZERO:
			npc.global_position = _spawn_point
		if npc.has_method("preset_order"):
			npc.preset_order(style)
		if npc.has_method("set_seat"):
			npc.set_seat(positions[i], _exit_point)
		_apply_bar_reach(npc, positions[i])
		_assign_seat_badge(npc, positions[i])
		if npc.has_signal("customer_left"):
			npc.customer_left.connect(_on_customer_left)
		if npc.has_signal("togo_purchase"):
			var togo := get_node_or_null("../ToGoManager")
			if togo:
				npc.togo_purchase.connect(togo.process_sale)
		add_child(npc)
		_active_customers.append(npc)
		members.append(npc)

	# Serve order: non-orderers first, the spokesperson LAST so they stay the click
	# target until the whole table is served.
	var orderer: Node = members[members.size() - 1]
	var serve_order: Array = []
	for i in range(members.size() - 1):
		serve_order.append(members[i])
	serve_order.append(orderer)
	for m in members:
		if m == orderer:
			m.become_orderer(serve_order)
		else:
			m.become_member(orderer)

	_session_spawned += size
	customer_spawned.emit(orderer)
	print("[CustomerSpawner] Party of %d from %s wants %s (%s)" % [
		size, _borough_name(borough), style, "bar-order" if order_at_bar else "table-service"])

## Whether new parties currently order at the bar (spokesperson comes up) vs. get
## table service (player visits the table). Toggled by the wall sign.
func _is_order_at_bar() -> bool:
	var gm = get_node_or_null("/root/GameManager")
	return gm != null and gm.get("taproom_order_at_bar") == true

## Party member type — heavily weighted to the social crowd (Regular/Casual/Tourist)
## and away from the picky reviewer types (Whale/Collector/Enthusiast); Flippers
## never come in groups. Groups are here for a good time.
func _roll_party_type() -> int:
	var weights := {
		CustomerBase.CustomerType.CASUAL_DRINKER: 40.0,
		CustomerBase.CustomerType.REGULAR:        35.0,
		CustomerBase.CustomerType.TOURIST:        18.0,
		CustomerBase.CustomerType.ENTHUSIAST:      5.0,
		CustomerBase.CustomerType.WHALE:           1.0,
		CustomerBase.CustomerType.COLLECTOR:       1.0,
	}
	var total := 0.0
	for w in weights.values():
		total += w
	var roll := randf() * total
	var cumulative := 0.0
	for type in weights:
		cumulative += weights[type]
		if roll <= cumulative:
			return type
	return CustomerBase.CustomerType.CASUAL_DRINKER

## A random preferred style for the group's borough (they came together, one taste).
func _group_style_for_borough(borough: int) -> String:
	# Early on most groups order what's on the tap list (CustomerBase.on_tap_order_chance).
	if randf() < CustomerBase.on_tap_order_chance():
		var on_tap: String = CustomerBase.pick_on_tap_style(get_tree())
		if on_tap != "":
			return on_tap
	var styles: Array = CustomerBase.BOROUGH_STYLES.get(borough, [])
	if styles.is_empty():
		return "ipa"
	return str(styles[randi() % styles.size()])

func _on_customer_left(customer: Node, _reason: String) -> void:
	_active_customers.erase(customer)
	# Free the seat this customer was using
	if customer.has_method("get") and customer.get("_seat_pos") != null:
		_release_seat(customer._seat_pos)

# ── Type rolling ──────────────────────────────────────────────────────────────

## Returns a customer type weighted by current brewery scores.
func _roll_customer_type() -> int:
	var rep   := _brewery_reputation()
	var dq    := _draft_quality()
	var flags := _flagship_count()
	var div   := _draft_diversity()
	var reg   := _regularity()

	# Build weight table
	var weights := {
		CustomerBase.CustomerType.REGULAR:        _w_regular(reg),
		CustomerBase.CustomerType.ENTHUSIAST:     _w_enthusiast(flags, dq),
		CustomerBase.CustomerType.CASUAL_DRINKER: _w_casual(dq),
		CustomerBase.CustomerType.WHALE:          _w_whale(rep, flags),
		CustomerBase.CustomerType.COLLECTOR:      _w_collector(rep),
		CustomerBase.CustomerType.TOURIST:        _w_tourist(div),
	}
	# Flippers only turn up for a TaproomEvents bottle release -- that's
	# their whole reason to exist (see CUSTOMER TYPE DISTRIBUTION up top).
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.has_method("bottle_release_today") and str(tes.bottle_release_today()) != "":
		var w_col: float = weights[CustomerBase.CustomerType.COLLECTOR]
		var w_whale: float = weights[CustomerBase.CustomerType.WHALE]
		weights[CustomerBase.CustomerType.FLIPPER] = 25.0
		weights[CustomerBase.CustomerType.COLLECTOR] = w_col + 15.0
		weights[CustomerBase.CustomerType.WHALE] = w_whale + 15.0

	var total := 0.0
	for w in weights.values():
		total += w

	var roll := randf() * total
	var cumulative := 0.0
	for type in weights:
		cumulative += weights[type]
		if roll <= cumulative:
			return type

	return CustomerBase.CustomerType.REGULAR   # fallback

## Regular: base crowd; more likely when regularity bonus is high (loyal base)
func _w_regular(reg: float) -> float:
	return 30.0 + (reg * 20.0)

## Enthusiast: drawn by flagships and draft quality
func _w_enthusiast(flags: int, dq: float) -> float:
	return 10.0 + (float(flags) * 4.0) + max(0.0, (dq - 60.0) * 0.3)

## Casual: large base; drops if draft quality word is bad
func _w_casual(dq: float) -> float:
	if dq < 50.0:
		return 15.0
	return 25.0 + max(0.0, dq - 60.0) * 0.2

## Whale: needs both reputation AND flagship recognition
func _w_whale(rep: float, flags: int) -> float:
	if rep < 60.0 or flags == 0:
		return 1.0
	return (rep - 60.0) * 0.4 + float(flags) * 2.0

## Collector: shows up when reputation is high (destination brewery)
func _w_collector(rep: float) -> float:
	if rep < 70.0:
		return 1.0
	return (rep - 70.0) * 0.5

## Tourist: driven by diversity (they want a variety to sample)
func _w_tourist(div: int) -> float:
	match div:
		0, 1: return 2.0
		2:    return 8.0
		3:    return 14.0
		_:    return 20.0

# ── Borough rolling ───────────────────────────────────────────────────────────

## Each borough's signature beer family — used to let family reputation pull in
## the drinkers who care about it (good at hoppy → more The Heights guests, etc.).
const BOROUGH_FAMILY := {
	"Maple Meadows": "farmhouse",
	"The Heights":   "hoppy",
	"Clonewood":     "crisp",
	"Vista Point":   "strong",
	"Crystal Oasis": "sour",
}

## Picks a borough for the customer, weighted by current affinity AND how known
## the brewery is for that borough's signature family.
func _roll_borough_for_type(_type: int) -> int:
	var borough_names := ["Maple Meadows", "The Heights", "Clonewood", "Vista Point", "Crystal Oasis"]
	var total := 0.0
	for name in borough_names:
		total += _borough_weight(name)

	var roll := randf() * total
	var cumulative := 0.0
	for i in range(borough_names.size()):
		cumulative += _borough_weight(borough_names[i])
		if roll <= cumulative:
			return i
	return 0

## Spawn weight for a borough: base affinity scaled by family reputation pull.
func _borough_weight(name: String) -> float:
	var base: float = max(5.0, borough_affinity.get(name, 10.0))
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.has_method("family_traffic_multiplier"):
		base *= brep.family_traffic_multiplier(BOROUGH_FAMILY.get(name, ""))
	# Social pull: a strong following/awareness/hype in this borough draws its crowd.
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.has_method("borough_pull") and sm.has_method("id_for_name"):
		var bid: String = sm.id_for_name(name)
		if bid != "":
			base *= sm.borough_pull(bid)
	return base

# ── Affinity update (called on taproom close) ─────────────────────────────────

## Updates borough affinity based on what was on tap and how good it was.
func _update_borough_affinity() -> void:
	var borough_styles := {
		"Maple Meadows": ["farmhouse", "saison", "session_ipa"],
		"The Heights":   ["ipa", "dipa", "hazy_ipa"],
		"Clonewood":     ["pilsner", "lager", "kolsch", "wheat"],
		"Vista Point":   ["imperial_stout", "barleywine", "belgian_quad"],
		"Crystal Oasis": ["sour", "gose", "kettle_sour", "wild_ale"],
	}

	var styles_on_tap: Array = _get_styles_on_tap()
	var dq := _draft_quality()

	for borough_name in borough_styles.keys():
		var preferred: Array = borough_styles[borough_name]
		var has_preferred := preferred.any(func(s): return s in styles_on_tap)

		if has_preferred:
			# Quality-weighted gain: 60 quality = base gain, 100 = 2× gain
			var quality_mult: float = max(0.0, (dq - 40.0) / 60.0)
			borough_affinity[borough_name] = min(
				AFFINITY_MAX,
				borough_affinity.get(borough_name, 10.0) + AFFINITY_GAIN_PER_SESSION * quality_mult
			)
		else:
			# Decay: they expected something and it wasn't there
			borough_affinity[borough_name] = max(
				0.0,
				borough_affinity.get(borough_name, 10.0) - AFFINITY_DECAY_PER_DAY
			)

## Returns a list of style strings for every beer currently slotted into a tap.
func _get_styles_on_tap() -> Array:
	var out := []
	var slots := get_tree().get_nodes_in_group("tap_slot")
	for slot in slots:
		var keg = slot.connected_keg if slot.get("connected_keg") != null else null
		if keg == null: continue
		var s: String = keg.get("beer_style") if keg.get("beer_style") != null else ""
		if s != "": out.append(s)
	return out

# ── Style family bucketing ────────────────────────────────────────────────────

func _style_family(style: String) -> String:
	if style in ["ipa", "dipa", "hazy_ipa", "session_ipa", "pale_ale"]:
		return "hoppy"
	if style in ["stout", "porter", "imperial_stout"]:
		return "dark"
	if style in ["pilsner", "lager", "kolsch", "wheat", "hefeweizen"]:
		return "lager_wheat"
	if style in ["sour", "gose", "kettle_sour", "wild_ale", "berliner"]:
		return "sour"
	if style in ["farmhouse", "saison", "belgian_quad", "tripel", "dubbel"]:
		return "belgian_farmhouse"
	if style in ["barleywine", "wee_heavy", "old_ale"]:
		return "strong_ale"
	return "other"

func _borough_name(idx: int) -> String:
	match idx:
		0: return "Maple Meadows"
		1: return "The Heights"
		2: return "Clonewood"
		3: return "Vista Point"
		4: return "Crystal Oasis"
	return "Unknown"

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "borough_affinity": borough_affinity.duplicate() }

func load_save_data(data: Dictionary) -> void:
	var saved: Dictionary = data.get("borough_affinity", {})
	for k in saved:
		borough_affinity[k] = float(saved[k])

## Shared table / bar badge so the order dropdown and the guest match (T1, B2…).
func _assign_seat_badge(npc: Node, seat_pos: Vector2) -> void:
	if npc == null or not npc.has_method("set_seat_badge"):
		return
	npc.set_seat_badge(_badge_for_seat(seat_pos))

func _badge_for_seat(seat_pos: Vector2) -> String:
	for i in _bar_seats.size():
		if (_bar_seats[i]["pos"] as Vector2).distance_to(seat_pos) < 4.0:
			return "B%d" % (i + 1)
	for ti in _tables.size():
		for s in _tables[ti]:
			if (s["pos"] as Vector2).distance_to(seat_pos) < 4.0:
				return "T%d" % (ti + 1)
	return "?"

## Bar-stool customers are served across the counter (longer reach than a table).
func _apply_bar_reach(npc: Node, seat_pos: Vector2) -> void:
	if not ("serve_radius" in npc):
		return
	for s in _bar_seats:
		if (s["pos"] as Vector2).is_equal_approx(seat_pos):
			npc.serve_radius = npc.BAR_SERVE_RADIUS
			if "is_bar_seat" in npc:
				npc.is_bar_seat = true   # box-shaped reach across the counter
			return
