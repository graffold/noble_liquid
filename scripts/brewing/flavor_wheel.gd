# flavor_wheel.gd — what a flavoring tastes like, on nine spokes everyone can picture.
#
# Most flavorings are one FlavorDatabase note (lime is all lime), which makes a poor spider chart.
# The wheel spreads each note over the tastes in it, so lime is citrus, tart and a little cool, and
# two flavors can be laid over each other. For looking at only: the score still reads the notes.
class_name FlavorWheel

## Clockwise from the top. Neighbors taste alike.
const SPOKES := ["citrus", "cool", "spicy", "floral", "creamy", "tropical", "sweet", "fruity", "tart"]

## Note → its tastes, 0-1.
const TASTES := {
	"lime": {"citrus": 0.8, "tart": 0.8, "cool": 0.3},
	"lemon": {"citrus": 0.9, "tart": 0.7, "sweet": 0.1},
	"orange": {"citrus": 0.8, "sweet": 0.6, "fruity": 0.3, "tart": 0.3},
	"citrus": {"citrus": 0.9, "tart": 0.5, "floral": 0.2, "sweet": 0.1},
	"stonefruit": {"fruity": 0.8, "sweet": 0.6, "floral": 0.3, "tart": 0.2},
	"berry": {"fruity": 0.9, "tart": 0.5, "sweet": 0.4},
	"strawberry": {"fruity": 0.8, "sweet": 0.7, "floral": 0.2, "tart": 0.2},
	"fruit": {"fruity": 0.8, "sweet": 0.5, "tart": 0.2},
	"dark_fruit": {"fruity": 0.7, "sweet": 0.7, "spicy": 0.2},
	"raisin": {"sweet": 0.9, "fruity": 0.5, "spicy": 0.2},
	"red_wine": {"fruity": 0.7, "tart": 0.5, "floral": 0.2, "spicy": 0.2},
	"mango": {"tropical": 0.9, "sweet": 0.7, "fruity": 0.4, "creamy": 0.2},
	"pineapple": {"tropical": 0.8, "sweet": 0.6, "fruity": 0.4, "tart": 0.5, "citrus": 0.2},
	"tropical": {"tropical": 0.9, "tart": 0.5, "sweet": 0.4, "fruity": 0.4, "floral": 0.3},
	"banana": {"tropical": 0.6, "sweet": 0.7, "creamy": 0.6},
	"melon": {"sweet": 0.5, "cool": 0.6, "fruity": 0.6},
	"green_apple": {"tart": 0.8, "fruity": 0.6, "cool": 0.3, "sweet": 0.2},
	"white_grape": {"fruity": 0.6, "sweet": 0.5, "floral": 0.4, "tart": 0.3},
	"coconut": {"creamy": 0.8, "tropical": 0.7, "sweet": 0.4},
	"spicy": {"spicy": 1.0, "citrus": 0.2, "cool": 0.1},
	"mint": {"cool": 1.0, "spicy": 0.3, "sweet": 0.1},
	"creamy": {"creamy": 0.9, "sweet": 0.7},
	"floral": {"floral": 1.0, "sweet": 0.2},
}

## Notes (note → how much, adding up to about 1) → { spoke: 0-1 }.
static func of(notes: Dictionary) -> Dictionary:
	var out := {}
	for s in SPOKES:
		out[s] = 0.0
	for n in notes:
		var tastes: Dictionary = TASTES.get(str(n), TASTES["fruit"])
		for s in tastes:
			out[s] += float(tastes[s]) * float(notes[n])
	return out
