# delivery_routes.gd — Autoload singleton ("DeliveryRoutes").
#
# The weekly delivery manifest for self-distribution (VenueAccounts), on the
# cadence from LB_Delivery_Route_System.md §1:
#
#   Monday night    → Tuesday's manifest (a lighter restock, ~40% of the week)
#   Wednesday night → Thursday's manifest (the big weekend stock-up, the rest)
#   Thursday night  → anything not delivered rolls to Friday (overflow)
#   Friday night    → anything STILL not delivered is missed (relationship hit)
#   Sunday night    → VenueAccounts judges the weekend from what was DELIVERED
#
# A delivery day:
#   1. LOAD THE TRUCK at the brewery (computer → Accounts): today's kegs and cases
#      leave brewery stock and ride in the truck (brewery kegs / case pallets only
#      exist while the brewery scene is loaded, so beer leaves stock here).
#   2. DELIVER — either drive it (van → "Deliveries · The Heights": stop markers
#      at the venues' curbs) or run the route without driving (costs game time
#      per stop). A drop-off moves beer from the truck to the venue, pays the
#      wholesale price, and logs the pour with SalesDemand.
#   3. Leftover beer stays in the truck for the next run.
#
# Each stop has the venue type's delivery WINDOW (§2); dropping off outside it is
# a small relationship hit.
extends Node

signal manifest_changed

const DAY_NAMES := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
const TUESDAY := 1
const THURSDAY := 3
const FRIDAY := 4
const TUESDAY_SHARE: float = 0.4          # Tuesday restock; Thursday stocks up for the weekend
const STOP_MINUTES: float = 40.0          # drive + unload + chat, per stop (game minutes)
const LATE_RELATIONSHIP: float = -3.0
const MISSED_RELATIONSHIP: float = -8.0

## Delivery windows by venue type (hours, 24 h): [[start, end], ...]
const WINDOWS := {
	"chain_grocery": [[6, 12]],
	"market":        [[6, 12]],
	"bottle_shop":   [[12, 16]],
	"restaurant":    [[9, 10.5], [14, 16]],
	"dive_bar":      [[9, 10.5], [14, 16]],
	"craft_bar":     [[9, 10.5], [14, 16]],
	"pub":           [[9, 10.5], [14, 16]],
}

## Stops: [{ venue_id, name, borough, type, day (1/3/4), beer, cases, bbl, status, late }]
## status: "pending" (not loaded) · "loaded" (on the truck) · "delivered" · "missed"
var stops: Array = []
## What's on the truck: brand -> { cases, bbl, keg_money_per_bbl, quality, style }
var truck: Dictionary = {}
## This sell week's delivery money + counts (VenueAccounts' Sunday report reads it).
var week_paid: float = 0.0
var week_cases: int = 0
var week_bbl: float = 0.0
var log_lines: Array = []
## The invoice book's red page number: every stop gets the next one when it's
## loaded onto the truck (the first delivery ever is invoice 1).
var next_invoice: int = 1

# ── Manifest generation (nightly, from the end-of-day flow) ──────────────────

## Called every night. Monday/Wednesday build the next day's manifest; Thursday
## rolls leftovers to Friday; Friday marks what's still undelivered as missed.
## Returns { "notes": [String] } for the day report.
func process_day() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return {}
	var dow: int = int(tm.day_of_week())
	var notes: Array = []
	_finish_driver_run(notes)
	_roll_waiting(dow, notes)
	_nh_nightly(dow, notes)
	match dow:
		0:
			_build_manifest(TUESDAY)
			notes.append(_manifest_note(TUESDAY))
		2:
			_build_manifest(THURSDAY)
			notes.append(_manifest_note(THURSDAY))
		3:
			var rolled := 0
			for s in stops:
				if s["status"] in ["pending", "loaded"] and int(s["day"]) <= THURSDAY and not is_nh(s):
					s["day"] = FRIDAY
					rolled += 1
			if rolled > 0:
				notes.append("%d delivery stop(s) rolled to Friday — last chance before the weekend." % rolled)
		4:
			var va = get_node_or_null("/root/VenueAccounts")
			for s in stops:
				if s["status"] in ["pending", "loaded"] and not is_nh(s) and not s.get("waited", false):
					s["status"] = "missed"
					if va and va.venues.has(s["venue_id"]):
						var v: Dictionary = va.venues[s["venue_id"]]
						v["relationship"] = clampf(float(v["relationship"]) + MISSED_RELATIONSHIP, 0.0, 100.0)
					notes.append("Missed delivery: %s never got its %s." % [s["name"], s["beer"]])
	manifest_changed.emit()
	return { "notes": notes.filter(func(n): return str(n) != "") }

## Size each active account's order for this run from its weekly need and pace.
func _build_manifest(day: int) -> void:
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return
	if day == TUESDAY:
		stops = stops.filter(func(s): return s["status"] in ["pending", "loaded"])   # a fresh week
		week_paid = 0.0
		week_cases = 0
		week_bbl = 0.0
		log_lines.clear()
	else:
		# Thursday tops every venue up to the whole week, so a Tuesday stop that never
		# went out is folded into it (no duplicate stop, no missed-delivery hit).
		stops = stops.filter(func(s): return is_nh(s) or not (s["status"] in ["pending", "loaded"] and (int(s["day"]) < day or s.get("waited", false))))
	for id in va.venues:
		var v: Dictionary = va.venues[id]
		if not va.is_active(v):
			continue
		var need: Dictionary = va.weekly_need(v)
		if day == TUESDAY:
			v["week_need"] = need
			v["week_delivered_cases"] = 0
			v["week_delivered_bbl"] = 0.0
		# Beer only sells over the weekend, so a run tops the venue up to this run's
		# share of the week (Tuesday 40%, Thursday all of it) minus what's on hand
		# (last week's leftovers + anything already delivered this week).
		var share: float = TUESDAY_SHARE if day == TUESDAY else 1.0
		var nd: Dictionary = v.get("week_need", need)
		var cases: int = int(ceil(float(nd["cases"]) * share)) - int(v.get("on_hand_cases", 0))
		var bbl: float = float(nd["bbl"]) * share - float(v.get("on_hand_bbl", 0.0))
		# Kegs go out whole: round to half-barrels (a sixtel when that's all it needs).
		bbl = 0.0 if bbl < 0.12 else (VenueAccounts.SIXTEL_BBL if bbl < 0.33 else round(bbl / 0.5) * 0.5)
		cases = maxi(cases, 0)
		if cases <= 0 and bbl <= 0.0:
			continue
		stops.append({ "venue_id": id, "name": v["name"], "borough": v["borough"], "type": v["type"],
			"day": day, "beer": v["beer"], "cases": cases, "bbl": bbl, "status": "pending", "late": false })

func _manifest_note(day: int) -> String:
	var n := 0
	var cases := 0
	var bbl := 0.0
	for s in stops:
		if int(s["day"]) == day and s["status"] == "pending" and not is_nh(s):
			n += 1
			cases += int(s["cases"])
			bbl += float(s["bbl"])
	if n == 0:
		return ""
	return "%s's delivery manifest: %d stop(s), %d cases + %.1f bbl of kegs. Load the truck on the computer (Accounts)." % [
		DAY_NAMES[day], n, cases, bbl]


# ── The Heights 2.0: a DAILY route of standing accounts that GROWS ──────────
# (user 12-11) "deliveries players can do every day, going to different shops and
# restaurants — some weekly, the best customers twice a week" → then "5-6 stops to
# start, and some stores/pubs unlock with more deliveries made — some want brewery
# rep or a brand score, bottle vs can or on draft — and message the player why".
# Six accounts are open on day 1 (the OG's old regulars); the rest open up as you
# make Heights deliveries, build brewery reputation (BreweryReputation.overall) and
# a brand score (your best beer's taproom ★, BeerStats). Each account buys ONE
# package: draft (kegs), cans or bottles. Weekdays 0 = Monday … 5 = Saturday
# (Sunday off). Stops ride in `stops` tagged "map": "nh", so the computer loads them
# onto the same truck and "run without driving" covers them too; drive them in The
# Heights 2.0 (car door) — NhRouteDriver drops them off.
const NH_MAP := "nh"
## Every borough with a daily route. They all work the same way; an account says which it is on ("map", else "nh").
const DAILY_MAPS := {
	"nh": { "name": "The Heights 2.0", "short": "Heights", "borough": "the_heights", "scene": "res://scenes/heights2.tscn" },
	"mm": { "name": "Maple Meadows", "short": "Maple Meadows", "borough": "maple_meadows", "scene": "res://scenes/maple_meadows.tscn" },
}
const NH_BRAND_PALE := "Pale Never Fails"
const NH_BRAND_SAISON := "Saison Tonight"
const SIXTEL := 0.17
## name: { type, days, beer (their favourite), pkg: draft|can|bottle, cases, bbl,
##         start (open on day 1) | need: { deliveries, rep, stars }, pitch (their message) }
const NH_ACCOUNTS := {
	# ── open from day 1 (8 drops a week) ──
	"Campus Pub":            { "type": "pub", "days": [0, 3], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5, "start": true },
	"Main St Market":        { "type": "market", "days": [2, 5], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 3, "bbl": 0.0, "start": true },
	"Olson's Corner Market": { "type": "market", "days": [0], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 3, "bbl": 0.0, "start": true },
	"Single Cell Sharks":    { "type": "dive_bar", "days": [1], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": SIXTEL, "start": true },
	"Mama Rosa's":           { "type": "restaurant", "days": [4], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 2, "bbl": 0.0, "start": true },
	"Stadium Beer Depot":    { "type": "bottle_shop", "days": [5], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 4, "bbl": 0.0, "start": true },
	# ── open up as you go ──
	"Pit Stop BBQ":          { "type": "restaurant", "days": [2], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "deliveries": 4 }, "pitch": "Our smoker crowd keeps asking for that pale from the Campus Pub. A sixtel on draft every Wednesday?" },
	"Circle Market":         { "type": "market", "days": [3], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 3, "bbl": 0.0,
		"need": { "deliveries": 6 }, "pitch": "Church Hill folks want something to take home — bottles on the shelf, Thursdays." },
	"The Tap List":          { "type": "craft_bar", "days": [1, 4], "beer": NH_BRAND_SAISON, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "deliveries": 8, "stars": 3.5 }, "pitch": "We only pour beers people rate. Yours made the cut — a sixtel on draft every Tuesday and Friday." },
	"Rowhouse Kitchen":      { "type": "restaurant", "days": [1], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 2, "bbl": 0.0,
		"need": { "deliveries": 10 }, "pitch": "Cans for the to-go fridge, every Tuesday. The neighbours keep seeing your van." },
	"The Millworks":         { "type": "craft_bar", "days": [3], "beer": NH_BRAND_SAISON, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "rep": 40.0 }, "pitch": "Your brewery's name keeps coming up at the bar. We'll take a guest tap — a sixtel every Thursday." },
	"The Steeple Tavern":    { "type": "pub", "days": [4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 12, "rep": 35.0 }, "pitch": "A proper pub needs a proper house pale. A half-barrel every Friday." },
	"Hill Park Farmers' Market": { "type": "market", "days": [5], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 4, "bbl": 0.0,
		"need": { "deliveries": 14 }, "pitch": "Saturday market regulars want a local beer stall — cans, every Saturday." },
	"The Rooftop":           { "type": "craft_bar", "days": [4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "rep": 45.0, "stars": 4.0 }, "pitch": "Our view deserves a ★4 beer. You've got one — sixtel every Friday." },
	"Rexford Drug":          { "type": "market", "days": [0], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 3, "bbl": 0.0,
		"need": { "deliveries": 16 }, "pitch": "Even the corner drug store wants your cans in the cooler. Mondays." },
	"The Bluffside":         { "type": "restaurant", "days": [2], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 2, "bbl": 0.0,
		"need": { "rep": 50.0 }, "pitch": "White tablecloths, bottled saison — our guests have heard of you. Wednesdays." },
	"Bluffside Stadium Concessions": { "type": "pub", "days": [5], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 20, "rep": 50.0 }, "pitch": "Game days need volume. A half-barrel every Saturday." },
	"The Vault":             { "type": "craft_bar", "days": [3], "beer": NH_BRAND_SAISON, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "stars": 4.5 }, "pitch": "We stock the best beer in town. People rate yours ★4.5 — sixtel every Thursday." },
	"The Warehouse":         { "type": "dive_bar", "days": [0, 3], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 25, "rep": 55.0 }, "pitch": "Our crowd drinks fast. A half-barrel Monday AND Thursday." },
	"Student Union Dock":    { "type": "pub", "days": [1, 4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 30, "rep": 60.0 }, "pitch": "Campus wants its local brewery on draft. Half-barrel every Tuesday and Friday." },
	# ── Maple Meadows: farm days are Tuesday and Friday ──
	"Feed Co-op":            { "map": "mm", "type": "market", "days": [1, 4], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 2, "bbl": 0.0, "start": true },
	"The Loose Gate":        { "map": "mm", "type": "dive_bar", "days": [1], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": SIXTEL, "start": true },
	"The Harvest Stand":     { "map": "mm", "type": "market", "days": [4], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 2, "bbl": 0.0, "start": true },
	"Barn Again Brewing":    { "map": "mm", "type": "craft_bar", "days": [4], "beer": NH_BRAND_SAISON, "pkg": "draft", "cases": 0, "bbl": SIXTEL, "start": true },
	"The Roadhouse":         { "map": "mm", "type": "dive_bar", "days": [1, 4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "deliveries": 5 }, "pitch": "We keep seeing your van slide past. Pull in next time: a sixtel every Tuesday and Friday." },
	"Griddle and Silo":      { "map": "mm", "type": "restaurant", "days": [1], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 2, "bbl": 0.0,
		"need": { "deliveries": 7 }, "pitch": "Pancakes till noon, then people want a beer. Bottles, every Tuesday." },
	"The Hen and Barrel":    { "map": "mm", "type": "pub", "days": [4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 10 }, "pitch": "The hens moved out and the regulars moved in. A half-barrel every Friday." },
	"The Muddy Boot":        { "map": "mm", "type": "dive_bar", "days": [1], "beer": NH_BRAND_PALE, "pkg": "can", "cases": 3, "bbl": 0.0,
		"need": { "deliveries": 13 }, "pitch": "Nobody here owns a clean glass, so cans. Every Tuesday." },
	"Lonely Cloud Brewing Co": { "map": "mm", "type": "craft_bar", "days": [1], "beer": NH_BRAND_SAISON, "pkg": "draft", "cases": 0, "bbl": SIXTEL,
		"need": { "deliveries": 15, "rep": 35.0 }, "pitch": "Otis tried your beer at the Grange and hasn't stopped talking. A guest sixtel every Tuesday." },
	"Sunday Table":          { "map": "mm", "type": "restaurant", "days": [4], "beer": NH_BRAND_SAISON, "pkg": "bottle", "cases": 3, "bbl": 0.0,
		"need": { "deliveries": 17, "stars": 3.5 }, "pitch": "One long table, and your saison goes with everything on it. Bottles, every Friday." },
	"The Crooked Furrow":    { "map": "mm", "type": "pub", "days": [1, 4], "beer": NH_BRAND_PALE, "pkg": "draft", "cases": 0, "bbl": 0.5,
		"need": { "deliveries": 20, "rep": 40.0 }, "pitch": "The porch leans, the beer shouldn't run out. A half-barrel Tuesday AND Friday." },
}
const NH_LATE_REL: float = -2.0
const NH_ON_TIME_REL: float = 1.0
const NH_MISSED_REL: float = -6.0
const NH_STARS_MIN_RATINGS: int = 8    # a brand score needs this many rated pints

signal nh_message(text: String)

## name -> { relationship 0-100, delivered, missed, paid }
var nh_accounts: Dictionary = {}
## name -> day count it opened (the start accounts are open without an entry)
var nh_unlocked: Dictionary = {}
## The route's message log, newest last: [{ day, from, text, read }]
var nh_messages: Array = []
## TimeManager.total_day_count() of the last day whose route was posted.
var nh_last_built: int = -999
## Off only in tests that check the account runs on their own.
var nh_enabled: bool = true

## The daily route being planned, loaded or driven now: a key of DAILY_MAPS. The car door and the driving map set it.
var daily_map: String = NH_MAP

## Is it a stop on one of the daily routes?
static func is_nh(s: Dictionary) -> bool:
	return DAILY_MAPS.has(str(s.get("map", "")))

static func map_of(nm: String) -> String:
	return str(NH_ACCOUNTS.get(nm, {}).get("map", NH_MAP))

## Is it a stop on the daily route in hand?
func on_daily_map(s: Dictionary) -> bool:
	return str(s.get("map", "")) == daily_map

## Is this the count of a borough's own deliveries (nh_requirements)?
static func counts_deliveries(r: Dictionary) -> bool:
	return str(r["what"]).ends_with(" deliveries")

func _nh_account(nm: String) -> Dictionary:
	if not nh_accounts.has(nm):
		nh_accounts[nm] = { "relationship": 70.0, "delivered": 0, "missed": 0, "paid": 0.0 }
	return nh_accounts[nm]

func nh_is_open(nm: String) -> bool:
	return bool(NH_ACCOUNTS.get(nm, {}).get("start", false)) or nh_unlocked.has(nm)

## Open accounts on a weekday, in table order.
func nh_names_on(dow: int, map: String = "") -> Array:
	var out: Array = []
	for nm in NH_ACCOUNTS:
		if map_of(nm) != NH_MAP and OS.has_feature("demo"):     # the friends' demo only has The Heights to drive in
			continue
		if (map == "" or map_of(nm) == map) and nh_is_open(nm) and (NH_ACCOUNTS[nm]["days"] as Array).has(dow):
			out.append(nm)
	return out

## "Mon + Thu" — when an account gets its beer.
static func nh_days_text(nm: String) -> String:
	var parts: Array = []
	for d in NH_ACCOUNTS.get(nm, {}).get("days", []):
		parts.append(str(DAY_NAMES[int(d)]).substr(0, 3))
	return " + ".join(parts)

static func nh_pkg_text(a: Dictionary) -> String:
	match str(a.get("pkg", "draft")):
		"can": return "%d case%s of cans" % [int(a["cases"]), "" if int(a["cases"]) == 1 else "s"]
		"bottle": return "%d case%s of bottles" % [int(a["cases"]), "" if int(a["cases"]) == 1 else "s"]
	return "a half-barrel on draft" if float(a["bbl"]) >= 0.45 else "a sixtel on draft"

# ── unlock progress ──────────────────────────────────────────────────────────

## Drop-offs made so far in one borough (all its accounts).
func nh_total_delivered(map: String = NH_MAP) -> int:
	var n := 0
	for nm in nh_accounts:
		if map_of(nm) == map:
			n += int(nh_accounts[nm].get("delivered", 0))
	return n

func nh_rep() -> float:
	var br = get_node_or_null("/root/BreweryReputation")
	return float(br.overall) if br else 0.0

## Brand score = your best-rated beer's taproom ★ (needs NH_STARS_MIN_RATINGS rated pints).
## Returns [stars, beer].
func nh_brand_score() -> Array:
	var bs = get_node_or_null("/root/BeerStats")
	var best := [0.0, ""]
	if bs == null:
		return best
	for beer in bs.beers:
		var r: Array = bs.taproom_rating(str(beer))
		if int(r[1]) >= NH_STARS_MIN_RATINGS and float(r[0]) > float(best[0]):
			best = [float(r[0]), str(beer)]
	return best

## What an account still needs: [{ what, have, need, ok }].
func nh_requirements(nm: String) -> Array:
	var need: Dictionary = NH_ACCOUNTS.get(nm, {}).get("need", {})
	var out: Array = []
	if need.has("deliveries"):
		var h: int = nh_total_delivered(map_of(nm))
		var what: String = "%s deliveries" % DAILY_MAPS[map_of(nm)]["short"]
		out.append({ "what": what, "have": float(h), "need": float(need["deliveries"]), "ok": h >= int(need["deliveries"]),
			"text": "%d/%d %s" % [mini(h, int(need["deliveries"])), int(need["deliveries"]), what] })
	if need.has("rep"):
		var r: float = nh_rep()
		out.append({ "what": "brewery rep", "have": r, "need": float(need["rep"]), "ok": r >= float(need["rep"]),
			"text": "brewery rep %d/%d" % [int(r), int(need["rep"])] })
	if need.has("stars"):
		var b: Array = nh_brand_score()
		out.append({ "what": "brand score", "have": float(b[0]), "need": float(need["stars"]), "ok": float(b[0]) >= float(need["stars"]),
			"text": "brand score ★%.1f/★%.1f" % [float(b[0]), float(need["stars"])] })
	return out

## Locked accounts and how close each is: [{ name, reqs }].
func nh_prospects(map: String = "") -> Array:
	var out: Array = []
	for nm in NH_ACCOUNTS:
		if map_of(nm) != NH_MAP and OS.has_feature("demo"):
			continue
		if (map == "" or map_of(nm) == map) and not nh_is_open(nm):
			out.append({ "name": nm, "reqs": nh_requirements(nm) })
	return out

## Open every account whose requirements are all met; message the player why.
## Returns the messages sent.
func check_nh_unlocks() -> Array:
	if not nh_enabled:
		return []
	var sent: Array = []
	var tm = get_node_or_null("/root/TimeManager")
	var today_n: int = int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0
	for nm in NH_ACCOUNTS:
		if nh_is_open(nm):
			continue
		var reqs: Array = nh_requirements(nm)
		if reqs.is_empty() or not reqs.all(func(r): return bool(r["ok"])):
			continue
		nh_unlocked[nm] = today_n
		_nh_account(nm)
		var a: Dictionary = NH_ACCOUNTS[nm]
		var why: Array = []
		for r in reqs:
			if counts_deliveries(r):
				why.append("you've made %d %s" % [int(r["have"]), r["what"]])
			match str(r["what"]):
				"brewery rep": why.append("your brewery rep hit %d" % int(r["have"]))
				"brand score": why.append("%s is rated ★%.1f at your taproom" % [str(nh_brand_score()[1]), float(r["have"])])
		var text: String = "📱 New account — %s: \"%s\"  Unlocked because %s. They want %s of %s, every %s (from %s)." % [
			nm, str(a.get("pitch", "")), " and ".join(why), nh_pkg_text(a), _nh_beer_for(nm), nh_days_text(nm),
			"tomorrow" if (a["days"] as Array).has((int(tm.day_of_week()) + 1) % 7 if tm else -1) else "their next day"]
		nh_messages.append({ "day": today_n, "from": nm, "text": text, "read": false })
		sent.append(text)
		nh_message.emit(text)
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("📱 New %s account: %s — %s" % [DAILY_MAPS[map_of(nm)]["short"], nm, " and ".join(why)], 6.0)
	if nh_messages.size() > 40:
		nh_messages = nh_messages.slice(nh_messages.size() - 40)
	if not sent.is_empty():
		manifest_changed.emit()
	return sent

func nh_unread() -> int:
	return nh_messages.filter(func(m): return not bool(m.get("read", false))).size()

func nh_mark_read() -> void:
	for m in nh_messages:
		m["read"] = true

## The beer a stop carries: the account's favourite if you have it in their package,
## else whatever you have the most of in that package (so the route outlives the
## starter beers), else the favourite.
func _nh_beer_for(nm: String) -> String:
	var a: Dictionary = NH_ACCOUNTS.get(nm, {})
	var fav: String = str(a.get("beer", NH_BRAND_PALE))
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null or not va.has_method("stock_detail"):
		return fav
	var stock: Dictionary = va.stock_detail()
	var keys: Array = ["half_kegs", "sixtel_kegs"] if str(a.get("pkg", "draft")) == "draft" else \
		(["bottle_cases"] if str(a.get("pkg")) == "bottle" else ["can_cases"])
	var have := func(beer: String) -> int:
		var e: Dictionary = stock.get(beer, {})
		var n := 0
		for k in keys:
			n += int(e.get(k, 0))
		return n
	if int(have.call(fav)) > 0:
		return fav
	var best := fav
	var best_n := 0
	for beer in stock:
		var n: int = int(have.call(str(beer)))
		if n > best_n:
			best_n = n
			best = str(beer)
	var t: Dictionary = truck.get(fav, {})
	if best_n == 0 and (int(t.get("cases", 0)) > 0 or float(t.get("bbl", 0.0)) > 0.01):
		return fav
	return best

## Post the route for `dow` (a fresh day — yesterday's leftovers were already marked
## missed). `day_count` = the TimeManager day it's for.
func _build_nh_manifest(dow: int, day_count: int) -> void:
	nh_last_built = day_count
	for nm in nh_names_on(dow):
		var dup := false
		for s in stops:
			if is_nh(s) and s["name"] == nm and int(s["day"]) == dow and s["status"] in ["pending", "loaded"]:
				dup = true
				if s.get("waited", false):       # they're still waiting for the last one: one bigger drop
					_add_to_stop(s, NH_ACCOUNTS[nm])
		if dup:
			continue
		_add_nh_stop(nm, dow)

func _add_nh_stop(nm: String, dow: int, extra: bool = false) -> void:
	var a: Dictionary = NH_ACCOUNTS[nm]
	_nh_account(nm)
	stops.append({ "venue_id": "nh:" + nm, "name": nm, "borough": DAILY_MAPS[map_of(nm)]["borough"], "type": str(a["type"]),
		"day": dow, "beer": _nh_beer_for(nm), "cases": int(a["cases"]), "bbl": float(a["bbl"]), "pkg": str(a["pkg"]),
		"status": "pending", "late": false, "map": map_of(nm), "extra": extra })

const EXTRA_STOPS: int = 4

## Nobody in this borough ordered for today: ring round the open accounts for a few extra orders.
## Once a day, and nobody minds if you don't get to them. Returns how many stops were added.
func ask_for_orders(map: String) -> int:
	if not can_ask_for_orders(map):
		return 0
	var names: Array = NH_ACCOUNTS.keys().filter(func(nm): return map_of(nm) == map and nh_is_open(nm)).slice(0, EXTRA_STOPS)
	for nm in names:
		_add_nh_stop(nm, _today(), true)
	manifest_changed.emit()
	return names.size()

func can_ask_for_orders(map: String) -> bool:
	return nh_enabled and not todays_stops().any(func(s): return str(s.get("map", "")) == map)

## Make sure TODAY's route exists (a new game, or a save from before the
## daily route) — the nightly pass posts tomorrow's.
func ensure_nh_today() -> void:
	if not nh_enabled:
		return
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or not tm.has_method("total_day_count"):
		return
	var today_n: int = int(tm.total_day_count())
	if nh_last_built >= today_n:
		return
	_build_nh_manifest(int(tm.day_of_week()), today_n)
	manifest_changed.emit()

## Nightly: today's stops that never got their beer are missed; new accounts may
## open (rep / brand score move at night); post tomorrow's route.
func _nh_nightly(dow: int, notes: Array) -> void:
	if not nh_enabled:
		return
	var missed: Array = []
	for s in stops:
		if is_nh(s) and int(s["day"]) == dow and s["status"] in ["pending", "loaded"]:
			s["status"] = "missed"
			if bool(s.get("extra", false)):          # you asked them, so no hard feelings
				continue
			var acc: Dictionary = _nh_account(str(s["name"]))
			acc["missed"] = int(acc["missed"]) + 1
			acc["relationship"] = clampf(float(acc["relationship"]) + NH_MISSED_REL, 0.0, 100.0)
			missed.append(str(s["name"]))
	if not missed.is_empty():
		notes.append("Daily routes: missed %d drop-off(s) — %s." % [missed.size(), ", ".join(missed)])
	stops = stops.filter(func(s): return not is_nh(s) or s["status"] in ["pending", "loaded"])
	notes.append_array(check_nh_unlocks())
	var tm = get_node_or_null("/root/TimeManager")
	var tomorrow: int = (dow + 1) % 7
	_build_nh_manifest(tomorrow, (int(tm.total_day_count()) + 1) if tm else nh_last_built + 1)
	for map in DAILY_MAPS:
		var n: Array = nh_names_on(tomorrow, map)
		if not n.is_empty():
			notes.append("Tomorrow's %s route: %s. Load the truck on the computer (Accounts), then drive it." % [DAILY_MAPS[map]["name"], ", ".join(n)])

## After a Heights drop-off: the account remembers how it went, and it may open new ones.
func nh_after_delivery(s: Dictionary) -> void:
	if not is_nh(s):
		return
	var acc: Dictionary = _nh_account(str(s["name"]))
	acc["delivered"] = int(acc["delivered"]) + 1
	acc["paid"] = float(acc["paid"]) + float(s.get("paid", 0.0))
	acc["relationship"] = clampf(float(acc["relationship"]) + (NH_LATE_REL if bool(s.get("late", false)) else NH_ON_TIME_REL), 0.0, 100.0)
	check_nh_unlocks()

# ── Queries ──────────────────────────────────────────────────────────────────

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.day_of_week()) if tm else -1

## Stops that go out today (a Tuesday / Thursday / Friday run), any status.
func todays_stops() -> Array:
	ensure_nh_today()
	var d := _today()
	return stops.filter(func(s): return int(s["day"]) == d)

func open_stops_today() -> Array:
	return todays_stops().filter(func(s): return s["status"] in ["pending", "loaded"] and not s.has("driver_at"))

func loaded_stops(borough: String = "") -> Array:
	var d := _today()
	var out: Array = []
	for s in stops:
		if s["status"] == "loaded" and int(s["day"]) == d and not is_nh(s) and not s.has("driver_at") and (borough == "" or s["borough"] == borough):
			out.append(s)
	return out

## Venue names you can drive to in each borough (the drivable district exports).
## The Heights' Mill District + Main Street: the same names VenueAccounts gives them.
func drivable_names(borough: String) -> Array:
	var va = get_node_or_null("/root/VenueAccounts")
	var out: Array = []
	if va == null:
		return out
	var named: Dictionary = VenueAccounts.NAMED.get(borough, {}) if borough == "the_heights" else {}
	for t in named:
		out.append_array(named[t])
	return out

## Today's loaded stops you can drive to in a borough.
func drivable_stops(borough: String) -> Array:
	var names := drivable_names(borough)
	return loaded_stops(borough).filter(func(s): return names.has(s["name"]))

func truck_summary() -> String:
	var parts: Array = []
	for brand in truck:
		var e: Dictionary = truck[brand]
		if int(e["cases"]) > 0 or float(e["bbl"]) > 0.01:
			parts.append("%s: %d cases, %.1f bbl kegs" % [brand, int(e["cases"]), float(e["bbl"])])
	return ", ".join(parts) if not parts.is_empty() else "empty"

func window_text(type: String) -> String:
	var parts: Array = []
	for w in WINDOWS.get(type, []):
		parts.append("%s–%s" % [_clock(float(w[0])), _clock(float(w[1]))])
	return " / ".join(parts)

static func _clock(h: float) -> String:
	var hh: int = int(h)
	var mm: int = int(round((h - hh) * 60.0))
	return "%d:%02d %s" % [((hh + 11) % 12) + 1, mm, "AM" if hh < 12 else "PM"]

func in_window(type: String, hour: float) -> bool:
	for w in WINDOWS.get(type, []):
		if hour >= float(w[0]) and hour <= float(w[1]):
			return true
	return false

# ── Loading (at the brewery: real kegs + case pallets leave stock) ───────────

## Load everything today's open stops need that isn't already on the truck.
## Returns a summary string; short beer simply isn't loaded (that stop will be short).
func load_truck() -> String:
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return "No accounts."
	var need := {}       # brand -> { cases, bbl }
	for s in open_stops_today():
		var n: Dictionary = need.get(s["beer"], { "cases": 0, "bbl": 0.0 })
		n["cases"] = int(n["cases"]) + int(s["cases"])
		n["bbl"] = float(n["bbl"]) + float(s["bbl"])
		if int(s["cases"]) > 0:      # Heights 2.0 accounts want cans OR bottles; account runs take either ("")
			var pk: Dictionary = n.get("pkgs", {})
			var key: String = str(s.get("pkg", "")) if str(s.get("pkg", "")) in ["can", "bottle"] else ""
			pk[key] = int(pk.get(key, 0)) + int(s["cases"])
			n["pkgs"] = pk
		need[s["beer"]] = n
	if need.is_empty():
		return "Nothing to deliver today."
	var stock: Dictionary = va.stock_by_beer()
	var lines: Array = []
	for brand in need:
		var t: Dictionary = _truck_entry(brand)
		var want_cases: int = maxi(0, int(need[brand]["cases"]) - int(t["cases"]))
		var want_bbl: float = maxf(0.0, float(need[brand]["bbl"]) - float(t["bbl"]))
		var pkg := {}
		var got_cases := 0
		if want_cases > 0:
			var pkn: Dictionary = need[brand].get("pkgs", {})
			for p in ["can", "bottle"]:
				var w: int = mini(want_cases - got_cases, maxi(0, int(pkn.get(p, 0)) - int(t.get(p + "_cases", 0))))
				if w > 0:
					got_cases += int(va._take_cases(brand, w, pkg, p))
			if got_cases < want_cases and int(pkn.get("", 0)) > 0:
				got_cases += int(va._take_cases(brand, mini(want_cases - got_cases, int(pkn[""])), pkg))
		var kegs: Dictionary = va._take_kegs(brand, want_bbl) if want_bbl > 0.01 else { "bbl": 0.0, "money": 0.0 }
		var s: Dictionary = stock.get(brand, {})
		t["cases"] = int(t["cases"]) + got_cases
		t["can_cases"] = int(t.get("can_cases", 0)) + int(pkg.get("can", 0))
		t["bottle_cases"] = int(t.get("bottle_cases", 0)) + int(pkg.get("bottle", 0))
		if float(kegs["bbl"]) > 0.0:
			var old_bbl: float = float(t["bbl"])
			t["keg_money_per_bbl"] = (float(t["keg_money_per_bbl"]) * old_bbl + float(kegs["money"])) / (old_bbl + float(kegs["bbl"]))
			t["bbl"] = old_bbl + float(kegs["bbl"])
		if s.has("quality") and float(s["quality"]) > 0.0:
			t["quality"] = float(s["quality"])
			t["style"] = str(s["style"])
		lines.append("%s: %d/%d cases, %.1f/%.1f bbl kegs" % [brand, got_cases, want_cases, float(kegs["bbl"]), want_bbl])
	var cans_left := {}      # brand -> can cases not yet written on an invoice
	for s in open_stops_today():
		s["status"] = "loaded"
		if not s.has("invoice_no"):
			if s.has("pkg"):            # Heights 2.0: the package is on the order
				ensure_invoice(s)
				continue
			var brand: String = str(s["beer"])
			if not cans_left.has(brand):
				cans_left[brand] = int(_truck_entry(brand).get("can_cases", 0))
			var cans: int = mini(int(s["cases"]), int(cans_left[brand]))
			cans_left[brand] = int(cans_left[brand]) - cans
			ensure_invoice(s, cans)
	manifest_changed.emit()
	return "Loaded — " + "; ".join(lines)

func _truck_entry(brand: String) -> Dictionary:
	if not truck.has(brand):
		truck[brand] = { "cases": 0, "bbl": 0.0, "keg_money_per_bbl": VenueAccounts.HALF_KEG_PRICE * 2.0,
			"quality": 0.0, "style": "" }
	return truck[brand]

# ── Delivering ───────────────────────────────────────────────────────────────

## Drop off one loaded stop from the truck. Returns { ok, text }. When the beer rides
## on a real pallet (the drive mode), `max_cases` / `max_bbl` cap it to what actually
## came off the car (-1 = no cap). `at_hour` = when it got there, if that isn't now.
func deliver_stop(index: int, max_cases: int = -1, max_bbl: float = -1.0, at_hour: float = -1.0) -> Dictionary:
	if index < 0 or index >= stops.size():
		return { "ok": false, "text": "No such stop." }
	var s: Dictionary = stops[index]
	if s["status"] != "loaded":
		return { "ok": false, "text": "%s isn't loaded." % s["name"] }
	var va = get_node_or_null("/root/VenueAccounts")
	var v: Dictionary = va.venues.get(s["venue_id"], {}) if va else {}
	var t: Dictionary = _truck_entry(str(s["beer"]))
	var cases: int = mini(int(s["cases"]), int(t["cases"]))
	var bbl: float = minf(float(s["bbl"]), float(t["bbl"]))
	if max_cases >= 0:
		cases = mini(cases, max_cases)
	if max_bbl >= 0.0:
		bbl = minf(bbl, max_bbl)
	if cases == 0 and bbl < 0.01:
		# Nothing of theirs on the truck — the stop stays open (rolls to Friday / goes missed).
		return { "ok": false, "text": "Nothing on the truck for %s — brew/package more %s." % [s["name"], s["beer"]] }
	t["cases"] = int(t["cases"]) - cases
	t["bbl"] = float(t["bbl"]) - bbl
	var cans_out: int = mini(cases, int(t.get("can_cases", 0)))
	t["can_cases"] = int(t.get("can_cases", 0)) - cans_out
	t["bottle_cases"] = maxi(0, int(t.get("bottle_cases", 0)) - (cases - cans_out))
	# Paid at the invoice's unit prices for what actually came off the truck.
	var kegs: Dictionary = keg_split(bbl)
	var money: float = cases * unit_price(s, "case") + int(kegs["half"]) * unit_price(s, "half") \
		+ int(kegs["sixtel"]) * unit_price(s, "sixtel")
	var tm = get_node_or_null("/root/TimeManager")
	var hour: float = at_hour if at_hour >= 0.0 else (float(tm.hour) if tm else 10.0)
	s["late"] = not in_window(str(s["type"]), hour)
	s["status"] = "delivered"
	s["delivered_cases"] = cases
	s["delivered_bbl"] = bbl
	s["paid"] = money
	if not v.is_empty():
		v["on_hand_cases"] = int(v.get("on_hand_cases", 0)) + cases
		v["on_hand_bbl"] = float(v.get("on_hand_bbl", 0.0)) + bbl
		v["week_delivered_cases"] = int(v.get("week_delivered_cases", 0)) + cases
		v["week_delivered_bbl"] = float(v.get("week_delivered_bbl", 0.0)) + bbl
		v["week_paid"] = float(v.get("week_paid", 0.0)) + money
		if s["late"]:
			v["relationship"] = clampf(float(v["relationship"]) + LATE_RELATIONSHIP, 0.0, 100.0)
		if float(t["quality"]) > 0.0:
			v["beer_quality"] = float(t["quality"])
			v["beer_style"] = str(t["style"])
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("add_wholesale") and money > 0.0:
		em.add_wholesale(money)
	week_paid += money
	week_cases += cases
	week_bbl += bbl
	var sd = get_node_or_null("/root/SalesDemand")
	var oz: float = cases * VenueAccounts.CASE_OZ + bbl * VenueAccounts.OZ_PER_BBL
	if sd and oz > 0.0:
		sd.record_pour(str(s["borough"]), str(t["style"]), oz, float(t["quality"]) if float(t["quality"]) > 0.0 else 60.0,
			-1.0, "bars" if VenueAccounts.TYPES[s["type"]]["draft"] else "retail", str(s["beer"]))
	var bstats = get_node_or_null("/root/BeerStats")
	if bstats and oz > 0.0:
		bstats.note_sale(str(s["beer"]), str(s["name"]), str(s["borough"]), oz / VenueAccounts.OZ_PER_BBL)
	var short: bool = cases < int(s["cases"]) or bbl < float(s["bbl"]) - 0.01
	var text := "Delivered to %s: %d cases + %.1f bbl — $%.0f%s%s" % [s["name"], cases, bbl, money,
		" (late)" if s["late"] else "", " — SHORT, truck ran out" if short else ""]
	nh_after_delivery(s)
	var dist = get_node_or_null("/root/DistilleryState")
	if dist:
		text += dist.deliver(s)
	log_lines.append(text)
	manifest_changed.emit()
	return { "ok": true, "text": text, "money": money, "short": short }

## Run today's route without driving: load (if at the brewery), drop off every
## stop, and spend STOP_MINUTES of game time per stop.
func run_route_without_driving() -> Dictionary:
	var load_text := ""
	if not open_stops_today().filter(func(s): return s["status"] == "pending").is_empty():
		load_text = load_truck()
	var done := 0
	var money := 0.0
	for i in stops.size():
		if stops[i]["status"] == "loaded" and int(stops[i]["day"]) == _today() and not stops[i].has("driver_at"):
			var r: Dictionary = deliver_stop(i)
			if bool(r.get("ok", false)):
				done += 1
				money += float(r.get("money", 0.0))
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes") and done > 0:
		tm.spend_minutes(STOP_MINUTES * done)
	return { "stops": done, "money": money, "load": load_text }

## Index in `stops` of a loaded stop for this venue name today (for the drive mode).
func loaded_stop_index_for(name: String) -> int:
	for i in stops.size():
		var s: Dictionary = stops[i]
		if s["status"] == "loaded" and int(s["day"]) == _today() and s["name"] == name and not is_nh(s):
			return i
	return -1

## Week hand-off: VenueAccounts' Sunday report reads and clears the week totals.
func take_week_totals() -> Dictionary:
	var out := { "paid": week_paid, "cases": week_cases, "bbl": week_bbl }
	return out

# ── The morning email: do them, hire a driver, or wait ───────────────────────
# Each morning with orders starts with an email (DeliveryMail): what's wanted, how long
# the round takes, and three answers:
#   deliver them yourself   nothing changes: the car is at the loading dock
#   hire a driver           hire_driver(): costs money, not your time. The beer leaves now and
#                           each stop is dropped off as the clock gets to it (_tick_driver)
#   wait                    wait_with_orders(): the stops roll on, night by night, and new
#                           orders join them. Saturday is the last day
const DRIVE_MPS: float = 15.0             # how fast a round goes, corners and all
const ROAD_FACTOR: float = 1.35           # roads aren't straight lines
const DROP_MINUTES: float = 15.0          # dolly + paperwork + chat (NhRouteDriver.UNLOAD_MINUTES)
const DRIVER_PAY_PER_HOUR: float = 26.0
const DRIVER_MIN_PAY: float = 60.0
const LAST_DAY := 5                       # Saturday

## TimeManager.total_day_count() of the last email you answered.
var mail_answered: int = -999
## What you said: "me" | "driver" | "wait".
var mail_answer: String = ""

func _day_count() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm else 0

func mail_waiting() -> bool:
	return mail_answered != _day_count() and not open_stops_today().is_empty()

func answer_mail(answer: String) -> void:
	mail_answered = _day_count()
	mail_answer = answer
	manifest_changed.emit()

## Where a stop is on its own map (metres), or null when it has no map to drive on.
func stop_spot(s: Dictionary):
	if is_nh(s):
		var info := nh_stop_info(str(s["name"]))
		return info["pos"] if info.has("pos") else null
	return HEIGHTS_MAP_POS.get(str(s["name"]))

## How long a round takes: { game: minutes on the brewery's clock, real: minutes you sit
## and play, at: [game minutes after leaving, one per stop in `order`], order: [stops] }.
## Each borough is its own trip, nearest stop first.
func estimate(list: Array) -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	# the work-day clock: this many game minutes go by for each real second of driving
	var per_sec: float = (TimeManager.TAPROOM_OPEN_MIN - TimeManager.WORK_START_MIN) / TimeManager.WORK_DAY_REAL_SEC * (float(tm.time_scale) if tm else 1.0)
	var trips := {}
	for s in list:
		var key: String = str(s["map"]) if is_nh(s) else str(s["borough"])
		if not trips.has(key):
			trips[key] = []
		trips[key].append(s)
	var clock := 0.0
	var order: Array = []
	var at: Array = []
	for key in trips:
		var left: Array = trips[key].duplicate()
		var here := Vector2.ZERO
		while not left.is_empty():
			var best = left[0]
			var best_d := INF
			for s in left:
				var spot = stop_spot(s)
				var d: float = here.distance_to(spot) if spot != null else INF
				if d < best_d:
					best_d = d
					best = s
			left.erase(best)
			if best_d < INF:
				clock += best_d * ROAD_FACTOR / DRIVE_MPS * per_sec + DROP_MINUTES
				here = stop_spot(best)
			else:
				clock += STOP_MINUTES        # no map for it: the flat rate
			order.append(best)
			at.append(clock)
		clock += here.length() * ROAD_FACTOR / DRIVE_MPS * per_sec        # and home again
	return { "game": clock, "real": (clock - DROP_MINUTES * list.size()) / per_sec / 60.0, "at": at, "order": order }

## "3 h 50 min"
static func time_text(minutes: float) -> String:
	var m: int = int(round(minutes / 5.0)) * 5
	if m < 60:
		return "%d min" % maxi(m, 5)
	return "%d h" % (m / 60) if m % 60 == 0 else "%d h %d min" % [m / 60, m % 60]

func driver_fee(list: Array) -> float:
	return maxf(DRIVER_MIN_PAY, round(float(estimate(list)["game"]) / 60.0 * DRIVER_PAY_PER_HOUR))

## Which of these orders the beer on the truck and in the cold room covers.
func covered(list: Array) -> Array:
	var va = get_node_or_null("/root/VenueAccounts")
	var stock: Dictionary = va.stock_by_beer() if va else {}
	var left := {}
	var out: Array = []
	for s in list:
		var beer: String = str(s["beer"])
		if not left.has(beer):
			var t: Dictionary = truck.get(beer, {})
			var have: Dictionary = stock.get(beer, {})
			left[beer] = [int(t.get("cases", 0)) + int(have.get("cases", 0)), float(t.get("bbl", 0.0)) + float(have.get("kegs_bbl", 0.0))]
		if left[beer][0] >= int(s["cases"]) and left[beer][1] >= float(s["bbl"]) - 0.01:
			left[beer][0] -= int(s["cases"])
			left[beer][1] -= float(s["bbl"])
			out.append(s)
	return out

func _now_minute() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return float(tm.total_day_count()) * 1440.0 + maxf(float(tm.minute_of_day), float(tm.hour) * 60.0) if tm else 0.0

## Someone else does today's round: every order there's beer for. Returns what happened, in
## words; "" = there's no beer, or not enough money.
func hire_driver() -> String:
	var em = get_node_or_null("/root/EconomyManager")
	var list: Array = covered(open_stops_today())
	if em == null or list.is_empty() or not em.spend_money(driver_fee(list)):
		return ""
	load_truck()
	for s in open_stops_today():
		if not list.has(s):
			s["status"] = "pending"      # no beer for these yet: they stay with you
	van_pallets = []                     # anything you had packed goes along with them
	van_loose = {}
	var est: Dictionary = estimate(list)
	var now := _now_minute()
	for i in est["order"].size():
		est["order"][i]["driver_at"] = now + float(est["at"][i])
	answer_mail("driver")
	set_process(true)
	return "The driver has left with %d order%s. Back in about %s." % [list.size(), "" if list.size() == 1 else "s", time_text(est["game"])]

func driver_is_out() -> bool:
	return stops.any(func(s): return s.has("driver_at") and s["status"] == "loaded")

func _ready() -> void:
	set_process(driver_is_out())

func _process(_delta: float) -> void:
	_tick_driver(_now_minute())
	if not driver_is_out():
		set_process(false)

## Drop off every stop the driver has reached by `now`. Returns how many orders got their beer.
func _tick_driver(now: float, could_not: Array = []) -> int:
	var done := 0
	for i in stops.size():
		var s: Dictionary = stops[i]
		if s["status"] != "loaded" or not s.has("driver_at") or float(s["driver_at"]) > now:
			continue
		var at: float = fposmod(float(s["driver_at"]), 1440.0) / 60.0
		var r: Dictionary = deliver_stop(i, -1, -1.0, at)
		if bool(r["ok"]):
			s["delivered_at"] = _clock(at)
			done += 1
		else:
			s.erase("driver_at")           # no beer for them: it's yours to sort out
			could_not.append(str(s["name"]))
			log_lines.append("The driver had nothing for %s." % s["name"])
	var gm = get_node_or_null("/root/GameManager")
	if (done > 0 or not could_not.is_empty()) and not driver_is_out():
		manifest_changed.emit()
		if gm and gm.has_method("show_toast"):
			gm.show_toast("🚚 The driver is back: the round is done." if could_not.is_empty() else "🚚 The driver is back. There was no beer for %s." % ", ".join(could_not), 5.0)
	return done

## You went to bed: the driver finishes the round.
func _finish_driver_run(notes: Array) -> void:
	if not driver_is_out():
		return
	var could_not: Array = []
	var n := _tick_driver(INF, could_not)
	if n > 0:
		notes.append("The hired driver dropped off the last %d order%s." % [n, "" if n == 1 else "s"])
	if not could_not.is_empty():
		notes.append("The driver had no beer for %s." % ", ".join(could_not))

func can_wait() -> bool:
	return _today() < LAST_DAY

## How many more orders the daily routes bring by Saturday.
func orders_still_to_come() -> int:
	var n := 0
	for d in range(_today() + 1, LAST_DAY + 1):
		n += nh_names_on(d).size()
	return n

## Keep today's orders for later in the week. Nobody minds, as long as it's there by Saturday.
func wait_with_orders() -> void:
	for s in open_stops_today():
		s["waited"] = true
	answer_mail("wait")

## Night: whoever said they'd wait moves on a day. After Saturday it's a missed delivery
## (the daily routes' own stops are marked by _nh_nightly).
func _roll_waiting(dow: int, notes: Array) -> void:
	var n := 0
	for s in stops:
		if not s.get("waited", false) or int(s["day"]) != dow or not (s["status"] in ["pending", "loaded"]):
			continue
		if dow < LAST_DAY:
			s["day"] = dow + 1
			n += 1
		elif not is_nh(s):
			s["status"] = "missed"
			var va = get_node_or_null("/root/VenueAccounts")
			if va and va.venues.has(s["venue_id"]):
				var v: Dictionary = va.venues[s["venue_id"]]
				v["relationship"] = clampf(float(v["relationship"]) + MISSED_RELATIONSHIP, 0.0, 100.0)
			notes.append("Missed delivery: %s waited all week for its %s." % [s["name"], s["beer"]])
	if n > 0:
		notes.append("%d order%s still waiting. They need their beer by Saturday." % [n, " is" if n == 1 else "s are"])

## A new order from someone who is still waiting for the last one.
func _add_to_stop(s: Dictionary, a: Dictionary) -> void:
	s["cases"] = int(s["cases"]) + int(a["cases"])
	s["bbl"] = float(s["bbl"]) + float(a["bbl"])
	s["status"] = "pending"
	for k in ["invoice_no", "invoice_lines", "invoice_date"]:       # a new ticket
		s.erase(k)

# ── TEST: a delivery run on any day (computer → Accounts → debug button) ─────

const TEST_ACCOUNTS: int = 5
const TEST_BEER := "Test Pale Ale"

## Make TODAY a delivery day so drop-offs can be tested without waiting for
## Tuesday / Thursday. If no drivable Heights shop is an account yet, the first
## few become accounts. Today's manifest is posted for every active account, the
## truck is loaded from real stock, and whatever stock can't cover is topped up
## with test beer so the route is drivable straight away. Returns a summary.
func post_test_manifest() -> String:
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return "No accounts system."
	var today := _today()
	var stock: Dictionary = va.stock_by_beer()
	var beer: String = TEST_BEER
	for b in stock:
		beer = str(b)
		break
	if beer == TEST_BEER:
		var rl = get_node_or_null("/root/RecipeLibrary")
		if rl and not rl.get_names().is_empty():
			beer = str(rl.get_names()[0])
	# cases only go out for beers in the SKU lineup: put the test beer in it (or use one that is)
	var sku = get_node_or_null("/root/SkuLineup")
	if sku and not bool(sku.claim_for_packaging(beer)["ok"]) and not sku.lineup().is_empty():
		beer = str(sku.lineup()[0])
	var drivable := drivable_names("the_heights")
	var made := 0
	var active_drivable := 0
	for id in va.venues:
		var v: Dictionary = va.venues[id]
		if va.is_active(v) and drivable.has(v["name"]):
			active_drivable += 1
	if active_drivable == 0:
		for id in va.venues:
			var v: Dictionary = va.venues[id]
			if made >= TEST_ACCOUNTS or v["borough"] != "the_heights" or not drivable.has(v["name"]) or v["type"] == "chain_grocery":
				continue
			v["status"] = "on_tap" if VenueAccounts.TYPES[v["type"]]["draft"] else "listed"
			v["beer"] = beer
			v["lines"] = maxi(1, int(v.get("lines", 0)))
			made += 1
	_build_manifest(today)
	for s in stops:
		if int(s["day"]) == today and s["status"] == "pending" and (float(s["bbl"]) <= 0.0 and int(s["cases"]) <= 0):
			s["cases"] = 2
	# top up what real stock can't cover (test beer, as can cases) BEFORE loading, so the invoices match
	var short := {}
	for s in open_stops_today():
		var e: Dictionary = short.get(s["beer"], { "cases": 0, "bbl": 0.0 })
		e["cases"] = int(e["cases"]) + int(s["cases"])
		e["bbl"] = float(e["bbl"]) + float(s["bbl"])
		short[s["beer"]] = e
	var topped: Array = []
	for b in short:
		var t: Dictionary = _truck_entry(str(b))
		var have: Dictionary = stock.get(b, {})
		var add_cases: int = maxi(0, int(short[b]["cases"]) - int(t["cases"]) - int(have.get("cases", 0)))
		var add_bbl: float = maxf(0.0, float(short[b]["bbl"]) - float(t["bbl"]) - float(have.get("kegs_bbl", 0.0)))
		if add_cases > 0 or add_bbl > 0.01:
			t["cases"] = int(t["cases"]) + add_cases
			t["can_cases"] = int(t.get("can_cases", 0)) + add_cases
			t["bbl"] = float(t["bbl"]) + add_bbl
			topped.append("%s +%d cases +%.1f bbl" % [b, add_cases, add_bbl])
	var loaded: String = load_truck()
	manifest_changed.emit()
	var n: int = open_stops_today().size()
	return "TEST run posted for %s: %d stop(s)%s. %s%s" % [DAY_NAMES[today], n,
		(", %d test account(s) opened in The Heights" % made) if made > 0 else "", loaded,
		("  Test beer added: " + ", ".join(topped)) if not topped.is_empty() else ""]

# ── Invoices (the driving invoice book) ──────────────────────────────────────

## Kegs go out whole: a stop's barrels as half-barrels + sixtels.
func keg_split(bbl: float) -> Dictionary:
	var half: int = int(floor((bbl + 0.01) / VenueAccounts.HALF_BBL))
	var rest: float = bbl - half * VenueAccounts.HALF_BBL
	var sixtel: int = int(round(rest / VenueAccounts.SIXTEL_BBL)) if rest > 0.05 else 0
	return { "half": half, "sixtel": sixtel }

## What the venue pays per unit ("case" / "half" / "sixtel"), after its discount.
func unit_price(s: Dictionary, unit: String) -> float:
	var base: float = VenueAccounts.SIXTEL_PRICE
	match unit:
		"case":
			base = VenueAccounts.GROCERY_CASE_PRICE if s["type"] == "chain_grocery" else VenueAccounts.CASE_PRICE
		"half":
			base = VenueAccounts.HALF_KEG_PRICE
	var va = get_node_or_null("/root/VenueAccounts")
	var v: Dictionary = va.venues.get(s["venue_id"], {}) if va else {}
	return base * (VenueAccounts.DISCOUNT_PRICE_MULT if bool(v.get("discount", false)) else 1.0)

## Write the stop's invoice page once: the next red number, today's date, and a
## line per package — `cans` of its cases are can cases, the rest bottles.
func ensure_invoice(s: Dictionary, cans: int = -1) -> void:
	if s.has("invoice_no"):
		return
	s["invoice_no"] = next_invoice
	next_invoice += 1
	var tm = get_node_or_null("/root/TimeManager")
	s["invoice_date"] = "%s %d, Yr %d" % [tm.month_name(), int(tm.day), int(tm.year)] if tm else ""
	var beer: String = str(s["beer"])
	var cases: int = int(s["cases"])
	if s.has("pkg"):                 # Heights 2.0 accounts buy ONE package
		cans = cases if str(s["pkg"]) == "can" else 0
	if cans < 0:
		cans = cases
	var lines: Array = []
	var kegs: Dictionary = keg_split(float(s["bbl"]))
	for row in [[cans, "Cans 24pk", "case", "can_case_full"], [cases - cans, "Bottles 24pk", "case", "bottle_case_full"],
			[int(kegs["half"]), "1/2 bbl keg", "half", "keg_half_full"], [int(kegs["sixtel"]), "1/6 bbl keg", "sixtel", "keg_sixth_full"]]:
		if int(row[0]) <= 0:
			continue
		var unit: float = unit_price(s, str(row[2]))
		lines.append({ "qty": int(row[0]), "desc": "%s – %s" % [row[1], beer], "unit": unit,
			"amount": unit * int(row[0]), "cargo": row[3] })
	s["invoice_lines"] = lines

func invoice_total(s: Dictionary) -> float:
	var t := 0.0
	for l in s.get("invoice_lines", []):
		t += float(l["amount"])
	return t

# ── The van's load + ticket pages (shared by the car in the parking lot and the drive) ──

## Where each drivable Heights shop is, from the campus roundabout (tools/_heights_areas.gd
## prints this from the real district exports — re-run it if the map moves).
const HEIGHTS_AREAS := {
	"The Tap List": "The Heights · Mill District · north",
	"The Rooftop": "The Heights · Mill District · north-east",
	"The Warehouse": "The Heights · Mill District · north-east",
	"The Vault": "The Heights · Main Street · south",
	"The Spark Plug": "The Heights · Mill District · north",
	"The Foundry": "The Heights · Mill District · north",
	"Campus Pub": "The Heights · Main Street · south",
	"The Bluffside": "The Heights · Main Street · south",
	"Extra Life": "The Heights · Mill District · north",
	"The Millworks": "The Heights · Mill District · north",
	"Mama Rosa's": "The Heights · Main Street · south",
	"Pit Stop BBQ": "The Heights · Mill District · north",
	"Main St Market": "The Heights · Main Street · south",
	"Olson's Corner Market": "The Heights · Main Street · south",
	"Rexford Drug": "The Heights · Main Street · south",
	"Stadium Beer Depot": "The Heights · Main Street · south",
	"Circle Market": "The Heights · Union Hill · west",                       # 2026-11 re-layout
	"The Steeple Tavern": "The Heights · Union Hill · south-west",
	"Rowhouse Kitchen": "The Heights · Union Hill · west",
	"Parkside Bakehouse": "The Heights · Union Hill · west",
	"Bluffside Stadium Concessions": "The Heights · Stadium · south",
	"Student Union Dock": "The Heights · Campus · south-east",
	"Campus Farmers' Market": "The Heights · Campus · south",
}

## Each drivable Heights shop's curb in the drive's world xz (metres, the campus
## roundabout at 0,0) — the parking-lot route map pins. Same tool prints it.
const HEIGHTS_MAP_POS := {
	"The Tap List": Vector2(210, -670),
	"The Rooftop": Vector2(340, -474),
	"The Warehouse": Vector2(535, -452),
	"The Vault": Vector2(11, 753),
	"The Spark Plug": Vector2(8, -548),
	"The Foundry": Vector2(-46, -551),
	"Campus Pub": Vector2(8, 551),
	"The Bluffside": Vector2(10, 667),
	"Extra Life": Vector2(14, -544),
	"The Millworks": Vector2(207, -507),
	"Mama Rosa's": Vector2(12, 650),
	"Pit Stop BBQ": Vector2(94, -506),
	"Main St Market": Vector2(13, 722),
	"Olson's Corner Market": Vector2(4, 872),
	"Rexford Drug": Vector2(15, 812),
	"Stadium Beer Depot": Vector2(14, 741),
	"Circle Market": Vector2(-594, 225),
	"The Steeple Tavern": Vector2(-618, 327),
	"Rowhouse Kitchen": Vector2(-749, 307),
	"Parkside Bakehouse": Vector2(-762, 234),
	"Bluffside Stadium Concessions": Vector2(-172, 680),
	"Student Union Dock": Vector2(377, 179),
	"Campus Farmers' Market": Vector2(84, 211),
}

## Today's Heights tickets still to drop off, in ticket order (the route map's stops).
## `nh` = the daily route in hand (`daily_map`) instead of the older campus account run.
func open_book_stops(nh: bool = false) -> Array:
	return todays_book_stops(nh).filter(func(s): return s["status"] == "loaded")

## The stops you can still plan a route for: loaded, or (Heights 2.0) waiting to be loaded.
func plan_stops(nh: bool = false) -> Array:
	return todays_book_stops(nh).filter(func(s): return s["status"] in ["pending", "loaded"])

## The player picked the drop-off order on the route map (`order` = stops from
## plan_stops(), first drop-off first): the open tickets trade their red
## numbers so page 1 is the first stop — the book, the drive's arrow and the
## phone pins all follow invoice order. Planning the route is free (no game time).
func set_route_order(order: Array, nh: bool = false) -> void:
	var open: Array = plan_stops(nh)
	var nos: Array = open.map(func(s): return int(s["invoice_no"]))
	nos.sort()
	var seq: Array = []
	for s in order:
		if open.has(s) and not seq.has(s):
			seq.append(s)
	for s in open:          # anything left out keeps its place after the picked ones
		if not seq.has(s):
			seq.append(s)
	for i in seq.size():
		seq[i]["invoice_no"] = nos[i]
	manifest_changed.emit()

## Heights 2.0 map (heights2.json, loaded once): its stops' spots + areas, and the
## roads the route planner draws.
const NH_MAP_PATH := "res://assets/heights2/heights2.json"
static var _nh_map: Dictionary = {}

static func nh_map_data(map: String = NH_MAP) -> Dictionary:
	if map != NH_MAP:
		return BoroughMap.drive_map(DAILY_MAPS[map]["borough"])
	if _nh_map.is_empty() and FileAccess.file_exists(NH_MAP_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(NH_MAP_PATH))
		if d is Dictionary:
			_nh_map = d
	return _nh_map

## { pos: Vector2 (world xz), area } for a daily-route stop, {} if it isn't on the map.
static func nh_stop_info(nm: String) -> Dictionary:
	for s in nh_map_data(map_of(nm)).get("stops", []):
		if str(s.get("name", "")) == nm:
			return { "pos": Vector2(float(s["pos"][0]), float(s["pos"][1])), "area": str(s.get("area", "")) }
	return {}

## The pallet(s) packed onto the delivery car (PalletStack.to_dict() each) and the
## pieces riding loose in the cab — packed at the car in the parking lot, carried
## into the drive, updated as beer comes off.
var van_pallets: Array = []
var van_loose: Dictionary = {}
## Which car (DeliveryVehicleDatabase index) you do deliveries in — the last one you picked.
var van_vehicle: int = 0

## Your paint jobs: car name -> { paint slot: "#rrggbb", "finish" / "wheel_finish": id }.
## and { "headlight", "underglow": "#rrggbb" } (see car_lights.gd)
## and { "window_shade", "window_shine": id, "window_tint": "#rrggbb" } (see car_windows.gd). Nothing in here = factory look. (Slots: the car's paint_slots; ids: DeliveryVan3D.FINISHES.)
var car_paint: Dictionary = {}

## Upgrades you bought: car name -> { "motor": level, "handling": level } (DeliveryVehicleDatabase.UPGRADES).
var car_upgrades: Dictionary = {}

func upgrade_level(car: String, kind: String) -> int:
	return int(car_upgrades.get(car, {}).get(kind, 0))

## What the next level costs. 0 = it's already at the top.
func upgrade_cost(car: String, kind: String) -> float:
	var level: int = upgrade_level(car, kind)
	return DeliveryVehicleDatabase.UPGRADE_COST[level] if level < DeliveryVehicleDatabase.MAX_UPGRADE else 0.0

## Buy the next level for one car. False = at the top already, or not enough money.
func buy_upgrade(car: String, kind: String) -> bool:
	var cost: float = upgrade_cost(car, kind)
	var em = get_node_or_null("/root/EconomyManager")
	if cost <= 0.0 or em == null or not em.spend_money(cost):
		return false
	if not car_upgrades.has(car):
		car_upgrades[car] = {}
	car_upgrades[car][kind] = upgrade_level(car, kind) + 1
	return true

## The cars you own, by name. You start with the first one in the database; the rest are
## bought at the garage. Paint and upgrades are kept per car, so they stay with it.
signal cars_changed                       # bought, painted or swapped: the yard parks them again
var owned_cars: Array = [DeliveryVehicleDatabase.STARTER]

func owns_car(car: String) -> bool:
	return owned_cars.has(car)

## Buy a car. False = it's yours already, or there isn't enough money.
func buy_car(car: String) -> bool:
	var em = get_node_or_null("/root/EconomyManager")
	if owns_car(car) or DeliveryVehicleDatabase.find(car) == null or em == null \
			or not em.spend_money(DeliveryVehicleDatabase.price_of(car)):
		return false
	owned_cars.append(car)
	return true

## The car at `i` in the database if it's yours, else `instead`.
func owned_index(i: int, instead: int) -> int:
	var v = DeliveryVehicleDatabase.at(i)
	return i if v != null and owns_car(v.display_name) else instead

## Saves from before the garage: you keep the car you drive and any you painted or upgraded.
func _cars_from_old_save() -> Array:
	var out: Array = [DeliveryVehicleDatabase.STARTER]
	var v = DeliveryVehicleDatabase.at(van_vehicle)
	for car in ([v.display_name] if v != null else []) + car_paint.keys() + car_upgrades.keys():
		var known = DeliveryVehicleDatabase.find(str(car))
		if known != null and not out.has(known.display_name):
			out.append(known.display_name)
	return out

## Switch delivery cars. If the new one carries fewer pallets than are packed, the beer on
## the extra pallets rides loose, ready to be packed again (nothing is lost).
func set_van_vehicle(i: int) -> void:
	var fleet: Array = DeliveryVehicleDatabase.all_types()
	van_vehicle = clampi(i, 0, fleet.size() - 1)
	while van_pallets.size() > fleet[van_vehicle].pallet_slots:
		var ps := PalletStack.new()
		ps.from_dict(van_pallets.pop_back())
		for it in ps.items:
			if not van_loose.has(it.brand_id):
				van_loose[it.brand_id] = {}
			van_loose[it.brand_id][it.cargo_var] = int(van_loose[it.brand_id].get(it.cargo_var, 0)) + 1

## Today's Heights stops you can drive to (loaded or delivered), in ticket order.
func todays_book_stops(nh: bool = false) -> Array:
	var names: Array = drivable_names("the_heights")
	var out: Array = []
	for s in todays_stops():
		var mine: bool = on_daily_map(s) if nh else (s["borough"] == "the_heights" and not is_nh(s) and names.has(s["name"]))
		# Heights 2.0 tickets show from the morning (pending too), so you can read the day before loading
		if mine and s["status"] != "delivered" and s.has("driver_at"):
			continue                     # out with the hired driver
		if mine and s["status"] in (["pending", "loaded", "delivered"] if nh else ["loaded", "delivered"]):
			ensure_invoice(s)
			out.append(s)
	out.sort_custom(func(a, b): return int(a["invoice_no"]) < int(b["invoice_no"]))
	return out

## What today's open Heights tickets need, capped by what's on the truck:
## { beer: { cargo_var: n } } — the pieces that go on the pallet.
func pieces_for_today(nh: bool = false) -> Dictionary:
	var want := {}
	for s in todays_book_stops(nh):
		if s["status"] != "loaded":
			continue
		var beer: String = str(s["beer"])
		if not want.has(beer):
			want[beer] = {}
		for l in s.get("invoice_lines", []):
			var cv: String = line_cargo(l)
			want[beer][cv] = int(want[beer].get(cv, 0)) + int(l["qty"])
	var out := {}
	for beer in want:
		var t: Dictionary = truck.get(beer, {})
		var kegs: Dictionary = keg_split(float(t.get("bbl", 0.0)))
		var cans: int = int(t.get("can_cases", 0))
		var bottles: int = int(t.get("bottle_cases", 0))
		cans += maxi(0, int(t.get("cases", 0)) - cans - bottles)     # older loads didn't track the package
		var have := { "can_case_full": cans, "bottle_case_full": bottles,
			"keg_half_full": int(kegs["half"]), "keg_sixth_full": int(kegs["sixtel"]) }
		for cv in want[beer]:
			var n: int = mini(int(want[beer][cv]), int(have.get(cv, 0)))
			if n > 0:
				if not out.has(beer):
					out[beer] = {}
				out[beer][cv] = n
	return out

# ── Packing at the car door from the cold room (user 12-14) ──────────────────
# The packer offers EVERY beer in the cold room; pieces only leave stock when the
# pallet is strapped down (pull_for_pallet). Each ticket lists what it needs, and
# its beer can be swapped for another you have in the same package.

## Seen the step-by-step "how to load the pallet" guide (shows once on its own).
var pack_tutorial_seen: bool = false

## Today's open tickets for the packer's order list, in ticket order:
## [{ stop, no, name, beer, need: { cargo_var: n } }].
func order_tickets(nh: bool = false) -> Array:
	var out: Array = []
	for s in todays_book_stops(nh):
		if not (s["status"] in ["pending", "loaded"]):
			continue
		var need := {}
		for l in s.get("invoice_lines", []):
			var cv: String = line_cargo(l)
			need[cv] = int(need.get(cv, 0)) + int(l["qty"])
		out.append({ "stop": s, "no": int(s.get("invoice_no", 0)), "name": str(s["name"]),
			"beer": str(s["beer"]), "need": need })
	return out

## Fill a ticket with a different beer (same packages, same prices).
func set_stop_beer(s: Dictionary, beer: String) -> void:
	var old: String = str(s["beer"])
	if beer == "" or beer == old:
		return
	s["beer"] = beer
	for l in s.get("invoice_lines", []):
		l["desc"] = str(l.get("desc", "")).replace("– " + old, "– " + beer)
	manifest_changed.emit()

## Pieces packed onto the car leave the cold room (live brewery or its saved
## snapshot) and ride on the truck: { beer: { cargo_var: n } }. Returns what was
## really taken, same shape.
func pull_for_pallet(pieces: Dictionary) -> Dictionary:
	var va = get_node_or_null("/root/VenueAccounts")
	var got := {}
	if va == null:
		return got
	for beer in pieces:
		var t: Dictionary = _truck_entry(str(beer))
		var g := {}
		for cv in pieces[beer]:
			var n: int = int(pieces[beer][cv])
			if n <= 0:
				continue
			var took := 0
			match str(cv):
				"can_case_full", "bottle_case_full":
					var pkg: String = "can" if cv == "can_case_full" else "bottle"
					took = int(va._take_cases(str(beer), n, {}, pkg))
					t["cases"] = int(t["cases"]) + took
					t[pkg + "_cases"] = int(t.get(pkg + "_cases", 0)) + took
				"keg_half_full", "keg_sixth_full":
					var r: Dictionary = va.take_keg_units(str(beer), cv == "keg_half_full", n)
					took = int(r["n"])
					if took > 0:
						var old_bbl: float = float(t["bbl"])
						t["keg_money_per_bbl"] = (float(t["keg_money_per_bbl"]) * old_bbl + float(r["money"])) / (old_bbl + float(r["bbl"]))
						t["bbl"] = old_bbl + float(r["bbl"])
						if float(r["quality"]) > 0.0:
							t["quality"] = float(r["quality"])
						if str(r["style"]) != "":
							t["style"] = str(r["style"])
			if took > 0:
				g[cv] = took
		if not g.is_empty():
			got[beer] = g
	if _truck_quality_missing(got):
		var sb: Dictionary = va.stock_by_beer()
		for beer in got:
			var t: Dictionary = _truck_entry(str(beer))
			if float(t["quality"]) <= 0.0 and sb.has(beer):
				t["quality"] = float(sb[beer].get("quality", 0.0))
				t["style"] = str(sb[beer].get("style", ""))
	manifest_changed.emit()
	return got

func _truck_quality_missing(got: Dictionary) -> bool:
	for beer in got:
		if float(_truck_entry(str(beer))["quality"]) <= 0.0:
			return true
	return false

## The pallet is strapped down: today's tickets are on the truck (their invoices written).
func mark_loaded(nh: bool = false) -> void:
	for s in todays_book_stops(nh):
		if s["status"] == "pending":
			s["status"] = "loaded"
			ensure_invoice(s)
	manifest_changed.emit()

static func line_cargo(l: Dictionary) -> String:
	if l.has("cargo"):
		return str(l["cargo"])
	var d: String = str(l.get("desc", ""))
	if d.begins_with("Bottles"):
		return "bottle_case_full"
	if d.begins_with("1/2"):
		return "keg_half_full"
	if d.begins_with("1/6"):
		return "keg_sixth_full"
	return "can_case_full"

## One invoice-book page for a stop (InvoicePage.set_invoice). `area` overrides
## where-it-is (the drive computes it live; the parking lot uses HEIGHTS_AREAS).
func invoice_page(s: Dictionary, area: String = "") -> Dictionary:
	var gm = get_node_or_null("/root/GameManager")
	var delivered: bool = s["status"] == "delivered"
	return {
		"no": int(s.get("invoice_no", 0)), "date": str(s.get("invoice_date", "")),
		"from": str(gm.brewery_name) if gm and gm.get("brewery_name") else "Liquid Bliss",
		"to": str(s["name"]), "area": area if area != "" else ((DAILY_MAPS[map_of(str(s["name"]))]["name"] + " · " + str(nh_stop_info(str(s["name"])).get("area", ""))) if is_nh(s) else str(HEIGHTS_AREAS.get(s["name"], "The Heights"))),
		"lines": s.get("invoice_lines", []),
		"notes": "%s — drop off %s" % [VenueAccounts.TYPES[s["type"]]["label"], window_short(str(s["type"]))],
		"delivered": delivered, "name": str(s["name"]),
		"stamp": ("Paid $%s · %s%s" % [InvoicePage._commas(int(round(float(s.get("paid", 0.0))))),
			str(s.get("delivered_at", "")), "  (LATE)" if bool(s.get("late", false)) else ""]) if delivered else "",
	}

## "9–10:30a or 2–4p" — the delivery windows the way you'd scribble them.
func window_short(type: String) -> String:
	var parts: Array = []
	for w in WINDOWS.get(type, []):
		parts.append("%s–%s" % [_hour_short(float(w[0]), false), _hour_short(float(w[1]), true)])
	return " or ".join(parts)

static func _hour_short(h: float, suffix: bool) -> String:
	var hh: int = int(h)
	var mm: int = int(round((h - hh) * 60.0))
	var s: String = str(((hh + 11) % 12) + 1) + (":%02d" % mm if mm > 0 else "")
	return s + ("a" if hh < 12 else "p") if suffix else s

# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "stops": stops.duplicate(true), "truck": truck.duplicate(true), "week_paid": week_paid,
		"week_cases": week_cases, "week_bbl": week_bbl, "log_lines": log_lines.duplicate(),
		"next_invoice": next_invoice, "van_pallets": van_pallets.duplicate(true), "van_loose": van_loose.duplicate(true), "van_vehicle": van_vehicle, "car_paint": car_paint.duplicate(true),
		"car_upgrades": car_upgrades.duplicate(true), "owned_cars": owned_cars.duplicate(),
		"mail_answered": mail_answered, "mail_answer": mail_answer,
		"nh_accounts": nh_accounts.duplicate(true), "nh_last_built": nh_last_built,
		"nh_unlocked": nh_unlocked.duplicate(true), "nh_messages": nh_messages.duplicate(true),
		"pack_tutorial_seen": pack_tutorial_seen }

func load_save_data(data: Dictionary) -> void:
	stops = data.get("stops", []).duplicate(true)
	truck = data.get("truck", {}).duplicate(true)
	week_paid = float(data.get("week_paid", 0.0))
	week_cases = int(data.get("week_cases", 0))
	week_bbl = float(data.get("week_bbl", 0.0))
	log_lines = data.get("log_lines", []).duplicate()
	next_invoice = int(data.get("next_invoice", 1))
	van_pallets = (data.get("van_pallets", []) as Array).duplicate(true)
	van_loose = (data.get("van_loose", {}) as Dictionary).duplicate(true)
	van_vehicle = int(data.get("van_vehicle", 0))
	car_paint = (data.get("car_paint", {}) as Dictionary).duplicate(true)
	car_upgrades = (data.get("car_upgrades", {}) as Dictionary).duplicate(true)
	owned_cars = (data["owned_cars"] as Array).duplicate() if data.has("owned_cars") else _cars_from_old_save()
	mail_answered = int(data.get("mail_answered", -999))
	mail_answer = str(data.get("mail_answer", ""))
	set_process(driver_is_out())
	nh_accounts = (data.get("nh_accounts", {}) as Dictionary).duplicate(true)
	nh_last_built = int(data.get("nh_last_built", -999))
	nh_unlocked = (data.get("nh_unlocked", {}) as Dictionary).duplicate(true)
	nh_messages = (data.get("nh_messages", []) as Array).duplicate(true)
	pack_tutorial_seen = bool(data.get("pack_tutorial_seen", false))
