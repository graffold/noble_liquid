# tank_farm.gd — availability gate + shared helpers for the outdoor tank-farm wing.
#
# The tank-farm expansion (roof deck of >250 BBL tanks + walk-through cellar) is
# only offered once the player runs a big enough house: a brewhouse of 100 BBL or
# more. Outdoor tanks and tanks mounted on roofs stay locked until the owned
# brewhouse is large enough to fill them. Placement itself is a drag-ghost flow
# that must share an edge with the brewery's outside footprint.
class_name TankFarm

const MIN_BREWHOUSE_BBL: int = 100
## Fermentors / bright tanks at or above this size live outdoors or on a roof.
const OUTDOOR_ROOF_MIN_BBL: int = 400
const BREWHOUSE_TIERS: Array = [5, 15, 30, 50, 100, 250]

## Largest brewhouse the player owns. 0 if none. The rigs themselves only exist while
## the brewery is loaded, so outside (or down in the cellar) ask the brewery snapshot.
static func max_brewhouse_bbl(ctx: Node) -> int:
	var best: int = 0
	if ctx != null and ctx.is_inside_tree():
		for s in ctx.get_tree().get_nodes_in_group("brewhouse_site"):
			best = maxi(best, int(s.get("size_bbl")))
		var ss = ctx.get_node_or_null("/root/SaveSystem")
		if best == 0 and ss != null:
			best = ss.get_pending_max_brewhouse_bbl()
	return best

## Is the tank-farm expansion available to the player yet?
static func available(ctx: Node) -> bool:
	return max_brewhouse_bbl(ctx) >= MIN_BREWHOUSE_BBL

## Player-facing reason when it's locked (empty string when available).
static func lock_reason(ctx: Node) -> String:
	if available(ctx):
		return ""
	return "Needs a %d BBL+ brewhouse (biggest: %d BBL)" % [MIN_BREWHOUSE_BBL, max_brewhouse_bbl(ctx)]

static func is_outdoor_or_roof_tank(capacity_bbl: int) -> bool:
	return int(capacity_bbl) >= OUTDOOR_ROOF_MIN_BBL

## Smallest catalog brewhouse that can fill `tank_bbl` (4× rule, min 100 BBL outdoors).
static func required_brewhouse_bbl(tank_bbl: int) -> int:
	var need: int = int(ceili(float(tank_bbl) / 4.0))
	if is_outdoor_or_roof_tank(tank_bbl):
		need = maxi(need, MIN_BREWHOUSE_BBL)
	for tier in BREWHOUSE_TIERS:
		if int(tier) >= need:
			return int(tier)
	return 500

static func tank_unlocked(ctx: Node, tank_bbl: int) -> bool:
	if not is_outdoor_or_roof_tank(tank_bbl):
		return true
	return max_brewhouse_bbl(ctx) >= required_brewhouse_bbl(tank_bbl)

static func tank_lock_reason(ctx: Node, tank_bbl: int) -> String:
	if tank_unlocked(ctx, tank_bbl):
		return ""
	var req: int = required_brewhouse_bbl(tank_bbl)
	return "Needs a %d BBL brewhouse to fill this %d BBL outdoor/roof tank (biggest: %d BBL)" % [
		req, int(tank_bbl), max_brewhouse_bbl(ctx)]
