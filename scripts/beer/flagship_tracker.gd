# flagship_tracker.gd — Autoload singleton ("FlagshipTracker").
#
# A flagship is the beer a brewery is KNOWN for. It is earned, not bought, and it
# pays off two ways (per design): steady wholesale/distribution income, and a lift
# to overall taproom traffic & loyalty. Flagships do NOT change per-pint pricing.
#
# ── Slots ─────────────────────────────────────────────────────────────────────
#   You start with ONE flagship slot. More unlock as overall Brewery Reputation
#   climbs tiers:  <50 → 1 · Local Favorite(50) → 2 · Popular(70) → 3 · Destination(85) → 5.
#
# ── Scope (3 widening tiers) ──────────────────────────────────────────────────
#   BRAND  — one named recipe ("Hazy Daze"). The default: the beer you're known for.
#   STYLE  — all your beers of that style ("all your Hazy IPAs"). Earned by proving
#            mastery of the style, OR granted outright by WINNING A FEST.
#   FAMILY — the whole family ("everything hoppy"). Earned once the city strongly
#            associates you with that family (high family reputation).
#   A flagship auto-promotes Brand→Style→Family as you earn each tier.
#
# ── How flagships are gained ──────────────────────────────────────────────────
#   • "Known for": once a brand has ≥3 scored batches averaging ≥75 and a slot is
#     free, it automatically becomes a flagship (the beer you're known for).
#   • Fest win: showing up on a FEST day with a great example of that style
#     that BEATS the NPC field (FestHosts — the best NPC beer that year, swayed by
#     the malt & hops you sold them) wins the fest and makes that STYLE a flagship.
#     The winner — you or an NPC brewery — hosts it next year.
#
# All history is read on demand from BrewLog, so nothing needs to feed this tracker
# per-batch. process_day() runs once each night from the end-of-day flow.
extends Node

signal flagship_changed

enum Scope { BRAND, STYLE, FAMILY }

# ── Tunables ──────────────────────────────────────────────────────────────────
const CONSISTENCY_MIN_BATCHES := 3
const CONSISTENCY_MIN_AVG     := 75.0
const STYLE_PROMOTE_BATCHES   := 5
const STYLE_PROMOTE_AVG       := 78.0
const FAMILY_PROMOTE_REP      := 75.0
const FEST_WIN_QUALITY        := 80.0
## PDF #15: fest wins and medals feed Flagship score (prestige).
const FEST_WIN_PRESTIGE       := 50.0
const GOLD_PRESTIGE           := 40.0
const SILVER_PRESTIGE         := 24.0
const BRONZE_PRESTIGE         := 12.0
const MEDAL_GOLD              := 90.0
const MEDAL_SILVER            := 80.0
const MEDAL_BRONZE            := 70.0

## Daily wholesale income per flagship, by scope (scaled by reputation at payout).
const SCOPE_WHOLESALE := { Scope.BRAND: 50.0, Scope.STYLE: 110.0, Scope.FAMILY: 200.0 }
## Taproom traffic bonus per flagship, by scope (summed, then capped).
const SCOPE_TRAFFIC   := { Scope.BRAND: 0.06, Scope.STYLE: 0.10, Scope.FAMILY: 0.16 }
const TRAFFIC_CAP     := 1.6

## Beers carry BeerStyleDatabase DISPLAY names ("American IPA"); the display
## name → family map now lives in StyleSimilarity.DISPLAY_FAMILY so every system
## (taproom serve scoring, reputation, flagships, sales) agrees. Styles not listed
## fall back to "other" (e.g. Pumpkin Ale = specialty).
const STYLE_FAMILY := StyleSimilarity.DISPLAY_FAMILY

func _family_of_style(style: String) -> String:
	return str(STYLE_FAMILY.get(style, StyleSimilarity.family_of(style)))

# ── State (persisted) ─────────────────────────────────────────────────────────
## Last snapshot of the Competition Entry zone (CompetitionEntryZone refreshes it
## every 2 s) — lets a fest be judged at the host brewery, away from your zone.
var entry_cache: Array = []

## Each flagship: { brand, style, family, scope:int, source, unlock_day, name }
var flagships: Array = []

## FESTs are normally held at OTHER breweries. Win one and you HOST it at YOUR
## brewery the following year (big ticket-gate income). { fest_name: year_you_host }.
var host_year: Dictionary = {}

## Skill upgrade: when true, winning a FEST grants a FAMILY-scope flagship (the
## whole family), not just the single winning style. Off by default.
var category_flagship_skill: bool = false

## "Flagship score" earned by brands not yet flagshipped (mostly from CUP medals).
## When a brand passes PRESTIGE_TO_FLAGSHIP it becomes a flagship on its own; once
## it's a flagship, prestige lives on the flagship dict and boosts its payoffs.
## { brand: prestige 0–100 }.
var brand_prestige: Dictionary = {}

## A brand's prestige (medals) auto-earns it a flagship slot at this score.
const PRESTIGE_TO_FLAGSHIP := 30.0

# ── Flagship HABIT vs rotator NOVELTY (LB_Sales_Demand_Spec.md §4) ────────────
# Flagships never get boring. They earn HABIT — regulars ordering it by name —
# per BARREL POURED on-spec (not per day: brew and sell more of it, get there
# faster). The flagship risk is breaking the promise: running dry, off-spec
# batches. Rotating beers instead get novelty (fresh bump, then decay at
# novelty accounts). SalesDemand feeds every pour in via on_pour().
const HABIT_PER_BBL      := 0.67    # full habit (100) at ~150 bbl poured on-spec
const HABIT_MAX          := 100.0
const HABIT_DEMAND_PER   := 0.006   # habit 100 → ×1.60 demand
const ON_SPEC_TOL        := 8.0     # |batch q − brand avg| within this = on-spec
const OFF_SPEC_BIG       := 15.0
const OFF_SPEC_HIT       := 10.0    # habit lost when an off-spec batch first pours
const OFF_SPEC_BIG_HIT   := 25.0
const DRY_HIT            := 15.0    # habit lost for a week it kept running dry
const DRY_DAYS_PER_WEEK  := 2       # open days unpoured in a week that count as "ran dry"
const ACCOUNT_HABIT_WEIGHT := { "consistency": 1.5, "novelty": 0.5 }
const HABIT_LOYAL_ASK_MAX := 0.25   # at full habit, +25% chance a regular asks for it by name
const NOVELTY_DECAY      := 0.08    # per week on tap, at novelty accounts
const NOVELTY_FLOOR      := 0.5
const NEW_ON_TAP_BONUS   := 0.15    # taproom: a rotator's first weeks
const NEW_ON_TAP_WEEKS   := 2
const MAX_PENALIZED_BATCHES := 60

## Rotators (non-flagship brands): { brand: SalesDemand week it was first poured }.
var rotator_first_week: Dictionary = {}
## Off-spec batches already penalized ("brand|quality"), so a batch hits habit once.
var penalized_batches: Array = []
var _poured_any_today: bool = false
var _habit_notes: Array = []
var _brand_avg_cache: Dictionary = {}

## Base ticket-gate income for hosting a FEST (scaled by reputation at payout).
## Hosting a FEST takes this many times what a good Saturday in your taproom does.
const HOST_SATURDAYS := 5.0
## A busy Saturday before you've had one on record: guests at no / full reputation × $ each.
const BUSY_SATURDAY_GUESTS := [70.0, 150.0]
const BUSY_SATURDAY_SPEND := 8.5

# ── Reputation-gated slots ────────────────────────────────────────────────────

func _overall_rep() -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.get("overall") != null:
		return float(brep.overall)
	return 30.0

func max_slots() -> int:
	var o := _overall_rep()
	if o >= 85.0: return 5
	if o >= 70.0: return 3
	if o >= 50.0: return 2
	return 1

func free_slots() -> int:
	return maxi(max_slots() - flagships.size(), 0)

# ── Coverage checks ───────────────────────────────────────────────────────────

## True if some existing flagship already covers this specific beer.
func covers_beer(brand: String, style: String) -> bool:
	var fam := _family_of_style(style)
	for f in flagships:
		match int(f.get("scope", Scope.BRAND)):
			Scope.BRAND:  if str(f.get("brand", "")) == brand: return true
			Scope.STYLE:  if str(f.get("style", "")) == style: return true
			Scope.FAMILY: if str(f.get("family", "")) == fam:  return true
	return false

# ── BrewLog history ───────────────────────────────────────────────────────────

## Per-brand aggregate over scored batches: { brand: {brand, style, count, avg} }.
func _brand_stats() -> Dictionary:
	var bl = get_node_or_null("/root/BrewLog")
	var out: Dictionary = {}
	if bl == null:
		return out
	for b in bl.all_brews:
		var q := float(b.get("beer_quality", 0.0))
		if q <= 0.0:
			continue
		var brand := str(b.get("beer_name", ""))
		if brand == "":
			continue
		if not out.has(brand):
			out[brand] = {"brand": brand, "style": str(b.get("style", "")), "count": 0, "sum": 0.0}
		out[brand]["count"] += 1
		out[brand]["sum"] += q
		out[brand]["style"] = str(b.get("style", out[brand]["style"]))
	for k in out:
		out[k]["avg"] = out[k]["sum"] / float(out[k]["count"])
	return out

## Aggregate quality across ALL brands of a style: { count, avg }.
func _style_quality(style: String) -> Dictionary:
	var bl = get_node_or_null("/root/BrewLog")
	var count := 0
	var total := 0.0
	if bl:
		for b in bl.all_brews:
			if str(b.get("style", "")) != style:
				continue
			var q := float(b.get("beer_quality", 0.0))
			if q <= 0.0:
				continue
			count += 1
			total += q
	return {"count": count, "avg": (total / float(count)) if count > 0 else 0.0}

## The best-scoring brewed beer of a style: { brand, quality } or {} if none.
func _best_brew_for_style(style: String) -> Dictionary:
	var bl = get_node_or_null("/root/BrewLog")
	var best: Dictionary = {}
	if bl:
		for b in bl.all_brews:
			if str(b.get("style", "")) != style:
				continue
			var q := float(b.get("beer_quality", 0.0))
			if best.is_empty() or q > float(best.get("quality", 0.0)):
				best = {"brand": str(b.get("beer_name", "")), "quality": q}
	return best

## Brands that qualify as "known for" and aren't already covered, best first.
func eligible_brands() -> Array:
	var stats := _brand_stats()
	var out: Array = []
	for k in stats:
		var s: Dictionary = stats[k]
		if int(s["count"]) >= CONSISTENCY_MIN_BATCHES and float(s["avg"]) >= CONSISTENCY_MIN_AVG \
				and not covers_beer(str(s["brand"]), str(s["style"])):
			out.append(s)
	out.sort_custom(func(a, b): return float(a["avg"]) > float(b["avg"]))
	return out

# ── Daily processing (called once per night from end_day_hud) ─────────────────

func process_day() -> Dictionary:
	var notes: Array = []
	var fest_income := _check_fests_today(notes)   # hosting payout, win, host-next-year
	_auto_assign(notes)         # fill free slots with the beers you're known for
	_auto_promote(notes)        # widen scope Brand→Style→Family as earned
	_habit_day(notes)           # dry-day tracking + Sunday habit summary
	return {
		"list":        display_list(),
		"wholesale":   daily_wholesale_income(),
		"fest_income": fest_income,
		"notes":       notes,
		"slots_used":  flagships.size(),
		"slots_max":   max_slots(),
	}

## FEST names the player currently hosts (won last year), for the calendar UI.
func hosting_this_year() -> Array:
	var tm = get_node_or_null("/root/TimeManager")
	var cur_year := int(tm.year) if tm and tm.get("year") != null else 1
	var out: Array = []
	for fest_name in host_year:
		if int(host_year[fest_name]) == cur_year:
			out.append(fest_name)
	return out

func _auto_assign(notes: Array) -> void:
	var elig := eligible_brands()
	while free_slots() > 0 and not elig.is_empty():
		var top: Dictionary = elig.pop_front()
		# Re-check coverage in case a prior add this pass now covers it.
		if covers_beer(str(top["brand"]), str(top["style"])):
			continue
		var f := _add(str(top["brand"]), str(top["style"]), Scope.BRAND, "known_for")
		notes.append("🏅 %s is now your flagship — the beer you're known for." % f["name"])

func _auto_promote(notes: Array) -> void:
	for f in flagships:
		if int(f["scope"]) == Scope.BRAND:
			var ss := _style_quality(str(f["style"]))
			if int(ss["count"]) >= STYLE_PROMOTE_BATCHES and float(ss["avg"]) >= STYLE_PROMOTE_AVG:
				f["scope"] = Scope.STYLE
				f["name"] = _make_name(f)
				notes.append("⬆ %s grew into a house STYLE flagship — all your %s now carry it." % [
					str(f["brand"]), _pretty(str(f["style"]))])
				flagship_changed.emit()
		if int(f["scope"]) == Scope.STYLE:
			if _family_rep(str(f["family"])) >= FAMILY_PROMOTE_REP:
				f["scope"] = Scope.FAMILY
				f["name"] = _make_name(f)
				notes.append("⬆ %s became a FAMILY flagship — you're known for everything %s." % [
					str(f["brand"]), _fam_disp(str(f["family"]))])
				flagship_changed.emit()

# ── Habit / novelty ───────────────────────────────────────────────────────────

## The flagship this beer counts toward ({} if none) — same coverage as covers_beer().
func flagship_for(brand: String, style: String) -> Dictionary:
	var fam := _family_of_style(style)
	for f in flagships:
		match int(f.get("scope", Scope.BRAND)):
			Scope.BRAND:  if brand != "" and str(f.get("brand", "")) == brand: return f
			Scope.STYLE:  if str(f.get("style", "")) == style: return f
			Scope.FAMILY: if str(f.get("family", "")) == fam:  return f
	return {}

## Every pour that reaches a drinker (from SalesDemand.record_pour). On-spec
## barrels of a flagship build habit; the first pour of an off-spec batch knocks
## it back once. Non-flagship brands just get their first-poured week noted.
func on_pour(brand: String, style: String, bbl: float, quality: float, week: int) -> void:
	_poured_any_today = true
	var f := flagship_for(brand, style)
	if f.is_empty():
		if brand != "" and not rotator_first_week.has(brand):
			rotator_first_week[brand] = week
		return
	f["poured_today"] = true
	var ref: float = _brand_avg(brand) if brand != "" else -1.0
	var dev: float = absf(quality - ref) if ref > 0.0 else 0.0
	if dev <= ON_SPEC_TOL:
		var before := float(f.get("habit", 0.0))
		f["habit"] = minf(before + bbl * HABIT_PER_BBL, HABIT_MAX)
		f["habit_week_gain"] = float(f.get("habit_week_gain", 0.0)) + (float(f["habit"]) - before)
		return
	var key := "%s|%.1f" % [brand, quality]
	if key in penalized_batches:
		return
	penalized_batches.append(key)
	if penalized_batches.size() > MAX_PENALIZED_BATCHES:
		penalized_batches.pop_front()
	var hit: float = OFF_SPEC_BIG_HIT if dev > OFF_SPEC_BIG else OFF_SPEC_HIT
	f["habit"] = maxf(float(f.get("habit", 0.0)) - hit, 0.0)
	_habit_notes.append("⚠ Regulars noticed: this batch of %s isn't the %s they know (Q%d vs ~Q%d). Habit −%d." % [
		brand, str(f["brand"]), int(round(quality)), int(round(ref)), int(hit)])

## Demand multiplier from habit (flagship) or novelty (rotator), plus a report
## label. `account`: "consistency" / "novelty" / "" (taproom & distributor).
func rotation_mult(brand: String, style: String, channel: String, account: String, week: int) -> Dictionary:
	var f := flagship_for(brand, style)
	if not f.is_empty():
		var h := float(f.get("habit", 0.0))
		var w := float(ACCOUNT_HABIT_WEIGHT.get(account, 1.0))
		return { "mult": 1.0 + h * HABIT_DEMAND_PER * w,
			"label": "flagship habit %d — regulars order it by name" % int(round(h)) }
	if brand == "" or not rotator_first_week.has(brand):
		return { "mult": 1.0, "label": "" }
	var weeks_on := maxi(week - int(rotator_first_week[brand]), 0)
	if account == "novelty":
		return { "mult": maxf(NOVELTY_FLOOR, 1.0 - NOVELTY_DECAY * weeks_on),
			"label": "%d weeks on tap — the craft crowd wants something new" % weeks_on }
	if channel == "taproom" and weeks_on < NEW_ON_TAP_WEEKS:
		return { "mult": 1.0 + NEW_ON_TAP_BONUS, "label": "new on tap" }
	return { "mult": 1.0, "label": "" }

## Average habit across flagships, 0..100.
func average_habit() -> float:
	if flagships.is_empty():
		return 0.0
	var total := 0.0
	for f in flagships:
		total += float(f.get("habit", 0.0))
	return total / flagships.size()

## Extra chance a regular asks for a flagship BY NAME (on top of the
## BrandMastery LOYAL CUSTOMERS skill) — habit is what regulars ordering it means.
func habit_loyal_ask_bonus() -> float:
	return HABIT_LOYAL_ASK_MAX * average_habit() / HABIT_MAX

## Nightly: a flagship unpoured on a day the taproom served counts a dry day.
## Sunday closes the week: dry flagships lose habit, then a habit summary note.
func _habit_day(notes: Array) -> void:
	_brand_avg_cache.clear()
	notes.append_array(_habit_notes)
	_habit_notes.clear()
	for f in flagships:
		if _poured_any_today and not bool(f.get("poured_today", false)):
			f["dry_days"] = int(f.get("dry_days", 0)) + 1
		f["poured_today"] = false
	_poured_any_today = false

	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or int(tm.day_of_week()) != 6:
		return
	for f in flagships:
		if int(f.get("dry_days", 0)) >= DRY_DAYS_PER_WEEK:
			f["habit"] = maxf(float(f.get("habit", 0.0)) - DRY_HIT, 0.0)
			notes.append("🚱 %s wasn't pouring %d days this week — regulars went elsewhere. Habit −%d." % [
				str(f["brand"]), int(f["dry_days"]), int(DRY_HIT)])
		var gain := float(f.get("habit_week_gain", 0.0))
		if gain > 0.0:
			notes.append("🍺 %s habit %d (+%d this week)." % [str(f["brand"]),
				int(round(float(f.get("habit", 0.0)))), int(round(gain))])
		f["dry_days"] = 0
		f["habit_week_gain"] = 0.0

# ── Recipe changes (regulars notice a different beer) ─────────────────────────
# Each new batch of a flagship brand is compared with that brand's last batch
# (BrewLog "ingredients"). Hop swaps cost by how good a substitute the new hop is
# (HopDatabase.substitution_cost — Citra→Mosaic barely registers, Citra→Simcoe is
# a different beer), weighted by where the hop goes: bittering hops are barely
# tasted, dry hops are what people notice most. A Brewer with the BRAND
# SPECIALIST skill (JobBrewer tree) makes hop swaps cheaper. Changing the yeast
# or the malt bill is a bigger tell. Total capped at RECIPE_CHANGE_MAX.
const RECIPE_CHANGE_MAX   := 30.0
const HOP_SWAP_FULL       := 12.0   # habit cost of a completely different hop in a flavor slot
const HOP_ROLE_WEIGHT     := { "bitter": 0.3, "flavor": 1.0, "dry": 1.2 }
const HOP_ADDED_COST      := 0.5    # a brand-new hop with nothing removed (× role × full)
const YEAST_CHANGE_COST   := 20.0
const BASE_MALT_COST      := 8.0
const SPECIALTY_MALT_COST := 5.0    # per specialty malt added or removed
const RECIPE_CHANGE_MIN_NOTE := 2.0 # smaller than this: nobody notices
## BRAND SPECIALIST (JobBrewer) — best tier among your brewers: tier 3 "hop
## substitutions cost 15% less", tier 4 "hop swaps nearly free".
const BRAND_SPECIALIST_RELIEF := { "JobBrewer_brand_specialist_4": 0.1, "JobBrewer_brand_specialist_3": 0.85 }

func _ready() -> void:
	var bl = get_node_or_null("/root/BrewLog")
	if bl and bl.has_signal("brew_registered"):
		bl.brew_registered.connect(_on_brew_registered)

func _on_brew_registered(batch: Dictionary) -> void:
	var brand := str(batch.get("beer_name", ""))
	var f := flagship_for(brand, str(batch.get("style", "")))
	var new_sig: Dictionary = batch.get("ingredients", {})
	if f.is_empty() or brand == "" or new_sig.is_empty():
		return
	var sigs: Dictionary = f.get("recipe_sigs", {})
	var old_sig: Dictionary = sigs.get(brand, _last_logged_sig(brand, int(batch.get("brew_id", -1))))
	sigs[brand] = new_sig
	f["recipe_sigs"] = sigs
	if old_sig.is_empty():
		return
	var change := recipe_change_cost(old_sig, new_sig)
	var cost := float(change["cost"])
	if cost < RECIPE_CHANGE_MIN_NOTE:
		return
	f["habit"] = maxf(float(f.get("habit", 0.0)) - cost, 0.0)
	_habit_notes.append("🔁 You changed the %s recipe (%s) — regulars will notice. Habit −%d." % [
		brand, "; ".join(change["lines"]), int(round(cost))])

## The ingredients of this brand's most recent earlier batch ({} if none).
func _last_logged_sig(brand: String, exclude_id: int) -> Dictionary:
	var bl = get_node_or_null("/root/BrewLog")
	if bl == null:
		return {}
	for i in range(bl.all_brews.size() - 1, -1, -1):
		var b: Dictionary = bl.all_brews[i]
		if str(b.get("beer_name", "")) == brand and int(b.get("brew_id", -1)) != exclude_id \
				and not b.get("ingredients", {}).is_empty():
			return b["ingredients"]
	return {}

## Habit cost of going from one ingredient signature to another:
## { cost, hop_cost, lines: [what changed] }.
func recipe_change_cost(old_sig: Dictionary, new_sig: Dictionary) -> Dictionary:
	var lines: Array = []
	var hop_cost := 0.0
	for role in HOP_ROLE_WEIGHT:
		var w: float = float(HOP_ROLE_WEIGHT[role]) * HOP_SWAP_FULL
		var old_h: Array = old_sig.get(role, [])
		var new_h: Array = new_sig.get(role, [])
		var gone: Array = old_h.filter(func(h): return not new_h.has(h))
		var added: Array = new_h.filter(func(h): return not old_h.has(h))
		for h in gone:
			if added.is_empty():
				hop_cost += w
				lines.append("dropped %s" % h)
				continue
			var best := ""
			var best_c := 2.0
			for n in added:
				var c := HopDatabase.substitution_cost(str(h), str(n))
				if c < best_c:
					best_c = c
					best = str(n)
			added.erase(best)
			hop_cost += w * best_c
			lines.append("%s → %s (%s)" % [h, best, _sub_word(best_c)])
		for n in added:
			hop_cost += w * HOP_ADDED_COST
			lines.append("added %s" % n)
	var relief := _brand_specialist_relief()
	if relief < 1.0 and hop_cost > 0.0:
		lines.append("brand specialist eased the hop swaps")
	var cost := hop_cost * relief
	if str(old_sig.get("yeast", "")) != str(new_sig.get("yeast", "")):
		cost += YEAST_CHANGE_COST
		lines.append("new yeast")
	if str(old_sig.get("base_malt", "")) != str(new_sig.get("base_malt", "")):
		cost += BASE_MALT_COST
		lines.append("new base malt")
	var old_s: Array = old_sig.get("specialty", [])
	var new_s: Array = new_sig.get("specialty", [])
	var malt_moves := old_s.filter(func(m): return not new_s.has(m)).size() \
		+ new_s.filter(func(m): return not old_s.has(m)).size()
	if malt_moves > 0:
		cost += SPECIALTY_MALT_COST * malt_moves
		lines.append("%d specialty malt change(s)" % malt_moves)
	return { "cost": minf(cost, RECIPE_CHANGE_MAX), "hop_cost": hop_cost * relief, "lines": lines }

func _sub_word(c: float) -> String:
	if c <= HopDatabase.SUB_CLOSE: return "close sub"
	if c <= HopDatabase.SUB_NEARBY: return "similar"
	return "different hop"

## Hop-swap multiplier from the best BRAND SPECIALIST tier any of your brewers
## (or you) has unlocked: 1.0 none · 0.85 tier 3 · 0.1 tier 4.
func _brand_specialist_relief() -> float:
	var stp = get_node_or_null("/root/SkillTreeProgress")
	if stp == null:
		return 1.0
	var subjects: Array = [""]
	var roster = get_node_or_null("/root/StaffRoster")
	if roster and roster.has_method("all_employees"):
		for e in roster.all_employees():
			subjects.append(str(e.id))
	var best := 1.0
	for node_id in BRAND_SPECIALIST_RELIEF:
		for s in subjects:
			if stp.is_unlocked(node_id, s):
				best = minf(best, float(BRAND_SPECIALIST_RELIEF[node_id]))
	return best

func _brand_avg(brand: String) -> float:
	if _brand_avg_cache.is_empty():
		var stats := _brand_stats()
		for k in stats:
			_brand_avg_cache[k] = float(stats[k]["avg"])
		_brand_avg_cache["__built"] = true
	return float(_brand_avg_cache.get(brand, -1.0))

# ── Fests ─────────────────────────────────────────────────────────────────────

## Resolve today's FEST (if any): pay hosting income if we host this year, award a
## flagship if we win, and book hosting for next year on a win. Returns the hosting
## ticket-gate income to pay out (0 if not hosting today).
func _check_fests_today(notes: Array) -> float:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	var month := int(tm.month) if tm.get("month") != null else 0
	var day := int(tm.day) if tm.get("day") != null else 0
	var cur_year := int(tm.year) if tm.get("year") != null else 1
	var fest = CupsFestsDatabase.fest_on(month, day)
	if fest == null:
		return 0.0

	# 1) Are we HOSTING this year (because we won it last year)? Collect the gate.
	var income := 0.0
	if int(host_year.get(fest.event_name, -1)) == cur_year:
		income = hosting_income()
		notes.append("🎪 You're HOSTING %s at your brewery! Tickets, food and beer brought in %s, about %d good Saturdays in one day." % [fest.event_name, dollars(income), int(HOST_SATURDAYS)])
		var fd = get_node_or_null("/root/FestDay")
		var extra: float = roundf(income * fd.host_bonus() / 10.0) * 10.0 if fd else 0.0
		if extra > 0.0:
			income += extra
			notes.append("🤝 You looked after everyone, so they stayed longer and spent %s more." % dollars(extra))

	# 2+3) Judge it — unless the awards already ran at the host brewery today.
	if not _fest_judged(str(fest.event_name), cur_year):
		_judge_fest(fest, cur_year, notes)
	return income

## Judge today's FEST right now (the awards ceremony at an NPC host brewery).
## The night pass then skips it. Returns false if there's no fest today.
func run_fest_now(notes: Array) -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return false
	var fest = CupsFestsDatabase.fest_on(int(tm.month), int(tm.day))
	if fest == null:
		return false
	if not _fest_judged(str(fest.event_name), int(tm.year)):
		_judge_fest(fest, int(tm.year), notes)
	return true

func _fest_judged(fest_name: String, year: int) -> bool:
	var fh = get_node_or_null("/root/FestHosts")
	if fh == null:
		return false
	var lr: Dictionary = fh.last_result.get(fest_name, {})
	return not lr.is_empty() and int(lr.get("year", -1)) == year

func _judge_fest(fest, cur_year: int, notes: Array) -> void:
	# 2) Your entry = morning picker (beers from anywhere in the brewery), else
	#    the Competition Entry zone, else the best brewed example of a crowned style.
	var entry_style := ""
	var entry_brand := ""
	var entry_q := -1.0
	var placed := fest_entry(fest.styles)
	var fm = get_node_or_null("/root/FestMorning")
	if not placed.is_empty():
		entry_q = float(placed["quality"])
		entry_style = str(placed.get("style", ""))
		entry_brand = str(placed.get("brand", ""))
	elif fm == null or str(fm.answered_key) != fm.today_key():   # (you chose this morning → no beer means no entry)
		for style in fest.styles:
			var best := _best_brew_for_style(str(style))
			var q: float = float(best.get("quality", 0.0)) if not best.is_empty() else -1.0
			if q > entry_q:
				entry_q = q
				entry_style = str(style)
				entry_brand = str(best.get("brand", ""))
	# BrandMastery MEDAL CHANCES: "better odds" = a small edge on the judges' table.
	if entry_q >= 0.0:
		entry_q += _medal_chance_bonus()
	# FEST DAY homework: what you learned at LAST year's running of this fest
	# (judges watched, style notes, recipe cards) — consumed here.
	var fd = get_node_or_null("/root/FestDay")
	if entry_q >= 0.0 and fd and fd.has_method("take_prep"):
		var prep: float = fd.take_prep(str(fest.event_name), cur_year)
		if prep > 0.0:
			entry_q += prep
			notes.append("📓 Your notes from last year's %s helped: +%.1f." % [fest.event_name, prep])

	# 3) Compete. With FestHosts loaded you must BEAT the NPC field (whoever
	#    scores highest hosts next year — maybe an NPC). Without it, the old
	#    fixed quality bar decides.
	var win_style := ""
	var fh = get_node_or_null("/root/FestHosts")
	if fh and fh.has_method("resolve_fest"):
		var res: Dictionary = fh.resolve_fest(str(fest.event_name), entry_q, entry_style, cur_year, notes)
		if entry_q >= 0.0 and fd and fd.has_method("record_result"):
			var sent: Dictionary = placed if not placed.is_empty() else {"brand": entry_brand, "style": entry_style, "quality": entry_q}
			fd.record_result(str(fest.event_name), cur_year, sent, notes)      # who said what about it
		if bool(res.get("player_won", false)):
			win_style = entry_style
	elif entry_q >= FEST_WIN_QUALITY:
		win_style = entry_style
	if win_style != "":
		award_fest_flagship(win_style, str(fest.event_name), notes, entry_brand)
		# 3) Winning earns the right to HOST it next year.
		host_year[fest.event_name] = cur_year + 1
		notes.append("📅 You'll host %s at your brewery next year (Year %d). At today's pace that's worth about %s!" % [fest.event_name, cur_year + 1, dollars(hosting_income())])
		flagship_changed.emit()
	if entry_q >= 0.0:
		var place := -1
		if fh:
			place = int((fh.last_result.get(str(fest.event_name), {}) as Dictionary).get("place", -1))
		record_fest_rewards(entry_brand, entry_style, str(fest.event_name), entry_q, win_style != "", notes, place)
	return

## The beer you have in today's fest: the best one you sent or set on the Comp Entry
## square whose style it crowns, or {}.
func fest_entry(styles: Array) -> Dictionary:
	var placed := _morning_entries_for_styles(styles)
	if placed.is_empty():
		placed = _zone_entries_for_styles(styles)
	var best := {}
	for e in placed:
		if best.is_empty() or float(e.get("quality", 0.0)) > float(best["quality"]):
			best = e
	return best

## Morning picker entries whose style is one the fest crowns.
func _morning_entries_for_styles(styles: Array) -> Array:
	var fm = get_node_or_null("/root/FestMorning")
	var raw: Array = []
	if fm and fm.has_method("entries_for_today"):
		raw = fm.entries_for_today()
	elif fm and fm.get("selected_entries") is Array and not (fm.selected_entries as Array).is_empty():
		raw = fm.selected_entries
	if raw.is_empty() and not entry_cache.is_empty():
		raw = entry_cache
	var out: Array = []
	for e in raw:
		if str(e.get("style", "")) in styles:
			out.append(e)
	return out

## Beers placed in the Competition Entry zone whose style is one the fest crowns.
func _zone_entries_for_styles(styles: Array) -> Array:
	var zone = get_tree().get_first_node_in_group("competition_entry_zone")
	var entries: Array = zone.get_entries() if zone and zone.has_method("get_entries") else entry_cache
	var out: Array = []
	for e in entries:
		if str(e.get("style", "")) in styles:
			out.append(e)
	return out

func hosting_income() -> float:
	return roundf(HOST_SATURDAYS * good_saturday() / 50.0) * 50.0

## Your best recent Saturday, or what a busy one would bring in at your reputation
## (whichever is more, so a closed taproom doesn't spoil the year you host).
func good_saturday() -> float:
	var em = get_node_or_null("/root/EconomyManager")
	var usual := lerpf(BUSY_SATURDAY_GUESTS[0], BUSY_SATURDAY_GUESTS[1], clampf(_overall_rep() / 100.0, 0.0, 1.0)) * BUSY_SATURDAY_SPEND
	return maxf(usual, float(em.good_saturday()) if em else 0.0)

static func dollars(v: float) -> String:
	var s := str(int(roundf(v)))
	var i := s.length() - 3
	while i > 0:
		s = s.insert(i, ",")
		i -= 3
	return "$" + s

func set_category_skill(on: bool) -> void:
	category_flagship_skill = on

## Win a fest → make `style` a flagship. Default scope is STYLE (just the winning
## style — e.g. only the Amber Ale, not the whole Irish FEST). With the category
## skill upgrade, the win grants FAMILY scope instead. Promotes an existing
## flagship of that style/family, or claims a free slot (replacing the weakest).
## Score → Gold / Silver / Bronze / "" using the same bands as CUP medals.
func medal_for_score(score: float) -> String:
	if score >= MEDAL_GOLD:
		return "Gold"
	if score >= MEDAL_SILVER:
		return "Silver"
	if score >= MEDAL_BRONZE:
		return "Bronze"
	return ""

## A FEST has one podium: 1st Gold, 2nd Silver, 3rd Bronze.
func medal_for_place(place: int) -> String:
	return {1: "Gold", 2: "Silver", 3: "Bronze"}.get(place, "")

## Record Fest Winner (+50) and Gold (+40) / Silver / Bronze on the beer so
## auto-flagship prestige and later Livery award stamps can read them.
func record_fest_rewards(brand: String, style: String, fest_name: String, score: float, fest_win: bool, notes: Array, place: int = -1) -> void:
	if brand == "":
		var best := _best_brew_for_style(style)
		brand = str(best.get("brand", style))
	var medal := medal_for_place(place) if place >= 0 else medal_for_score(score)
	var bstats = get_node_or_null("/root/BeerStats")
	if bstats and bstats.has_method("note_award"):
		if medal != "":
			bstats.note_award(brand, fest_name, score, medal)
		# (the win itself, "Won", is recorded by award_fest_flagship)
	var prestige := 0.0
	if fest_win:
		prestige += FEST_WIN_PRESTIGE
	match medal:
		"Gold":
			prestige += GOLD_PRESTIGE
		"Silver":
			prestige += SILVER_PRESTIGE
		"Bronze":
			prestige += BRONZE_PRESTIGE
	if fest_win:
		LiveryAwardStamps.unlock_fest_win(fest_name)
	if prestige > 0.0:
		add_prestige(brand, style, prestige, notes)
		if fest_win:
			notes.append("🏆 Fest Winner — %s earns +%.0f Flagship score." % [brand, FEST_WIN_PRESTIGE])
		if medal != "":
			notes.append("%s medal — %s (+%.0f Flagship score)." % [medal, brand, prestige - (FEST_WIN_PRESTIGE if fest_win else 0.0)])
	flagship_changed.emit()

## `entered` = the beer that was entered (the win is recorded on it); "" = the best brew of the style.
func award_fest_flagship(style: String, fest_name: String, notes: Array, entered: String = "") -> void:
	var won = _best_brew_for_style(style)
	var bstats = get_node_or_null("/root/BeerStats")
	if bstats and entered != "":
		bstats.note_award(entered, fest_name, -1.0, "Won")
	elif bstats and won is Dictionary and not (won as Dictionary).is_empty():
		bstats.note_award(str(won.get("brand", "")), fest_name, float(won.get("quality", won.get("score", -1.0))), "Won")
	var fam := _family_of_style(style)
	var target: int = Scope.FAMILY if category_flagship_skill else Scope.STYLE

	# Find a flagship this win already applies to (same style, or a family flagship).
	var existing: Dictionary = {}
	for f in flagships:
		if str(f["style"]) == style or (int(f["scope"]) == Scope.FAMILY and str(f["family"]) == fam):
			existing = f
			break
	if not existing.is_empty():
		if int(existing["scope"]) < target:
			existing["scope"] = target
			existing["name"] = _make_name(existing)
			notes.append("🏆 Won %s! %s widened to a %s flagship." % [
				fest_name, str(existing["brand"]), scope_name(target).to_lower()])
		else:
			notes.append("🏆 Won %s! Your %s flagship holds strong." % [fest_name, _pretty(style)])
		flagship_changed.emit()
		return

	# New flagship — make room if every slot is full.
	if free_slots() <= 0:
		_drop_weakest(notes)
	var best := _best_brew_for_style(style)
	var brand := str(best.get("brand", "")) if not best.is_empty() else _pretty(style)
	var nf := _add(brand, style, target, "fest")
	notes.append("🏆 Won %s! %s is now a %s flagship." % [fest_name, nf["name"], scope_name(target).to_lower()])

func _drop_weakest(notes: Array) -> void:
	if flagships.is_empty():
		return
	var stats := _brand_stats()
	var worst_i := -1
	var worst_strength := INF
	for i in range(flagships.size()):
		var f: Dictionary = flagships[i]
		# Fest-won flagships and wider scopes are "stronger" and dropped last.
		var avg: float = float(stats.get(str(f["brand"]), {}).get("avg", 60.0))
		var strength: float = float(int(f["scope"])) * 1000.0 + avg
		if strength < worst_strength:
			worst_strength = strength
			worst_i = i
	if worst_i >= 0:
		var dropped: Dictionary = flagships[worst_i]
		flagships.remove_at(worst_i)
		notes.append("↩ Retired the %s flagship to make room." % str(dropped["name"]))

# ── Payoffs ───────────────────────────────────────────────────────────────────

## Wholesale/distribution income for today (paid by end_day_hud). A flagship's
## prestige (medals) makes it sell harder — up to +50% at full prestige.
func daily_wholesale_income() -> float:
	var scale := 0.5 + _overall_rep() / 100.0   # 0.5× at 0 rep → 1.5× at 100
	var total := 0.0
	for f in flagships:
		var prestige_mult := 1.0 + float(f.get("prestige", 0.0)) / 200.0
		# Habit: bars & stores reorder what regulars ask for by name (×1.0 → ×1.6).
		var habit_mult := 1.0 + float(f.get("habit", 0.0)) * HABIT_DEMAND_PER
		total += float(SCOPE_WHOLESALE.get(int(f["scope"]), 50.0)) * scale * prestige_mult * habit_mult
	# BrandMastery BRAND RECOGNITION: bars & stores pick your flagships more.
	return total * _brand_recognition_mult()

## Taproom traffic multiplier from owning flagships (read by CustomerSpawner).
## Prestige adds a little extra pull (a famous, medal-winning beer draws a crowd).
func traffic_multiplier() -> float:
	var m := 1.0
	for f in flagships:
		# Habit doubles a flagship's pull at full strength (regulars come back for it).
		m += float(SCOPE_TRAFFIC.get(int(f["scope"]), 0.06)) * (1.0 + float(f.get("prestige", 0.0)) / 100.0) \
			* (1.0 + float(f.get("habit", 0.0)) / HABIT_MAX)
	m = minf(m, TRAFFIC_CAP)
	# BrandMastery BRAND RECOGNITION: with a flagship on tap, people notice it
	# and show up specifically for it — a further boost on top of the cap.
	if not flagships.is_empty():
		m *= _brand_recognition_mult()
	return m

# ── Helpers ───────────────────────────────────────────────────────────────────

## BrandMastery BRAND RECOGNITION: multiplier for anything driven by "getting
## noticed" — wholesale/distribution pickup and flagship-driven taproom pull.
func _brand_recognition_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BrandMastery", "BRAND RECOGNITION", "percent", SkillTreeProgress.unlocked)
	return 1.0 + pct / 100.0

## BrandMastery MEDAL CHANCES: CUPs/FESTs are threshold wins, not a dice roll —
## "better odds" becomes a few quality points at judging time.
func _medal_chance_bonus() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BrandMastery", "MEDAL CHANCES", "percent", SkillTreeProgress.unlocked)
	return pct * 0.3

func _add(brand: String, style: String, scope: int, source: String) -> Dictionary:
	var f := {
		"brand":  brand,
		"style":  style,
		"family": _family_of_style(style),
		"scope":  scope,
		"source": source,
		"unlock_day": _get_day(),
		"prestige": float(brand_prestige.get(brand, 0.0)),   # carry over earned medals
	}
	brand_prestige.erase(brand)
	f["name"] = _make_name(f)
	flagships.append(f)
	flagship_changed.emit()
	return f

## Public family lookup for a display-name style (used by CupTracker too).
func family_of_style(style: String) -> String:
	return _family_of_style(style)

## Add "Flagship score" (prestige) to a beer — from CUP medals. If a matching
## flagship exists it strengthens it; otherwise it accrues on the brand and can
## graduate the brand into a flagship on its own (medals earned it).
func add_prestige(brand: String, style: String, amount: float, notes: Array = []) -> void:
	for f in flagships:
		if str(f["brand"]) == brand or str(f["style"]) == style \
				or (int(f["scope"]) == Scope.FAMILY and str(f["family"]) == _family_of_style(style)):
			f["prestige"] = clampf(float(f.get("prestige", 0.0)) + amount, 0.0, 100.0)
			flagship_changed.emit()
			return
	brand_prestige[brand] = clampf(float(brand_prestige.get(brand, 0.0)) + amount, 0.0, 100.0)
	# Enough acclaim earns a flagship slot outright (if one is free).
	if float(brand_prestige[brand]) >= PRESTIGE_TO_FLAGSHIP and free_slots() > 0:
		var nf := _add(brand, style, Scope.BRAND, "medals")
		notes.append("🏅 %s has earned enough acclaim to become a flagship." % nf["name"])

func _make_name(f: Dictionary) -> String:
	match int(f["scope"]):
		Scope.STYLE:  return "%s — house %s" % [str(f["brand"]), _pretty(str(f["style"]))]
		Scope.FAMILY: return "%s — %s flagship" % [str(f["brand"]), _fam_disp(str(f["family"]))]
		_:            return str(f["brand"])

func scope_name(scope: int) -> String:
	match scope:
		Scope.STYLE:  return "Style"
		Scope.FAMILY: return "Family"
		_:            return "Brand"

func display_list() -> Array:
	var out: Array = []
	for f in flagships:
		out.append({
			"name":     str(f["name"]),
			"scope":    scope_name(int(f["scope"])),
			"style":    str(f["style"]),
			"prestige": int(round(float(f.get("prestige", 0.0)))),
			"habit":    int(round(float(f.get("habit", 0.0)))),
		})
	return out

func _family_rep(family: String) -> float:
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.has_method("family_score"):
		return brep.family_score(family)
	return 0.0

func _fam_disp(family: String) -> String:
	var brep = get_node_or_null("/root/BreweryReputation")
	if brep and brep.has_method("family_display"):
		return brep.family_display(family).to_lower()
	return family

func _pretty(style: String) -> String:
	return style.replace("_", " ").capitalize()

func _get_day() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("total_day_count"):
		return tm.total_day_count()
	return 0

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"flagships": flagships.duplicate(true),
		"host_year": host_year.duplicate(),
		"category_flagship_skill": category_flagship_skill,
		"brand_prestige": brand_prestige.duplicate(),
		"rotator_first_week": rotator_first_week.duplicate(),
		"penalized_batches": penalized_batches.duplicate(),
	}

func load_save_data(data: Dictionary) -> void:
	flagships = data.get("flagships", [])
	host_year = data.get("host_year", {})
	category_flagship_skill = bool(data.get("category_flagship_skill", false))
	brand_prestige = data.get("brand_prestige", {})
	rotator_first_week = data.get("rotator_first_week", {})
	penalized_batches = data.get("penalized_batches", [])
	# Backfill derived fields for older saves / safety.
	for f in flagships:
		if not f.has("habit"):
			f["habit"] = 0.0
		if not f.has("family"):
			f["family"] = _family_of_style(str(f.get("style", "")))
		if not f.has("scope"):
			f["scope"] = Scope.BRAND
		f["scope"] = int(f["scope"])
		if not f.has("prestige"):
			f["prestige"] = 0.0
		if not f.has("name"):
			f["name"] = _make_name(f)
