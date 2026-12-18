# barrel_art.gd — draws the Blender oak barrels (assets/props/barrels, baked by
# tools/bake_barrel_art.gd in the brewery kegs' toon + ink look) to scale.
#   draw_rack(): a rack seen from the front — the oak cradle with barrels lying on
#                it, heads toward you. A rack has 4 slots: a 53-gal barrel fills
#                it, a 15 takes a level (2 slots), a 5 takes one slot (CaveAging).
#                Used by the cave cellar overlay and the OG's pantry.
#   draw_top():  one barrel lying, seen straight down (brewery steel racks).
# Everything is drawn at `px_per_m` (pantry / brewery 54.7, the cave's cells ~67).
class_name BarrelArt
extends RefCounted

const DIR := "res://assets/props/barrels/"
const BAKE_PX_PER_M := 400.0
const CRADLE_RAIL_M := 0.11          # rail height: barrels sit this high
const SLOT_X_M := 0.23               # small casks sit left / right of centre
const MUSTY := Color(0.55, 0.72, 0.45, 0.9)

static var _tex: Dictionary = {}

static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		var p := DIR + name + ".png"
		_tex[name] = load(p) if ResourceLoader.exists(p) else null
	return _tex[name]

static func _size_key(gal: int) -> int:
	return 53 if gal >= 40 else (15 if gal >= 10 else 5)

## Which slots each barrel takes, in rack order: [{gal, level, x_m}] (x from centre).
static func layout(sizes: Array) -> Array:
	var used := [false, false, false, false]
	var out: Array = []
	for g in sizes:
		var gal := _size_key(int(g))
		if gal == 53:
			out.append({"gal": 53, "level": 0, "x_m": 0.0})
			used = [true, true, true, true]
		elif gal == 15:
			var lvl := 0 if not (used[0] or used[1]) else 1
			used[lvl * 2] = true
			used[lvl * 2 + 1] = true
			out.append({"gal": 15, "level": lvl, "x_m": 0.0})
		else:
			var s := used.find(false)
			if s < 0:
				s = 3
			used[s] = true
			out.append({"gal": 5, "level": int(s / 2.0), "x_m": -SLOT_X_M if s % 2 == 0 else SLOT_X_M})
	return out

static func _draw_scaled(ci: CanvasItem, t: Texture2D, bottom_center: Vector2, k: float, mod := Color.WHITE) -> Rect2:
	var sz := t.get_size() * k
	var r := Rect2(bottom_center - Vector2(sz.x * 0.5, sz.y), sz)
	ci.draw_texture_rect(t, r, false, mod)
	return r

## A rack seen from the front, its foot (centre of the floor line) at `foot`.
## `sizes` = gallons of each barrel on it, `musty` = matching bools (mold specks).
## Falls back to plain shapes if the art is missing.
static func draw_rack(ci: CanvasItem, foot: Vector2, sizes: Array, px_per_m: float, musty: Array = []) -> void:
	var k := px_per_m / BAKE_PX_PER_M
	var cradle := tex("cradle_end")
	var rail_px := CRADLE_RAIL_M * px_per_m
	if cradle:
		_draw_scaled(ci, cradle, foot, k)
	else:
		ci.draw_rect(Rect2(foot + Vector2(-0.46 * px_per_m, -rail_px), Vector2(0.92 * px_per_m, rail_px)), Color(0.45, 0.29, 0.15))
	var lay := layout(sizes)
	# level 0 first, then a second cradle on top of them, then level 1
	var lower_top := 0.0
	for pass_lvl in [0, 1]:
		var base := foot + Vector2(0, -rail_px * 0.55 - (lower_top if pass_lvl == 1 else 0.0))
		if pass_lvl == 1:
			var any_up := false
			for e in lay:
				if int(e.level) == 1:
					any_up = true
			if not any_up:
				break
			# corner posts tie the two levels into one rack (drawn behind the upper barrels)
			var post_h := lower_top + rail_px * 1.6
			for sx in [-0.44, 0.44]:
				var pr := Rect2(foot + Vector2(sx * px_per_m - rail_px * 0.22, -post_h), Vector2(rail_px * 0.44, post_h))
				ci.draw_rect(pr, Color(0.4, 0.25, 0.12))
				ci.draw_rect(pr, Color(0.02, 0.02, 0.04), false, maxf(1.0, px_per_m * 0.006))
			if cradle:
				_draw_scaled(ci, cradle, base + Vector2(0, rail_px * 0.5), k)
			base += Vector2(0, -rail_px * 0.45)
		for i in lay.size():
			var e: Dictionary = lay[i]
			if int(e.level) != pass_lvl:
				continue
			var at := base + Vector2(float(e.x_m) * px_per_m, 0)
			var t := tex("barrel_%d_end" % int(e.gal))
			var r: Rect2
			if t:
				r = _draw_scaled(ci, t, at, k)
			else:
				var d: float = float({5: 0.30, 15: 0.42, 53: 0.64}[int(e.gal)]) * px_per_m
				r = Rect2(at - Vector2(d * 0.5, d), Vector2(d, d))
				ci.draw_rect(r, Color(0.55, 0.33, 0.17))
			if pass_lvl == 0:
				lower_top = maxf(lower_top, r.size.y * 0.97)   # the next level's rails sit clear above
			if i < musty.size() and bool(musty[i]):
				var hc := r.position + Vector2(r.size.x * 0.5, r.size.y * 0.72)
				for m in 6:
					ci.draw_circle(hc + Vector2(cos(m * 1.7) * r.size.x * 0.22, sin(m * 2.3) * r.size.y * 0.12), maxf(1.5, r.size.x * 0.03), MUSTY)

## One barrel lying, straight down from above, centred at `center` (axis up-down
## on screen). Returns the drawn rect.
static func draw_top(ci: CanvasItem, center: Vector2, gal: int, px_per_m: float) -> Rect2:
	var t := tex("barrel_%d_top" % _size_key(gal))
	if t == null:
		return Rect2()
	var sz := t.get_size() * (px_per_m / BAKE_PX_PER_M)
	var r := Rect2(center - sz * 0.5, sz)
	ci.draw_texture_rect(t, r, false)
	return r

# ── Stacks in the house look (art work/barrels 3d/build_barrel_stacks.py) ──────
# The same 30° ortho as the foeders / coolship. Two ways of stacking:
#   warehouse  red steel barrel racks the forklift stacks straight up (two 53s a
#              level): rack_base + rack_upper × (levels − 1), meta.rack.level_px apart
#   cave       no forklift: hand-stacked on oak gantry timbers, the top barrels in
#              the valley between two below — one sprite per 4-slot mix (cave_<mix>)
const STACK_DIR := "res://assets/props/barrels/stacks/"
static var _stack_meta: Dictionary = {}

static func stack_meta() -> Dictionary:
	if _stack_meta.is_empty():
		var f := FileAccess.open(STACK_DIR + "barrel_stacks_meta.json", FileAccess.READ)
		if f:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_stack_meta = d
	return _stack_meta

static func _stack_tex(name: String) -> Texture2D:
	var key := "stacks/" + name
	if not _tex.has(key):
		var p := STACK_DIR + name + ".png"
		_tex[key] = load(p) if ResourceLoader.exists(p) else null
	return _tex[key]

static func has_stack_art() -> bool:
	return stack_meta().has("rack") and _stack_tex("rack_base") != null

## Render px → game px at `px_per_m`.
static func _stack_k(px_per_m: float) -> float:
	return px_per_m / float(stack_meta().get("pxm", 109.36))

## A warehouse rack stack `levels` high, its footprint centre at `center`.
## Drawn bottom-up: each level sits on the pins of the one below and covers its top.
static func draw_warehouse_stack(ci: CanvasItem, center: Vector2, levels: int, px_per_m: float = 54.68) -> bool:
	var m: Dictionary = stack_meta().get("rack", {})
	var base := _stack_tex("rack_base")
	var upper := _stack_tex("rack_upper")
	if m.is_empty() or base == null or upper == null:
		return false
	var k := _stack_k(px_per_m)
	var anchor := Vector2(m.anchor[0], m.anchor[1]) * k
	var step := float(m.level_px) * k
	for lvl in max(1, levels):
		var t := base if lvl == 0 else upper
		ci.draw_texture_rect(t, Rect2(center - anchor - Vector2(0, step * lvl), t.get_size() * k), false)
	return true

## The global rectangle a warehouse rack stack covers on screen.
static func warehouse_stack_rect(center: Vector2, levels: int, px_per_m: float = 54.68) -> Rect2:
	var m: Dictionary = stack_meta().get("rack", {})
	var base := _stack_tex("rack_base")
	if m.is_empty() or base == null:
		return Rect2(center - Vector2(40, 90), Vector2(80, 110))
	var k := _stack_k(px_per_m)
	var anchor := Vector2(m.anchor[0], m.anchor[1]) * k
	var r := Rect2(center - anchor, base.get_size() * k)
	var step := float(m.level_px) * k
	r = r.merge(Rect2(r.position - Vector2(0, step * float(max(1, levels) - 1)), r.size))
	return r

## Height in game px of one warehouse rack level.
static func warehouse_level_px(px_per_m: float = 54.68) -> float:
	return float(stack_meta().get("rack", {}).get("level_px", 56.0)) * _stack_k(px_per_m)

## The sprite key for a cave rack holding `sizes` (gallons), biggest first.
static func cave_mix(sizes: Array) -> String:
	var g: Array = sizes.map(func(s): return _size_key(int(s)))
	g.sort()
	g.reverse()
	return "_".join(g.map(func(s): return str(s)))

## A hand-stacked cave rack, its footprint centre at `center`. `musty[i]` puts
## mold specks on barrel i's head. False if there's no sprite for this mix.
static func draw_cave_stack(ci: CanvasItem, center: Vector2, sizes: Array, px_per_m: float, musty: Array = []) -> bool:
	if sizes.is_empty():
		return true
	var mix := cave_mix(sizes)
	var m: Dictionary = stack_meta().get("cave_" + mix, {})
	var t := _stack_tex("cave_" + mix)
	if m.is_empty() or t == null:
		return false
	var k := _stack_k(px_per_m)
	var anchor := Vector2(m.anchor[0], m.anchor[1]) * k
	var origin := center - anchor
	ci.draw_texture_rect(t, Rect2(origin, t.get_size() * k), false)
	# slots run big → small (bottom row first): hand each barrel its slot by size
	var order: Array = range(sizes.size())
	order.sort_custom(func(a, b): return _size_key(int(sizes[a])) > _size_key(int(sizes[b])) or (_size_key(int(sizes[a])) == _size_key(int(sizes[b])) and a < b))
	var slots: Array = m.get("slots", [])
	for j in mini(order.size(), slots.size()):
		var i: int = order[j]
		if i < musty.size() and bool(musty[i]):
			var hc := origin + Vector2(slots[j].head[0], slots[j].head[1]) * k
			var r := float(slots[j].r) * k
			for s in 6:
				ci.draw_circle(hc + Vector2(cos(s * 1.7) * r * 0.55, sin(s * 2.3) * r * 0.45), maxf(1.2, r * 0.09), MUSTY)
	return true
