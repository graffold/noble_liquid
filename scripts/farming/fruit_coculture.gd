# fruit_coculture.gd — fruit growing in the Hop Breeding Building lifts the
# matching flavor/aroma spoke on hops bred there. Detects GreenhouseState beds
# in the hop nursery / breeding house and writes boost notes for the spider UI.
#
# HOW MUCH a plant gives depends on what it is and how far along it is, read
# from the same growth stage its sprite shows (NurseryArt.bed_stage) at the
# moment you make the cross:
#   TREES (and flowers) give the MOST in FULL BLOOM, the LEAST as a bare sapling.
#   BUSHES (and low plants: strawberries, pineapple, canes) give the MOST while
#     they're leafy and flowering, BEFORE ANY FRUIT SHOWS, and the LEAST once
#     the fruit is ripe (the plant has put everything into the berries).
# BOOST is how many points (on the 0–10 spider) a plant adds at its peak;
# STRENGTH scales it per stage. A spoke never gets more than MAX_PER_SPOKE from
# fruit in total, however many plants match it.

class_name FruitCoculture

const BOOST: float = 2.5
const MAX_PER_SPOKE: float = 2.5
const HOUSE_NAME: String = "Breeding House"

## FruitDB "plant" type → which flavor curve it follows.
const HABIT: Dictionary = {"tree": "tree", "flower": "tree", "bush": "bush", "plant": "bush"}
const STAGES: Array = ["sprout", "young", "growing", "fruiting", "ripe"]
## Share of BOOST a plant gives at each growth stage (1.0 = its peak).
const STRENGTH: Dictionary = {
	"tree": {"sprout": 0.10, "young": 0.40, "growing": 1.00, "fruiting": 0.55, "ripe": 0.30},
	"bush": {"sprout": 0.45, "young": 1.00, "growing": 1.00, "fruiting": 0.30, "ripe": 0.10},
}
## What each stage looks like, in the words the bench uses.
const STAGE_WORDS: Dictionary = {
	"tree": {"sprout": "sapling", "young": "leafing out", "growing": "full bloom",
		"fruiting": "fruit setting", "ripe": "ripe fruit"},
	"bush": {"sprout": "seedling", "young": "leafy, no fruit yet", "growing": "flowering, no fruit yet",
		"fruiting": "fruit showing", "ripe": "ripe fruit"},
}
const HABIT_TIP: Dictionary = {
	"tree": "trees give the most in full bloom, the least as saplings",
	"bush": "bushes give the most before any fruit shows, the least once it's ripe",
}

const FRUIT_AXIS: Dictionary = {
	"orange": "citrus",
	"lemon": "citrus",
	"strawberry": "berry_stonefruit",
	"blackberry": "berry_stonefruit",
	"black_raspberry": "berry_stonefruit",
	"blueberry": "berry_stonefruit",
	"cherry": "berry_stonefruit",
	"peach": "berry_stonefruit",
	"apricot": "berry_stonefruit",
	"plum": "berry_stonefruit",
	"mango": "tropical",
	"pineapple": "tropical",
	"banana": "tropical",
	"papaya": "tropical",
	"passion_fruit": "tropical",
	"guava": "tropical",
}

const FRUIT_LABEL: Dictionary = {
	"orange": "Orange Tree",
	"lemon": "Lemon Tree",
	"strawberry": "Strawberry Bed",
	"blackberry": "Blackberry Cane",
	"black_raspberry": "Black Raspberry Cane",
	"blueberry": "Blueberry Bush",
	"cherry": "Cherry Tree",
	"peach": "Peach Tree",
	"apricot": "Apricot Tree",
	"plum": "Plum Tree",
	"mango": "Mango Tree",
	"pineapple": "Pineapple Plant",
	"banana": "Banana Plant",
	"papaya": "Papaya Tree",
	"passion_fruit": "Passion Fruit Vine",
	"guava": "Guava Tree",
}


static func axis_for(fruit: String) -> String:
	return String(FRUIT_AXIS.get(fruit, ""))


static func fruit_label(fruit: String) -> String:
	if FRUIT_LABEL.has(fruit):
		return String(FRUIT_LABEL[fruit])
	return fruit.replace("_", " ").capitalize()


## "tree" or "bush": which flavor curve a fruit follows (FruitDB plant type).
static func habit_of(fruit: String) -> String:
	return String(HABIT.get(String(FruitDB.def(fruit).get("plant", "tree")), "tree"))


## Share of the full BOOST a fruit gives at a growth stage (0..1).
static func strength_for(fruit: String, stage: String) -> float:
	return float((STRENGTH[habit_of(fruit)] as Dictionary).get(stage, 0.0))


## The stage at which this fruit gives the most / least.
static func peak_stage(fruit: String) -> String:
	return _extreme_stage(fruit, true)


static func low_stage(fruit: String) -> String:
	return _extreme_stage(fruit, false)


static func _extreme_stage(fruit: String, most: bool) -> String:
	var curve: Dictionary = STRENGTH[habit_of(fruit)]
	var best: String = STAGES[0]
	for st in STAGES:
		var v: float = float(curve[st])
		if (most and v > float(curve[best])) or (not most and v < float(curve[best])):
			best = st
	return best


static func stage_word(fruit: String, stage: String) -> String:
	return String((STAGE_WORDS[habit_of(fruit)] as Dictionary).get(stage, stage))


static func habit_tip(fruit: String) -> String:
	return String(HABIT_TIP[habit_of(fruit)])


## Spider points a plant adds at this strength (BOOST at its peak).
static func points_for(strength: float) -> float:
	return BOOST * strength


## "+2.5 Citrus (Orange Tree in Breeding House)" — with a stage it also says how
## far along the plant was: "+2.5 Citrus (Orange Tree, full bloom, in Breeding House)".
static func boost_note(fruit: String, axis: String, strength: float = 1.0, stage: String = "", points: float = -1.0) -> String:
	var where: String = fruit_label(fruit)
	if stage != "":
		where += ", " + stage_word(fruit, stage) + ","
	var pts: float = points_for(strength) if points < 0.0 else points
	return "+%.1f %s (%s in %s)" % [pts, HopFlavorProfile.axis_label(axis), where, HOUSE_NAME]


## GreenhouseState autoload (or the one passed in).
static func _greenhouse(greenhouse = null):
	if greenhouse != null:
		return greenhouse
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		return (tree as SceneTree).root.get_node_or_null("/root/GreenhouseState")
	return null


## Fruit keys currently growing in the breeding-house greenhouse beds.
static func growing_fruits(greenhouse = null) -> Array:
	var out: Array = []
	for p in growing_plants(greenhouse):
		out.append(String(p["fruit"]))
	return out


## What's growing and how strong each one is right now, one entry per fruit
## (the strongest bed of it): [{fruit, stage, habit, strength}].
static func growing_plants(greenhouse = null) -> Array:
	var gs = _greenhouse(greenhouse)
	if gs == null:
		return []
	var best: Dictionary = {}
	var order: Array = []
	var n: int = int(gs.BED_COUNT) if "BED_COUNT" in gs else 0
	if gs.has_method("bed"):
		for i in n:
			if gs.has_method("is_empty") and gs.is_empty(i):
				continue
			var key: String = String(gs.fruit_of(i)) if gs.has_method("fruit_of") else ""
			if key == "":
				continue
			var stage: String = NurseryArt.bed_stage(gs, i) if gs.has_method("growth") else "growing"
			var entry := {"fruit": key, "stage": stage, "habit": habit_of(key),
				"strength": strength_for(key, stage)}
			if not best.has(key):
				order.append(key)
				best[key] = entry
			elif float(entry["strength"]) > float(best[key]["strength"]):
				best[key] = entry
	elif "beds" in gs:
		for b in gs.beds:
			if b is Dictionary and not (b as Dictionary).is_empty():
				var key2: String = String((b as Dictionary).get("fruit", ""))
				if key2 != "" and not best.has(key2):
					order.append(key2)
					best[key2] = {"fruit": key2, "stage": "", "habit": habit_of(key2), "strength": 1.0}
	var out: Array = []
	for k in order:
		out.append(best[k])
	return out


## Lift the spokes the growing fruit match. `fruits` holds fruit keys (full
## strength) or growing_plants() entries (their stage strength).
## Returns {axes, notes, boosts}: boosts[axis] = how many points fruit added,
## which the spider chart draws as the gold "fruit boost" band.
static func apply_boosts(axes: Dictionary, fruits: Array) -> Dictionary:
	var boosted: Dictionary = HopFlavorProfile.clamp_axes(axes)
	var base: Dictionary = boosted.duplicate()
	var notes: Array = []
	var seen: Dictionary = {}
	for f in fruits:
		var key: String = String(f["fruit"]) if f is Dictionary else String(f)
		var strength: float = float(f.get("strength", 1.0)) if f is Dictionary else 1.0
		var stage: String = String(f.get("stage", "")) if f is Dictionary else ""
		if seen.has(key):
			continue
		seen[key] = true
		var axis: String = axis_for(key)
		if axis == "" or strength <= 0.0:
			continue
		# add points (not a percentage), capped per spoke and at the top of the scale
		var room: float = MAX_PER_SPOKE - (float(boosted[axis]) - float(base[axis]))
		var add: float = minf(points_for(strength), room)
		if add <= 0.0:
			continue
		boosted[axis] = HopGenome.clamp_axis(float(boosted.get(axis, 0.0)) + add)
		notes.append(boost_note(key, axis, strength, stage, add))
	var boosts: Dictionary = {}
	for axis in boosted:
		var d: float = float(boosted[axis]) - float(base[axis])
		if d > 0.0:
			boosts[axis] = d
	return { "axes": boosted, "notes": notes, "boosts": boosts }
