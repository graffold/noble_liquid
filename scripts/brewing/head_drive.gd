# head_drive.gd — what moves the filler's heads up and down (LineSim; seen in FillerCloseUp).
#
# own["align"]["drive"] is how the player set it up:
#   purge, fill, cap   which motor moves that row of heads: 0, 1 or 2
#   kinds              what each of the three motors is (KINDS)
# Rows on one motor share it: it only goes down for all of them at once, so they wait for each
# other. In return there's one thing less to buy, wear out and mend. Pressing a cap on takes real
# power, and more for every capper; purging and filling hardly any.
# A line without it (the ready-made ones) just works.
class_name HeadDrive

const KINDS := [
	{"name": "Air cylinder", "short": "Air", "price": 0, "power": 1.5, "life": 120, "about": "Cheap and light. Enough for purging, filling, or one capper."},
	{"name": "Electric motor", "short": "Electric", "price": 900, "power": 5.0, "life": 300, "about": "Presses up to 5 cappers, or 4 with purging and filling along with them, and lasts longer."},
	{"name": "Big press motor", "short": "Press", "price": 2600, "power": 15.0, "life": 400, "about": "Real power: 12 cappers at once, and everything else too."},
]
const NEEDS := {"purge": 0.06, "fill": 0.1, "cap": 1.0}        # power for each head
const FIX_S := 8.0                                             # someone mending one

static func fresh() -> Dictionary:
	return {"purge": 0, "fill": 1, "cap": 2, "kinds": [0, 0, 0]}

static func motor(d: Dictionary, h: String) -> int:
	return int(d[h])

static func kind(d: Dictionary, m: int) -> Dictionary:
	return KINDS[int(d["kinds"][m])]

## The rows of heads this motor moves.
static func rows(d: Dictionary, m: int) -> Array:
	return NEEDS.keys().filter(func(h: String) -> bool: return int(d[h]) == m)

static func price(d: Dictionary) -> int:
	var n := 0
	for m in 3:
		if not d.is_empty() and not rows(d, m).is_empty():
			n += int(kind(d, m)["price"])
	return n

## How much of its power it needs: over 1 is too much. `n` = how many heads each row has.
static func strain(d: Dictionary, m: int, n: Dictionary) -> float:
	var out := 0.0
	for h: String in rows(d, m):
		out += float(NEEDS[h]) * int(n[h])
	return out / float(kind(d, m)["power"])

## How likely a cap isn't pressed on tight.
static func loose(over: float) -> float:
	return clampf((over - 1.0) * 0.6, 0.0, 1.0)
