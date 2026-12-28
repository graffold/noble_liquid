# cave_explore.gd — what the player KNOWS about the cave (user 12-28: fog of war,
# clues to the wild yeast, a tool that finds metals + yeast by echo).
#
# CaveState owns one of these (CaveState.explore) and saves it. Pure rules, no
# drawing:
#   • EXPLORED: the squares your lamp has touched. cave_fog.gd hides the rest.
#   • CLUES: every wild yeast cavern still to be found leaks a smell (names its
#     flavor once you're near) and a pale bloom on the rock round its way in.
#   • ECHO: the Echo Fork (listen()). It's tuned to wild yeast, or to a metal
#     you've already dug a piece of.
extends RefCounted

const LAMP_RADIUS := 6.0        # squares the headlamp lights
const LAMP_RADIUS_DARK := 4.5   # Band 3 down, where it's pitch dark
const LAMP_RADIUS_LOW := 3.2    # ...with the lamp nearly flat

# How far a cavern's smell carries, in squares: a hint / its flavor / right here.
const SMELL_FAR := 13.0
const SMELL_NEAR := 7.5
const SMELL_HERE := 3.0
const SMELL_BELOW := 4.0        # through the floor or the ceiling
const BLOOM_RADIUS := 6.0       # the pale growth on the rock round the way in

const YEAST := "wild_yeast"
## Metals the fork can be tuned to -> name on its dial.
const METALS := {
	"copper": "Copper", "iron_ore": "Iron", "zinc_ore": "Zinc", "nickel_ore": "Nickel",
	"tin_ore": "Tin", "cobalt_ore": "Cobalt", "manganese_ore": "Manganese",
	"lead_ore": "Lead", "silver_ore": "Silver", "lithium_ore": "Lithium",
}
## item -> how it hears. `floors`: also hears yeast one floor up and down.
const FORKS := {
	"echo_fork_fine": {"name": "Fine Echo Fork", "metal": 12.0, "yeast": 24.0, "most": 10, "floors": 1},
	"echo_fork": {"name": "Echo Fork", "metal": 8.0, "yeast": 14.0, "most": 6, "floors": 0},
}

var cs: Node = null                  # CaveState
var tuning: String = YEAST           # SAVED
var _explored: Dictionary = {}       # SAVED: row -> PackedByteArray (COLS × DEPTH, 1 = seen)
var _echoed: Dictionary = {}         # SAVED: cavern id -> true (the fork found it; shown on the map)
var _known_metals: Dictionary = {}   # SAVED: ore -> true (you've dug one)

func _init(cave_state: Node = null) -> void:
	cs = cave_state

# ─── Explored squares ────────────────────────────────────────────────────────
func _index(col: int, depth: int) -> int:
	return depth * int(cs.COLS) + col

func is_explored(c: Vector3i) -> bool:
	if not _explored.has(c.y) or c.x < 0 or c.z < 0 or c.x >= cs.COLS or c.z >= cs.DEPTH:
		return false
	return (_explored[c.y] as PackedByteArray)[_index(c.x, c.z)] == 1

func mark(c: Vector3i) -> void:
	if c.x < 0 or c.z < 0 or c.x >= cs.COLS or c.z >= cs.DEPTH:
		return
	if not _explored.has(c.y):
		var fresh := PackedByteArray()
		fresh.resize(int(cs.COLS) * int(cs.DEPTH))
		_explored[c.y] = fresh
	_explored[c.y][_index(c.x, c.z)] = 1

func _mark_around(c: Vector3i) -> void:
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			mark(c + Vector3i(dx, 0, dz))

func lamp_radius(row: int) -> float:
	var hl = cs.get_node_or_null("/root/HeadlampState")
	if hl == null or not hl.is_dark(row):
		return LAMP_RADIUS
	return LAMP_RADIUS_LOW if hl.charge_min / maxf(1.0, hl.max_min()) <= 0.25 else LAMP_RADIUS_DARK

## Every square the lamp reaches from `from`: open squares with a clear line to
## them, plus the rock faces round those. Marks them explored and returns them
## (Vector3i -> true).
func look_from(from: Vector3i, radius: float) -> Dictionary:
	var open: Dictionary = {}   # Vector3i -> bool, so each square is asked about once
	var seen: Dictionary = {}
	var reach := ceili(radius)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			if Vector2(dx, dz).length() > radius:
				continue
			var c := from + Vector3i(dx, 0, dz)
			if c != from and (not _is_open(c, open) or not _clear_line(from, c, open)):
				continue
			for nx in range(-1, 2):
				for nz in range(-1, 2):
					seen[c + Vector3i(nx, 0, nz)] = true
	for c in seen:
		mark(c)
	return seen

func _is_open(c: Vector3i, open: Dictionary) -> bool:
	if not open.has(c):
		open[c] = cs.is_hollow(c.x, c.y, c.z)
	return open[c]

## Nothing solid between two squares. Light doesn't squeeze between two rocks
## that only touch at a corner.
func _clear_line(a: Vector3i, b: Vector3i, open: Dictionary) -> bool:
	var steps := maxi(absi(b.x - a.x), absi(b.z - a.z))
	var prev := a
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var c := Vector3i(roundi(lerpf(a.x, b.x, t)), a.y, roundi(lerpf(a.z, b.z, t)))
		if c != b and not _is_open(c, open):
			return false
		if c.x != prev.x and c.z != prev.z \
				and not _is_open(Vector3i(c.x, a.y, prev.z), open) and not _is_open(Vector3i(prev.x, a.y, c.z), open):
			return false
		prev = c
	return true

## What's known before you take a step: the cave mouth, and the OG's lanterns,
## still burning along his haulage way.
func _mark_start() -> void:
	for c in cs.entrance_pocket_cells():
		_mark_around(c)
	for c in cs.haulage_lanterns():
		_mark_around(c)

## A save from before the fog: everywhere you'd already dug or found is explored.
func _mark_from_old_save() -> void:
	for c in cs._modified:
		_mark_around(c)
	for c in cs.discovered_cavern_cells():
		_mark_around(c)
	for row in cs.lift_destinations():
		_mark_around(cs.lift_cell(row))
	var dug: Array = cs._player_dug_cells()
	if dug.is_empty():
		return
	for c in cs._cavern_defs():   # the old map marked every cavern you'd dug close to
		if not cs._cavern_discovered.has(int(c["id"])) and cs._cavern_within_sense_range(c, dug):
			_echoed[int(c["id"])] = true

# ─── Clues to the wild yeast ─────────────────────────────────────────────────
## The square a cavern's smell and bloom come from: its way in. The ice grotto's
## way in is the waterfall, one floor up.
func _leak_cell(c: Dictionary) -> Vector3i:
	return cs.waterfall_top if bool(c.get("grotto", false)) else c["entrance"]

## The strongest smell where you stand, or {}: {id, note_key, tier, stage 1-3,
## dir ("north-east", "below you"...)}.
func smell_at(here: Vector3i) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for c in cs._cavern_defs():
		if cs._cavern_discovered.has(int(c["id"])):
			continue
		var leak := _leak_cell(c)
		if leak == cs.NO_CELL or absi(leak.y - here.y) > 1:
			continue
		var flat := Vector2(leak.x - here.x, leak.z - here.z)
		var d := flat.length()
		var stage := 0
		var dir := ""
		if leak.y == here.y:
			stage = 3 if d <= SMELL_HERE else (2 if d <= SMELL_NEAR else (1 if d <= SMELL_FAR else 0))
			dir = compass(flat)
		elif d <= SMELL_BELOW:
			stage = 1
			d += SMELL_NEAR   # a smell on this floor wins
			dir = "below you" if leak.y > here.y else "above you"
		if stage > 0 and d < best_d:
			best_d = d
			best = {"id": int(c["id"]), "note_key": String(c["note_key"]), "tier": int(c["tier"]), "stage": stage, "dir": dir}
	return best

## +x is east, +y is north (cave columns and depth).
static func compass(v: Vector2) -> String:
	if v == Vector2.ZERO:
		return "right here"
	var names := ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"]
	return names[posmod(roundi(v.angle() / (PI / 4.0)), 8)]

static func note_name(key: String) -> String:
	return FlavorDatabase.get_note(key).display.to_lower() if FlavorDatabase.has_note(key) else key.replace("_", " ")

## The smell in words, for the toast when it gets stronger.
func smell_text(s: Dictionary) -> String:
	var note := note_name(String(s["note_key"]))
	match int(s["stage"]):
		1:
			if String(s["dir"]).ends_with("you"):
				return "Something alive and sour is seeping through the rock %s." % s["dir"]
			return "A faint sour, living smell drifts in from the %s…" % s["dir"]
		2:
			return "The smell's stronger now: %s, from the %s. Look for pale bloom on the rock." % [note, s["dir"]]
	return "%s, thick in the air. The way in is close: dig where the bloom is thickest." % note.capitalize()

## A few words for the corner of the screen.
func smell_line(s: Dictionary) -> String:
	var strength: String = ["", "faint", "strong", "very strong"][int(s["stage"])]
	var what := "something sour" if int(s["stage"]) == 1 else note_name(String(s["note_key"]))
	return "Smell: %s, %s, %s" % [what, strength, s["dir"]]

## Bloom on a floor: Vector3i -> 1..3 (3 = right at the way in). Patchy further out.
func bloom_on(row: int) -> Dictionary:
	var out: Dictionary = {}
	var reach := ceili(BLOOM_RADIUS)
	for c in cs._cavern_defs():
		var leak := _leak_cell(c)
		if leak.y != row or leak == cs.NO_CELL or cs._cavern_discovered.has(int(c["id"])):
			continue
		for dx in range(-reach, reach + 1):
			for dz in range(-reach, reach + 1):
				var d := Vector2(dx, dz).length()
				var cell := leak + Vector3i(dx, 0, dz)
				if d > BLOOM_RADIUS or not cs.in_floor(cell) or cs.is_cavern_cell(cell.x, cell.y, cell.z):
					continue
				var level := 3 if d < 1.0 else (2 if d <= 2.9 else 1)
				if level < 3 and cs._rand01(cell.x, cell.y, cell.z, 610) > 1.05 - d * 0.11:
					continue
				out[cell] = maxi(level, int(out.get(cell, 0)))
	return out

# ─── The Echo Fork ───────────────────────────────────────────────────────────
## The best fork you own, "" if none.
func fork() -> String:
	var inv = cs.get_node_or_null("/root/CraftingInventory")
	for item in FORKS:
		if inv and int(inv.get_count(item)) > 0:
			return item
	return ""

func note_ore(ore: String) -> void:
	if METALS.has(ore):
		_known_metals[ore] = true

## You need a piece of a metal to tune the fork to it.
func knows_metal(ore: String) -> bool:
	if not _known_metals.has(ore):
		var inv = cs.get_node_or_null("/root/CraftingInventory")
		if inv and int(inv.get_count(ore)) > 0:
			note_ore(ore)
	return _known_metals.has(ore)

func tuning_name() -> String:
	return "Wild yeast" if tuning == YEAST else String(METALS.get(tuning, tuning))

func tune(to: String) -> bool:
	if to != YEAST and not (METALS.has(to) and knows_metal(to)):
		return false
	tuning = to
	return true

## Strike the fork at `here`: what rings back, nearest first. Each echo is
## {cell, dist, kind, floor (-1 above, 0, 1 below), label}. A plain fork is a
## little off about yeast that's far away. Yeast it finds goes on the cave map.
func listen(here: Vector3i) -> Array:
	var f: Dictionary = FORKS.get(fork(), {})
	if f.is_empty():
		return []
	var out: Array = _hear_yeast(here, f) if tuning == YEAST else _hear_metal(here, f)
	out.sort_custom(func(a, b): return a["dist"] < b["dist"])
	return out.slice(0, int(f["most"]))

func _hear_metal(here: Vector3i, f: Dictionary) -> Array:
	var out: Array = []
	var r: float = f["metal"]
	for dx in range(-int(r), int(r) + 1):
		for dz in range(-int(r), int(r) + 1):
			var d := Vector2(dx, dz).length()
			var c := here + Vector3i(dx, 0, dz)
			if d > r or not cs.in_floor(c):
				continue
			var cell: Dictionary = cs.get_cell(c.x, c.y, c.z)
			if int(cell.get("state", 0)) == cs.CellState.ROCK and String(cell.get("ore_var", "")) == tuning:
				out.append({"cell": c, "dist": d, "kind": tuning, "floor": 0, "label": ""})
	return out

func _hear_yeast(here: Vector3i, f: Dictionary) -> Array:
	var out: Array = []
	var fine: bool = int(f["floors"]) > 0
	for c in cs._cavern_defs():
		var id := int(c["id"])
		var up_down: int = int(c["row"]) - here.y
		if cs._cavern_discovered.has(id) or absi(up_down) > int(f["floors"]):
			continue
		var lo: Vector3i = c["lo"]
		var hi: Vector3i = c["hi"]
		var mid := Vector3i((lo.x + hi.x) / 2, here.y, (lo.z + hi.z) / 2)
		var d := Vector2(mid.x - here.x, mid.z - here.z).length()
		if d > float(f["yeast"]):
			continue
		if not fine:
			var off := d * 0.2
			mid += Vector3i(roundi((cs._rand01(id, 0, 0, 611) * 2.0 - 1.0) * off), 0, roundi((cs._rand01(id, 0, 0, 612) * 2.0 - 1.0) * off))
		_echoed[id] = true
		var label := note_name(String(c["note_key"])).capitalize() if fine else "Wild yeast"
		if up_down != 0:
			label += " (floor below)" if up_down > 0 else " (floor above)"
		out.append({"cell": mid, "dist": d, "kind": YEAST, "floor": up_down, "label": label})
	return out

func is_echoed(cavern_id: int) -> bool:
	return _echoed.has(cavern_id)

# ─── Save / load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	var rows := {}
	for row in _explored:
		rows[str(row)] = Marshalls.raw_to_base64((_explored[row] as PackedByteArray).compress(FileAccess.COMPRESSION_DEFLATE))
	return {"rows": rows, "echoed": _echoed.keys(), "metals": _known_metals.keys(), "tuning": tuning}

## Call after the rest of CaveState has loaded. `d` is {} for an older save.
func load_save_data(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		_mark_from_old_save()
		return
	var n: int = int(cs.COLS) * int(cs.DEPTH)
	var rows: Dictionary = d.get("rows", {})
	for k in rows:
		var bytes := Marshalls.base64_to_raw(String(rows[k])).decompress(n, FileAccess.COMPRESSION_DEFLATE)
		if bytes.size() == n:
			_explored[int(k)] = bytes
	for id in d.get("echoed", []):
		_echoed[int(id)] = true
	for ore in d.get("metals", []):
		_known_metals[String(ore)] = true
	tuning = String(d.get("tuning", YEAST))

## A fresh cave: nothing seen but the mouth and the lanterns.
func reset() -> void:
	_explored.clear()
	_echoed.clear()
	_known_metals.clear()
	tuning = YEAST
	_mark_start()
