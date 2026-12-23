# player_availability.gd
# "Can the player walk away right now?" — one question, asked by anything that
# wants to book the player's time (interviews today; deliveries and visitors
# later).
#
# The brew day already sorts itself into three kinds of work, and the existing
# code says so out loud:
#   MASH_IN / WHIRLPOOL spin / KNOCKOUT are CanvasLayer mini-games with live
#     scoring — you physically cannot step away.
#   LAUTER "runs in the BACKGROUND … the player is free to walk around"
#     (lauter_minigame.gd), and BOIL is a timer with hop additions on it — you
#     can leave, but things need you.
#   MASH_REST / HEAT_TO_BOIL are waiting. Do what you like.
class_name PlayerAvailability

enum State {
	FREE,      # nothing needs you
	TETHERED,  # you can step away, but the brew is still running
	LOCKED,    # hands on the valves — a visitor waits
}

## BrewStep → State. Mirrors BrewhouseManager.BrewStep ordering:
##   0 TRANSFER_MALT  1 MASH_IN  2 MASH_REST  3 LAUTER
##   4 HEAT_TO_BOIL   5 BOIL     6 WHIRLPOOL  7 KNOCKOUT
const STEP_STATE := {
	0: State.LOCKED,     # weighing and moving grain — both hands
	1: State.LOCKED,     # mash-in: two valves, live temp/flow scoring
	2: State.FREE,       # mash rest: a timer
	3: State.TETHERED,   # lautering runs in the background
	4: State.FREE,       # heating to boil
	5: State.TETHERED,   # boil: free until a hop addition lands
	6: State.LOCKED,     # whirlpool spin
	7: State.LOCKED,     # knockout: the least interruptible thing in the game
}


## Current state, and why. Returns { state, reason }.
static func current(tree: SceneTree) -> Dictionary:
	if tree == null:
		return {"state": State.FREE, "reason": ""}

	# A modal mini-game is open — whatever it is, you're in it.
	var ms = tree.root.get_node_or_null("MenuStack")
	if ms and ms.has_method("is_open") and ms.is_open():
		return {"state": State.LOCKED, "reason": "You're in the middle of something."}

	# plain `=`: _brewhouse() returns an untyped node lookup.
	var bm = _brewhouse(tree)
	if bm == null or not bool(bm.get("is_brewing")):
		return {"state": State.FREE, "reason": ""}
	if bm.is_souring():   # a covered mash looks after itself
		return {"state": State.FREE, "reason": ""}

	var step: int = int(bm.get("current_step"))
	var state: int = int(STEP_STATE.get(step, State.FREE))
	return {"state": state, "reason": _reason_for(step, state)}


static func _reason_for(step: int, state: int) -> String:
	var name := step_name(step)
	match state:
		State.LOCKED:   return "%s — you can't leave it." % name
		State.TETHERED: return "%s — you can step away, but not far." % name
	return ""


static func step_name(step: int) -> String:
	match step:
		0: return "Transferring malt"
		1: return "Mash-in"
		2: return "Mash rest"
		3: return "Lautering"
		4: return "Heating to boil"
		5: return "The boil"
		6: return "Whirlpool"
		7: return "Knockout"
	return "Brewing"


static func _brewhouse(tree: SceneTree):
	var scene = tree.current_scene
	if scene == null:
		return null
	var bm = scene.get_node_or_null("World/Brewery/BrewhouseManager")
	if bm == null:
		bm = scene.find_child("BrewhouseManager", true, false)
	return bm


## Rough forecast of what a given HOUR of a planned brew day looks like, for
## the scheduler's warning. A brew day starts around 06:00 in practice, so this
## maps hours-since-start onto the step order. It is deliberately a FORECAST,
## not a promise — the point is to let the player see the risk before they
## book, not to guarantee the schedule.
const BREW_START_HOUR: int = 6
const FORECAST := [
	[0, State.LOCKED,   "grain weigh-out and transfer"],
	[1, State.LOCKED,   "mash-in"],
	[2, State.FREE,     "mash rest"],
	[3, State.TETHERED, "lautering"],
	[5, State.FREE,     "heating to boil"],
	[6, State.TETHERED, "the boil"],
	[8, State.LOCKED,   "whirlpool"],
	[9, State.LOCKED,   "knockout"],
	[10, State.FREE,    "after knockout"],
]


static func forecast_for_hour(hour: int) -> Dictionary:
	var offset: int = hour - BREW_START_HOUR
	if offset < 0 or offset > 11:
		return {"state": State.FREE, "what": "before the brew day starts"
			if offset < 0 else "after the brew day"}
	var best: Array = FORECAST[0]
	for row in FORECAST:
		if offset >= int(row[0]):
			best = row
	return {"state": int(best[1]), "what": str(best[2])}


static func state_label(state: int) -> String:
	match state:
		State.FREE:     return "clear"
		State.TETHERED: return "busy but interruptible"
		State.LOCKED:   return "hands full"
	return "—"
