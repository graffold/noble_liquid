# brand_knowledge.gd — how well you know one of your own beers.
#
# Every time you brew a brand you get a little better at it, and that's worth a few points
# in the beer score (BeerQualityCalculator.know_adj). BrewLog.register_brew stamps
# "brand_brews" on each batch: which brew of that brand this is (1 = the first).
# "Black Harbor v2" is still Black Harbor: improving a recipe doesn't start you over.
class_name BrandKnowledge

const KNOWN_BREWS := 5        # by now you know the beer well…
const KNOWN_PTS := 2.0        # …which with the right water makes an 85
const MASTER_BREWS := 15      # you could brew it in your sleep
const MASTER_PTS := 3.5

static func points(brews: int) -> float:
	if brews <= KNOWN_BREWS:
		return KNOWN_PTS * clampf(float(brews - 1) / (KNOWN_BREWS - 1), 0.0, 1.0)
	return lerpf(KNOWN_PTS, MASTER_PTS, clampf(float(brews - KNOWN_BREWS) / (MASTER_BREWS - KNOWN_BREWS), 0.0, 1.0))

## "Black Harbor v3" → "Black Harbor".
static func base_name(beer: String) -> String:
	var at := beer.rfind(" v")
	return beer.left(at) if at > 0 and beer.substr(at + 2).is_valid_int() else beer

## How many times this brand is in the brew log.
static func count(brews: Array, beer: String) -> int:
	var n := 0
	for b in brews:
		if base_name(str(b.get("beer_name", ""))) == base_name(beer):
			n += 1
	return n

## For the tank screen: "Brew 3 of this beer  (+1.0)".
static func line(brews: int) -> String:
	return "Brew %d of this beer%s  (%+.1f)" % [brews, ", you know it well" if brews >= KNOWN_BREWS else "", points(brews)]
