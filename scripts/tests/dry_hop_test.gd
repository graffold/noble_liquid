# dry_hop_test.gd — headless self-test for weighed dry-hop lots: the scale records
# hops + sources (nothing leaves stock), the FV pulls them from the exact sources.
# Run: godot --headless --path <project> --script scripts/tests/dry_hop_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _run() -> void:
	var inv = root.get_node("IngredientInventory")
	var wb = root.get_node("WeighedBatches")
	inv.bought_hop_bands = {}
	wb.dry_hop_lots = {}
	inv.add_bought_hops("citra_oz", 64.0, 4)     # 4 lb Lupulin Reserve 4★ Citra
	var cit_plain0: float = inv.citra_oz

	print("— the scale records a lot, nothing leaves stock —")
	var host := Node.new()
	root.add_child(host)
	current_scene = host
	var wm = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
	host.add_child(wm)
	await process_frame
	wm._weigh_mode = 1            # WeighMode.DRY_HOP
	wm._dry_lines.clear()
	wm._current_hop_name = "Citra"
	wm._current_inventory_var = "citra_oz"
	wm._current_source = "supplier"
	wm._current_form = "pellet"
	wm._current_star = 4
	wm._consume_from_inventory(32.0)
	wm._consume_from_inventory(16.0)            # same hop + source merges
	wm._current_source = "purchased"
	wm._current_star = 0
	wm._consume_from_inventory(16.0)            # 1 lb Greenbine Citra
	_check(wm._dry_lines.size() == 2, "two lines: Lupulin Citra + Greenbine Citra")
	_check(is_equal_approx(float(wm._dry_lines[0]["oz"]), 48.0), "Lupulin line merged to 48 oz")
	_check(is_equal_approx(float(inv.bought_hop_band("citra_oz").get("4", 0.0)), 64.0), "Lupulin stock untouched at the scale")
	_check(is_equal_approx(inv.citra_oz, cit_plain0), "Greenbine stock untouched at the scale")
	var q: float = wm.weighed_hop_quality()
	_check(q > 70.0 and q < 80.0, "lot grade blends 4★ + 3★ (%.1f)" % q)
	wb.add_dry_hop_lot("Haze Craze", { "lines": wm._dry_lines.duplicate(true), "accuracy": 0.95,
		"hop_quality": q, "hop_age_months": wm.weighed_hop_age(), "homegrown": false, "total_oz": 64.0 })
	wm.queue_free()

	print("— lots saved + listed —")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(wb.get_save_data()))
	wb.dry_hop_lots = {}
	wb.load_save_data(saved)
	_check(wb.dry_hop_lots_for("Haze Craze").size() == 1, "dry-hop lot survives save")

	print("— the FV pulls the exact sources —")
	var lot: Dictionary = wb.take_dry_hop_lot("Haze Craze", 0)
	_check(wb.dry_hop_lots_for("Haze Craze").is_empty(), "lot used up")
	var taken := 0.0
	for l in lot["lines"]:
		taken += inv.take_hop_source(str(l["var"]), str(l["kind"]), str(l["form"]), int(l["star"]), float(l["oz"]))
	_check(is_equal_approx(taken, 64.0), "64 oz pulled")
	_check(is_equal_approx(float(inv.bought_hop_band("citra_oz").get("4", 0.0)), 16.0), "48 oz out of Lupulin stock")
	_check(is_equal_approx(inv.citra_oz, cit_plain0 - 16.0), "16 oz out of Greenbine stock")
	var short: float = inv.take_hop_source("citra_oz", "supplier", "pellet", 4, 40.0)
	_check(is_equal_approx(short, 16.0), "short source gives only what's there (16 of 40 oz)")

	print("— dry-hop grade blends into the batch, by oz —")
	var t = load("res://scripts/brewing/fermentor_tank.gd").new()
	t.total_hop_oz = 16.0                       # 1 lb of boil hops, 3★, 5 months
	t.batch_data = { "hop_quality": 60.0 }
	t.hop_age_months = 5
	t.note_dry_hop_grade(48.0, 80.0, 1, true)   # 3 lb of fresh 4★ dry hops
	_check(is_equal_approx(float(t.batch_data["hop_quality"]), 75.0), "grade 60×16 + 80×48 → 75")
	_check(t.hop_age_months == 2, "crop age blends to 2 months")
	_check(t.used_homegrown_hops, "farm hops flag the homegrown bonus")
	t.free()

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
