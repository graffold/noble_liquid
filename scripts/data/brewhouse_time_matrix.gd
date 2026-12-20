# brewhouse_time_matrix.gd
# Per-batch brew-day durations (game minutes) from Daniel's PDF #7
# Brewhouse YAML Matrix.
#
# A 2-vessel 5 BBL brewhouse is calibrated so two batches plus real CIP
# take ~10 game hours:
#   Grain handling 20m, Mash 30–45m, Lauter 60–75m, Heat to boil 15m,
#   Boil 60m, Whirlpool 15m, KO 30–45m  →  230–275 min per batch.
# Caustic CIP 30m + PAA sanitize 15m tick on the world clock.
class_name BrewhouseTimeMatrix

const CAUSTIC_CIP_MIN: float = 30.0
const PAA_SANITIZE_MIN: float = 15.0
const CIP_CYCLE_MIN: float = CAUSTIC_CIP_MIN + PAA_SANITIZE_MIN

## Mid-point step minutes for each brewhouse size. Mash is mash-in + rest.
## Totals sit near the PDF averages: 5 BBL ~4.5 h, 15 ~320m, 50 ~480m,
## 100 ~420m, 250 ~365m. 30 BBL interpolates 15 and 50.
const STEPS := {
	5: {
		"grain": 20.0, "mash_in": 15.0, "mash_rest": 30.0, "lauter": 72.0,
		"heat": 15.0, "boil": 60.0, "whirlpool": 15.0, "ko": 42.0,
	},
	15: {
		"grain": 24.0, "mash_in": 18.0, "mash_rest": 36.0, "lauter": 86.0,
		"heat": 18.0, "boil": 70.0, "whirlpool": 18.0, "ko": 50.0,
	},
	30: {
		"grain": 28.0, "mash_in": 22.0, "mash_rest": 44.0, "lauter": 108.0,
		"heat": 22.0, "boil": 80.0, "whirlpool": 22.0, "ko": 62.0,
	},
	50: {
		"grain": 32.0, "mash_in": 26.0, "mash_rest": 52.0, "lauter": 130.0,
		"heat": 26.0, "boil": 90.0, "whirlpool": 26.0, "ko": 98.0,
	},
	100: {
		"grain": 28.0, "mash_in": 22.0, "mash_rest": 46.0, "lauter": 112.0,
		"heat": 22.0, "boil": 80.0, "whirlpool": 22.0, "ko": 88.0,
	},
	250: {
		"grain": 24.0, "mash_in": 20.0, "mash_rest": 40.0, "lauter": 96.0,
		"heat": 20.0, "boil": 70.0, "whirlpool": 20.0, "ko": 75.0,
	},
}

static func for_size(size_bbl: int) -> Dictionary:
	if STEPS.has(size_bbl):
		return STEPS[size_bbl]
	# Nearest known size.
	var best: int = 5
	var best_d: int = 9999
	for k in STEPS.keys():
		var d: int = absi(int(k) - size_bbl)
		if d < best_d:
			best_d = d
			best = int(k)
	return STEPS[best]

static func step_minutes(size_bbl: int, step_key: String) -> float:
	return float(for_size(size_bbl).get(step_key, 0.0))

static func mash_minutes(size_bbl: int) -> float:
	var s: Dictionary = for_size(size_bbl)
	return float(s["mash_in"]) + float(s["mash_rest"])

static func batch_minutes(size_bbl: int) -> float:
	var s: Dictionary = for_size(size_bbl)
	var total := 0.0
	for k in s.keys():
		total += float(s[k])
	return total

## Two batches on a 2-vessel rig, with one CIP cycle between them.
static func two_batch_day_minutes(size_bbl: int = 5) -> float:
	return batch_minutes(size_bbl) * 2.0 + CIP_CYCLE_MIN

## BrewStep index → matrix key. Timed steps (mash rest, boil, whirlpool)
## still have entries so the HUD / CIP clock can read a duration.
static func key_for_brew_step(step: int) -> String:
	match step:
		0: return "grain"
		1: return "mash_in"
		2: return "mash_rest"
		3: return "lauter"
		4: return "heat"
		5: return "boil"
		6: return "whirlpool"
		7: return "ko"
	return ""
