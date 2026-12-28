# fest_hosts.gd — Autoload singleton ("FestHosts").
#
# WHO HOSTS EACH FEST, and how it changes hands.
#
# Every FEST is held at the brewery whose beer WON it last year. The host can be
# an NPC brewery or the player ("player"). Each year on the fest day the field
# competes: every NPC entrant brews a beer scored as
#
#     rating (their skill at THIS fest) + ingredient boost + small noise
#
# and the player's best qualifying entry (FlagshipTracker) has to BEAT the best
# NPC score. The winner hosts next year.
#
# ── Ingredient influence ──────────────────────────────────────────────────────
# The player can SELL their own farm malt and home-grown hops to any brewery
# (Brewers screen). What a brewery is holding from you replaces its own malt and
# hops in its next fest beer, for the same points as in yours (MALT_QUALITY_PTS):
# 5★ in place of 3★ ≈ +1.9 per ingredient, 1★ ≈ −2.8. A brewery that already buys
# good malt for this fest gains less and loses more. Weighted by what the fest
# leans on (hops for hazy/wet hop, malt for lagers/stouts) and by how much of a
# batch you covered. So: back an underdog with 5★ malt, or quietly undercut
# a rival with 1★ sacks (they notice — standing drops).
extends Node

signal hosts_changed

const PLAYER := "player"

## Last year's winners (= this year's hosts) at the start of a new game.
const SEED_HOSTS := {
	"Big FEST":             "Lonely Cloud Brewing Co",
	"Sweetheart Sour FEST": "Dangerous and Irresponsible",
	"Irish FEST":           "Multiple of Sins",
	"Pale FEST":            "Neon Bee Brewing",
	"Lager FEST":           "Some Last Name Brewing",
	"Kölsch FEST":           "Local Twist Brewing",
	"Hazy FEST":            "Neon Bee Brewing",
	"Harvest FEST":         "Odd Chirping Brewing",
	"Wet Hop FEST":         "Lonely Cloud Brewing Co",
	"OktoFEST":             "Local Twist Brewing",
	"Pumpkin FEST":         "Single Cell Sharks",
	"Czech FEST":           "Science Beyond Its Limit Brewery",
	"Xmas FEST":            "Moon Lit Path Brewery",
}

## The beer that won last year (flavour text for the seeded hosts).
const SEED_BEERS := {
	"Big FEST":             "Barrel-Aged Stout",
	"Sweetheart Sour FEST": "Main Squeeze (Fruited Sour)",
	"Irish FEST":           "Dry Irish Stout",
	"Pale FEST":            "Compromise (Pale Ale)",
	"Lager FEST":           "Light Lager — the upset over Leslie",
	"Kölsch FEST":           "Kölsch",
	"Hazy FEST":            "Origami (Hazy IPA)",
	"Harvest FEST":         "Rye and Grind (Rye Saison)",
	"Wet Hop FEST":         "Wet-Hopped IPA off his own bines",
	"OktoFEST":             "Märzen",
	"Pumpkin FEST":         "Pumpkin Pie Pastry Ale (spice extract, they say)",
	"Czech FEST":           "Czech Pale Lager",
	"Xmas FEST":            "Spiced Winter Warmer",
}

## How much each fest leans on malt vs hops (scales the ingredient boost).
const LEAN := {
	"Big FEST":             { "malt": 1.0, "hops": 0.3 },
	"Sweetheart Sour FEST": { "malt": 0.7, "hops": 0.2 },
	"Irish FEST":           { "malt": 1.0, "hops": 0.4 },
	"Pale FEST":            { "malt": 0.6, "hops": 1.0 },
	"Lager FEST":           { "malt": 1.0, "hops": 0.6 },
	"Kölsch FEST":           { "malt": 1.0, "hops": 0.5 },
	"Hazy FEST":            { "malt": 0.5, "hops": 1.0 },
	"Harvest FEST":         { "malt": 0.8, "hops": 0.5 },
	"Wet Hop FEST":         { "malt": 0.5, "hops": 1.0 },
	"OktoFEST":             { "malt": 1.0, "hops": 0.4 },
	"Pumpkin FEST":         { "malt": 0.9, "hops": 0.3 },
	"Czech FEST":           { "malt": 1.0, "hops": 0.8 },
	"Xmas FEST":            { "malt": 1.0, "hops": 0.3 },
}

const NOISE_SD := 1.0
const QUALITY_PTS := 0.0625       # same as BeerQualityCalculator.MALT_QUALITY_PTS
const BASELINE_Q := 62.0          # 3★ = what they'd use anyway → no change
const MALT_PER_ENTRY := 400.0     # lbs of malt in one fest batch
const HOP_PER_ENTRY := 160.0      # oz of hops in one fest batch (10 lb)
const MALT_CAP := 1200.0          # most a brewery will hold from you
const HOP_CAP := 480.0
const STALE_DAYS := 120           # unused stock older than this is gone

const MALT_PRICE := { 1: 0.30, 2: 0.55, 3: 0.80, 4: 1.35, 5: 2.00 }   # $/lb
const HOP_STAR_MULT := { 1: 0.40, 2: 0.65, 3: 1.00, 4: 1.50, 5: 2.00 }  # × class $/lb
const STANDING_FOR_STAR := { 1: -3.0, 2: -3.0, 3: 1.0, 4: 2.0, 5: 3.0 }
const CREDIT_STANDING := 4.0      # your ingredients carried them to a win
const DETHRONE_LOSS := 8.0        # you took their fest
const RON_GRACIOUS := 4.0         # Ron is proud when the apprentice beats him
const LESLIE_SWING := 45.0        # take a lager fest from Leslie and she turns

# ── State (persisted) ─────────────────────────────────────────────────────────
## fest_name → brewery name (or PLAYER). The host of the NEXT running.
var host: Dictionary = {}
## fest_name → { year, winner, beer, score, player_q, field:[{brewery, score, boost}] }
var last_result: Dictionary = {}
## brewery → { malt_lbs, malt_q, malt_day, hop_oz, hop_q, hop_day }
var supply: Dictionary = {}
## brewer → day their standing last moved from a sale (once a day).
var _sale_touch: Dictionary = {}
## Which brewery the player is driving to (npc_brewery_scene reads it). Not saved.
var visiting: String = ""

## Seeding is lazy (first lookup), so a save's FlagshipTracker.host_year is
## already loaded when we decide which fests the player holds.
func reset() -> void:
	host = {}
	last_result = {}
	supply = {}
	_sale_touch = {}

func _ensure_seeded() -> void:
	if not host.is_empty():
		return
	for f in SEED_HOSTS:
		host[f] = SEED_HOSTS[f]
	# Older saves: fests the player already won keep the player as host.
	var ft = get_node_or_null("/root/FlagshipTracker")
	var cur_year := _year()
	if ft and ft.get("host_year") is Dictionary:
		var hy: Dictionary = ft.host_year
		for f in hy:
			if int(hy[f]) >= cur_year:
				host[f] = PLAYER

func _year() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.year) if tm and tm.get("year") != null else 1

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("total_day_count"):
		return int(tm.total_day_count())
	return 0

# ── Lookups ───────────────────────────────────────────────────────────────────

func host_of(fest_name: String) -> String:
	_ensure_seeded()
	return str(host.get(fest_name, ""))

func player_hosts(fest_name: String) -> bool:
	return host_of(fest_name) == PLAYER

## "your brewery" / "Multiple of Sins" — for UI lines.
func host_label(fest_name: String) -> String:
	var h := host_of(fest_name)
	if h == PLAYER:
		return "your brewery"
	return h if h != "" else "the Festival Grounds"

## Brewer who runs a brewery ("" for the player / unknown). Covers all 19.
static func brewer_of(brewery: String) -> String:
	if brewery == PLAYER or brewery == "":
		return ""
	return NpcBreweryCatalog.brewer_of(brewery)

## Only council brewers have a standing meter (BrewerRelations).
static func council_brewer_of(brewery: String) -> String:
	if not NpcBreweryCatalog.is_council(brewery):
		return ""
	return NpcBreweryCatalog.brewer_of(brewery)

static func brewery_of(brewer: String) -> String:
	for b in NpcBreweryCatalog.all():
		if str(b["brewer"]) == brewer:
			return str(b["name"])
	return ""

static func fest_styles(fest_name: String) -> Array:
	for f in CupsFestsDatabase.all_fests():
		if f.event_name == fest_name:
			return f.styles
	return []

## Every NPC brewery's beer for this fest (before your stock + luck):
## { brewery: { score, style, water_adj, salts, salt_adj, sour_adj } }. All 19 enter every fest.
static func field_for(fest_name: String) -> Dictionary:
	var styles := fest_styles(fest_name)
	var out := {}
	for b in NpcBreweryCatalog.open_breweries():
		out[str(b["name"])] = NpcBreweryCatalog.fest_rating(b, fest_name, styles)
	return out

## Fests this brewery currently hosts.
func hosted_by(brewery: String) -> Array:
	_ensure_seeded()
	var out: Array = []
	for f in CupsFestsDatabase.all_fests():
		if str(host.get(f.event_name, "")) == brewery:
			out.append(f.event_name)
	return out

## Fests this brewery enters (every brewery enters every fest).
static func fests_entered_by(_brewery: String) -> Array:
	var out: Array = []
	for f in CupsFestsDatabase.all_fests():
		out.append(f.event_name)
	return out

## The next FEST from (month, day): { name, days_until } (today counts as 0).
static func next_fest(month: int, day: int) -> Dictionary:
	var cur_doy: int = (month - 1) * 28 + day
	var best_name := ""
	var best_days: int = 999999
	for f in CupsFestsDatabase.all_fests():
		var diff: int = (int(f.month) - 1) * 28 + int(f.day) - cur_doy
		if diff < 0:
			diff += CupsFestsDatabase.DAYS_PER_YEAR
		if diff < best_days:
			best_days = diff
			best_name = f.event_name
	if best_name == "":
		return {}
	return { "name": best_name, "days_until": best_days }

## The next FEST you can still enter: { name, days_until, styles, host } (one that has been
## judged today is over). {} without a calendar.
func upcoming() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return {}
	var nx := next_fest(int(tm.month), int(tm.day))
	if nx.is_empty():
		return {}
	if int(nx["days_until"]) == 0 and int((last_result.get(nx["name"], {}) as Dictionary).get("year", -1)) == int(tm.year):
		nx = next_fest(int(tm.month), int(tm.day) + 1)
		nx["days_until"] = int(nx["days_until"]) + 1
	nx["styles"] = fest_styles(nx["name"])
	nx["host"] = host_label(nx["name"])
	return nx

static func when(days: int) -> String:
	return "today" if days == 0 else ("tomorrow" if days == 1 else "in %d days" % days)

## Next fest a brewery enters (= the next fest): { name, days_until } or {}.
func next_fest_for(_brewery: String) -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return {}
	return next_fest(int(tm.month), int(tm.day))

# ── Ingredient supply ─────────────────────────────────────────────────────────

func _sup(brewery: String) -> Dictionary:
	var s: Dictionary = supply.get(brewery, {})
	if s.is_empty():
		s = { "malt_lbs": 0.0, "malt_q": BASELINE_Q, "malt_day": 0,
			  "hop_oz": 0.0, "hop_q": BASELINE_Q, "hop_day": 0 }
		supply[brewery] = s
	return s

## Drop stock that sat unused too long (lazy — on read).
func _expire(brewery: String) -> void:
	if not supply.has(brewery):
		return
	var s: Dictionary = supply[brewery]
	var today := _today()
	if float(s.get("malt_lbs", 0.0)) > 0.0 and today - int(s.get("malt_day", today)) > STALE_DAYS:
		s["malt_lbs"] = 0.0
	if float(s.get("hop_oz", 0.0)) > 0.0 and today - int(s.get("hop_day", today)) > STALE_DAYS:
		s["hop_oz"] = 0.0

## What a brewery is holding from you: { malt_lbs, malt_star, hop_oz, hop_star }.
func holding(brewery: String) -> Dictionary:
	_expire(brewery)
	var s: Dictionary = supply.get(brewery, {})
	return {
		"malt_lbs": float(s.get("malt_lbs", 0.0)),
		"malt_star": MaltQuality.star_count(float(s.get("malt_q", BASELINE_Q))) if float(s.get("malt_lbs", 0.0)) > 0.0 else 0,
		"malt_q": float(s.get("malt_q", BASELINE_Q)),
		"hop_oz": float(s.get("hop_oz", 0.0)),
		"hop_q": float(s.get("hop_q", BASELINE_Q)),
		"hop_star": MaltQuality.star_count(float(s.get("hop_q", BASELINE_Q))) if float(s.get("hop_oz", 0.0)) > 0.0 else 0,
	}

## Room left before they stop buying.
func malt_room(brewery: String) -> float:
	_expire(brewery)
	return maxf(0.0, MALT_CAP - float(_sup(brewery).get("malt_lbs", 0.0)))

func hop_room(brewery: String) -> float:
	_expire(brewery)
	return maxf(0.0, HOP_CAP - float(_sup(brewery).get("hop_oz", 0.0)))

static func malt_price_per_lb(star: int) -> float:
	return float(MALT_PRICE.get(clampi(star, 1, 5), 0.80))

func hop_price_per_oz(hop_var: String, star: int) -> float:
	var per_lb := 9.0
	var hss = get_node_or_null("/root/HopSupplyState")
	if hss:
		var cls: String = str(hss.variety_class(hss.hop_display(hop_var)))
		per_lb = float(hss.CLASS_PRICE.get(cls, 9.0))
	return per_lb / 16.0 * float(HOP_STAR_MULT.get(clampi(star, 1, 5), 1.0))

## Sell farm malt from one star band. Returns { ok, sold, paid, reason }.
func sell_malt(brewery: String, malt_var: String, star: int, lbs: float) -> Dictionary:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return { "ok": false, "reason": "No inventory." }
	var amount := minf(lbs, malt_room(brewery))
	amount = minf(amount, float(inv.farm_malt_band_lbs(malt_var, star)))
	if amount <= 0.0:
		return { "ok": false, "reason": "%s won't take more malt right now." % brewery if malt_room(brewery) <= 0.0 else "You don't have that malt." }
	if not inv.consume_farm_malt_band(malt_var, star, amount):
		return { "ok": false, "reason": "You don't have that malt." }
	var s := _sup(brewery)
	var have := float(s["malt_lbs"])
	var q := MaltQuality.quality_for_star(star)
	s["malt_q"] = (float(s["malt_q"]) * have + q * amount) / (have + amount)
	s["malt_lbs"] = have + amount
	s["malt_day"] = _today()
	var paid := amount * malt_price_per_lb(star)
	_pay(paid)
	_sale_standing(brewery, star)
	return { "ok": true, "sold": amount, "paid": paid }

## Sell home-grown hops of one form + star grade. Returns { ok, sold, paid, reason }.
func sell_hops(brewery: String, hop_var: String, form: String, star: int, oz: float) -> Dictionary:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return { "ok": false, "reason": "No inventory." }
	var amount := minf(oz, hop_room(brewery))
	amount = minf(amount, float(inv.home_hops_oz(hop_var, form, star)))
	if amount <= 0.0:
		return { "ok": false, "reason": "%s won't take more hops right now." % brewery if hop_room(brewery) <= 0.0 else "You don't have those hops." }
	if not inv.consume_home_hops(hop_var, form, star, amount):
		return { "ok": false, "reason": "You don't have those hops." }
	var s := _sup(brewery)
	var have := float(s["hop_oz"])
	var q := MaltQuality.quality_for_star(star)
	s["hop_q"] = (float(s["hop_q"]) * have + q * amount) / (have + amount)
	s["hop_oz"] = have + amount
	s["hop_day"] = _today()
	var paid := amount * hop_price_per_oz(hop_var, star)
	_pay(paid)
	_sale_standing(brewery, star)
	return { "ok": true, "sold": amount, "paid": paid }

func _pay(amount: float) -> void:
	var em = get_node_or_null("/root/EconomyManager")
	if em and amount > 0.0:
		em.add_wholesale(amount)

## Good stock warms them up; junk sacks cool them off. Once a day per brewer.
func _sale_standing(brewery: String, star: int) -> void:
	var brewer := council_brewer_of(brewery)
	var rel = get_node_or_null("/root/BrewerRelations")
	if brewer == "" or rel == null:
		return
	var today := _today()
	if int(_sale_touch.get(brewer, -1)) == today:
		return
	_sale_touch[brewer] = today
	rel.adjust_standing(brewer, float(STANDING_FOR_STAR.get(clampi(star, 1, 5), 0.0)))

## Score points your stock adds to this brewery's beer for this fest.
func boost_for(brewery: String, fest_name: String) -> float:
	_expire(brewery)
	if not supply.has(brewery):
		return 0.0
	var s: Dictionary = supply[brewery]
	var own := NpcBreweryCatalog.house_quality(NpcBreweryCatalog.by_name(brewery), fest_name)
	var lean: Dictionary = LEAN.get(fest_name, { "malt": 0.8, "hops": 0.5 })
	var malt_cov := clampf(float(s.get("malt_lbs", 0.0)) / MALT_PER_ENTRY, 0.0, 1.0)
	var hop_cov := clampf(float(s.get("hop_oz", 0.0)) / HOP_PER_ENTRY, 0.0, 1.0)
	var malt_adj := (float(s.get("malt_q", own)) - own) * QUALITY_PTS * malt_cov * float(lean["malt"])
	var hop_adj := (float(s.get("hop_q", own)) - own) * QUALITY_PTS * hop_cov * float(lean["hops"])
	return malt_adj + hop_adj

## The fest batch uses up what they were holding from you.
func _consume_for_entry(brewery: String) -> void:
	if not supply.has(brewery):
		return
	var s: Dictionary = supply[brewery]
	s["malt_lbs"] = maxf(0.0, float(s.get("malt_lbs", 0.0)) - MALT_PER_ENTRY)
	s["hop_oz"] = maxf(0.0, float(s.get("hop_oz", 0.0)) - HOP_PER_ENTRY)

# ── The race ──────────────────────────────────────────────────────────────────

## Expected standings (no luck), best first:
## [{ brewery, brewer, rating, style, water_adj, salts, salt_adj, sour_adj, boost, est, host }].
func forecast(fest_name: String) -> Array:
	_ensure_seeded()
	var out: Array = []
	var field := field_for(fest_name)
	for b in field:
		var r: Dictionary = field[b]
		var boost := boost_for(b, fest_name)
		out.append({ "brewery": b, "brewer": brewer_of(b), "rating": float(r["score"]),
			"style": r["style"], "water_adj": float(r["water_adj"]),
			"salts": r["salts"], "salt_adj": float(r["salt_adj"]), "sour_adj": float(r["sour_adj"]),
			"boost": boost, "est": float(r["score"]) + boost, "host": host_of(fest_name) == b })
	out.sort_custom(func(a, c): return float(a["est"]) > float(c["est"]))
	return out

## Deterministic per fest/year/brewery so a reload can't re-roll the result.
func _noise(fest_name: String, year: int, brewery: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%d|%s" % [fest_name, year, brewery])
	return rng.randfn(0.0, NOISE_SD)

## Run the fest. player_q < 0 = the player didn't enter. Updates the host and
## returns { player_won, winner, score, best_npc, best_npc_score, prev_host }.
func resolve_fest(fest_name: String, player_q: float, player_style: String, year: int, notes: Array) -> Dictionary:
	_ensure_seeded()
	var prev_host := host_of(fest_name)
	var field := field_for(fest_name)
	var rows: Array = []
	var best_npc := ""
	var best_score := -1.0
	for b in field:
		var r: Dictionary = field[b]
		var boost := boost_for(b, fest_name)
		var sc := float(r["score"]) + boost + _noise(fest_name, year, b)
		rows.append({ "brewery": b, "score": sc, "boost": boost, "style": r["style"], "water_adj": r["water_adj"] })
		if sc > best_score:
			best_score = sc
			best_npc = b
		_consume_for_entry(b)
	rows.sort_custom(func(a, c): return float(a["score"]) > float(c["score"]))

	var player_won := player_q >= 0.0 and player_q > best_score
	var winner := PLAYER if player_won else best_npc
	var win_score := player_q if player_won else best_score
	# Your place in the whole field (1st … 20th); 0 = didn't enter.
	var place := 0
	if player_q >= 0.0:
		place = 1
		for r in rows:
			if float(r["score"]) >= player_q:
				place += 1
	var field_n := rows.size() + (1 if player_q >= 0.0 else 0)

	notes.append("🍺 %s at %s today — %d breweries entered." % [fest_name, _at_label(prev_host), field_n])
	if player_won:
		notes.append("🥇 You WON %s (%.1f) over %s (%.1f)!" % [fest_name, player_q, best_npc, best_score])
	elif best_npc != "":
		var who := brewer_of(best_npc)
		notes.append("🥇 %s won %s (%.1f)%s — they host it next year." % [
			best_npc, fest_name, best_score, (" — %s's beer" % who) if who != "" else ""])
		if player_q >= 0.0:
			notes.append("   You placed %s of %d — your %s scored %.1f (%.1f short)." % [
				ordinal(place), field_n, player_style, player_q, best_score - player_q])
		# Did your malt/hops carry them?
		var cwho := council_brewer_of(best_npc)
		for r in rows:
			if str(r["brewery"]) == best_npc and float(r["boost"]) >= 0.75:
				notes.append("   Your malt & hops gave them +%.1f — %s credits you." % [float(r["boost"]), who if who != "" else best_npc])
				_standing(cwho, CREDIT_STANDING)
			elif str(r["brewery"]) == best_npc and float(r["boost"]) <= -0.75:
				notes.append("   They won despite your rough stock (%.1f)." % float(r["boost"]))
	# Podium, so you see who's strong this year.
	var podium: Array = []
	for i in mini(3, rows.size()):
		podium.append("%s %.1f" % [rows[i]["brewery"], float(rows[i]["score"])])
	notes.append("   Top 3 NPC: " + " · ".join(podium))

	# Taking a fest off an NPC host has social fallout.
	if player_won and prev_host != PLAYER and prev_host != "":
		_dethrone_fallout(prev_host, fest_name, notes)
	if not player_won and prev_host == PLAYER:
		notes.append("   You lose %s — it moves to %s next year." % [fest_name, best_npc])

	host[fest_name] = winner
	var field_out: Array = []
	for r in rows:
		field_out.append({ "brewery": r["brewery"], "score": snappedf(float(r["score"]), 0.1), "boost": snappedf(float(r["boost"]), 0.1) })
	last_result[fest_name] = {
		"year": year, "winner": winner, "score": snappedf(win_score, 0.1),
		"player_q": snappedf(player_q, 0.1), "beer": player_style if player_won else "",
		"place": place, "field_n": field_n, "held_at": prev_host,
		"field": field_out,
	}
	hosts_changed.emit()
	return { "player_won": player_won, "winner": winner, "score": win_score,
		"best_npc": best_npc, "best_npc_score": best_score, "prev_host": prev_host }

static func ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suf = "st"
			2: suf = "nd"
			3: suf = "rd"
	return "%d%s" % [n, suf]

func _at_label(h: String) -> String:
	if h == PLAYER:
		return "YOUR brewery"
	return h if h != "" else "the Festival Grounds"

func _dethrone_fallout(prev_host: String, fest_name: String, notes: Array) -> void:
	var who := council_brewer_of(prev_host)
	if who == "":
		return
	if who == "Taproom Ron":
		_standing(who, RON_GRACIOUS)
		notes.append("   Ron raises a glass: \"About time you beat me.\"")
	elif who == "Leslie" and fest_name in ["Kölsch FEST", "OktoFEST", "Lager FEST", "Czech FEST"]:
		_standing(who, -LESLIE_SWING)
		notes.append("   Leslie smiles for the photos. Her eyes don't.")
	else:
		_standing(who, -DETHRONE_LOSS)
		notes.append("   %s won't forget you took %s." % [who, fest_name])

func _standing(brewer: String, delta: float) -> void:
	var rel = get_node_or_null("/root/BrewerRelations")
	if rel and brewer != "":
		rel.adjust_standing(brewer, delta)

## The year's winner line for a fest, or the seeded story for year 0.
func last_winner_line(fest_name: String) -> String:
	if last_result.has(fest_name):
		var r: Dictionary = last_result[fest_name]
		var w := str(r.get("winner", ""))
		if w == PLAYER:
			return "Year %d: YOU won (%.1f)" % [int(r.get("year", 0)), float(r.get("score", 0.0))]
		return "Year %d: %s (%.1f)" % [int(r.get("year", 0)), w, float(r.get("score", 0.0))]
	return "Last year: %s — %s" % [str(SEED_HOSTS.get(fest_name, "?")), str(SEED_BEERS.get(fest_name, ""))]

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	_ensure_seeded()
	return {
		"host": host.duplicate(),
		"last_result": last_result.duplicate(true),
		"supply": supply.duplicate(true),
		"sale_touch": _sale_touch.duplicate(),
	}

func load_save_data(data: Dictionary) -> void:
	host = (data.get("host", {}) as Dictionary).duplicate()
	last_result = (data.get("last_result", {}) as Dictionary).duplicate(true)
	supply = (data.get("supply", {}) as Dictionary).duplicate(true)
	_sale_touch = (data.get("sale_touch", {}) as Dictionary).duplicate()
	_ensure_seeded()
