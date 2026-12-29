# level_control.gd — how a tank with a supply valve keeps itself topped up.
#
# Pure logic on a plain Dictionary (the tank's state, saved in FixtureMover.gear), so the
# floor, the set-up menu and the tests all run the very same tank.
#
# The player fits parts and sets heights; the control box follows them literally:
#   contact sensors  low one dry → open the valve; high one wet → close it
#   radar sensor     at or under start_at → open; at or over stop_at → close
#   empty sensor     dry → stop whatever is drawing water, before its pump pulls air
#   in between       the valve keeps doing whatever it was doing
# Bad set-ups aren't refused. They click, run dry or overflow, and hint() says why.
class_name LevelControl

const CAPACITY := 100.0      # gallons
const FILL_RATE := 10.0      # gallons per game minute through the open valve
const DRAIN_RATE := 5.0      # gallons per game minute with the drain running
const PIPE_LAG := 1.0        # game minutes before an opened valve brings water
const STEP := 0.1            # game minutes per step
const CLICK_MEMORY := 10.0   # game minutes the click count looks back over
const CLICKY := 4.0          # more valve moves than this in that time = something's wrong
const EMPTY_GAL := 3.0       # the empty sensor sits in the outlet and trips with this much left
const AT_MIN := 0.03         # lowest / highest a sensor can sit (part of the tank)
const AT_MAX := 0.95

## Part → what it is. `item` = CraftingInventory name; `buy` = the shop's price, a lot
## more than making it.
const PARTS := {
	"low": {"name": "Low sensor (contact)", "item": "contact_level_sensor", "buy": 60},
	"high": {"name": "High sensor (contact)", "item": "contact_level_sensor", "buy": 60},
	"radar": {"name": "Radar sensor", "item": "radar_level_sensor", "buy": 220},
	"empty": {"name": "Empty sensor", "item": "empty_level_sensor", "buy": 50},
	"valve": {"name": "Automatic valve", "item": "auto_valve", "buy": 130},
	"box": {"name": "Control box", "item": "control_box", "buy": 150},
}

## factory = bought ready to go: every part fitted for good, but still the player's to set.
static func new_state(factory: bool, cold := false) -> Dictionary:
	return {
		"gal": 15.0, "open": false, "open_for": 0.0, "draining": false,
		"cold": cold, "path": 1, "factory": factory, "empty": factory, "low": factory, "high": factory, "radar": false, "valve": factory, "box": factory,
		"low_at": 0.30, "high_at": 0.85, "start_at": 0.30, "stop_at": 0.90,
		"clicks": 0.0, "spilling": false, "ran_dry": false, "came": 0.0,
	}

static func fill(s: Dictionary) -> float:
	return clampf(float(s["gal"]) / CAPACITY, 0.0, 1.0)

## True when the control box is in charge of the valve.
static func is_auto(s: Dictionary) -> bool:
	return s["box"] and s["valve"] and (s["radar"] or s["low"] or s["high"])

## True when the control box stops the water going out before the tank is bone dry.
static func is_guarded(s: Dictionary) -> bool:
	return s["box"] and s.get("empty", false)

## Gallons that can be drawn right now.
static func usable(s: Dictionary) -> float:
	return maxf(float(s["gal"]) - (EMPTY_GAL if is_guarded(s) else 0.0), 0.0)

static func set_open(s: Dictionary, on: bool) -> void:
	if s["open"] == on:
		return
	s["open"] = on
	s["open_for"] = 0.0
	s["clicks"] = float(s["clicks"]) + 1.0
	if not on:
		s["spilling"] = false

## What the control box does right now.
static func _decide(s: Dictionary) -> void:
	if not is_auto(s):
		return
	var f := fill(s)
	var want_open: bool
	var want_shut: bool
	if s["radar"]:
		want_open = f <= float(s["start_at"])
		want_shut = f >= float(s["stop_at"])
	else:
		want_open = s["low"] and f < float(s["low_at"])
		want_shut = s["high"] and f >= float(s["high_at"])
	if want_shut:
		set_open(s, false)
	elif want_open:
		set_open(s, true)

## Runs the tank for `minutes` of game time. Returns true if it has just started to overflow.
## `source` = the tank its water comes from ({} = the brewery supply).
static func step(s: Dictionary, minutes: float, source: Dictionary = {}) -> bool:
	var overflowed := false
	while minutes > 0.0:
		var dt := minf(minutes, STEP)
		minutes -= STEP
		s["clicks"] = float(s["clicks"]) * exp(-dt / CLICK_MEMORY)
		_decide(s)
		var gal: float = s["gal"]
		s["came"] = 0.0
		if s["open"]:
			s["open_for"] = float(s["open_for"]) + dt
			if float(s["open_for"]) > PIPE_LAG:
				s["came"] = FILL_RATE * dt if source.is_empty() else take(source, FILL_RATE * dt)
				gal += float(s["came"])
		if s["draining"]:
			gal -= DRAIN_RATE * dt
			if is_guarded(s) and gal <= EMPTY_GAL:
				s["draining"] = false
				s["ran_dry"] = true
			elif gal <= 0.0 and is_auto(s):
				s["ran_dry"] = true
		if gal > CAPACITY and not s["spilling"]:
			s["spilling"] = true
			overflowed = true
		s["gal"] = clampf(gal, 0.0, CAPACITY)
	return overflowed

## Something else in the brewery draws `gal` gallons. Returns how much it really got.
static func take(s: Dictionary, gal: float) -> float:
	var got := minf(gal, usable(s))
	s["gal"] = float(s["gal"]) - got
	if got < gal and is_auto(s):
		s["ran_dry"] = true
	return got

## Moving a sensor or changing a part starts the tank's record afresh.
static func forget_mistakes(s: Dictionary) -> void:
	s["clicks"] = 0.0
	s["ran_dry"] = false

## The rule in words, as the control box has it.
static func rule_text(s: Dictionary) -> String:
	if not s["box"]:
		return "No control box, so no rule yet. You open and close the supply by hand."
	var parts: Array[String] = []
	if s["radar"]:
		parts.append("Start filling at %d%%. Stop filling at %d%%." % [roundi(s["start_at"] * 100.0), roundi(s["stop_at"] * 100.0)])
	elif s["low"]:
		parts.append("When the low sensor is dry, open the valve.")
	if s["high"] and not s["radar"]:
		parts.append("When the high sensor is wet, close the valve.")
	if s["empty"]:
		parts.append("When the empty sensor is dry, stop the water going out.")
	return "The control box has no sensor to listen to." if parts.is_empty() else " ".join(parts)

## What to look at next ("" = it's running well). Problems first, then missing parts.
static func hint(s: Dictionary) -> String:
	if s["spilling"]:
		return "It's overflowing! Close the supply, then fit or move whatever should have stopped it."
	if not s["box"] or not s["valve"]:
		return "To run by itself the tank needs a control box, an automatic valve and something to sense the level."
	if not is_auto(s):
		return "Fit a low and a high contact sensor, or one radar sensor."
	if s["radar"]:
		if float(s["start_at"]) >= float(s["stop_at"]):
			return "It's told to start filling above where it stops. Set the start level lower."
	else:
		if not s["low"]:
			return "Nothing tells the valve to open. Fit a low sensor."
		if not s["high"]:
			return "Nothing tells the valve to close, so it will overflow. Fit a high sensor."
		if float(s["low_at"]) >= float(s["high_at"]):
			return "The low sensor sits above the high one. Swap them over."
	if float(s["clicks"]) > CLICKY:
		return "The valve keeps clicking open and shut. Leave a bigger gap between the two levels."
	if s["ran_dry"] and is_guarded(s):
		return "The empty sensor had to stop the water. Start filling at a higher level."
	if s["ran_dry"]:
		return "It ran dry before the refill arrived. Start filling at a higher level."
	return ""
