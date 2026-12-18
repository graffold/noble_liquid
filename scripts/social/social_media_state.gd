# social_media_state.gd — Autoload singleton ("SocialMediaState").
# ─────────────────────────────────────────────────────────────────────────────
# The brewery's marketing brain. Social media is the SECOND input to the borough
# customer machine (kegs are the first). It does NOT invent a parallel economy —
# it moves per-borough resources that the customer spawner / heatmap read:
#
#   • followers[borough]  — the audience multiplier every post's reach scales off.
#                           Per borough, so you can be famous in The Heights and
#                           unknown in Maple Meadows.
#   • awareness[borough]   — slow, durable brand familiarity (0–100). Feeds traffic.
#   • hype[borough]        — spiky (0–100), decays daily. Drives release turnout.
#   • cred[borough]        — Release Credibility (0–100). Promise-keeping fills it,
#                           broken promises / over-hyped flops drain it.
#
# Posting costs TIME (TimeManager.spend_minutes) — the opportunity cost the old
# owner never paid. Promise posts ("on tap tomorrow", "dropping Friday") commit
# you to a future fact; breaking them hits cred and followers, scaled by reach.
#
# Slice 1 scope: compose + post + apply per-borough effects + record promises +
# persistence. Promise RESOLUTION on day-advance and the over-hype release
# backfire are hooked (pending_promises / resolve helpers) but wired later.
#
# TODO (design note, not yet built): a Social Media skill tree node should let
# the player "feature" one specific beer on tap in a post — same idea as the
# TaproomEvents "push a brand" node (see taproom_events_state.gd), just reaching
# people through followers/reach instead of a live event's crowd. Point it at a
# keg that's getting old to help move it, or a beer the player's proud of to get
# more people to try it. Land this alongside that node's design so both "ways to
# push a brand" (a live event vs. a post) share the same beer-picker UI/verbiage.
# ─────────────────────────────────────────────────────────────────────────────
extends Node

signal posted(report: Dictionary)
signal promise_recorded(promise: Dictionary)

# ── Boroughs ──────────────────────────────────────────────────────────────────
# preferred_family maps to BreweryReputation.FAMILIES so social + reputation +
# spawner all speak the same taxonomy. travel is the doc's travel-willingness.
const BOROUGHS := ["maple_meadows", "the_heights", "clonewood", "vista_point", "crystal_oasis"]

## POST TYPES: which skill node gates which POST_CATALOG entry. A post with
## no entry here is available from the start (Tap List Post through Viral
## Campaign are the five POST TYPES nodes; the rest of the catalog predates
## that branch and was never meant to be gated).
const POST_TYPE_NODE := {
	"tap_list":           "SocialMedia_post_types_tap_list_post",
	"style_spotlight":     "SocialMedia_post_types_style_spotlight",
	"weekend_event_post":  "SocialMedia_post_types_weekend_event_post",
	"borough_spotlight":   "SocialMedia_post_types_borough_spotlight",
	"viral_campaign":      "SocialMedia_post_types_viral_campaign",
}

const BOROUGH_INFO := {
	"maple_meadows": { "name": "Maple Meadows", "family": "farmhouse", "travel": 0.7 },
	"the_heights":   { "name": "The Heights",   "family": "hoppy",     "travel": 1.3 },
	"clonewood":     { "name": "Clonewood",     "family": "crisp",     "travel": 1.0 },
	"vista_point":   { "name": "Vista Point",   "family": "strong",    "travel": 1.15 },
	"crystal_oasis": { "name": "Crystal Oasis", "family": "sour",      "travel": 1.3 },
}

# ── Post catalog ──────────────────────────────────────────────────────────────
# Each post splits its energy across followers / awareness / hype (weights 0–1),
# costs `minutes`, may need a `picture` subject, may be a `promise`, and `fits`
# the listed boroughs (a fit bonus to reach). `claim` is the promise text.
#   picture: "none" | "beer" | "tap_list" | "ingredient"
const POST_CATALOG := [
	{ "id": "teaser", "label": "Mysterious — \"what's brewing?\"", "cat": "Hype",
	  "blurb": "A cryptic tease about something in the tanks.",
	  "minutes": 15, "promise": false, "picture": "shot", "shot_tags": ["brewery", "cellar"],
	  "w_followers": 0.3, "w_awareness": 0.3, "w_hype": 0.6,
	  "fits": ["the_heights", "crystal_oasis"], "claim": "" },
	{ "id": "new_brew", "label": "New brew who dis", "cat": "Product",
	  "blurb": "Show off a beer that just hit the taps.",
	  "minutes": 20, "promise": false, "picture": "beer",
	  "w_followers": 0.5, "w_awareness": 0.7, "w_hype": 0.4,
	  "fits": ["the_heights", "clonewood"], "claim": "" },
	{ "id": "tap_list", "label": "Come and get it (tap list)", "cat": "Product",
	  "blurb": "Post today's full tap list so walk-ins know what's on.",
	  "minutes": 15, "promise": false, "picture": "tap_list",
	  "w_followers": 0.2, "w_awareness": 0.8, "w_hype": 0.2,
	  "fits": ["clonewood", "vista_point"], "claim": "" },
	{ "id": "glamour", "label": "Hits different (glamour shot)", "cat": "Story",
	  "blurb": "A gorgeous pour against a scenic backdrop.",
	  "minutes": 30, "promise": false, "picture": "beer",
	  "w_followers": 0.8, "w_awareness": 0.5, "w_hype": 0.3,
	  "fits": ["crystal_oasis", "vista_point"], "claim": "" },
	{ "id": "farm_to_glass", "label": "We grew this", "cat": "Story",
	  "blurb": "Farm-to-glass shot of a special ingredient.",
	  "minutes": 25, "promise": false, "picture": "ingredient", "shot_tags": ["farm", "malt", "hops"],
	  "w_followers": 0.7, "w_awareness": 0.4, "w_hype": 0.2,
	  "fits": ["maple_meadows", "vista_point"], "claim": "" },
	{ "id": "brew_day", "label": "Brew day (behind the scenes)", "cat": "Story",
	  "blurb": "Action shot of the mash / boil / hop drop.",
	  "minutes": 20, "promise": false, "picture": "shot", "shot_tags": ["brewery"],
	  "w_followers": 0.6, "w_awareness": 0.4, "w_hype": 0.2,
	  "fits": ["maple_meadows", "vista_point"], "claim": "" },
	{ "id": "out_there", "label": "Out & about (road, woods, cave)", "cat": "Story",
	  "blurb": "Life past the brewhouse door — the delivery run, the woods, the cave cellar.",
	  "minutes": 15, "promise": false, "picture": "shot", "shot_tags": ["road", "forest", "cave", "cellar", "still"],
	  "w_followers": 0.6, "w_awareness": 0.5, "w_hype": 0.1,
	  "fits": ["clonewood", "vista_point"], "claim": "" },
	{ "id": "meme", "label": "Meme / beer humor", "cat": "Filler",
	  "blurb": "Cheap, fast, relatable. Fatigues quickly.",
	  "minutes": 5, "promise": false, "picture": "none",
	  "w_followers": 0.5, "w_awareness": 0.3, "w_hype": 0.3,
	  "fits": ["the_heights"], "claim": "" },
	{ "id": "medal_flex", "label": "Medal flex", "cat": "Hype",
	  "blurb": "Show off a CUP/FEST medal. Prestige.",
	  "minutes": 20, "promise": false, "picture": "beer",
	  "w_followers": 0.6, "w_awareness": 0.7, "w_hype": 0.5,
	  "fits": ["crystal_oasis"], "claim": "" },
	{ "id": "countdown", "label": "Dropping Friday (countdown)", "cat": "Promise",
	  "blurb": "Hype a release. YOU MUST DELIVER on the day.",
	  "minutes": 20, "promise": true, "picture": "beer",
	  "w_followers": 0.4, "w_awareness": 0.5, "w_hype": 1.0,
	  "fits": ["the_heights", "crystal_oasis"], "claim": "the beer drops as promised" },
	{ "id": "release_invite", "label": "Bottle release party invite", "cat": "Promise",
	  "blurb": "Invite the town to a release. Big turnout — if you're ready.",
	  "minutes": 35, "promise": true, "picture": "beer",
	  "w_followers": 0.5, "w_awareness": 0.6, "w_hype": 1.0,
	  "fits": ["crystal_oasis", "the_heights"], "claim": "the release happens, clean, with enough beer" },
	# ── POST TYPES (gated by the SocialMedia skill tree, see POST_TYPE_NODE) ──
	{ "id": "style_spotlight", "label": "Style Spotlight", "cat": "Product",
	  "blurb": "Feature one beer on tap — a keg that's getting old, or one you're proud of.",
	  "minutes": 25, "promise": false, "picture": "beer",
	  "w_followers": 0.5, "w_awareness": 0.6, "w_hype": 0.4,
	  "fits": [], "claim": "" },
	{ "id": "weekend_event_post", "label": "This Weekend (event hype)", "cat": "Hype",
	  "blurb": "Hype up one specific upcoming weekend.",
	  "minutes": 25, "promise": false, "picture": "none",
	  "w_followers": 0.4, "w_awareness": 0.5, "w_hype": 0.8,
	  "fits": [], "claim": "" },
	{ "id": "borough_spotlight", "label": "Borough Spotlight", "cat": "Hype",
	  "blurb": "Pour it on for one borough's crowd, one weekend.",
	  "minutes": 30, "promise": false, "picture": "none",
	  "w_followers": 0.5, "w_awareness": 0.6, "w_hype": 0.6,
	  "fits": [], "claim": "" },
	{ "id": "viral_campaign", "label": "Viral Campaign", "cat": "Hype",
	  "blurb": "Everything you've got, aimed at one huge weekend, citywide.",
	  "minutes": 45, "promise": false, "picture": "beer",
	  "w_followers": 0.9, "w_awareness": 0.8, "w_hype": 1.0,
	  "fits": [], "claim": "" },
]

# ── Tuning knobs (all deliberately gentle — early game should feel slow) ───────
const BASE_REACH:          float = 30.0   # a post's floor reach with zero followers
const REACH_PER_FOLLOWER:  float = 0.6
const FOLLOWER_CONV:       float = 0.05   # reach → new followers
const AWARENESS_CONV:      float = 0.05   # reach → awareness points
const HYPE_CONV:           float = 0.10   # reach → hype points
const FIT_BONUS:           float = 1.3    # reach × this when the post fits the borough
const SPILL:               float = 0.25   # other boroughs get this fraction of the effect
const FATIGUE_DECAY:       float = 0.6    # each repeat of the same post-type today ×this
const HYPE_DAILY_DECAY:    float = 12.0   # hype points bled off per day (resolve hook)

## SocialMedia QUALITY: on a proc, the post "really landed" — every effect of
## the post (reach, followers, awareness, hype) gets this much extra.
const ABOVE_AVERAGE_BONUS: float = 0.35

## SocialMedia REACH: on a proc, this many guaranteed extra guests show up —
## banked now, spent the next time the taproom opens (see customer_spawner.gd).
const REACH_BONUS_CUSTOMERS: int = 3

## SocialMedia BATCH SCHEDULING: how many days ahead you can queue a post,
## by highest unlocked tier (0 = not unlocked — today only, no queueing).
const SCHEDULE_DAYS_FOR_TIER := { 0: 0, 1: 2, 2: 3, 3: 5, 4: 7 }

## SocialMedia POST TYPES: one-day traffic bumps for each spotlight/campaign
## post, once its day arrives. Style/Weekend/Viral bump the whole session's
## turnout (see customer_spawner.gd::campaign_mult_today); Borough Spotlight
## instead rides borough_pull() below, since it targets one borough only.
const STYLE_SPOTLIGHT_MULT:   float = 1.25
const WEEKEND_EVENT_MULT:     float = 1.20
const BOROUGH_SPOTLIGHT_MULT: float = 1.50
const VIRAL_CAMPAIGN_MULT:    float = 1.60

## Post-performance history: which POST TYPES nodes carry a one-day traffic
## bump that lands on a chosen day rather than the day they're posted — that
## day is when its real-world payoff (see _finalize_todays_post_results())
## gets attributed, instead of the day it was composed/scheduled.
const SPOTLIGHT_POST_IDS := [
	"style_spotlight", "weekend_event_post", "borough_spotlight", "viral_campaign",
]

## How many "recent posts" history entries to keep (oldest drop off first).
const MAX_HISTORY: int = 20

# ── Backdrops for the photo composer ──────────────────────────────────────────
const BACKDROPS := [
	{ "id": "plain",    "label": "Taproom table",     "bonus": 0.00, "minutes": 0 },
	{ "id": "bar",      "label": "The bar top",        "bonus": 0.10, "minutes": 5 },
	{ "id": "mountain", "label": "Mountain vista",     "bonus": 0.30, "minutes": 15 },
	{ "id": "river",    "label": "Riverside",          "bonus": 0.25, "minutes": 12 },
	{ "id": "sunset",   "label": "Hilltop meadow",     "bonus": 0.35, "minutes": 18 },
	{ "id": "board",    "label": "Chalkboard tap list", "bonus": 0.12, "minutes": 3 },
	# The Heights (user 12-17) — found by driving there (SPOTS), and a post shot at one
	# lands harder in the Heights (HEIGHTS_LOCAL / HEIGHTS_SPILL).
	{ "id": "railyard",    "label": "Rail yard graffiti", "bonus": 0.32, "minutes": 20 },
	{ "id": "campus",      "label": "University Hall",    "bonus": 0.28, "minutes": 15 },
	{ "id": "library",     "label": "Campus library",     "bonus": 0.26, "minutes": 15 },
	{ "id": "observatory", "label": "The observatory",    "bonus": 0.30, "minutes": 20 },
	{ "id": "mainst",      "label": "Main Street",        "bonus": 0.27, "minutes": 12 },
]

## Stock photo spots you have to FIND first (user 12-17: "the more they explore with the car
## the more stock background photos they unlock"). Heights 2.0 world x/z (heights2.json stops
## + campus models); drive within `r` metres of any point and the place opens in the studio.
const SPOTS := {
	"railyard":    { "pts": [[-525.0, -345.0], [-470.0, -330.0]], "r": 80.0, "where": "the freight depot in the Park & Rail Yard" },
	"campus":      { "pts": [[55.5, -42.0], [60.0, 20.0]], "r": 70.0, "where": "University Hall on campus" },
	"library":     { "pts": [[75.0, 63.65]], "r": 60.0, "where": "the campus library" },
	"observatory": { "pts": [[-428.95, -288.75]], "r": 70.0, "where": "the observatory in the park" },
	"mainst":      { "pts": [[-520.0, 300.0], [-300.0, 300.0], [8.0, 300.0], [220.0, 300.0], [390.0, 300.0]], "r": 55.0, "where": "Main Street" },
}
## A post whose photo was taken in the Heights: Heights locals know the spot.
const HEIGHTS_LOCAL: float = 1.25      # reach ×, when you post it to the Heights
const HEIGHTS_SPILL: float = 0.6       # its spill into the Heights when posted elsewhere (vs SPILL)
var found_spots: Array = []

func spot_locked(id: String) -> bool:
	if SPOTS.has(id) and not PostPhoto.HEIGHTS_SPOTS:
		return true                  # parked: Heights spots stay hidden
	return SPOTS.has(id) and not (id in found_spots)

func locked_spot_count() -> int:
	var n: int = 0
	for id in SPOTS:
		if spot_locked(id):
			n += 1
	return n

func backdrop_label(id: String) -> String:
	for b in BACKDROPS:
		if b["id"] == id:
			return str(b["label"])
	return id.capitalize()

## Called while driving the Heights with the car's world x/z. Returns the newly found spot
## ids (each only once).
func check_spots(x: float, z: float) -> Array:
	if not PostPhoto.HEIGHTS_SPOTS:
		return []
	var out: Array = []
	for id: String in SPOTS:
		if id in found_spots:
			continue
		var s: Dictionary = SPOTS[id]
		for p in s["pts"]:
			if Vector2(x - float(p[0]), z - float(p[1])).length() <= float(s["r"]):
				found_spots.append(id)
				out.append(id)
				break
	return out

## A hint for the studio's place list: where the next locked spots are.
func spots_hint() -> String:
	if not PostPhoto.HEIGHTS_SPOTS:
		return ""
	var where: Array = []
	for id: String in SPOTS:
		if spot_locked(id):
			where.append(str(SPOTS[id]["where"]))
	if where.is_empty():
		return ""
	return "🔒 %d more photo spot%s to find in the Heights — drive past %s" % [where.size(), "" if where.size() == 1 else "s", ", ".join(where.slice(0, 2)) + (" and more …" if where.size() > 2 else ".")]

const PICTURE_BASE := {
	"none":       0.5,
	"beer":       0.5,
	"tap_list":   0.4,
	"ingredient": 0.5,
	"shot":       0.5,
}

# ── Persistent per-borough state ──────────────────────────────────────────────
var followers: Dictionary = {}   # borough -> float
var awareness: Dictionary = {}   # borough -> 0..100
var hype:      Dictionary = {}   # borough -> 0..100
var cred:      Dictionary = {}   # borough -> 0..100

## SocialMedia REACH: guest bonus banked by successful rolls, waiting to be
## spent the next time the taproom opens. See consume_bonus_customers().
var pending_bonus_customers: int = 0

## SocialMedia BATCH SCHEDULING: posts composed now, queued to actually go
## out (and have their effects land) on a future day. See schedule_post().
## [{sid, post_id, borough, day, quality, content_quality, beers, subject, target_day}]
var scheduled_posts: Array = []
var _schedule_id_seq: int = 0

## SocialMedia POST TYPES — one active spotlight/campaign of each kind at a
## time; making a new one overwrites the old. Each {} until first used.
var style_spotlight:   Dictionary = {}   # {"day": int, "style": String}
var weekend_event:     Dictionary = {}   # {"day": int}
var borough_spotlight: Dictionary = {}   # {"day": int, "borough": String}
var viral_campaign:    Dictionary = {}   # {"day": int}

var pending_promises: Array = []           # {id, borough, claim, due_day, reach}
var tap_list_posted_day: int = -1          # short-term walk-in filter (spawner reads)
var declared_taplist: Array = []           # [{name, style}] last posted draft list
var _fatigue_today: Dictionary = {}        # post_id -> count
var _fatigue_day: int = -1                 # day the fatigue dict belongs to

## Post-performance reporting: how many of TODAY's taproom guests are
## attributable to social media (campaign multipliers + banked REACH),
## reported once by customer_spawner.gd when the taproom opens. Read
## directly (no getter) the same way declared_taplist etc. are.
var todays_reach_extra: int = 0
var todays_reach_day: int = -1

## Post-performance history — a rolling log of every post made or fired, for
## the "Recent posts" panel: what it cost, how it landed, and (once its
## impact day passes) its real-world payoff. Each entry:
##   { hid, post_id, label, borough, fire_day, target_day, impact_day,
##     reach, above_average, result }
## `result` is null until _finalize_todays_post_results() fills it in with
## { extra_customers, revenue, pints } on its impact_day's nightly rollup.
var post_history: Array = []
## CAMERA ROLL — photos the player took with PhotoCamera (newest last):
##   { id, path (user://photos/*.png), label, tags [brewery/cellar/farm/malt/hops/…],
##     subject_score 0..1, notes [{text, good}], luma, beer, detail, scene, day, hour }
var camera_roll: Array = []
var _shot_id_seq: int = 0
const MAX_SHOTS: int = 40
var _history_id_seq: int = 0

const START_CRED: float = 50.0

func _ready() -> void:
	for b in BOROUGHS:
		followers[b] = 0.0
		awareness[b] = 0.0
		hype[b]      = 0.0
		cred[b]      = START_CRED

# ── Queries the UI / spawner use ──────────────────────────────────────────────
func borough_name(id: String) -> String:
	return BOROUGH_INFO.get(id, {}).get("name", id.capitalize())

func borough_family(id: String) -> String:
	return BOROUGH_INFO.get(id, {}).get("family", "")

## Reverse lookup: a borough's display name ("Maple Meadows") → its id.
func id_for_name(display_name: String) -> String:
	for id in BOROUGHS:
		if BOROUGH_INFO[id]["name"] == display_name:
			return id
	return ""

## Traffic pull (~0.8–2.2×, more on a Borough Spotlight day) a borough's crowd
## gets from your social presence there — followers, awareness and (spiky)
## hype. The customer spawner multiplies borough weight by this, so
## cultivating a borough's following pulls its drinkers in.
func borough_pull(id: String) -> float:
	if not (id in BOROUGHS):
		return 1.0
	var f: float = float(followers.get(id, 0.0))
	var a: float = float(awareness.get(id, 0.0))
	var h: float = float(hype.get(id, 0.0))
	var pull: float = clampf(1.0 + f * 0.004 + a * 0.004 + h * 0.006, 0.8, 2.2)
	# SocialMedia Borough Spotlight: one borough gets a big one-day push.
	if not borough_spotlight.is_empty() \
			and int(borough_spotlight.get("day", -1)) == _today() \
			and str(borough_spotlight.get("borough", "")) == id:
		pull *= BOROUGH_SPOTLIGHT_MULT
	return pull

func get_post(post_id: String) -> Dictionary:
	for p in POST_CATALOG:
		if p["id"] == post_id:
			return p
	return {}

## POST_CATALOG entries the player can actually pick right now — everything
## except the ones gated behind a SocialMedia POST TYPES node they haven't
## unlocked yet (see POST_TYPE_NODE).
func available_posts() -> Array:
	var out: Array = []
	for p in POST_CATALOG:
		var node_id: String = POST_TYPE_NODE.get(p["id"], "")
		if node_id != "" and not SkillTreeProgress.unlocked.has(node_id):
			continue
		out.append(p)
	return out

func _fits(post: Dictionary, borough: String) -> bool:
	return borough in post.get("fits", [])

## SocialMedia SPEED: posting itself gets faster as the branch unlocks.
func _post_speed_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"SocialMedia", "SPEED", "percent", SkillTreeProgress.unlocked)
	return 1.0 - pct / 100.0

## SocialMedia QUALITY: chance this post "really lands" (see ABOVE_AVERAGE_BONUS).
func _roll_above_average() -> bool:
	var chance: float = SkillTreeDatabase.max_effect(
			"SocialMedia", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0
	return chance > 0.0 and randf() < chance

## SocialMedia REACH: chance this post bags a few guaranteed extra guests.
func _roll_reach_bonus() -> bool:
	var chance: float = SkillTreeDatabase.max_effect(
			"SocialMedia", "REACH", "percent", SkillTreeProgress.unlocked) / 100.0
	return chance > 0.0 and randf() < chance

## Spend the banked REACH bonus — called once by customer_spawner.gd when a
## taproom session opens. Returns how many extra guests to add to the target.
func consume_bonus_customers() -> int:
	var n := pending_bonus_customers
	pending_bonus_customers = 0
	return n

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

## Public wrapper for the UI (day pickers for target-day posts / scheduling).
func current_day() -> int:
	return _today()

func _highest_unlocked_tier(tree_key: String, branch_name: String) -> int:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == branch_name.to_upper() \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return best

## SocialMedia BATCH SCHEDULING: how many days ahead you're allowed to queue
## a post right now (0 = not unlocked — today only).
func max_schedule_days() -> int:
	return SCHEDULE_DAYS_FOR_TIER.get(_highest_unlocked_tier("SocialMedia", "BATCH SCHEDULING"), 0)

## Queue a post for a future day instead of posting it now. You do the
## composing (and spend the time) today; the post itself — and everything it
## affects — doesn't land until `day`. Returns {"ok":bool, "reason":String,
## "sid":int (on success, for cancel_scheduled_post)}.
func schedule_post(post_id: String, borough: String, day: int, quality: float,
		subject: String = "", content_quality: float = -1.0, beers: Array = [],
		target_day: int = -1, photo: Dictionary = {}) -> Dictionary:
	var post := get_post(post_id)
	if post.is_empty() or not (borough in BOROUGHS):
		return { "ok": false, "reason": "not a real post" }
	var today: int = _today()
	var max_days: int = max_schedule_days()
	if max_days <= 0:
		return { "ok": false, "reason": "batch scheduling isn't unlocked yet" }
	if day <= today or day - today > max_days:
		return { "ok": false, "reason": "pick a day 1-%d days out" % max_days }

	_bump_fatigue(post_id)
	var mins: int = int(round(float(post["minutes"]) * _post_speed_mult()))
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(float(mins))

	_schedule_id_seq += 1
	scheduled_posts.append({
		"sid": _schedule_id_seq, "post_id": post_id, "borough": borough, "day": day,
		"quality": quality, "content_quality": content_quality,
		"beers": beers.duplicate(true), "subject": subject, "target_day": target_day,
		"photo": photo.duplicate(true),
	})
	return { "ok": true, "sid": _schedule_id_seq }

## Fires every scheduled post whose day has arrived (or passed, just in
## case) — called from process_day(), before hype decay. Returns the reports
## for whichever posts fired, same shape as make_post()'s return value.
func _fire_scheduled_posts_due_today() -> Array:
	var today: int = _today()
	var fired: Array = []
	var remaining: Array = []
	for entry in scheduled_posts:
		if int(entry.get("day", 0)) <= today:
			fired.append(_fire_scheduled(entry))
		else:
			remaining.append(entry)
	scheduled_posts = remaining
	return fired

func _fire_scheduled(entry: Dictionary) -> Dictionary:
	var post_id: String = str(entry.get("post_id", ""))
	var borough: String = str(entry.get("borough", ""))
	var post := get_post(post_id)
	if post.is_empty():
		return {}
	var beers: Array = entry.get("beers", [])
	var beer_count: int = maxi(1, beers.size())
	var quality: float = float(entry.get("quality", 0.5))
	var content_quality: float = float(entry.get("content_quality", -1.0))
	var subject: String = str(entry.get("subject", ""))
	var target_day: int = int(entry.get("target_day", -1))
	var photo: Dictionary = entry.get("photo", {}) if entry.get("photo") is Dictionary else {}

	# Computed fresh, as of today — this post's actual audience and fatigue,
	# not whatever they were the day it got scheduled.
	var proj := project_post(post_id, borough, quality, content_quality, beer_count, PostPhoto.in_heights(photo))
	var above_average: bool = _apply_post(post, borough, proj, subject, beers)
	_record_spotlight(post_id, borough, subject, target_day)
	_log_post(post, borough, proj, above_average, _today(), target_day, photo)

	var report := {
		"post": post, "borough": borough, "projection": proj,
		"above_average": above_average, "was_scheduled": true,
	}
	posted.emit(report)
	return report

## POST TYPES: Style Spotlight / Weekend Event Post / Borough Spotlight /
## Viral Campaign each record which day gets their one-day traffic bump.
## `target_day` defaults to today if unset or already in the past.
func _record_spotlight(post_id: String, borough: String, subject: String, target_day: int) -> void:
	var day: int = target_day if target_day >= _today() else _today()
	match post_id:
		"style_spotlight":
			style_spotlight = { "day": day, "style": subject }
		"weekend_event_post":
			weekend_event = { "day": day }
		"borough_spotlight":
			borough_spotlight = { "day": day, "borough": borough }
		"viral_campaign":
			viral_campaign = { "day": day }

## Post-performance history: which day a post's real-world payoff should be
## measured on. A spotlight/campaign post aimed at a future day (target_day)
## does its work THEN, not on the day you composed or scheduled it; every
## other post's payoff is the day it actually went out.
func _impact_day_for(post_id: String, fire_day: int, target_day: int) -> int:
	if post_id in SPOTLIGHT_POST_IDS and target_day >= fire_day:
		return target_day
	return fire_day

## Records one "recent posts" history entry. `result` starts null and is
## filled in once its impact_day's nightly rollup runs (see
## _finalize_todays_post_results()). Called by both make_post() and
## _fire_scheduled(), right after the post actually goes out.
func _log_post(post: Dictionary, borough: String, proj: Dictionary,
		above_average: bool, fire_day: int, target_day: int, photo: Dictionary = {}) -> void:
	var post_id: String = str(post.get("id", ""))
	_history_id_seq += 1
	post_history.append({
		"hid":           _history_id_seq,
		"post_id":       post_id,
		"label":         str(post.get("label", post_id)),
		"borough":       borough,
		"fire_day":      fire_day,
		"target_day":    target_day,
		"impact_day":    _impact_day_for(post_id, fire_day, target_day),
		"reach":         float(proj.get("reach", 0.0)),
		"above_average": above_average,
		"result":        null,
		"photo":         photo.duplicate(true),   # the shot the player staged (PostPhoto), {} if none
	})
	while post_history.size() > MAX_HISTORY:
		post_history.pop_front()

## Fills in the real-world payoff for every history entry whose impact_day is
## today: how many extra guests social media drew (customer_spawner.gd's
## report for today, if it's the same day) and today's taproom revenue/pints
## (EconomyManager's daily totals — still valid at this point in the nightly
## rollup, before the day advances and resets them). Revenue is the day's
## overall taproom take, not split out per post when more than one post
## shares an impact day.
func _finalize_todays_post_results() -> void:
	var today: int = _today()
	var em = get_node_or_null("/root/EconomyManager")
	var extra: int = todays_reach_extra if todays_reach_day == today else 0
	var revenue: float = 0.0
	var pints: int = 0
	if em:
		if em.has_method("get_daily_revenue"):
			revenue = float(em.get_daily_revenue())
		if "daily_pints_sold" in em:
			pints = int(em.daily_pints_sold)
	for entry in post_history:
		if entry.get("result") != null:
			continue
		if int(entry.get("impact_day", -1)) != today:
			continue
		entry["result"] = { "extra_customers": extra, "revenue": revenue, "pints": pints }

## Combined one-day traffic multiplier from Style Spotlight, Weekend Event
## Post and Viral Campaign, for whatever's active today — the customer
## spawner folds this into its session target. (Borough Spotlight isn't in
## here; it rides borough_pull() instead, since it targets one borough.)
func campaign_mult_today(styles_on_tap: Array) -> float:
	var mult: float = 1.0
	if not style_spotlight.is_empty() and int(style_spotlight.get("day", -1)) == _today() \
			and str(style_spotlight.get("style", "")) in styles_on_tap:
		mult *= STYLE_SPOTLIGHT_MULT
	if not weekend_event.is_empty() and int(weekend_event.get("day", -1)) == _today():
		mult *= WEEKEND_EVENT_MULT
	if not viral_campaign.is_empty() and int(viral_campaign.get("day", -1)) == _today():
		mult *= VIRAL_CAMPAIGN_MULT
	return mult

## Photo quality 0..1 from the picture kind and chosen backdrop.
func photo_quality(picture_kind: String, backdrop_id: String) -> float:
	if picture_kind == "none":
		return 1.0
	var base: float = PICTURE_BASE.get(picture_kind, 0.5)
	var bonus: float = 0.0
	for b in BACKDROPS:
		if b["id"] == backdrop_id:
			bonus = b["bonus"]
			break
	return clampf(base + bonus, 0.0, 1.0)

## Photo quality of a shot staged in the Photo Studio (PostPhoto dict) — where,
## when, the light, the framing, the glass, the can/bottle, the caption. Returns
## { score 0..1, notes: [{text, good}] } (the notes are the studio's critique).
func photo_score(photo: Dictionary) -> Dictionary:
	var bonus: float = 0.0
	for b in BACKDROPS:
		if b["id"] == str(photo.get("backdrop", "plain")):
			bonus = float(b["bonus"])
			break
	return PostPhoto.score(photo, bonus)

func backdrop_minutes(backdrop_id: String) -> int:
	for b in BACKDROPS:
		if b["id"] == backdrop_id:
			return int(b["minutes"])
	return 0

# ── Preview (pure, no mutation) ───────────────────────────────────────────────
## Returns the projected effect of a post without applying it — for the UI.
##   { reach, followers, awareness, hype, minutes, fit, quality }
func project_post(post_id: String, borough: String, quality: float, content_quality: float = -1.0, beer_count: int = 1, heights: bool = false) -> Dictionary:
	var post := get_post(post_id)
	if post.is_empty():
		return {}
	var fit: float = FIT_BONUS if _fits(post, borough) else 1.0
	if heights and borough == "the_heights":
		fit *= HEIGHTS_LOCAL         # the locals know the spot
	var q_factor: float = 1.0 if post["picture"] == "none" else (0.6 + 0.8 * quality)
	var fat: float = _fatigue_factor(post_id)
	var content: float = _content_factor(content_quality, beer_count)
	var reach: float = (BASE_REACH + REACH_PER_FOLLOWER * float(followers.get(borough, 0.0))) \
		* q_factor * fit * fat * content
	var mins: int = int(round(float(post["minutes"]) * _post_speed_mult()))
	return {
		"reach":      reach,
		"followers":  reach * FOLLOWER_CONV * float(post["w_followers"]),
		"awareness":  reach * AWARENESS_CONV * float(post["w_awareness"]),
		"hype":       reach * HYPE_CONV * float(post["w_hype"]),
		"minutes":    mins,
		"fit":        fit,
		"quality":    quality,
		"content":    content,
		"heights":    heights,
	}

## Content factor: better beer / more taps listed → more reach (inputs → output).
func _content_factor(content_quality: float, beer_count: int) -> float:
	var f: float = 1.0
	if content_quality >= 0.0:
		f += (content_quality - 0.5) * 0.4       # ±0.2 around a neutral quality read
	if beer_count > 1:
		f += minf(0.2, (beer_count - 1) * 0.04)  # a fuller tap list travels a little further
	return maxf(0.4, f)

# ── Real beer the player can put in a post (the three pools) ───────────────────
## Returns [{ name, style, source ("keg"/"bbt"/"fv"), ready, quality(0..1 or -1) }].
## Kegs + bright tanks are ready now; fermenters are still working (a promise)
## unless they've reached READY. Queried live from the brewery scene.
func available_beers() -> Array:
	var out: Array = []
	var pbi = get_node_or_null("/root/PackagedBeerInventory")
	if pbi != null:
		for recipe in pbi.bins.keys():
			var has_keg: bool = false
			for container in pbi.bins[recipe]:
				if int(pbi.bins[recipe][container]) > 0 and str(container).findn("keg") >= 0:
					has_keg = true
			if has_keg:
				out.append({ "name": str(recipe), "style": _style_of(str(recipe)), "source": "keg", "ready": true, "quality": -1.0 })
	# The real cold room (kegs + can / bottle pallets) — VenueAccounts reads the
	# brewery's nodes, or its saved snapshot when we're elsewhere.
	var va = get_node_or_null("/root/VenueAccounts")
	if va != null and va.has_method("stock_detail"):
		var sd: Variant = va.stock_detail()
		if sd is Dictionary:
			for nm in (sd as Dictionary).keys():
				var e: Dictionary = sd[nm]
				var q: float = clampf(float(e.get("quality", 0.0)) / 100.0, 0.0, 1.0)
				if q <= 0.0:
					q = -1.0     # no quality read on record
				var kegs: int = int(e.get("half_kegs", 0)) + int(e.get("sixtel_kegs", 0))
				if kegs > 0 and not _has_beer(out, str(nm), "keg"):
					out.append({ "name": str(nm), "style": _style_of(str(nm)), "source": "keg", "ready": true, "quality": q })
				if int(e.get("can_cases", 0)) > 0:
					out.append({ "name": str(nm), "style": _style_of(str(nm)), "source": "can", "ready": true, "quality": q })
				if int(e.get("bottle_cases", 0)) > 0:
					out.append({ "name": str(nm), "style": _style_of(str(nm)), "source": "bottle", "ready": true, "quality": q })
	var tree := get_tree()
	if tree:
		for bbt in tree.get_nodes_in_group("bright_tanks"):
			var st: int = int(bbt.state)
			if (st == 1 or st == 2) and float(bbt.pints_remaining) > 0.0:   # CONDITIONING / SERVING
				var bd: Dictionary = bbt.batch_data
				var q: float = -1.0
				if bbt.has_method("get_quality_score"):
					q = clampf(float(bbt.get_quality_score()) / 100.0, 0.0, 1.0)
				out.append({ "name": str(bd.get("recipe_name", "Beer")),
					"style": str(bd.get("target_style", bd.get("style", ""))),
					"source": "bbt", "ready": true, "quality": q })
		for fv in tree.get_nodes_in_group("fermentor_tanks"):
			var fst: int = int(fv.state)
			if fst >= 1 and fst <= 5:   # FERMENTING … READY (holds beer)
				out.append({ "name": str(fv.recipe_name), "style": str(fv.target_style),
					"source": "fv", "ready": (fst == 5), "quality": -1.0 })
	return out

func _has_beer(list: Array, beer_name: String, source: String) -> bool:
	for e in list:
		if str(e.get("name", "")) == beer_name and str(e.get("source", "")) == source:
			return true
	return false

## How many beers a tap-list post can declare — one per tap handle owned.
func tap_count() -> int:
	var fi = get_node_or_null("/root/FloorInventory")
	if fi and fi.has_method("placed"):
		return maxi(1, int(fi.placed("tap_handle")))
	return 4

func _style_of(recipe: String) -> String:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib:
		for r in lib.get_all_recipes():
			if str(r.get("name", "")) == recipe:
				return str(r.get("style", ""))
	return ""

# ── Apply (mutates, spends time, records promise) ─────────────────────────────
func make_post(post_id: String, borough: String, quality: float, extra_minutes: int = 0,
		subject: String = "", content_quality: float = -1.0, beers: Array = [],
		target_day: int = -1, photo: Dictionary = {}) -> Dictionary:
	var post := get_post(post_id)
	if post.is_empty() or not (borough in BOROUGHS):
		return {}
	var beer_count: int = maxi(1, beers.size())
	var proj := project_post(post_id, borough, quality, content_quality, beer_count, PostPhoto.in_heights(photo))
	var above_average: bool = _apply_post(post, borough, proj, subject, beers)
	_record_spotlight(post_id, borough, subject, target_day)
	_log_post(post, borough, proj, above_average, _today(), target_day, photo)

	# Fatigue + time cost.
	_bump_fatigue(post_id)
	var total_minutes: int = int(proj["minutes"]) + extra_minutes
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(float(total_minutes))

	var report := {
		"post": post, "borough": borough, "minutes": total_minutes,
		"projection": proj, "above_average": above_average,
	}
	posted.emit(report)
	return report

## The shared "publish it" half of a post — rolls QUALITY/REACH, applies the
## per-borough effects (with spillover), declares the tap list, and records
## any promise. Used by both make_post() (right now) and _fire_scheduled()
## (a queued post whose day has arrived). Returns whether QUALITY procced.
func _apply_post(post: Dictionary, borough: String, proj: Dictionary,
		subject: String, beers: Array) -> bool:
	var post_id: String = str(post.get("id", ""))

	# SocialMedia QUALITY: a lucky roll means this post really landed — scale
	# every effect up together so the ratios (and the promise's banked reach)
	# stay consistent.
	var above_average: bool = _roll_above_average()
	if above_average:
		var bump: float = 1.0 + ABOVE_AVERAGE_BONUS
		proj["reach"] *= bump
		proj["followers"] *= bump
		proj["awareness"] *= bump
		proj["hype"] *= bump

	# SocialMedia REACH: a lucky roll banks guaranteed extra guests for the
	# next taproom session (see customer_spawner.gd::_calculate_session_target).
	if _roll_reach_bonus():
		pending_bonus_customers += REACH_BONUS_CUSTOMERS

	# Apply to the target borough, spill a fraction to the rest.
	_add(followers, borough, proj["followers"])
	_add(awareness, borough, proj["awareness"], 100.0)
	_add(hype,      borough, proj["hype"],      100.0)
	for other in BOROUGHS:
		if other == borough:
			continue
		var sp: float = HEIGHTS_SPILL if (other == "the_heights" and bool(proj.get("heights", false))) else SPILL
		_add(followers, other, proj["followers"] * sp)
		_add(awareness, other, proj["awareness"] * sp, 100.0)
		_add(hype,      other, proj["hype"]      * sp, 100.0)

	var today: int = _today()

	# Tap-list posts declare the draft list (short-term walk-in filter). Ready
	# beers (kegs/BBT) are a statement of fact; a not-yet-ready (FV) beer becomes
	# a promise to have it on draft by tomorrow — "sets ready ones, promises the rest".
	if post_id == "tap_list":
		tap_list_posted_day = today
		declared_taplist = []
		for be in beers:
			declared_taplist.append({ "name": str(be.get("name", "")), "style": str(be.get("style", "")) })
			if not be.get("ready", true):
				var pr := {
					"id": "tap_list", "borough": borough,
					"beer": str(be.get("name", "")),
					"claim": "%s would be on draft" % be.get("name", ""),
					"due_day": today + 1, "reach": proj["reach"],
				}
				pending_promises.append(pr)
				promise_recorded.emit(pr)

	# Promise posts commit you to a future fact — record which beer, so the
	# nightly process_day() can check whether you actually delivered it.
	if post.get("promise", false):
		var promise := {
			"id":      post_id,
			"borough": borough,
			"beer":    subject,
			"claim":   post.get("claim", ""),
			"due_day": today + 1,
			"reach":   proj["reach"],
		}
		pending_promises.append(promise)
		promise_recorded.emit(promise)

	return above_average

# ── Nightly processing ────────────────────────────────────────────────────────
## Called once per night from the end-of-day rollup (end_day_hud), BEFORE the
## day advances. Bleeds hype toward zero and resolves every promise now due,
## checking whether the promised beer actually got made. Returns a report:
##   { kept: [promise…], broken: [promise…], feedback: [{text, tone}…] }
func process_day() -> Dictionary:
	# SocialMedia BATCH SCHEDULING: publish anything queued for today before
	# tonight's hype bleed, same as if it had gone out live.
	_fire_scheduled_posts_due_today()
	_finalize_todays_post_results()
	_decay_hype()

	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0

	var kept: Array = []
	var broken: Array = []
	var feedback: Array = []
	var survivors: Array = []

	for pr in pending_promises:
		# Not due yet — keep waiting.
		if int(pr.get("due_day", 0)) > today:
			survivors.append(pr)
			continue

		var b: String = pr.get("borough", "")
		var beer: String = str(pr.get("beer", ""))
		var verifiable: bool = beer != "" and beer != "(your beer)"

		if verifiable and _beer_delivered(beer):
			_add(cred, b, 8.0, 100.0)
			kept.append(pr)
			feedback.append({
				"text": "You delivered on your word to %s — %s came through. Cred up." % [borough_name(b), beer],
				"tone": "good" })
		elif verifiable:
			# Broken promise — cred + followers drop, scaled by how far it spread.
			var reach: float = float(pr.get("reach", BASE_REACH))
			var sting: float = 6.0 + reach * 0.02
			_add(cred, b, -sting, 100.0)
			followers[b] = maxf(0.0, float(followers.get(b, 0.0)) - reach * 0.03)
			broken.append(pr)
			feedback.append({
				"text": "You promised %s that %s — and it never showed. Cred and followers took a hit." % [borough_name(b), pr.get("claim", "the drop would happen")],
				"tone": "bad" })
		else:
			# Couldn't identify the beer (no recipe named) — benefit of the doubt.
			kept.append(pr)

	pending_promises = survivors
	return { "kept": kept, "broken": broken, "feedback": feedback }

## Bleed hype toward zero each night.
func _decay_hype() -> void:
	for b in BOROUGHS:
		hype[b] = maxf(0.0, float(hype[b]) - HYPE_DAILY_DECAY)

## Did the promised beer actually get made? Proxy: any packaged container of that
## recipe exists (kegs/cans/bottles) — i.e. the drop is real and available.
func _beer_delivered(recipe: String) -> bool:
	# Packaged (kegs/cans/bottles)?
	var pbi = get_node_or_null("/root/PackagedBeerInventory")
	if pbi != null and pbi.bins.has(recipe):
		for container in pbi.bins[recipe]:
			if int(pbi.bins[recipe][container]) > 0:
				return true
	# Or ready & pourable now (a bright tank / on tap / a finished fermenter)?
	for be in available_beers():
		if be.get("ready", false) and str(be.get("name", "")) == recipe:
			return true
	return false

# ── Internal helpers ──────────────────────────────────────────────────────────
func _add(dict: Dictionary, key: String, amount: float, cap: float = -1.0) -> void:
	var v: float = float(dict.get(key, 0.0)) + amount
	if cap >= 0.0:
		v = clampf(v, 0.0, cap)
	else:
		v = maxf(0.0, v)
	dict[key] = v

func _fatigue_factor(post_id: String) -> float:
	_roll_fatigue_day()
	var n: int = int(_fatigue_today.get(post_id, 0))
	return pow(FATIGUE_DECAY, n)

func _bump_fatigue(post_id: String) -> void:
	_roll_fatigue_day()
	_fatigue_today[post_id] = int(_fatigue_today.get(post_id, 0)) + 1

func _roll_fatigue_day() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0
	if today != _fatigue_day:
		_fatigue_day = today
		_fatigue_today.clear()

# ── Save / Load ───────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"followers": followers.duplicate(),
		"awareness": awareness.duplicate(),
		"hype":      hype.duplicate(),
		"cred":      cred.duplicate(),
		"pending_promises":   pending_promises.duplicate(true),
		"tap_list_posted_day": tap_list_posted_day,
		"declared_taplist":   declared_taplist.duplicate(true),
		"pending_bonus_customers": pending_bonus_customers,
		"scheduled_posts":    scheduled_posts.duplicate(true),
		"schedule_id_seq":    _schedule_id_seq,
		"style_spotlight":    style_spotlight.duplicate(true),
		"weekend_event":      weekend_event.duplicate(true),
		"borough_spotlight":  borough_spotlight.duplicate(true),
		"viral_campaign":     viral_campaign.duplicate(true),
		"todays_reach_extra": todays_reach_extra,
		"todays_reach_day":   todays_reach_day,
		"post_history":       post_history.duplicate(true),
		"camera_roll":        camera_roll.duplicate(true),
		"shot_id_seq":        _shot_id_seq,
		"history_id_seq":     _history_id_seq,
		"found_spots":        found_spots.duplicate(),
	}

func load_save_data(data: Dictionary) -> void:
	for b in BOROUGHS:
		followers[b] = float(data.get("followers", {}).get(b, 0.0))
		awareness[b] = float(data.get("awareness", {}).get(b, 0.0))
		hype[b]      = float(data.get("hype", {}).get(b, 0.0))
		cred[b]      = float(data.get("cred", {}).get(b, START_CRED))
	pending_promises = data.get("pending_promises", []).duplicate(true)
	tap_list_posted_day = int(data.get("tap_list_posted_day", -1))
	found_spots = (data.get("found_spots", []) as Array).duplicate()
	declared_taplist = data.get("declared_taplist", []).duplicate(true)
	pending_bonus_customers = int(data.get("pending_bonus_customers", 0))
	scheduled_posts = data.get("scheduled_posts", []).duplicate(true)
	_schedule_id_seq = int(data.get("schedule_id_seq", 0))
	style_spotlight = data.get("style_spotlight", {}).duplicate(true)
	weekend_event = data.get("weekend_event", {}).duplicate(true)
	borough_spotlight = data.get("borough_spotlight", {}).duplicate(true)
	viral_campaign = data.get("viral_campaign", {}).duplicate(true)
	todays_reach_extra = int(data.get("todays_reach_extra", 0))
	todays_reach_day = int(data.get("todays_reach_day", -1))
	post_history = data.get("post_history", []).duplicate(true)
	camera_roll = data.get("camera_roll", []).duplicate(true)
	_shot_id_seq = int(data.get("shot_id_seq", 0))
	_history_id_seq = int(data.get("history_id_seq", 0))

# ── Camera roll ───────────────────────────────────────────────────────────────
## Files a new photo (from PhotoCamera) and returns it with its id. The oldest
## photos (and their files) drop off past MAX_SHOTS.
func add_shot(shot: Dictionary) -> Dictionary:
	_shot_id_seq += 1
	var s: Dictionary = shot.duplicate(true)
	s["id"] = _shot_id_seq
	camera_roll.append(s)
	while camera_roll.size() > MAX_SHOTS:
		var old: Dictionary = camera_roll.pop_front()
		_delete_shot_file(str(old.get("path", "")))
	return s

## Photos carrying any of `tags` (all of them if `tags` is empty), newest first.
func shots_with_tags(tags: Array) -> Array:
	var out: Array = []
	for i in range(camera_roll.size() - 1, -1, -1):
		var s: Dictionary = camera_roll[i]
		if not FileAccess.file_exists(str(s.get("path", ""))):
			continue
		if tags.is_empty():
			out.append(s)
			continue
		for t in s.get("tags", []):
			if t in tags:
				out.append(s)
				break
	return out

func delete_shot(id: int) -> void:
	for i in camera_roll.size():
		if int(camera_roll[i].get("id", -1)) == id:
			_delete_shot_file(str(camera_roll[i].get("path", "")))
			camera_roll.remove_at(i)
			return

func _delete_shot_file(path: String) -> void:
	# a photo still in post history stays on disk (the history thumbnail needs it)
	for h in post_history:
		var ph = h.get("photo")
		if ph is Dictionary and str((ph.get("shot", {}) as Dictionary).get("path", "")) == path:
			return
	if path.begins_with("user://photos/") and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
