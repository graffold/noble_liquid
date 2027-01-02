# control_panel.gd — programs the player writes, and the panel that runs them.
#
# A panel is a CellarGear piece ("control_panel"). Its state is the fifth thing in its gear
# entry: {"panel", "programs", "picked", "run", "log"}. A program is a list of step cards:
#   {"do": [[what, with], …], "until": {"is", "meter", "n"}}
# The panel does everything on a card at once, waits until that card's "until" is true, and goes
# on to the next. It does exactly what the cards say, every time: nothing here is left to luck,
# so a bad result is always a mistake on a card. `log` says afterwards what happened.
#
# A card marked "always" is a "whenever" card. It isn't a step: for as long as the program runs,
# it does its job each time its "until" comes true.
#
# Only automatic valves listen to it. What the kettle's pump and the cooler do with the wort is
# PanelKnockout, what comes out of a tank's cone is PanelYeast, filtering is
# PanelFilter, a pump in the pipe is PipePump; what a card waits for is read from the meters (PipeMeters).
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
	"cone": {"name": "Run the cone of", "with": "cone", "start": ""},
	"cone_stop": {"name": "Shut the cone", "with": ""},
	"filter": {"name": "Start the filter", "with": "filter", "start": ""},
	"filter_speed": {"name": "Filter speed", "with": "pct", "start": 60, "step": 10, "low": 0, "high": 100},
	"filter_de": {"name": "Dose DE into the filter", "with": ""},
	"filter_push": {"name": "Push the filter out", "with": ""},
	"filter_stop": {"name": "Stop the filter", "with": ""},
	"pump_on": {"name": "Run the pump", "with": "pump", "start": 0},
	"pump_off": {"name": "Stop the pump", "with": "pump", "start": 0},
	"hops": {"name": "Add the dry hops to", "with": "tank", "start": ""},
	"air_on": {"name": "Blow air into", "with": "prop", "start": ""},
	"air_off": {"name": "Stop the air in", "with": "prop", "start": ""},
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
	"filter": {"name": "the filter is done"},
	"button": {"name": "someone presses Go on"},
	"now": {"name": "nothing, go straight on"},
}
## What only a step can wait for, not a "whenever" card.
const STEPS_ONLY := ["button", "now"]
## A number to start from, and how far one press moves it.
const METER_N := {"conductivity": [1.0, 0.1], "temperature": [70.0, 1.0], "turbidity": [30.0, 5.0], "level": [90.0, 5.0], "flow": [50.0, 5.0], "pressure": [60.0, 5.0]}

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

## The water in the pipe and the filter to the drain, the beer to the bright tank, and DE
## whenever the pressure climbs (take that card out for another kind of filter).
static func filtering() -> Dictionary:
	return {"name": "Filtering", "cards": [
		{"do": [["open", 0], ["shut", 0], ["filter", ""]], "until": {"is": "above", "meter": "", "n": 1.0}},
		{"do": [["open", 0], ["shut", 0]], "until": {"is": "filter", "meter": "", "n": 0.0}},
		{"do": [["filter_push", 0], ["filter_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
		{"do": [["filter_de", 0]], "until": {"is": "above", "meter": "", "n": 60.0}, "always": true},
	]}

## A tank round on itself through its dry hops. What stands in the pipe goes to the drain first.
## 1500 gallons is about ten times round a 5 BBL tank.
static func dry_hop() -> Dictionary:
	return {"name": "Dry hop", "cards": [
		{"do": [["hops", ""], ["open", 0], ["open", 0], ["shut", 0], ["pump_on", 0]], "until": {"is": "above", "meter": "", "n": 1.0}},
		{"do": [["open", 0], ["shut", 0]], "until": {"is": "gal", "meter": "", "n": 1500.0}},
		{"do": [["pump_off", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
	]}

## A yeast prop tank that has wort and yeast in it: air until the yeast has eaten the wort (the tank's
## conductivity drops), no air until it has sunk and the tank looks clear, then the yeast into a keg and not the thin stuff after it.
static func grow() -> Dictionary:
	return {"name": "Grow yeast", "cards": [
		{"do": [["air_on", ""]], "until": {"is": "below", "meter": "", "n": 1.6}},
		{"do": [["air_off", ""]], "until": {"is": "below", "meter": "", "n": 30.0}},
		{"do": [["open", 0], ["cone", ""]], "until": {"is": "above", "meter": "", "n": 65.0}},
		{"do": [], "until": {"is": "below", "meter": "", "n": 60.0}},
		{"do": [["cone_stop", 0], ["shut_all", 0]], "until": {"is": "now", "meter": "", "n": 0.0}},
	]}

## A new program of a kind: "" (blank) or one of these, to fill in.
const STARTERS := [["", "Blank program"], ["knockout", "Knockout"], ["harvest", "Yeast harvest"], ["dump", "Yeast dump"], ["filtering", "Filtering"], ["dry_hop", "Dry hop"], ["grow", "Grow yeast"]]

static func starter(kind: String) -> Dictionary:
	match kind:
		"knockout": return knockout()
		"harvest": return harvest()
		"dump": return dump()
		"filtering": return filtering()
		"dry_hop": return dry_hop()
		"grow": return grow()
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

## What a card of this sort can name: "tank" a fermentor, "prop" a yeast prop tank, "cone" either,
## "filter" a filter.
static func refs(sort: String) -> Array[String]:
	if sort == "filter":
		return PanelFilter.refs()
	var all: Array[String] = []
	for t in _tanks():
		if (t is FermentorTank and sort != "prop") or (t is PropTank and sort != "tank"):
			all.append(_tank_key(t))
	all.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return all

static func thing_name(ref: String) -> String:
	var t := meter_on(ref)
	return FILL_IN if t == null else name_of(t)

## A tank, the kettle or a filter.
static func name_of(t: Node) -> String:
	if t is Vessel:
		return t.vessel_key.capitalize()
	return PanelFilter.title(t) if PanelFilter._kind(t) != "" else HeaderRouter.display_name(t)

static func _tanks() -> Array[Node]:
	var all: Array[Node] = []
	for group: String in ["fermentor_tanks", "bright_tanks", PropTank.TANKS_GROUP]:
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
	for f in PanelFilter.all():
		if f is DEFilter:
			all.append(PanelFilter.ref(f) + ":pressure")
	return all

static func _tank_key(t: Node) -> String:
	return "%s%d" % ["fermentor_tanks" if t is FermentorTank else PropTank.TANKS_GROUP if t is PropTank else "bright_tanks", t.tank_id]

static func meter_on(ref: String) -> Node:
	var at := ref.get_slice(":", 0)
	for p in parts():
		if at == "p%d" % p.part_id:
			return p
	for t in _tanks():
		if at == _tank_key(t):
			return t
	return PanelFilter.find(at)

static func meter_name(ref: String) -> String:
	var on := meter_on(ref)
	if on == null:
		return FILL_IN
	var type := ref.get_slice(":", 1)
	return "%s, %s" % [type.capitalize() if type != "flow" else "Flow", "pipe P%d" % on.part_id if on is ConnectablePart else name_of(on)]

## What the meter shows, in the units a card uses (% for cloudiness and level).
static func read(ref: String) -> float:
	var on := meter_on(ref)
	var type := ref.get_slice(":", 1)
	if on == null:
		return NAN
	var v := PanelFilter.pressure(on) if type == "pressure" else PipeMeters.reading(on, type)
	return v * 100.0 if type in ["turbidity", "level", "pressure"] else v

static func unit(ref: String) -> String:
	return {"conductivity": " mS", "temperature": "°F", "flow": " gal"}.get(ref.get_slice(":", 1), "%")

## How far one press moves the number a card waits for: bigger steps for big numbers.
static func step_of(u: Dictionary) -> float:
	var k: Dictionary = UNTIL[u["is"]]
	if not k.has("step"):
		return METER_N.get(str(u["meter"]).get_slice(":", 1), [0, 1.0])[1]
	return float(k["step"]) * (20.0 if float(u["n"]) >= 1000.0 else 10.0 if float(u["n"]) >= 200.0 else 1.0)

# ─── In words ────────────────────────────────────────────────────────────────

static func do_words(act: Array) -> String:
	var d: Dictionary = DO[act[0]]
	match d["with"]:
		"valve": return "%s %s" % [d["name"], valve_name(valve(int(act[1])))]
		"tank", "cone", "prop", "filter": return "%s %s" % [d["name"], thing_name(str(act[1]))]
		"pump":
			var p := PipePump.find(int(act[1]))
			return "%s %s" % [d["name"], FILL_IN] if p == null else String(d["name"]).replace("pump", "%s pump P%d" % [p.pump, p.part_id])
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
			elif DO[act[0]]["with"] == "pump" and PipePump.find(int(act[1])) == null:
				return "Card %d: pick the pump." % (i + 1)
			elif DO[act[0]]["with"] in ["tank", "cone", "prop", "filter"] and meter_on(str(act[1])) == null:
				return "Card %d: pick the %s." % [i + 1, {"filter": "filter", "prop": "prop tank"}.get(DO[act[0]]["with"], "tank")]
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
	if running(s):
		PanelFilter.settle(s)
		PipePump.stop(s)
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
	while running(s):
		var slice := PipePump.slice(s, SLICE)
		if left < slice:
			return
		left -= slice
		s["run"]["at"] = _now() - left
		step(s, slice)

static func step(s: Dictionary, minutes: float) -> void:
	var run: Dictionary = s["run"]
	PanelKnockout.flow(s, run["pump"], run["cool"], minutes)
	PanelYeast.flow(s, run.get("cone", ""), minutes)
	PanelFilter.flow(s, minutes)
	PipePump.flow(s, minutes)
	_watch(s)
	for i: int in program(s)["cards"].size():          # cards that wait for nothing follow at once
		if not running(s) or int(run["card"]) < 0 or not _reached(s, program(s)["cards"][int(run["card"])]["until"], run):
			return
		_next(s)

## The "whenever" cards: each does its job every time its moment comes, whatever step it is at.
static func _watch(s: Dictionary) -> void:
	var cards: Array = program(s)["cards"]
	for i: int in cards.size():
		if not running(s) or not cards[i].get("always", false):
			continue
		var run: Dictionary = s["run"]
		var u: Dictionary = cards[i]["until"]
		var mine: Dictionary = run.get_or_add("when", {}).get_or_add(str(i), {"since": run["at"], "seen": _seen(u), "was": false})
		mine["at"] = run["at"]
		var now := _reached(s, u, mine)
		if now and not mine["was"]:
			for act: Array in cards[i]["do"]:
				_do(s, act, i + 1)
			mine["since"] = run["at"]
			mine["seen"] = _seen(u)
		mine["was"] = now and not u["is"] in ["gal", "minutes"]

static func _seen(u: Dictionary) -> float:
	var v := read(u["meter"])
	return 0.0 if is_nan(v) else v

## `mark` is when the wait began: "at" (now), "since" and "seen" (the flow meter then).
static func _reached(s: Dictionary, u: Dictionary, mark: Dictionary) -> bool:
	var run: Dictionary = s["run"]
	match u["is"]:
		"above": return read(u["meter"]) > float(u["n"])          # NAN is neither
		"below": return read(u["meter"]) < float(u["n"])
		"gal": return read(u["meter"]) - float(mark["seen"]) >= float(u["n"])
		"minutes": return float(mark["at"]) - float(mark["since"]) >= float(u["n"])
		"empty": return PanelKnockout.kettle_gal() <= 0.0
		"keg": return PanelYeast.keg_full(run.get("cone", ""))
		"filter": return PanelFilter.done(s)
		"button": return run["go"]
	return true

## On to the next step: do everything on its card. A program of only "whenever" cards has no
## steps (card -1), and runs until it's stopped.
static func _next(s: Dictionary) -> void:
	var run: Dictionary = s["run"]
	var cards: Array = program(s)["cards"]
	var i := int(run["card"]) + 1
	while i < cards.size() and cards[i].get("always", false):
		i += 1
	run["since"] = run["at"]
	run["go"] = false
	if i >= cards.size():
		if int(run["card"]) >= 0 or cards.is_empty():
			stop(s, "%s is done." % program(s)["name"])
		return
	run["card"] = i
	for act: Array in cards[i]["do"]:
		_do(s, act, i + 1)
	run["seen"] = _seen(cards[i]["until"])

static func _do(s: Dictionary, act: Array, n: int) -> void:
	var run: Dictionary = s["run"]
	match act[0]:
		"open", "shut":
			var v := valve(int(act[1]))
			if v == null or not v.auto:
				note(s, "Card %d: there was no automatic valve to %s." % [n, act[0]])
			elif HardPipe.being_cleaned(v):
				note(s, "Card %d: %s is being washed, so it stayed as it was." % [n, valve_name(v)])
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
		"filter": PanelFilter.start(s, act[1])
		"filter_speed": PanelFilter.set_speed(s, int(act[1]))
		"filter_de": PanelFilter.dose(s)
		"filter_push": PanelFilter.push_out(s)
		"filter_stop": PanelFilter.settle(s)
		"pump_on": PipePump.start(s, int(act[1]))
		"pump_off": PipePump.stop(s, int(act[1]))
		"hops": PipePump.add_hops(s, act[1])
		"air_on", "air_off":
			var t := meter_on(act[1]) as PropTank
			if t != null:
				t.entry[4]["air"] = act[0] == "air_on"
		"alarm":
			note(s, "Card %d: the alarm rang." % n)
			_root().get_node("GameManager").show_toast("%s: the alarm is ringing on card %d." % [program(s)["name"], n], 5.0)

## What it is doing now, in words.
static func status(s: Dictionary) -> String:
	if not running(s):
		return "Not running."
	var i := int(s["run"]["card"])
	if i < 0:
		return "Running. Its cards are watching."
	return "On card %d. Waiting until %s." % [i + 1, until_words(program(s)["cards"][i]["until"])]
