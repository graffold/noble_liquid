# head_align.gd — are they standing under the heads? (LineSim's filler; seen in FillerCloseUp)
#
# own["align"] is how the player set it up:
#   gate    what stops a row in place (GATES)
#   pitch   mm between two heads. They stand against each other, so it should be one's width:
#           a small mistake adds up along the row
#   side    mm the railings stand off the middle of the heads
#   settle  seconds they get to stop wobbling
#   eyes    which places have a sensor (EYES): nothing starts until each one sees something there
#   foam    seconds from full to capped. Beer foams up when the tube leaves it; a cap that comes
#           down on foam shuts no air in, one that's too early or too late does
#   jet     a fine water jet at the cappers makes it foam again
#   drive   what moves the heads (HeadDrive)
#   guides  bells on the heads that nudge a mouth into line
# Nothing can wait for ever: a purged one lets air back in (leaked), a full one takes it up while
# it stands open (open_air). So a hold-up anywhere further on costs beer here.
# A line without it (the ready-made ones) is always lined up.
#
# Each row of heads keeps where it all stood when it last started: off = mm along the line, by
# head (0 = the one nearest the way out), miss = that head missed.
class_name HeadAlign

const GATES := [
	{"name": "No gate", "price": 0, "slip": 0.25, "wobble": 1.8, "about": "They just pile up against each other. Hardly ever still, and often one too many."},
	{"name": "Gate on a timer", "price": 0, "slip": 0.03, "wobble": 1.0, "about": "Opens for so many seconds. Now and then one too many gets through, and more often on a fast belt."},
	{"name": "Gate with a counter", "price": 700, "slip": 0.002, "wobble": 1.0, "about": "A sensor counts them past and shuts it on the right one. A miscount is rare."},
	{"name": "Two gates that count", "price": 1600, "slip": 0.0, "wobble": 0.7, "about": "One before and one after, both counting. The row is held at both ends and never miscounts."},
	{"name": "Star wheel", "price": 2400, "slip": 0.0, "wobble": 0.35, "about": "Each pocket takes one, so it counts them in by turning. It holds each one in place, so they hardly wobble."},
]
const LAST := 1                    # in EYES: the last one in stands against the rest, so if it's there they all are
const EYES := [
	{"name": "No sensors", "price": 0, "about": "Nothing checks. The heads come down when the time you set is up."},
	{"name": "On the last one", "price": 200, "about": "They all stand the same way apart, so once the last %s is in place the rest should be too. It can't tell if one of the others still wobbles."},
	{"name": "On every one", "price": 600, "about": "One at every head. Nothing starts until they all see a %s standing still."},
]
const GUIDES_PRICE := 900
const JET_PRICE := 1500
const FOAM_UP := 0.5               # seconds until the foam is at the top
const FOAM_STAYS := 0.15           # ...how long it stays there
const FOAM_FALLS := 1.0            # ...and until it's all gone again
const FOAM_MOST := 1.5             # the longest the player can wait
const PURGE_HOLDS := 6.0           # seconds a purged one stays full of CO2 while it waits for beer
const PURGE_GONE := 10.0           # ...and then until it's full of air again
const OPEN_HOLDS := 5.0            # seconds a full one can stand open before the beer itself takes up air
const OPEN_GONE := 12.0            # ...and then until it couldn't be worse. No foam jet helps against that
const STAR := 4                    # the star wheel, in GATES
const SEES := 9.0                  # mm off that a sensor still calls "here"
const OFF_MOST := 6.0              # how far the player can set pitch and side wrong
const SETTLE_MOST := 1.2
const CALMS := 0.16                # seconds for the wobble to drop to a third
const CLEAR_S := 4.0               # someone putting a miscounted row right

static func fresh(bottle: bool) -> Dictionary:
	return {"gate": 1, "pitch": width(bottle) + 0.5, "side": 1.0, "settle": 0.3, "foam": 0.2, "eyes": 0, "guides": false, "jet": false, "drive": HeadDrive.fresh()}

static func width(bottle: bool) -> float:
	return 61.0 if bottle else 66.0

## How far off a head can be and still hit: a bottle's mouth is small, a can's is wide open, but
## the lid has to sit just right on both.
static func forgives(h: String, bottle: bool, a: Dictionary) -> float:
	return (3.0 if h == "cap" else (4.0 if bottle else 9.0)) + (4.0 if a["guides"] else 0.0)

static func price(a: Dictionary) -> int:
	if a.is_empty():
		return 0
	return int(GATES[int(a["gate"])]["price"]) + int(EYES[int(a["eyes"])]["price"]) + (GUIDES_PRICE if a["guides"] else 0) + (JET_PRICE if a.get("jet", false) else 0) + HeadDrive.price(a.get("drive", {}))

## Does a sensor look at place `k` of the `n` in a row?
static func watched(a: Dictionary, k: int, n: int) -> bool:
	return int(a["eyes"]) > LAST or (int(a["eyes"]) == LAST and k == n - 1)

## How likely a row is to be let in one too many.
static func slips(a: Dictionary, speed: float) -> float:
	return float(GATES[int(a["gate"])]["slip"]) * maxf(speed / 70.0, 0.5)

## mm the wobble still swings, `still` seconds after they stopped. Cans are lighter.
static func wobble(a: Dictionary, bottle: bool, speed: float, still: float) -> float:
	return (10.0 if bottle else 14.0) * speed / 70.0 * float(GATES[int(a["gate"])]["wobble"]) * exp(-still / CALMS)

## mm along the line for head `k` once it's all still. The crowner's own stop is the last gate.
static func along(a: Dictionary, bottle: bool, h: String, k: int, slipped: bool) -> float:
	return (float(a["pitch"]) - width(bottle)) * k + (width(bottle) * 0.5 if slipped and h != "cap" else 0.0)

static func missed(a: Dictionary, bottle: bool, h: String, off: float) -> bool:
	return Vector2(off, float(a["side"])).length() > forgives(h, bottle, a)

## How far up the neck the foam is, `t` seconds after filling: 1 = at the top.
static func foam(t: float) -> float:
	if t < FOAM_UP:
		return clampf(t / FOAM_UP, 0.0, 1.0)
	return clampf(1.0 - (t - FOAM_UP - FOAM_STAYS) / FOAM_FALLS, 0.0, 1.0)

## How much air it has in it when it's closed `t` seconds after filling: in the room above the
## beer (foam pushes that out), and what the beer itself took up standing open.
static func air_in(a: Dictionary, t: float) -> float:
	return 1.0 - (1.0 if a.get("jet", false) else foam(t)) * (1.0 - open_air(t))

static func open_air(t: float) -> float:
	return clampf((t - OPEN_HOLDS) / OPEN_GONE, 0.0, 1.0)

## How much of the CO2 in a purged one has made way for air after `t` seconds.
static func leaked(t: float) -> float:
	return clampf((t - PURGE_HOLDS) / PURGE_GONE, 0.0, 1.0)
