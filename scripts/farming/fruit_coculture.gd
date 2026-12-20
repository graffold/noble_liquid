# fruit_coculture.gd — fruit growing in the Hop Breeding Building lifts the
# matching flavor/aroma spoke on hops bred there. Detects GreenhouseState beds
# in the hop nursery / breeding house and writes boost notes for the spider UI.
class_name FruitCoculture

const BOOST: float = 0.15
const HOUSE_NAME: String = "Breeding House"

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


static func boost_note(fruit: String, axis: String) -> String:
	var pct: int = int(round(BOOST * 100.0))
	return "+%d%% %s (%s in %s)" % [pct, HopFlavorProfile.axis_label(axis), fruit_label(fruit), HOUSE_NAME]


## Fruit keys currently growing in the breeding-house greenhouse beds.
static func growing_fruits(greenhouse = null) -> Array:
	var gs = greenhouse
	if gs == null:
		var tree := Engine.get_main_loop()
		if tree is SceneTree:
			gs = (tree as SceneTree).root.get_node_or_null("/root/GreenhouseState")
	if gs == null:
		return []
	var out: Array = []
	var n: int = int(gs.BED_COUNT) if "BED_COUNT" in gs else 0
	if gs.has_method("bed"):
		for i in n:
			if gs.has_method("is_empty") and gs.is_empty(i):
				continue
			var key: String = String(gs.fruit_of(i)) if gs.has_method("fruit_of") else ""
			if key != "" and not (key in out):
				out.append(key)
	elif "beds" in gs:
		for b in gs.beds:
			if b is Dictionary and not (b as Dictionary).is_empty():
				var key2: String = String((b as Dictionary).get("fruit", ""))
				if key2 != "" and not (key2 in out):
					out.append(key2)
	return out


static func apply_boosts(axes: Dictionary, fruits: Array) -> Dictionary:
	var boosted: Dictionary = HopFlavorProfile.clamp_axes(axes)
	var notes: Array = []
	var seen: Dictionary = {}
	for fruit in fruits:
		var key: String = String(fruit)
		if seen.has(key):
			continue
		seen[key] = true
		var axis: String = axis_for(key)
		if axis == "":
			continue
		boosted[axis] = HopGenome.clamp_axis(float(boosted.get(axis, 0.0)) * (1.0 + BOOST))
		notes.append(boost_note(key, axis))
	return { "axes": boosted, "notes": notes }
