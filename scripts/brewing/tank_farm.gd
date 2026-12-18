# tank_farm.gd — availability gate + shared helpers for the outdoor tank-farm wing.
#
# The tank-farm expansion (roof deck of >250 BBL tanks + walk-through cellar) is
# only offered once the player runs a big enough house: a brewhouse of 100 BBL or
# more. Placement itself is a drag-ghost flow that must share an edge with the
# brewery's outside footprint (see the step-2 placement controller).
class_name TankFarm

const MIN_BREWHOUSE_BBL: int = 100

## Largest brewhouse the player owns (scans the brewhouse_site group). 0 if none.
static func max_brewhouse_bbl(ctx: Node) -> int:
	var best: int = 0
	if ctx != null and ctx.is_inside_tree():
		for s in ctx.get_tree().get_nodes_in_group("brewhouse_site"):
			best = maxi(best, int(s.get("size_bbl")))
	return best

## Is the tank-farm expansion available to the player yet?
static func available(ctx: Node) -> bool:
	return max_brewhouse_bbl(ctx) >= MIN_BREWHOUSE_BBL

## Player-facing reason when it's locked (empty string when available).
static func lock_reason(ctx: Node) -> String:
	if available(ctx):
		return ""
	return "Needs a %d BBL+ brewhouse (biggest: %d BBL)" % [MIN_BREWHOUSE_BBL, max_brewhouse_bbl(ctx)]
