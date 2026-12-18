# sku_lineup.gd — Autoload singleton ("SkuLineup").
#
# The brewery's PACKAGED lineup: which beers you can can or bottle and sell to
# stores. An SKU is a BEER (cans and bottles both). Kegs are never limited — any
# beer goes in kegs and sells anywhere.
#
#   • Slot 1 is the FLAGSHIP, always. Until FlagshipTracker has earned you one,
#     it holds your MAIN BEER (you pick it; the first beer you package claims it).
#     When a real flagship is earned it takes slot 1 and the old main beer moves
#     to a free slot (or retires if there's none).
#   • The other slots take any beer. Each is TAGGED by what's in it: Seasonal (a
#     style with a season), Core (stayed in the lineup CORE_WEEKS and sells), or
#     New (a rotating beer — keep it long enough and it becomes Core).
#   • SWAP a beer out (once per slot per SWAP_COOLDOWN_DAYS): it can't be packaged
#     or sold to stores any more. Its leftover cans/bottles go to the taproom &
#     to-go cooler only, or are dumped — your call. Shops that carried it in
#     cases switch to the beer that replaced it.
#   • SEASONS: a seasonal style sells faster in its season and sags after it.
#   • STORES want a minimum lineup (market 1, bottle shop 3, grocery 4) and order
#     more cases the bigger your lineup is (shelf facings).
#   • SLOTS start at START_SLOTS and grow to MAX_SLOTS. Every Sunday a LINEUP SCORE
#     (fill rate on SKU orders, freshness of SKU stock, reputation) is taken:
#     GOOD_WEEKS_TO_EARN good weeks in a row (+ the reputation for that slot)
#     earns a slot; BAD_WEEKS_TO_LOSE bad weeks (warning first) loses one.
extends Node

signal lineup_changed

const START_SLOTS: int = 6         # user 12-17: start with 6 beer brands to can / bottle (was 2)
const MAX_SLOTS: int = 12
## Reputation needed for slot N (index = slot count you'd go UP to).
const SLOT_REP := { 3: 25.0, 4: 35.0, 5: 45.0, 6: 50.0, 7: 55.0, 8: 62.0, 9: 68.0, 10: 74.0, 11: 80.0, 12: 86.0 }
const SWAP_COOLDOWN_DAYS: int = 7
const CORE_WEEKS: int = 6
const CORE_PACE: float = 0.85         # "taking off": shops sell it at least this fast
const GOOD_SCORE: float = 70.0
const BAD_SCORE: float = 40.0
const GOOD_WEEKS_TO_EARN: int = 4
const BAD_WEEKS_TO_WARN: int = 2
const BAD_WEEKS_TO_LOSE: int = 4
const FRESH_DAYS: int = 56            # packaged cases older than this count as stale
const DUMP_PENALTY_CASES: float = 20.0   # dumping this many cases in a week = half the freshness score
## Store types that won't carry you below this many SKUs (cases-only shops).
const MIN_LINEUP := { "market": 1, "bottle_shop": 3, "chain_grocery": 4 }
const FACING_BONUS: float = 0.08      # extra cases per SKU above the store's minimum
const FACING_MAX: float = 1.4
const IN_SEASON_MULT: float = 1.2
const JUST_ENDED_MULT: float = 0.75   # the season right after a seasonal style's own
const OFF_SEASON_MULT: float = 0.6

## TimeManager months (13: Jan..Jun, Sol, Jul, Aug, Sep, Oct, Nov, Dec) → season.
const SEASON_OF_MONTH := { 13: "winter", 1: "winter", 2: "winter", 3: "spring", 4: "spring", 5: "spring",
	6: "summer", 7: "summer", 8: "summer", 9: "summer", 10: "fall", 11: "fall", 12: "fall" }
const SEASON_ORDER := ["winter", "spring", "summer", "fall"]
## Style keywords → season (checked in order, so "Maibock"/"Doppelbock" win over "Bock").
const STYLE_SEASONS := [
	["Maibock", "spring"], ["Doppelbock", "winter"], ["Oktoberfest", "fall"], ["Märzen", "fall"], ["Marzen", "fall"],
	["Festbier", "fall"], ["Pumpkin", "fall"], ["Harvest", "fall"], ["Wet-Hop", "fall"], ["Wet Hop", "fall"],
	["Winter", "winter"], ["Christmas", "winter"], ["Spiced", "winter"], ["Barleywine", "winter"], ["Barley Wine", "winter"],
	["Old Ale", "winter"], ["Scotch", "winter"], ["Stout", "winter"], ["Porter", "winter"],
	["Bock", "spring"], ["Irish Red", "spring"], ["Saison", "spring"], ["Bière de Garde", "spring"], ["Biere de Garde", "spring"],
	["Hefeweizen", "summer"], ["Witbier", "summer"], ["Kölsch", "summer"], ["Kolsch", "summer"], ["Gose", "summer"],
	["Berliner", "summer"], ["Radler", "summer"], ["Shandy", "summer"], ["Fruit", "summer"], ["Wheat", "summer"],
	["Mexican", "summer"],
]

var slot_count: int = START_SLOTS
## slots[0] = flagship / main beer; "" = empty slot.
var slots: Array = []
var last_swap_day: Array = []        # per slot: TimeManager.total_day_count() of the last swap (-999 = never)
var added_day: Dictionary = {}       # beer -> day it joined the lineup
var retired: Dictionary = {}         # beer -> "taproom" | "dump"
var good_streak: int = 0
var bad_streak: int = 0
var last_score: float = -1.0
var last_parts: Dictionary = {}      # {fill, fresh, rep} of the last scored week
var dumped_this_week: int = 0
var house_beers: Array = []          # day-1 house beers on shelves (no slot) — see add_house_beer

func _ready() -> void:
	_fit_slots()

func _fit_slots() -> void:
	while slots.size() < slot_count:
		slots.append("")
		last_swap_day.append(-999)
	while slots.size() > slot_count:
		slots.pop_back()
		last_swap_day.pop_back()

func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return int(tm.total_day_count()) if tm and tm.has_method("total_day_count") else 0

# ── Queries ──────────────────────────────────────────────────────────────────

## Is this beer in the packaged lineup (can be canned / bottled / sold to stores in cases)?
## House beers count — their day-1 cases still sell to shops — but use no slot.
func is_sku(beer: String) -> bool:
	return beer != "" and (slots.has(beer) or house_beers.has(beer))

## Beers on store shelves (your slots + any house beer still in stock) — what a
## shop's "minimum line up" looks at.
func count() -> int:
	var n := house_beers.size()
	for b in slots:
		if str(b) != "":
			n += 1
	return n

## The brewery's day-1 beers (StarterBrands). Not the player's recipes, so they
## sit OUTSIDE the slots (user 12-17: "it should not count") and drop off once
## their cases are gone.
func add_house_beer(beer: String) -> void:
	if beer == "" or house_beers.has(beer):
		return
	var i := slots.find(beer)
	if i >= 0:
		slots[i] = ""                 # an old save had it in a slot — give the slot back
	house_beers.append(beer)
	lineup_changed.emit()

func is_house_beer(beer: String) -> bool:
	return house_beers.has(beer)

## Nightly: a house beer whose cans / bottles are all sold leaves the shelves.
func _retire_sold_out_house_beers() -> Array:
	var notes: Array = []
	if house_beers.is_empty():
		return notes
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null or not va.has_method("stock_by_beer"):
		return notes
	var stock: Dictionary = va.stock_by_beer()
	for b in house_beers.duplicate():
		if int((stock.get(b, {}) as Dictionary).get("cases", 0)) <= 0:
			house_beers.erase(b)
			notes.append("The last %s cases are gone — it's off the store shelves." % b)
			lineup_changed.emit()
	return notes

func lineup() -> Array:
	return slots.filter(func(b): return str(b) != "")

## The flagship FlagshipTracker has earned (brand name), or "".
func earned_flagship() -> String:
	var ft = get_node_or_null("/root/FlagshipTracker")
	if ft and ft.get("flagships") != null and not (ft.flagships as Array).is_empty():
		return str(ft.flagships[0].get("brand", ""))
	return ""

func style_of(beer: String) -> String:
	var rl = get_node_or_null("/root/RecipeLibrary")
	if rl:
		for r in rl.get_all_recipes():
			if str(r.get("name", "")) == beer:
				return str(r.get("style", ""))
	return ""

func season_now() -> String:
	var tm = get_node_or_null("/root/TimeManager")
	return SEASON_OF_MONTH.get(int(tm.month) if tm else 1, "winter")

## The season a style belongs to, or "" (sells the same all year).
static func style_season(style: String) -> String:
	for kw in STYLE_SEASONS:
		if style.findn(str(kw[0])) >= 0:
			return str(kw[1])
	return ""

## How a style's season changes its pace right now (1.0 = no season).
func season_mult(style: String) -> float:
	var s := style_season(style)
	if s == "":
		return 1.0
	var now := season_now()
	if s == now:
		return IN_SEASON_MULT
	var after: String = SEASON_ORDER[(SEASON_ORDER.find(s) + 1) % SEASON_ORDER.size()]
	return JUST_ENDED_MULT if now == after else OFF_SEASON_MULT

func weeks_in(beer: String) -> int:
	return maxi(0, (_today() - int(added_day.get(beer, _today()))) / 7)

## Average sell pace of this beer at the shops carrying it last week (-1 = no data).
func beer_pace(beer: String) -> float:
	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return -1.0
	var tot := 0.0
	var n := 0
	for id in va.venues:
		var v: Dictionary = va.venues[id]
		if v["beer"] == beer and va.is_active(v) and (v.get("last", {}) as Dictionary).has("pace"):
			tot += float(v["last"]["pace"])
			n += 1
	return tot / n if n > 0 else -1.0

## "Flagship" / "Main beer" / "Seasonal" / "Core" / "New"
func tag(slot_i: int) -> String:
	var beer: String = str(slots[slot_i]) if slot_i < slots.size() else ""
	if slot_i == 0:
		return "Flagship" if beer != "" and beer == earned_flagship() else "Main beer"
	if beer == "":
		return ""
	if style_season(style_of(beer)) != "":
		return "Seasonal"
	var p := beer_pace(beer)
	if weeks_in(beer) >= CORE_WEEKS and (p < 0.0 or p >= CORE_PACE):
		return "Core"
	return "New"

func min_lineup(venue_type: String) -> int:
	return int(MIN_LINEUP.get(venue_type, 0))

## Bigger lineup = more shelf facings = more cases per order (cases-only shops).
func facings_mult(venue_type: String) -> float:
	if not MIN_LINEUP.has(venue_type):
		return 1.0
	return clampf(1.0 + FACING_BONUS * float(count() - min_lineup(venue_type)), 1.0, FACING_MAX)

## Days until this slot can be swapped again (0 = now).
func swap_wait(slot_i: int) -> int:
	if slot_i < 0 or slot_i >= last_swap_day.size():
		return 0
	return maxi(0, int(last_swap_day[slot_i]) + SWAP_COOLDOWN_DAYS - _today())

## Reputation needed for the next slot (or -1 at the cap).
func next_slot_rep() -> float:
	return float(SLOT_REP.get(slot_count + 1, -1.0))

# ── Changing the lineup ──────────────────────────────────────────────────────

## The packaging line asks before canning / bottling `beer`. A beer already in the
## lineup is fine; otherwise it claims an EMPTY slot (the main-beer slot first).
## Returns { ok, note } — ok false = the lineup is full, swap something out first.
func claim_for_packaging(beer: String) -> Dictionary:
	if beer == "":
		return { "ok": true, "note": "" }
	if is_sku(beer):
		return { "ok": true, "note": "" }
	if retired.has(beer):
		retired.erase(beer)            # brewing an old SKU again: it can come back if there's room
	var i := slots.find("")
	if i < 0:
		return { "ok": false, "note": "%s isn't in your Beer Line Up and all %d slots are full — swap a beer out on the computer (Beer Line Up) to can or bottle it. (Kegs are always fine.)" % [beer, slot_count] }
	_put(i, beer)
	return { "ok": true, "note": "%s joined your Beer Line Up (%s slot)." % [beer, "main beer" if i == 0 else "slot %d" % (i + 1)] }

func _put(i: int, beer: String) -> void:
	slots[i] = beer
	if not added_day.has(beer):
		added_day[beer] = _today()
	lineup_changed.emit()

## Before FlagshipTracker earns a flagship, slot 1 holds the beer YOU pick.
func set_main_beer(beer: String, disposal: String = "taproom") -> String:
	if earned_flagship() != "":
		return "Slot 1 is your flagship (%s) — earned, not picked." % earned_flagship()
	return swap(0, beer, disposal)

## Put `beer` in a slot. The beer it replaces retires from packaging + stores:
## `disposal` "taproom" (leftovers sell at the taproom / to-go only) or "dump".
## Returns "" or why not.
func swap(slot_i: int, beer: String, disposal: String = "taproom") -> String:
	if slot_i < 0 or slot_i >= slots.size():
		return "No such slot."
	if beer == "":
		return "Pick a beer."
	var old: String = str(slots[slot_i])
	if old == beer:
		return ""
	if slots.has(beer):
		return "%s is already in your lineup." % beer
	if slot_i == 0 and earned_flagship() != "" and beer != earned_flagship():
		return "Slot 1 is your flagship (%s)." % earned_flagship()
	if old != "" and swap_wait(slot_i) > 0:
		return "You changed this slot recently — %d more day(s)." % swap_wait(slot_i)
	_put(slot_i, beer)
	retired.erase(beer)
	if old != "":
		last_swap_day[slot_i] = _today()
		_retire(old, disposal, beer)
	return ""

## Take a beer out of the lineup: shops carrying it in cases switch to `replacement`.
func _retire(old: String, disposal: String, replacement: String = "") -> int:
	added_day.erase(old)
	retired[old] = "dump" if disposal == "dump" else "taproom"
	var dumped := 0
	if disposal == "dump":
		dumped = dump(old)
	var va = get_node_or_null("/root/VenueAccounts")
	if va and replacement != "":
		for id in va.venues:
			var v: Dictionary = va.venues[id]
			if v["beer"] == old and va.is_active(v) and not bool(VenueAccounts.TYPES[v["type"]]["draft"]):
				va.set_beer(id, replacement)
	lineup_changed.emit()
	return dumped

## Dump a retired beer's leftover cans / bottles. Returns cases dumped.
func dump(beer: String) -> int:
	var va = get_node_or_null("/root/VenueAccounts")
	var n: int = int(va._take_cases(beer, 100000)) if va else 0
	dumped_this_week += n
	if retired.has(beer):
		retired[beer] = "dump"
	lineup_changed.emit()
	return n

## Slot 1 follows an earned flagship. Returns notes.
func sync_flagship() -> Array:
	var notes: Array = []
	var fs := earned_flagship()
	if fs == "" or (slots.size() > 0 and slots[0] == fs):
		return notes
	var old_main: String = str(slots[0])
	var where := slots.find(fs)
	if where > 0:
		slots[where] = ""              # it moves up from its free slot
	_put(0, fs)
	retired.erase(fs)
	notes.append("🏅 %s is your flagship now — it holds slot 1 of your Beer Line Up." % fs)
	if old_main != "" and old_main != fs:
		var free := slots.find("")
		if free > 0:
			slots[free] = old_main
			notes.append("%s moved from main beer to slot %d." % [old_main, free + 1])
		else:
			_retire(old_main, "taproom")
			notes.append("No free slot for %s — it left the lineup (leftovers: taproom & to-go only)." % old_main)
	lineup_changed.emit()
	return notes

# ── The weekly lineup score (Sunday night) ───────────────────────────────────

## Called every night from the end-of-day flow (after VenueAccounts). Sunday
## scores the week. Returns { notes: [String] }.
func process_day() -> Dictionary:
	var notes: Array = sync_flagship()
	notes.append_array(_retire_sold_out_house_beers())
	var tm = get_node_or_null("/root/TimeManager")
	if tm and int(tm.day_of_week()) == VenueAccounts.WEEK_CLOSE_WEEKDAY:
		notes.append_array(score_week())
	return { "notes": notes }

## Fill rate on SKU case orders, freshness of SKU stock, reputation → 0..100.
## Grows or shrinks the lineup. Returns notes.
func score_week() -> Array:
	var notes: Array = []
	var va = get_node_or_null("/root/VenueAccounts")
	var orders := 0
	var shorts := 0
	if va:
		for id in va.venues:
			var v: Dictionary = va.venues[id]
			if not va.is_active(v) or not is_sku(str(v["beer"])):
				continue
			var last: Dictionary = v.get("last", {})
			if float(VenueAccounts.TYPES[v["type"]]["cases"]) <= 0.0 or last.is_empty():
				continue
			orders += 1
			if bool(last.get("short", false)):
				shorts += 1
	var fresh_cases := 0
	var stale_cases := 0
	for p in get_tree().get_nodes_in_group("pallets"):
		if not p.has_meta("packaged_beer_data") or int(p.get("cargo_qty")) <= 0:
			continue
		var d: Dictionary = p.get_meta("packaged_beer_data")
		if not is_sku(str(d.get("recipe_name", ""))):
			continue
		if int(d.get("days_since_packaged", 0)) > FRESH_DAYS:
			stale_cases += int(p.get("cargo_qty"))
		else:
			fresh_cases += int(p.get("cargo_qty"))
	var dumped := dumped_this_week
	dumped_this_week = 0
	if orders == 0 and fresh_cases + stale_cases == 0 and dumped == 0:
		return notes                   # nothing packaged moving yet: the week doesn't count either way
	var fill: float = 1.0 - float(shorts) / float(orders) if orders > 0 else 1.0
	var fresh: float = 1.0
	if fresh_cases + stale_cases > 0:
		fresh -= float(stale_cases) / float(fresh_cases + stale_cases)
	fresh = clampf(fresh - 0.5 * minf(1.0, float(dumped) / DUMP_PENALTY_CASES), 0.0, 1.0)
	var brep = get_node_or_null("/root/BreweryReputation")
	var rep: float = float(brep.overall) if brep else 30.0
	var repf: float = clampf(rep / 60.0, 0.0, 1.0)
	last_score = 100.0 * (0.5 * fill + 0.3 * fresh + 0.2 * repf)
	last_parts = { "fill": fill, "fresh": fresh, "rep": rep, "orders": orders, "shorts": shorts,
		"stale": stale_cases, "dumped": dumped }
	notes.append("Lineup score %d/100 — orders filled %d%% · fresh stock %d%% · reputation %d." % [
		int(round(last_score)), int(round(fill * 100.0)), int(round(fresh * 100.0)), int(rep)])
	if last_score >= GOOD_SCORE:
		bad_streak = 0
		good_streak += 1
		if slot_count < MAX_SLOTS:
			var need_rep := next_slot_rep()
			if good_streak >= GOOD_WEEKS_TO_EARN and rep >= need_rep:
				slot_count += 1
				good_streak = 0
				_fit_slots()
				notes.append("🎉 New Beer Line Up slot! Your line up can hold %d beers now." % slot_count)
				lineup_changed.emit()
			elif good_streak >= GOOD_WEEKS_TO_EARN:
				notes.append("Good run — the next line up slot needs reputation %d." % int(need_rep))
			else:
				notes.append("Good week (%d of %d toward a new slot)." % [good_streak, GOOD_WEEKS_TO_EARN])
	elif last_score < BAD_SCORE:
		good_streak = 0
		bad_streak += 1
		if bad_streak >= BAD_WEEKS_TO_LOSE and slot_count > START_SLOTS:
			var gone: String = str(slots[slot_count - 1])
			slot_count -= 1
			_fit_slots()
			bad_streak = 0
			if gone != "":
				_retire(gone, "taproom")
			notes.append("✖ Lost a Beer Line Up slot (stores ran dry / stock went stale). %s" % (
				("%s left the lineup — leftovers sell at the taproom & to-go only." % gone) if gone != "" else ""))
			lineup_changed.emit()
		elif bad_streak >= BAD_WEEKS_TO_WARN:
			notes.append("⚠ Rough weeks for your line up — %d more like this and you lose a slot." % (BAD_WEEKS_TO_LOSE - bad_streak))
	else:
		good_streak = 0
		bad_streak = 0
	return notes

# ── Save / Load ──────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return { "slot_count": slot_count, "slots": slots.duplicate(), "last_swap_day": last_swap_day.duplicate(),
		"added_day": added_day.duplicate(), "retired": retired.duplicate(), "good_streak": good_streak,
		"bad_streak": bad_streak, "last_score": last_score, "last_parts": last_parts.duplicate(),
		"dumped_this_week": dumped_this_week, "house_beers": house_beers.duplicate() }

func load_save_data(data: Dictionary) -> void:
	# never below the starting 6 (older saves started at 2 — user 12-17)
	slot_count = clampi(maxi(int(data.get("slot_count", START_SLOTS)), START_SLOTS), 1, MAX_SLOTS)
	house_beers = (data.get("house_beers", []) as Array).duplicate()
	slots = (data.get("slots", []) as Array).duplicate()
	last_swap_day = (data.get("last_swap_day", []) as Array).duplicate()
	added_day = (data.get("added_day", {}) as Dictionary).duplicate()
	retired = (data.get("retired", {}) as Dictionary).duplicate()
	good_streak = int(data.get("good_streak", 0))
	bad_streak = int(data.get("bad_streak", 0))
	last_score = float(data.get("last_score", -1.0))
	last_parts = (data.get("last_parts", {}) as Dictionary).duplicate()
	dumped_this_week = int(data.get("dumped_this_week", 0))
	while last_swap_day.size() < slots.size():
		last_swap_day.append(-999)
	_fit_slots()
	# Older saves: the day-1 house beers sat in slots — move them out of the way.
	for b in [StarterBrands.PALE, StarterBrands.SAISON]:
		if slots.has(b):
			add_house_beer(b)
