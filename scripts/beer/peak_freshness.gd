# peak_freshness.gd — when each beer is at its best, in days since it went into the bright
# tank (cases in a cold box age at half speed).
#
# Hazy beers fade in weeks, barleywines need a month before they're ready. The last few
# points of a beer's score (BeerQualityCalculator: anything over 94) only count in full
# while it's at its peak, so a FEST beer has to be brewed for the day.
class_name PeakFreshness

const HAZY := ["New England IPA", "Milkshake IPA", "Wet-Hopped IPA"]
const BARREL_SOUR := ["Barrel-Aged Sour"]      # wild beer keeps
const WHEAT := ["Hefeweizen", "American Wheat", "Belgian Witbier"]
## [first day, last day] by StyleSimilarity family.
const WINDOWS := {"hoppy": [0, 21], "crisp": [0, 42], "dark": [0, 42], "strong": [28, 168], "farmhouse": [0, 56], "sour": [0, 84]}
const YOUNG := 0.3        # share of those points a beer gets on day 0 when it needs aging

static func window(style: String) -> Array:
	if style in HAZY:
		return [0, 14]
	if style in WHEAT:
		return [0, 21]
	if style in BARREL_SOUR:
		return [0, 364]
	return WINDOWS.get(StyleSimilarity.family_of(style), [0, 42])

## 1 = at its peak, down to 0 when it's long past it.
static func at(style: String, days: float) -> float:
	var w := window(style)
	if days < float(w[0]):
		return lerpf(YOUNG, 1.0, days / float(w[0]))
	var fade := maxf(10.0, float(w[1] - w[0]) * 0.5)
	return clampf(1.0 - (days - float(w[1])) / fade, 0.0, 1.0)

## "young" / "peak" / "old"
static func state(style: String, days: float) -> String:
	var w := window(style)
	return "young" if days < float(w[0]) else ("old" if days > float(w[1]) else "peak")

## "Best in its first 14 days." / "Best from day 28 to day 168."
static func line(style: String) -> String:
	var w := window(style)
	return "Best in its first %d days." % w[1] if int(w[0]) == 0 else "Best from day %d to day %d." % [w[0], w[1]]

## For the tank and keg screens: "At its peak (day 5 of 14)".
static func status(style: String, days: float) -> String:
	var w := window(style)
	match state(style, days):
		"young": return "Still young (day %d, best from day %d)" % [int(days), w[0]]
		"old": return "Past its peak (day %d, was best until day %d)" % [int(days), w[1]]
	return "At its peak (day %d of %d)" % [int(days), w[1]]
