# control_panel.gd — programs the player writes, and the panel that runs them.
#
# A panel is a CellarGear piece ("control_panel"). Its state is the fifth thing in its gear
# entry: {"panel", "programs", "picked", "run", "log"}. A program is a list of step cards:
#   {"do": [[what, with], …], "until": {"is", "meter", "n"}}
# The panel does everything on a card at once, waits until that card's "until" is true, and goes
# on to the next. It does exactly what the cards say, every time: nothing here is left to luck,
# so a bad result is always a mistake on a card. `log` says afterwards what happened.
#
# Only automatic valves listen to it. What the kettle's pump and the cooler do with the wort is
# PanelKnockout, what comes out of a tank's cone is PanelYeast; what a card waits for is read from the meters (PipeMeters).
class_name ControlPanel

const ITEM := "control_panel"
const SLICE := 0.5             # game minutes at a time
const MAX_LOG := 12
const FILL_IN := "pick one"

## What a card can do → what goes with it ("" = nothing).
const DO := {
	"open": {"name": "Open", "with": "valve"},
	"shut": {"name": "Shut", "with": "valve"},
	"shut_all": {"name": "Shut every automatic valve", "with": ""},
	"pump": {"name": "Kettle pump at", "with": "pct", "start": 60, "step": 10, "low": 0, "high": 100},
	"cool": {"name": "Cool the wort to", "with": "temp", "start": 66, "step": 1, "low": 34, "high": 200},
	"pitch": {"name": "Pitch the yeast", "with": ""},
	"cone": {"name": "Run the cone of", "with": "tank", "start": ""},
	"cone_stop": {"name": "Shut the cone", "with": ""},
	"alarm": {"name": "Ring the alarm", "with": ""},
}
## What it can wait for. `gal` counts from the start of the card.
const UNTIL := {
	"above": {"name": "goes above", "meter": true},
	"below": {"name": "goes below", "meter": true},
	"gal": {"name": "gallons pass", "meter": true, "only": "flow", "start": 50, "step": 5},
	"minutes": {"name": "minutes pass", "start": 10, "step": 1},
	"empty": {"name": "the kettle is empty"},
	"keg": {"name": "the yeast keg is full"},
	"button": {"name": "someone presses Go on"},
	"now": {"name": "nothing, go straight on"},
}
## A number to start from, and how far one press moves it.
const METER_N := {"conductivity": [1.0, 0.1], "temperature": [70.0, 1.0], "turbidity": [30.0, 5.0], "level": [90.0, 5.0], "flow": [50.0, 5.0]}

static func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root

static func new_state() -> Dictionary:
	return {"panel": true, "programs": [knockout()], "picked": 0, "run": {}, "log": []}

static func is_panel(s: Dictionary) -> bool:
	return s.has("panel")

static func new_card() -> Dictionary:
	return {"do": [], "until": {"is": "button", "meter": "", "n": 0.0}}

## A knockout with the valves and meters left open for the player to fill in.
static func knockout() -> Dictionary:
	return {"name": "Knockout", "cards": [
		{"do": [["open", 0], ["shut", 0], ["cool", 66], ["pump", 60]], "until": {"is": "above", "meter": "", "n": 1.0}},
		{"do": [], "until": {"is": "below", "meter": "", "n": 70.0}},
		{"do": [["open", 0], ["shut", 0], ["pitch", 0]], "until": {"is": "empty", "meter": "", "n": 0.0}},
		{"do": [["pump", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
	]}

## Trub down the drain, good yeast into the keg. The meter has to see the trub come before it can
## see it go.
static func harvest() -> Dictionary:
	return {"name": "Yeast harvest", "cards": [
		{"do": [["open", 0], ["shut", 0], ["cone", ""]], "until": {"is": "above", "meter": "", "n": 90.0}},
		{"do": [], "until": {"is": "below", "meter": "", "n": 80.0}},
		{"do": [["open", 0], ["shut", 0]], "until": {"is": "below", "meter": "", "n": 65.0}},
		{"do": [["cone_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
	]}

## A set amount out of the cone and down the drain.
static func dump() -> Dictionary:
	return {"name": "Yeast dump", "cards": [
		{"do": [["open", 0], ["cone", ""]], "until": {"is": "gal", "meter": "", "n": 2.0}},
		{"do": [["cone_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
	]}

## A new program of a kind: "" (blank) or one of these, to fill in.
const STARTERS := [["", "Blank program"], ["knockout", "Knockout"], ["harvest", "Yeast harvest"], ["dump", "Yeast dump"]]

static func starter(kind: String) -> Dictionary:
	match kind:
		"knockout": return knockout()
		"harvest": return harvest()
		"dump": return dump()
	return {"name": "Program", "cards": [new_card()]}

static func program(s: Dictionary) -> Dictionary:
	return s["programs"][clampi(int(s["picked"]), 0, s["programs"].size() - 1)]

# ─── What a card can point at ────────────────────────────────────────────────

static func parts() -> Array[ConnectablePart]:
	var all: Array[ConnectablePart] = []
	for p: Node in _root().get_tree().get_nodes_in_group("connectable_parts"):
		if p is ConnectablePart and not p.is_queued_for_deletion():
			all.append(p)
	return all

static func valve(id: int) -> ConnectablePart:
	for p in parts():
		if p.part_id == id and p._is_valve_part():
			return p
	return null

## The automatic valves, by number.
static func valves() -> Array[ConnectablePart]:
	var all := parts().filter(func(p: ConnectablePart) -> bool: return p.auto)
	all.sort_custom(func(a: ConnectablePart, b: ConnectablePart) -> bool: return a.part_id < b.part_id)
	return all

static func valve_name(p: ConnectablePart) -> String:
	if p == null:
		return FILL_IN
	var t := HardPipe.tank_on(p)
	if t != null:
		return "%s valve (V%d)" % [HeaderRouter.display_name(t), p.part_id]
	for n in HardPipe.neighbours(p):
		var d := PartsDatabase.get_part_by_key(n.part_key)
		if d != null and d.is_drain:
			return "Drain valve (V%d)" % p.part_id
	return "Valve V%d" % p.part_id

## The fermentors, as cards name them.
static func cones() -> Array[String]:
	var all: Array[String] = []
	for t in _root().get_tree().get_nodes_in_group("fermentor_tanks"):
		all.append(_tank_key(t))
	all.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return all

static func cone_name(ref: String) -> String:
	var t := meter_on(ref)
	return FILL_IN if t == null else HeaderRouter.display_name(t)

static func _tanks() -> Array[Node]:
	var all: Array[Node] = []
	for group: String in ["fermentor_tanks", "bright_tanks"]:
		all.append_array(_root().get_tree().get_nodes_in_group(group))
	return all

## Every meter there is, as "p12:temperature" (on part 12), "fermentor_tanks3:level" (on a tank).
static func meters() -> Array[String]:
	var all: Array[String] = []
	for p in parts():
		for m: Dictionary in p.meters:
			all.append("p%d:%s" % [p.part_id, m["type"]])
	for t in _tanks():
		for m: Dictionary in t.meters:
			all.append("%s:%s" % [_tank_key(t), m["type"]])
	return all

static func _tank_key(t: Node) -> String:
	return "%s%d" % ["fermentor_tanks" if t is FermentorTank else "bright_tanks", t.tank_id]

static func meter_on(ref: String) -> Node:
	var at := ref.get_slice(":", 0)
	for p in parts():
		if at == "p%d" % p.part_id:
			return p
	for t in _tanks():
		if at == _tank_key(t):
			return t
	return null

static func meter_name(ref: String) -> String:
	var on := meter_on(ref)
	if on == null:
		return FILL_IN
	var type := ref.get_slice(":", 1)
	return "%s, %s" % [type.capitalize() if type != "flow" else "Flow", "pipe P%d" % on.part_id if on is ConnectablePart else HeaderRouter.display_name(on)]

## What the meter shows, in the units a card uses (% for cloudiness and level).
static func read(ref: String) -> float:
	var on := meter_on(ref)
	var type := ref.get_slice(":", 1)
	if on == null:
		return NAN
	var v := PipeMeters.reading(on, type)
	return v * 100.0 if type in ["turbidity", "level"] else v

static func unit(ref: String) -> String:
	return {"conductivity": " mS", "temperature": "°F", "flow": " gal"}.get(ref.get_slice(":", 1), "%")

# ─── In words ────────────────────────────────────────────────────────────────

static func do_words(act: Array) -> String:
	var d: Dictionary = DO[act[0]]
	match d["with"]:
		"valve": return "%s %s" % [d["name"], valve_name(valve(int(act[1])))]
		"tank": return "%s %s" % [d["name"], cone_name(str(act[1]))]
		"pct": return "%s %d%%" % [d["name"], int(act[1])]
		"temp": return "%s %d°F" % [d["name"], int(act[1])]
	return d["name"]

static func until_words(u: Dictionary) -> String:
	match u["is"]:
		"above", "below": return "%s %s %s%s" % [meter_name(u["meter"]), UNTIL[u["is"]]["name"], String.num(u["n"], 1), unit(u["meter"])]
		"gal": return "%d gallons pass %s" % [int(u["n"]), meter_name(u["meter"])]
		"minutes": return "%d minutes pass" % int(u["n"])
	return UNTIL[u["is"]]["name"]

## The first thing that isn't filled in, or can't work, in words ("" = it can run).
static func hint(s: Dictionary) -> String:
	var cards: Array = program(s)["cards"]
	for i: int in cards.size():
		for act: Array in cards[i]["do"]:
			if DO[act[0]]["with"] == "valve":
				var v := valve(int(act[1]))
				if v == null:
					return "Card %d: pick the valve to %s." % [i + 1, DO[act[0]]["name"].to_lower()]
				if not v.auto:
					return "Card %d: %s has no motor, so it won't listen." % [i + 1, valve_name(v)]
			elif DO[act[0]]["with"] == "tank" and meter_on(str(act[1])) == null:
				return "Card %d: pick the tank." % (i + 1)
		var u: Dictionary = cards[i]["until"]
		if UNTIL[u["is"]].get("meter", false) and meter_on(u["meter"]) == null:
			return "Card %d: pick the meter to watch." % (i + 1)
	if valves().is_empty():
		return "No valve has a motor yet. Fit them in plumbing mode."
	return ""

# ─── Running ─────────────────────────────────────────────────────────────────

static func running(s: Dictionary) -> bool:
	return not (s.get("run", {}) as Dictionary).is_empty()

static func start(s: Dictionary) -> void:
	s["log"] = []
	s["run"] = {"card": -1, "at": _now(), "since": _now(), "seen": 0.0, "pump": 0.0, "cool": -1.0, "cone": "", "go": false}
	_next(s)

static func stop(s: Dictionary, why := "Stopped by hand.") -> void:
	var ref: String = s["run"].get("cone", "")
	s["run"] = {}
	PanelYeast.settle(s, ref)
	note(s, why)

static func note(s: Dictionary, text: String) -> void:
	var log: Array = s["log"]
	if not log.has(text):
		log.append(text)
	if log.size() > MAX_LOG:
		log.pop_front()

static func _now() -> float:
	return _root().get_node("CipSupplies").now_gm()

## Brings a running panel up to the clock. What it missed while the player was in another
## building happens now, in the same small steps.
static func catch_up(s: Dictionary) -> void:
	if not running(s):
		return
	var left := minf(_now() - float(s["run"]["at"]), 2880.0)
	while running(s) and left >= SLICE:
		left -= SLICE
		s["run"]["at"] = _now() - left
		step(s, SLICE)

static func step(s: Dictionary, minutes: float) -> void:
	var run: Dictionary = s["run"]
	PanelKnockout.flow(s, run["pump"], run["cool"], minutes)
	PanelYeast.flow(s, run.get("cone", ""), minutes)
	for i: int in program(s)["cards"].size():          # cards that wait for nothing follow at once
		if not running(s) or not _reached(s):
			return
		_next(s)

static func _reached(s: Dictionary) -> bool:
	var run: Dictionary = s["run"]
	var u: Dictionary = program(s)["cards"][int(run["card"])]["until"]
	match u["is"]:
		"above": return read(u["meter"]) > float(u["n"])          # NAN is neither
		"below": return read(u["meter"]) < float(u["n"])
		"gal": return read(u["meter"]) - float(run["seen"]) >= float(u["n"])
		"minutes": return float(run["at"]) - float(run["since"]) >= float(u["n"])
		"empty": return PanelKnockout.kettle_gal() <= 0.0
		"keg": return PanelYeast.keg_full(run.get("cone", ""))
		"button": return run["go"]
	return true

## On to the next card: do everything on it.
static func _next(s: Dictionary) -> void:
	var run: Dictionary = s["run"]
	var cards: Array = program(s)["cards"]
	run["card"] = int(run["card"]) + 1
	run["since"] = run["at"]
	run["go"] = false
	if int(run["card"]) >= cards.size():
		stop(s, "%s is done." % program(s)["name"])
		return
	var card: Dictionary = cards[int(run["card"])]
	for act: Array in card["do"]:
		match act[0]:
			"open", "shut":
				var v := valve(int(act[1]))
				if v == null or not v.auto:
					note(s, "Card %d: there was no automatic valve to %s." % [int(run["card"]) + 1, act[0]])
				elif HardPipe.being_cleaned(v):
					note(s, "Card %d: %s is being washed, so it stayed as it was." % [int(run["card"]) + 1, valve_name(v)])
				else:
					HardPipe.set_open(v, act[0] == "open")
			"shut_all":
				for v in valves():
					HardPipe.set_open(v, false)
			"pump": run["pump"] = clampf(float(act[1]) / 100.0, 0.0, 1.0)
			"cool": run["cool"] = float(act[1])
			"pitch": PanelKnockout.pitch(s)
			"cone", "cone_stop":
				var ref: String = act[1] if act[0] == "cone" else ""
				if run.get("cone", "") != ref:
					PanelYeast.settle(s, run.get("cone", ""))
				run["cone"] = ref
			"alarm":
				note(s, "Card %d: the alarm rang." % (int(run["card"]) + 1))
				_root().get_node("GameManager").show_toast("%s: the alarm is ringing on card %d." % [program(s)["name"], int(run["card"]) + 1], 5.0)
	var seen := read(card["until"]["meter"])
	run["seen"] = 0.0 if is_nan(seen) else seen

## What it is doing now, in words.
static func status(s: Dictionary) -> String:
	if not running(s):
		return "Not running."
	var i := int(s["run"]["card"])
	return "On card %d. Waiting until %s." % [i + 1, until_words(program(s)["cards"][i]["until"])]
