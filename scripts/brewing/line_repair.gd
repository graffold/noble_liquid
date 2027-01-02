# line_repair.gd — the bottling and canning lines don't work when a new game starts (LineRepair).
# OG ordered the parts, but left before he put them in. The player switches a line on, sees how far
# it gets, looks at that machine and fits the right part. The screen is LineRepairMenu.
#
# PackagingLine.broken = {"left": [faults not fixed yet]}.
# {} = the line works. It stays out of order until it has been switched on and ran through.
# Both can be mended from the first day, but LineGuide only brings it up when beer is on its way
# to a bright tank (beer_due), and so does Ron when he comes to keg the collab.
# Only games started from the title screen begin like this; older saves have working lines.
class_name LineRepair

const MINUTES := 20.0                          # of the day, to fit one part
const DUE_DAYS := 2                            # this long before beer is ready for a bright tank
const PARTS := {
	"belt": {"name": "Drive belt", "for": "It turns rollers, so it goes where the line is driven."},
	"seals": {"name": "Rubber rings", "for": "They close a valve, so no beer gets past."},
	"spring": {"name": "Crowner spring", "for": "It pushes a crown down hard."},
	"roller": {"name": "Pressing roller", "for": "It rolls labels on flat."},
	"nozzle": {"name": "Spray nozzle", "for": "It makes a wide spray of water."},
	"hose": {"name": "CO2 hose", "for": "It carries gas, to push the air out of a can."},
	"rolls": {"name": "Seaming rolls", "for": "They fold the edge of a lid round the edge of a can."},
}
## By line (PackagingLineSpec.BOTTLE / CAN), in the order bottles and cans get to them. at = the
## machine's art name, stops = what you see when it's switched on, look = what you find there.
const FAULTS := {
	PackagingLineSpec.BOTTLE: [
		{"id": "belt", "at": "infeed", "stops": "The motor hums, but no bottle moves.", "look": "The belt that drives the chain has snapped. It's lying in two pieces underneath."},
		{"id": "seals", "at": "filler", "stops": "Beer keeps running out of the fill tubes, even when they're shut.", "look": "The rubber rings in the valves are dry and cracked, so they can't close."},
		{"id": "spring", "at": "filler", "stops": "The crowns land on the bottles and fall right off again.", "look": "The crowner comes down with no force at all. Its spring has broken."},
		{"id": "roller", "at": "labeler", "stops": "The labels go on crooked and full of wrinkles.", "look": "The roller that presses labels on has worn down to bare metal."},
	],
	PackagingLineSpec.CAN: [
		{"id": "belt", "at": "infeed", "stops": "The motor hums, but no can moves.", "look": "The belt that drives the chain has snapped. It's lying in two pieces underneath."},
		{"id": "nozzle", "at": "rinser", "stops": "The rinser only drips. The cans come out dusty.", "look": "The spray nozzle is clogged solid with limescale."},
		{"id": "hose", "at": "filler", "stops": "Something hisses, and the beer foams right out of the cans.", "look": "The CO2 hose is split, so the cans are still full of air when the beer goes in."},
		{"id": "rolls", "at": "seamer", "stops": "The lids are loose. Tip a can over and the beer runs out.", "look": "The two rolls that fold the lid on are worn smooth."},
	],
}
const NOTE := "Parts are in. All of them, finally. I'll get to both lines as soon as I'm back up from the cave."

static func fresh(line: int) -> Dictionary:
	return {"left": FAULTS[line].map(func(f: Dictionary) -> String: return f["id"])}

## A new game: none of the lines on this floor work.
static func break_all(tree: SceneTree) -> void:
	for pl in tree.get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and pl.is_tiered() and pl.tier == 0 and not pl.is_own():
			pl.set_broken(fresh(pl.line_type_export))

static func fault(line: int, id: String) -> Dictionary:
	for f: Dictionary in FAULTS[line]:
		if f["id"] == id:
			return f
	return {}

## The first thing that stops it when it's switched on ({} = it runs right through).
static func stops_at(line: int, broken: Dictionary) -> Dictionary:
	for f: Dictionary in FAULTS[line]:
		if f["id"] in broken["left"]:
			return f
	return {}

## What's still wrong at one machine, in order.
static func wrong_at(line: int, broken: Dictionary, at: String) -> Array:
	return FAULTS[line].filter(func(f: Dictionary) -> bool: return f["at"] == at and f["id"] in broken["left"])

## Beer is in a bright tank, or gets there within a day or two: time to mend the lines.
static func beer_due(tree: SceneTree) -> bool:
	var S := FermentorTank.FermentorState
	for fmt in tree.get_nodes_in_group("fermentor_tanks"):
		if fmt is FermentorTank:
			if fmt.state in [S.READY, S.FILTERING] or (fmt.state == S.CONDITIONING and (5 if fmt.is_lager else 3) - fmt.conditioning_days <= DUE_DAYS):
				return true
	return tree.get_nodes_in_group("bright_tanks").any(func(bt: Node) -> bool:
		return bt is BrightTank and bt.state in [BrightTank.BrightTankState.CONDITIONING, BrightTank.BrightTankState.SERVING])

## The lines on this floor that don't work, the bottler first.
static func still_broken(tree: SceneTree) -> Array:
	return tree.get_nodes_in_group("packaging_lines").filter(func(pl: Node) -> bool: return pl is PackagingLine and pl.is_broken())

## The parts still in OG's crate: {part: how many}. One crate for both lines, so what the other
## line needs is in there too.
static func crate(tree: SceneTree) -> Dictionary:
	var out := {}
	for pl in still_broken(tree):
		for id: String in pl.broken["left"]:
			out[id] = int(out.get(id, 0)) + 1
	return out
