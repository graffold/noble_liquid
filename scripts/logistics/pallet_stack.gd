# pallet_stack.gd  (class_name PalletStack)
# ─────────────────────────────────────────────────────────────────────────────
# The 3D pallet-packing model: items live at a deck position (x,y inches) AND a
# height (z, inches), so they STACK. Kegs are cylinders — upright (flat top, can
# be stacked on) or laid on their SIDE (round top, nothing stacks on it). Cases
# are boxes and stack freely. New items DROP onto whatever supports them.
#
# Exposes total_weight()/center_of_mass() (now height-aware) like the other pack
# models, so a DeliveryVehicle carries it straight into the driving layer.
# ─────────────────────────────────────────────────────────────────────────────
extends RefCounted
class_name PalletStack

const DB := preload("res://scripts/data/delivery_cargo_database.gd")
const OVERHANG_IN : float = 6.0    # kegs may hang past the pallet edge
const MAX_H_IN    : float = 52.0   # max load height (van interior)
const EPS         : float = 0.4
const SUPPORT_MIN : float = 0.75   # ≥75% of a footprint must rest on deck/items

class Item:
	var cargo_var : String = ""
	var brand_id  : String = ""           # which beer brand (logo/color/style)
	var pos    : Vector2 = Vector2.ZERO   # deck center (inches)
	var z      : float = 0.0              # bottom height (inches)
	var orient : String = "up"            # "up" | "side"  (kegs); cases always "up"
	var side_rot90 : bool = false         # a side keg / rotated case lies along Y instead of X

var items : Array = []

func _spec(cv: String):
	return DB.find(cv)

# ── per-item geometry ────────────────────────────────────────────────────────

func is_circle(it) -> bool:
	var s = _spec(it.cargo_var)
	return s != null and s.shape == "circle" and it.orient == "up"

## Footprint half-extents (x, y) inches. Upright kegs are circles (r,r).
func fp_ext(it) -> Vector2:
	var s = _spec(it.cargo_var)
	if s == null:
		return Vector2.ONE
	if s.shape == "circle":
		if it.orient == "up":
			return Vector2(s.radius_in(), s.radius_in())          # circle
		# lying down: length (its height) x diameter
		var hl : float = s.height_in * 0.5
		var hr : float = s.radius_in()
		return Vector2(hr, hl) if it.side_rot90 else Vector2(hl, hr)
	# case
	var hw : float = s.half_w()
	var hd : float = s.half_d()
	return Vector2(hd, hw) if it.side_rot90 else Vector2(hw, hd)

## Physical height of the item as placed.
func item_height(it) -> float:
	var s = _spec(it.cargo_var)
	if s == null:
		return 1.0
	if s.shape == "circle" and it.orient == "side":
		return s.dia_in            # a keg on its side is one diameter tall
	return s.height_in

func top(it) -> float:
	return it.z + item_height(it)

## Can something rest on top of this item?  Cases & upright kegs yes; side keg no.
func flat_top(it) -> bool:
	var s = _spec(it.cargo_var)
	if s == null:
		return false
	if s.shape == "circle":
		return it.orient == "up"   # round side = no
	return true                    # cases

# ── overlap (footprint AND height ranges must both overlap) ──────────────────

func _fp_overlap(a, b) -> bool:
	var ca := is_circle(a)
	var cb := is_circle(b)
	if ca and cb:
		return a.pos.distance_to(b.pos) < _spec(a.cargo_var).radius_in() + _spec(b.cargo_var).radius_in() - 0.05
	if not ca and not cb:
		var ea = fp_ext(a); var eb = fp_ext(b)
		return absf(a.pos.x - b.pos.x) < ea.x + eb.x - 0.05 and absf(a.pos.y - b.pos.y) < ea.y + eb.y - 0.05
	var circ = a if ca else b
	var rect = b if ca else a
	var er = fp_ext(rect)
	var closest := Vector2(
		clampf(circ.pos.x, rect.pos.x - er.x, rect.pos.x + er.x),
		clampf(circ.pos.y, rect.pos.y - er.y, rect.pos.y + er.y))
	return circ.pos.distance_to(closest) < _spec(circ.cargo_var).radius_in() - 0.05

# ── side-keg (cylinder-on-its-side) geometry ─────────────────────────────────
# A keg on its side is a cylinder. Two parallel ones can NEST: one drops into the
# V-gap between two below it, cradled by both (never balanced on a single round
# top). We model these with true circle-in-cross-section math, not boxes.

func _is_side(it) -> bool:
	var s = _spec(it.cargo_var)
	return s != null and s.shape == "circle" and it.orient == "side"

func _side_r(it) -> float:
	return _spec(it.cargo_var).radius_in()

func _roll_is_y(it) -> bool:
	return not it.side_rot90            # lies along X → it rolls along Y

func _roll(it) -> float:
	return it.pos.y if _roll_is_y(it) else it.pos.x

func _lenp(it) -> float:
	return it.pos.x if _roll_is_y(it) else it.pos.y

func _len_half(it) -> float:
	return _spec(it.cargo_var).height_in * 0.5

func _center_z(it) -> float:
	return it.z + _side_r(it)

func _set_roll(it, v: float) -> void:
	if _roll_is_y(it): it.pos.y = v
	else: it.pos.x = v

func _set_lenp(it, v: float) -> void:
	if _roll_is_y(it): it.pos.x = v
	else: it.pos.y = v

## Two parallel side kegs collide only if they overlap along their length AND
## their circular cross-sections overlap (center distance < 2r). Tangent nesting
## (distance == 2r) is NOT a collision — that's what lets them stack in a pyramid.
func _side_collide(a, b) -> bool:
	if _len_overlap(a, b) <= 0.0:
		return false
	var ca := Vector2(_roll(a), _center_z(a))
	var cb := Vector2(_roll(b), _center_z(b))
	return ca.distance_to(cb) < _side_r(a) + _side_r(b) - 0.3

func _len_overlap(a, b) -> float:
	return (_len_half(a) + _len_half(b)) - absf(_lenp(a) - _lenp(b))

func _collides(a, b) -> bool:
	if _is_side(a) and _is_side(b) and a.side_rot90 == b.side_rot90:
		return _side_collide(a, b)         # parallel cylinders: use nesting-aware math
	if not _fp_overlap(a, b):
		return false
	# height ranges overlap?
	return a.z < top(b) - EPS and b.z < top(a) - EPS

func _in_bounds(it) -> bool:
	var e := fp_ext(it)
	return it.pos.x - e.x >= -OVERHANG_IN and it.pos.x + e.x <= DB.DECK_W_IN + OVERHANG_IN \
		and it.pos.y - e.y >= -OVERHANG_IN and it.pos.y + e.y <= DB.DECK_D_IN + OVERHANG_IN

# ── placement (auto-drop onto support) ───────────────────────────────────────

## Can `support` hold `item` on top?  Cases & upright kegs have flat tops (hold
## anything); a keg on its side has a round top — it only cradles OTHER side kegs
## (which nestle into the gaps between them).
func can_support(support, item) -> bool:
	var ss = _spec(support.cargo_var)
	var si = _spec(item.cargo_var)
	if ss == null or si == null:
		return false
	if ss.shape != "circle":
		# a case flat top is a platform — it holds other cases AND kegs (you can lay
		# a keg on its side on a case layer). Bottom-up re-settling stops the old
		# climb-onto-each-other bug.
		return true
	if support.orient == "up":
		# upright keg: only a CASE sits on its top — NOT another keg (kegs go
		# BESIDE each other, they don't stack directly)
		return si.shape != "circle"
	# support is a keg on its SIDE: nothing rests FLAT on its round top. Another
	# side keg can only NEST between two of them — handled in drop_z, not here.
	return false

# ── side-keg nesting (drop into the V between two parallel side kegs) ──────────

## If `probe` (a side keg) sits over the gap between two parallel side kegs that
## can cradle it, return the height (bottom z) it nests at; else null. `tol` is
## how far off the gap's centre the probe may be and still catch.
func _nest_z_at(probe, cands: Array, tol: float = 1.5):
	if not _is_side(probe):
		return null
	var r : float = _side_r(probe)
	var best = null
	for a in cands:
		if a == probe or not _is_side(a) or a.side_rot90 != probe.side_rot90:
			continue
		for b in cands:
			if b == probe or b == a or not _is_side(b) or b.side_rot90 != probe.side_rot90:
				continue
			if _roll(a) >= _roll(b):
				continue                                   # want a on the left
			if absf(a.z - b.z) > 1.0:
				continue                                   # supporters at the same level
			if _len_overlap(a, probe) <= 1.0 or _len_overlap(b, probe) <= 1.0:
				continue                                   # must run alongside both
			var g : float = _roll(b) - _roll(a)
			if g < 1.8 * r or g > 2.4 * r:
				continue                                   # a snug touching pair only
			var mid : float = (_roll(a) + _roll(b)) * 0.5
			if absf(_roll(probe) - mid) > tol:
				continue                                   # probe must be over the gap
			var half : float = g * 0.5
			var dz : float = sqrt(maxf(4.0 * r * r - half * half, 0.0))
			var zc : float = a.z + dz                      # bottom z of the nested keg
			if best == null or zc > best:
				best = zc
	return best

## While dragging/placing a side keg, snap it into a V between two kegs (nesting),
## or flush beside a parallel neighbour, so pyramids build easily.
func snap_side_keg(probe, thresh: float = 7.0) -> void:
	if not _is_side(probe):
		return
	var r : float = _side_r(probe)
	# 1) nest: snap onto the gap-centre of the best straddling pair
	var best_mid = null
	var best_len : float = 0.0
	var best_cost : float = thresh
	for a in items:
		if a == probe or not _is_side(a) or a.side_rot90 != probe.side_rot90:
			continue
		for b in items:
			if b == probe or b == a or not _is_side(b) or b.side_rot90 != probe.side_rot90:
				continue
			if _roll(a) >= _roll(b) or absf(a.z - b.z) > 1.0:
				continue
			var g : float = _roll(b) - _roll(a)
			if g < 1.8 * r or g > 2.4 * r:
				continue
			var mid : float = (_roll(a) + _roll(b)) * 0.5
			var cost : float = absf(_roll(probe) - mid)
			if cost < best_cost:
				best_cost = cost
				best_mid = mid
				best_len = (_lenp(a) + _lenp(b)) * 0.5
	if best_mid != null:
		_set_roll(probe, best_mid)
		_set_lenp(probe, best_len)          # line up along the supporters
		return
	# 2) beside: snap flush against the nearest parallel same-level keg
	var bo = null
	var b_roll : float = 0.0
	var b_cost : float = thresh
	for o in items:
		if o == probe or not _is_side(o) or o.side_rot90 != probe.side_rot90:
			continue
		if absf(o.z - probe.z) > 1.0:
			continue
		var sgn : float = 1.0 if _roll(probe) >= _roll(o) else -1.0
		var troll : float = _roll(o) + sgn * 2.0 * r
		var cost2 : float = absf(_roll(probe) - troll) + absf(_lenp(probe) - _lenp(o)) * 0.3
		if cost2 < b_cost:
			b_cost = cost2
			bo = o
			b_roll = troll
	if bo != null:
		_set_roll(probe, b_roll)
		_set_lenp(probe, _lenp(bo))

## The height an item would rest at if dropped at its pos: on the highest item
## that can support it, else the deck (0). A side keg over a V nestles into it.
func drop_z(probe) -> float:
	return _rest_z(probe, items)

## Resting height for `probe` given a candidate support set — nesting for a side
## keg over a V, otherwise a flat drop onto deck/cases.
func _rest_z(probe, cands: Array) -> float:
	if _is_side(probe):
		var nz = _nest_z_at(probe, cands)
		if nz != null:
			return nz
	return _drop_on(probe, cands)

## Highest resting height for `probe` given a set of candidate supports.
func _drop_on(probe, candidates: Array) -> float:
	var best := 0.0
	for o in candidates:
		if o == probe:
			continue
		if _rests_on(o, probe):     # o is sitting on probe → it can't also hold it up
			continue
		if can_support(o, probe) and _fp_overlap(probe, o):
			best = maxf(best, top(o))
	return best

## Is `o` currently resting on top of `base`? (Guards against a dragged item
## climbing onto whatever it's carrying.)
func _rests_on(o, base) -> bool:
	if not can_support(base, o) or not _fp_overlap(o, base):
		return false
	return absf(o.z - top(base)) < 1.0

func is_item_valid(it) -> bool:
	return _valid_item(it)

## Place `cargo_var` at deck position, dropping onto support. Returns the Item or null.
func place(cargo_var: String, pos: Vector2, orient: String = "up", side_rot90: bool = false):
	var it = Item.new()
	it.cargo_var = cargo_var
	it.pos = pos
	it.orient = orient
	it.side_rot90 = side_rot90
	it.z = drop_z(it)
	if not _valid_item(it):
		return null
	items.append(it)
	return it

## Add an item at a deck position ALWAYS (even if it overlaps) so the UI can grab
## and drag it. It may be invalid until moved/resolved. Returns the Item.
func add_dropped(cargo_var: String, pos: Vector2, orient: String = "up", side_rot90: bool = false, brand_id: String = ""):
	var it = Item.new()
	it.cargo_var = cargo_var
	it.brand_id = brand_id
	it.pos = pos
	it.orient = orient
	it.side_rot90 = side_rot90
	it.z = drop_z(it)
	items.append(it)
	return it

func all_valid() -> bool:
	for it in items:
		if not _valid_item(it):
			return false
	return true

## Somewhere one more `cargo_var` would still fit, as an Item that is NOT on the pallet
## (null = no room). Tries it upright, then kegs on their side / cases turned.
func find_spot(cargo_var: String):
	var s = _spec(cargo_var)
	if s == null:
		return null
	var ways: Array = [["up", false], ["side", false], ["side", true]] if s.shape == "circle" else [["up", false], ["up", true]]
	for way in ways:
		var it := Item.new()
		it.cargo_var = cargo_var
		it.orient = way[0]
		it.side_rot90 = way[1]
		# measure every piece once: this looks at thousands of spots
		var shapes: Array = items.map(func(o): return { "pos": o.pos, "ext": fp_ext(o), "round": is_circle(o),
			"top": top(o), "holds": can_support(o, it), "side": _is_side(o) })
		var cradle: Array = items.filter(func(o): return _is_side(o) and o.side_rot90 == it.side_rot90) if _is_side(it) else []
		var ext := fp_ext(it)
		var tall: float = item_height(it)
		var is_round: bool = is_circle(it)
		for p in _spots_to_try(it):
			it.pos = p
			if not _in_bounds(it):
				continue
			if (cradle.size() < 2 or _nest_z_at(it, cradle) == null) and _hopeless(p, ext, is_round, tall, shapes, _is_side(it)):
				continue
			it.z = drop_z(it)
			if _valid_item(it):
				return it
	return null

## Quick "no" for find_spot, before the slow support check: too tall here, or it would
## run into a piece that can't hold it.
func _hopeless(p: Vector2, ext: Vector2, is_round: bool, tall: float, shapes: Array, on_side: bool) -> bool:
	var z := 0.0              # what it would rest on
	var wall := 0.0           # tallest piece in the way that it can't rest on
	var held := 0.0           # most of its base those tops could cover (1 = all)
	for o in shapes:
		var d: Vector2 = (p - o["pos"]).abs()
		var reach: Vector2 = ext + o["ext"]
		if d.x >= reach.x - 0.05 or d.y >= reach.y - 0.05:
			continue
		if is_round and o["round"]:
			if d.length() >= reach.x - 0.05:
				continue
		elif is_round or o["round"]:         # a circle by a box: measure to the box's nearest point
			var box: Vector2 = o["ext"] if is_round else ext
			var rad: float = ext.x if is_round else o["ext"].x
			if (d - box).max(Vector2.ZERO).length() >= rad - 0.05:
				continue
		if o["holds"]:
			# same height rule as _point_supported, with room for its seam margin
			var cover: Vector2 = (reach - d + Vector2(1.5, 1.5)).min(ext * 2.0) / (ext * 2.0)
			if o["top"] > z + 1.0:
				held = 0.0
			if o["top"] >= z - 1.0:
				held += cover.x * cover.y
			z = maxf(z, o["top"])
		elif not (on_side and o["side"]):
			wall = maxf(wall, o["top"])
	if wall > z + EPS or z + tall > MAX_H_IN + 0.1:
		return true
	return z > EPS and not is_round and held < SUPPORT_MIN * 0.8     # clearly hanging in the air

## Places worth trying for `it`: snug against the pallet edges and every piece already
## there, in the pocket between two kegs, and a loose grid over the rest.
func _spots_to_try(it) -> Array:
	var e := fp_ext(it)
	var out: Array = []
	# edge-to-edge spots: x lined up with one neighbour, y with another, touching both
	var xs: Array = [[e.x, null], [DB.DECK_W_IN * 0.5, null], [DB.DECK_W_IN - e.x, null]]
	var ys: Array = [[e.y, null], [DB.DECK_D_IN * 0.5, null], [DB.DECK_D_IN - e.y, null]]
	var seen := {}
	for o in items:
		if seen.has(o.pos):
			continue                 # stacked right on top of one we did
		seen[o.pos] = true
		var eo := fp_ext(o)
		for d in [-1.0, 0.0, 1.0]:
			xs.append([o.pos.x + d * (eo.x + e.x), o.pos.y, eo.y + e.y])
			ys.append([o.pos.y + d * (eo.y + e.y), o.pos.x, eo.x + e.x])
	var done := {}
	for y in ys:
		for x in xs:
			if (x[1] != null and absf(y[0] - x[1]) > x[2] + 0.1) or (y[1] != null and absf(x[0] - y[1]) > y[2] + 0.1):
				continue
			var p := Vector2(snappedf(x[0], 0.01), snappedf(y[0], 0.01))
			if not done.has(p):
				done[p] = true
				out.append(p)
	if is_circle(it):
		var kegs: Array = items.filter(is_circle)
		for i in kegs.size():
			for j in range(i + 1, kegs.size()):
				var a: Vector2 = kegs[i].pos
				var ra: float = fp_ext(kegs[i]).x + e.x
				var rb: float = fp_ext(kegs[j]).x + e.x
				var ab: Vector2 = kegs[j].pos - a
				var dist: float = ab.length()
				if dist < 0.01 or dist > ra + rb or dist < absf(ra - rb):
					continue
				var along: float = (ra * ra - rb * rb + dist * dist) / (2.0 * dist)
				var off: float = sqrt(maxf(ra * ra - along * along, 0.0))
				var mid: Vector2 = a + ab / dist * along
				var side: Vector2 = Vector2(-ab.y, ab.x) / dist * off
				out.append(mid + side)
				out.append(mid - side)
	for gy in range(-6, int(DB.DECK_D_IN) + 7, 2):
		for gx in range(-6, int(DB.DECK_W_IN) + 7, 2):
			out.append(Vector2(gx, gy))
	return out

## Nudge `it` sideways out of anything it overlaps, so it settles BESIDE its
## neighbors on the deck (kegs don't stack on kegs). Keeps it in bounds.
func resolve_overlaps(it, iterations: int = 40) -> void:
	for _i in iterations:
		it.z = drop_z(it)
		var pushed := false
		for o in items:
			if o == it:
				continue
			if not _collides(it, o):
				continue
			var away : Vector2 = it.pos - o.pos
			if away.length() < 0.001:
				away = Vector2(1.0, 0.3)
			it.pos += away.normalized() * 1.25
			pushed = true
		# keep it on/around the deck
		var e := fp_ext(it)
		it.pos.x = clampf(it.pos.x, e.x - OVERHANG_IN, DB.DECK_W_IN + OVERHANG_IN - e.x)
		it.pos.y = clampf(it.pos.y, e.y - OVERHANG_IN, DB.DECK_D_IN + OVERHANG_IN - e.y)
		if not pushed:
			break
	it.z = drop_z(it)

func _valid_item(it) -> bool:
	if not _in_bounds(it):
		return false
	if top(it) > MAX_H_IN + 0.1:
		return false
	for o in items:
		if o != it and _collides(it, o):
			return false
	if _is_side(it):
		return _side_supported(it)           # deck / case-layer flat, OR nested on two
	if support_fraction(it) < SUPPORT_MIN:   # too much of it floats past its base
		return false
	return true

## A side keg is supported if it is nestled in a V between two parallel side kegs,
## OR it rests flat (on the deck or a case layer) with ≥75% of it held up. A keg
## balanced flat on a single round top is NOT supported — it would roll off.
func _side_supported(it) -> bool:
	var nz = _nest_z_at(it, items)
	if nz != null and absf(nz - it.z) < 1.0:
		return true                          # cradled by two kegs
	return support_fraction(it) >= SUPPORT_MIN

## Fraction of `it`'s footprint that actually rests on the pallet (if on the deck)
## or on the items directly beneath it. Sampled over the footprint. 1.0 = fully
## supported, 0.0 = floating in space.
func support_fraction(it) -> float:
	var pts := _fp_points(it)
	if pts.is_empty():
		return 1.0
	var on_deck : bool = it.z <= EPS
	var hit := 0
	for p in pts:
		if _point_supported(it, p, on_deck):
			hit += 1
	return float(hit) / float(pts.size())

func _point_supported(it, p: Vector2, on_deck: bool) -> bool:
	if on_deck:
		return p.x >= 0.0 and p.x <= DB.DECK_W_IN and p.y >= 0.0 and p.y <= DB.DECK_D_IN
	for o in items:
		if o == it:
			continue
		if not can_support(o, it):
			continue
		if absf(top(o) - it.z) > 1.0:      # not directly beneath this item
			continue
		if _point_in_fp(o, p):
			return true
	return false

## Grid of sample points across an item's footprint (deck-space inches).
func _fp_points(it) -> Array:
	var out := []
	var n := 7
	if is_circle(it):
		var r : float = _spec(it.cargo_var).radius_in()
		for i in n:
			for j in n:
				var fx := (float(i) / float(n - 1) - 0.5) * 2.0
				var fy := (float(j) / float(n - 1) - 0.5) * 2.0
				if fx * fx + fy * fy <= 1.0:
					out.append(it.pos + Vector2(fx * r, fy * r))
	else:
		var e := fp_ext(it)
		for i in n:
			for j in n:
				var fx2 := (float(i) / float(n - 1) - 0.5) * 2.0
				var fy2 := (float(j) / float(n - 1) - 0.5) * 2.0
				out.append(it.pos + Vector2(fx2 * e.x, fy2 * e.y))
	return out

## Does supporting item `o` hold up point `p`? An upright keg supports over its
## whole flat (square) top, so a centered case doesn't fail on corner overhang.
## Cases get a small margin so a flush layer reads as one continuous platform and
## an item bridging the hairline seams between abutting cases stays supported.
func _point_in_fp(o, p: Vector2) -> bool:
	if is_circle(o):
		var r : float = _spec(o.cargo_var).radius_in()
		return absf(p.x - o.pos.x) <= r + 0.01 and absf(p.y - o.pos.y) <= r + 0.01
	var e := fp_ext(o)
	var m : float = 1.0     # seam-bridging margin (cases sit flush against each other)
	return absf(p.x - o.pos.x) <= e.x + m and absf(p.y - o.pos.y) <= e.y + m

func is_case(it) -> bool:
	var s = _spec(it.cargo_var)
	return s != null and s.shape == "rect"

## Slide an item so its whole footprint sits on the deck (no overhang). Used as a
## placement fallback so a piece always lands ON the pallet instead of being
## refused for hanging off the edge (matters most for long kegs on their side).
func clamp_to_deck(it) -> void:
	var e := fp_ext(it)
	it.pos.x = clampf(it.pos.x, e.x, DB.DECK_W_IN - e.x)
	it.pos.y = clampf(it.pos.y, e.y, DB.DECK_D_IN - e.y)
	it.z = drop_z(it)

# ── auto-layer (a whole flat layer of cases) ──────────────────────────────────

## Positions for one full flat layer of `cargo_var` cases: 3 landscape across the
## top, 4 upright-portrait (centered) down the middle, 3 landscape across the
## bottom = 10. Every layer is identical, so layers stack as solid columns and each
## fully supports the one above it (100% support, unlimited layers). `parity` is
## kept for call-compatibility but no longer changes the layout.
func layer_pattern(cargo_var: String, _parity: int = 0) -> Array:
	var s = _spec(cargo_var)
	if s == null or s.shape != "rect":
		return []
	var w : float = s.rw_in            # 16 (landscape width, along X)
	var d : float = s.rd_in            # 11 (landscape depth, along Y)
	var out : Array = []
	for k in 3:
		var x : float = w * 0.5 + w * k          # 8, 24, 40
		out.append({"pos": Vector2(x, d * 0.5), "rot": false})                # top
		out.append({"pos": Vector2(x, DB.DECK_D_IN - d * 0.5), "rot": false}) # bottom
	var margin : float = (DB.DECK_W_IN - 4.0 * d) * 0.5    # center the 4 portraits
	for i in 4:
		out.append({"pos": Vector2(margin + d * 0.5 + d * i, DB.DECK_D_IN * 0.5), "rot": true})
	return out

# ── snap a dragged case flush against a neighbouring case ─────────────────────

## While dragging a case, pull it flush against the nearest same-level case and
## line the two up, so layers build fast without pixel-hunting.
func snap_case(it, thresh: float = 5.0) -> void:
	if not is_case(it):
		return
	var e := fp_ext(it)
	var target : Vector2 = it.pos
	var best : float = thresh
	for o in items:
		if o == it or not is_case(o):
			continue
		if absf(o.z - it.z) > 1.0:
			continue
		var eo := fp_ext(o)
		var dx : float = it.pos.x - o.pos.x
		var dy : float = it.pos.y - o.pos.y
		if absf(dy) < e.y + eo.y:                      # near in Y → snap flush in X
			var sgn : float = 1.0 if dx >= 0.0 else -1.0
			var fx : float = o.pos.x + sgn * (e.x + eo.x)
			var cost : float = absf(it.pos.x - fx) + absf(it.pos.y - o.pos.y) * 0.5
			if cost < best:
				best = cost
				target = Vector2(fx, o.pos.y)
		if absf(dx) < e.x + eo.x:                      # near in X → snap flush in Y
			var sgn2 : float = 1.0 if dy >= 0.0 else -1.0
			var fy : float = o.pos.y + sgn2 * (e.y + eo.y)
			var cost2 : float = absf(it.pos.y - fy) + absf(it.pos.x - o.pos.x) * 0.5
			if cost2 < best:
				best = cost2
				target = Vector2(o.pos.x, fy)
	it.pos = target

## Topmost item whose footprint contains the deck point (for click-to-remove).
func topmost_at(pos: Vector2):
	var best = null
	for it in items:
		var inside := false
		if is_circle(it):
			inside = pos.distance_to(it.pos) <= _spec(it.cargo_var).radius_in()
		else:
			var e = fp_ext(it)
			inside = absf(pos.x - it.pos.x) <= e.x and absf(pos.y - it.pos.y) <= e.y
		if inside and (best == null or top(it) > top(best)):
			best = it
	return best

func remove(it) -> void:
	items.erase(it)
	_resettle()

func clear() -> void:
	items.clear()

## After a removal/move, re-drop items BOTTOM-UP: each item may only rest on ones
## already settled below it, so nothing can ever climb onto an item above it.
func _resettle() -> void:
	items.sort_custom(func(a, b): return a.z < b.z)
	var settled : Array = []
	for it in items:
		it.z = _rest_z(it, settled)      # nests side kegs onto the pair already below
		settled.append(it)

# ── tallies ──────────────────────────────────────────────────────────────────

func manifest() -> Dictionary:
	var out := {}
	for it in items:
		out[it.cargo_var] = int(out.get(it.cargo_var, 0)) + 1
	return out

func unit_count() -> int:
	return items.size()

func total_weight() -> float:
	var w := 0.0
	for it in items:
		var s = _spec(it.cargo_var)
		if s:
			w += s.unit_weight
	return w

# ── center of mass (x, y AND height) ─────────────────────────────────────────

func center_of_mass() -> Dictionary:
	var tw := 0.0
	var sx := 0.0
	var sy := 0.0
	var sz := 0.0
	var cx : float = DB.DECK_W_IN * 0.5
	var cy : float = DB.DECK_D_IN * 0.5
	for it in items:
		var s = _spec(it.cargo_var)
		if s == null:
			continue
		var w : float = s.unit_weight
		var mid_h : float = it.z + item_height(it) * 0.5
		sx += w * (it.pos.x - cx)
		sy += w * (it.pos.y - cy)
		sz += w * mid_h
		tw += w
	if tw <= 0.0:
		return {"x_bias": 0.0, "y_bias": 0.0, "height": 0.0, "weight": 0.0}
	# The pallet loads LONG-WAYS into the truck: its 48" axis (deck X) runs
	# FRONT↔BACK, its 40" axis (deck Y) runs LEFT↔RIGHT. So the vehicle's
	# left-right (x_bias) comes from deck Y, and its front-back (y_bias) from deck X.
	# x_bias > 0 = heavy on the truck's RIGHT. Standing at the back facing FRONT,
	# your RIGHT is deck Y = 0, LEFT is deck Y = DECK_D — so a low deck-Y (py < half)
	# is the right, hence the minus sign.
	return {
		"x_bias":  clampf(-(sy / tw) / (DB.DECK_D_IN * 0.5), -1.0, 1.0),  # LEFT(-)/RIGHT(+) (40")
		"y_bias":  clampf((sx / tw) / (DB.DECK_W_IN * 0.5), -1.0, 1.0),   # FRONT-BACK (48")
		"height":  clampf((sz / tw) / MAX_H_IN, 0.0, 1.0),
		"weight":  tw,
	}

# ── weight distribution: actual LBS on each side (packing-screen readout) ──
func weight_distribution() -> Dictionary:
	var left := 0.0
	var right := 0.0
	var front := 0.0
	var back := 0.0
	var cx : float = DB.DECK_W_IN * 0.5
	var cy : float = DB.DECK_D_IN * 0.5
	for it in items:
		var s = _spec(it.cargo_var)
		if s == null:
			continue
		var w : float = s.unit_weight
		# deck Y = truck LEFT/RIGHT (low Y = RIGHT side, high Y = LEFT side)
		if it.pos.y < cy:
			right += w
		elif it.pos.y > cy:
			left += w
		else:
			left += w * 0.5
			right += w * 0.5
		# deck X = truck FRONT/BACK (low X = FRONT, high X = BACK)
		if it.pos.x < cx:
			front += w
		elif it.pos.x > cx:
			back += w
		else:
			front += w * 0.5
			back += w * 0.5
	return {"left": left, "right": right, "front": front, "back": back}

# ── serialization ────────────────────────────────────────────────────────────

func to_dict() -> Dictionary:
	var arr := []
	for it in items:
		arr.append({"cargo_var": it.cargo_var, "brand": it.brand_id, "x": it.pos.x, "y": it.pos.y,
			"z": it.z, "orient": it.orient, "rot": it.side_rot90})
	return {"items": arr}

func from_dict(d: Dictionary) -> void:
	items.clear()
	for e in d.get("items", []):
		var it = Item.new()
		it.cargo_var = str(e.get("cargo_var", ""))
		it.brand_id = str(e.get("brand", ""))
		it.pos = Vector2(float(e.get("x", 0.0)), float(e.get("y", 0.0)))
		it.z = float(e.get("z", 0.0))
		it.orient = str(e.get("orient", "up"))
		it.side_rot90 = bool(e.get("rot", false))
		items.append(it)
