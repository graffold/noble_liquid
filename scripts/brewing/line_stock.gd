# line_stock.gd — what a line the player laid out uses up, and the people who keep it topped up
# (LineSim; kept in own["live"]["stock"]).
#
#   caps    crowns / lids in the filler's hopper       box   ...and in the box standing beside it
#   rolls   full rolls of labels beside the labeler    spare  one is loaded on the spare roller
#   aside   ones that came out without a label, waiting for someone to put one on
# live["roll"] = labels left on the roll that's running. All counted in real crowns and labels.
#
# Crowns and lids can be topped up at any time. A roll has to run out before the next one goes on,
# and the labeler stands still meanwhile, unless the player buys a spare roller (own["roller"]):
# the next roll is loaded on that while it runs, and swapped in with hardly a stop.
# When the box or the last roll is gone, whoever has that job goes to the supply rack for another
# (SupplyRack: the player buys them by the box).
# Someone who knows packaging sees it coming: they work quicker, top up early and go in good time.
# A hired hand notices when it's nearly too late.
class_name LineStock

const BOX := {true: 10000, false: 6864}        # crowns come 10,000 to a box, lids 11 sleeves of 624
const HOPPER := {true: 3000, false: 1872}      # what the filler holds: three sleeves of lids
const ROLLS := 4                               # rolls in a box of labels
const POUR_S := 1.6                            # filling up the hopper
const SWAP_S := 1.0                            # the spare roller, in place of a whole new roll
const FIX_S := 0.5                             # putting on one missed label
const MOST_ASIDE := 6
const FETCH_S := 8.0                           # there and back, when there's no way to walk it
const ROLLER_PRICE := 850
const LOW := 0.25
const STAFF_EDGE := 0.35                       # how much quicker than a hired hand someone who knows packaging inside out is
const HURRY := 0.25                            # how much quicker the best worker gets when it's low
## What's fetched, and whose job that is.
const TRIPS := {"caps": "filler", "labels": "labeler"}

static func state(s: LineSim) -> Dictionary:
	if not s.live.has("stock"):
		s.live["stock"] = {"caps": HOPPER[s.is_bottle], "box": BOX[s.is_bottle], "rolls": ROLLS, "spare": false, "aside": 0}
	return s.live["stock"]

static func cap_name(s: LineSim) -> String:
	return "crowns" if s.is_bottle else "lids"

## Real bottles or cans in each one on the belt.
static func each(s: LineSim) -> int:
	return 12 if s.is_bottle else 24

static func roller(s: LineSim) -> bool:
	return bool(s.own.get("roller", false)) and s.kind("labeler").has("roll")

# ── How much is left ──────────────────────────────────────────────

static func has_caps(s: LineSim, n := 1) -> bool:
	return int(state(s)["caps"]) >= n * each(s)

static func use_caps(s: LineSim, n := 1) -> void:
	state(s)["caps"] = int(state(s)["caps"]) - n * each(s)

## Share of a full load left at `m`, 0 to 1. A machine that uses nothing up is always full.
static func left(s: LineSim, m: String) -> float:
	match m:
		"unload":
			return 0.0 if bool(s.live["no_empties"]) else float(s.empties_left.call())
		"filler":
			return float(state(s)["caps"]) / HOPPER[s.is_bottle]
		"labeler":
			if s.kind(m).has("roll"):
				return clampf(float(s.live["roll"]) / float(s.kind(m)["roll"]), 0.0, 1.0)
	return 1.0

static func roll_ended(s: LineSim) -> bool:
	return s.kind("labeler").has("roll") and int(s.live["roll"]) < each(s)

static func can_change(s: LineSim) -> bool:
	return bool(state(s)["spare"]) or int(state(s)["rolls"]) > 0

## Put the next roll on: how long that takes, or -1 when there isn't one.
static func change(s: LineSim) -> float:
	var st := state(s)
	if bool(st["spare"]):
		st["spare"] = false
		s.live["roll"] = s.kind("labeler")["roll"]
		return SWAP_S
	if int(st["rolls"]) <= 0:
		return -1.0
	st["rolls"] = int(st["rolls"]) - 1
	s.live["roll"] = s.kind("labeler")["roll"]
	return float(s.kind("labeler")["change"])

## The spare roller is sold: what was on it goes back on the pile.
static func take_off(s: LineSim) -> void:
	var st := state(s)
	if bool(st["spare"]):
		st["spare"] = false
		st["rolls"] = int(st["rolls"]) + 1

# ── The people ────────────────────────────────────────────────────

## How well person `n` knows the work: 0 a hired hand, 1 the best of your own staff.
static func skill(s: LineSim, n: int) -> float:
	return clampf((float(s.hands[n]) - 1.0) / STAFF_EDGE, 0.0, 1.0) if n < s.hands.size() else 0.0

## When `n` starts to do something about it: this share left.
static func notices(s: LineSim, n: int) -> float:
	return lerpf(0.1, 0.6, skill(s, n))

## Good workers get ahead while supplies are low, so there's time to fetch more.
static func hurry(s: LineSim, m: String) -> float:
	if left(s, m) >= LOW or (m == "labeler" and bool(state(s)["spare"])):
		return 1.0
	var best := 0.0
	for n: int in s._doing.get(m, []):
		if s.person(n)["at"] == m and str(s.person(n)["away"]) == "":
			best = maxf(best, skill(s, n))
	return 1.0 + HURRY * best

## How badly `m` needs someone for this, 0 to 1 (LineSim._calls).
static func calls(s: LineSim, m: String) -> float:
	var st := state(s)
	if m == "filler" and int(st["box"]) > 0:
		return 1.0 if not has_caps(s, s.heads("cap")) else (0.5 if left(s, m) < LOW else 0.0)
	if m == "labeler":
		var aside := int(st["aside"]) if s._has_room(2) else 0
		if aside >= MOST_ASIDE or (aside > 0 and s.is_empty(1)) or (roll_ended(s) and can_change(s)):
			return 1.0
		return 0.4 if aside > 0 or _to_load(s) else 0.0
	return 0.0

static func _to_load(s: LineSim) -> bool:
	return roller(s) and not bool(state(s)["spare"]) and int(state(s)["rolls"]) > 0 and not roll_ended(s)

## Person `n` is standing at `m`: anything to top up? True while they're at it.
static func tend(s: LineSim, n: int, m: String, dt: float) -> bool:
	var st := state(s)
	var p := s.person(n)
	var busy := ""
	var takes := 0.0
	if m == "filler" and int(st["box"]) > 0 and (str(p.get("doing", "")) == "pour" or left(s, m) < notices(s, n) or not has_caps(s, s.heads("cap"))):
		busy = "pour"
		takes = POUR_S
	elif m == "labeler" and int(st["aside"]) > 0 and s._has_room(2):
		busy = "fix"
		takes = FIX_S
	elif m == "labeler" and _to_load(s) and (not s.by_hand(m) or s.is_empty(1) or float(s.live["roll_t"]) > 0.0) and not _another(s, n, "load"):
		busy = "load"
		takes = float(s.kind(m)["change"])
	if busy != str(p.get("doing", "")):
		p["doing"] = busy
		p["stock_t"] = 0.0
	if busy == "":
		return false
	p["now"] = true
	p["stock_t"] = float(p["stock_t"]) + dt * (float(s.hands[n]) if n < s.hands.size() else 1.0)
	if float(p["stock_t"]) < takes:
		return true
	p["doing"] = ""
	match busy:
		"pour":
			var more := mini(HOPPER[s.is_bottle] - int(st["caps"]), int(st["box"]))
			st["caps"] = int(st["caps"]) + more
			st["box"] = int(st["box"]) - more
		"fix":
			st["aside"] = int(st["aside"]) - 1
			s._put(2)
		"load":
			st["rolls"] = int(st["rolls"]) - 1
			st["spare"] = true
	return true

static func _another(s: LineSim, n: int, doing: String) -> bool:
	for k in s.live["people"].size():
		if k != n and str(s.live["people"][k].get("doing", "")) == doing:
			return true
	return false

## What person `n` should go to the rack for now ("" = nothing).
static func to_fetch(s: LineSim, n: int) -> String:
	var st := state(s)
	for what: String in TRIPS:
		var m: String = TRIPS[what]
		if not n in s._doing[m] or s.live["people"].any(func(p: Dictionary) -> bool: return p["away"] == what):
			continue
		if int(st["box"] if what == "caps" else st["rolls"]) > 0 or (what == "labels" and (bool(st["spare"]) or not s.kind(m).has("roll"))):
			continue
		# someone feeding labels in by hand can't leave while there are any to do
		var early := notices(s, n) if what == "caps" or not s.by_hand(m) or s._fullness(1) < 0.15 else 0.0
		if (left(s, m) < early or (roll_ended(s) if what == "labels" else not has_caps(s, s.heads("cap")))) and s.has_supply.call(what):
			return what
	return ""

static func brought(s: LineSim, what: String) -> void:
	if not s.take_supply.call(what):
		return
	if what == "caps":
		state(s)["box"] = BOX[s.is_bottle]
	else:
		state(s)["rolls"] = ROLLS

# ── In words ──────────────────────────────────────────────────────

static func thousands(n: int) -> String:
	return str(n) if n < 1000 else "%d,%03d" % [n / 1000, n % 1000]

## What's at `m`, for the set-up screen ("" = nothing it uses up).
static func words(s: LineSim, m: String) -> String:
	var st := state(s)
	if m == "filler":
		return "%s %s in the hopper, %s in the box beside it." % [thousands(int(st["caps"])), cap_name(s).capitalize().to_lower(), thousands(int(st["box"]))]
	if m == "labeler" and s.kind(m).has("roll"):
		return "%s of %s labels left on the roll. %d more roll%s here%s." % [thousands(int(s.live["roll"])), thousands(int(s.kind(m)["roll"])), int(st["rolls"]), "" if int(st["rolls"]) == 1 else "s",
			(", and one on the spare roller" if bool(st["spare"]) else ", and the spare roller is empty") if roller(s) else ""]
	return ""

## What the line is standing still for ("" = it isn't).
static func hint(s: LineSim) -> String:
	if not has_caps(s, 1):
		return "The filler is out of %s. %s" % [cap_name(s), _who("caps", s)]
	if s.kind("labeler").has("roll") and roll_ended(s) and not can_change(s):
		return "The labels ran out. " + _who("labels", s)
	if float(s.live["roll_t"]) > 0.0 and not roller(s) and s.slowest() == "labeler":
		return "The labeler stands still while a new roll goes on. A spare roller can be loaded while it runs."
	if int(state(s)["aside"]) >= MOST_ASIDE:
		return "The labeler missed some, and nobody has been by to put labels on them, so it stopped. Someone should look in on it more often."
	return ""

static func _who(what: String, s: LineSim) -> String:
	if s.who_can(TRIPS[what]).is_empty():
		return "Whoever does the %s fetches more, and nobody does." % LineSim.JOB_NAMES[TRIPS[what]]
	if not s.has_supply.call(what) and not s.live["people"].any(func(p: Dictionary) -> bool: return p["away"] == what):
		return "There are none on the supply rack. Order a box, or switch on auto-order."
	return "Someone has gone for more. Your own staff see it coming and go in good time."
