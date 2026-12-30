# pack_cell.gd — a packing table the player builds out of small parts (LineSim's packer "Build
# your own"): containers come in one at a time at the left, and six have to end up in a carrier.
#
# Pure logic on a plain Dictionary (own["cell"]): parts on a grid of squares, the control box's
# rules, and what's on the table. One container a square.
#
#   smooth plate   somewhere to stand. Nothing moves by itself: the next one in pushes the row on
#   stop rod       up, it holds whatever's in its square
#   pusher         shoves a row one square over. If another slides in behind it meanwhile, it jams
#   lane divider   sends so many to the lane above, then as many to the lane below
#   light beam     sees when there's one in its square
#   counter        counts those that pass, and says so at a number the player sets
#   control box    room for four rules: when this happens, do that
class_name PackCell

const W := 9
const H := 7
const ENTRY := Vector2i(0, 3)
const RULES := 4                 # in each control box
const OUT_S := 0.28              # a pusher's stroke, and back
const BACK_S := 0.22
const SWAP_S := 0.6              # a full carrier away, an empty one in its place
const CLEAR_S := 2.5             # someone freeing a jam
const PARTS := {
	"plate": {"name": "Smooth plate", "price": 25, "about": "A flat steel floor. Bottles only move on it when something pushes them."},
	"rod": {"name": "Stop rod", "price": 180, "about": "Comes up and holds whatever is in its square."},
	"pusher": {"name": "Pusher", "price": 450, "about": "Shoves a row one square over, away from the pusher."},
	"divider": {"name": "Lane divider", "price": 300, "about": "Sends a few to the lane above, then a few to the lane below."},
	"beam": {"name": "Light beam", "price": 120, "about": "Sees when there is one in its square, and when it has gone."},
	"counter": {"name": "Counter", "price": 160, "about": "Counts them as they pass, and speaks up at your number."},
	"box": {"name": "Control box", "price": 500, "about": "Holds four rules: when this happens, do that."},
	"carrier": {"name": "Six pack carrier", "price": 0, "about": "Where six have to end up. A fresh one comes when it's full."},
}
## What each part can say (rules' "when") and be told (rules' "do").
const SAYS := {"beam": {"see": "sees one", "clear": "is clear again"}, "counter": {"full": "has counted"}, "pusher": {"home": "is back"}, "carrier": {"ready": "is a fresh one"}}
const TOLD := {"rod": {"up": "comes up", "down": "goes down"}, "pusher": {"push": "pushes"}, "counter": {"zero": "starts from 0"}}
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]

var cell: Dictionary
var live: Dictionary           # items: [x, y, from x, from y, seconds left, of how many]
var packed: Callable = func() -> void: pass          # six are in a carrier
var _at := {}                    # square → container
var _said: Array = []            # [part id, what], this step
static var _best := {}           # what a table can do, by its parts and the belt's speed

func _init(state: Dictionary) -> void:
	cell = state
	if not cell.has("parts"):
		cell.merge({"parts": [], "rules": [], "next": 1})
	if not cell.has("live"):
		reset()
	live = cell["live"]

## Clear the table and put every part back to how it starts.
func reset() -> void:
	if not cell.has("live"):
		cell["live"] = {}
	live = cell["live"]                    # the same one, since every picture of the line shares it
	live.merge({"items": [], "gap": 0.0, "parts": {}, "jams": 0, "sixes": 0, "wait": 0.0, "idle": 0.0}, true)     # wait: seconds with no room for the next one; idle: since one came

# ── Parts ─────────────────────────────────────────────────────────

func parts(k := "") -> Array:
	return cell["parts"].filter(func(p: Dictionary) -> bool: return k == "" or p["k"] == k)

func part(id: int) -> Dictionary:
	for p: Dictionary in cell["parts"]:
		if int(p["id"]) == id:
			return p
	return {}

## What a part's doing: {up, t, state, n, side, seen, order}.
func now(p: Dictionary) -> Dictionary:
	var id := str(int(p["id"]))
	if not live["parts"].has(id):
		live["parts"][id] = {"up": bool(p.get("up", false)), "t": 0.0, "state": "", "n": 0, "side": -1, "seen": false, "order": false}
	return live["parts"][id]

static func at(p: Dictionary) -> Vector2i:
	return Vector2i(int(p["x"]), int(p["y"]))

static func dir(p: Dictionary) -> Vector2i:
	return DIRS[int(p.get("d", 0)) % 4]

## The squares a part takes.
static func squares(p: Dictionary) -> Array:
	var out: Array = []
	var a := at(p)
	match str(p["k"]):
		"pusher":
			for n in int(p.get("n", 3)):
				out.append(a + (Vector2i(n, 0) if dir(p).x == 0 else Vector2i(0, n)))
		"carrier":
			var size := Vector2i(3, 2) if int(p.get("d", 0)) % 2 == 0 else Vector2i(2, 3)
			for y in size.y:
				for x in size.x:
					out.append(a + Vector2i(x, y))
		_:
			out.append(a)
	return out

static func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H

## These sit on a plate, with others; the rest need the square to themselves.
static func sits_on(k: String) -> bool:
	return k in ["rod", "beam", "counter"]

func here(c: Vector2i, k := "") -> Array:
	return parts(k).filter(func(p: Dictionary) -> bool: return c in squares(p))

## Why `p` can't go there ("" = it can).
func problem(p: Dictionary) -> String:
	for c: Vector2i in squares(p):
		if not inside(c):
			return "That hangs over the edge."
		for o: Dictionary in here(c):
			if o.get("id", -1) == p.get("id", -2):
				continue
			if sits_on(p["k"]) and o["k"] != p["k"] and not o["k"] in ["pusher", "box"]:
				continue
			if sits_on(o["k"]) and p["k"] in ["plate", "carrier", "divider"]:
				continue
			return "There's a %s there already." % str(PARTS[o["k"]]["name"]).to_lower()
	return ""

## A new one, not put down yet.
func fresh(k: String, c: Vector2i) -> Dictionary:
	var p := {"k": k, "x": c.x, "y": c.y, "id": int(cell["next"])}
	p.merge({"pusher": {"d": 3, "n": 3}, "carrier": {"d": 0}, "divider": {"n": 3}, "counter": {"n": 6}, "rod": {"up": false}}.get(k, {}))
	return p

## Puts a part down (and a plate under what needs one). Returns its id, or -1.
func add(k: String, c: Vector2i, opts := {}) -> int:
	var p := fresh(k, c)
	p.merge(opts, true)
	if problem(p) != "":
		return -1
	cell["next"] = int(cell["next"]) + 1
	cell["parts"].append(p)
	if sits_on(k) and here(c, "plate").is_empty() and here(c, "carrier").is_empty() and here(c, "divider").is_empty():
		add("plate", c)
	return int(p["id"])

func remove(id: int) -> void:
	var p := part(id)
	if p.is_empty():
		return
	cell["parts"].erase(p)
	cell["rules"] = cell["rules"].filter(func(r: Dictionary) -> bool: return int(r["when"][0]) != id and int(r["do"][0]) != id)
	if p["k"] in ["plate", "divider", "carrier"]:         # what stood on it goes with it
		for c: Vector2i in squares(p):
			for o: Dictionary in here(c):
				if sits_on(o["k"]):
					remove(int(o["id"]))
	cell["rules"].resize(mini(cell["rules"].size(), most_rules()))
	reset()

func most_rules() -> int:
	return parts("box").size() * RULES

func rule(when: int, what: String, then: int, act: String) -> void:
	if cell["rules"].size() < most_rules():
		cell["rules"].append({"when": [when, what], "do": [then, act]})

static func price(state: Dictionary) -> int:
	var n := 0
	for p: Dictionary in state.get("parts", []):
		n += int(PARTS[p["k"]]["price"])
	return n

## Everything a rule could wait for / do: [[part id, word], ...].
func can_say() -> Array:
	return _words(SAYS)

func can_do() -> Array:
	return _words(TOLD)

func _words(from: Dictionary) -> Array:
	var out: Array = []
	for p: Dictionary in cell["parts"]:
		for w: String in from.get(p["k"], {}):
			out.append([int(p["id"]), w])
	return out

## "Pusher 1", "Light beam 2": numbered by kind.
func name_of(id: int) -> String:
	var p := part(id)
	if p.is_empty():
		return "?"
	var all := parts(p["k"])
	return str(PARTS[p["k"]]["name"]) + (" %d" % (all.find(p) + 1) if all.size() > 1 else "")

func words(pair: Array, table: Dictionary) -> String:
	var p := part(int(pair[0]))
	if p.is_empty():
		return "?"
	var w := str(table[p["k"]].get(pair[1], "?"))
	return name_of(int(pair[0])) + " " + w + (" %d" % int(p["n"]) if p["k"] == "counter" and pair[1] == "full" else "")

# ── Running ───────────────────────────────────────────────────────

## `offer` hands over the next one from the belt (false = none there); `gap` = seconds between
## two; `hand` = someone's there to free a jam.
func step(dt: float, offer: Callable, gap: float, hand: bool) -> void:
	_said.clear()
	_at.clear()
	for it: Array in live["items"]:
		it[4] = maxf(float(it[4]) - dt, 0.0)
		_at[Vector2i(int(it[0]), int(it[1]))] = it
	for p: Dictionary in cell["parts"]:
		match str(p["k"]):
			"pusher": _pusher(p, dt, hand)
			"carrier": _carrier(p, dt)
	live["gap"] = maxf(float(live["gap"]) - dt, 0.0)
	live["idle"] = float(live["idle"]) + dt
	var room := _open(ENTRY) and (not _at.has(ENTRY) or _can_shove(ENTRY))
	if float(live["gap"]) <= 0.0 and room:
		live["wait"] = 0.0
	else:
		live["wait"] = float(live["wait"]) + dt
	if float(live["gap"]) <= 0.0 and room and offer.call():
		if _at.has(ENTRY):
			_shove(ENTRY, gap)
		_place([ENTRY.x, ENTRY.y, ENTRY.x - 1, ENTRY.y, gap, gap], ENTRY)
		live["items"].append(_at[ENTRY])
		live["gap"] = gap
		live["idle"] = 0.0
	for p: Dictionary in parts("beam"):
		var sees: bool = _at.has(at(p)) and float(_at[at(p)][4]) <= 0.0
		if sees != bool(now(p)["seen"]):
			now(p)["seen"] = sees
			_said.append([int(p["id"]), "see" if sees else "clear"])
	for r: Dictionary in cell["rules"].slice(0, most_rules()):
		for s: Array in _said:
			if s[0] == int(r["when"][0]) and s[1] == r["when"][1]:
				_tell(int(r["do"][0]), str(r["do"][1]))

func _tell(id: int, act: String) -> void:
	var p := part(id)
	if p.is_empty():
		return
	match act:
		"up", "down": now(p)["up"] = act == "up"
		"push": now(p)["order"] = true           # it goes as soon as it can
		"zero": now(p)["n"] = 0

## Something can stand there.
func _open(c: Vector2i) -> bool:
	for p: Dictionary in here(c):
		if p["k"] in ["plate", "divider"]:
			return true
		if p["k"] == "carrier":
			return now(p)["state"] != "away"
	return false

## Where the one in this square goes when it's pushed on from behind (itself = nowhere).
func _on_from(c: Vector2i) -> Vector2i:
	for p: Dictionary in here(c, "rod"):
		if now(p)["up"]:
			return c
	var div := here(c, "divider")
	var to := c + Vector2i(1, int(now(div[0])["side"]) if not div.is_empty() else 0)
	return to if _may_cross(c, to) else c

## Carriers have sides: in, but not out again.
func _may_cross(c: Vector2i, to: Vector2i) -> bool:
	var from := here(c, "carrier")
	return _open(to) and (from.is_empty() or to in squares(from[0]))

func _can_shove(c: Vector2i) -> bool:
	var to := _on_from(c)
	return to != c and float(_at[c][4]) <= 0.0 and (not _at.has(to) or _can_shove(to))

func _shove(c: Vector2i, secs: float) -> void:
	var to := _on_from(c)
	if _at.has(to):
		_shove(to, secs)
	_move(c, to, secs)
	for p: Dictionary in here(c, "divider"):
		var d := now(p)
		d["n"] = int(d["n"]) + 1
		if int(d["n"]) >= int(p["n"]):
			d["n"] = 0
			d["side"] = -int(d["side"])

func _move(c: Vector2i, to: Vector2i, secs: float) -> void:
	var it: Array = _at[c]
	_at.erase(c)
	it[2] = c.x
	it[3] = c.y
	it[0] = to.x
	it[1] = to.y
	it[4] = secs
	it[5] = secs
	_place(it, to)

func _place(it: Array, c: Vector2i) -> void:
	_at[c] = it
	for p: Dictionary in here(c, "counter"):
		var k := now(p)
		k["n"] = int(k["n"]) + 1
		if int(k["n"]) >= int(p["n"]):
			k["n"] = 0
			_said.append([int(p["id"]), "full"])
	for p: Dictionary in parts("pusher"):                # slid in behind a pusher that's out
		if now(p)["state"] in ["out", "back"] and c in front(p):
			now(p)["state"] = "jam"
			now(p)["t"] = CLEAR_S
			live["jams"] = int(live["jams"]) + 1

## The squares it pushes from.
static func front(p: Dictionary) -> Array:
	return squares(p).map(func(c: Vector2i) -> Vector2i: return c + dir(p))

func _can_push(c: Vector2i, d: Vector2i) -> bool:
	return float(_at[c][4]) <= 0.0 and _may_cross(c, c + d) and (not _at.has(c + d) or _can_push(c + d, d))

func _push(c: Vector2i, d: Vector2i) -> void:
	if _at.has(c + d):
		_push(c + d, d)
	_move(c, c + d, OUT_S)

func _pusher(p: Dictionary, dt: float, hand: bool) -> void:
	var s := now(p)
	s["t"] = maxf(float(s["t"]) - (dt if s["state"] != "jam" or hand else 0.0), 0.0)
	if float(s["t"]) > 0.0:
		return
	match str(s["state"]):
		"out":
			s["state"] = "back"
			s["t"] = BACK_S
		"back", "jam":
			s["state"] = ""
			_said.append([int(p["id"]), "home"])
		_:
			var row := front(p).filter(func(c: Vector2i) -> bool: return _at.has(c))
			if not s["order"] or not row.all(func(c: Vector2i) -> bool: return _can_push(c, dir(p))):
				return
			s["order"] = false
			for c: Vector2i in row:
				_push(c, dir(p))
			s["state"] = "out"                             # after, so its own row doesn't jam it
			s["t"] = OUT_S

func _carrier(p: Dictionary, dt: float) -> void:
	var s := now(p)
	if s["state"] == "away":
		s["t"] = float(s["t"]) - dt
		if float(s["t"]) <= 0.0:
			s["state"] = ""
			_said.append([int(p["id"]), "ready"])
		return
	var all := squares(p)
	if all.all(func(c: Vector2i) -> bool: return _at.has(c) and float(_at[c][4]) <= 0.0):
		for c: Vector2i in all:
			live["items"].erase(_at[c])
			_at.erase(c)
		s["state"] = "away"
		s["t"] = SWAP_S
		live["sixes"] = int(live["sixes"]) + 1
		packed.call()

## Takes off what's left at the end of a run.
func sweep_up() -> int:
	var n: int = live["items"].size()
	live["items"].clear()
	return n

func is_jammed() -> bool:
	return parts("pusher").any(func(p: Dictionary) -> bool: return now(p)["state"] == "jam")

## Containers a second it gets through with the belt always full, someone there for jams.
func best(gap: float) -> float:
	var key := hash([cell["parts"], cell["rules"], snappedf(gap, 0.001)])
	if not _best.has(key):
		var t := PackCell.new({"parts": cell["parts"].duplicate(true), "rules": cell["rules"].duplicate(true), "next": 0})
		var yes := func() -> bool: return true
		for i in 240:
			t.step(LineSim.STEP, yes, gap, true)
		var from: int = t.live["sixes"]
		for i in 600:
			t.step(LineSim.STEP, yes, gap, true)
		if _best.size() > 200:
			_best.clear()
		_best[key] = (int(t.live["sixes"]) - from) * 6 / (600 * LineSim.STEP)
	return _best[key]

# ── Help ──────────────────────────────────────────────────────────

## A table that works, to learn from or start with: fill a row of three, hold the next one back,
## push the row into the carrier; twice.
func example() -> void:
	cell["parts"] = []
	cell["rules"] = []
	cell["next"] = 1
	reset()
	for x in 4:
		add("plate", Vector2i(x, 3))
	add("carrier", Vector2i(1, 1))
	var push := add("pusher", Vector2i(1, 4))
	var rod := add("rod", Vector2i(0, 3))
	var beam := add("beam", Vector2i(3, 3))
	add("box", Vector2i(5, 5))
	rule(beam, "see", rod, "up")
	rule(beam, "see", push, "push")
	rule(push, "home", rod, "down")

## What stops it working, or slows it ("" = nothing).
func hint() -> String:
	if parts("carrier").is_empty():
		return "Put a six pack carrier on the table. That's where they have to end up."
	if here(ENTRY).filter(func(p: Dictionary) -> bool: return p["k"] in ["plate", "divider", "carrier"]).is_empty():
		return "They come in at the arrow on the left. Put a smooth plate there for them to stand on."
	if is_jammed():
		return "Jammed: one slid in behind the pusher. Whoever packs has to free it. A stop rod can hold the next ones back while it pushes."
	for p: Dictionary in cell["parts"]:
		if TOLD.has(p["k"]) and p["k"] != "counter" and not cell["rules"].any(func(r: Dictionary) -> bool: return int(r["do"][0]) == int(p["id"])):
			return "%s never does anything, because no rule tells it to.%s" % [name_of(int(p["id"])), " Rules need a control box." if most_rules() == 0 else ""]
	for p: Dictionary in parts("rod"):
		if now(p)["up"] and float(live["wait"]) > 3.0:
			return "%s is still up, so nothing gets past it. Give it a rule to go down." % name_of(int(p["id"]))
	for p: Dictionary in parts("pusher"):
		if now(p)["order"] and float(live["wait"]) > 3.0:
			return "%s can't push: there's nowhere for the row to go. It needs a plate or a carrier with room on the other side." % name_of(int(p["id"]))
	if int(live["jams"]) > 0:
		return "It jams now and then: another slides in behind the pusher. Hold them back with a stop rod while it pushes."
	if float(live["wait"]) > 4.0 and live["items"].size() > 0:
		return "Nothing's moving. Follow the row from the arrow and see where it's stuck."
	return ""
