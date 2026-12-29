# still_types.gd — the stills you can put on the fire at the hidden valley, what each is good and bad at.
# MoonshineState (and DistilleryState, at the legal distillery) owns which one's in use; StillShop shows them side by side.
#   hearts   how much wider the good middle of the run gets (share of the run)
#   shift    where the hearts start, against a pot still (a column squeezes the heads together)
#   yield    how much of the alcohol comes back, against a pot still
#   flavor   how much of the mash's flavor carries over
#   clean / whiskey / fruit   quality points for vodka + gin / everything grain / fruit spirits
#   scale    water, battery and mashing time, against the 50 gallon pot
class_name StillTypes

const FIRST := "pot_50"

const KINDS := {
	"pot":     {"hearts": 0.0, "shift": 0.0, "yield": 1.0, "flavor": 1.0, "clean": 0.0, "whiskey": 0.0, "fruit": 0.0, "takes_thumper": true,
			"about": "A big copper kettle with an onion head. It lets everything through, so what you mash is what you taste.",
			"best": "Whiskey, bourbon and moonshine"},
	"alembic": {"hearts": -0.02, "shift": 0.0, "yield": 1.0, "flavor": 1.25, "clean": 0.0, "whiskey": 0.0, "fruit": 12.0, "takes_thumper": true,
			"about": "A round copper belly and a tall swan's neck. The old way to make brandy: gentle, slow and full of fruit.",
			"best": "Applejack, kirsch and every fruit brandy"},
	"column":  {"hearts": 0.14, "shift": -0.08, "yield": 1.08, "flavor": 0.45, "clean": 10.0, "whiskey": -30.0, "fruit": -30.0, "takes_thumper": false,
			"about": "A tall pipe full of plates. Every plate distills the spirit again, so it comes out clean and with little taste of its own.",
			"best": "Vodka and gin"},
}

const STILLS := {
	"pot_50":     {"kind": "pot", "name": "50 gallon pot still", "gal": 50.0, "price": 0, "fuel": 1, "minutes": 120.0, "smoke": 1.0, "scale": 1.0, "tankfuls": 1},
	"pot_100":    {"kind": "pot", "name": "100 gallon pot still", "gal": 100.0, "price": 2800, "fuel": 2, "minutes": 180.0, "smoke": 1.5, "scale": 1.5, "tankfuls": 2},
	"pot_200":    {"kind": "pot", "name": "200 gallon pot still", "gal": 200.0, "price": 7500, "fuel": 3, "minutes": 240.0, "smoke": 2.25, "scale": 2.25, "tankfuls": 4},
	"alembic_25": {"kind": "alembic", "name": "25 gallon alembic", "gal": 25.0, "price": 1400, "fuel": 1, "minutes": 180.0, "smoke": 0.75, "scale": 0.75, "tankfuls": 1},
	"alembic_50": {"kind": "alembic", "name": "50 gallon alembic", "gal": 50.0, "price": 3200, "fuel": 1, "minutes": 240.0, "smoke": 1.0, "scale": 1.0, "tankfuls": 1},
	"column_50":  {"kind": "column", "name": "50 gallon column still", "gal": 50.0, "price": 4500, "fuel": 1, "minutes": 90.0, "smoke": 0.75, "scale": 1.0, "tankfuls": 1},
	"column_100": {"kind": "column", "name": "100 gallon column still", "gal": 100.0, "price": 9000, "fuel": 2, "minutes": 120.0, "smoke": 1.1, "scale": 1.5, "tankfuls": 2},
	# far too big to hide: only at the legal distillery
	"column_200": {"kind": "column", "name": "200 gallon column still", "gal": 200.0, "price": 17000, "fuel": 3, "minutes": 150.0, "smoke": 1.6, "scale": 2.0, "tankfuls": 4, "legal": true},
}

## A second, smaller barrel in the line. The hot vapor bubbles through it and distills once more.
const THUMPER_PRICE := 700.0
const THUMPER_MINUTES := 30.0
const THUMPER_HEARTS := 0.05
const THUMPER_YIELD := 1.06
const THUMPER_FLAVOR := 0.85

static func get_still(id: String) -> Dictionary:
	var s: Dictionary = STILLS.get(id, STILLS[FIRST])
	return s.merged(KINDS[s.kind])

## Quality points this still adds to a spirit: `style` is a natural style, or "vodka" / "gin".
static func quality_for(s: Dictionary, style: String) -> float:
	if style in ["vodka", "gin"]:
		return float(s.clean)
	return float(s.fruit) if Moonshine.BRANDY_FOR.values().has(style) else float(s.whiskey)

static func hours_text(minutes: float) -> String:
	return "%s h" % str(snappedf(minutes / 60.0, 0.1)).trim_suffix(".0")

static func picture(id: String, thumper: bool = false, lit: bool = false) -> String:
	return "%s%s%s" % [id if STILLS.has(id) else FIRST, "_thump" if thumper else "", "_lit" if lit else ""]

## Jars of hearts from a full pot of ordinary (14 °P) wash and a good mash.
static func full_jars(s: Dictionary) -> int:
	var gal: float = float(s.gal) * 0.86 * Moonshine.TARGET_PLATO * Moonshine.PLATO_TO_ABV * Moonshine.STILL_RECOVERY / Moonshine._abv_between(0.0, 1.0)
	return int(gal * float(s.yield) * (Moonshine.hearts_width(0.8) + float(s.hearts)) / Moonshine.QUART_GAL)

static func pros(s: Dictionary, legal: bool = false) -> Array:
	var out: Array = []
	match str(s.kind):
		"pot":
			out = ["Keeps all the flavor of the mash", "Any whiskey can reach 5★"]
		"alembic":
			out = ["Fruit spirits score %d points higher" % int(s.fruit), "Carries %d%% more flavor than a pot still" % roundi((float(s.flavor) - 1.0) * 100.0)]
		"column":
			out = ["Vodka and gin score %d points higher" % int(s.clean), "The good part of the run is much wider, so cuts are easy", "Fast: %s a run" % hours_text(s.minutes)]
	if float(s.gal) > 50.0:
		out.append("About %d good jars from a full pot" % full_jars(s))
	if float(s.smoke) < 1.0 and not legal:
		out.append("Less smoke than the first pot still")
	return out

static func cons(s: Dictionary, legal: bool = false) -> Array:
	var out: Array = []
	match str(s.kind):
		"pot":
			out = ["The cuts are all up to you"]
		"alembic":
			out = ["Slow: %s a run" % hours_text(s.minutes), "The good part of the run is a little narrower", "No better than a pot still for whiskey"]
		"column":
			out = ["Strips more than half the flavor", "Whiskey stops at 4★ and fruit brandy at 3★", "Can't take a thumper"]
	if float(s.gal) < 50.0:
		out.append("Small: about %d good jars from a full pot" % full_jars(s))
	if legal:                                # nobody minds the smoke, the gas is on a meter and there's town water
		return out
	if float(s.smoke) > 1.0:
		out.append("More smoke: +%d suspicion by day, +%d at night" % [roundi(Moonshine.SUS_SMOKE_DAY * float(s.smoke)), roundi(Moonshine.SUS_SMOKE_NIGHT * float(s.smoke))])
	if int(s.fuel) > 1:
		out.append("Burns %d charred wood a run" % int(s.fuel))
	if int(s.tankfuls) > Moonshine.TANK_FILLS:
		out.append("Needs a battery pump at the spring")
	elif int(s.tankfuls) > 1:
		out.append("Takes %d tankfuls of water for each job" % int(s.tankfuls))
	return out

## The spider chart: 0-1 on every spoke, more is better.
const SPOKES := ["flavor", "easy_cuts", "size", "speed", "low_smoke", "vodka_and_gin", "fruit"]
static func spokes(s: Dictionary) -> Dictionary:
	return {"flavor": float(s.flavor) * 0.8, "easy_cuts": 0.45 + float(s.hearts) * 3.0, "size": sqrt(float(s.gal) / 200.0),
			"speed": clampf(1.2 - float(s.minutes) / 300.0, 0.1, 1.0), "low_smoke": clampf(1.15 - float(s.smoke) * 0.45, 0.1, 1.0),
			"vodka_and_gin": 0.5 + float(s.clean) * 0.05, "fruit": clampf(0.6 + float(s.fruit) * 0.033 if float(s.fruit) > 0.0 else 0.6 + float(s.fruit) * 0.013, 0.1, 1.0)}
