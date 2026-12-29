# packaging_line_spec.gd
# Pure data: the bottling + canning line upgrade tiers.
#
# One line tier per brewhouse size (15 / 30 / 50 / 100 / 250 BBL). The 5 BBL pilot
# rig has no packaging tier of its own: small systems keg, they don't can/bottle.
# Each tier is sized to package ONE full batch of its brewhouse in ~4-5 game hours
# (about a shift), so a bigger brewhouse with an old line means a long packaging day.
# Cans run faster than bottles at every tier (lighter, no glass, no labeler).
#
# Footprint is in TILES (1 tile = 3 ft = 50 px, same as brewhouse_layout.gd).
# Stations run left -> right in product-flow order.
#
# LOAD / UNLOAD PADS (same flow as the original line): a forklift drops a pallet of
# EMPTIES on a pad on the NORTH side, and drops an EMPTY pallet on a pad on the
# SOUTH side to collect finished CASES. Empties pads sit along the infeed (left) end,
# cases pads along the discharge (right) end. Bigger tiers get more pads so pallets
# can be staged: the line rolls onto the next staged pallet by itself when one runs
# out of empties / fills with cases, while the forklift swaps the spent one.
# The pads are part of the line's reserved floor (nothing else may be placed there).
#
# PALLET AUTOMATION (50 BBL tiers and up, "auto": true) — an auto pallet cell:
#   • Empties INFEED conveyor: an outer row north of the empties pads where the
#     forklift stages extra pallets of empties ("lane_in" positions). When an empties
#     pad's pallet is used up, the depalletizer pulls the bare pallet off (into the
#     dispenser) and the conveyor feeds the next staged pallet onto the pad.
#   • Pallet DISPENSER: puts a fresh empty pallet on every free cases pad — recycled
#     from the depalletizer first, otherwise a new one is bought (PALLET_COST).
#   • Full-pallet OUTFEED conveyor: an outer row south of the cases pads ("lane_out"
#     positions). Full cases pallets ride off the pads onto it, freeing the pad for
#     the dispenser. The forklift collects full pallets from the outfeed lane.
# So at the big tiers the forklift only feeds the infeed lane and clears the
# outfeed lane; it never has to swap pallets at the machine itself.
#
# Station kinds (drive colour + what happens to a container passing through):
#   "h" handling / depal / rinse   "f" filler   "c" seamer / capper / crowner
#   "l" labeler (bottles only — cans arrive PRE-PRINTED, so a can line never has one)
#   "q" inspection / coding        "p" pack / pasteurize / palletize
extends RefCounted
class_name PackagingLineSpec

const PX_PER_TILE := 50.0
const CAN := 0      # matches CanningRun.LineType.CAN_LINE
const BOTTLE := 1   # matches CanningRun.LineType.BOTTLER
const LIQUOR := 2   # the legal distillery's 750 ml line (Distillery runs it, not CanningRun)

const _CAN_TIERS := [
	{"bbl": 15, "name": "4-Head Can Line", "heads": 4, "rotary": false, "units_per_min": 24, "depth": 2.0, "price": 0.0, "in_pads": 1, "out_pads": 1,
	 "stations": [["Infeed table", 1.0, "h", "infeed"], ["Rinser", 0.5, "h", "rinser"], ["4-head filler", 1.0, "f", "filler"], ["Seamer", 0.5, "c", "seamer"], ["Pack table", 1.0, "p", "pack"]]},
	{"bbl": 30, "name": "6-Head Can Line", "heads": 6, "rotary": false, "units_per_min": 40, "depth": 2.0, "price": 45_000.0, "in_pads": 1, "out_pads": 1,
	 "stations": [["Infeed table", 1.5, "h", "infeed"], ["Twist rinser", 0.5, "h", "rinser"], ["6-head filler", 1.5, "f", "filler"], ["Seamer", 0.5, "c", "seamer"], ["Coder + fill check", 0.5, "q", "inspect"], ["Pack table", 1.5, "p", "pack"]]},
	{"bbl": 50, "name": "8-Head Can Line + Twin Seamer", "heads": 8, "rotary": false, "units_per_min": 70, "depth": 3.0, "price": 110_000.0, "in_pads": 1, "out_pads": 2, "auto": true, "lane_in": 1, "lane_out": 3,
	 "stations": [["Bulk depalletizer", 2.5, "h", "depal"], ["Twist rinser", 1.0, "h", "rinser"], ["8-head inline filler", 2.5, "f", "filler"], ["Twin seamers", 1.5, "c", "seamer"], ["Coder + level check", 1.0, "q", "inspect"], ["PakTech applicator", 1.5, "p", "paktech"], ["Robot palletizer", 2.5, "p", "palletizer"]]},
	{"bbl": 100, "name": "12-Valve Rotary Can Line", "heads": 12, "rotary": true, "units_per_min": 150, "depth": 4.0, "price": 275_000.0, "in_pads": 2, "out_pads": 2, "auto": true, "lane_in": 2, "lane_out": 4,
	 "stations": [["Auto depalletizer", 3.0, "h", "depal"], ["Rinser", 1.5, "h", "rinser"], ["Rotary filler / seamer", 3.0, "f", "rotary"], ["Inspection + coder", 1.0, "q", "inspect"], ["PakTech applicator", 2.0, "p", "paktech"], ["Case packer", 2.0, "p", "casepack"], ["Robot palletizer", 3.0, "p", "palletizer"]]},
	{"bbl": 250, "name": "24-Valve Rotary Can Line", "heads": 24, "rotary": true, "units_per_min": 300, "depth": 5.0, "price": 650_000.0, "in_pads": 2, "out_pads": 2, "auto": true, "lane_in": 3, "lane_out": 6,
	 "stations": [["Auto depalletizer", 3.5, "h", "depal"], ["Rinser", 1.5, "h", "rinser"], ["Rotary filler / seamer", 4.0, "f", "rotary"], ["Inspection", 1.0, "q", "inspect"], ["Tunnel pasteurizer", 4.0, "p", "pasteur"], ["PakTech", 2.0, "p", "paktech"], ["Case packer", 2.5, "p", "casepack"], ["Robot palletizer", 3.0, "p", "palletizer"]]},
]

const _BOTTLE_TIERS := [
	{"bbl": 15, "name": "6-Head Bottling Monoblock", "heads": 6, "rotary": false, "units_per_min": 20, "depth": 2.0, "price": 0.0, "in_pads": 1, "out_pads": 2,
	 "stations": [["Infeed turntable", 1.0, "h", "infeed"], ["6-head rinse / fill / cap", 1.5, "f", "filler"], ["Front labeler", 1.0, "l", "labeler"], ["Pack table", 1.0, "p", "pack"]]},
	{"bbl": 30, "name": "12-Head Bottling Line", "heads": 12, "rotary": false, "units_per_min": 36, "depth": 2.0, "price": 55_000.0, "in_pads": 1, "out_pads": 2,
	 "stations": [["Infeed turntable", 1.0, "h", "infeed"], ["Rinser", 1.0, "h", "rinser"], ["12-head filler", 2.0, "f", "filler"], ["Crowner", 0.5, "c", "crowner"], ["Front + back labeler", 1.5, "l", "labeler"], ["Pack table", 1.5, "p", "pack"]]},
	{"bbl": 50, "name": "18-Valve Rotary Bottling Line", "heads": 18, "rotary": true, "units_per_min": 60, "depth": 3.5, "price": 140_000.0, "in_pads": 1, "out_pads": 2, "auto": true, "lane_in": 1, "lane_out": 4,
	 "stations": [["Bulk depalletizer", 2.5, "h", "depal"], ["Rotary rinse / fill / crown", 3.0, "f", "rotary"], ["Rotary labeler + neck", 2.5, "l", "rotlabeler"], ["Fill + label check", 0.5, "q", "inspect"], ["Case packer", 2.0, "p", "casepack"], ["Robot palletizer", 2.5, "p", "palletizer"]]},
	{"bbl": 100, "name": "32-Valve Rotary Bottling Line", "heads": 32, "rotary": true, "units_per_min": 120, "depth": 4.5, "price": 350_000.0, "in_pads": 2, "out_pads": 2, "auto": true, "lane_in": 2, "lane_out": 6,
	 "stations": [["Auto depalletizer", 3.0, "h", "depal"], ["Rotary monoblock", 3.5, "f", "rotary"], ["Rotary labeler", 3.0, "l", "rotlabeler"], ["Inspection", 1.0, "q", "inspect"], ["Case erector + packer", 3.0, "p", "casepack"], ["Robot palletizer", 3.0, "p", "palletizer"]]},
	{"bbl": 250, "name": "48-Valve Rotary Bottling Line", "heads": 48, "rotary": true, "units_per_min": 260, "depth": 5.5, "price": 800_000.0, "in_pads": 2, "out_pads": 2, "auto": true, "lane_in": 3, "lane_out": 8,
	 "stations": [["Auto depalletizer", 3.5, "h", "depal"], ["Rotary monoblock", 4.5, "f", "rotary"], ["Tunnel pasteurizer", 5.0, "p", "pasteur"], ["Rotary labeler", 3.5, "l", "rotlabeler"], ["Inspection", 1.0, "q", "inspect"], ["Case packer", 3.0, "p", "casepack"], ["Robot palletizer", 3.0, "p", "palletizer"]]},
]


## The distillery's own: a spirit rinse instead of water, corks instead of crowns.
const _LIQUOR_TIERS := [
	{"bbl": 0, "name": "6-Spout Liquor Line", "heads": 6, "rotary": false, "units_per_min": 3, "depth": 1.2, "price": 4500.0, "in_pads": 1, "out_pads": 1,
	 "stations": [["Bottle table", 1.0, "h", "infeed"], ["Spirit rinser", 1.0, "h", "rinser"], ["6-spout filler", 1.5, "f", "filler"], ["Corker", 1.0, "c", "corker"], ["Labeler", 1.0, "l", "labeler"], ["Pack table", 1.0, "p", "pack"]]},
]


static func tiers(line_type: int) -> Array:
	if line_type == LIQUOR:
		return _LIQUOR_TIERS
	return _CAN_TIERS if line_type == CAN else _BOTTLE_TIERS

static func tier_count(line_type: int) -> int:
	return tiers(line_type).size()

static func get_tier(line_type: int, tier: int) -> Dictionary:
	var t := tiers(line_type)
	return t[clampi(tier, 0, t.size() - 1)]

## Units per case (cans 24-pack, bottles 12-pack) — mirrors CanningRun.
static func units_per_case(line_type: int) -> int:
	return 24 if line_type == CAN else 12

## Base line speed for CanningRun.cases_per_minute.
static func cases_per_minute(line_type: int, tier: int) -> float:
	return float(get_tier(line_type, tier)["units_per_min"]) / float(units_per_case(line_type))

## Machine length (stations only, no pallet slots) in tiles.
static func length_tiles(line_type: int, tier: int) -> float:
	var total := 0.0
	for s in get_tier(line_type, tier)["stations"]:
		total += float(s[1])
	return total

## Machine footprint in px (width = flow direction, height = depth).
static func size_px(line_type: int, tier: int) -> Vector2:
	return Vector2(length_tiles(line_type, tier), float(get_tier(line_type, tier)["depth"])) * PX_PER_TILE

## Pallet pad geometry. A pad fits one pallet (64×90) + margin, like PalletSlotMarker.
const PAD_W := 72.0
const PAD_D := 96.0
const PAD_PITCH := 80.0        # centre-to-centre spacing between neighbouring pads
const PAD_GAP := 2.0           # body edge → pad edge

static func pad_counts(line_type: int, tier: int) -> Vector2i:
	var t := get_tier(line_type, tier)
	return Vector2i(int(t.get("in_pads", 1)), int(t.get("out_pads", 1)))

## Local centres of the empties pads (north, from the left end) for a body of
## half-size `half`. Shared by PackagingLine (slots) and PackagingLineArt.
static func in_pad_offsets(half: Vector2, count: int) -> Array:
	# Empties come in at the START of the line, in line with the belt (mirror of the
	# case pads at the end) — clear of the machine art and the product on the belt.
	var out: Array = []
	for i in count:
		out.append(Vector2(-half.x - PAD_GAP - 4.0 - PAD_W * 0.5 - PAD_PITCH * i, 0.0))
	return out

## Local centres of the cases pads: at the END of the line, in line with the belt,
## so the packer / robot palletizer at the last station stacks cases straight onto
## them. Pad 0 sits right against the machine; more pads continue east.
static func out_pad_offsets(half: Vector2, count: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(Vector2(half.x + PAD_GAP + 4.0 + PAD_W * 0.5 + PAD_PITCH * i, 0.0))
	return out

## How far the end-of-line case pads reach past the machine's east edge (px).
static func out_pads_len(count: int) -> float:
	return PAD_GAP + 8.0 + PAD_W + PAD_PITCH * maxf(0.0, float(count - 1))

const LANE_GAP := 4.0          # pad row → conveyor lane row
const PALLET_COST := 12.0      # a new wood pallet from the dispenser, when none recycled

static func is_automated(line_type: int, tier: int) -> bool:
	return bool(get_tier(line_type, tier).get("auto", false))

## (infeed lane positions, outfeed lane positions); (0, 0) on manual tiers.
static func lane_counts(line_type: int, tier: int) -> Vector2i:
	var t := get_tier(line_type, tier)
	return Vector2i(int(t.get("lane_in", 0)), int(t.get("lane_out", 0)))

## Infeed conveyor positions: staged empties ride a row NORTH of the machine toward
## the start-of-line pads (mirror of the outfeed row). Position 0 sits over the
## farthest empties pad; the row continues east along the machine.
static func in_lane_offsets(half: Vector2, count: int, in_pads: int = 1) -> Array:
	var out: Array = []
	var x0: float = -half.x - PAD_GAP - 4.0 - PAD_W * 0.5 - PAD_PITCH * float(maxi(in_pads, 1) - 1)
	var y: float = -(half.y + PAD_GAP + PAD_D * 0.5 + LANE_GAP)
	for i in count:
		out.append(Vector2(x0 + PAD_PITCH * i, y))
	return out

## Outfeed conveyor positions: full pallets leave the end-of-line build pads and
## ride back WEST along a row south of the machine (forklift side). Position 0 is
## under the last build pad.
static func out_lane_offsets(half: Vector2, count: int, out_pads: int = 1) -> Array:
	var out: Array = []
	var x0: float = half.x + PAD_GAP + 4.0 + PAD_W * 0.5 + PAD_PITCH * float(maxi(out_pads, 1) - 1)
	var y: float = half.y + PAD_GAP + PAD_D * 0.5 + LANE_GAP
	for i in count:
		out.append(Vector2(x0 - PAD_PITCH * i, y))
	return out

## Whole reserved floor as a local rect: machine + north empties strip (+ infeed
## conveyor row) + the end-of-line case pads (+ the south outfeed conveyor row).
static func reserved_rect(half: Vector2, lanes: bool = false, out_pads: int = 1, in_pads: int = 1) -> Rect2:
	var lane_h := (PAD_GAP + PAD_D + LANE_GAP) if lanes else 0.0
	var west := out_pads_len(in_pads)      # same pad strip length, at the start
	var east := out_pads_len(out_pads)
	var top := -maxf(half.y + lane_h, PAD_D * 0.5 + 2.0)
	var bottom := maxf(half.y + lane_h, PAD_D * 0.5 + 2.0)
	return Rect2(-half.x - west, top, half.x * 2.0 + west + east, bottom - top)

## Game minutes one cases pallet takes to fill at this tier.
static func minutes_per_output_pallet(line_type: int, tier: int) -> float:
	var cases := 100.0 if line_type == CAN else 50.0
	return cases / cases_per_minute(line_type, tier)

## Brewhouse size a tier needs. The line can't outgrow the biggest brewhouse owned.
static func required_bbl(line_type: int, tier: int) -> int:
	return int(get_tier(line_type, tier)["bbl"])

## Highest tier the player may own with a brewhouse of `bh_bbl`. Tier 0 (15 BBL
## scale) is the starter line, always allowed.
static func max_tier_for_brewhouse(line_type: int, bh_bbl: int) -> int:
	var best := 0
	var t := tiers(line_type)
	for i in t.size():
		if bh_bbl >= int(t[i]["bbl"]):
			best = i
	return best

## Game hours to package one full batch of the tier's own brewhouse size.
static func hours_per_batch(line_type: int, tier: int) -> float:
	var t := get_tier(line_type, tier)
	var units := float(t["bbl"]) * 31.0 * 128.0 / 12.0
	return units / float(t["units_per_min"]) / 60.0

## Shop rows for the computer Equipment tab: the NEXT tier for each line.
## `owned_tiers` = {CAN: int, BOTTLE: int}. Rows match _add_equipment_row's shape.
static func get_upgrade_catalog(owned_tiers: Dictionary, bh_bbl: int) -> Array:
	var out: Array = []
	for lt in [BOTTLE, CAN]:
		var cur := int(owned_tiers.get(lt, 0))
		var kind := "Bottling" if lt == BOTTLE else "Canning"
		if cur >= tier_count(lt) - 1:
			var top := get_tier(lt, cur)
			out.append({"type": "packaging_line", "line_type": lt, "tier": cur, "owned": true,
				"label": top["name"], "price": 0.0, "available": true,
				"description": "%s line maxed out — %d %s/min." % [kind, int(top["units_per_min"]), "cans" if lt == CAN else "bottles"]})
			continue
		var nt := get_tier(lt, cur + 1)
		var need := int(nt["bbl"])
		var sz := size_px(lt, cur + 1) / PX_PER_TILE
		var pads := pad_counts(lt, cur + 1)
		out.append({
			"type": "packaging_line", "line_type": lt, "tier": cur + 1,
			"label": "%s upgrade: %s" % [kind, nt["name"]],
			"price": float(nt["price"]),
			"available": bh_bbl >= need,
			"required_bbl": need,
			"description": "%d heads, %d %s/min (now %d). Machine %.1f × %.1f tiles + %d empties / %d cases pallet pads.%s Needs a %d BBL brewhouse." % [
				int(nt["heads"]), int(nt["units_per_min"]), "cans" if lt == CAN else "bottles",
				int(get_tier(lt, cur)["units_per_min"]), sz.x, sz.y, pads.x, pads.y,
				(" Auto pallet cell: dispenser + %d-pallet infeed + %d-pallet outfeed conveyors." % [lane_counts(lt, cur + 1).x, lane_counts(lt, cur + 1).y]) if is_automated(lt, cur + 1) else "",
				need],
		})
	return out
