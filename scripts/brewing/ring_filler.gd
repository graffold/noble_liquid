# ring_filler.gd — a filler that never stops: a ring of valves that purge and fill while they go
# round, a star wheel, and a smaller ring of cappers. LineSim runs it instead of the rows of heads
# when own["ring"]["on"]; RingCloseUp shows it.
#
# own["ring"] is how the player set it up:
#   valves  how many are on the ring; each one purges, then fills
#   caps    how many cappers are on the small ring
#   speed   turns a minute
#   purge   the share of the way round that's for purging; the rest is for filling
#   reach   how far round the star wheel they go before the cappers, in degrees: that's the time
#           the foam has to come up (HeadAlign.foam)
#   jet     makes them foam again right before they're closed
# The whole thing turns on one motor, so it's always lined up and every bottle gets the same time.
# But a bottle that has to wait is as wrong as one that's rushed: when the belt after it is full
# the ring stops, and the foam of those on their way to the cappers drops.
#
# live["ring"]: turn = how far the next pocket has come (0 to 1); items = each bottle on it:
# {id, p = pockets gone since it came in, s, f, w = seconds purged, filled, foaming, beer, shut}
class_name RingFiller

const PRICE := 18000
const VALVES := {"start": 12, "step": 6, "max": 48, "price": 900}
const CAPS := {"start": 3, "max": 12, "price": 1800}
const ROUND := 0.83                # how much of the ring they ride: the rest is for getting on and off
const LEAD := 3.0                  # pockets on the star wheel that puts them on
const STAR := 6.0                  # pockets on a star wheel
const PURGE_S := 0.9
const FILL_S := 1.1
const PRESS_S := 0.4               # a cap needs this long to be pressed on tight
const PRESSED := 0.55              # ...and gets this share of a turn of the small ring
const SPEED_MIN := 4.0
const SPEED_MAX := 40.0
const REACH_MIN := 110.0
const REACH_MAX := 280.0
const MOST := 12.0                 # it can't be fed quicker than this, a second
const LIFE := 1200.0               # turns before the motor gives out

static func fresh() -> Dictionary:
	return {"on": true, "valves": 12, "caps": 3, "speed": 20.0, "purge": 0.45, "reach": 130.0, "jet": false}

static func is_on(own: Dictionary) -> bool:
	return bool(own.get("ring", {}).get("on", false))

static func price(r: Dictionary) -> int:
	return PRICE + (int(r["valves"]) - VALVES["start"]) * VALVES["price"] + (int(r["caps"]) - CAPS["start"]) * CAPS["price"] + (HeadAlign.JET_PRICE if r["jet"] else 0)

## Bottles a second, if it's never short of any.
static func rate(r: Dictionary) -> float:
	return minf(int(r["valves"]) * float(r["speed"]) / 60.0, MOST)

## Pockets from getting on to getting off the ring, to the cappers, and off those.
static func off_ring(r: Dictionary) -> float:
	return LEAD + int(r["valves"]) * ROUND

static func at_caps(r: Dictionary) -> float:
	return off_ring(r) + float(r["reach"]) / 360.0 * STAR

static func way_out(r: Dictionary) -> float:
	return at_caps(r) + int(r["caps"]) * PRESSED

## Seconds each of them gets.
static func times(r: Dictionary) -> Dictionary:
	var by := rate(r)
	var on := int(r["valves"]) * ROUND / by
	return {"purge": on * float(r["purge"]), "fill": on * (1.0 - float(r["purge"])), "foam": float(r["reach"]) / 360.0 * STAR / by, "press": int(r["caps"]) * PRESSED / by}

static func needs_fill(sim: LineSim) -> float:
	return FILL_S * (1.0 if sim.is_bottle else LineSim.CAN_PACE) * (1.0 + sim.low_fills())

static func needs_purge(sim: LineSim) -> float:
	return PURGE_S * (1.0 if sim.is_bottle else LineSim.CAN_PACE)

static func state(sim: LineSim) -> Dictionary:
	if not sim.live.has("ring"):
		sim.live["ring"] = {"turn": 0.0, "items": [], "got": false, "n": 0, "worn": 0.0, "broke": 0.0, "runs": false}
	return sim.live["ring"]

static func step(sim: LineSim, dt: float) -> int:
	var r: Dictionary = sim.own["ring"]
	var st := state(sim)
	var items: Array = st["items"]
	var getting_off := off_ring(r)
	var closing := at_caps(r)
	var filling := LEAD + int(r["valves"]) * ROUND * float(r["purge"])
	st["runs"] = false
	for it: Dictionary in items:               # the foam doesn't wait for anyone
		if float(it["p"]) >= getting_off and not it["shut"]:
			it["w"] = float(it["w"]) + dt
	if float(st["broke"]) > 0.0:
		if sim._at("filler") > 0.0:
			sim._mark("filler")
			st["broke"] = float(st["broke"]) - dt * sim._at("filler")
		return LineSim.NO_HANDS
	if sim.needs_care("filler") or not LineStock.has_caps(sim):
		return LineSim.NO_HANDS
	if sim.live["prep"]:
		sim.live["prep"] = sim._fullness(0) < 0.95 and not bool(sim.live["no_empties"]) and not bool(sim.live["dry"])
		return LineSim.WAITING
	while not items.is_empty() and float(items[0]["p"]) >= way_out(r):
		if items[0]["beer"]:
			if not sim._has_room(1):
				return LineSim.STUCK
			sim._put(1)
			sim.live["drift"] = int(sim.live.get("drift", 0)) + 1
		items.pop_front()
	var on := rate(r) * dt
	st["runs"] = true
	for it: Dictionary in items.duplicate():
		it["p"] = float(it["p"]) + on
		var p := float(it["p"])
		if p >= closing:
			if not it["shut"] and it["beer"] and not _close(sim, r, it):
				items.erase(it)
			it["shut"] = true
		elif p >= filling and p < getting_off:
			if not it["beer"] and not bool(sim.live["dry"]):
				it["beer"] = bool(sim.take_beer.call())
				sim.live["dry"] = not it["beer"]
				if it["beer"]:
					sim._count("filler", 1)
			it["f"] = float(it["f"]) + dt
		elif p >= LEAD and p < filling:
			it["s"] = float(it["s"]) + dt
	st["turn"] = float(st["turn"]) + on
	if float(st["turn"]) >= 1.0:
		st["turn"] = float(st["turn"]) - 1.0
		st["short"] = 0 if st["got"] else int(st.get("short", 0)) + 1
		st["got"] = false
	if not st["got"] and not bool(sim.live["dry"]) and sim._take(0):         # the next one slides into the pocket
		st["got"] = true
		st["n"] = int(st["n"]) + 1
		items.append({"id": st["n"], "p": st["turn"], "s": 0.0, "f": 0.0, "w": 0.0, "beer": false, "shut": false})
	st["worn"] = float(st["worn"]) + on / int(r["valves"]) / LIFE
	if float(st["worn"]) >= 1.0:
		st["worn"] = 0.0
		st["broke"] = HeadDrive.FIX_S * 2.0
		sim.live["broken"] = int(sim.live.get("broken", 0)) + 1
	return LineSim.BUSY if int(st.get("short", 0)) == 0 else LineSim.WAITING

## The cap comes down. False = that one's thrown out: not full, or not closed tight.
static func _close(sim: LineSim, r: Dictionary, it: Dictionary) -> bool:
	var t := times(r)
	LineStock.use_caps(sim)
	var short: bool = float(it["f"]) < needs_fill(sim) * sim.rng.randf_range(0.9, 0.98)
	var loose := sim.rng.randf() < clampf((1.0 - float(t["press"]) / PRESS_S) * 1.5, 0.0, 1.0)
	var bad := short or loose
	sim.live["waste"] = lerpf(float(sim.live.get("waste", 0.0)), 1.0 if bad else 0.0, 0.03)
	if bad:
		sim.live["rejects"] = int(sim.live.get("rejects", 0)) + 1
		return false
	sim.live["air"] = lerpf(float(sim.live.get("air", 0.0)), clampf(1.0 - float(it["s"]) / (needs_purge(sim) * 0.96), 0.0, 1.0), 0.03)
	sim.live["cap_air"] = lerpf(float(sim.live.get("cap_air", 0.0)), HeadAlign.air_in(r, float(it["w"])), 0.03)
	return true

static func held(sim: LineSim, h: String) -> int:
	var r: Dictionary = sim.own["ring"]
	var filling := LEAD + int(r["valves"]) * ROUND * float(r["purge"])
	return state(sim)["items"].filter(func(it: Dictionary) -> bool:
		var where := "purge" if not it["beer"] and float(it["p"]) < filling else ("fill" if float(it["p"]) < off_ring(r) else "cap")
		return where == h).size()

## What's wrong with it, "" = nothing.
static func hint(sim: LineSim) -> String:
	var r: Dictionary = sim.own["ring"]
	var t := times(r)
	var them := sim.thing()
	if float(state(sim)["broke"]) > 0.0:
		return "The ring's motor gave out. Whoever looks after the filler has to mend it."
	if float(t["fill"]) < needs_fill(sim):
		return "The %s come off the ring before they're full, and get thrown out. Turn it slower, start filling sooner, or put more valves on." % them
	if float(t["purge"]) < needs_purge(sim) * 0.96:
		return "They aren't on the purge long enough, so air stays in. Turn it slower, fill later, or put more valves on."
	if float(t["press"]) < PRESS_S:
		return "The %s go past the cappers too quickly to be closed tight. Put more cappers on, or turn it slower." % them
	if not r["jet"] and float(t["foam"]) < HeadAlign.FOAM_UP * 0.92:
		return "They get to the cappers before the foam is up, so air stays in. Move the cappers further round the star wheel."
	if not r["jet"] and float(t["foam"]) > HeadAlign.FOAM_UP + HeadAlign.FOAM_STAYS + 0.08:
		return "The foam has dropped by the time they get to the cappers. Move the cappers closer, turn it faster, or fit a foam jet."
	if r["jet"] and float(sim.live.get("cap_air", 0.0)) > 0.08:
		return "It keeps having to stop, so full ones stand open too long and the beer takes up air. A foam jet can't help with that. Turn it slower, so it never has to stop."
	if float(sim.live.get("cap_air", 0.0)) > 0.08:
		return "It keeps having to stop because the belt after it is full, and then the foam drops before they're closed. Turn it slower, so it never has to stop."
	return ""
