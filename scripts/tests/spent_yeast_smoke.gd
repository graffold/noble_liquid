# spent_yeast_smoke.gd — spent yeast as farm fertilizer (user 11-30: "uses
# wasted yeast can be used as fertilizer, write that in the game").
# Checks: the item exists; working it into a tilled empty cell costs ONE bucket
# (no money) and fails without one; only before planting; it gives +15% yield
# (less than Bulk Bloom's +30%, more than nothing); the fermentor's waste-out
# popup offers "Bucket it for the farm".
# Run:  Godot --headless --path . -s res://scripts/tests/spent_yeast_smoke.gd
extends SceneTree

var fail := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, msg: String) -> void:
	print("[SPENTYEAST] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

func _ready_cell(fs, i: int) -> void:
	var c: Dictionary = fs.cells[i]
	c.tilled = true
	c.state = FarmPlot.PlotState.EMPTY
	c.amendment = FarmPlot.Fertilizer.NONE
	c.grow_fert = FarmPlot.Fertilizer.NONE
	c.water_penalty = 0.0
	c.rotation_mult = 1.0

func _ripe_yield(fs, i: int) -> float:
	var c: Dictionary = fs.cells[i]
	c.crop_type = FarmPlot.CropType.BARLEY
	c.state = FarmPlot.PlotState.HARVESTABLE
	return fs.harvest(i)

func _run() -> void:
	var fs = root.get_node("/root/FarmState")
	var ci = root.get_node("/root/CraftingInventory")
	var em = root.get_node_or_null("/root/EconomyManager")
	seed(7)
	var names: Array = CraftingDatabase.all_items().map(func(it): return String(it.inventory_var))
	_check(names.has("spent_yeast"), "Spent Yeast (bucket) is an item")
	_check(FarmPlot.fertilizer_name(FarmPlot.Fertilizer.SPENT_YEAST) == "Spent Yeast", "it's a fertilizer type")
	_check(fs.cells.size() >= 3, "the farm has cells to test on")

	ci.remove("spent_yeast", ci.get_count("spent_yeast"))
	_ready_cell(fs, 0)
	_check(not fs.apply_fertilizer(0, FarmPlot.Fertilizer.SPENT_YEAST), "no bucket, no spent yeast")
	ci.add("spent_yeast", 2)
	var cash0: float = float(em.money) if em and "money" in em else 0.0
	_check(fs.apply_fertilizer(0, FarmPlot.Fertilizer.SPENT_YEAST), "worked a bucket into a tilled, empty cell")
	_check(ci.get_count("spent_yeast") == 1, "it used exactly one bucket")
	if em and "money" in em:
		_check(is_equal_approx(float(em.money), cash0), "and cost no money")
	_check(int(fs.cells[0].amendment) == FarmPlot.Fertilizer.SPENT_YEAST, "the cell's amendment is Spent Yeast")
	_check(not fs.apply_fertilizer(0, FarmPlot.Fertilizer.SPENT_YEAST), "one amendment per cell")
	fs.cells[1].state = FarmPlot.PlotState.GROWING
	fs.cells[1].tilled = true
	fs.cells[1].amendment = FarmPlot.Fertilizer.NONE
	_check(not fs.apply_fertilizer(1, FarmPlot.Fertilizer.SPENT_YEAST) and ci.get_count("spent_yeast") == 1, "only before planting (a growing cell refuses, bucket kept)")

	# yield: none < spent yeast < bulk bloom
	_ready_cell(fs, 1)
	_ready_cell(fs, 2)
	fs.cells[2].amendment = FarmPlot.Fertilizer.BULK_BLOOM
	var skill_free := true
	var y_yeast := _ripe_yield(fs, 0)
	var y_none := _ripe_yield(fs, 1)
	var y_bulk := _ripe_yield(fs, 2)
	# skill-tree bonus rolls can add flat lbs; compare against the multiplier
	var base: float = FarmPlot.yield_for(FarmPlot.CropType.BARLEY)
	_check(y_yeast >= base * (1.0 + FarmPlot.SPENT_YEAST_YIELD_BOOST) - 0.01 and y_yeast > y_none - 0.01 and y_bulk >= y_yeast - 0.01,
			"yield: none %.0f ≤ spent yeast %.0f (+15%%) ≤ bulk bloom %.0f" % [y_none, y_yeast, y_bulk])

	# the fermentor waste-out offers the bucket
	var src: String = FileAccess.get_file_as_string("res://scripts/brewing/fermentor_interaction.gd")
	_check(src.contains("Bucket it for the farm") and src.contains("ci.add(FarmPlot.SPENT_YEAST_ITEM, 1)"),
			"wasting out a fermentor's yeast offers 'Bucket it for the farm' (+1 bucket)")

	ci.remove("spent_yeast", ci.get_count("spent_yeast"))
	print("[SPENTYEAST] %s (%d failures)" % ["PASS" if fail == 0 else "FAILED", fail])
	quit(1 if fail else 0)
