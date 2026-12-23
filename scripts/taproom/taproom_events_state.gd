# taproom_events_state.gd — Autoload "TaproomEventsState".
#
# Wires the TaproomEvents skill tree to real gameplay. Three separate things,
# because that's what the six nodes actually are:
#
#   PRIVATE BOOKINGS — weddings, wedding receptions, company holiday parties,
#   fundraisers. Someone asks to rent the taproom for their own event; an
#   offer shows up on its own and it's up to the player to accept (some ask
#   for a specific style on tap) or decline. Gated by having unlocked AT LEAST
#   ONE TaproomEvents node — that's what makes the brewery "known for
#   hosting." Accepting means picking how you get paid — an upfront fee, or
#   pre-selling a minimum amount of beer — and a weekday booking means no
#   brewing that day (see brewhouse_manager.gd::start_brew).
#
#   SELF-HOSTED NIGHTS — Trivia Night / Karaoke Night / Live Music / Seasonal
#   Festival. The PLAYER pays to hire the trivia host / karaoke DJ / band and
#   hopes it brings in a bigger crowd that night — a real gamble, not a sure
#   thing (see host_entertainment_night()).
#
#   TAP TAKEOVER — pours a friend brewery's beer on your tap for a night.
#   Real breweries don't usually feature a rival's beer on their own bar, so
#   this only works with a brewer you're already close with (BrewerRelations),
#   and hosting one deepens that friendship further.
#
# BOTTLE RELEASE (the separate "Beer Release Party" node) stays its own
# thing: plan a style and a release day well in advance, and the
# picky/collector crowd (Flipper/Collector/Whale) shows up heavier that day.
extends Node

signal offer_received
signal events_changed

# ── Skill tree node ids ──────────────────────────────────────────────────────

const TRIVIA_NODE: String    = "TaproomEvents_general_trivia_night"
const KARAOKE_NODE: String   = "TaproomEvents_general_karaoke_night"
const LIVE_MUSIC_NODE: String = "TaproomEvents_general_live_music"
const TAP_TAKEOVER_NODE: String = "TaproomEvents_general_tap_takeover"
const BOTTLE_RELEASE_NODE: String = "TaproomEvents_general_beer_release_party"
const SEASONAL_FESTIVAL_NODE: String = "TaproomEvents_general_seasonal_festival"

const ALL_NODE_IDS: Array = [
	TRIVIA_NODE, KARAOKE_NODE, LIVE_MUSIC_NODE,
	TAP_TAKEOVER_NODE, BOTTLE_RELEASE_NODE, SEASONAL_FESTIVAL_NODE,
]

# ── Private bookings — weddings, receptions, holiday parties, fundraisers ──

const BOOKING_TYPES: Array = ["Wedding", "Wedding Reception", "Company Holiday Party", "Fundraiser"]
const BOOKING_CROWD_MULT: Dictionary = {
	"Wedding":                1.6,
	"Wedding Reception":      1.5,
	"Company Holiday Party":  1.4,
	"Fundraiser":             1.3,
}
## Base upfront fee ($), before skill bonuses.
const BOOKING_BASE_FEE: Dictionary = {
	"Wedding":               500.0,
	"Wedding Reception":     400.0,
	"Company Holiday Party": 300.0,
	"Fundraiser":            220.0,
}
## Minimum pints to pre-sell instead of taking a flat fee.
const BOOKING_PRESELL_MIN_PINTS: Dictionary = {
	"Wedding":               80,
	"Wedding Reception":     65,
	"Company Holiday Party": 50,
	"Fundraiser":            40,
}

## How many of the 6 TaproomEvents nodes are unlocked (0-6) → a table lookup,
## same pattern as CellarCIP Messes / TaproomHospitality PATIENT CROWD
## elsewhere. Drives booking offers: more of the tree unlocked = the brewery
## is better known for hosting, so offers come more often, pay more, can be
## rescheduled further, and guests are more likely to stay for another round.
const OFFER_COOLDOWN_DAYS: Dictionary = {0: 999, 1: 9, 2: 8, 3: 7, 4: 6, 5: 5, 6: 4}
const FEE_BONUS_PCT: Dictionary = {
	0: 0.0, 1: 0.0, 2: 10.0, 3: 20.0, 4: 30.0, 5: 45.0, 6: 60.0,
}
const RESCHEDULE_DAYS:     Dictionary = {0: 0, 1: 0, 2: 2, 3: 3, 4: 4, 5: 5, 6: 7}
const BONUS_ROUND_CHANCE: Dictionary = {
	0: 0.0, 1: 0.05, 2: 0.10, 3: 0.20, 4: 0.30, 5: 0.40, 6: 0.50,
}

const OFFER_LEAD_MIN_DAYS: int = 3      ## an offer's proposed day is at least this far out
const OFFER_LEAD_MAX_DAYS: int = 10
const OFFER_EXPIRES_DAYS: int = 4       ## an unanswered offer is withdrawn after this many days
const OFFER_STYLE_REQ_CHANCE: float = 0.4
const BOTTLE_RELEASE_LEAD_DAYS: int = 7 ## a bottle release must be booked at least this far out
## A pre-sell is priced off the normal pint price — a bulk discount for the
## client, locked in the moment the player accepts (see accept_offer()).
const PRESELL_PRICE_MULT: float = 0.85

# ── Self-hosted entertainment nights (the player's own gamble) ─────────────

const ENTERTAINMENT_NODE_FOR: Dictionary = {
	"Trivia Night":      TRIVIA_NODE,
	"Karaoke Night":     KARAOKE_NODE,
	"Live Music":        LIVE_MUSIC_NODE,
	"Seasonal Festival": SEASONAL_FESTIVAL_NODE,
}
## What it costs to hire the trivia host / karaoke DJ / band / festival crew.
const ENTERTAINMENT_COST: Dictionary = {
	"Trivia Night":      50.0,
	"Karaoke Night":     90.0,
	"Live Music":        180.0,
	"Seasonal Festival": 400.0,
}
## Chance the night actually pulls a bigger crowd — this is the gamble.
const ENTERTAINMENT_SUCCESS_CHANCE: Dictionary = {
	"Trivia Night":      0.75,
	"Karaoke Night":     0.70,
	"Live Music":        0.65,
	"Seasonal Festival": 0.85,   # by the capstone you know what you're doing
}
const ENTERTAINMENT_SUCCESS_MULT: Dictionary = {
	"Trivia Night":      1.30,
	"Karaoke Night":     1.45,
	"Live Music":        1.65,
	"Seasonal Festival": 2.20,
}
## A flop still isn't a total loss — a few curious regulars still show up.
const ENTERTAINMENT_FLOP_MULT: Dictionary = {
	"Trivia Night":      1.05,
	"Karaoke Night":     1.05,
	"Live Music":        1.10,
	"Seasonal Festival": 1.30,
}

# ── Tap takeover — a friend brewery's beer on your tap for a night ─────────

const TAP_TAKEOVER_COST: float = 150.0   ## buying in their keg
const TAP_TAKEOVER_MULT: float = 1.20    ## modest — this isn't the big draw a real event is
const TAP_TAKEOVER_RAPPORT_GAIN_NOTE: String = "uses BrewerRelations.note_collab()"

# ── State records ────────────────────────────────────────────────────────────

class EventOffer:
	var id: String = ""
	var event_type: String = ""
	var proposed_day: int = 0
	var required_style: String = ""   # "" = no requirement
	var fee_amount: float = 0.0
	var presell_min_pints: int = 0
	var made_day: int = 0
	var expires_day: int = 0

class AcceptedEvent:
	var event_type: String = ""
	var day: int = 0
	var original_day: int = 0           # day first booked (reschedule window is from here)
	var payment_model: String = "fee"   # "fee" or "presell"
	var fee_amount: float = 0.0
	var presell_min_pints: int = 0
	var presell_price_per_pint: float = 0.0
	var required_style: String = ""
	var pints_sold: int = 0             # tallied toward presell_min_pints, on the day

var pending_offer: EventOffer = null
var accepted_events: Array = []         # Array[AcceptedEvent], sorted by day
var bottle_release: Dictionary = {}     # {} or {"style":.., "day":..}
var release_hype: float = ReleaseHype.START   # how keen people are for the next one (0-100)
var last_release: Dictionary = {}      # the finished release's record, for the recap / Planner
var release_layout: Array = []         # last line: belt corners from the table, facing south
## Tonight's self-hosted entertainment or tap takeover, if any:
## {"kind":"entertainment", "type":.., "day":.., "success":bool} or
## {"kind":"tap_takeover", "npc_name":.., "day":..}
var hosted_tonight: Dictionary = {}
var _last_offer_day: int = 0


func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_signal("day_changed"):
		tm.day_changed.connect(func(_d, _m, _y): _on_day_changed())


func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 1


## Monday..Sunday = 0..6, matching TimeManager.day_of_week() — Sat/Sun = 5/6.
func _is_weekday(total_day: int) -> bool:
	return (total_day - 1) % 7 < 5


func _on_day_changed() -> void:
	_settle_yesterdays_presell()
	_drop_past_events()
	_expire_stale_offer()
	_maybe_make_offer()


# ── Unlock count (0-6, across ALL SIX nodes) ────────────────────────────────

func _total_unlock_count() -> int:
	var n := 0
	for id in ALL_NODE_IDS:
		if SkillTreeProgress.is_unlocked(id):
			n += 1
	return n


## Every style key the taproom actually uses (customer orders, tap kegs),
## flattened from CustomerBase's borough list — NOT BeerStyleDatabase, whose
## names ("American IPA") don't match the snake_case keys kegs are tagged with.
func _all_style_keys() -> Array:
	var out := []
	for styles in CustomerBase.BOROUGH_STYLES.values():
		for s in styles:
			out.append(s)
	return out


## Public wrapper for the planner UI's bottle-release style picker.
func available_styles() -> Array:
	return _all_style_keys()


# ── Private booking offers ──────────────────────────────────────────────────

func _expire_stale_offer() -> void:
	if pending_offer != null and _today() > pending_offer.expires_day:
		pending_offer = null
		events_changed.emit()


func _maybe_make_offer() -> void:
	if pending_offer != null:
		return   # one at a time — answer it first
	if _total_unlock_count() <= 0:
		return   # nothing unlocked yet — the brewery isn't known for hosting
	var cooldown: int = OFFER_COOLDOWN_DAYS.get(_total_unlock_count(), 999)
	if _today() - _last_offer_day < cooldown:
		return
	_roll_offer()


func _roll_offer() -> void:
	var o := EventOffer.new()
	o.id = "evt_%d_%d" % [_today(), randi() % 100000]
	o.event_type = BOOKING_TYPES[randi() % BOOKING_TYPES.size()]
	var lead: int = OFFER_LEAD_MIN_DAYS + randi() % (OFFER_LEAD_MAX_DAYS - OFFER_LEAD_MIN_DAYS + 1)
	o.proposed_day = _today() + lead
	if randf() < OFFER_STYLE_REQ_CHANCE:
		var styles := _all_style_keys()
		if not styles.is_empty():
			o.required_style = str(styles[randi() % styles.size()])
	var fee_mult: float = 1.0 + FEE_BONUS_PCT.get(_total_unlock_count(), 0.0) / 100.0
	o.fee_amount = float(BOOKING_BASE_FEE.get(o.event_type, 250.0)) * fee_mult
	o.presell_min_pints = int(BOOKING_PRESELL_MIN_PINTS.get(o.event_type, 40))
	o.made_day = _today()
	o.expires_day = _today() + OFFER_EXPIRES_DAYS
	pending_offer = o
	_last_offer_day = _today()
	offer_received.emit()


## Accept the pending offer and get paid right away — "fee" pays fee_amount
## flat; "presell" pays for the minimum pints up front at a bulk discount,
## but falling short on the day docks the difference back
## (_settle_yesterdays_presell).
func accept_offer(payment_model: String) -> bool:
	if pending_offer == null or not (payment_model == "fee" or payment_model == "presell"):
		return false
	var o: EventOffer = pending_offer
	var e := AcceptedEvent.new()
	e.event_type = o.event_type
	e.day = o.proposed_day
	e.original_day = o.proposed_day
	e.payment_model = payment_model
	e.fee_amount = o.fee_amount
	e.presell_min_pints = o.presell_min_pints
	e.required_style = o.required_style
	accepted_events.append(e)
	accepted_events.sort_custom(func(a, b): return a.day < b.day)
	pending_offer = null

	var em = get_node_or_null("/root/EconomyManager")
	if em:
		if payment_model == "fee" and em.has_method("add_event_income"):
			em.add_event_income(e.fee_amount)
		elif payment_model == "presell" and em.has_method("add_event_income"):
			var pint_price: float = float(em.get("pint_price")) if em.get("pint_price") != null else 7.0
			var fee_mult: float = 1.0 + FEE_BONUS_PCT.get(_total_unlock_count(), 0.0) / 100.0
			e.presell_price_per_pint = pint_price * PRESELL_PRICE_MULT * fee_mult
			em.add_event_income(e.presell_price_per_pint * e.presell_min_pints)

	events_changed.emit()
	return true


func decline_offer() -> void:
	pending_offer = null
	events_changed.emit()


# ── Reschedule ("skill trees can move the date of the event") ──────────────

func can_reschedule() -> bool:
	return RESCHEDULE_DAYS.get(_total_unlock_count(), 0) > 0


## Moves the event by `day_delta` from its CURRENT day, as long as the result
## still falls within the skill tree's window around the ORIGINAL booked day
## (so repeated small nudges can't sneak past the real cap).
func reschedule_event(e: AcceptedEvent, day_delta: int) -> bool:
	var max_shift: int = RESCHEDULE_DAYS.get(_total_unlock_count(), 0)
	if max_shift <= 0 or day_delta == 0:
		return false
	var new_day: int = e.day + day_delta
	if new_day <= _today() or absi(new_day - e.original_day) > max_shift:
		return false
	for other in accepted_events:
		if other != e and other.day == new_day:
			return false   # that day's already booked
	e.day = new_day
	events_changed.emit()
	return true


# ── Bottle release ────────────────────────────────────────────────────────

func can_schedule_bottle_release() -> bool:
	return SkillTreeProgress.is_unlocked(BOTTLE_RELEASE_NODE) and bottle_release.is_empty()


func schedule_bottle_release(style: String, day: int) -> bool:
	if not can_schedule_bottle_release() or style == "":
		return false
	if day < _today() + BOTTLE_RELEASE_LEAD_DAYS:
		return false
	bottle_release = {"style": style, "day": day}
	events_changed.emit()
	return true


func bottle_release_today() -> String:
	if bottle_release.is_empty() or int(bottle_release.get("day", -1)) != _today():
		return ""
	return str(bottle_release.get("style", ""))


# ── Self-hosted entertainment nights ────────────────────────────────────────

func available_entertainment_types() -> Array:
	var out := []
	for event_type in ENTERTAINMENT_NODE_FOR:
		if SkillTreeProgress.is_unlocked(ENTERTAINMENT_NODE_FOR[event_type]):
			out.append(event_type)
	return out


## The taproom can only host ONE thing a night — a private booking already on
## the books, or something already hosted today, both say no.
func can_host_tonight() -> bool:
	return event_today() == null and \
		(hosted_tonight.is_empty() or int(hosted_tonight.get("day", -1)) != _today())


## Pay to hire tonight's trivia host / karaoke DJ / band / festival crew.
## Returns {"ok":bool, "reason":String (on failure), "success":bool (on ok)} —
## "success" is the gamble: it can still flop and only draw a few extras.
func host_entertainment_night(event_type: String) -> Dictionary:
	if not (event_type in available_entertainment_types()):
		return {"ok": false, "reason": "not unlocked yet"}
	if not can_host_tonight():
		return {"ok": false, "reason": "the taproom's already got something on tonight"}
	var cost: float = ENTERTAINMENT_COST.get(event_type, 50.0)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.has_method("spend_money") or not em.spend_money(cost):
		return {"ok": false, "reason": "can't afford it"}
	var success: bool = randf() < float(ENTERTAINMENT_SUCCESS_CHANCE.get(event_type, 0.7))
	hosted_tonight = {"kind": "entertainment", "type": event_type, "day": _today(), "success": success}
	events_changed.emit()
	return {"ok": true, "success": success}


# ── Tap takeover ─────────────────────────────────────────────────────────────

## Friend breweries (BrewerRelations rapport ≥ Friend) close enough to ask.
func available_tap_takeover_partners() -> Array:
	if not SkillTreeProgress.is_unlocked(TAP_TAKEOVER_NODE):
		return []
	var rel = get_node_or_null("/root/BrewerRelations")
	var out := []
	if rel:
		for npc_name in NpcSpecialty.collab_brewers():
			if rel.is_friend(npc_name):
				out.append(npc_name)
	return out


## Pour a friend brewery's beer on your tap for the night. Costs buying in
## their keg, draws a modest crowd (tap takeovers aren't usually a brewery
## thing, so this is smaller than a real hosted night), and deepens the
## friendship — a nice side effect of doing them a favor.
func host_tap_takeover(npc_name: String) -> Dictionary:
	if not (npc_name in available_tap_takeover_partners()):
		return {"ok": false, "reason": "not a close enough brewer friend yet"}
	if not can_host_tonight():
		return {"ok": false, "reason": "the taproom's already got something on tonight"}
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.has_method("spend_money") or not em.spend_money(TAP_TAKEOVER_COST):
		return {"ok": false, "reason": "can't afford it"}
	hosted_tonight = {"kind": "tap_takeover", "npc_name": npc_name, "day": _today()}
	var rel = get_node_or_null("/root/BrewerRelations")
	if rel and rel.has_method("note_collab"):
		rel.note_collab(npc_name)
	events_changed.emit()
	return {"ok": true}


## The release has the player's day right now: the taproom is open, the table's set up on
## the brewery side and there's beer for it. While it's on they stay out of the taproom
## (ReleaseRope) and the view doesn't turn. No beer to sell = an ordinary taproom day.
func release_running() -> bool:
	if bottle_release_today() == "" or bool(bottle_release.get("done", false)) or not get_node("/root/GameManager").is_taproom_mode():
		return false
	var rd = get_tree().get_first_node_in_group("release_day")
	if rd != null and rd.selling:
		return true
	var table = get_tree().get_first_node_in_group("folding_table")
	return table != null and table.on_brewery_side() \
			and get_tree().get_nodes_in_group("pallets").any(func(p): return FoldingTable.is_sellable(p) and ReleaseRope.reachable(get_tree(), p.global_position))


## Add up a finished release: what people thought, and what that does to the hype.
func finish_release() -> void:
	var st := bottle_release
	st["done"] = true
	var reasons := ReleaseHype.judge(st)
	st["reasons"] = reasons
	st["hype_before"] = release_hype
	release_hype = clampf(release_hype + ReleaseHype.total(reasons), 0.0, 100.0)
	st["hype_after"] = release_hype
	last_release = st.duplicate(true)


## People came for a release you'd announced, and the table never opened.
func _release_never_happened() -> void:
	release_hype = maxf(0.0, release_hype + ReleaseHype.NO_SHOW)
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("Your bottle release never opened yesterday. People were let down, and release hype dropped.", 6.0)


## How many times the usual crowd turns up, with social media hype on top.
func release_crowd_mult() -> float:
	var social := 0.0
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm and sm.get("hype") is Dictionary and not (sm.hype as Dictionary).is_empty():
		for b in sm.hype:
			social += float(sm.hype[b])
		social /= (sm.hype as Dictionary).size()
	return ReleaseHype.crowd_mult(release_hype, social)


func _drop_past_events() -> void:
	release_hype = ReleaseHype.drift(release_hype)
	if not bottle_release.is_empty() and int(bottle_release.get("day", -1)) < _today():
		if not bool(bottle_release.get("done", false)):
			_release_never_happened()
		bottle_release = {}
	if not hosted_tonight.is_empty() and int(hosted_tonight.get("day", -1)) < _today():
		hosted_tonight = {}
	var kept: Array = []
	for e in accepted_events:
		if e.day >= _today():
			kept.append(e)
	accepted_events = kept


## Charge back the shortfall on a presell booking that came up short
## yesterday — the client paid for a minimum and didn't get it.
func _settle_yesterdays_presell() -> void:
	var y := _today() - 1
	for e in accepted_events:
		if e.day == y and e.payment_model == "presell" and e.pints_sold < e.presell_min_pints:
			var shortfall: int = e.presell_min_pints - e.pints_sold
			var owed: float = shortfall * e.presell_price_per_pint
			var em = get_node_or_null("/root/EconomyManager")
			if em and em.has_method("spend_money") and owed > 0.0:
				em.spend_money(owed)


# ── Queries used by other systems ────────────────────────────────────────

## The accepted private booking happening today, or null.
func event_today() -> AcceptedEvent:
	var d := _today()
	for e in accepted_events:
		if e.day == d:
			return e
	return null


func _booking_mult_today(styles_on_tap: Array) -> float:
	var e := event_today()
	if e == null:
		return 1.0
	var mult: float = BOOKING_CROWD_MULT.get(e.event_type, 1.0)
	if e.required_style != "" and not (e.required_style in styles_on_tap):
		mult = 1.0 + (mult - 1.0) * 0.5   # word got out the style they wanted isn't here
	return mult


func _hosted_mult_today() -> float:
	if hosted_tonight.is_empty() or int(hosted_tonight.get("day", -1)) != _today():
		return 1.0
	var kind: String = str(hosted_tonight.get("kind", ""))
	if kind == "entertainment":
		var t: String = str(hosted_tonight.get("type", ""))
		var success: bool = bool(hosted_tonight.get("success", false))
		return ENTERTAINMENT_SUCCESS_MULT.get(t, 1.0) if success else ENTERTAINMENT_FLOP_MULT.get(t, 1.0)
	if kind == "tap_takeover":
		return TAP_TAKEOVER_MULT
	return 1.0


## Combined crowd multiplier for TODAY (1.0 = a normal night) — a private
## booking, a self-hosted night, and/or a tap takeover can all land on the
## same day and stack.
func crowd_mult_today(styles_on_tap: Array) -> float:
	return _booking_mult_today(styles_on_tap) * _hosted_mult_today()


## Chance (0-1) a happy customer orders a bonus round today — "people at
## events drink one beer more." Applies to any of the above, plus a bottle
## release day.
func bonus_round_chance_today() -> float:
	var hosted_today: bool = not hosted_tonight.is_empty() \
		and int(hosted_tonight.get("day", -1)) == _today()
	if event_today() == null and bottle_release_today() == "" and not hosted_today:
		return 0.0
	return BONUS_ROUND_CHANCE.get(_total_unlock_count(), 0.0)


## True if a private booking today (weekday only) blocks starting a new brew.
## Self-hosted nights and tap takeovers are evening add-ons in an
## already-open taproom — they don't touch the day's brewing.
func blocks_brewing_today() -> bool:
	if release_blocks_brewing():
		return true
	var e := event_today()
	return e != null and _is_weekday(e.day)


## Release day with the line running past the brewhouse: people are standing there.
func release_blocks_brewing() -> bool:
	return bottle_release_today() != "" and bool(bottle_release.get("past_brewhouse", false))


## Tally a pint sold today toward a presell booking's minimum. Called from
## order_manager.gd right after a normal taproom sale.
func record_pint_sold() -> void:
	var e := event_today()
	if e != null and e.payment_model == "presell":
		e.pints_sold += 1


# ── Save / load ───────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var offer_data := {}
	if pending_offer:
		var o: EventOffer = pending_offer
		offer_data = {
			"id": o.id, "event_type": o.event_type, "proposed_day": o.proposed_day,
			"required_style": o.required_style, "fee_amount": o.fee_amount,
			"presell_min_pints": o.presell_min_pints, "made_day": o.made_day,
			"expires_day": o.expires_day,
		}
	var events_data := []
	for ev in accepted_events:
		var e: AcceptedEvent = ev
		events_data.append({
			"event_type": e.event_type, "day": e.day, "original_day": e.original_day,
			"payment_model": e.payment_model,
			"fee_amount": e.fee_amount, "presell_min_pints": e.presell_min_pints,
			"presell_price_per_pint": e.presell_price_per_pint,
			"required_style": e.required_style, "pints_sold": e.pints_sold,
		})
	return {
		"pending_offer": offer_data,
		"accepted_events": events_data,
		"bottle_release": bottle_release.duplicate(),
		"release_hype": release_hype,
		"last_release": last_release.duplicate(true),
		"release_layout": release_layout.duplicate(true),
		"hosted_tonight": hosted_tonight.duplicate(),
		"last_offer_day": _last_offer_day,
	}


func load_save_data(data: Dictionary) -> void:
	pending_offer = null
	var od: Dictionary = data.get("pending_offer", {})
	if not od.is_empty():
		var o := EventOffer.new()
		o.id = str(od.get("id", ""))
		o.event_type = str(od.get("event_type", ""))
		o.proposed_day = int(od.get("proposed_day", 0))
		o.required_style = str(od.get("required_style", ""))
		o.fee_amount = float(od.get("fee_amount", 0.0))
		o.presell_min_pints = int(od.get("presell_min_pints", 0))
		o.made_day = int(od.get("made_day", 0))
		o.expires_day = int(od.get("expires_day", 0))
		pending_offer = o

	accepted_events.clear()
	for ed in (data.get("accepted_events", []) as Array):
		var d: Dictionary = ed
		var e := AcceptedEvent.new()
		e.event_type = str(d.get("event_type", ""))
		e.day = int(d.get("day", 0))
		e.original_day = int(d.get("original_day", e.day))
		e.payment_model = str(d.get("payment_model", "fee"))
		e.fee_amount = float(d.get("fee_amount", 0.0))
		e.presell_min_pints = int(d.get("presell_min_pints", 0))
		e.presell_price_per_pint = float(d.get("presell_price_per_pint", 0.0))
		e.required_style = str(d.get("required_style", ""))
		e.pints_sold = int(d.get("pints_sold", 0))
		accepted_events.append(e)

	bottle_release = (data.get("bottle_release", {}) as Dictionary).duplicate()
	release_hype = float(data.get("release_hype", ReleaseHype.START))
	last_release = (data.get("last_release", {}) as Dictionary).duplicate(true)
	release_layout = (data.get("release_layout", []) as Array).duplicate(true)
	hosted_tonight = (data.get("hosted_tonight", {}) as Dictionary).duplicate()
	_last_offer_day = int(data.get("last_offer_day", 0))
