# sour_vessel_spec.gd — sizes and prices for the Sour Warehouse's coolship and
# foeders (user 12-21).
#
# A coolship batch fills one foeder, so the two come in the same sizes as the
# brewhouses (5 / 15 / 30 / 50 / 100 / 250 BBL). You start with a 5 BBL coolship
# and 5 BBL foeders; bigger ones are built at the computer (Equipment →
# Sour Warehouse), up to the size of your largest brewhouse:
#   · the coolship is rebuilt in place (it must be empty)
#   · a foeder upgrade rebuilds your smallest EMPTY foeder
#   · the blending tank is rebuilt in place too (it starts at 15 BBL and must
#     be empty) — big enough to blend a whole big foeder ("will need bigger
#     blending tank", user 12-21)
# A batch only goes into a coolship / foeder big enough for it (a little
# headroom, like any vessel). Too big, and it waits in line at the transfer
# panel until you build a bigger coolship — nothing is lost.
#
# Works whether or not the Sour Warehouse is loaded: live nodes are changed in
# place, otherwise SaveSystem's cached warehouse state is edited.
extends RefCounted
class_name SourVesselSpec

const STARTER_BBL := 5.0
## A vessel takes a batch up to this much over its rated size (headspace).
const HEADROOM := 1.1

static func sizes() -> Array:
	return BrewhouseSpec.all_sizes()

static func coolship_price(bbl: int) -> float:
	match bbl:
		15:  return 10_000.0
		30:  return 20_000.0
		50:  return 35_000.0
		100: return 70_000.0
		250: return 160_000.0
	return 5_000.0

## Oak's dear: a foeder costs more than the coolship of the same size.
static func foeder_price(bbl: int) -> float:
	match bbl:
		15:  return 14_000.0
		30:  return 28_000.0
		50:  return 45_000.0
		100: return 90_000.0
		250: return 200_000.0
	return 6_000.0

## The blending tank: stainless, jacketed, with an agitator — dearer per BBL than the pan.
const BLEND_STARTER_BBL := 15.0
static func blend_price(bbl: int) -> float:
	match bbl:
		30:  return 18_000.0
		50:  return 30_000.0
		100: return 60_000.0
		250: return 140_000.0
	return 9_000.0

## Does a `batch_bbl` batch fit a vessel rated `capacity_bbl`?
static func fits(batch_bbl: float, capacity_bbl: float) -> bool:
	return batch_bbl <= capacity_bbl * HEADROOM + 0.01

## Real sizes (ft), drawn by tools/blender/build_sour_vessels.py (keep in step).
## Foeder = oak, base diameter × height (≈15% headspace). Coolship = an open
## copper pan, length × depth, about a foot of wort, on a steel frame.
## Next to the brewery's tanks: a 5 BBL FV is 3.0 × 8.1 ft, a 50 BBL FV 4.8 × 21.9.
const FOEDER_FT := {5: Vector2(3.0, 4.0), 15: Vector2(4.2, 5.5), 30: Vector2(5.2, 7.0),
	50: Vector2(6.0, 8.5), 100: Vector2(7.6, 10.5), 250: Vector2(10.2, 14.0)}
const COOLSHIP_FT := {5: Vector2(6.5, 3.2), 15: Vector2(11.3, 5.5), 30: Vector2(16.0, 7.8),
	50: Vector2(20.6, 10.0), 100: Vector2(29.2, 14.2), 250: Vector2(46.2, 22.4)}
## Blending tank = diameter × overall height, like the brewery's bright tanks.
const BLEND_FT := {15: Vector2(3.95, 9.7), 30: Vector2(4.6, 13.3), 50: Vector2(5.3, 16.2),
	100: Vector2(6.4, 21.5), 250: Vector2(9.9, 23.2)}
const PX_PER_FT := 50.0 / 3.0   # the brewery's 3-ft tiles (BrewhouseLayout.PX_PER_TILE / 3)

## The drawn size for a capacity: the smallest standard size that holds it
## (an old 10 BBL foeder draws as a 15).
static func art_size(capacity_bbl: float) -> int:
	for s in sizes():
		if float(s) >= capacity_bbl - 0.01:
			return s
	return sizes().back()

static func blend_art_size(capacity_bbl: float) -> int:
	return maxi(art_size(capacity_bbl), int(BLEND_STARTER_BBL))

## Footprint on the floor in game px: foeder / blending tank = (diameter,
## diameter), coolship = (length, depth).
static func foot_px(kind: String, capacity_bbl: float) -> Vector2:
	if kind == "blend_tank":
		var bd: float = (BLEND_FT[blend_art_size(capacity_bbl)] as Vector2).x
		return Vector2(bd, bd) * PX_PER_FT
	var t: Dictionary = FOEDER_FT if kind == "foeder" else COOLSHIP_FT
	var ft: Vector2 = t[art_size(capacity_bbl)]
	return (Vector2(ft.x, ft.x) if kind == "foeder" else ft) * PX_PER_FT

## The largest brewhouse the player owns (BBL).
static func largest_brewhouse(tree: SceneTree) -> int:
	var bh := int(STARTER_BBL)
	for s in tree.get_nodes_in_group("brewhouse_site"):
		bh = maxi(bh, int(s.get("size_bbl")))
	var loadout = tree.root.get_node_or_null("/root/BrewhouseLoadout")
	if loadout and "size_bbl" in loadout:
		bh = maxi(bh, int(loadout.size_bbl))
	return bh

static func _ss(tree: SceneTree):
	return tree.root.get_node_or_null("/root/SaveSystem")

static func _live_coolship(tree: SceneTree) -> Node:
	for c in tree.get_nodes_in_group("coolships"):
		if is_instance_valid(c) and c.is_inside_tree():
			return c
	return null

static func _live_foeders(tree: SceneTree) -> Array:
	return tree.get_nodes_in_group("foeders").filter(func(f): return is_instance_valid(f) and f.is_inside_tree())

## {capacity_bbl, empty} for the coolship, live or from the save cache.
static func coolship_state(tree: SceneTree) -> Dictionary:
	var c := _live_coolship(tree)
	if c:
		return {"capacity_bbl": float(c.capacity_bbl), "empty": (c.current_batch as Dictionary).is_empty()}
	var ss = _ss(tree)
	var d: Dictionary = ss.get_pending_coolship_data() if ss and ss.has_method("get_pending_coolship_data") else {}
	return {"capacity_bbl": Coolship.saved_capacity(d), "empty": (d.get("current_batch", {}) as Dictionary).is_empty()}

## [{foeder_id, capacity_bbl, empty}] for the warehouse's foeders (ids 1..3).
static func foeder_states(tree: SceneTree) -> Array:
	var live := _live_foeders(tree)
	var out: Array = []
	if not live.is_empty():
		for f in live:
			out.append({"foeder_id": int(f.foeder_id), "capacity_bbl": float(f.capacity_bbl), "empty": not f.has_beer()})
	else:
		var ss = _ss(tree)
		for id in FOEDER_IDS:
			var d: Dictionary = ss.get_pending_foeder_data(id) if ss and ss.has_method("get_pending_foeder_data") else {}
			out.append({"foeder_id": id, "capacity_bbl": Foeder.saved_capacity(d),
				"empty": (d.get("batch_data", {}) as Dictionary).is_empty()})
	out.sort_custom(func(a, b): return a.capacity_bbl < b.capacity_bbl if a.capacity_bbl != b.capacity_bbl else a.foeder_id < b.foeder_id)
	return out

const FOEDER_IDS := [1, 2, 3]

static func _live_blend_tank(tree: SceneTree) -> Node:
	for t in tree.get_nodes_in_group("sour_blend_tanks"):
		if is_instance_valid(t) and t.is_inside_tree():
			return t
	return null

## {capacity_bbl, empty} for the blending tank, live or from the save cache.
static func blend_state(tree: SceneTree) -> Dictionary:
	var t := _live_blend_tank(tree)
	if t:
		return {"capacity_bbl": float(t.capacity_bbl), "empty": not t.has_beer()}
	var ss = _ss(tree)
	var d: Dictionary = ss.get_pending_sour_blend_tank_data() if ss and ss.has_method("get_pending_sour_blend_tank_data") else {}
	return {"capacity_bbl": float(d.get("capacity_bbl", BLEND_STARTER_BBL)), "empty": (d.get("parts", []) as Array).is_empty()}

## Why a `kind` ("coolship" / "foeder" / "blend_tank") can't be built at `bbl` right now ("" = it can).
static func block_reason(tree: SceneTree, kind: String, bbl: int) -> String:
	if bbl > largest_brewhouse(tree):
		return "Needs a %d BBL brewhouse" % bbl
	if kind == "coolship":
		var c := coolship_state(tree)
		if float(c.capacity_bbl) >= float(bbl):
			return "Your coolship is already %d BBL" % int(c.capacity_bbl)
		if not bool(c.empty):
			return "Rack the wort out of the coolship first"
		return ""
	if kind == "blend_tank":
		var t := blend_state(tree)
		if float(t.capacity_bbl) >= float(bbl):
			return "Your blending tank is already %d BBL" % int(t.capacity_bbl)
		if not bool(t.empty):
			return "Bottle the blend in the tank first"
		return ""
	var smaller: Array = foeder_states(tree).filter(func(f): return float(f.capacity_bbl) < float(bbl))
	if smaller.is_empty():
		return "Every foeder is already %d BBL or bigger" % bbl
	if not smaller.any(func(f): return bool(f.empty)):
		return "Empty a smaller foeder first (it's rebuilt bigger)"
	return ""

## Catalog rows for the computer (Equipment → Sour Warehouse).
static func get_catalog(tree: SceneTree) -> Array:
	var out: Array = []
	var cool := coolship_state(tree)
	for s in sizes():
		if s <= int(STARTER_BBL):
			continue
		var why := block_reason(tree, "coolship", s)
		out.append({"type": "sour_vessel", "kind": "coolship", "size_bbl": s,
			"label": "%d BBL Coolship" % s, "price": coolship_price(s),
			"owned": int(cool.capacity_bbl) == s,
			"available": why == "", "lock_tooltip": why, "required_bbl": s,
			"description": "Rebuilds your coolship as a %d BBL open pan: takes a %d BBL brewhouse's knockout. Must be empty." % [s, s]})
	var tank := blend_state(tree)
	for s in sizes():
		if s <= int(BLEND_STARTER_BBL):
			continue
		var why_t := block_reason(tree, "blend_tank", s)
		out.append({"type": "sour_vessel", "kind": "blend_tank", "size_bbl": s,
			"label": "%d BBL Blending Tank" % s, "price": blend_price(s),
			"owned": int(tank.capacity_bbl) == s,
			"available": why_t == "", "lock_tooltip": why_t, "required_bbl": s,
			"description": "Rebuilds your blending tank as %d BBL (%d gal): room to blend a whole %d BBL foeder with barrels. Must be empty." % [s, s * 31, s]})
	var foeders := foeder_states(tree)
	for s in sizes():
		if s <= int(STARTER_BBL):
			continue
		var n: int = foeders.filter(func(f): return int(f.capacity_bbl) >= s).size()
		var why := block_reason(tree, "foeder", s)
		out.append({"type": "sour_vessel", "kind": "foeder", "size_bbl": s,
			"label": "%d BBL Foeder (%d of %d this big)" % [s, n, foeders.size()], "price": foeder_price(s),
			"owned": n >= foeders.size(),
			"available": why == "", "lock_tooltip": why, "required_bbl": s,
			"description": "Rebuilds your smallest empty foeder as %d BBL: holds a %d BBL coolship batch. More oak, same slow souring." % [s, s]})
	return out

## Build it (money is the caller's). Returns "" on success, else why not.
## Changes the live vessel when the warehouse is loaded, else the save cache.
static func build(tree: SceneTree, kind: String, bbl: int) -> String:
	var why := block_reason(tree, kind, bbl)
	if why != "":
		return why
	if kind == "coolship":
		var c := _live_coolship(tree)
		if c:
			c.set_capacity(float(bbl))
		else:
			var ss = _ss(tree)
			var d: Dictionary = (ss.get_pending_coolship_data() as Dictionary).duplicate(true)
			d["capacity_bbl"] = float(bbl)
			ss._pending_scene_data["coolship"] = d
		return ""
	if kind == "blend_tank":
		var bt := _live_blend_tank(tree)
		if bt:
			bt.set_capacity(float(bbl))
		else:
			var ss3 = _ss(tree)
			var d3: Dictionary = (ss3.get_pending_sour_blend_tank_data() as Dictionary).duplicate(true)
			d3["capacity_bbl"] = float(bbl)
			ss3._pending_scene_data["sour_blend_tank"] = d3
		return ""
	var target: Dictionary = {}
	for f in foeder_states(tree):
		if float(f.capacity_bbl) < float(bbl) and bool(f.empty):
			target = f
			break
	for f in _live_foeders(tree):
		if int(f.foeder_id) == int(target.foeder_id):
			f.set_capacity(float(bbl))
			return ""
	var ss2 = _ss(tree)
	var list: Array = ss2._pending_scene_data.get("foeders", [])
	for d in list:
		if int(d.get("foeder_id", -1)) == int(target.foeder_id):
			d["capacity_bbl"] = float(bbl)
			ss2._pending_scene_data["foeders"] = list
			return ""
	list.append({"foeder_id": int(target.foeder_id), "capacity_bbl": float(bbl)})
	ss2._pending_scene_data["foeders"] = list
	return ""

# ─── Room to grow (user 12-21) ───────────────────────────────────────────────
# A vessel rebuilt bigger slides to the nearest spot where its footprint clears
# the walls and everything else on the warehouse floor. The default layout
# leaves the whole north-west corner (under the louvres) to the coolship, so
# even the 250 BBL pan fits, with three 250 BBL foeders in the row below.
const CLEARANCE := 12.0
## Floor rects that aren't bodies but still take up floor.
const FLOOR_PROPS := ["EmptyPallets", "Bottles750"]

## Floor rects (global) of everything solid in the warehouse except `skip`.
static func floor_obstacles(tree: SceneTree, skip: Node) -> Array:
	var out: Array = []
	var scene := tree.current_scene
	if scene == null:
		return out
	var stack: Array = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n == skip or not (n is PhysicsBody2D) or n is CharacterBody2D:
			continue
		if String(n.name).begins_with("Wall") or String(n.name).begins_with("Door") or String(n.name).begins_with("Sour"):
			continue
		for c in n.get_children():
			if c is CollisionShape2D and (c as CollisionShape2D).shape != null and not (c as CollisionShape2D).disabled:
				var cs := c as CollisionShape2D
				var r := cs.shape.get_rect()
				out.append(Rect2(cs.global_position + r.position, r.size))
	# flat floor things with no body: pallet stacks (drawn as props), the air intake
	for nm in FLOOR_PROPS:
		var cr := scene.find_child(nm, true, false) as Control
		if cr:
			out.append(cr.get_global_rect())
	# the air intake has no body, but it's on the floor too
	var intake := scene.find_child("AirIntakeManifold", true, false) as Node2D
	if intake:
		out.append(Rect2(intake.global_position - Vector2(50, 30), Vector2(100, 60)))
	return out

## Does a `foot` (px) footprint centred at `c` clear the room's walls and `obs`?
static func spot_is_clear(c: Vector2, foot: Vector2, obs: Array) -> bool:
	var r := Rect2(c - foot / 2.0, foot)
	if not Foeder.SOUR_BOUNDS.grow(-4.0).encloses(r):
		return false
	var rg := r.grow(CLEARANCE)
	for o in obs:
		if rg.intersects(o):
			return false
	return true

## The nearest clear centre for `body` with footprint `foot` (px); its own
## position if that's clear, Vector2.INF if nowhere fits.
static func find_spot(body: Node2D, foot: Vector2) -> Vector2:
	var obs := floor_obstacles(body.get_tree(), body)
	var here := body.global_position
	if spot_is_clear(here, foot, obs):
		return here
	var best := Vector2.INF
	var best_d := INF
	var b := Foeder.SOUR_BOUNDS
	var y := b.position.y + foot.y / 2.0
	while y <= b.end.y - foot.y / 2.0:
		var x := b.position.x + foot.x / 2.0
		while x <= b.end.x - foot.x / 2.0:
			var c := Vector2(x, y)
			var d := c.distance_squared_to(here)
			if d < best_d and spot_is_clear(c, foot, obs):
				best = c
				best_d = d
			x += 10.0
		y += 10.0
	return best
