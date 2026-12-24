# cups_fests_database.gd
# CUPs and FESTs for Liquid Bliss.
#
# FESTs are the monthly single-theme COMPETITIONS — one per month, on the 3rd
# Saturday (day 21 of every 28-day month). Each FEST crowns one or more beer
# STYLES; winning one makes that style a flagship (see FlagshipTracker). Styles
# are stored as BeerStyleDatabase display names so they match BrewLog entries.
#
# CUPs are the larger award shows (kept as flavor / calendar events for now).
class_name CupsFestsDatabase

enum Kind { CUP, FEST }

## The 3rd Saturday lands on day 20 in every month. TimeManager's week starts
## Monday, so Saturdays fall on days 6/13/20/27 (28-day months = 4 whole weeks).
const FEST_DAY := 20

class Event:
	var event_name: String = ""
	var kind: int = Kind.CUP
	var season: String = ""     # "Winter" / "Spring" / "Summer" / "Fall"
	var month: int = 1          # 1–13 (Sol = month 7, between June and July)
	var day: int = 1
	var styles: Array = []      # BeerStyleDatabase display names this FEST crowns
	var restriction: String = ""  # CUP entry rule: "" = open, "dark", "barrel_aged"

static var _events: Array = []

## Styles a fest treats as one: players read "Any amber style", whichever they brew.
const AMBERS := ["Irish Amber Lager", "American Amber Ale", "Czech Amber Lager"]
const GROUPED := {"Irish FEST": {"label": "Any amber style", "styles": AMBERS}}

## A fest's styles as players read them: [{label, styles}].
static func style_groups(fest_name: String, styles: Array) -> Array:
	var g: Dictionary = GROUPED.get(fest_name, {})
	var out: Array = []
	var grouped := false
	for st in styles:
		if not g.is_empty() and st in g["styles"]:
			if not grouped:
				grouped = true
				out.append({"label": g["label"], "styles": (g["styles"] as Array).filter(func(x): return x in styles)})
			continue
		out.append({"label": str(st), "styles": [st]})
	return out

static func style_labels(fest_name: String, styles: Array) -> Array:
	return style_groups(fest_name, styles).map(func(x): return x["label"])

static func _make(n: String, k: int, season: String, m: int, d: int) -> Event:
	var e = Event.new()
	e.event_name = n
	e.kind   = k
	e.season = season
	e.month  = m
	e.day    = d
	return e

static func _fest(n: String, season: String, m: int, styles: Array) -> Event:
	var e = _make(n, Kind.FEST, season, m, FEST_DAY)
	e.styles = styles
	return e

## CUP on the last day (28) of month `m`. `restriction` "" = open to any style.
static func _cup(n: String, season: String, m: int, restriction: String = "") -> Event:
	var e = _make(n, Kind.CUP, season, m, 28)
	e.restriction = restriction
	return e

static func _build() -> void:
	_events = [
		# ── CUPs — prestige award shows. Enter any beer you've brewed; a couple
		# are style-restricted. Spaced across the year, each on the LAST day (28).
		_cup("Brew Town USA",           "Winter", 2),                  # Feb — open
		_cup("Stars & Steins Cup",      "Spring", 5),                  # May — open
		_cup("Continental Beer Cup",    "Summer", 8),                  # Jul — open
		_cup("Midnight Malt Cup",       "Fall",   11, "dark"),         # Oct — DARK only
		_cup("Wood & Barrel-Aged Beer", "Winter", 13, "barrel_aged"),  # Dec — BARREL-AGED only

		# ── FESTs — one per month, 3rd Saturday (day 21) ─────────────────────
		# Jan — big winter beers (St. Stout / Porter / Barleywine).
		_fest("Big FEST", "Winter", 1, [
			"American Stout", "American Porter", "American Barleywine",
			"Pastry Stout", "Barrel-Aged Stout", "Oatmeal Stout",
			"English Porter", "English Barleywine"]),
		# Feb — Valentine's fruited sours.
		_fest("Sweetheart Sour FEST", "Winter", 2, ["Fruited Sour"]),
		# Mar — St. Patrick's: Irish styles.
		_fest("Irish FEST", "Spring", 3, [
			"Dry Irish Stout", "Irish Red Ale", "Irish Amber Lager",
			"American Amber Ale", "Czech Amber Lager"]),
		# Apr — National Beer Day: pale ale.
		_fest("Pale FEST", "Spring", 4, ["American Pale Ale"]),
		# May — Cinco de Mayo: any lager.
		_fest("Lager FEST", "Spring", 5, [
			"American Light Lager", "American Lager", "Helles Lager",
			"Pilsner (German)", "Märzen", "Irish Amber Lager",
			"Czech Pale Lager", "Czech Amber Lager", "Czech Dark Lager"]),
		# Jun — start of summer: Kölsch.
		_fest("Kölsch FEST", "Summer", 6, ["Kölsch"]),
		# Sol — midsummer signature: hazy IPA.
		_fest("Hazy FEST", "Summer", 7, ["New England IPA", "Milkshake IPA"]),
		# Jul — farmhouse / patio season.
		_fest("Harvest FEST", "Summer", 8, ["Saison"]),
		# Aug — International IPA Day + hop harvest: fresh-hop IPA.
		_fest("Wet Hop FEST", "Summer", 9, ["Wet-Hopped IPA"]),
		# Sep — Oktoberfest: Märzen.
		_fest("OktoFEST", "Fall", 10, ["Märzen"]),
		# Oct — Halloween: pumpkin / spiced ale.
		_fest("Pumpkin FEST", "Fall", 11, ["Pumpkin Ale"]),
		# Nov — fall lager season: Czech lagers.
		_fest("Czech FEST", "Fall", 12, [
			"Czech Pale Lager", "Czech Amber Lager", "Czech Dark Lager"]),
		# Dec — Christmas: winter warmer.
		_fest("Xmas FEST", "Winter", 13, ["Winter Warmer"]),
	]

static func all_events() -> Array:
	if _events.is_empty():
		_build()
	return _events

static func all_cups() -> Array:
	var out = []
	for e in all_events():
		if e.kind == Kind.CUP:
			out.append(e)
	return out

static func all_fests() -> Array:
	var out = []
	for e in all_events():
		if e.kind == Kind.FEST:
			out.append(e)
	return out

## The FEST happening on a given month/day, or null. Used by FlagshipTracker.
static func fest_on(month: int, day: int) -> Event:
	for e in all_fests():
		if e.month == month and e.day == day:
			return e
	return null

## The CUP on a given month/day, or null. Used by CupTracker.
static func cup_on(month: int, day: int) -> Event:
	for e in all_cups():
		if e.month == month and e.day == day:
			return e
	return null

## A unique per-year key for a CUP's entries (CUPs recur every year).
static func cup_key(cup_name: String, year: int) -> String:
	return "%d:%s" % [year, cup_name]

const DAYS_PER_YEAR := 364   # 13 months × 28 days

## The next CUP or FEST on/after today (wraps around the year). Returns
## { event, name, kind ("CUP"/"FEST"), days_until, restriction, styles } or {}.
static func next_event(month: int, day: int) -> Dictionary:
	var cur_doy: int = (month - 1) * 28 + day
	var best: Event = null
	var best_days: int = 999999
	for e in all_events():
		var diff: int = (int(e.month) - 1) * 28 + int(e.day) - cur_doy
		if diff < 0:
			diff += DAYS_PER_YEAR
		if diff < best_days:
			best_days = diff
			best = e
	if best == null:
		return {}
	return {
		"event": best, "name": best.event_name,
		"kind": ("FEST" if best.kind == Kind.FEST else "CUP"),
		"days_until": best_days, "restriction": best.restriction, "styles": best.styles,
	}
