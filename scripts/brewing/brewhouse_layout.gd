# brewhouse_layout.gd
# Pure data: the vessel roster, re-anchored scaling, and on-floor positions for a
# brewhouse of a given size. Consumed by BrewhouseBuilder to spawn the vessels +
# access structure.
#
# Scale is RE-ANCHORED: a 15 BBL vessel = the classic 1.8-tile / 5.6-ft brewhouse
# vessel, and every size grows off the FV geometry from there. The Lauter Tun is
# always WIDER + SHORTER than its siblings.
#
# Layout shape depends on vessel count:
#   2 → row, staircase in the single gap        3 / 5 → row, long top catwalk
#   4 → 2×2 square, big central platform + front stairs
class_name BrewhouseLayout

const PX_PER_TILE := 50.0
const PX_PER_FT := PX_PER_TILE / 3.0
const VIEW_DEPTH := 0.5          # matches VesselSilhouette oblique foreshorten

# ─── Roster ──────────────────────────────────────────────────────────────────

static func count_for_size(bbl: int) -> int:
	match bbl:
		5:   return 2   # NEW small — simple kettles, no catwalk
		15:  return 2   # was the 5 BBL brewhouse (2-vessel, gap stairs)
		30:  return 3   # was the 15 BBL brewhouse (3-vessel catwalk)
		50:  return 4
		100: return 4
		250: return 5
	return 2

## Vessel role keys (match BrewhouseManager.vessel_contents + Vessel.vessel_key).
static func roles_for_count(count: int) -> Array:
	match count:
		2: return ["mash_tun", "boil_kettle"]
		3: return ["mash_tun", "lauter_tun", "boil_kettle"]
		4: return ["mash_tun", "lauter_tun", "boil_kettle", "whirlpool"]
		5: return ["mash_tun", "lauter_tun", "holding_vessel", "boil_kettle", "whirlpool"]
	return ["mash_tun", "boil_kettle"]

static func role_label(role: String, count: int) -> String:
	match role:
		"mash_tun":       return "Mash/Lauter" if count == 2 else "Mash Tun"
		"lauter_tun":     return "Lauter Tun"
		"holding_vessel": return "Holding"
		"boil_kettle":    return "Boil/Whirl" if count <= 3 else "Boil Kettle"
		"whirlpool":      return "Whirlpool"
	return role

# ─── Shop catalog (upgrade the whole brewhouse) ──────────────────────────────

static func brewhouse_price(bbl: int) -> float:
	match bbl:
		5:   return 12_000.0    # NEW pilot rig (small experimental batches)
		15:  return 25_000.0
		30:  return 60_000.0
		50:  return 120_000.0
		100: return 300_000.0
		250: return 750_000.0
	return 0.0

## Buyable brewhouses. Each purchase ADDS a new, independent brewhouse (you keep
## the ones you own), so every size is always available. The 5 BBL is the free
## starter you already have, so it isn't for sale.
static func get_brewhouse_catalog(_current_bbl: int = 0) -> Array:
	var out: Array = []
	for size in BrewhouseSpec.all_sizes():
		var count := count_for_size(size)
		out.append({
			"type": "brewhouse",
			"size_bbl": size,
			"label": "%d BBL Brewhouse (%d-vessel)" % [size, count],
			"price": brewhouse_price(size),
			"description": _catalog_desc(size, count),
			"available": true,
		})
	return out

static func _catalog_desc(bbl: int, count: int) -> String:
	var names: Array = []
	for r in roles_for_count(count):
		names.append(role_label(r, count))
	var g = BrewhouseSpec.for_size(bbl)
	return "%s · grain %d–%d lbs" % [", ".join(names), g.grain_min_lbs, g.grain_max_lbs]

# ─── Scaling (re-anchored on 15 BBL) ─────────────────────────────────────────

## Brewhouse tank geometry PER BREWHOUSE TIER — decoupled from the FV catalog so the
## brewhouse sizes can shift independently (the old 5 BBL rig now sells as 15 BBL, the
## old 15 BBL as 30 BBL) while FV/BBT sizes stay put. dia (ft) + height (ft).
static func _bh_geo(bbl: int) -> Dictionary:
	match bbl:
		5:   return {"dia": 2.3, "h": 6.5}    # NEW small — simple kettles
		15:  return {"dia": 3.0, "h": 8.0}    # was the 5 BBL brewhouse
		30:  return {"dia": 3.6, "h": 9.2}    # was the 15 BBL brewhouse
		50:  return {"dia": 4.2, "h": 10.0}
		100: return {"dia": 5.0, "h": 11.5}
		250: return {"dia": 6.4, "h": 13.5}
	return {"dia": 2.3, "h": 6.5}

static func _std_tiles(bbl: int) -> float:
	var g := _bh_geo(bbl)
	return 1.8 * (float(g["dia"]) / 4.0)      # ø4ft → 1.8 tiles

static func _std_height(bbl: int) -> float:
	var g := _bh_geo(bbl)
	return 5.6 * (float(g["h"]) / 11.0)       # 11ft → 5.6 ft

## Visual + fitting dims for one vessel role at a given brewhouse size.
static func vessel_dims(bbl: int, role: String, count: int) -> Dictionary:
	var tiles := _std_tiles(bbl)
	var h := _std_height(bbl)
	var fitting := "none"
	var grain := false
	match role:
		"mash_tun":
			fitting = "rake"
			grain = (count == 2)          # 2-vessel: mash tun also lauters + grains out
		"lauter_tun":
			fitting = "rake"
			grain = true                  # lauter grains out in 3+ vessel houses
			tiles *= 1.40                 # WIDER
			h *= 0.78                     # SHORTER
		"boil_kettle":
			fitting = "stack"
		"whirlpool", "holding_vessel":
			fitting = "none"
	# The 5 BBL nano rig uses SIMPLE straight-wall kettles (no dome/rake/big manway).
	return {"footprint_tiles": tiles, "height_ft": h, "top_fitting": fitting,
		"grain_door": grain, "simple": bbl <= 5}

## Origin-centred footprint size (px) covering all the vessels — used for the
## move-ghost + the click handle when dragging a whole brewhouse.
static func footprint_size(bbl: int) -> Vector2:
	var spec := build_spec(bbl, Vector2.ZERO)
	var mxx := 1.0
	var mxy := 1.0
	for v in spec["vessels"]:
		var d: Dictionary = v["dims"]
		var hw := float(d["footprint_tiles"]) * PX_PER_TILE * 0.5
		var hh := float(d["height_ft"]) * PX_PER_FT * 0.5
		var p: Vector2 = v["pos"]
		mxx = maxf(mxx, absf(p.x) + hw)
		mxy = maxf(mxy, absf(p.y) + hh)
	return Vector2(2.0 * mxx, 2.0 * mxy)

## The FLOOR footprint (width × feet depth) the brewhouse actually occupies on the
## ground — much SHORTER than footprint_size (which spans the full tank height). Used
## for PLACEMENT so a rig can sit anywhere its FEET fit on the epoxy + clear of other
## objects, instead of demanding its whole tall silhouette fit inside the floor.
static func footprint_floor_size(bbl: int) -> Vector2:
	var spec := build_spec(bbl, Vector2.ZERO)
	var width := footprint_size(bbl).x
	var depth := PX_PER_TILE * 0.9
	for v in spec["vessels"]:
		var w: float = float(v["dims"]["footprint_tiles"]) * PX_PER_TILE
		depth = maxf(depth, w * VIEW_DEPTH + 14.0)   # foreshortened feet oval + rim
	return Vector2(width, depth)

# ─── Full layout spec ────────────────────────────────────────────────────────
# Returns { shape, vessels:[{role,dims,pos,manway_side,label,z}], access:{...} }.
# `origin` is the front-centre floor point the brewhouse is laid out around.
static func build_spec(bbl: int, origin: Vector2) -> Dictionary:
	var count := count_for_size(bbl)
	var roles := roles_for_count(count)
	# 100 BBL is laid out as a STRAIGHT ROW (4 vessels + top catwalk), like the 30 BBL —
	# the other 4/5-vessel rigs (50, 250) stay in the compact 2×2 / 5-tank square.
	if count >= 4 and bbl != 100:
		return _square_spec(bbl, roles, count, origin)
	return _row_spec(bbl, roles, count, origin)

static func _row_spec(bbl: int, roles: Array, count: int, origin: Vector2) -> Dictionary:
	var std_w := _std_tiles(bbl) * PX_PER_TILE
	# Gap must clear the 28px-wide player (+room) so she can walk UP between the tanks
	# onto the catwalk — 60px matches the 2-vessel flight width.
	var gap := maxf(std_w * 0.42, 60.0)
	# widths per vessel
	var widths: Array = []
	var dims_list: Array = []
	for role in roles:
		var d: Dictionary = vessel_dims(bbl, role, count)
		dims_list.append(d)
		widths.append(float(d["footprint_tiles"]) * PX_PER_TILE)
	var total := 0.0
	for w in widths:
		total += float(w)
	total += gap * float(roles.size() - 1)
	var gap_style := (count == 2)          # single gap → stair-in-gap; else top catwalk
	var vessels: Array = []
	var x := origin.x - total / 2.0
	# All tanks stand on a COMMON floor line (their feet, not their centres). The
	# lauter tun is shorter (×0.78) so centring it would ride its feet + collision up
	# into the catwalk deck, walling off the right side — align feet so it drops back.
	var std_h := _std_height(bbl) * PX_PER_FT
	var floor_y := origin.y + std_h * 0.5
	for i in range(roles.size()):
		var w: float = widths[i]
		var cx := x + w / 2.0
		var ms := 0.0
		if gap_style:
			ms = 1.0 if i == 0 else -1.0   # face the central gap
		var feet_cy: float = float(dims_list[i]["height_ft"]) * PX_PER_FT * 0.5
		vessels.append({
			"role": roles[i], "dims": dims_list[i], "pos": Vector2(cx, floor_y - feet_cy),
			"manway_side": ms, "label": role_label(roles[i], count), "z": 0,
		})
		x += w + gap
	var access: Dictionary
	if bbl <= 5:
		# 5 BBL nano rig: simple kettles reached from the floor — no stairs/platform.
		access = {"kind": "none"}
	elif gap_style:
		# stairs in the single gap between the two vessels
		var gap_cx := (float(vessels[0]["pos"].x) + float(vessels[1]["pos"].x)) / 2.0
		access = {"kind": "gap_stairs", "pos": Vector2(gap_cx, origin.y)}
	else:
		# one long catwalk across the top + a staircase in EVERY gap between tanks (so
		# there are visible steps wherever the player walks up, never on a tank).
		var left := origin.x - total / 2.0
		var right := origin.x + total / 2.0
		var stair_dxs: Array = []
		for gi in range(vessels.size() - 1):
			var gr: float = float(vessels[gi]["pos"].x) + float(widths[gi]) / 2.0
			var gl: float = float(vessels[gi + 1]["pos"].x) - float(widths[gi + 1]) / 2.0
			stair_dxs.append((gr + gl) / 2.0 - origin.x)     # gap centre, local to origin
		access = {"kind": "catwalk", "pos": Vector2(origin.x, origin.y),
			"span": right - left, "stair_dxs": stair_dxs, "stair_dx": float(stair_dxs[0]),
			"stair_w": gap * 0.9}
	return {"shape": "row_gap" if gap_style else "row_catwalk", "vessels": vessels, "access": access}

static func _square_spec(bbl: int, roles: Array, count: int, origin: Vector2) -> Dictionary:
	# Compact 2-row GRID: first ceil(count/2) tanks in the BACK row, the rest in the
	# FRONT row (4 → 2×2, 5 → 3 back + 2 front). Packing the process tanks into 2D —
	# instead of one long row — makes a bigger rig use FAR less floor per BBL (the
	# 250 BBL row was ~1900px wide; folded it's ~half that). Tight column spacing;
	# 0.70 keeps the wide lauter tun from crossing into the next column.
	var std_w := _std_tiles(bbl) * PX_PER_TILE
	var col_dx := std_w * 0.70
	var col_sp := col_dx * 2.0                              # centre-to-centre column gap
	var depth := col_sp * VIEW_DEPTH                        # front row this far below back
	# Bias DOWN (front-heavy) so the tall back-row tanks clear the top wall.
	var back := origin.y - depth * 0.2
	var front := origin.y + depth * 0.8
	var n_back := int(ceil(float(count) / 2.0))            # 4→2, 5→3
	var n_front := count - n_back                           # 4→2, 5→2
	var vessels: Array = []
	for i in range(n_back):
		var cx := origin.x + (float(i) - float(n_back - 1) * 0.5) * col_sp
		vessels.append({"role": roles[i], "dims": vessel_dims(bbl, roles[i], count),
			"pos": Vector2(cx, back), "manway_side": 0.0, "label": role_label(roles[i], count), "z": 0})
	for j in range(n_front):
		var r: int = n_back + j
		var cx := origin.x + (float(j) - float(n_front - 1) * 0.5) * col_sp
		vessels.append({"role": roles[r], "dims": vessel_dims(bbl, roles[r], count),
			"pos": Vector2(cx, front), "manway_side": 0.0, "label": role_label(roles[r], count), "z": 10})
	# Platform sits centre-front, between the two front tanks (they're at ±col_dx).
	var access := {"kind": "square_platform", "pos": Vector2(origin.x, front),
		"back_y": back, "front_y": front, "deck_hw": col_dx * 0.85}
	return {"shape": "square", "vessels": vessels, "access": access}
