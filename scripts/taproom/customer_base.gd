# customer_base.gd
#
# All taproom customers. Same pixel footprint as the player (28×56px).
# Each type has a distinct body color so they're easy to spot in the crowd.
#
# CUSTOMER TYPES AND COLORS:
#   Regular         → warm tan        Color(0.85, 0.72, 0.55)
#   Enthusiast      → hop green       Color(0.35, 0.75, 0.35)
#   Casual Drinker  → sky blue        Color(0.45, 0.70, 0.90)
#   Whale           → deep purple     Color(0.55, 0.25, 0.75)
#   Flipper         → bright orange   Color(0.95, 0.55, 0.10)
#   Collector       → teal            Color(0.15, 0.65, 0.65)
#   Tourist         → red             Color(0.85, 0.25, 0.25)
#
# BOROUGH BEER PREFERENCES:
#   Maple Meadows   → farmhouse ales, saisons, session IPAs
#   The Heights     → IPAs, DIPAs, hazy IPAs
#   Clonewood       → pilsners, lagers, kolsch, wheat beers
#   Vista Point     → imperial stouts, barleywines, Belgian quads
#   Crystal Oasis   → sours, goses, fruited kettle sours, wild ales
#
# GAMEPLAY LOOP (this class manages all of it):
#   1. CustomerSpawner calls set_seat(seat_pos, exit_pos) after instantiating
#   2. Customer walks from spawn position to seat_pos  (WALKING_IN)
#   3. Arrives → calls OrderManager.add_order(), shows speech bubble (WAITING)
#   4. Player pours pints, walks over, CLICKS the customer → serve picker;
#      player chooses which poured style to hand over                 (DRINKING)
#   5. Customer drinks, satisfaction updates, considers to-go sale
#   6. After enjoying their drink, customer walks to exit and frees   (LEAVING)

extends CharacterBody2D
class_name CustomerBase

## Varied wordings for gripes / prompts (see customer_lines.gd).
const CustLines := preload("res://scripts/taproom/customer_lines.gd")

# ── Enums ─────────────────────────────────────────────────────────────────────

enum CustomerType {
	REGULAR,
	ENTHUSIAST,
	CASUAL_DRINKER,
	WHALE,
	FLIPPER,
	COLLECTOR,
	TOURIST,
}

enum Borough {
	MAPLE_MEADOWS,
	THE_HEIGHTS,
	CLONEWOOD,
	VISTA_POINT,
	CRYSTAL_OASIS,
}

enum CustomerState {
	WALKING_IN,
	WAITING,
	DRINKING,
	LEAVING,
}

## Group / party role. SOLO = walked in alone (bar stool). A party sits at one
## table: the ORDERER speaks for the group and holds ONE order for N pints; the
## MEMBERs just wait and get served through the orderer.
enum PartyRole { SOLO, ORDERER, MEMBER }

# ── Borough → preferred styles ────────────────────────────────────────────────

const BOROUGH_STYLES: Dictionary = {
	Borough.MAPLE_MEADOWS: ["farmhouse", "saison", "session_ipa"],
	Borough.THE_HEIGHTS:   ["ipa", "dipa", "hazy_ipa"],
	Borough.CLONEWOOD:     ["pilsner", "lager", "kolsch", "wheat"],
	Borough.VISTA_POINT:   ["imperial_stout", "barleywine", "belgian_quad"],
	Borough.CRYSTAL_OASIS: ["sour", "gose", "kettle_sour", "wild_ale"],
}

# ── Type → body color ─────────────────────────────────────────────────────────

const TYPE_COLORS: Dictionary = {
	CustomerType.REGULAR:        Color(0.85, 0.72, 0.55),   # warm tan
	CustomerType.ENTHUSIAST:     Color(0.35, 0.75, 0.35),   # hop green
	CustomerType.CASUAL_DRINKER: Color(0.45, 0.70, 0.90),   # sky blue
	CustomerType.WHALE:          Color(0.55, 0.25, 0.75),   # deep purple
	CustomerType.FLIPPER:        Color(0.95, 0.55, 0.10),   # bright orange
	CustomerType.COLLECTOR:      Color(0.15, 0.65, 0.65),   # teal
	CustomerType.TOURIST:        Color(0.85, 0.25, 0.25),   # red
}

# ── Type → display name ───────────────────────────────────────────────────────

const TYPE_NAMES: Dictionary = {
	CustomerType.REGULAR:        "Regular",
	CustomerType.ENTHUSIAST:     "Enthusiast",
	CustomerType.CASUAL_DRINKER: "Casual",
	CustomerType.WHALE:          "Whale",
	CustomerType.FLIPPER:        "Flipper",
	CustomerType.COLLECTOR:      "Collector",
	CustomerType.TOURIST:        "Tourist",
}

# ── Patience (seconds before leaving if unserved) ─────────────────────────────

const BASE_PATIENCE: Dictionary = {
	CustomerType.REGULAR:        180.0,
	CustomerType.ENTHUSIAST:     300.0,
	CustomerType.CASUAL_DRINKER:  90.0,
	CustomerType.WHALE:          420.0,
	CustomerType.FLIPPER:         60.0,
	CustomerType.COLLECTOR:      360.0,
	CustomerType.TOURIST:        150.0,
}

# ── TaproomHospitality PATIENT CROWD ("customers wait X% longer") ─────────────
# Descriptive text, not a percent node — read the tier directly (same pattern
# as mess_manager.gd's CellarCIP Messes / pour_minigame.gd's EASY CROWD).
const PATIENT_CROWD_PCT: Dictionary = {1: 10.0, 2: 20.0, 3: 30.0, 4: 40.0}

static func _patient_crowd_mult() -> float:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes("TaproomHospitality"):
		if String(n.get("branch", "")).to_upper() == "PATIENT CROWD" \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return 1.0 + PATIENT_CROWD_PCT.get(best, 0.0) / 100.0

## TaproomHospitality WORD OF MOUTH ("X% chance of bringing a friend") is a
## real percent node — roll it and, on a proc, ask the spawner for one extra
## walk-in right now.
func _roll_word_of_mouth() -> void:
	var chance: float = SkillTreeDatabase.max_effect(
			"TaproomHospitality", "WORD OF MOUTH", "percent", SkillTreeProgress.unlocked) / 100.0
	if chance <= 0.0 or randf() > chance:
		return
	var spawner := get_tree().get_first_node_in_group("customer_spawner")
	if spawner and spawner.has_method("spawn_word_of_mouth_friend"):
		spawner.spawn_word_of_mouth_friend()

## "Quality earns the reorder": a happy SOLO customer may order a second pint
## instead of leaving — SalesDemand.p_second_pint(satisfaction) on any day, or
## the TaproomEvents skill-tree chance on an event / bottle-release day ("people
## at events drink one beer more"), whichever is higher. Capped at one bonus
## round per visit; under 50 satisfaction nobody stays for another. (Solo only —
## a party's order belongs to the table's orderer, not an individual, so
## re-ordering there would reorder for everyone.) Returns true if they're
## staying for another.
func _maybe_order_another() -> bool:
	if _bonus_round_used or satisfaction < 50.0 or party_role != PartyRole.SOLO:
		return false
	var chance: float = 0.0
	var sd = get_node_or_null("/root/SalesDemand")
	if sd and sd.has_method("p_second_pint"):
		chance = sd.p_second_pint(satisfaction)
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.has_method("bonus_round_chance_today"):
		chance = maxf(chance, tes.bonus_round_chance_today())
	if chance <= 0.0 or randf() > chance:
		return false
	_bonus_round_used = true
	_state = CustomerState.WAITING
	patience_timer = 0.0
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("add_order"):
		om.add_order(self, _order_style)
	_show_speech("One more, please! 🍺")
	return true

# ── To-go purchase chance ─────────────────────────────────────────────────────

const TOGO_CHECK_CHANCE: Dictionary = {
	CustomerType.REGULAR:        0.40,
	CustomerType.ENTHUSIAST:     0.60,
	CustomerType.CASUAL_DRINKER: 0.15,
	CustomerType.WHALE:          1.00,
	CustomerType.FLIPPER:        0.10,
	CustomerType.COLLECTOR:      1.00,
	CustomerType.TOURIST:        0.50,
}

# ── Walk config ───────────────────────────────────────────────────────────────

const WALK_SPEED:    float = 55.0   # px / second
const ARRIVAL_DIST:  float = 6.0    # stop when this close to target

# ── Click-to-serve ────────────────────────────────────────────────────────────
# Serving is mouse-driven (so it never fights the [E] keg binding): click a
# WAITING customer while standing near them → a picker lists every beer style
# currently poured on the bar, and the player chooses which to hand over.
const SERVE_RADIUS: float = 100.0   # how close the player must be to serve
## Bar stools are served ACROSS the counter: the player leans on the bar from the
## staff lane, so the reach is a bit longer than walking up to a table. Set by the
## spawner for bar-stool seats. (Still short enough that the back-wall taps are
## out of reach — pour at the taps, step down to the bar to serve.)
const BAR_SERVE_RADIUS: float = 120.0
var serve_radius: float = SERVE_RADIUS

## Bar-stool "hit box": instead of a circle (which only just reached straight
## across the counter and missed any diagonal), a bar customer can be served by a
## player anywhere in a box on the staff side of the bar in front of their stool.
## Offsets are relative to the customer (stool at y≈285, counter y 215–245, the
## player's centre can get to y≈187 leaning on the bar).
const BAR_REACH_HALF_W: float = 72.0    # stools are 60 apart → a little overlap
## Player centre ≥ y≈167 (stool 285 − 118): the bar-side half of the staff lane.
## The tap pour zones stop at player centre y≈165, so pad A never pours AND serves.
const BAR_REACH_UP:     float = 91.0    # how far behind the bar (toward the taps) — stool 258 − 91 = 167, same pour/serve split
const BAR_REACH_DOWN:   float = 40.0    # still works from the customer's own side
var is_bar_seat: bool = false           # set by CustomerSpawner._apply_bar_reach
var seat_badge: String = ""             # shared table/bar badge, e.g. T1 / B2
var _badge_label: Label = null

## True if the player is close enough to hand this customer a beer.
func player_in_serve_reach(player: Node2D) -> bool:
	if player == null:
		return false
	# Measured along the ROOM axes (World/Taproom is turned — TaproomView): room +y
	# is the customer side of the bar, -y toward the taps, whichever way it faces.
	var d: Vector2 = _to_room_dir(player.global_position - global_position)
	if is_bar_seat:
		if absf(d.x) <= BAR_REACH_HALF_W and d.y >= -BAR_REACH_UP and d.y <= BAR_REACH_DOWN:
			return true
	return d.length() <= serve_radius

# ── Instance variables ────────────────────────────────────────────────────────

var customer_type: CustomerType = CustomerType.REGULAR
var home_borough:  Borough      = Borough.MAPLE_MEADOWS
var _state: CustomerState       = CustomerState.WALKING_IN

var satisfaction:    float = 50.0
var patience_timer:  float = 0.0
var max_patience:    float = 180.0
var pints_drunk:     int   = 0
var has_been_served: bool  = false

var _seat_pos:  Vector2 = Vector2.ZERO
var _exit_pos:  Vector2 = Vector2.ZERO
var _order_style:  String = ""   # the exact target style (always set)
var _order_family: String = ""   # family of the target style
var _want_exact_style: bool = false   # false early (asks for family), true once picky
var _wants_togo: bool = false    # after their pint, may want a CASE to take home
var _bonus_round_used: bool = false   # TaproomEvents: only ONE extra beer per visit
var _togo_style: String = ""     # the style they'd take to-go
var _serve_picker: Node = null   # open serve picker (null when closed)

# ── Group / party ─────────────────────────────────────────────────────────────
var party_role: int = PartyRole.SOLO
var party_members: Array = []      # ORDERER: all members in SERVE order (orderer last)
var party_orderer: Node = null     # MEMBER: the spokesperson holding the order
var _party_size: int = 1
var _party_remaining: int = 1      # ORDERER: pints not yet served (for the ticket)
var _preset_style: String = ""     # group beer assigned by the spawner (shared)
## Parties are out to have a good time — softer on a wrong-ish style than solos.
const PARTY_LENIENCY: float = 0.6

# ── Visual node refs ──────────────────────────────────────────────────────────

@onready var body_rect:     ColorRect   = get_node_or_null("Body")
@onready var patience_bar:  ProgressBar = get_node_or_null("PatienceBar")
@onready var name_label:    Label       = get_node_or_null("TypeLabel")
@onready var speech_bubble: Label       = get_node_or_null("SpeechBubble")

# ── Signals ───────────────────────────────────────────────────────────────────

signal customer_left(customer: Node, reason: String)
signal togo_purchase(customer: Node, pack_type: String, beer_name: String)

# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	add_to_group("pad_y_target")   # pad Y serves (the mouse clicks)
	max_patience = BASE_PATIENCE.get(customer_type, 180.0) * _patient_crowd_mult()
	patience_timer = 0.0
	# Customers don't pathfind — they walk a straight line to their seat. Disable
	# collision so they glide past walls/equipment instead of getting stuck.
	# (Serving is distance-based, so they don't need a collision body.)
	collision_layer = 0
	collision_mask = 0
	z_index = 2   # always in front of the 3D bar counter (z 1) — guests sit on the customer side
	add_to_group("customers")
	_apply_visuals()
	_ensure_badge_label()
	if seat_badge != "" and _badge_label:
		_badge_label.text = seat_badge
	# (12-11) keep upright with the turned view even while the game is paused
	# (menus, the opening swing) — the order bubble read sideways otherwise.
	var tv0 = get_node_or_null("/root/TaproomView")
	if tv0 and tv0.has_signal("angle_changed"):
		tv0.angle_changed.connect(_on_view_angle)
	_face_view.call_deferred()
	if speech_bubble:
		speech_bubble.visible = false

func _process(delta: float) -> void:
	# Turned taproom view: stand upright on screen (collision is off, so the
	# whole customer can rotate with the camera).
	_face_view()
	# The green patience bar over a customer's head only shows while they wait for
	# their SECOND beer (the "one more, please" round) — it's the cue that this
	# customer wants another. First-order waits are shown by the order bubble/tickets.
	if patience_bar:
		patience_bar.visible = _bonus_round_used and _state == CustomerState.WAITING
	match _state:
		CustomerState.WALKING_IN:
			_ensure_route()
			if not _route_in.is_empty():
				_walk_toward(_route_in[0], delta)
				if global_position.distance_to(_route_in[0]) < ARRIVAL_DIST * 2.0:
					_route_in.pop_front()
			else:
				_walk_toward(_seat_pos, delta)
				if global_position.distance_to(_seat_pos) < ARRIVAL_DIST:
					_arrive_at_seat()
					_gripe_about_walkway()

		CustomerState.WAITING:
			# Members don't time out on their own — the orderer runs the group's
			# patience and takes the table with it if it walks out.
			if party_role != PartyRole.MEMBER:
				patience_timer += delta
				_update_patience_bar()
				if patience_timer >= max_patience:
					_leave("impatient")

		CustomerState.DRINKING:
			# timer managed in receive_pint (async); here just the "Ask?" hint
			if not _asked and Engine.get_process_frames() % 6 == 0:
				_set_chat_hint(can_chat_now(get_tree().get_first_node_in_group("player") as Node2D))

		CustomerState.LEAVING:
			if not _route_out.is_empty():
				_walk_toward(_route_out[0], delta)
				if global_position.distance_to(_route_out[0]) < ARRIVAL_DIST * 2.0:
					_route_out.pop_front()
			else:
				_walk_toward(_exit_pos, delta)
				if global_position.distance_to(_exit_pos) < ARRIVAL_DIST:
					queue_free()

## Advance this customer's wait by `delta` seconds even while the game is PAUSED —
## e.g. the player is parked at a tap in the pour screen. Only seated, waiting
## customers lose patience. Actually leaving is handled by _process once the game
## resumes (so we never free a node mid-pour). This is what makes "wait for the
## foam to settle" cost real service time.
func advance_wait(delta: float) -> void:
	if _state == CustomerState.WAITING:
		patience_timer += delta
		_update_patience_bar()

## True while seated and waiting to be served (used by the order-ticket HUD).
func is_waiting() -> bool:
	return _state == CustomerState.WAITING

## What this customer is asking for, as shown in their bubble: the beer FAMILY
## early on, or the exact STYLE once they're picky. For the order-ticket HUD.
func order_request_text() -> String:
	if _order_style == "":
		return "…"
	var base: String = _order_style.replace("_", " ").capitalize() if _want_exact_style \
			else StyleSimilarity.family_display(_order_family).capitalize()
	if party_role == PartyRole.ORDERER:
		return "Table ×%d — %s" % [maxi(_party_remaining, 1), base]
	return base

## 0.0 (just sat down) → 1.0 (about to leave). For patience bars.
func patience_fraction() -> float:
	if max_patience <= 0.0:
		return 0.0
	return clampf(patience_timer / max_patience, 0.0, 1.0)

## Seconds of patience still left. Order tickets sort most-urgent first.
func remaining_patience() -> float:
	return maxf(max_patience - patience_timer, 0.0)

func set_seat_badge(badge: String) -> void:
	seat_badge = badge
	_ensure_badge_label()
	if _badge_label:
		_badge_label.text = badge
		_badge_label.visible = badge != ""

# ── Click-to-serve ────────────────────────────────────────────────────────────

## Left-click ON the customer → open the serve picker (if near + waiting).
## We hit-test in _input (manual world-space rect) instead of relying on an Area2D
## because the bar / tap interaction areas overlap the seats and would otherwise
## steal the click — the same reason vessel_interaction.gd falls back to _input.
## get_global_mouse_position() is world-space, so it stays correct under the
## taproom camera zoom.
func _input(event: InputEvent) -> void:
	if _state == CustomerState.DRINKING:
		# Click a drinking guest → "Ask how it is" (pad: Y via pad_y_use).
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
				and not get_viewport().is_input_handled() and not MenuStack.pointer_over_ui() and _click_hits_me():
			var ms0 = get_node_or_null("/root/MenuStack")
			var pl := get_tree().get_first_node_in_group("player") as Node2D
			if not (ms0 and ms0.is_open()) and can_chat_now(pl):
				ask_experience()
				get_viewport().set_input_as_handled()
		return
	if _state != CustomerState.WAITING:
		return
	# Controller A → serve the NEAREST waiting customer in reach (taps live on the
	# back wall now, so A at the bar no longer competes with pouring).
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		_try_pad_a_serve()
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if get_viewport().is_input_handled():
		return   # another customer / UI already took this click
	var ms = get_node_or_null("/root/MenuStack")
	if (ms and ms.is_open()) or MenuStack.pointer_over_ui():
		return   # a menu/overlay is up — don't serve through it
	if not _click_hits_me():
		return
	_try_open_serve_picker()
	get_viewport().set_input_as_handled()

## True if this customer is waiting and the player can reach them right now.
func can_serve_now(player: Node2D) -> bool:
	return _state == CustomerState.WAITING and player_in_serve_reach(player)

## Pad A: open the serve picker if this is the closest servable customer and the
## player isn't standing at a tap (the tap's A = pour wins there).
func _try_pad_a_serve() -> void:
	if get_viewport().is_input_handled():
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null or not can_serve_now(player):
		return
	for t in get_tree().get_nodes_in_group("tap_handles"):
		if is_instance_valid(t) and t.get("_player_nearby") == true:
			return   # at the taps → A pours
	var my_d: float = global_position.distance_to(player.global_position)
	for c in get_tree().get_nodes_in_group("customers"):
		if c == self or not is_instance_valid(c) or not c.has_method("can_serve_now"):
			continue
		if c.can_serve_now(player) and (c as Node2D).global_position.distance_to(player.global_position) < my_d:
			return   # someone closer gets this press
	_try_open_serve_picker()
	get_viewport().set_input_as_handled()

## True if the mouse is over this customer's body. Generous rect (origin ≈ centre);
## serving also requires proximity, so a forgiving click target is fine.
func _click_hits_me() -> bool:
	# Local space, so the box follows the customer when the taproom view is turned.
	return Rect2(Vector2(-26, -50), Vector2(52, 82)).has_point(to_local(get_global_mouse_position()))

## Open the picker so the player can choose which poured beer to hand over.
## Requires the player to be near (you carry the beer to them) and at least one
## pint poured on the bar.
func _try_open_serve_picker() -> void:
	# Clicking ANY tablemate serves the group — route to the orderer who holds the
	# order (a member has none of its own).
	var oc: Node = self
	if party_role == PartyRole.MEMBER and is_instance_valid(party_orderer):
		oc = party_orderer
	if oc._serve_picker != null and is_instance_valid(oc._serve_picker):
		return   # already open for this table

	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null or not player_in_serve_reach(player):
		_flash_speech(CustLines.pick("bring_over"))
		return

	var om := get_node_or_null("/root/OrderManager")
	if om == null or not om.has_method("staged_count") or int(om.staged_count()) <= 0:
		_flash_speech(CustLines.pick("pour_first"))
		return

	var picker := ServePicker.new()
	picker.setup(oc, om)
	get_tree().current_scene.add_child(picker)
	oc._serve_picker = picker

## The exact style this customer ordered (for the serve picker's match hints).
func wanted_style() -> String:
	return _order_style

## True once the customer is picky about the exact style (vs. just a family).
func wants_exact() -> bool:
	return _want_exact_style

## Friendly type name (e.g. "Whale") for the serve picker title.
func type_display() -> String:
	return TYPE_NAMES.get(customer_type, "Customer")

# ── Setup (called by CustomerSpawner right after instantiate) ─────────────────

## Assign customer type and home borough.
func setup(type: CustomerType, borough: Borough) -> void:
	customer_type = type
	home_borough  = borough
	max_patience  = BASE_PATIENCE.get(type, 180.0) * _patient_crowd_mult()
	_apply_visuals()

## Tell the customer where to walk to (seat) and where the exit is.
func set_seat(seat_pos: Vector2, exit_pos: Vector2) -> void:
	_seat_pos = seat_pos
	_exit_pos = exit_pos
	_state = CustomerState.WALKING_IN
	_route_in.clear()
	_route_planned = false

# ── Walking route (no pathfinding: a few waypoints) ───────────────────────────
# Customers have no collision (they'd get stuck), so a straight line from the door
# cut right through the cold room's walls. Now: step in through the door, go round
# the cold room's outer corner if the straight line would cross it, then to the seat.
# Leaving walks the same route backwards.
const ROUTE_AVOID_PAD: float = 28.0
var _route_in: Array = []        # waypoints still to walk on the way in
var _route_out: Array = []       # waypoints on the way out (reverse of the way in)
var _route_planned: bool = false
var _walkway_hits: Array = []    # heavy equipment met on the way in (labels)

func _avoid_rects() -> Array:
	var out: Array = []
	var sg = get_node_or_null("/root/SiteGrid")
	if sg != null and sg.get("cold_rect") is Array and (sg.cold_rect as Array).size() == 4:
		var cr: Array = sg.cold_rect
		out.append(Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3])).grow(ROUTE_AVOID_PAD))
	return out

static func _segment_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	for i in range(21):
		if r.has_point(a.lerp(b, float(i) / 20.0)):
			return true
	return false

## Waypoints from `from` to `to` (exclusive of `from`, inclusive of `to`).
func _plan_route(from: Vector2, to: Vector2) -> Array:
	var pts: Array = []
	var step_in := from + Vector2(0.0, -46.0)      # through the doorway first
	pts.append(step_in)
	var cur := step_in
	# A patio seat (user 12-04): walk to the patio door in the tap wall, through it,
	# then out to the table.
	var legs: Array = [to]
	var ps = get_node_or_null("/root/PatioState")
	if ps and ps.is_patio_point(_to_room(to)):
		legs = [_from_room(ps.DOOR_IN), _from_room(ps.DOOR_OUT), to]
	for leg in legs:
		var target: Vector2 = leg
		for r in _avoid_rects():
			var rr: Rect2 = r
			if _segment_hits_rect(cur, target, rr):
				# go round the corner nearest the door side (bottom-right / bottom-left)
				var corner := Vector2(rr.end.x, rr.end.y) if target.x >= rr.get_center().x else Vector2(rr.position.x, rr.end.y)
				pts.append(corner)
				cur = corner
		pts.append(target)
		cur = target
	return pts

func _ensure_route() -> void:
	if _route_planned:
		return
	_route_planned = true
	_route_in = _plan_route(global_position, _seat_pos)
	_route_in.pop_back()                            # the seat itself is the final target
	_route_out = _route_in.duplicate()
	_route_out.reverse()
	_check_walkway([global_position] + _route_in + [_seat_pos])

# ── Heavy equipment in the walkway ────────────────────────────────────────────
# People don't want to squeeze past a forklift or a fermenter to get a beer. If the
# route from the door to their seat passes close to heavy gear, they notice: a gripe
# on arrival, a small satisfaction hit, and it goes in the day's reviews.
const WALKWAY_CLEARANCE: float = 26.0
const WALKWAY_SAT_PENALTY: float = 6.0     # per piece of gear, max 2 counted

func _walkway_obstacles() -> Array:
	var out: Array = []   # [{pos, r, label}]
	var tree := get_tree()
	for g in [["fermentor_tanks", 34.0, "a fermenter"], ["bright_tanks", 34.0, "a bright tank"],
			["cip_pump", 22.0, "the CIP cart"], ["pallet_jacks", 22.0, "a pallet jack"],
			["forklifts", 40.0, "a forklift"]]:
		for n in tree.get_nodes_in_group(g[0]):
			if n is Node2D:
				out.append({"pos": (n as Node2D).global_position, "r": float(g[1]), "label": str(g[2])})
	var scene := tree.current_scene
	if scene:
		var lg := scene.get_node_or_null("World/Logistics")
		if lg:
			for n in lg.get_children():
				if n is Node2D and String(n.name).begins_with("Forklift") and not (n as Node2D).is_in_group("forklifts"):
					out.append({"pos": (n as Node2D).global_position, "r": 40.0, "label": "a forklift"})
	return out

func _check_walkway(path: Array) -> void:
	_walkway_hits.clear()
	for o in _walkway_obstacles():
		var p: Vector2 = o["pos"]
		for i in range(path.size() - 1):
			var c := Geometry2D.get_closest_point_to_segment(p, path[i], path[i + 1])
			if c.distance_to(p) < float(o["r"]) + WALKWAY_CLEARANCE:
				if not _walkway_hits.has(o["label"]):
					_walkway_hits.append(o["label"])
				break

func _gripe_about_walkway() -> void:
	if _walkway_hits.is_empty():
		return
	var what: String = str(_walkway_hits[0])
	_float_text(CustLines.pick("walkway", what), Color(1.0, 0.65, 0.4))
	var rep = get_node_or_null("/root/TaproomReputation")
	if rep and rep.has_method("record_walkway_obstacle"):
		for h in _walkway_hits:
			rep.record_walkway_obstacle(str(h))

# ── Party setup (called by the spawner) ───────────────────────────────────────

## Share the whole group's chosen beer (every member scores against this style).
func preset_order(style: String) -> void:
	_preset_style = style
	# Set the wanted style now, not on arrival: the orderer can sit first and the
	# table's pints may reach a member who is still walking to their seat.
	_order_style  = style
	_order_family = StyleSimilarity.family_of(style)

## Make this customer the group's spokesperson. serve_members = every member in
## the order they'll be served (this orderer LAST, so it stays the click target
## until the table is fully served).
func become_orderer(serve_members: Array) -> void:
	party_role = PartyRole.ORDERER
	party_members = serve_members
	_party_size = serve_members.size()
	_party_remaining = _party_size

## Make this customer a silent member of `orderer`'s group.
func become_member(orderer: Node) -> void:
	party_role = PartyRole.MEMBER
	party_orderer = orderer

## Called by OrderManager as the group is served, so the ticket shows N left.
func set_party_remaining(n: int) -> void:
	_party_remaining = n

## Pints this order still needs right now — the whole remaining table for an
## orderer, else 1. The serve picker uses this to cap the quantity steppers.
func pints_needed() -> int:
	if party_role == PartyRole.ORDERER:
		return maxi(_party_remaining, 0)
	return 1

## True when this is a group order — the serve picker then shows per-style
## quantity steppers instead of one-click-per-pint.
func is_group_order() -> bool:
	return party_role == PartyRole.ORDERER

# ── Serving ───────────────────────────────────────────────────────────────────

# Hand-blown glassware is a treat customers appreciate: they forgive most of a
## wrong-glass penalty, and reward the right beer in a blown glass with a bonus.
const BLOWN_WRONG_FORGIVE: float = 0.6   # add back 60% of a wrong-glass penalty
const BLOWN_RIGHT_BONUS: float   = 4.0   # extra satisfaction for the ideal blown pairing

## Called when a delivered pint is handed over (OrderManager._deliver_pint).
## pint = { style, beer_quality, pour_tag, glass_id, pour_age_sec, keg_days_old }
func receive_pint(pint: Dictionary) -> void:
	has_been_served = true
	pints_drunk    += 1
	_state = CustomerState.DRINKING
	# how much of their patience the wait used up (for "Ask how it is")
	var wait_frac: float = clampf(patience_timer / maxf(max_patience, 1.0), 0.0, 1.0)
	patience_timer = 0.0
	_hide_speech()
	_chat_hint_on = false   # bubble just got hidden
	_asked = false          # a new pint → something new to ask about

	var served_style: String = str(pint.get("style", ""))
	var beer_quality: float  = float(pint.get("beer_quality", 60.0))
	var pour_tag: String     = str(pint.get("pour_tag", "perfect"))
	var glass_id: String     = str(pint.get("glass_id", "shaker_pint"))
	var pour_age: float      = float(pint.get("pour_age_sec", 0.0))
	var keg_days: float      = float(pint.get("keg_days_old", 0.0))
	var delivered_oz: float  = float(pint.get("delivered_oz", 16.0))
	var nominal_oz: float    = float(pint.get("nominal_oz", 16.0))
	var has_foot: bool       = bool(pint.get("has_foot", false))
	var undercarb: bool      = bool(pint.get("undercarb", false))

	# Demand-aware style match + glass fit run through the full serve score.
	var style_penalty := style_order_penalty(served_style)
	var glass_q := GlassMatch.quality(glass_id, served_style)
	var result := ServeScore.calculate(beer_quality, pour_tag, glass_q, pour_age, keg_days, style_penalty, delivered_oz, nominal_oz, has_foot)
	var score: float = float(result["score"])

	# Glass fit adjustment. Hand-blown glasses are a treat, so customers forgive a
	# wrong pairing far more than for a plain glass — and reward the RIGHT one extra.
	var is_blown := glass_id.begins_with("blown:")
	var glass_adj := float(result["glass"])
	var glass_felt := glass_adj   # what the glass actually did to THIS guest (for Ask)
	if glass_adj < 0.0:
		if is_blown:
			# Forgive most of the wrong-glass sting; skip the borough strictness bump.
			score = clampf(score - glass_adj * BLOWN_WRONG_FORGIVE, 0.0, 100.0)
			glass_felt = glass_adj * (1.0 - BLOWN_WRONG_FORGIVE)
		else:
			# Borough makes a wrong glass hurt more/less (Crystal Oasis harsh; Clonewood easy).
			score = clampf(score + glass_adj * (GlassMatch.borough_strictness(home_borough) - 1.0), 0.0, 100.0)
			glass_felt = glass_adj * GlassMatch.borough_strictness(home_borough)
	elif is_blown and GlassMatch.is_ideal(glass_id, served_style):
		# The right beer in your own hand-blown glass — a little extra delight.
		score = clampf(score + BLOWN_RIGHT_BONUS, 0.0, 100.0)
		glass_felt = glass_adj + BLOWN_RIGHT_BONUS

	# Squeezed past heavy gear to get here? It sours the visit a little.
	var walkway_adj: float = -WALKWAY_SAT_PENALTY * float(mini(_walkway_hits.size(), 2))
	score = clampf(score + walkway_adj, 0.0, 100.0)
	satisfaction = score
	# Tap line (TapLineState): a dirty line, the last beer's flavour, or cleaner
	# that was never rinsed out. Lowers how much they like it — never the price.
	var line_pen: float = float(pint.get("line_penalty", 0.0))
	if line_pen > 0.0:
		score = clampf(score - line_pen, 0.0, 100.0)
		satisfaction = score
		var notes: Array = pint.get("line_notes", [])
		if "cleaner" in notes:
			_float_text(CustLines.pick("line_cleaner"), Color(1.0, 0.5, 0.4))
		elif "carry" in notes:
			_float_text(CustLines.pick("line_carry"), Color(1.0, 0.7, 0.45))
		elif "dirty" in notes:
			_float_text(CustLines.pick("line_dirty"), Color(1.0, 0.7, 0.45))
	print("[Customer] Served %s (wanted %s): satisfaction %.0f" % [served_style, _order_style, score])
	# Everything this guest noticed, kept for "Ask how it is" (CustomerChat).
	_experience = {
		"beer_name":    str(pint.get("beer_name", "")),
		"served":       served_style,
		"wanted":       _wish_style if _wish_style != "" else _order_style,
		"settled_for":  _settled_for,
		"style_match":  StyleSimilarity.family_of(served_style) == _order_family,
		"beer_quality": beer_quality,
		"pour_tag":     pour_tag,
		"glass_id":     glass_id,
		"glass_q":      glass_q,
		"blown":        is_blown,
		"keg_days":     keg_days,
		"pour_age":     pour_age,
		"undercarb":    undercarb,
		"delivered_oz": delivered_oz,
		"nominal_oz":   nominal_oz,
		"line_notes":   (pint.get("line_notes", []) as Array).duplicate() if pint.get("line_notes") is Array else [],
		"walkway":      _walkway_hits.duplicate(),
		"wait_frac":    wait_frac,
		"sat":          score,
		"parts": {      # points each factor added / took away (ServeScore + extras)
			"beer":     beer_quality,
			"pour":     float(result["pour"]),
			"glass":    glass_felt,
			"pour_age": float(result["pour_age"]),
			"keg":      float(result["keg_freshness"]),
			"style":    float(result["style"]),
			"volume":   float(result["volume"]),
			"walkway":  walkway_adj,
			"line":     -line_pen,
		},
	}

	# Feed the day's reputation log (drives end-of-day reviews / complaints / tips).
	var rep = get_node_or_null("/root/TaproomReputation")
	if rep and rep.has_method("record_serve"):
		rep.record_serve({
			"sat":            score,
			"beer_quality":   beer_quality,
			"wanted":         _order_style,
			"served":         served_style,
			"style_mismatch": StyleSimilarity.family_of(served_style) != _order_family,
			"glass":          glass_q,
			"pour":           pour_tag,
			"keg_days":       keg_days,
			"pour_age":       pour_age,
			"undercarb":      undercarb,
			"type_name":      str(TYPE_NAMES.get(customer_type, "Customer")),
			"reviewer":       customer_type in [CustomerType.ENTHUSIAST, CustomerType.COLLECTOR, CustomerType.FLIPPER, CustomerType.WHALE],
		})

	# SalesDemand pour ledger: every pint that reaches a drinker counts toward the
	# weekly sales report and the lifetime BBL POURED per borough × style.
	var sd = get_node_or_null("/root/SalesDemand")
	if sd and sd.has_method("record_pour"):
		sd.record_pour(_borough_name().to_lower().replace(" ", "_"), served_style,
			delivered_oz, beer_quality, score, "taproom", str(pint.get("beer_name", "")))
	# per-beer history for the Beer Line Up page: taproom + online (reviewer) stars, taproom sales
	var bstats = get_node_or_null("/root/BeerStats")
	if bstats:
		var bn: String = str(pint.get("beer_name", ""))
		bstats.note_serve(bn, score, customer_type in [CustomerType.ENTHUSIAST, CustomerType.COLLECTOR, CustomerType.FLIPPER, CustomerType.WHALE])
		bstats.note_sale(bn, "Taproom", _borough_name().to_lower().replace(" ", "_"), delivered_oz / 3968.0)

	# Live floating feedback: objective beer quality + the customer's 1–5★ verdict.
	_show_serve_feedback(served_style, beer_quality, score)
	_log_serve_comment(served_style, beer_quality, score)

	_consider_togo_purchase()

	# Drink timer, then leave — unless they want a case to-go, in which case they
	# wait at their seat for the player to bring one (patience still ticks).
	var drink_time := randf_range(15.0, 25.0) + (satisfaction / 100.0) * 20.0
	# Don't like it? Most unhappy drinkers give up part-way and leave the rest.
	var end_frac := 0.0
	var gave_up := false
	var early: bool = CustomerBase.playthrough_day() <= EARLY_DAYS
	var quit_chance: float = DISLIKE_QUIT_CHANCE * (EARLY_QUIT_MULT if early else 1.0)
	if satisfaction < (EARLY_DISLIKE_SAT if early else DISLIKE_SAT) and randf() < quit_chance:
		gave_up = true
		_drink_gave_up = true
		end_frac = randf_range(0.15, 0.5)
		drink_time *= 0.4 + 0.6 * (1.0 - end_frac)
	# The pint stands in front of them (bar top / their table) and drains as they drink.
	_show_drinking_glass(pint, drink_time, end_frac)
	var timer := get_tree().create_timer(drink_time)
	await timer.timeout
	if not is_instance_valid(self):
		return
	# Done (or done with it): the glass stays where they drank — the player busses it
	# to the glass sink (LooseGlassesView → dishwasher). Nothing is washed by magic.
	_put_glass_down()
	if gave_up:
		_float_text(CustLines.pick("gave_up"), Color(1.0, 0.6, 0.45))
		_wants_togo = false
		_leave("satisfied")   # served + done — just didn't finish it
		return
	if _wants_togo:
		_state = CustomerState.WAITING   # wait for the player to bring their case
		patience_timer = 0.0
	elif _maybe_order_another():
		pass   # TaproomEvents bonus round — stays seated, orders again
	else:
		_leave("satisfied")

# ── The glass they're drinking ────────────────────────────────────────────────
const DISLIKE_SAT: float = 35.0          # below this the beer isn't for them (12-11: was 45 — too many full glasses left)
const DISLIKE_QUIT_CHANCE: float = 0.3   # …and SOME of those leave beer in the glass (12-11 user: most finish; was 0.65)
## EARLY GAME (user 11-16): the first weeks you only have a couple of brands on tap —
## give the player a winning feeling: guests mostly ask for what's ON TAP, and the
## few who get something else are much less likely to abandon it.
const EARLY_DAYS: int = 21
const EARLY_DISLIKE_SAT: float = 25.0
const EARLY_QUIT_MULT: float = 0.4

## Day of this playthrough (1 = the new game's first day).
static func playthrough_day() -> int:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return 1
	var tm = (ml as SceneTree).root.get_node_or_null("TimeManager")
	if tm == null or not tm.has_method("total_day_count"):
		return 1
	var start: int = (int(tm.start_year) - 1) * int(tm.TOTAL_DAYS_YEAR) \
		+ (int(tm.start_month) - 1) * int(tm.DAYS_PER_MONTH) + int(tm.start_day)
	return maxi(1, int(tm.total_day_count()) - start + 1)

## How likely a guest is to order something that's ON TAP right now: 85% the first
## two weeks, easing to 40% by week six (a real crowd reads the tap list).
static func on_tap_order_chance() -> float:
	var d := playthrough_day()
	if d <= 14:
		return 0.85
	return lerpf(0.85, 0.40, clampf(float(d - 14) / 28.0, 0.0, 1.0))

## First two weeks: guests say what they REALLY want before settling for a tap beer.
const SETTLE_DAYS: int = 14
var _wish_style: String = ""      # the style this guest actually wanted (logged)
var _settled_for: String = ""     # the on-tap beer they settled for ("" = got their wish)

## Every style pouring right now (one entry per tap — a beer on two taps counts twice).
static func on_tap_styles(tree: SceneTree) -> Array:
	var out: Array = []
	if tree == null:
		return out
	for slot in tree.get_nodes_in_group("tap_slot"):
		if slot.get("connected_keg") == null:
			continue
		var tap = slot.get_parent()
		if tap and tap.has_method("_current_beer_style"):
			var s: String = str(tap._current_beer_style())
			if s != "":
				out.append(s)
	return out

## Customer wish ids ("hazy_ipa") vs keg style names ("New England IPA"): the same
## beer under different names. Family alone is too loose (a pilsner fan settling for a
## hefeweizen should still say so).
const WISH_SYNONYMS := {
	"hazy_ipa": ["new england ipa", "neipa", "hazy"],
	"dipa": ["double ipa", "imperial ipa", "dipa"],
	"session_ipa": ["session ipa"],
	"ipa": ["american ipa", "west coast ipa", "english ipa", "ipa"],
	"pilsner": ["pilsner", "pils"],
	"lager": ["lager", "helles", "märzen", "marzen", "vienna"],
	"kolsch": ["kolsch", "kölsch"],
	"wheat": ["wheat", "hefeweizen", "witbier", "weiss", "weizen"],
	"imperial_stout": ["imperial stout", "russian imperial"],
	"saison": ["saison"], "farmhouse": ["saison", "farmhouse", "grisette"],
	"gose": ["gose"], "kettle_sour": ["kettle sour", "berliner"], "sour": ["sour", "gose", "berliner", "lambic"],
	"wild_ale": ["wild", "brett", "lambic"], "barleywine": ["barleywine", "barley wine"],
	"belgian_quad": ["quad", "quadrupel"],
}

static func style_matches(wish: String, tap_style: String) -> bool:
	if wish == tap_style:
		return true
	var t: String = tap_style.to_lower().replace("_", " ")
	var w: String = wish.to_lower().replace("_", " ")
	if t == w:
		return true
	for key in WISH_SYNONYMS.get(wish, [w]):
		if t.contains(str(key)):
			return true
	return false

## The tap style that matches this wish, or "".
static func tap_match(wish: String, on_tap: Array) -> String:
	for s in on_tap:
		if style_matches(wish, str(s)):
			return str(s)
	return ""

## "Oatmeal Stout" → "an Oatmeal Stout".
static func with_article(label: String) -> String:
	return ("an " if label.length() > 0 and "AEIOUaeiou".contains(label[0]) else "a ") + label

## "new_england_ipa" → "New England IPA" readable name (no article).
static func style_label(style: String) -> String:
	if style.contains(" ") or style != style.to_lower():
		return style        # already a proper keg style name ("Pilsner (German)")
	return style.replace("_", " ").capitalize().replace("Dipa", "Double IPA").replace("Ipa", "IPA").replace("Esb", "ESB")

## A random style currently pouring (taps with a keg on), or "" if none.
static func pick_on_tap_style(tree: SceneTree) -> String:
	if tree == null:
		return ""
	var styles: Array = []
	for slot in tree.get_nodes_in_group("tap_slot"):
		if slot.get("connected_keg") == null:
			continue
		var tap = slot.get_parent()
		if tap and tap.has_method("_current_beer_style"):
			var s: String = str(tap._current_beer_style())
			if s != "":
				styles.append(s)
	if styles.is_empty():
		return ""
	return str(styles[randi() % styles.size()])
const BAR_TOP_Y: float = 207.0           # front edge of the 3D bar counter top (world y)
const TABLE_TOP_DY: float = -24.0        # table top front edge above the table's floor centre
var _pint_view: PintGlassView = null
var _drink_pint: Dictionary = {}
var _drink_gave_up: bool = false

## Where this customer's glass stands: on the bar in front of their stool, on their
## side of the table, or (anywhere else) just beside them.
func _glass_spot() -> Vector2:
	var seat_l := _to_room(_seat_pos)   # room-local: the old world frame these numbers were tuned in
	var ps = get_node_or_null("/root/PatioState")
	if ps and absf(seat_l.y - float(ps.BAR_SEAT_Y)) < 6.0 and ps.is_patio_point(seat_l):
		return _from_room(Vector2(seat_l.x + 7.0, float(ps.BAR_TOP_Y)))   # the patio container bar
	if seat_l.y < 295.0 and seat_l.y > 150.0:   # the bar-stool row (patio seats are y < 0) (main_scene.BAR_SEAT_Y 258; tables start at y ≥ 306)
		return _from_room(Vector2(seat_l.x + 7.0, BAR_TOP_Y))
	var best: Node2D = null
	var bd := 70.0
	for t in get_tree().get_nodes_in_group("taproom_tables"):
		var d := (t as Node2D).global_position.distance_to(_seat_pos)
		if d < bd:
			bd = d
			best = t
	if best == null:
		var scene := get_tree().current_scene
		var taproom := scene.get_node_or_null("World/Taproom") if scene else null
		if taproom:
			for n in taproom.get_children():
				if n is StaticBody2D and String(n.name).begins_with("Table"):
					var d2 := (n as Node2D).global_position.distance_to(_seat_pos)
					if d2 < bd:
						bd = d2
						best = n
	if best != null and best.has_method("glass_spot"):   # patio picnic table
		return best.glass_spot(_seat_pos)
	if best != null:
		var c := _to_room(best.global_position)
		var off := seat_l - c
		return _from_room(Vector2(c.x + off.x * 0.42, c.y + TABLE_TOP_DY + off.y * 0.18))
	return _from_room(seat_l + Vector2(14.0, -6.0))

## Room frame helpers (TaproomView turns World/Taproom; no autoload = identity).
func _to_room(p: Vector2) -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	return tv.world_to_room(p) if tv else p

func _from_room(p: Vector2) -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	return tv.room_to_world(p) if tv else p

func _to_room_dir(v: Vector2) -> Vector2:
	var tv := get_node_or_null("/root/TaproomView")
	return tv.world_dir_to_room(v) if tv else v

func _show_drinking_glass(pint: Dictionary, drink_time: float, end_frac: float) -> void:
	_drink_pint = pint
	if _pint_view == null:
		_pint_view = PintGlassView.new()
		_pint_view.z_as_relative = false
		_pint_view.z_index = 3            # over the bar sprite (z 1)
		add_child(_pint_view)
	_pint_view.setup(pint, 1.0)
	_pint_view.global_position = _glass_spot()
	_pint_view.visible = true
	var tw := create_tween()
	tw.tween_method(_pint_view.set_fill, 1.0, end_frac, maxf(drink_time, 0.1))

## Leave the glass on the bar/table for the player to collect (with what's left in it).
func _put_glass_down() -> void:
	if _drink_pint.is_empty():
		return
	var frac: float = _pint_view.fill if _pint_view != null else 0.0
	var pos: Vector2 = _pint_view.global_position if _pint_view != null else _glass_spot()
	var fi = get_node_or_null("/root/FloorInventory")
	if fi and fi.has_method("leave_glass"):
		var left := _drink_pint.duplicate()
		if _pint_view != null:
			left["lace"] = _pint_view.lace.duplicate(true)   # the rings stay on the glass
		fi.leave_glass(left, _to_room(pos), frac)   # loose glasses live in room coords
	_drink_pint = {}
	if _pint_view != null:
		_pint_view.visible = false

## Taproom closing / customer freed mid-pint: the glass stays behind, never lost.
func _exit_tree() -> void:
	if not _drink_pint.is_empty():
		# (12-11 user: "most people should finish") — a guest who still likes it
		# drinks up on the way out, so the glass shows its lacing, not a full pint.
		if is_instance_valid(_pint_view) and not _drink_gave_up:
			_pint_view.fill = 0.0
			_pint_view._refresh()
		_put_glass_down()

func _log_serve_comment(served_style: String, beer_quality: float, sat: float) -> void:
	var stars := clampf(round(sat / 10.0) / 2.0, 0.5, 5.0)
	var reaction := "Loved it."
	if sat < 45.0:
		reaction = "Not happy with that pour."
	elif sat < 70.0:
		reaction = "It's fine, I guess."
	var who := str(TYPE_NAMES.get(customer_type, "Guest"))
	if seat_badge != "":
		who = "%s %s" % [seat_badge, who]
	var text := "%s · Q%d · %s — %s" % [
		served_style.replace("_", " ").capitalize(), int(round(beer_quality)),
		_stars_string(stars), reaction]
	var log := get_tree().get_first_node_in_group("taproom_comment_log")
	if log and log.has_method("append_comment"):
		log.append_comment(who, text)

func _ensure_badge_label() -> void:
	if _badge_label != null and is_instance_valid(_badge_label):
		return
	_badge_label = Label.new()
	_badge_label.name = "SeatBadge"
	_badge_label.add_theme_font_size_override("font_size", 9)
	_badge_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_badge_label.add_theme_constant_override("outline_size", 3)
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.position = Vector2(-12, -78)
	_badge_label.z_index = 20
	add_child(_badge_label)

func _float_text(msg: String, col: Color) -> void:
	var log := get_tree().get_first_node_in_group("taproom_comment_log")
	if log and log.has_method("append_comment"):
		var who := str(TYPE_NAMES.get(customer_type, "Guest"))
		if seat_badge != "":
			who = "%s %s" % [seat_badge, who]
		log.append_comment(who, msg)
	var fb := Label.new()
	fb.text = msg
	fb.add_theme_font_size_override("font_size", 11)
	fb.add_theme_color_override("font_color", col)
	fb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	fb.add_theme_constant_override("outline_size", 4)
	fb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fb.custom_minimum_size = Vector2(90, 0)
	fb.top_level = true
	fb.z_index = 100
	fb.global_position = global_position + Vector2(-45, -70)
	get_tree().current_scene.add_child(fb)
	var tw := fb.create_tween()
	tw.set_parallel(true)
	tw.tween_property(fb, "position:y", fb.position.y - 24.0, 2.0)
	tw.tween_property(fb, "modulate:a", 0.0, 2.0).set_delay(0.8)
	tw.chain().tween_callback(fb.queue_free)

## Returns tip amount in dollars based on satisfaction (called by OrderManager).
func calculate_tip(base_pint_price: float) -> float:
	if satisfaction >= 90.0:
		return base_pint_price * 0.30
	elif satisfaction >= 75.0:
		return base_pint_price * 0.20
	elif satisfaction >= 50.0:
		return base_pint_price * 0.10
	return 0.0

# ── To-go sales ───────────────────────────────────────────────────────────────

func _consider_togo_purchase() -> void:
	if satisfaction < 80.0:
		return
	# Per-type chance, boosted when they REALLY loved it. The player now brings a
	# physical case, so we don't pre-check stock here.
	var check_chance: float = TOGO_CHECK_CHANCE.get(customer_type, 0.3)
	if satisfaction >= 95.0:
		check_chance += 0.25
	if randf() > check_chance:
		return

	# Mark a to-go request — the PLAYER brings a physical case to fulfil it.
	_wants_togo = true
	_togo_style = _order_style
	_show_speech("📦 Case to-go?")

## True if this customer is waiting to buy a case to take home.
func wants_togo_case() -> bool:
	return _wants_togo and is_instance_valid(self)

## The player hands over a carried case of `case_style`. Returns true if the
## customer buys it (style close enough — forgiving for to-go). Adds satisfaction
## and the customer leaves happy with their case. Revenue is handled by the caller.
func accept_togo_case(case_style: String) -> bool:
	if not _wants_togo:
		return false
	if StyleSimilarity.substitution_penalty(_togo_style, case_style) < -40.0:
		return false   # too far from what they wanted — they pass
	_wants_togo = false
	satisfaction = clampf(satisfaction + 5.0, 0.0, 100.0)
	_hide_speech()
	_leave("togo")
	return true

# ── Movement ──────────────────────────────────────────────────────────────────

func _walk_toward(target: Vector2, delta: float) -> void:
	if global_position.distance_to(target) < ARRIVAL_DIST:
		velocity = Vector2.ZERO
	else:
		var dir := (target - global_position).normalized()
		velocity = dir * WALK_SPEED
	move_and_slide()

## BrandMastery LOYAL CUSTOMERS: chance a Regular specifically asks for one of
## your flagship beers by name, instead of the usual style/family roll. Flagship
## HABIT adds to it — that's what a habit is: regulars ordering it by name.
func _roll_loyal_customer() -> bool:
	var chance: float = SkillTreeDatabase.max_effect(
			"BrandMastery", "LOYAL CUSTOMERS", "percent", SkillTreeProgress.unlocked) / 100.0
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("habit_loyal_ask_bonus"):
		chance += float(ft.habit_loyal_ask_bonus())
	return chance > 0.0 and randf() < chance

## One of your current flagships, picked at random ({} if you have none yet).
func _pick_flagship_ask() -> Dictionary:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft == null or ft.get("flagships") == null or ft.flagships.is_empty():
		return {}
	return ft.flagships[randi() % ft.flagships.size()]

func _arrive_at_seat() -> void:
	global_position = _seat_pos
	velocity        = Vector2.ZERO
	_state          = CustomerState.WAITING
	patience_timer  = 0.0

	# WISH vs ORDER: every guest has the style they REALLY want (their borough's taste)
	# — logged for the end-of-day "most requested" list, so the player learns what the
	# area likes. Early on, if that isn't on tap, they say so and settle for one that is.
	var preferred: Array = BOROUGH_STYLES.get(home_borough, [])
	_wish_style = str(preferred[randi() % preferred.size()]) if not preferred.is_empty() else "ipa"
	_settled_for = ""
	var on_tap: Array = CustomerBase.on_tap_styles(get_tree())
	var wish_tap: String = CustomerBase.tap_match(_wish_style, on_tap)
	var wish_on_tap: bool = wish_tap != ""
	# Style: a party shares the group's preset beer; a solo orders their own.
	if _preset_style != "":
		_order_style = _preset_style
	elif wish_on_tap:
		_order_style = wish_tap            # their beer IS pouring — order it by its tap name
	elif CustomerBase.playthrough_day() <= SETTLE_DAYS and not on_tap.is_empty():
		if randf() >= CustomerBase.on_tap_order_chance():
			_order_style = _wish_style
		else:
			_order_style = str(on_tap[randi() % on_tap.size()])
			_settled_for = _order_style
	else:
		_order_style = CustomerBase.pick_on_tap_style(get_tree()) if randf() < CustomerBase.on_tap_order_chance() else ""
		if _order_style == "":
			_order_style = _wish_style
	_order_family = StyleSimilarity.family_of(_order_style)
	var rep_log = get_node_or_null("/root/TaproomReputation")
	if rep_log and rep_log.has_method("record_request"):
		rep_log.record_request(_wish_style)

	# Demand: new breweries get forgiving guests who only ask for a FAMILY;
	# established breweries get picky guests who want the exact STYLE.
	var demand := _current_demand()
	_want_exact_style = StyleSimilarity.asks_for_exact_style(demand)
	# Groups are less judgy — they ask for a FAMILY and are happy with anything close.
	if party_role != PartyRole.SOLO:
		_want_exact_style = false
	# A style the family table doesn't know (a keg's full style name) → ask for it by name.
	if _order_family == "other":
		_want_exact_style = true

	# BrandMastery LOYAL CUSTOMERS: sometimes a Regular skips the usual roll
	# and asks for one of your flagship beers by name instead.
	var flagship_ask: String = ""
	if _preset_style == "" and party_role == PartyRole.SOLO \
			and customer_type == CustomerType.REGULAR and _roll_loyal_customer():
		var f := _pick_flagship_ask()
		if not f.is_empty():
			_order_style = str(f["style"])
			_order_family = StyleSimilarity.family_of(_order_style)
			_want_exact_style = true
			flagship_ask = str(f["name"])

	var om := get_node_or_null("/root/OrderManager")

	# MEMBERs stay quiet — the orderer speaks for the whole table and holds the order.
	if party_role == PartyRole.MEMBER:
		_hide_speech()
		return

	var label: String = _order_style.replace("_", " ").capitalize() if _want_exact_style \
			else StyleSimilarity.family_display(_order_family).capitalize()

	var wish_label: String = CustomerBase.style_label(_wish_style)
	var settling: bool = _settled_for != "" and flagship_ask == ""
	if party_role == PartyRole.ORDERER:
		var on_tap_party: bool = on_tap.has(_order_style)
		if CustomerBase.playthrough_day() <= SETTLE_DAYS and on_tap_party and not wish_on_tap:
			_show_speech("🍺 We really want %s… but %d × %s will do." % [CustomerBase.with_article(wish_label), _party_size, CustomerBase.style_label(_order_style)])
		else:
			_show_speech("🍺 %d × %s?" % [_party_size, label])
		if om and om.has_method("add_party_order"):
			om.add_party_order(self, party_members, _order_style)
	else:
		if flagship_ask != "":
			_show_speech("🍺 Any %s left? I love that stuff." % label)
		elif settling:
			_show_speech("🍺 I really want %s… but I'll take %s." % [CustomerBase.with_article(wish_label), CustomerBase.with_article(CustomerBase.style_label(_order_style))])
		else:
			_show_speech("🍺 %s?" % label)
		if om and om.has_method("add_order"):
			om.add_order(self, _order_style)

## Brewery demand level 0..1 (from Brewery Reputation). Drives pickiness —
## how established/well-known your brewery is drives whether customers order
## an exact style by name vs. just "something hoppy". Replaces the old,
## permanently-stuck-at-1 XPSystem.level (retired; see StyleSimilarity).
func _current_demand() -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	var rep: float = float(brep.overall) if brep and brep.get("overall") != null else 30.0
	return StyleSimilarity.demand_from_reputation(rep)

## Called by the serve flow when a pint of `served_style` is delivered.
## Returns the satisfaction penalty (<= 0) for how well it matched the order.
func style_order_penalty(served_style: String) -> float:
	var pen := StyleSimilarity.order_penalty(_order_style, served_style, _current_demand(), _want_exact_style)
	if party_role != PartyRole.SOLO:
		pen *= PARTY_LENIENCY   # the table's here to have fun, not to nitpick
	return pen

func _leave(reason: String) -> void:
	_set_chat_hint(false)
	# A guest who waited too long and never got served — logs a walkout for the
	# end-of-day reviews ("waited forever, walked out"). Only the orderer/solo logs
	# it (once per table); cascaded members skip the log.
	if reason == "impatient" and party_role != PartyRole.MEMBER:
		var rep = get_node_or_null("/root/TaproomReputation")
		if rep and rep.has_method("record_walkout"):
			rep.record_walkout(_order_style)
	# TaproomHospitality WORD OF MOUTH: a genuinely happy departure has a chance
	# to bring a friend along right now. Only real "served happy" exits count —
	# not a to-go pickup that's really an add-on to an existing visit.
	if reason == "satisfied" and satisfaction >= 70.0:
		_roll_word_of_mouth()
	_state = CustomerState.LEAVING
	_hide_speech()
	customer_left.emit(self, reason)
	# An impatient orderer takes any still-waiting tablemates out with them.
	if party_role == PartyRole.ORDERER and reason == "impatient":
		for m in party_members:
			if m != self and is_instance_valid(m) and m.has_method("is_waiting") and m.is_waiting():
				m._leave("impatient")
	# _process will walk them to exit then queue_free

# ── Speech bubble ─────────────────────────────────────────────────────────────

func _show_speech(text: String) -> void:
	if speech_bubble == null:
		return
	speech_bubble.text    = text   # caller passes the full formatted line
	speech_bubble.visible = true
	_chat_hint_on = false          # any other line replaces the "Ask?" hint

func _hide_speech() -> void:
	if speech_bubble:
		speech_bubble.visible = false

## Floating "Style · Quality · ★rating" label that rises and fades above the
## customer the moment they're served. Quality = objective beer score (0–100);
## stars = the customer's satisfaction mapped to 1–5★.
func _show_serve_feedback(served_style: String, beer_quality: float, sat: float) -> void:
	var stars := clampf(round(sat / 10.0) / 2.0, 0.5, 5.0)
	var col := Color(0.55, 0.9, 0.55) if sat >= 70.0 else (Color(1.0, 0.6, 0.45) if sat < 45.0 else Color(0.95, 0.9, 0.6))

	var fb := Label.new()
	fb.text = "%s\nQ%d  ·  %s" % [
		served_style.replace("_", " ").capitalize(), int(round(beer_quality)), _stars_string(stars)]
	fb.add_theme_font_size_override("font_size", 11)
	fb.add_theme_color_override("font_color", col)
	fb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	fb.add_theme_constant_override("outline_size", 4)
	fb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fb.z_index = 100
	fb.position = Vector2(-40, -64)
	fb.custom_minimum_size = Vector2(80, 0)
	add_child(fb)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(fb, "position:y", fb.position.y - 26.0, 1.8)
	tw.tween_property(fb, "modulate:a", 0.0, 1.8).set_delay(0.6)
	tw.chain().tween_callback(fb.queue_free)

## Renders a 0.5–5.0 star value as five glyphs (★ full, ⯪ half, ☆ empty).
func _stars_string(stars: float) -> String:
	var out := ""
	for i in range(1, 6):
		if stars >= float(i):
			out += "★"
		elif stars >= float(i) - 0.5:
			out += "⯪"
		else:
			out += "☆"
	return out

func _flash_speech(msg: String) -> void:
	if speech_bubble == null:
		return
	var prev := speech_bubble.text
	speech_bubble.text    = msg
	speech_bubble.visible = true
	await get_tree().create_timer(1.5).timeout
	if is_instance_valid(self) and speech_bubble:
		speech_bubble.text    = prev
		speech_bubble.visible = (_state == CustomerState.WAITING)

# ── Visuals ───────────────────────────────────────────────────────────────────

func _apply_visuals() -> void:
	if body_rect:
		body_rect.color = TYPE_COLORS.get(customer_type, Color.WHITE)
	if name_label:
		name_label.text = TYPE_NAMES.get(customer_type, "?")
	_update_patience_bar()

func _update_patience_bar() -> void:
	if patience_bar == null:
		return
	patience_bar.visible = _bonus_round_used and _state == CustomerState.WAITING
	var pct: float = 1.0 - clamp(patience_timer / max_patience, 0.0, 1.0)
	patience_bar.value = pct * 100.0
	if pct > 0.6:
		patience_bar.modulate = Color(0.3, 0.85, 0.3)    # green
	elif pct > 0.3:
		patience_bar.modulate = Color(0.95, 0.80, 0.1)   # yellow
	else:
		patience_bar.modulate = Color(0.9, 0.2, 0.2)     # red

# ── Helpers ───────────────────────────────────────────────────────────────────

func _is_neutral_style(style: String) -> bool:
	return style in ["amber", "red_ale", "cream_ale", "brown_ale"]

func _borough_name() -> String:
	match home_borough:
		Borough.MAPLE_MEADOWS: return "Maple Meadows"
		Borough.THE_HEIGHTS:   return "The Heights"
		Borough.CLONEWOOD:     return "Clonewood"
		Borough.VISTA_POINT:   return "Vista Point"
		Borough.CRYSTAL_OASIS: return "Crystal Oasis"
	return "Unknown"

## Pad Y (PadUI._use_y_target): serve this table when waiting and in reach —
## or, once they're drinking, ask them how it is.
func pad_y_range() -> float:
	if _state == CustomerState.DRINKING:
		var pl := get_tree().get_first_node_in_group("player") as Node2D
		if can_chat_now(pl):
			return maxf(serve_radius, global_position.distance_to(pl.global_position) + 1.0)
		return 0.0
	if _state != CustomerState.WAITING:
		return 0.0
	# Bar stools use the box reach: if the player is inside it, report a range
	# that covers their distance so PadUI's nearest-in-range pick accepts it.
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if is_bar_seat and player != null and player_in_serve_reach(player):
		return maxf(serve_radius, global_position.distance_to(player.global_position) + 1.0)
	return serve_radius

func pad_y_use() -> void:
	if _state == CustomerState.DRINKING:
		ask_experience()
		return
	_try_open_serve_picker()

# ── Ask how it is ─────────────────────────────────────────────────────────────
# While a guest drinks, the player can stop and chat: a detailed card of what
# they thought of the beer, style, pour, glass, freshness, tap line, wait and the
# walk in — with the points each cost or earned. It TAKES TIME: the clock moves
# on and every guest still waiting for a beer loses some patience. One chat per guest.
const CHAT_MINUTES: float = 10.0          # game-clock minutes a chat takes
const CHAT_PATIENCE_COST: float = 20.0    # seconds of patience every OTHER waiting guest loses
const CustomerChatScript := preload("res://scripts/taproom/customer_chat.gd")
var _experience: Dictionary = {}          # filled by receive_pint (see there)
var _asked: bool = false
var _chat_hint_on: bool = false

func can_chat_now(player: Node2D) -> bool:
	return _state == CustomerState.DRINKING and not _asked and not _experience.is_empty() \
			and player != null and player_in_serve_reach(player)

func ask_experience() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if not can_chat_now(player):
		return
	_asked = true
	_set_chat_hint(false)
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(CHAT_MINUTES)
	var others := 0
	for c in get_tree().get_nodes_in_group("customers"):
		if c != self and is_instance_valid(c) and c.has_method("is_waiting") and c.is_waiting():
			c.advance_wait(CHAT_PATIENCE_COST)
			others += 1
	var chat = CustomerChatScript.new()
	chat.setup(self, _experience, str(TYPE_NAMES.get(customer_type, "Guest")), _borough_name(),
			BOROUGH_STYLES.get(home_borough, []), CHAT_MINUTES, others)
	get_tree().current_scene.add_child(chat)

## "💬 Ask?" over a drinking guest while the player is close enough to chat.
func _set_chat_hint(on: bool) -> void:
	if on == _chat_hint_on or speech_bubble == null:
		return
	if on:
		_show_speech("💬 Ask how it is?")
	else:
		_hide_speech()
	_chat_hint_on = on   # after _show_speech (which clears it for any other line)

## Stand upright on screen in the turned taproom view (minus any parent turn).
func _face_view() -> void:
	if not is_inside_tree():
		return
	var tv := get_node_or_null("/root/TaproomView")
	if tv == null:
		return
	var pr: float = (get_parent() as Node2D).global_rotation if get_parent() is Node2D else 0.0
	rotation = float(tv.get("angle")) - pr

func _on_view_angle(_a: float) -> void:
	_face_view()
