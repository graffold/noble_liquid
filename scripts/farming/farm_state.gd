# farm_state.gd — Autoload singleton. Register as "FarmState".
#
# Owns the farm as a GRID of 3×3ft cells (≈28px). Grows crops on every
# day-change in any scene. The FarmGrid view node in outside.tscn renders the
# grid and forwards player actions here; this file is the live sim + save state.
#
# Cell lifecycle: untilled → (plow) tilled → (plant) growing → harvest → untilled.
# Hops need a trellis built on a tilled cell, take a hop variety, and are
# perennial (regrow free after the first harvest).
#
# Harvest output is RAW: ground crops bank raw grain (must be malted at the malt
# house before brewing); hops bank WET cones by variety (must be pelletized, or
# wet-hopped in season). Nothing here goes straight into a brewable malt/pellet.
extends Node

signal cells_changed
signal cell_harvestable(index: int)

const CELL_PX: float = 50.0    # 3 ft at the building scale (54.7 px/m) — one farm tile (was 28 px, half scale)
const STARTER_COLS: int = 10   # the pre-converted starter patch (10×7 = 70 tiles, fits x 100..600 clear of the malt house)
const STARTER_ROWS: int = 7

## World-grid origin (top-left of cell (0,0)) — MUST match the World/Farm/FarmGrid
## node's WORLD position (Farm node is offset +200 south, FarmGrid local (100,560)).
## Tiles live on this 50 px grid; the player converts ANY tile that isn't under a
## building or taproom seating.
const ORIGIN := Vector2(100, 760)

# Free-placed farmland: cells is an APPEND-ONLY array (indices never shuffle, so
# existing consumers keep using int indices). Each cell carries its world grid
# (col,row). `_index_by_cell` maps (col,row) → array index for O(1) lookup.
var cells: Array = []
var _index_by_cell: Dictionary = {}

# ─── Farm Supply stock (user 12-11: "where do I buy seeds?") ─────────────────
# Seed bags + fertilizer bags bought on the brewer's computer (Supplies tab →
# Farm Supply) and kept in the barn. Planting / feeding uses a bag from stock
# first; with none on hand it still buys one on the spot at the same price.
# Keys are the CropType / Fertilizer ints as strings (JSON-safe in saves).
const STARTER_SEEDS := {
	FarmPlot.CropType.BARLEY: 6, FarmPlot.CropType.WHEAT: 2, FarmPlot.CropType.HOPS: 4,
}
const STARTER_FERT := { FarmPlot.Fertilizer.BULK_BLOOM: 2, FarmPlot.Fertilizer.QUICK_GROW: 2 }
var seed_stock: Dictionary = {}
var fert_stock: Dictionary = {}

func seeds_on_hand(crop: int) -> int:
	return int(seed_stock.get(str(crop), 0))

func fert_on_hand(fert: int) -> int:
	return int(fert_stock.get(str(fert), 0))

## Buy `n` bags of seed (or hop rhizomes). Returns "" on success.
func buy_seed(crop: int, n: int = 1) -> String:
	var cost: float = FarmPlot.seed_cost_for(crop) * n
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and not em.spend_money(cost):
		return "Not enough money ($%d)." % int(cost)
	seed_stock[str(crop)] = seeds_on_hand(crop) + n
	cells_changed.emit()
	return ""

## Buy `n` bags of a bought fertilizer. Returns "" on success.
func buy_fert(fert: int, n: int = 1) -> String:
	var cost: float = float(FarmPlot.FERT_COST.get(fert, 0.0)) * n
	if cost <= 0.0:
		return "That one isn't sold."
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and not em.spend_money(cost):
		return "Not enough money ($%d)." % int(cost)
	fert_stock[str(fert)] = fert_on_hand(fert) + n
	cells_changed.emit()
	return ""

func _give_starter_supplies() -> void:
	for c in STARTER_SEEDS:
		seed_stock[str(c)] = int(STARTER_SEEDS[c])
	for f in STARTER_FERT:
		fert_stock[str(f)] = int(STARTER_FERT[f])

# ─── Skill Tree Bonuses (FarmingBarley / FarmingHops) ─────────────────────
# Same pattern as canning_run.gd's Packaging wiring. FarmingBarley covers
# every ground crop (barley, wheat, rye, oats, corn) — the data only defines
# one grain-farming tree, not one per grain.
func _farm_tree_for(crop_type: int) -> String:
	return "FarmingHops" if crop_type == FarmPlot.CropType.HOPS else "FarmingBarley"

func _skill_percent(tree_key: String, branch_name: String) -> float:
	return SkillTreeDatabase.max_effect(tree_key, branch_name, "percent", SkillTreeProgress.unlocked)

## Rolls a tree's QUALITY branch chance. Returns true on a proc.
func _roll_quality(tree_key: String) -> bool:
	var chance: float = _skill_percent(tree_key, "QUALITY") / 100.0
	return chance > 0.0 and randf() < chance

## FarmingBarley/FarmingHops Efficiency branch is flavor-text, not a percent
## (tier1 = "1 extra day before wilt" ... tier4 = "never needs rewatering").
## Returns how many missed-watering days are forgiven before water_penalty
## starts accruing, from whichever tier is unlocked (a big number at tier4).
func _watering_grace_days(crop_type: int) -> int:
	var tree_key: String = _farm_tree_for(crop_type)
	var max_tier: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == "EFFICIENCY" and SkillTreeProgress.unlocked.has(n["id"]):
			max_tier = max(max_tier, int(n.get("tier", 0)))
	if max_tier >= 4:
		return 9999   # "never needs rewatering once planted"
	return max_tier   # 0, 1, 2 or 3 extra grace days


func _ready() -> void:
	if cells.is_empty():
		_init_cells()
	if seed_stock.is_empty() and fert_stock.is_empty():
		_give_starter_supplies()
	var tm = get_node_or_null("/root/TimeManager")
	if tm and not tm.day_changed.is_connected(_on_day_changed):
		tm.day_changed.connect(_on_day_changed)

func _init_cells() -> void:
	cells.clear()
	_index_by_cell.clear()
	for r in range(STARTER_ROWS):
		for c in range(STARTER_COLS):
			_add_tile(c, r)

## Append a tile at grid (col,row) if not already present; returns its index.
func _add_tile(col: int, row: int) -> int:
	var key := Vector2i(col, row)
	if _index_by_cell.has(key):
		return int(_index_by_cell[key])
	var idx := cells.size()
	cells.append(_new_cell(idx, col, row))
	_index_by_cell[key] = idx
	return idx

## Convert a ground tile into farmland. Returns true if a NEW tile was created.
## Caller (watershed_editor) is responsible for the building/seating block check.
func convert(col: int, row: int) -> bool:
	if _index_by_cell.has(Vector2i(col, row)):
		return false
	_add_tile(col, row)
	cells_changed.emit()
	return true

func has_tile(col: int, row: int) -> bool:
	return _index_by_cell.has(Vector2i(col, row))

func index_at(col: int, row: int) -> int:
	return int(_index_by_cell.get(Vector2i(col, row), -1))

## World grid cell containing a world position.
func cell_at_world(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x - ORIGIN.x) / CELL_PX), floori((p.y - ORIGIN.y) / CELL_PX))

## World-space rect of a tile (by its array index).
func tile_world_rect(index: int) -> Rect2:
	if index < 0 or index >= cells.size():
		return Rect2()
	var c: Dictionary = cells[index]
	return Rect2(ORIGIN + Vector2(int(c.col), int(c.row)) * CELL_PX, Vector2(CELL_PX, CELL_PX))

func _new_cell(id: int, col: int, row: int) -> Dictionary:
	return {
		"id":            id,
		"col":           col,
		"row":           row,
		"tilled":        false,
		"has_trellis":   false,
		"state":         FarmPlot.PlotState.EMPTY,
		"crop_type":     FarmPlot.CropType.NONE,
		"hop_variety":   "",
		"last_crop":     FarmPlot.CropType.NONE,
		"amendment":     FarmPlot.Fertilizer.NONE,   # pre-plant: Bulk Bloom / Premium Feed
		"grow_fert":     FarmPlot.Fertilizer.NONE,   # mid-grow: Quick-Grow
		"days_growing":  0,
		"watered_today": false,
		"water_penalty": 0.0,
		"rotation_mult": 1.0,
		"established":   false,
		"dry_days":      0,   # consecutive unwatered days — see _watering_grace_days
		"days_ripe":     0,   # days a HOP cell has sat HARVESTABLE — see HopHarvestSOP
	}

func cell_count() -> int:
	return cells.size()

func col_row(index: int) -> Vector2i:
	if index < 0 or index >= cells.size():
		return Vector2i.ZERO
	return Vector2i(int(cells[index].col), int(cells[index].row))

func _rebuild_index() -> void:
	_index_by_cell.clear()
	for i in range(cells.size()):
		_index_by_cell[Vector2i(int(cells[i].col), int(cells[i].row))] = i


# ─── Daily growth (any scene) ────────────────────────────────────────────────
func _on_day_changed(_day: int, _month: int, _year: int) -> void:
	var weather = get_node_or_null("/root/WeatherManager")
	var rained: bool = weather.auto_waters_today() if weather else false
	var penalty: float = weather.missed_water_penalty_per_day() if weather else 0.03
	for i in range(cells.size()):
		_tick_cell(i, rained, penalty)
	_try_auto_farm()
	cells_changed.emit()

func _tick_cell(index: int, rained: bool, penalty_per_day: float) -> void:
	var c: Dictionary = cells[index]
	if c.state == FarmPlot.PlotState.HARVESTABLE:
		# Ripe and waiting to be picked. Ground crops don't change on the
		# stalk, but a hop cone keeps developing — see HopHarvestSOP.
		if c.crop_type == FarmPlot.CropType.HOPS:
			c.days_ripe = int(c.get("days_ripe", 0)) + 1
		return
	if c.state != FarmPlot.PlotState.PLANTED and c.state != FarmPlot.PlotState.GROWING:
		return
	if not rained and not c.watered_today:
		c.dry_days = int(c.get("dry_days", 0)) + 1
		# FarmingBarley/FarmingHops Efficiency skill tree: a few grace days
		# (or, at the top tier, no limit at all) before a missed watering
		# actually costs anything.
		if c.dry_days > _watering_grace_days(c.crop_type):
			var pen: float = penalty_per_day
			if c.crop_type == FarmPlot.CropType.HOPS:
				pen *= FarmPlot.HOPS_THIRST_MULT
			# Downhill/low ground collects runoff → less thirst on a dry day.
			pen *= (1.0 - _downhill_moisture(index))
			c.water_penalty = clampf(c.water_penalty + pen, 0.0, 1.0 - FarmPlot.MIN_YIELD_FRACTION)
	else:
		c.dry_days = 0
	c.watered_today = rained
	c.days_growing += 1
	c.state = FarmPlot.PlotState.GROWING
	if c.days_growing >= _grow_days_needed(c):
		c.state = FarmPlot.PlotState.HARVESTABLE
		cell_harvestable.emit(index)

## World position of a plot's center (for the elevation lookup).
func _cell_world_pos(index: int) -> Vector2:
	var c: Dictionary = cells[index]
	return ORIGIN + Vector2((int(c.col) + 0.5) * CELL_PX, (int(c.row) + 0.5) * CELL_PX)

## Free moisture (0..1) this plot gets from sitting on low/downhill ground.
func _downhill_moisture(index: int) -> float:
	var ws = get_node_or_null("/root/WatershedManager")
	if ws == null or not ws.has_method("moisture_bonus_at"):
		return 0.0
	return ws.moisture_bonus_at(_cell_world_pos(index))

func _grow_days_needed(c: Dictionary) -> int:
	var base: int
	if c.crop_type == FarmPlot.CropType.HOPS and c.established:
		base = FarmPlot.regrow_days_for(c.crop_type)
	else:
		base = FarmPlot.grow_days_for(c.crop_type)
	# FarmingBarley/FarmingHops Speed skill tree: faster to plant & harvest,
	# stacking with the Quick-Grow fertilizer.
	var speed_pct: float = _skill_percent(_farm_tree_for(c.crop_type), "SPEED")
	var speedup: float = clampf(
		(FarmPlot.FERT_GROW_SPEEDUP if c.get("grow_fert", 0) == FarmPlot.Fertilizer.QUICK_GROW else 0.0)
		+ speed_pct / 100.0, 0.0, 0.9)
	if speedup > 0.0:
		return max(1, int(ceil(base * (1.0 - speedup))))
	return base


# ─── Player actions ──────────────────────────────────────────────────────────
func _is_winter() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.current_season == 0 if (tm and "current_season" in tm) else false

func _valid(index: int) -> bool:
	return index >= 0 and index < cells.size()

## Ground crops legal to plant in a tilled, trellis-free cell this season.
func plantable_crops() -> Array:
	if _is_winter():
		return [FarmPlot.CropType.WINTER_BARLEY]
	var out: Array = []
	for crop in FarmPlot.CROP_DATA.keys():
		if FarmPlot.is_ground_crop(crop) and not FarmPlot.is_winter_only(crop) and not FarmPlot.is_trellis_crop(crop):
			out.append(crop)
	return out

func can_plow(index: int) -> bool:
	if not _valid(index): return false
	var c: Dictionary = cells[index]
	return not c.tilled and c.state == FarmPlot.PlotState.EMPTY

func plow(index: int) -> bool:
	if not can_plow(index):
		return false
	cells[index].tilled = true
	cells_changed.emit()
	return true

func can_build_trellis(index: int) -> bool:
	if not _valid(index): return false
	var c: Dictionary = cells[index]
	return c.tilled and not c.has_trellis and c.state == FarmPlot.PlotState.EMPTY

func build_trellis(index: int) -> bool:
	if not can_build_trellis(index):
		return false
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("spend_money") and not em.spend_money(FarmPlot.TRELLIS_COST):
		return false
	cells[index].has_trellis = true
	cells_changed.emit()
	return true

## Plant a ground crop, or hops on a trellis cell (variety = HopDatabase display).
func plant(index: int, crop: int, hop_variety: String = "") -> bool:
	if not _valid(index):
		return false
	var c: Dictionary = cells[index]
	if not c.tilled or c.state != FarmPlot.PlotState.EMPTY:
		return false
	if FarmPlot.is_trellis_crop(crop):
		if not c.has_trellis or hop_variety == "":
			return false
	else:
		if c.has_trellis or not (crop in plantable_crops()):
			return false
	# Cost split: a cultivar YOU bred is propagated from your own rhizome stock
	# (you never buy a hop you created). Commercial landraces are protected
	# varieties — you keep buying those from the supplier.
	var ns_node = get_node_or_null("/root/NurseryState")
	var is_bred: bool = FarmPlot.is_trellis_crop(crop) and ns_node != null and ns_node.is_bred_key(hop_variety)
	if is_bred:
		if not ns_node.spend_rhizome(hop_variety):
			return false   # out of rhizomes — grow & harvest more to propagate
	elif seeds_on_hand(crop) > 0:
		seed_stock[str(crop)] = seeds_on_hand(crop) - 1   # a bag from the barn
	else:
		var em = get_node_or_null("/root/EconomyManager")
		if em and em.has_method("spend_money") and not em.spend_money(FarmPlot.seed_cost_for(crop)):
			return false
	# Rotation applies to ground crops only.
	if FarmPlot.is_trellis_crop(crop):
		c.rotation_mult = 1.0
	elif c.last_crop == FarmPlot.CropType.NONE:
		c.rotation_mult = 1.0
	elif c.last_crop == crop:
		c.rotation_mult = 1.0 - FarmPlot.ROTATION_PENALTY
	else:
		c.rotation_mult = 1.0 + FarmPlot.ROTATION_BONUS
	c.crop_type     = crop
	c.hop_variety   = hop_variety if FarmPlot.is_trellis_crop(crop) else ""
	c.state         = FarmPlot.PlotState.PLANTED
	c.grow_fert     = FarmPlot.Fertilizer.NONE   # keep any pre-plant amendment; grow-fert starts empty
	c.days_growing  = 0
	c.watered_today = false
	c.water_penalty = 0.0
	c.established   = false
	cells_changed.emit()
	return true

## Apply a fertilizer. Timing is enforced by TYPE:
##  • Bulk Bloom / Premium Feed / Spent Yeast = a PRE-PLANT amendment (worked into the soil at
##    seed time) — only on a tilled, still-empty cell.
##  • Quick-Grow = a mid-grow feed — only on a planted/growing cell.
## Each slot holds one, so you can pre-amend AND later add Quick-Grow.
func apply_fertilizer(index: int, fert: int) -> bool:
	if not _valid(index):
		return false
	var c: Dictionary = cells[index]
	if fert == FarmPlot.Fertilizer.QUICK_GROW:
		if c.state != FarmPlot.PlotState.PLANTED and c.state != FarmPlot.PlotState.GROWING:
			return false
		if int(c.get("grow_fert", 0)) != FarmPlot.Fertilizer.NONE:
			return false
		if not _charge_fert(fert):
			return false
		c.grow_fert = fert
	elif fert == FarmPlot.Fertilizer.BULK_BLOOM or fert == FarmPlot.Fertilizer.PREMIUM_FEED or fert == FarmPlot.Fertilizer.SPENT_YEAST or fert == FarmPlot.Fertilizer.BAT_GUANO:
		if not (c.tilled and c.state == FarmPlot.PlotState.EMPTY):
			return false   # amendments go in BEFORE planting
		if int(c.get("amendment", 0)) != FarmPlot.Fertilizer.NONE:
			return false
		if not _charge_fert(fert):
			return false
		c.amendment = fert
	else:
		return false
	cells_changed.emit()
	return true

func _charge_fert(fert: int) -> bool:
	if fert == FarmPlot.Fertilizer.BAT_GUANO:
		var ci0 = get_node_or_null("/root/CraftingInventory")
		return ci0 != null and ci0.remove(FarmPlot.BAT_GUANO_ITEM, 1)
	if fert == FarmPlot.Fertilizer.SPENT_YEAST:
		# paid in buckets of spent yeast, not money
		var ci = get_node_or_null("/root/CraftingInventory")
		return ci != null and ci.remove(FarmPlot.SPENT_YEAST_ITEM, 1)
	if fert_on_hand(fert) > 0:
		fert_stock[str(fert)] = fert_on_hand(fert) - 1   # a bag from the barn
		return true
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.has_method("spend_money"):
		return true
	return em.spend_money(float(FarmPlot.FERT_COST.get(fert, 0.0)))

func water(index: int) -> void:
	if not _valid(index):
		return
	var c: Dictionary = cells[index]
	if (c.state == FarmPlot.PlotState.PLANTED or c.state == FarmPlot.PlotState.GROWING) and not c.watered_today:
		c.watered_today = true
		cells_changed.emit()

## Skim modes (moonshine, off the books — MoonshineState.off_books):
##   ""      log everything
##   "extra" log the field's USUAL yield, skim whatever came in above it (safe)
##   "pct5"  skim 5% off the top even when there's no extra (risky: an under-report)
const SKIM_PCT: float = 0.05
## Lbs skimmed off the books by the last harvest() (for the menus).
var last_skim_lbs: float = 0.0

func harvest(index: int, skim: String = "") -> float:
	last_skim_lbs = 0.0
	if not _valid(index):
		return 0.0
	var c: Dictionary = cells[index]
	if c.state != FarmPlot.PlotState.HARVESTABLE:
		return 0.0
	var base: float = FarmPlot.yield_for(c.crop_type)
	var fert_mult := 1.0
	match int(c.get("amendment", 0)):
		FarmPlot.Fertilizer.BULK_BLOOM:
			fert_mult = 1.0 + FarmPlot.FERT_YIELD_BOOST
		FarmPlot.Fertilizer.SPENT_YEAST:
			fert_mult = 1.0 + FarmPlot.SPENT_YEAST_YIELD_BOOST
		FarmPlot.Fertilizer.BAT_GUANO:
			fert_mult = 1.0 + FarmPlot.BAT_GUANO_YIELD_BOOST
	var water_mult: float = maxf(FarmPlot.MIN_YIELD_FRACTION, 1.0 - c.water_penalty)
	var amount: float = base * c.rotation_mult * fert_mult * water_mult

	# FarmingBarley Quantity skill tree: chance of +25 lbs bonus harvest
	# (ground crops only — hops get their own bonus below, in oz).
	if not FarmPlot.is_trellis_crop(c.crop_type):
		var _grain_qty_pct: float = _skill_percent("FarmingBarley", "QUANTITY")
		if _grain_qty_pct > 0.0 and randf() < _grain_qty_pct / 100.0:
			amount += 25.0
			print("[FarmState] FarmingBarley Quantity bonus: +25 lbs")

	var inv = get_node_or_null("/root/IngredientInventory")
	if inv:
		if FarmPlot.is_trellis_crop(c.crop_type):
			var key: String = String(c.hop_variety)
			var nsn = get_node_or_null("/root/NurseryState")
			var bred: bool = nsn != null and nsn.is_bred_key(key)
			# Wet cones bank by inventory_var for landraces, by cultivar id for
			# bred hops (wet_hops_oz is a plain dictionary, so ids work as keys).
			var hv: String = key if bred else FarmPlot.hop_inventory_var(key)
			if hv != "" and inv.has_method("add_wet_hops"):
				# Off-season / winter yield penalty (softened by hop-growing skill).
				var hop_def = nsn.resolve_hop(key) if nsn else HopDatabase.get_hop_by_display(key)
				var season_mult := HopDatabase.season_yield_mult(hop_def, _current_season(), _hop_skill_relief())
				var oz := amount * FarmPlot.inventory_mult_for(c.crop_type) * season_mult
				# FarmingHops Quantity skill tree: chance of +3 lbs bonus harvest.
				var _hop_qty_pct: float = _skill_percent("FarmingHops", "QUANTITY")
				if _hop_qty_pct > 0.0 and randf() < _hop_qty_pct / 100.0:
					oz += 3.0 * 16.0
					print("[FarmState] FarmingHops Quantity bonus: +3 lbs")
				var hq := _compute_hop_grow_quality(c)
				inv.add_wet_hops(hv, oz, hq)
				var hk = get_node_or_null("/root/HopKnowledge")
				if hk:
					hk.add_harvest_xp(hv, oz)      # you learn from working with hops
				# Your own cultivars throw rhizomes at every harvest — that's how
				# you build up stock to plant them widely. Landraces give none.
				if bred and nsn:
					var gained: int = NurseryState.rhizomes_from_harvest(hq)
					if gained > 0:
						nsn.add_rhizomes(key, gained)
						_announce_rhizomes(nsn.hop_label(key), gained)
				_announce_hop_harvest(nsn.hop_label(key) if nsn else key, oz, hq)
		else:
			var rk: String = FarmPlot.raw_key_for(c.crop_type)
			if rk != "" and inv.has_method("add_raw_grain"):
				var gq := _compute_grow_quality(c)     # uses CURRENT knowledge
				# Skimming: part of the pick goes off the books instead of into the logged harvest.
				var normal: float = FarmPlot.yield_for(c.crop_type)
				var skim_lbs := 0.0
				if skim == "extra":
					skim_lbs = maxf(amount - normal, 0.0)
				elif skim == "pct5":
					skim_lbs = amount * SKIM_PCT
				var msh = get_node_or_null("/root/MoonshineState")
				if msh == null:
					skim_lbs = 0.0
				if skim_lbs > 0.0:
					msh.add_off_books(rk, skim_lbs)
					# logging less than a field's normal yield is what a records check would catch
					msh.note_underreport(maxf(normal - (amount - skim_lbs), 0.0))
					last_skim_lbs = skim_lbs
					amount -= skim_lbs
				inv.add_raw_grain(rk, amount, gq)
				var fk = get_node_or_null("/root/FarmKnowledge")
				if fk:
					fk.add_harvest_xp(rk, amount)      # you learn FROM this harvest
				_announce_harvest(rk, amount, gq)

	if FarmPlot.is_trellis_crop(c.crop_type):
		# Perennial: regrows itself, keeps trellis + variety, no reseed.
		c.established   = true
		c.state         = FarmPlot.PlotState.PLANTED
		c.days_growing  = 0
		c.watered_today = false
		c.water_penalty = 0.0
		c.amendment     = FarmPlot.Fertilizer.NONE
		c.grow_fert     = FarmPlot.Fertilizer.NONE
		c.days_ripe     = 0
	else:
		# Ground crop: soil is spent — must be re-plowed before replanting.
		c.last_crop     = c.crop_type
		c.state         = FarmPlot.PlotState.EMPTY
		c.tilled        = false
		c.days_growing  = 0
		c.watered_today = false
		c.water_penalty = 0.0
		c.rotation_mult = 1.0
		c.amendment     = FarmPlot.Fertilizer.NONE
		c.grow_fert     = FarmPlot.Fertilizer.NONE
		c.crop_type     = FarmPlot.CropType.NONE
		c.days_ripe     = 0
	cells_changed.emit()
	return amount


# ─── Employee automation (the Planner's "farm" focus) ────────────────────────
## Checked once each morning: if someone's weekly WeeklyPlan focus is "farm",
## that employee waters every unwatered planted/growing cell and harvests
## everything ready to pick — same "planned, not enforced" philosophy as the
## rest of WeeklyPlan (see BrewhouseManager._try_auto_brew()): no one on farm
## duty and the plots just sit untended for the day.
func _try_auto_farm() -> void:
	var wp = get_node_or_null("/root/WeeklyPlan")
	var sr = get_node_or_null("/root/StaffRoster")
	if wp == null or sr == null:
		return
	var farmer_id: String = _find_auto_farmer(sr, wp)
	if farmer_id == "":
		return
	for i in range(cells.size()):
		var c: Dictionary = cells[i]
		if (c.state == FarmPlot.PlotState.PLANTED or c.state == FarmPlot.PlotState.GROWING) \
				and not c.watered_today:
			water(i)
		elif c.state == FarmPlot.PlotState.HARVESTABLE and _auto_ready_to_pick(c):
			harvest(i)
			# A picked hop bine regrows on the spot (back to PLANTED, unwatered) —
			# water it now too, or every harvest costs it a dry day.
			if cells[i].state == FarmPlot.PlotState.PLANTED:
				water(i)

## Ground crops are picked the moment they're ready — grain doesn't keep
## improving on the stalk. Hops are pickier: an employee waits for the SOP's
## target day (see HopHarvestSOP; a sensible default if the player hasn't
## written one) before cutting the bine, since a cone's traits DO change the
## longer it hangs.
func _auto_ready_to_pick(c: Dictionary) -> bool:
	if c.crop_type != FarmPlot.CropType.HOPS:
		return true
	var sop = get_node_or_null("/root/HopHarvestSOP")
	var target: int = sop.target_day(String(c.get("hop_variety", ""))) if sop else 2
	return int(c.get("days_ripe", 0)) >= target

## The farm-focused employee to credit today's work to (lead preferred, same
## tie-break as BrewhouseManager._find_auto_brewer()). "" if nobody's on farm
## duty this week.
func _find_auto_farmer(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "farm":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)


## Hop grow quality (0–100) → star. Simpler than grain (no fertilizer/rotation):
## care (watering through the season) + variance, then clamped by the OFF-SEASON
## quality cap: a hop grown outside its ideal season can't reach top stars
## (e.g. a summer hop in fall caps at 4★). hardiness (per-hop) and hop-growing
## skill soften/erase that cap; in its ideal season a hop can reach 5★.
func _compute_hop_grow_quality(c: Dictionary) -> float:
	var q := 45.0
	q += 25.0 * (1.0 - clampf(float(c.get("water_penalty", 0.0)), 0.0, 1.0))
	q += _hop_timing_bonus(c)
	q += randf_range(-8.0, 8.0)
	q = clampf(q, 0.0, 100.0)
	var key: String = String(c.get("hop_variety", ""))
	var nsn = get_node_or_null("/root/NurseryState")
	var hop_def = nsn.resolve_hop(key) if nsn else HopDatabase.get_hop_by_display(key)
	var cap := HopDatabase.off_season_quality_cap(hop_def, _current_season(), _hop_skill_relief())
	q = minf(q, cap)
	# FarmingHops Quality skill tree: chance of a premium crop, bypassing the
	# off-season cap entirely.
	if _roll_quality("FarmingHops"):
		q = 100.0
	return q

## The timing half of hop quality: how close the ACTUAL pick (days_ripe,
## ticked once a day while a hop cell sits HARVESTABLE) landed to that
## variety's SOP target (HopHarvestSOP — a player-written "best day to
## harvest", or a sensible default if they haven't written one). Right on
## target is the best pick; every day off costs a little — waiting too long
## costs MORE per day than picking early, since a dried-out cone fades
## faster than an underripe one develops.
func _hop_timing_bonus(c: Dictionary) -> float:
	var sop = get_node_or_null("/root/HopHarvestSOP")
	var target: int = sop.target_day(String(c.get("hop_variety", ""))) if sop else 2
	var diff: int = int(c.get("days_ripe", 0)) - target
	if diff == 0:
		return 10.0
	if diff > 0:
		return maxf(-15.0, 10.0 - diff * 4.0)
	return maxf(-15.0, 10.0 - abs(diff) * 2.5)

## Current game season (TimeManager.Season), or Fall if the clock isn't up yet.
func _current_season() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return HopDatabase.SEASON_FALL
	return int(tm.current_season)

## Hop-growing skill relief (0–1) that softens off-season penalties.
func _hop_skill_relief() -> float:
	var hk = get_node_or_null("/root/HopKnowledge")
	if hk == null or not hk.has_method("off_season_relief"):
		return 0.0
	return hk.off_season_relief()

## Toast when one of YOUR cultivars throws rhizomes at harvest, so the player
## sees their propagation stock building up.
func _announce_rhizomes(label: String, n: int) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("%s  +%d rhizome%s — free to plant" % [label, n, "" if n == 1 else "s"])

func _announce_hop_harvest(variety: String, oz: float, quality: float) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("%s hops  %s  (+%d oz wet)" % [variety, MaltQuality.stars(quality), int(round(oz))])

## Pop a toast at harvest so the player SEES the quality of each plot — e.g.
## "Barley  ★★★★  (+120 lbs)". This is how they notice 2 of 6 came out 4-star.
func _announce_harvest(crop_key: String, lbs: float, quality: float) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("%s  %s  (+%d lbs)" % [crop_key.capitalize(), MaltQuality.stars(quality), int(round(lbs))])

## Grow quality (0–100) of a harvested cell, from how well it was tended:
## consistent watering (low water_penalty), Premium Feed fertilizer, and good crop
## rotation. A little natural variation so lots differ. Blended with the malt-house
## quality later to give the finished malt its star rating.
func _compute_grow_quality(c: Dictionary) -> float:
	var crop_key := FarmPlot.raw_key_for(int(c.get("crop_type", 0)))
	var q := 40.0
	# Care (watering) — also how weather is fought: drought raises water_penalty
	# unless you keep watering, so attention beats a bad forecast.
	q += 25.0 * (1.0 - clampf(float(c.get("water_penalty", 0.0)), 0.0, 1.0))
	if int(c.get("amendment", 0)) == FarmPlot.Fertilizer.PREMIUM_FEED:
		q += 8.0
	q += (float(c.get("rotation_mult", 1.0)) - 1.0) * 30.0          # rotation +/-
	var fk = get_node_or_null("/root/FarmKnowledge")
	if fk:
		q += float(fk.grow_bonus(crop_key))                         # 0..+20 knowledge
	q += randf_range(-8.0, 8.0)                                     # per-plot variance
	q = clampf(q, 0.0, 100.0)
	# 5-STAR PLANTS need this crop's knowledge maxed; otherwise cap at 4 stars.
	if fk == null or not fk.is_crop_maxed(crop_key):
		q = minf(q, 84.0)
	# FarmingBarley Quality skill tree: chance of a premium crop, bypassing
	# the knowledge cap entirely.
	if _roll_quality("FarmingBarley"):
		q = 100.0
	return q

## Dig up a cell — clears crop/trellis and resets soil (rotation) history. Keeps
## the tile itself (and its world col/row) as farmland.
func clear(index: int) -> void:
	if not _valid(index):
		return
	var c: Dictionary = cells[index]
	cells[index] = _new_cell(index, int(c.col), int(c.row))
	cells_changed.emit()


# ─── Read helpers (view / UI) ────────────────────────────────────────────────
func get_cell(index: int) -> Dictionary:
	return cells[index] if _valid(index) else {}

func days_remaining(index: int) -> int:
	var c := get_cell(index)
	if c.is_empty():
		return 0
	if c.state != FarmPlot.PlotState.PLANTED and c.state != FarmPlot.PlotState.GROWING:
		return 0
	return max(0, _grow_days_needed(c) - int(c.days_growing))

func status_text(index: int) -> String:
	var c := get_cell(index)
	if c.is_empty():
		return "—"
	match int(c.state):
		FarmPlot.PlotState.EMPTY:
			if not c.tilled:
				return "Untilled soil"
			return "Trellis (plant hops)" if c.has_trellis else "Tilled — ready to plant"
		FarmPlot.PlotState.HARVESTABLE:
			return "%s — ready to harvest!" % _crop_label(c)
		_:
			var water := "💧" if c.watered_today else "🌵"
			return "%s — %dd left %s" % [_crop_label(c), days_remaining(index), water]

func _crop_label(c: Dictionary) -> String:
	if c.crop_type == FarmPlot.CropType.HOPS and c.hop_variety != "":
		var nsn = get_node_or_null("/root/NurseryState")
		return "%s hops" % (nsn.hop_label(String(c.hop_variety)) if nsn else String(c.hop_variety))
	return FarmPlot.crop_display_name(c.crop_type)


# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "cells": cells.duplicate(true), "seed_stock": seed_stock.duplicate(), "fert_stock": fert_stock.duplicate() }

func load_save_data(data: Dictionary) -> void:
	# Older saves had no barn stock — hand them the starter bags once.
	if data.has("seed_stock"):
		seed_stock = (data["seed_stock"] as Dictionary).duplicate()
		fert_stock = (data.get("fert_stock", {}) as Dictionary).duplicate()
	else:
		_give_starter_supplies()
	var saved: Array = data.get("cells", [])
	if saved.is_empty():
		_init_cells()
		cells_changed.emit()
		return
	cells = saved.duplicate(true)
	for i in range(cells.size()):
		var c: Dictionary = cells[i]
		# Migrate pre-free-placement saves (dense grid, no col/row) → derive col/row
		# from the old 12-wide index so the starter patch lands in the same spot.
		if not c.has("col"):
			c["col"] = int(c.get("id", i)) % 12   # LEGACY width — not STARTER_COLS (that changed to 10)
			c["row"] = int(c.get("id", i)) / 12
		var base := _new_cell(int(c.get("id", i)), int(c["col"]), int(c["row"]))
		for k in base.keys():
			if not c.has(k):
				c[k] = base[k]
	_rebuild_index()
	cells_changed.emit()
