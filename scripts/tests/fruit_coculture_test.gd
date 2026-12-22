# fruit_coculture_test.gd
# Self-checking test for fruit co-cultivation in the Breeding House: trees and
# bushes give their flavor boost at different times. Run headless from the
# project folder:
#   godot --headless --script scripts/tests/fruit_coculture_test.gd
#
# Every check prints PASS or FAIL. "It worked" = the final line reads ALL PASS.
extends SceneTree

var _passed := 0
var _failed := 0


## A stand-in for the GreenhouseState autoload: beds with a fixed stage.
class FakeGreenhouse:
	extends RefCounted
	var BED_COUNT := 6
	var beds: Array = []   # [{fruit, growth, ripe, last}]

	func add(fruit: String, growth: float, ripe := false, last := -1) -> void:
		beds.append({"fruit": fruit, "growth": growth, "ripe": ripe, "last": last})

	func bed(i: int) -> Dictionary:
		return beds[i] if i < beds.size() else {}

	func is_empty(i: int) -> bool:
		return i >= beds.size()

	func fruit_of(i: int) -> String:
		return String(bed(i).get("fruit", ""))

	func growth(i: int) -> float:
		return float(bed(i).get("growth", 0.0))

	func is_ripe(i: int) -> bool:
		return bool(bed(i).get("ripe", false))


const AXES := {"citrus": 6.0, "tropical": 6.0, "berry_stonefruit": 6.0, "floral": 3.0,
		"herbal_spicy": 3.0, "pine_resin": 2.0, "dank": 2.0}


func _init() -> void:
	print("\n=== FRUIT CO-CULTIVATION — SELF TEST ===\n")

	print("— Who is a tree, who is a bush —")
	_check_eq("orange is a tree", FruitCoculture.habit_of("orange"), "tree")
	_check_eq("mango is a tree", FruitCoculture.habit_of("mango"), "tree")
	_check_eq("blueberry is a bush", FruitCoculture.habit_of("blueberry"), "bush")
	_check_eq("blackberry is a bush", FruitCoculture.habit_of("blackberry"), "bush")
	_check_eq("strawberry (low plant) acts like a bush", FruitCoculture.habit_of("strawberry"), "bush")

	print("\n— Most and least —")
	_check_eq("tree peaks in full bloom", FruitCoculture.stage_word("orange", FruitCoculture.peak_stage("orange")), "full bloom")
	_check_eq("tree is weakest as a sapling", FruitCoculture.low_stage("orange"), "sprout")
	_check_eq("bush is weakest once ripe", FruitCoculture.low_stage("blueberry"), "ripe")
	_check_true("bush peaks before any fruit shows",
			FruitCoculture.peak_stage("blueberry") in ["sprout", "young", "growing"])
	for st in ["sprout", "young", "fruiting", "ripe"]:
		_check_gt("tree: full bloom > %s" % st, FruitCoculture.strength_for("orange", "growing"),
				FruitCoculture.strength_for("orange", st))
	for st in ["fruiting", "ripe"]:
		_check_gt("bush: no fruit yet (young) > %s" % st, FruitCoculture.strength_for("blueberry", "young"),
				FruitCoculture.strength_for("blueberry", st))
		_check_gt("bush: flowering, no fruit yet > %s" % st, FruitCoculture.strength_for("blueberry", "growing"),
				FruitCoculture.strength_for("blueberry", st))
	_check_gt("they really differ: ripe tree beats ripe bush", FruitCoculture.strength_for("orange", "ripe"),
			FruitCoculture.strength_for("blueberry", "ripe"))
	_check_gt("they really differ: young bush beats young tree", FruitCoculture.strength_for("blueberry", "young"),
			FruitCoculture.strength_for("orange", "young"))

	print("\n— The boost lands on the spider —")
	var bloom := FruitCoculture.apply_boosts(AXES, [{"fruit": "orange", "stage": "growing", "strength": 1.0}])
	_check_near("orange in full bloom: citrus 6.0 → 8.5", float(bloom["axes"]["citrus"]), 8.5)
	_check_near("boost band = +2.5 citrus (the highest boost)", float(bloom["boosts"].get("citrus", 0.0)), 2.5)
	_check_near("a sapling orange adds a tenth of that", float(FruitCoculture.apply_boosts(AXES,
			[{"fruit": "orange", "stage": "sprout", "strength": FruitCoculture.strength_for("orange", "sprout")}])
			["boosts"]["citrus"]), 0.25)
	var two := FruitCoculture.apply_boosts(AXES, [{"fruit": "orange", "stage": "growing", "strength": 1.0},
			{"fruit": "lemon", "stage": "growing", "strength": 1.0}])
	_check_near("two citrus trees in bloom still top out at +2.5", float(two["boosts"]["citrus"]), 2.5)
	var high := FruitCoculture.apply_boosts({"citrus": 9.0}, ["orange"])
	_check_near("never past 10 on the spider", float(high["axes"]["citrus"]), 10.0)
	_check_true("note says full bloom", String(bloom["notes"][0]).contains("full bloom"))
	var s_sap := FruitCoculture.strength_for("orange", "sprout")
	var sapling := FruitCoculture.apply_boosts(AXES, [{"fruit": "orange", "stage": "sprout", "strength": s_sap}])
	_check_gt("full bloom adds more than a sapling", float(bloom["boosts"]["citrus"]),
			float(sapling["boosts"].get("citrus", 0.0)))
	var ripe_bush := FruitCoculture.apply_boosts(AXES, [{"fruit": "blueberry", "stage": "ripe",
			"strength": FruitCoculture.strength_for("blueberry", "ripe")}])
	var leafy_bush := FruitCoculture.apply_boosts(AXES, [{"fruit": "blueberry", "stage": "young",
			"strength": FruitCoculture.strength_for("blueberry", "young")}])
	_check_gt("leafy blueberry adds more than ripe blueberry", float(leafy_bush["boosts"]["berry_stonefruit"]),
			float(ripe_bush["boosts"].get("berry_stonefruit", 0.0)))
	var legacy := FruitCoculture.apply_boosts(AXES, ["orange"])
	_check_eq("a bare fruit key gives the full +2.5", String(legacy["notes"][0]),
			"+2.5 Citrus (Orange Tree in Breeding House)")
	var none := FruitCoculture.apply_boosts(AXES, ["apple"])
	_check_true("a fruit with no hop spoke adds nothing", (none["boosts"] as Dictionary).is_empty())

	print("\n— Reading the greenhouse beds —")
	var gh := FakeGreenhouse.new()
	gh.add("orange", 0.05)               # sapling
	gh.add("orange", 0.6)                # full bloom — the stronger orange bed wins
	gh.add("blueberry", 1.0, true)       # ripe
	var plants := FruitCoculture.growing_plants(gh)
	_check_eq("one entry per fruit", plants.size(), 2)
	_check_eq("strongest orange bed counts", String(plants[0]["stage"]), "growing")
	_check_eq("blueberry read as ripe", String(plants[1]["stage"]), "ripe")
	var regrow := FakeGreenhouse.new()
	regrow.add("orange", 0.3, false, 4)  # cropped once, blooming again
	_check_eq("a cropped tree blooms again", String(FruitCoculture.growing_plants(regrow)[0]["stage"]), "growing")

	print("\n— Saved with the seedling —")
	var cv := Cultivar.new()
	cv.boost_axes = {"citrus": 2.5}
	cv.boost_notes = ["+2.5 Citrus (Orange Tree, full bloom, in Breeding House)"]
	var back := Cultivar.from_dict(cv.to_dict())
	_check_near("boost_axes survives save/load", float(back.boost_axes.get("citrus", 0.0)), 2.5)

	print("\n%s  (%d passed, %d failed)" % ["ALL PASS" if _failed == 0 else "SOME FAILED", _passed, _failed])
	quit(1 if _failed > 0 else 0)


func _ok(name: String, ok: bool, detail: String) -> void:
	if ok:
		_passed += 1
		print("  PASS  %s" % name)
	else:
		_failed += 1
		print("  FAIL  %s  — %s" % [name, detail])


func _check_eq(name: String, got, want) -> void:
	_ok(name, got == want, "expected %s, got %s" % [str(want), str(got)])


func _check_true(name: String, v: bool) -> void:
	_ok(name, v, "was false")


func _check_gt(name: String, a: float, b: float) -> void:
	_ok(name, a > b, "%.3f is not > %.3f" % [a, b])


func _check_near(name: String, got: float, want: float) -> void:
	_ok(name, absf(got - want) < 0.01, "expected %.3f, got %.3f" % [want, got])
