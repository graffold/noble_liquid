# cip_heat.gd — how hot a caustic wash comes back down a pathway's return, minute by minute.
#
# The vessel's steel starts cold and takes heat out of the water going round, so the wash
# comes back cooler than it went in. A heater on the pathway puts heat back:
#   heater alone                      a switch: it keeps heating for as long as it's on
#   + control box + temperature       holds the heat you set, and warms up first: the wash
#     meter that sees the return      clock starts when the return reaches it
# Worked out once when the clean starts and kept with it (cip_inputs["heat"]), so it comes
# out the same however far the clock jumps. The pump cart (no pathway) isn't modelled.
class_name CipHeat

const ROOM_F := 70.0
const STEEL := 1.3             # gallons of water that hold as much heat as a barrel of tank
const HEATER := 120.0          # gallon-degrees a minute
const LOSES := 0.2             # °F a minute, on the way round
const SOAK := 1.5              # minutes for the steel to take most of its share
const MOST := 200.0            # as hot as a heater nobody watches gets it
const WASH_MIN := 100.0        # what the player can set
const WASH_MAX := 165.0
const NEAR := 1.0              # this close counts as there
const TYPICAL_WASH := 30       # minutes, to work out how hot a wash is on the whole
const GIVE_UP := 240           # minutes: it will never get there

## A control box that can see the return.
static func is_watched(p: Dictionary) -> bool:
	return p.get("box", false) and CipPathway.has_meter(p, "temperature", "back")

## The wash's heat for `gal` gallons at `temp` in a vessel of `bbl` barrels, on pathway `p`.
static func plan(p: Dictionary, gal: float, temp: float, bbl: float) -> Dictionary:
	var steel := bbl * STEEL
	var watched := is_watched(p)
	var heats: bool = p.get("heater", false) and (watched or p.get("heat_on", false))
	var h := {
		"from": (gal * temp + steel * ROOM_F) / maxf(gal + steel, 0.1),
		"rate": (HEATER / maxf(gal + steel, 0.1) if heats else 0.0) - LOSES,
		"top": MOST, "warm": 0, "to": 0.0,
	}
	if watched:
		var to: float = p["wash_to"]
		if heats:
			h["top"] = maxf(to, h["from"])
		for m in GIVE_UP:
			if back_at(h, m) >= to - NEAR:
				h["warm"] = m
				h["to"] = to
				break
	return h

## What comes back `minutes` after the start.
static func back_at(h: Dictionary, minutes: float) -> float:
	var from: float = h["from"]
	var t := clampf(from + float(h["rate"]) * minutes, ROOM_F, maxf(from, h["top"]))
	return t - (from - ROOM_F) * exp(-minutes / SOAK)

## How hot the wash is on the whole, once its clock is running.
static func wash_temp(h: Dictionary) -> float:
	var sum := 0.0
	for m in TYPICAL_WASH:
		sum += back_at(h, float(h["warm"]) + m + 0.5)
	return sum / TYPICAL_WASH
