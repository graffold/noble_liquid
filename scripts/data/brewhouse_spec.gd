# brewhouse_spec.gd
# Static data for every brewhouse size in Liquid Bliss.
# Grain capacities come from "5 Brewhouse size and time .pdf".
# Mill efficiencies come from "6 ingrainces.pdf" (updated list).
class_name BrewhouseSpec

class Spec:
	var size_bbl: int = 5
	var grain_min_lbs: int = 240
	var grain_max_lbs: int = 420
	var base_mill_type: String = "2-roller"
	var base_mill_efficiency: float = 0.70   # mid-point of 65–75 %

static var _specs: Dictionary = {}

static func _make(size: int, gmin: int, gmax: int, mill: String, eff: float) -> Spec:
	var s = Spec.new()
	s.size_bbl             = size
	s.grain_min_lbs        = gmin
	s.grain_max_lbs        = gmax
	s.base_mill_type       = mill
	s.base_mill_efficiency = eff
	return s

static func _build() -> void:
	# Grain capacities from "5 Brewhouse size and time .pdf"
	_specs[5]   = _make(5,   240,  420,  "2-roller", 0.70)  # 65–75 %
	_specs[15]  = _make(15,  720,  1260, "2-roller", 0.70)
	_specs[30]  = _make(30,  1440, 2520, "2-roller", 0.70)
	_specs[50]  = _make(50,  2400, 4200, "2-roller", 0.70)
	_specs[100] = _make(100, 4800, 8400, "4-roller", 0.77)  # 72–82 %
	_specs[250] = _make(250, 12000,21000,"6-roller", 0.80)  # 75–85 %

static func for_size(size_bbl: int) -> Spec:
	if _specs.is_empty():
		_build()
	return _specs.get(size_bbl, _specs[5])

## Every brewhouse size in the game, smallest to largest. Canonical list —
## reuse this instead of hardcoding (e.g. YeastPropModel's prop-tank catalog).
static func all_sizes() -> Array:
	return [5, 15, 30, 50, 100, 250]

## Mid-point mill efficiency for the updated mill list in "6 ingrainces.pdf".
## These are used to modify the OG / ABV live estimate and the est. beer-out.
static func mill_efficiency(mill_type: String) -> float:
	match mill_type:
		"2-roller":    return 0.70  # 65–75 %
		"4-roller":    return 0.77  # 72–82 %
		"6-roller":    return 0.80  # 75–85 %
		"wet mill":    return 0.85  # 80–90 %
	return 0.70
