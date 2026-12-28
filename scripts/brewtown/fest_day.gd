# fest_day.gd — autoload FestDay: the player's day AT a FEST held at an NPC
# brewery (user design 12-15). Hosting your own fest is a different design.
#
#   1. Arrive (car → "🍺 <Fest> at <host>"; only on the fest's day, host ≠ you).
#   Everything happens on the grounds outside the host brewery (FestGrounds): walk
#   up to a tent, the judges, the stage or anyone in the crowd. Talking to the
#   crowd or do what each place offers.
#   2. TOUR (free): the host walks you round, then you ask 1–3 questions
#      (stranger 1 / acquaintance 2 / friend+ 3; non-council hosts 2) about the
#      fest's style, a technical tip, or anything else.
#   3. The fest, for as long as you like (sample, taste-off, watch the judges, talk,
#      buy a round …). Done early? Fast-forward to the awards (skip_to_awards).
#   4. AWARDS at 5 PM (AWARDS_MIN). Not ready? The clock waits until you are. (Or leave, and
#      hear tonight.) Gold / silver / bronze, your place of 20 — the race FestHosts
#      runs; the night pass skips a fest the ceremony already decided.
#
# Nothing done today changes TODAY's medal (your entry is already judged).
# What you learn pays off NEXT year: "prep" points per fest, applied to your
# entry at the next running of that fest (cap PREP_CAP).
#
# BUZZ: tasters are small — 0–8 clear (≈2 beers), 9–16 tipsy (notes show
# ranges), 17+ drunk (talks can go wrong, can't drive home). Resets overnight.
extends Node

signal changed

const FH := preload("res://scripts/brewtown/fest_hosts.gd")
const BR := preload("res://scripts/progression/brewer_relations.gd")
const LS := preload("res://scripts/progression/learning_system.gd")
const VA := preload("res://scripts/sales/venue_accounts.gd")

const AWARDS_MIN := 1020.0         # 5 PM: awards time. The clock waits here while you're at a fest, so you still have your evening
const SKIP_SEC := 4.0              # fast-forwarding to it takes this long
const BUZZ_TIPSY := 9
const BUZZ_DRUNK := 17
const PREP_CAP := 3.0
const ROUND_COST := 60.0
const BOTTLE_COST := 45.0
const RIDE_COST := 35.0
const LESSON_FEE := 150.0          # non-council hosts teach for a fee
const SNEAK_CATCH := 0.30
const ATTENDEES := 8               # other brewers pouring at the fest besides the host
const ROUND_TABLE := 5             # a round covers the host + 4 more
const FEEDBACK_N := 5              # ask this many drinkers about your beer → something for the notebook
const MAX_FANS := 5                # people you can win over for the brewery per fest

## How often an action can be done per fest (not listed = as often as you like).
const LIMIT := {
	"watch_judges": 1, "sneak": 1, "bottles": 1, "poach": 1, "lesson": 1, "help_bar": 1, "collab": 1,
	"trade:yeast": 1, "trade:bottles": 3, "round": 3, "work_tent": 3, "pitch": 5,
}
## The contests can be played all day, but only the first few teach you anything.
const PAYS := {"quiz": 5, "pour": 3}

# ── Persisted ────────────────────────────────────────────────────────────────
var notebook: Array = []        # [{year, fest, kind, text}] — the Fest Notebook
var prep: Dictionary = {}       # fest → {year, pts}: bonus for the NEXT running
var barred: Dictionary = {}     # brewery → year you're refused the tour
var hosting_log: Dictionary = {"key": "", "done": []}   # what you did as host, on day `key`, and at which "spot"
var host_spot := ""            # where you like to hold it (FestVenues spot id)
var results: Dictionary = {}    # fest → how your beer did last time (see record_result)
var beer_notes: Dictionary = {} # beer → what judges and drinkers said [{who, role, score, text, fix, fest, year}]
var shown_key := ""             # the fest whose awards you've watched ("fest|year"): the night doesn't show them again
var bottles: Array = []         # fest-only bottles you bought [{brewery, beer, year}]

# ── Today (not saved: save only happens in your own brewery) ──────────────────
var active := false
var fest := ""
var host := ""
var year := 0
var day_key := ""
var buzz := 0
var tour_done := false
var questions_left := 0
var asked: Array = []
var attendees: Array = []       # brewery names present (host first)
var did: Dictionary = {}        # "action" / "action:brewery" → times done today
var ceremony: Dictionary = {}   # result once run
var called := false             # they've called everyone for the awards (5 PM)
var field: Array = []           # how every entry really stands today (FestHosts.forecast)
var booth := {"poured": 0, "liked": 0}   # your tent
var feedback: Dictionary = {}   # guest id → what they said about your beer
var fans: Dictionary = {}       # guest id → true: coming to visit your brewery
var _mine = null                # your entry, looked up once

func reset() -> void:
	notebook = []
	prep = {}
	barred = {}
	bottles = []
	results = {}
	beer_notes = {}
	hosting_log = {"key": "", "done": []}
	host_spot = ""
	_clear_today()

func _clear_today() -> void:
	active = false
	fest = ""
	host = ""
	day_key = ""
	buzz = 0
	tour_done = false
	questions_left = 0
	asked = []
	attendees = []
	did = {}
	ceremony = {}
	called = false
	field = []
	booth = {"poured": 0, "liked": 0}
	feedback = {}
	fans = {}
	_mine = null

# ── Time ─────────────────────────────────────────────────────────────────────

func _tm():
	return get_node_or_null("/root/TimeManager")

func _today_key() -> String:
	var tm = _tm()
	if tm == null:
		return ""
	return "%d-%d-%d" % [int(tm.year), int(tm.month), int(tm.day)]

func _cur_year() -> int:
	var tm = _tm()
	return int(tm.year) if tm else 1

## A new day wipes yesterday's visit and buzz.
func _roll_day() -> void:
	var k := _today_key()
	if day_key != "" and day_key != k:
		_clear_today()

## Today's fest at an NPC host: { fest, host } or {} (no fest / you host it).
func todays_fest() -> Dictionary:
	var t := _fest_and_host()
	return {} if t.is_empty() or t["host"] == FH.PLAYER else t

## Today's fest when YOU host it: { fest, host } or {}.
func hosted_today() -> Dictionary:
	var t := _fest_and_host()
	return t if not t.is_empty() and t["host"] == FH.PLAYER else {}

func _fest_and_host() -> Dictionary:
	var tm = _tm()
	if tm == null:
		return {}
	var f = CupsFestsDatabase.fest_on(int(tm.month), int(tm.day))
	if f == null:
		return {}
	var fh = get_node_or_null("/root/FestHosts")
	var h: String = fh.host_of(f.event_name) if fh else ""
	# Already judged today (awards ran)? The host has moved to next year's
	# winner — today's fest is still at the brewery that held it.
	var lr: Dictionary = fh.last_result.get(f.event_name, {}) if fh else {}
	if not lr.is_empty() and int(lr.get("year", -1)) == int(tm.year) and lr.has("held_at"):
		h = str(lr["held_at"])
	if h == "":
		return {}
	return {"fest": str(f.event_name), "host": h}

func is_visiting(brewery: String) -> bool:
	_roll_day()
	return active and host == brewery

# ── Arrival + tour ───────────────────────────────────────────────────────────

## Start (or resume) today's visit. Returns false if there's no NPC-hosted fest.
func start_visit() -> bool:
	return _start(todays_fest())

## The same, on the day it's at YOUR brewery.
func start_hosting() -> bool:
	if hosted_today().is_empty():
		return false
	if not set_up_today():                         # tents go up now: they stay where they are all day
		hosting_log = {"key": _today_key(), "done": [], "spot": hosting_spot()["id"]}
	_start(hosted_today())
	tour_done = true
	return true

func set_up_today() -> bool:
	return hosting_log["key"] == _today_key()

## The FestVenues spot today's festival is at (or will be, until you set it up).
func hosting_spot() -> Dictionary:
	if set_up_today():
		var id := str(hosting_log.get("spot", FestVenues.MAIN + "/lot"))      # (older saves: always the lot)
		return {"id": id, "place": id.get_slice("/", 0), "kind": id.get_slice("/", 1)}
	return FestVenues.pick(host_spot)

## Choose where to hold it. False once it's set up, or if there's no room there.
func choose_spot(id: String) -> bool:
	if set_up_today() or FestVenues.spot(id).is_empty():
		return false
	host_spot = id
	changed.emit()
	return true

## Your taproom is full of tents today: no tables, no regulars.
func in_your_taproom() -> bool:
	return not hosted_today().is_empty() and hosting_spot()["kind"] == "taproom"

func _start(t: Dictionary) -> bool:
	_roll_day()
	if t.is_empty():
		return false
	if active and fest == t["fest"]:
		return true      # back again the same day: keep what you did, buzz, notes
	_clear_today()
	active = true
	fest = t["fest"]
	host = t["host"]
	year = _cur_year()
	day_key = _today_key()
	questions_left = 0 if host == FH.PLAYER else question_allowance(host)
	attendees = _pick_attendees()
	field = _fh().forecast(fest)
	changed.emit()
	return true

func is_barred(brewery: String) -> bool:
	return int(barred.get(brewery, -1)) == _cur_year()

## How many tour questions the host will take.
func question_allowance(brewery: String) -> int:
	if is_barred(brewery):
		return 0
	if not NpcBreweryCatalog.is_council(brewery):
		return 2
	var rel = get_node_or_null("/root/BrewerRelations")
	if rel == null:
		return 2
	var t: int = rel.get_tier(NpcBreweryCatalog.brewer_of(brewery))
	if t >= BR.Tier.FRIEND:
		return 3
	if t >= BR.Tier.NEUTRAL:
		return 2 if t >= BR.Tier.WARM else 1
	return 1

## The host + ATTENDEES other breweries (seeded per fest/year: the same crowd
## if you leave and come back).
func _pick_attendees() -> Array:
	var others: Array = []
	for b in NpcBreweryCatalog.open_breweries():
		if str(b["name"]) != host:
			others.append(str(b["name"]))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|crowd" % [fest, year])
	for i in range(others.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = others[i]
		others[i] = others[j]
		others[j] = tmp
	if host == FH.PLAYER:
		return others.slice(0, FestVenues.rivals(str(hosting_spot()["kind"])))
	var out: Array = [host]
	var month: int = int(get_node("/root/TimeManager").month)
	var indoors := FestGrounds.venue_for(host_entry(), month) == "hall"       # less room inside
	out.append_array(others.slice(0, FestGrounds.HALL_RIVALS if indoors else ATTENDEES))
	return out

func host_entry() -> Dictionary:
	return HomeBrewery.entry() if host == FH.PLAYER else NpcBreweryCatalog.by_name(host)

## The host's name as people say it ("player" is only the save-file name).
func host_name() -> String:
	return HomeBrewery.brewery_name() if host == FH.PLAYER else host

# ── Hosting ──────────────────────────────────────────────────────────────────
# Hosting always pays the full 5 good Saturdays. Looking after people adds up to
# HOST_BONUS_MAX on top: nothing you skip ever costs you.

const HOST_BONUS_MAX := 0.25
const HOST_POINTS := {"speech": 10, "pour": 10, "welcome": 3, "chore": 7}     # 10 + 10 + 8 × 3 + 8 × 7 = 100
const HOST_MOODS := [[90, "One for the history books!"], [65, "Buzzing"], [40, "Cheerful"], [15, "Warming up"], [0, "Just opened"]]
const CHORES := ["keg", "judges", "food", "band", "table", "hat", "gate", "warm"]

func hosting() -> bool:
	return active and host == FH.PLAYER

func host_did(id: String) -> bool:
	return hosting_log["key"] == _today_key() and id in hosting_log["done"]

## Do a host's job once ("speech", "pour", "welcome:<brewery>", "chore:<kind>").
func host_do(id: String) -> bool:
	if not hosting() or host_did(id) or not ceremony.is_empty():
		return false
	hosting_log["done"].append(id)
	if id.begins_with("welcome:"):
		_standing(id.trim_prefix("welcome:"), 1.0)
	changed.emit()
	return true

func host_score() -> int:
	if hosting_log["key"] != _today_key():
		return 0
	var n := 0
	for id in hosting_log["done"]:
		n += int(HOST_POINTS.get(str(id).get_slice(":", 0), 0))
	return mini(n, 100)

func host_mood() -> String:
	for m in HOST_MOODS:
		if host_score() >= m[0]:
			return m[1]
	return ""

## Extra share of the hosting money you've earned today (0 … HOST_BONUS_MAX).
func host_bonus() -> float:
	return HOST_BONUS_MAX * host_score() / 100.0

func _top_family(b: Dictionary) -> String:
	var aff: Dictionary = b.get("aff", {})
	var best := "other"
	var bv := -99.0
	for k in aff:
		if float(aff[k]) > bv:
			bv = float(aff[k])
			best = str(k)
	return best

## The beer the host's tips are about: what they entered in THIS fest (Ron makes
## IPAs too, but at the Irish FEST he talks stout).
func tip_style() -> String:
	var st := str(_row(host).get("style", ""))
	if st == "":
		var styles: Array = FH.fest_styles(fest)
		st = str(styles[0]) if not styles.is_empty() else ""
	return st

## The tour patter: three lines from the host about their place.
func tour_lines() -> Array:
	var e := host_entry()
	if e.is_empty():
		return []
	var lay := {"side": "the brewhouse runs straight into the taproom", "glass_front": "the whole brewery sits behind the glass",
		"glass_box": "the brewery's a glass box in the middle of the room", "window": "it's mostly brewery — the bar's a window on it"}
	return [
		"\"Welcome to %s. %d BBL brewhouse — %s.\"" % [e["name"], int(e["bh"]), lay.get(str(e.get("layout", "side")), "")],
		("\"Every beer here starts with %s. Then we add salts to suit the beer.\"" if SaltTalk.uses_salts(e)
			else "\"Every beer here is %s, straight in. We don't add a thing.\"") % NpcBreweryCatalog.water_name(e),
		"\"%s\"" % str(e.get("blurb", "")),
	]

## Ask a tour question. topic = "style" / "technical" / "other".
## Returns { ok, text }.
func ask(topic: String) -> Dictionary:
	if not active:
		return {"ok": false, "text": "You're not at a fest."}
	if questions_left <= 0:
		return {"ok": false, "text": "No more questions — %s has guests to see to." % _host_first()}
	if topic in asked:
		return {"ok": false, "text": "You already asked about that."}
	var e := host_entry()
	var text := ""
	match topic:
		"style":
			var lines: Array = []
			for g in CupsFestsDatabase.style_groups(fest, FH.fest_styles(fest)):
				var sts: Array = (g["styles"] as Array).map(func(s): return BeerStyleDatabase.get_style(str(s))).filter(func(s): return s != null)
				if sts.is_empty():
					continue
				var st = sts[0]
				if sts.size() > 1:
					lines.append("%s — ABV %.1f–%.1f%%, IBU %d–%d, SRM %d–%d. Bready, caramel malt in balance with the hops." % [g["label"],
						sts.map(func(s): return s.abv_min).min(), sts.map(func(s): return s.abv_max).max(), sts.map(func(s): return s.ibu_min).min(),
						sts.map(func(s): return s.ibu_max).max(), sts.map(func(s): return s.srm_min).min(), sts.map(func(s): return s.srm_max).max()])
					continue
				lines.append("%s — ABV %.1f–%.1f%%, IBU %d–%d, SRM %d–%d. %s" % [st.style_name, st.abv_min, st.abv_max,
					st.ibu_min, st.ibu_max, st.srm_min, st.srm_max, st.flavor_notes])
			text = "\"Here's what the judges look for:\"\n" + "\n".join(lines)
			_note("style", text)
			_add_prep(1.0)
		"technical":
			var tip: Array = StyleTips.for_style(tip_style())
			text = StyleTips.line(tip_style()) + "\n" + SaltTalk.ask(e, tip_style())
			_note("technical", "%s: %s" % [_host_first(), text])
			_practice(str(tip[1]), 1.5)
		"other":
			var greet: Array = e.get("greeting", [])
			text = str(greet[0]) if not greet.is_empty() else str(e.get("blurb", ""))
			var nf: Dictionary = _next_fest_after()
			if not nf.is_empty():
				var fc: Array = _fh().forecast(nf["name"])
				if not fc.is_empty():
					text += "\n\"Between us? Watch %s at the %s.\"" % [fc[0]["brewery"], nf["name"]]
					_note("rumour", "%s is the one to beat at the %s." % [fc[0]["brewery"], nf["name"]])
			_standing(host, 1.0)
		_:
			return {"ok": false, "text": "?"}
	asked.append(topic)
	questions_left -= 1
	changed.emit()
	return {"ok": true, "text": text}

func finish_tour() -> void:
	tour_done = true
	changed.emit()

func _next_fest_after() -> Dictionary:
	var tm = _tm()
	if tm == null:
		return {}
	var d := int(tm.day) + 1
	var m := int(tm.month)
	if d > 28:
		d = 1
		m = m % 13 + 1
	return FH.next_fest(m, d)

func _host_first() -> String:
	var b := NpcBreweryCatalog.brewer_of(host)
	return b.split(" ")[0] if b != "" else "The host"

# ── Buzz ─────────────────────────────────────────────────────────────────────

func buzz_state() -> String:
	if buzz >= BUZZ_DRUNK:
		return "drunk"
	if buzz >= BUZZ_TIPSY:
		return "tipsy"
	return "clear"

func is_drunk() -> bool:
	_roll_day()
	return buzz >= BUZZ_DRUNK

func can_drive() -> bool:
	return not is_drunk()

## A score as you'd read it at this buzz: exact, ±3 or ±6.
func _read(score: float) -> String:
	match buzz_state():
		"clear": return "%.0f" % score
		"tipsy": return "%.0f–%.0f" % [score - 3.0, score + 3.0]
	return "%.0f–%.0f (everything tastes great)" % [score - 6.0, score + 6.0]

# ── Actions ──────────────────────────────────────────────────────────────────

## Why you can't do it right now ("" = go ahead). There's no daily limit: stay as long
## as you like, and start the awards when you're ready.
func can_do(action: String) -> String:
	if not active:
		return "You're not at a fest."
	if not ceremony.is_empty():
		return "The awards are done — the fest is winding down."
	if not tour_done:
		return "Finish the tour first."
	if LIMIT.has(action) and times(action) >= int(LIMIT[action]):
		return "done for today"
	return ""

## How often you've done this today (key = action, or "action:brewery").
func times(key: String) -> int:
	return int(did.get(key, 0))

## Count it. True the first time (or the first `PAYS` times): only then does it teach you
## something or win anyone over, so a long day is more to enjoy, not points to grind.
func _count(key: String) -> bool:
	did[key] = times(key) + 1
	return did[key] <= int(PAYS.get(key, 1))

func _fail(why: String) -> Dictionary:
	return {"ok": false, "text": why}

func _done(text: String) -> Dictionary:
	changed.emit()
	return {"ok": true, "text": text}

func _row(brewery: String) -> Dictionary:
	for r in _fh().forecast(fest):
		if str(r["brewery"]) == brewery:
			return r
	return {}

## Drink a taster of one brewery's entry.
func sample(brewery: String) -> Dictionary:
	var why := can_do("sample")
	if why != "":
		return _fail(why)
	var r := _row(brewery)
	if r.is_empty():
		return _fail("They didn't enter.")
	var fresh := _count("sample:" + brewery)
	var read := _read(float(r["est"]))
	buzz += 1
	var w := float(r.get("water_adj", 0.0))
	var wtxt := " Their water suits it." if w > 0.0 else (" Their water fights it." if w < 0.0 else "")
	if SourFinish.applies(str(r["style"])):
		if float(r.get("sour_adj", 0.0)) >= 4.0:
			wtxt += " The sourness is just right." if SourBeer.is_sour_style(str(r["style"])) else " The barrel is just right."
	elif (r.get("salts", {}) as Dictionary).is_empty():
		wtxt += " Plain water, no salts."
	elif float(r.get("salt_adj", 0.0)) >= 4.0:
		wtxt += " They've got the salts just right."
	var text := "%s's %s — about %s.%s" % [brewery, r["style"], read, wtxt]
	if fresh:
		_note("taste", text)
		_practice("palate", 0.5)
	return _done(text)

## Side by side with your own entry: their score range + weak spot.
func taste_off(brewery: String) -> Dictionary:
	var why := can_do("taste_off")
	if why != "":
		return _fail(why)
	var r := _row(brewery)
	if r.is_empty():
		return _fail("They didn't enter.")
	var fresh := _count("taste_off:" + brewery)
	var read := _read(float(r["est"]))
	buzz += 2
	var weak := _weak_spoke(brewery)
	var text := "Side by side: %s's %s reads %s. Weak spot: %s. You'll remember that next year." % [
		brewery, r["style"], read, weak]
	if fresh:
		_note("taste-off", text)
		_add_prep(0.5)
		_practice("palate", 1.0)
	return _done(text)

func _weak_spoke(brewery: String) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d|weak" % [brewery, fest, year])
	var sp: String = FlavorRadar.SPOKE_ORDER[rng.randi_range(0, FlavorRadar.SPOKE_ORDER.size() - 1)]
	var how := "too much" if rng.randf() < 0.5 else "not enough"
	return "%s (%s)" % [FlavorRadar.SPOKE_LABEL.get(sp, sp), how]

## This year's panel: 2 spokes rewarded, 1 punished (seeded per fest/year).
func judge_palate(f: String, y: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|panel" % [f, y])
	var spokes: Array = FlavorRadar.SPOKE_ORDER.duplicate()
	for i in range(spokes.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = spokes[i]
		spokes[i] = spokes[j]
		spokes[j] = tmp
	return {"likes": [spokes[0], spokes[1]], "hates": spokes[2]}

func watch_judges() -> Dictionary:
	var why := can_do("watch_judges")
	if why != "":
		return _fail(why)
	_count("watch_judges")
	var p := judge_palate(fest, year)
	var L := FlavorRadar.SPOKE_LABEL
	var text := "The panel lights up at %s and %s — and marks down anything heavy on %s." % [
		L.get(p["likes"][0], ""), L.get(p["likes"][1], ""), L.get(p["hates"], "")]
	_note("judges", text)
	_add_prep(1.5)
	return _done(text)

## Talk to a brewer at the fest. Gift = hand them one of your fest bottles.
func talk(brewery: String, gift := false) -> Dictionary:
	var why := can_do("talk")
	if why != "":
		return _fail(why)
	if not brewery in attendees:
		return _fail("They're not here today.")
	var fresh := _count("talk:" + brewery)
	var who := NpcBreweryCatalog.brewer_of(brewery)
	var first := who.split(" ")[0]
	if is_drunk() and _roll("talk|%s|%d" % [brewery, times("talk:" + brewery)]) < 0.4:
		_standing(brewery, -3.0)
		return _done("You tell %s their beer is \"fine, honestly, for what it is.\" It does not land." % first)
	var delta := 2.0 if fresh else 0.0          # catching up again is just nice
	var extra := ""
	if gift and not bottles.is_empty():
		var b: Dictionary = bottles.pop_back()
		delta += 3.0
		extra = " You hand over the %s from %s — that goes down well." % [b.get("beer", "bottle"), b.get("brewery", "")]
	if NpcBreweryCatalog.is_council(brewery):
		_standing(brewery, delta)
		return _done("You and %s talk shop for a while.%s" % [first, extra])
	var fc: Array = _fh().forecast(fest)
	var tip := ""
	if fc.size() > 1:
		tip = " %s reckons %s is the dark horse today." % [first, fc[1]["brewery"]]
	if fresh:
		_note("rumour", tip.strip_edges())
	return _done("You talk with %s from %s.%s%s" % [first, brewery, tip, extra])

func buy_round() -> Dictionary:
	var why := can_do("round")
	if why != "":
		return _fail(why)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.spend_money(ROUND_COST):
		return _fail("A round is $%d." % int(ROUND_COST))
	_count("round")
	buzz += 1
	var n := 0
	for b in attendees.slice(0, ROUND_TABLE):
		if NpcBreweryCatalog.is_council(b):
			_standing(b, 2.0)
			n += 1
	return _done("You buy the table a round ($%d). %d brewer%s warm to you." % [int(ROUND_COST), n, "" if n == 1 else "s"])

func help_bar() -> Dictionary:
	var why := can_do("help_bar")
	if why != "":
		return _fail(why)
	_count("help_bar")
	if NpcBreweryCatalog.is_council(host):
		_standing(host, 5.0)
	else:
		var br = get_node_or_null("/root/BreweryReputation")
		if br:
			br.boost(1.0)
	return _done("You jump behind %s's bar for the rush. %s won't forget it." % [host, _host_first()])

func lesson() -> Dictionary:
	var why := can_do("lesson")
	if why != "":
		return _fail(why)
	var tip: Array = StyleTips.for_style(tip_style())
	var skill := str(tip[1])
	if NpcBreweryCatalog.is_council(host):
		var rel = get_node_or_null("/root/BrewerRelations")
		if rel and rel.get_tier(NpcBreweryCatalog.brewer_of(host)) < BR.Tier.FRIEND:
			return _fail("%s only teaches friends." % _host_first())
	else:
		var em = get_node_or_null("/root/EconomyManager")
		if em == null or not em.spend_money(LESSON_FEE):
			return _fail("%s teaches for $%d." % [_host_first(), int(LESSON_FEE)])
	_count("lesson")
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		ls.grant(skill, 4.0)
	var disp := skill
	if ls and LS.SKILLS.has(skill):
		disp = str(LS.SKILLS[skill]["display"])
	_note("lesson", "%s: %s" % [_host_first(), StyleTips.line(tip_style())])
	return _done("%s walks you through it at the kettle. %s improves." % [_host_first(), disp])

## Open a collaboration — the screen does the rest (caller opens BrewersScreen).
func collab_check() -> String:
	var why := can_do("collab")
	if why != "":
		return why
	if not NpcBreweryCatalog.is_council(host):
		return "%s doesn't do collabs." % host
	var cs = get_node_or_null("/root/CollaborationState")
	if cs == null or not cs.can_collab(NpcBreweryCatalog.brewer_of(host)):
		return "%s isn't ready to collab with you yet." % _host_first()
	return ""

func spend_collab() -> void:
	_count("collab")
	changed.emit()

func pitch_rep() -> Dictionary:
	var why := can_do("pitch")
	if why != "":
		return _fail(why)
	_count("pitch")
	var va = get_node_or_null("/root/VenueAccounts")
	var bor := str(host_entry().get("borough", "")).to_lower().replace("the ", "the_").replace(" ", "_")
	if va == null or not bor in VA.BOROUGHS:
		return _done("The reps here are all from out of town. You hand out a few cards.")
	var pool: Array = []
	for v in va.venues_in(bor):
		if not va.is_active(v):
			pool.append(v)
	if pool.is_empty():
		return _done("You already pour at every spot in %s." % bor.capitalize())
	var v: Dictionary = pool[int(_roll("pitch|%d" % times("pitch")) * pool.size()) % pool.size()]
	var rep := float(va._rep()) if va.has_method("_rep") else 30.0
	if _roll("pitchok|%s" % v["name"]) < 0.40 + rep / 250.0:
		v["relationship"] = float(v.get("relationship", 0.0)) + 15.0
		v["cooldown_until"] = 0
		va.accounts_changed.emit()
		_note("lead", "%s's buyer will take a meeting." % v["name"])
		return _done("The buyer from %s likes what they hear — pitch them from your computer." % v["name"])
	return _done("The buyer from %s takes your card. Maybe." % v["name"])

## Trade: their house yeast (council: warm+; others: always), or a bottle swap.
func trade(kind: String) -> Dictionary:
	var why := can_do("trade:" + kind)
	if why != "":
		return _fail(why)
	if kind == "yeast":
		if NpcBreweryCatalog.is_council(host):
			var rel = get_node_or_null("/root/BrewerRelations")
			if rel and rel.get_tier(NpcBreweryCatalog.brewer_of(host)) < BR.Tier.WARM:
				return _fail("%s doesn't share yeast with strangers." % _host_first())
		var fam := _yeast_family_for(_top_family(host_entry()))
		var ys: Array = YeastDatabase.get_yeasts_for_family(fam)
		var yi = get_node_or_null("/root/YeastInventory")
		if ys.is_empty() or yi == null:
			return _fail("No yeast to spare today.")
		_count("trade:yeast")
		var b := YeastBatch.new()
		b.yeast_name = str(ys[0].display_name)
		b.yeast_family = fam
		b.generation = 3
		b.viability = 0.92
		b.cell_count_billions = 900.0
		b.harvest_method = YeastBatch.HarvestMethod.VESSEL
		var tm = _tm()
		b.harvest_game_day = tm.total_day_count() if tm else 0
		yi.add_batch(b)
		_note("trade", "%s's house yeast (%s)." % [host, b.yeast_name])
		return _done("%s fills a keg of %s slurry for you — pitch it within two days." % [_host_first(), b.yeast_name])
	_count("trade:bottles")
	bottles.append({"brewery": host, "beer": "house %s" % _best_style(host), "year": year})
	return _done("You swap bottles with %s — theirs goes in your collection." % _host_first())

func _yeast_family_for(fam: String) -> int:
	var YF = BeerStyleDatabase.YeastFamily
	match fam:
		"hoppy": return YF.PACIFIC_HOP
		"crisp": return YF.OLD_COUNTRY
		"dark": return YF.PUB_CLASSIC
		"strong": return YF.ABBEY_GOLD
		"farmhouse": return YF.ABBEY_GOLD
		"sour": return YF.BAVARIAN_WHEAT
	return YF.COPPER_RIDGE

func _best_style(brewery: String) -> String:
	var r := _row(brewery)
	return str(r.get("style", "beer"))

func buy_bottles() -> Dictionary:
	var why := can_do("bottles")
	if why != "":
		return _fail(why)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.spend_money(BOTTLE_COST):
		return _fail("The fest release is $%d." % int(BOTTLE_COST))
	_count("bottles")
	var beer := "%s %s (%s %d)" % [host.split(" ")[0], _best_style(host), fest, year]
	bottles.append({"brewery": host, "beer": beer, "year": year})
	return _done("You buy the fest-only bottle: %s. A good gift, or one for the cellar." % beer)

func poach() -> Dictionary:
	var why := can_do("poach")
	if why != "":
		return _fail(why)
	var sr = get_node_or_null("/root/StaffRoster")
	if sr == null:
		return _fail("No one's looking to move.")
	if sr.all_employees().size() >= sr.max_staff():
		return _fail("You don't have room on your staff.")
	var e = sr.generate_candidate(-1, hash("%s|%s|%d|poach" % [host, fest, year]) & 0x7fffffff)
	if e == null:
		return _fail("They decide to stay.")
	# You poach one of their BREWERS — a working pro, not a casual.
	e.role = Employee.Role.BREWER
	e.tier = maxi(int(e.tier), Employee.Tier.JOURNEYMAN)
	if not sr.hire(e):
		return _fail("They decide to stay.")
	_count("poach")
	_standing(host, -8.0)
	# Someone who jumps ship once is far likelier to go off and found their own.
	var bo = get_node_or_null("/root/BreweryOpenings")
	if bo and bo.has_method("note_poached"):
		bo.note_poached(str(e.id), str(e.employee_name), host)
	return _done("%s quits %s to join you. %s is not happy about it.\n(Someone who jumps ship once may do it again — to open their own place.)" % [
		e.employee_name, host, _host_first()])

## Sneak into the host's cellar: recipe card or caught.
func sneak() -> Dictionary:
	var why := can_do("sneak")
	if why != "":
		return _fail(why)
	_count("sneak")
	if _roll("sneak|%s|%d" % [host, year]) < SNEAK_CATCH:
		_standing(host, -15.0)
		barred[host] = year + 1
		return _done("%s catches you behind the tanks. \"Out.\" You won't get a tour here next year." % _host_first())
	var e := host_entry()
	var st = BeerStyleDatabase.get_style(_best_style(host))
	var spec := ""
	if st:
		spec = " IBU %d–%d, SRM %d–%d." % [st.ibu_min, st.ibu_max, st.srm_min, st.srm_max]
	var text := "Their recipe card: %s on %s.%s Taped next to it: their fermentation schedule." % [
		_best_style(host), NpcBreweryCatalog.water_name(e), spec]
	_note("recipe card", text)
	_add_prep(1.0)
	return _done(text)

## Pouring contest: score 0..1 from the minigame (caller runs it after can_do).
func pour_result(score: float) -> Dictionary:
	var why := can_do("pour")
	if why != "":
		return _fail(why)
	var fresh := _count("pour")
	if score >= 0.75:
		var br = get_node_or_null("/root/BreweryReputation")
		if br and fresh:
			br.boost(1.0)
		if fresh:
			_standing(host, 1.0)
		return _done("Perfect pour — the crowd cheers. (%d%%)" % int(score * 100.0))
	return _done("Too much foam. Next time. (%d%%)" % int(score * 100.0))

## Blind style challenge: a question { notes, choices[4], answer }.
func quiz_question() -> Dictionary:
	var all: Array = BeerStyleDatabase.all_styles()
	if all.size() < 4:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|quiz|%d" % [fest, year, times("quiz")])
	var picks: Array = []
	while picks.size() < 4:
		var s = all[rng.randi_range(0, all.size() - 1)]
		if not s in picks and str(s.flavor_notes) != "":
			picks.append(s)
	var ans = picks[0]
	var choices: Array = []
	for p in picks:
		choices.append(str(p.style_name))
	choices.sort()
	return {"notes": "SRM %d–%d · IBU %d–%d · %s" % [ans.srm_min, ans.srm_max, ans.ibu_min, ans.ibu_max, ans.flavor_notes],
		"choices": choices, "answer": str(ans.style_name)}

func quiz_result(correct: bool) -> Dictionary:
	var why := can_do("quiz")
	if why != "":
		return _fail(why)
	var fresh := _count("quiz")
	buzz += 1
	if fresh:
		_practice("palate", 2.0 if correct else 0.5)
	return _done(("Correct — your palate sharpens." if fresh else "Correct! You're on form today.") if correct else "Wrong. The table laughs, kindly.")

func eat_water() -> Dictionary:
	var why := can_do("water")
	if why != "":
		return _fail(why)
	buzz = maxi(0, buzz - 2)
	return _done("A pretzel and a pint of water. You feel steadier.")

## Leaving drunk: pay for a ride home (the van stays parked till tomorrow).
func pay_ride() -> bool:
	var em = get_node_or_null("/root/EconomyManager")
	return em != null and em.spend_money(RIDE_COST)

# ── Your tent + the crowd ─────────────────────────────────────────────────────

## The beer you entered today, with what people can taste in it (see beer_info), or {} if
## you brought none.
func my_entry() -> Dictionary:
	if _mine != null:
		return _mine
	var ft = get_node_or_null("/root/FlagshipTracker")
	var e: Dictionary = ft.fest_entry(FH.fest_styles(fest)) if ft and fest != "" else {}
	_mine = beer_info(e)
	return _mine

## An entry as drinkers and judges meet it: { brand, style, quality (the drinkers' score),
## ibu, srm, abv, body, profile, water, salts, flaws, age, sour }.
func beer_info(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var e := {"brand": str(entry["brand"]), "style": str(entry["style"]), "quality": float(entry.get("crowd", entry["quality"])),
		"ibu": 0.0, "srm": 0.0, "abv": 0.0, "body": -1.0, "profile": {},
		"water": str(entry.get("water", "")), "water_ppm": float(entry.get("water_ppm", -1.0)), "salts": entry.get("salts", {}), "flaws": entry.get("flaws", {}), "age": str(entry.get("age", "")), "sour": str(entry.get("sour", ""))}
	var bl = get_node_or_null("/root/BrewLog")
	for b in (bl.all_brews if bl else []):
		if str(b.get("beer_name", "")) == e["brand"]:      # the latest batch
			e["ibu"] = float(b.get("ibus", 0.0))
			e["srm"] = float(b.get("srm", 0.0))
			e["abv"] = float(b.get("target_abv", 0.0))
	var rl = get_node_or_null("/root/RecipeLibrary")
	var rec: Dictionary = rl.find_by_name(e["brand"]) if rl else {}
	if e["ibu"] <= 0.0:
		e["ibu"] = float(rec.get("target_ibu", 0.0))
	if rec.get("flavor_profile") is Dictionary:
		e["profile"] = rec["flavor_profile"]
		e["body"] = float(rec.get("flavor_body", -1.0))
	return e

func row_of(brewery: String) -> Dictionary:
	for r in field:
		if str(r["brewery"]) == brewery:
			return r
	return {}

## A guest just got a glass of your beer.
func note_pour(_guest_id: int, score: float) -> void:
	booth["poured"] += 1
	if score >= 7.0:
		booth["liked"] += 1

## Pour at your own tent for the rush.
func work_tent() -> Dictionary:
	if my_entry().is_empty():
		return _fail("You didn't bring a beer.")
	var why := can_do("work_tent")
	if why != "":
		return _fail(why)
	_count("work_tent")
	host_do("pour")
	var br = get_node_or_null("/root/BreweryReputation")
	if br:
		br.boost(1.0)
	return _done("You roll up your sleeves and pour. People love meeting the brewer, and a line forms.")

## Talk to someone in the crowd (free). topic: "beer" / "change" / "best" / "visit".
func ask_guest(guest: Dictionary, topic: String) -> String:
	var mine := my_entry()
	var id := int(guest["id"])
	match topic:
		"beer", "change":
			var line := FestTalk.opinion(guest, mine) if topic == "beer" else FestTalk.advice(guest, mine)
			var first := not feedback.has(id)
			feedback[id] = str(feedback.get(id, "")) + " " + line
			if topic == "change":
				_note("the crowd", "%s on your %s: %s" % [guest["name"], mine["brand"], line])
				_keep_notes(mine["brand"], [{"who": guest["name"], "role": "drinker", "score": roundf(FestTalk.rate(guest, mine) * 10.0),
					"text": line, "fix": FestTalk.advice_note(guest, mine)["fix"]}], fest, year)
			if first and feedback.size() == FEEDBACK_N:
				_add_prep(0.5)
				_practice("palate", 1.0)
				line += "\n📓 That's %d drinkers asked. You know what this crowd likes now (+0.5 for next year)." % FEEDBACK_N
			changed.emit()
			return line
		"best":
			return FestTalk.favourite(guest, field, mine)
		"visit":
			if fans.size() >= MAX_FANS or fans.has(id):
				return "\"Sure, I'll look you up!\""
			fans[id] = true
			var br = get_node_or_null("/root/BreweryReputation")
			if br:
				br.boost(0.2)
			return "\"A taproom? I'm there. I'll bring friends!\"  (word gets around: reputation up a little)"
	return ""

# ── Awards ───────────────────────────────────────────────────────────────────

## Before 5 PM, with the awards still to come.
func awards_ahead() -> bool:
	var tm = _tm()
	return active and ceremony.is_empty() and tm != null and tm.minute_of_day < AWARDS_MIN - 0.5

## Run the judging now (if the night pass hasn't) and return the podium:
## { medals:[[place, name, score]...3], place, field_n, winner, you_score }.
func run_ceremony() -> Dictionary:
	if not active:
		return {}
	if not ceremony.is_empty():
		return ceremony
	var notes: Array = []
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.has_method("run_fest_now"):
		ft.run_fest_now(notes)
	var lr: Dictionary = _fh().last_result.get(fest, {})
	if lr.is_empty() or int(lr.get("year", -1)) != year:
		return {}
	var rows: Array = []
	for r in lr.get("field", []):
		rows.append([str(r["brewery"]), float(r["score"])])
	var pq := float(lr.get("player_q", -1.0))
	if pq >= 0.0:
		rows.append(["You", pq])
	rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	var medals: Array = []
	for i in mini(3, rows.size()):
		medals.append([i + 1, rows[i][0], rows[i][1]])
	var medal := ""
	if ft and pq >= 0.0:
		medal = str(ft.medal_for_place(int(lr.get("place", 0))))
	ceremony = {"medals": medals, "place": int(lr.get("place", 0)), "field_n": int(lr.get("field_n", rows.size())),
		"winner": str(lr.get("winner", "")), "you_score": pq, "notes": notes,
		"your_medal": medal, "fest_winner": pq >= 0.0 and int(lr.get("place", 0)) == 1}
	shown_key = "%s|%d" % [fest, year]
	changed.emit()
	return ceremony

# ── What everyone thought of your beer ───────────────────────────────────────

const NOTES_PER_BEER := 24

## The judging is in (from FlagshipTracker, whether you were there or not): the judges'
## three scores and notes, the drinkers' score, and where each puts you in the field.
func record_result(f: String, y: int, entry: Dictionary, report: Array) -> void:
	var lr: Dictionary = _fh().last_result.get(f, {}) if _fh() else {}
	if lr.is_empty() or int(lr.get("year", -1)) != y or entry.is_empty():
		return
	var beer := beer_info(entry)
	var official := float(lr["player_q"])
	var crowd := FestJudges.crowd_score(beer, f, y)
	var rows: Array = [{"name": "You", "score": official, "crowd": crowd}]
	for r in lr["field"]:
		rows.append({"name": str(r["brewery"]), "score": float(r["score"]), "crowd": FestJudges.rival_crowd(str(r["brewery"]), float(r["score"]), f, y)})
	rows.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	var place := int(lr["place"])
	rows.erase(rows.filter(func(r): return r["name"] == "You")[0])
	rows.insert(place - 1, {"name": "You", "score": official, "crowd": crowd})      # the official place settles a tie
	var judges := FestJudges.judge(beer, official, f, y, judge_palate(f, y))
	var drinkers := FestJudges.crowd_notes(beer, f, y)
	results[f] = {"year": y, "brand": beer["brand"], "style": beer["style"], "score": official, "place": place, "crowd": crowd,
		"crowd_place": 1 + rows.filter(func(r): return float(r["crowd"]) > crowd).size(), "rows": rows, "judges": judges, "drinkers": drinkers}
	_keep_notes(beer["brand"], judges + drinkers, f, y)
	report.append("   Drinkers gave your %s %.1f: %s of %d with the crowd." % [beer["brand"], crowd, FH.ordinal(int(results[f]["crowd_place"])), rows.size()])
	for j in judges:
		report.append("   Judge %s (%.1f): %s" % [j["who"], float(j["score"]), j["text"]])
	changed.emit()

## This year's result at a fest, {} if you had no beer in it.
func result_for(f: String, y: int) -> Dictionary:
	var r: Dictionary = results.get(f, {})
	return r if not r.is_empty() and int(r["year"]) == y else {}

func _keep_notes(brand: String, list: Array, f: String, y: int) -> void:
	var have: Array = beer_notes.get(brand, [])
	for n in list:
		if have.any(func(o): return o["who"] == n["who"] and o["text"] == n["text"] and o["fest"] == f and int(o["year"]) == y):
			continue
		have.append({"who": n["who"], "role": n["role"], "score": n["score"], "text": n["text"], "fix": n["fix"], "fest": f, "year": y})
	beer_notes[brand] = have.slice(-NOTES_PER_BEER)

## Everything judges and drinkers said about one beer, from its latest fest.
func notes_on(brand: String) -> Array:
	var all: Array = beer_notes.get(brand, [])
	if all.is_empty():
		return []
	var last: Dictionary = all[-1]
	return all.filter(func(n): return n["fest"] == last["fest"] and int(n["year"]) == int(last["year"]))

# ── Prep for next year (FlagshipTracker reads this) ──────────────────────────

func _add_prep(pts: float) -> void:
	var p: Dictionary = prep.get(fest, {"year": year, "pts": 0.0})
	if int(p["year"]) != year:
		p = {"year": year, "pts": 0.0}
	p["pts"] = minf(PREP_CAP, float(p["pts"]) + pts)
	prep[fest] = p

## The bonus for this fest's entry in year y — only prep from an EARLIER year
## counts (today's homework never touches today's medal). Consumed on use.
func take_prep(f: String, y: int) -> float:
	var p: Dictionary = prep.get(f, {})
	if p.is_empty() or int(p["year"]) >= y:
		return 0.0
	prep.erase(f)
	return float(p["pts"])

func prep_for(f: String) -> float:
	return float((prep.get(f, {}) as Dictionary).get("pts", 0.0))

# ── Helpers ──────────────────────────────────────────────────────────────────

func _note(kind: String, text: String) -> void:
	if text == "":
		return
	notebook.append({"year": year, "fest": fest, "kind": kind, "text": text})
	if notebook.size() > 200:
		notebook = notebook.slice(notebook.size() - 200)

func _standing(brewery: String, delta: float) -> void:
	if not NpcBreweryCatalog.is_council(brewery):
		return
	var rel = get_node_or_null("/root/BrewerRelations")
	if rel:
		rel.adjust_standing(NpcBreweryCatalog.brewer_of(brewery), delta)

func _practice(skill: String, amount: float) -> void:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		ls.add_practice(skill, amount)

## Deterministic 0..1 per visit + key (no re-roll by reloading).
func _roll(key: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|%s" % [fest, year, key])
	return rng.randf()

func notes_for(f: String) -> Array:
	return notebook.filter(func(n): return str(n.get("fest", "")) == f)

# ── Save ─────────────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {"notebook": notebook, "prep": prep, "barred": barred, "bottles": bottles, "hosting": hosting_log, "host_spot": host_spot,
		"results": results, "beer_notes": beer_notes}

func load_save_data(data: Dictionary) -> void:
	reset()
	notebook = data.get("notebook", [])
	prep = data.get("prep", {})
	barred = data.get("barred", {})
	bottles = data.get("bottles", [])
	hosting_log = data.get("hosting", {"key": "", "done": []})
	host_spot = str(data.get("host_spot", ""))
	results = data.get("results", {})
	beer_notes = data.get("beer_notes", {})

func _fh():
	return get_node_or_null("/root/FestHosts")
