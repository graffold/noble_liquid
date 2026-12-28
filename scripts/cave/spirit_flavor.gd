# spirit_flavor.gd — what a spirit tastes of: { flavor note: 0-1 }, the same notes the beers use, so
# the same spider charts can draw them (NoteSpiderChart).
#   • the mash gives the main notes (rye is spicy, corn is sweet, a brandy tastes of its fruit)
#   • a loose cut leaves it rough: the fewer stars, the rougher
#   • the barrel adds wood, caramel and vanilla, and softens what was there
class_name SpiritFlavor

const STYLE_NOTES := {
	"moonshine":     {"corn": 0.35, "earthy": 0.2},
	"sugar_shine":   {"burnt_sugar": 0.3, "earthy": 0.25},
	"corn_whiskey":  {"corn": 0.65, "honey": 0.2},
	"bourbon":       {"corn": 0.5, "honey": 0.25, "biscuit": 0.2, "spicy": 0.15},
	"rye_whiskey":   {"spicy": 0.65, "herbal": 0.35, "biscuit": 0.2},
	"wheat_whiskey": {"biscuit": 0.5, "honey": 0.4, "creamy": 0.25},
	"malt_whiskey":  {"malty": 0.6, "nutty": 0.35, "biscuit": 0.25},
	"vodka":         {"crisp": 0.4},
	"gin":           {"herbal": 0.6, "pine": 0.5, "citrus": 0.3},
	"blended_whiskey": {"corn": 0.35, "spicy": 0.3, "biscuit": 0.2},
	"blended_fruit":   {"fruit": 0.55, "honey": 0.2},
	"house_blend":     {"corn": 0.3, "fruit": 0.25, "spicy": 0.15},
}
## FruitDB fruit → what its spirit tastes of.
const FRUIT_NOTES := {
	"strawberry": {"strawberry": 0.65, "floral": 0.2}, "serviceberry": {"berry": 0.5, "marzipan": 0.3},
	"mulberry": {"berry": 0.55, "honey": 0.25}, "rhubarb": {"tart": 0.55, "strawberry": 0.2},
	"elderflower": {"floral": 0.65, "white_grape": 0.35}, "dandelion": {"honey": 0.4, "herbal": 0.35},
	"spruce_tip": {"pine": 0.65, "citrus": 0.3}, "honeysuckle": {"floral": 0.55, "honey": 0.45},
	"violet": {"floral": 0.7, "berry": 0.15}, "cherry": {"stonefruit": 0.55, "marzipan": 0.45},
	"blackberry": {"berry": 0.6, "tart": 0.25}, "black_raspberry": {"berry": 0.65, "floral": 0.25},
	"plum": {"dark_fruit": 0.55, "marzipan": 0.35}, "blueberry": {"berry": 0.6, "floral": 0.15},
	"apple": {"green_apple": 0.6, "honey": 0.25}, "pear": {"fruit": 0.55, "floral": 0.3},
	"wild_grape": {"white_grape": 0.5, "raisin": 0.3}, "elderberry": {"dark_fruit": 0.5, "herbal": 0.25},
	"pawpaw": {"banana": 0.45, "mango": 0.4}, "crabapple": {"green_apple": 0.55, "tart": 0.4},
	"persimmon": {"honey": 0.45, "dark_fruit": 0.3, "spicy": 0.2}, "rose_hip": {"floral": 0.45, "tart": 0.35},
	"sugarcane": {"burnt_sugar": 0.45, "tropical": 0.35, "honey": 0.2}, "agave": {"herbal": 0.45, "earthy": 0.4, "citrus": 0.25},
	"banana": {"banana": 0.7}, "pineapple": {"pineapple": 0.65, "tropical": 0.25}, "mango": {"mango": 0.65, "tropical": 0.25},
	"papaya": {"tropical": 0.5, "melon": 0.3}, "passion_fruit": {"tropical": 0.6, "tart": 0.35}, "guava": {"tropical": 0.5, "strawberry": 0.25},
	"fig": {"dark_fruit": 0.45, "honey": 0.35}, "orange": {"orange": 0.65, "floral": 0.15}, "lemon": {"lemon": 0.65, "tart": 0.25},
	"peach": {"stonefruit": 0.65, "honey": 0.2}, "apricot": {"stonefruit": 0.6, "tart": 0.2, "marzipan": 0.2},
	"honey": {"honey": 0.7, "floral": 0.3}, "wild_fruit": {"fruit": 0.55, "berry": 0.25},
}
const ROUGH_PER_STAR := 0.1        # per star short of 5
const OAK_ADDS := {"wood": 0.6, "caramel": 0.4, "vanilla": 0.45}
const OAK_SOFTENS := 0.35          # a fully oaked spirit has lost this share of its own notes
const PLANK := 0.25                # extra wood in a barrel that swung too hard
const MUSTY := 0.4
const FAULTS := ["rough", "musty"]
const FAINT := 0.1                 # 1 on the 0-10 charts: anything less gets lost in a blend

## Straight off the still, or an "aged_…" one out of a barrel nobody kept notes on.
static func of(style: String, star: int, aged_jar_oak: float = 0.5) -> Dictionary:
	var base := style.trim_prefix("aged_")
	var fruit = Moonshine.BRANDY_FOR.find_key(base)
	var out: Dictionary = (FRUIT_NOTES.get(fruit, STYLE_NOTES["moonshine"]) if fruit != null else STYLE_NOTES.get(base, STYLE_NOTES["moonshine"])).duplicate()
	if star < 5:
		out["rough"] = float(5 - star) * ROUGH_PER_STAR
	return aged(out, aged_jar_oak) if style.begins_with("aged_") else out

## Off a still that carries over more or less of the mash. The faults come from the cut, so they stay.
static func stronger(flavor: Dictionary, by: float) -> Dictionary:
	var out := flavor.duplicate()
	for k in out:
		if not k in FAULTS:
			out[k] = minf(float(out[k]) * by, 1.0)
	return out

## What a barrel makes of it: `oak` = how much it has pulled from the wood (0-1).
static func aged(flavor: Dictionary, oak: float, harsh: bool = false, musty: bool = false) -> Dictionary:
	var out := {}
	for k in flavor:
		out[k] = float(flavor[k]) * (1.0 - OAK_SOFTENS * oak)
	for k in OAK_ADDS:
		out[k] = float(out.get(k, 0.0)) + float(OAK_ADDS[k]) * oak
	if harsh:
		out["wood"] += PLANK
	if musty:
		out["musty"] = float(out.get("musty", 0.0)) + MUSTY
	for k in out:
		out[k] = clampf(out[k], 0.0, 1.0)
	return out

## Several together, each by its share of the volume: 60% of a rye at Spicy 6 with 40% of a corn
## at Spicy 1 is Spicy 4. `parts` = [{ flavor, quarts }].
static func mix(parts: Array) -> Dictionary:
	var total := 0.0
	for p in parts:
		total += float(p.quarts)
	var out := {}
	for p in parts:
		for k in p.flavor:
			out[k] = float(out.get(k, 0.0)) + float(p.flavor[k]) * float(p.quarts) / maxf(total, 1.0)
	return out

## How many good flavors a drinker can pick out.
static func notes_in(flavor: Dictionary) -> int:
	return flavor.keys().filter(func(k): return not (k in FAULTS) and float(flavor[k]) >= FAINT - 0.001).size()
