# barrel_wood.gd — what a barrel remembers. Spirits (CaveAging) and stouts (BeerBarrels) share barrels.
#
# A new one is charred and gives strong oak. Every fill after that the wood gives it up more slowly,
# so it takes longer and it's harder to overdo, it has already soaked up its share, it needs no char,
# and some of what it held last comes through:
#   • a spirit barrel gives a stout up to SourFinish.SPIRIT_LIFT points back toward its last five
#   • bourbon has to go in a new charred barrel, so in a used one it comes out as corn whiskey
#
# The wood: {} = new, else { fills, held (what it's called), kind ("spirit" / "beer"), notes }.
# An empty used barrel (CaveCellarState.used_barrels) is the same with its "size_gal".
class_name BarrelWood

const OAK_SPEED := [1.0, 0.6, 0.4, 0.3]      # by how many times it's been filled before
const CARRY := 0.25                          # share of the last one's flavor that comes through…
const CARRY_DAYS := 30.0                     # …after this long
const FAINT := 0.02
const WOOD_NOTES := ["wood", "vanilla", "coconut", "caramel", "rough", "musty"]      # the barrel's own, or faults

static func fills(wood: Dictionary) -> int:
	return int(wood.get("fills", 0))

static func oak_speed(wood: Dictionary) -> float:
	return OAK_SPEED[mini(fills(wood), OAK_SPEED.size() - 1)]

## The wood once it's emptied of `held`, which tasted of `flavor` going in.
static func after(wood: Dictionary, held: String, kind: String, flavor: Dictionary) -> Dictionary:
	var notes := {}
	for k in flavor:
		if not k in WOOD_NOTES:
			notes[k] = float(flavor[k])
	return {"fills": fills(wood) + 1, "held": held, "kind": kind, "notes": notes}

## What the last one adds to this one after `days`.
static func carried(wood: Dictionary, days: int) -> Dictionary:
	var out := {}
	for k in wood.get("notes", {}):
		var v: float = float(wood.notes[k]) * CARRY * clampf(days / CARRY_DAYS, 0.0, 1.0)
		if v >= FAINT:
			out[k] = v
	return out

static func is_spirit(wood: Dictionary) -> bool:
	return str(wood.get("kind", "")) == "spirit"

## "new", "held bourbon", "held bourbon last, 3 fills"
static func text(wood: Dictionary) -> String:
	if fills(wood) == 0:
		return "new"
	return "held %s%s" % [str(wood.held), " last, %d fills" % fills(wood) if fills(wood) > 1 else ""]

static func same(a: Dictionary, b: Dictionary) -> bool:
	return fills(a) == fills(b) and str(a.get("held", "")) == str(b.get("held", "")) and int(a.get("size_gal", 0)) == int(b.get("size_gal", 0))
