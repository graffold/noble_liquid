# cave_vent_art.gd — draws the OG's yeast vents in the cave as real air duct
# (user 12-22: "make vents look like airvents (bigger then pipes) with good
# texure, would also need the blower in the cave", and "the mainfold to look
# realolistic"). Art: tools/blender/build_cave_vents.py → assets/cave_vents/.
#
# A square's duct is put together from one-square pieces (128 px, drawn at
# half size on the 64 px grid), so any shape the pipe builder makes reads:
#   two opposite edges     → two stubs (a straight run)
#   two edges at a corner  → a gored elbow
#   three / four edges     → stubs + the T / cross fitting box
#   one edge               → a stub + an end cap
#   a valve                → stubs + the damper (its red lever)
#   up / down the shaft    → the riser to the ceiling / the floor grille
# Falls back to the old thin pipe when the art isn't there.
extends RefCounted

const DIR := "res://assets/cave_vents/"
const SCALE := 0.5
static var _cache: Dictionary = {}

static func tex(name: String) -> Texture2D:
	if not _cache.has(name):
		var p := DIR + name + ".png"
		_cache[name] = load(p) if ResourceLoader.exists(p) else null
	return _cache[name]

static func has_art() -> bool:
	return tex("duct_stub_e") != null and tex("duct_elbow_ne") != null

static func _letter(d: Vector2i) -> String:
	if d.x > 0:
		return "e"
	if d.x < 0:
		return "w"
	return "n" if d.y < 0 else "s"

static func _sprite(name: String) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex(name)
	s.scale = Vector2(SCALE, SCALE)
	return s

## One square of duct. `edges`: screen directions (Vector2i, y down) it joins
## on this floor; `up` / `down`: it also runs up / down the shaft; `part`:
## CaveState.PipePartType (1 T, 2 cross, 3 valve).
static func make_duct(edges: Array, up: bool, down: bool, part: int) -> Node2D:
	var n := Node2D.new()
	n.name = "VentDuct"
	var letters: Array = []
	for d in edges:
		letters.append(_letter(d))
	var corner: bool = letters.size() == 2 and not (letters.has("e") and letters.has("w")) and not (letters.has("n") and letters.has("s"))
	if corner and part != 3:
		n.add_child(_sprite("duct_elbow_%s%s" % ["n" if letters.has("n") else "s", "e" if letters.has("e") else "w"]))
	else:
		for l in letters:
			n.add_child(_sprite("duct_stub_" + l))
	if down:
		n.add_child(_sprite("duct_riser_down"))
	if up:
		n.add_child(_sprite("duct_riser_up"))
	var ew: bool = letters.has("e") or letters.has("w")
	match part:
		1:
			n.add_child(_sprite("duct_tee"))
		2:
			n.add_child(_sprite("duct_cross"))
		3:
			n.add_child(_sprite("duct_damper_ew" if ew or letters.is_empty() else "duct_damper_ns"))
		_:
			if letters.size() == 1 and not up and not down:
				n.add_child(_sprite("duct_cap_ew" if ew else "duct_cap_ns"))
			elif letters.size() >= 3:
				n.add_child(_sprite("duct_tee" if letters.size() == 3 else "duct_cross"))
	return n

# ─── the air pipes (user 12-23) ───────────────────────────────────────────────
# Smaller, brewery-style pipe (10 px) in its own lane of the square: the art is
# a light paint, tinted per sprite by the pipe's job (sky blue = air). The
# valve handle stays red. Drawn offset by AIR_LANE from the square's centre,
# so an air pipe, a yeast vent (centre) and a water pipe (WATER_LANE) can all
# share one square without touching.
const AIR_LANE := Vector2(-18, -18)
const WATER_LANE := Vector2(18, 18)

static func has_air_art() -> bool:
	return tex("air_stub_e") != null and tex("air_hub") != null

static func _tinted(name: String, tint: Color) -> Sprite2D:
	var s := _sprite(name)
	s.modulate = Color(tint.r, tint.g, tint.b, 1.0)
	return s

static func make_air_pipe(edges: Array, up: bool, down: bool, part: int, tint: Color) -> Node2D:
	var n := Node2D.new()
	n.name = "AirPipe"
	var letters: Array = []
	for d in edges:
		letters.append(_letter(d))
	if down:
		n.add_child(_tinted("air_riser_down", tint))
	for l in letters:
		n.add_child(_tinted("air_stub_" + l, tint))
	if up:
		n.add_child(_tinted("air_riser_up", tint))
	var ew: bool = letters.has("e") or letters.has("w")
	if part == 3:
		n.add_child(_tinted("air_valve_ew" if ew or letters.is_empty() else "air_valve_ns", tint))
		n.add_child(_sprite("air_valve_handle_ew" if ew or letters.is_empty() else "air_valve_handle_ns"))
	elif part == 1 or part == 2 or letters.size() >= 3:
		n.add_child(_tinted("air_hub", tint))
	elif letters.size() == 1 and not up and not down:
		n.add_child(_tinted("air_cap_ew" if ew else "air_cap_ns", tint))
	elif letters.size() == 2:
		n.add_child(_tinted("air_joint", tint))
	return n

# ─── the blower + manifold header at the Cave Entrance Manifold ──────────────
const BLOWER_FRAMES := 8
const BLOWER_FPS := 10.0

## The blower art (2 × 2 squares), animated while the vents run.
class Blower extends Node2D:
	var running := false
	var _spr: Sprite2D
	var _t := 0.0

	func _ready() -> void:
		_spr = Sprite2D.new()
		_spr.scale = Vector2(SCALE, SCALE)
		add_child(_spr)
		_show()

	func _process(delta: float) -> void:
		if not running:
			return
		_t += delta
		_show()

	func _show() -> void:
		var Art = load("res://scripts/cave/cave_vent_art.gd")
		if running:
			_spr.texture = Art.tex("vent_blower_run_%d" % (int(_t * BLOWER_FPS) % BLOWER_FRAMES))
		else:
			_spr.texture = Art.tex("vent_blower_idle")
