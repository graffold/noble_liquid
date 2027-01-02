# crafting_recipe_database.gd
# Static recipe list for the 3 crafting stations (Woodworking Bench, Metal
# Shop, Glass Blowing Station). Inputs/outputs are CraftingInventory vars
# (see CraftingDatabase) unless `to_floor_inventory` is set, in which case
# the output is a FloorItemsDatabase glassware var instead.
# Pulled from "8 Crafting LB.pdf" + the existing notes on CraftingDatabase items.
class_name CraftingRecipeDatabase

class Recipe:
	var output: String = ""            # inventory_var produced
	var display_name: String = ""
	var output_qty: int = 1
	var inputs: Dictionary = {}        # CraftingInventory var -> qty consumed
	var station: String = ""           # "wood" | "metal" | "glass"
	var to_floor_inventory: bool = false
	var material_cost: int = 1         # glass shapes only: raw-material batches consumed (each = 1 quartz + 1 soda ash + 1 limestone)
	var tier: int = 1                  # glass shapes only: furnace tier required (1-3)
	var requires_tool: String = ""     # glass shapes only: a mold var that must be OWNED (not consumed)
	## Glass shapes only: target silhouette for the blowing minigame, rim->base.
	## Length 3 (tier 1) or 5 (tier 2/3) — index 0 = rim, last = base.
	var target_widths: Array = []      # 0..1 relative width per zone
	var target_heights: Array = []     # fraction of total height per zone (sums ~1.0)
	## "" = always available. Else a Construction skill-tree BLUEPRINTS node id
	## (see data/skill_tree_data.json) that must be unlocked before this recipe
	## shows up — filtered in crafting_station_state_base.gd.available_recipes().
	var blueprint_id: String = ""

static func _r(output: String, display_name: String, station: String, inputs: Dictionary, output_qty: int = 1) -> Recipe:
	var r = Recipe.new()
	r.output = output
	r.display_name = display_name
	r.station = station
	r.inputs = inputs
	r.output_qty = output_qty
	return r

static func _glass_shape(output: String, display_name: String, tier: int, target_widths: Array, target_heights: Array,
		material_cost: int = 1, requires_tool: String = "") -> Recipe:
	var r = Recipe.new()
	r.output = output
	r.display_name = display_name
	r.station = "glass"
	r.to_floor_inventory = true
	r.tier = tier
	r.material_cost = material_cost
	r.requires_tool = requires_tool
	r.target_widths = target_widths
	r.target_heights = target_heights
	# Glassware is blown straight from raw materials — no Glass Batch / Molten
	# Glass prep step. Each "material batch" = 1 quartz + 1 soda ash + 1 limestone.
	r.inputs = {"quartz": material_cost, "soda_ash": material_cost, "limestone": material_cost}
	return r

## A PLACEABLE item (furniture / fixture / equipment) built FROM parts. Output is
## a FloorItemsDatabase var (added to FloorInventory, not CraftingInventory) — the
## crafting bench's "Craft Furniture" / "Build Equipment" mode. Inputs are parts.
static func _placeable(output: String, display_name: String, station: String, inputs: Dictionary, output_qty: int = 1) -> Recipe:
	var r = _r(output, display_name, station, inputs, output_qty)
	r.to_floor_inventory = true
	return r

## Wood furniture shorthand (station = "wood").
static func _furn(output: String, display_name: String, inputs: Dictionary, output_qty: int = 1) -> Recipe:
	return _placeable(output, display_name, "wood", inputs, output_qty)

## A wood-furniture recipe gated behind a Construction BLUEPRINTS unlock.
static func _furn_gated(output: String, display_name: String, inputs: Dictionary,
		blueprint_id: String, output_qty: int = 1) -> Recipe:
	var r := _furn(output, display_name, inputs, output_qty)
	r.blueprint_id = blueprint_id
	return r

static var _wood: Array = []
static var _wood_furniture: Array = []
static var _metal: Array = []
static var _metal_fixtures: Array = []
static var _glass_prep: Array = []
static var _glass_shapes: Array = []

static func _build() -> void:
	_wood = [
		# ── Lumber chain (Oak = general structural wood) ──────
		_r("plank",       "Plank",        "wood", {"oak_wood": 1}, 4),
		_r("round_plank", "Round Plank",  "wood", {"plank": 2}),
		_r("beam",        "Beam",         "wood", {"plank": 1}),
		_r("dowel",       "Dowel",        "wood", {"beam": 1}, 5),
		# ── Rubber / cork products ─────────────────────────────
		_r("gasket",      "Gasket",              "wood", {"rubber_raw": 1}, 2),
		_r("insulation",  "Insulation (rubber)", "wood", {"rubber_raw": 1}, 2),
		_r("insulation",  "Insulation (cork)",   "wood", {"cork_wood": 1}, 2),
		_r("epoxy_panel", "Epoxy Panel",         "wood", {"rubber_raw": 1}),
	]

	# Furniture & fixtures built from the milled parts above → FloorInventory.
	# (Amounts follow "8 Crafting LB.pdf"'s Taproom section.)
	_wood_furniture = [
		_furn("table_4top",   "4-Top Table",  {"beam": 2, "plank": 2, "dowel": 4}),
		_furn("chair_dining", "Dining Chair", {"beam": 1, "dowel": 8}),
		_furn("table",        "Table (4 seats)", {"beam": 2, "plank": 2, "dowel": 1}),
		_furn("bench",        "Bench",        {"beam": 1, "plank": 1, "dowel": 1}),
		_furn("stool",        "Stool",        {"round_plank": 1, "dowel": 4}),
		_furn("bar_stool",    "Bar Stool",    {"round_plank": 1, "dowel": 4}),
		_furn("chair",        "Chair",        {"beam": 1, "dowel": 8}),
		_furn("shelving",     "Shelving",     {"plank": 2, "beam": 1}),
		_furn("fence",        "Fence Panel",  {"beam": 3}),
		_furn("fence_gate",   "Fence Gate",   {"beam": 2, "dowel": 2}),
		_furn("deck_panel",   "Deck Panel",   {"beam": 6, "dowel": 2}),
		_furn("stairs",       "Stairs",       {"beam": 2}),
		_furn("tap_handle",   "Tap Handle",   {"dowel": 1}),
		_furn("wooden_sign",  "Wooden Sign",  {"plank": 2}),
		_furn("menu_board",   "Menu Board",   {"plank": 2, "beam": 1}),
		# Barrel needs iron hoops from the Metal Shop (cross-station dependency).
		_furn("wooden_barrel","Wooden Barrel",{"beam": 5, "round_plank": 2, "dowel": 1, "iron_hoop": 4}),
		_furn("cask_5",       "Small Cask (5 gal)",      {"beam": 1, "round_plank": 1, "iron_hoop": 2}),
		_furn("cask_15",      "Quarter Barrel (15 gal)", {"beam": 2, "round_plank": 1, "dowel": 1, "iron_hoop": 3}),
		# ── Outdoor seating (Construction skill tree BLUEPRINTS) — each recipe
		#    unlocks only once its node is unlocked; see available_recipes(). ──
		_furn_gated("patio_tile", "Patio Tile", {"plank": 2},
			"Construction_blueprints_flooring_pathways"),
		# Fire pit needs fire bricks from the Metal Shop (cross-station, same
		# pattern as the barrel needing iron hoops above).
		_furn_gated("fire_pit", "Fire Pit", {"fire_brick": 4, "large_stone": 2},
			"Construction_blueprints_fire_pits"),
		_furn_gated("outdoor_picnic_table", "Outdoor Picnic Table",
			{"beam": 4, "plank": 3, "dowel": 6}, "Construction_blueprints_patios"),
	]

	_metal = [
		# ── Bars (smelting) ────────────────────────────────────
		_r("iron_bar",      "Iron Bar",       "metal", {"iron_ore": 1}),
		_r("stainless_bar", "Stainless Bar",  "metal", {"iron_ore": 2, "nickel_ore": 1}),
		# ── Roller / coil jig ──────────────────────────────────
		_r("steel_sheet",   "Steel Sheet",    "metal", {"stainless_bar": 1}),
		_r("pipe",          "Pipe (1 ft)",    "metal", {"stainless_bar": 1}),
		_r("iron_hoop",     "Iron Hoop",      "metal", {"iron_bar": 1}),
		_r("spring",        "Spring",         "metal", {"stainless_bar": 1}),
		_r("heating_coil",  "Coil (heating)", "metal", {"stainless_bar": 1}),
		_r("steel_frame",   "Steel Frame",    "metal", {"steel_sheet": 1}),
		# ── Fire brick (kiln) ──────────────────────────────────
		_r("fire_brick",    "Fire Bricks",    "metal", {"clay": 1, "gravel": 1}, 2),
		# ── Assembled fittings ─────────────────────────────────
		_r("valve",             "Valve",             "metal", {"pipe": 2, "stainless_bar": 1}),
		_r("racking_arm",       "Racking Arm",       "metal", {"pipe": 1, "valve": 1}),
		_r("pressure_relief",   "Pressure Relief",   "metal", {"pipe": 1, "spring": 1}),
		_r("spunding_valve",    "Spunding Valve",    "metal", {"pipe": 1, "valve": 1, "spring": 1}),
		_r("tap",               "Tap",              "metal", {"pipe": 1, "spring": 1}),
		_r("man_way",           "Man Way",           "metal", {"steel_sheet": 1, "pipe": 2}),
		# ── Advanced parts ──────────────────────────────────────
		_r("tri_clamp",         "Tri-Clamp Fitting", "metal", {"steel_sheet": 2, "gasket": 1}),
		_r("seal_gasket_kit",   "Seal & Gasket Kit", "metal", {"gasket": 3, "spring": 1, "stainless_bar": 1}),
		_r("spray_ball",        "Spray Ball",        "metal", {"stainless_bar": 1, "pipe": 1}),
		_r("tank_leg",          "Tank Leg",          "metal", {"iron_bar": 2, "steel_sheet": 1}),
		_r("ladder_rung",       "Ladder Rung",       "metal", {"iron_bar": 1}, 2),
		_r("hx_plate",          "Heat Exchanger Plate", "metal", {"steel_sheet": 2}),
		_r("keg_spear",         "Keg Spear",         "metal", {"pipe": 1, "spring": 1}),
		_r("keg_collar",        "Keg Collar",        "metal", {"iron_hoop": 1}),
		_r("stainless_shelf",   "Stainless Shelf",   "metal", {"steel_sheet": 2}),
		_r("t_fitting_part",    "T-Fitting",         "metal", {"pipe": 3, "stainless_bar": 1, "gasket": 3}),
		_r("elbow_90_part",     "90 Elbow",          "metal", {"pipe": 2, "gasket": 2}),
		_r("keg_coupler_part",  "Keg Coupler",       "metal", {"pipe": 1, "keg_spear": 1, "spring": 1, "gasket": 1}),
		_r("butterfly_valve_part", "Butterfly Valve","metal", {"valve": 1, "gasket": 2}),
		# ── Cave pipe network parts (distinct from the brewery fittings above —
		#    keeps the cave's material economy independent) ────────────────
		_r("cave_t_fitting",     "Cave T-Junction",     "metal", {"pipe": 2, "stainless_bar": 1}),
		_r("cave_cross_fitting", "Cave Cross-Junction", "metal", {"pipe": 3, "stainless_bar": 1}),
		_r("cave_valve",         "Cave Valve",          "metal", {"pipe": 1, "valve": 1}),
		_r("cave_elbow",         "Cave Elbow",          "metal", {"pipe": 1, "stainless_bar": 1}),
		_r("cave_pipe_3",        "Cave Pipe Run (3)",   "metal", {"pipe": 2}),
		_r("cave_pipe_5",        "Cave Pipe Run (5)",   "metal", {"pipe": 3}),
		_r("sump_pump",          "Sump Pump",           "metal", {"steel_sheet": 1, "pipe": 2, "valve": 1, "cave_battery": 1}),
		_r("mine_lamp",          "Mine Lamp",           "metal", {"steel_frame": 1, "glass_batch": 1, "cave_battery": 1}),
		_r("iron_pickaxe",       "Iron Pickaxe",        "metal", {"iron_bar": 3, "plank": 1}),
		_r("steel_pickaxe",      "Steel Pickaxe",       "metal", {"stainless_bar": 3, "steel_sheet": 1, "plank": 1}),
		_r("echo_fork",          "Echo Fork",           "metal", {"copper": 4, "plank": 1}),
		_r("echo_fork_fine",     "Fine Echo Fork",      "metal", {"echo_fork": 1, "stainless_bar": 2, "quartz": 2}),
		_r("manganese_steel",    "Manganese Steel",     "metal", {"manganese_ore": 3, "iron_bar": 1, "charred_wood": 1}),
		# ── Cave power (user 12-02): batteries + solar from cave finds ─────
		_r("portable_battery",   "Portable Battery",    "metal", {"copper": 1, "zinc_ore": 1, "clay": 1}),
		_r("silicon",            "Silicon",             "metal", {"quartz": 2, "charred_wood": 1}),
		_r("small_solar_panel",  "Small Solar Panel",   "metal", {"silicon": 1, "glass_batch": 1, "copper": 1}),
		# Solar fridge for the trail spots + secret taprooms (user 12-24): the panel runs it
		# by day, the battery by night, the glass is the door.
		_r("cooling_coil",       "Cooling Coil",        "metal", {"copper": 2, "pipe": 1}),
		_r("solar_fridge",       "Solar Fridge",        "metal", {"small_solar_panel": 1, "portable_battery": 1, "cooling_coil": 1,
				"steel_sheet": 2, "insulation": 2, "glass_batch": 1}),
		_r("salt_battery",       "Salt Battery",        "metal", {"rock_salt": 2, "graphite": 1, "steel_sheet": 1}),
		_r("lithium_battery",    "Lithium Battery",     "metal", {"lithium_ore": 2, "cobalt_ore": 1, "nickel_ore": 1, "graphite": 1}),
		_r("brew_hose_part",    "Brew Hose (1.5\")", "metal", {"rubber_raw": 2, "gasket": 2}),
		_r("drain_hose_part",   "Drain Hose (1.5\")","metal", {"rubber_raw": 1, "gasket": 1}),
		_r("swing_panel_2way",  "Swing Panel (2-way)", "metal", {"steel_sheet": 2, "pipe": 4, "valve": 2, "gasket": 4, "tri_clamp": 2}),
		_r("swing_panel_4way",  "Swing Panel (4-way)", "metal", {"steel_sheet": 3, "pipe": 6, "valve": 4, "gasket": 6, "tri_clamp": 4}),
		_r("swing_panel_8way",  "Swing Panel (8-way)", "metal", {"steel_sheet": 5, "pipe": 10, "valve": 8, "gasket": 10, "tri_clamp": 8}),
		# ── Automation parts (scripts/automation/) ──
		_r("contact_level_sensor", "Contact Level Sensor", "metal", {"stainless_bar": 1, "copper": 1, "gasket": 1}),
		_r("empty_level_sensor",   "Empty Sensor",         "metal", {"iron_bar": 1, "copper": 1, "gasket": 1}),
		_r("radar_level_sensor",   "Radar Level Sensor",   "metal", {"stainless_bar": 1, "copper": 2, "silicon": 1}),
		_r("welding_rod",          "Welding Rod",          "metal", {"stainless_bar": 1}, 10),
		_r("auto_valve",           "Automatic Valve",      "metal", {"valve": 1, "copper": 1, "iron_bar": 1}),
		_r("control_box",          "Control Box",          "metal", {"copper": 2, "iron_bar": 1, "plank": 1}),
		_r("bypass_valve",         "Bypass and Valve",     "metal", {"pipe": 3, "valve": 1, "copper": 1, "gasket": 2}),
		_r("pipe_heater",          "Pipe Heater",          "metal", {"stainless_bar": 2, "copper": 2, "pipe": 1, "gasket": 2}),
		_r("conductivity_meter",   "Conductivity Meter",   "metal", {"stainless_bar": 1, "copper": 1, "graphite": 1, "silicon": 1}),
		_r("temperature_meter",    "Temperature Meter",    "metal", {"stainless_bar": 1, "copper": 1}),
		_r("flow_meter",           "Flow Meter",           "metal", {"pipe": 1, "copper": 1, "spring": 1}),
		_r("turbidity_meter",      "Turbidity Meter",      "metal", {"sight_glass": 1, "copper": 1, "silicon": 1}),
		_r("centrifugal_pump",     "Centrifugal Pump",     "metal", {"iron_bar": 2, "copper": 2, "pipe": 1, "gasket": 1}),
		_r("lobe_pump",            "Lobe Pump",            "metal", {"stainless_bar": 3, "copper": 2, "pipe": 1, "gasket": 2}),
		_r("dosing_pump",          "Diaphragm Pump",          "metal", {"pipe": 1, "spring": 1, "copper": 1, "gasket": 1}),
		_r("tank_heater",          "Tank Heater",          "metal", {"heating_coil": 1, "copper": 1, "gasket": 1}),
		# ── Molds (Glass Station tools — owned, not consumed per use) ──
		_r("handle_mold",       "Handle Mold",       "metal", {"iron_bar": 2, "steel_sheet": 1}),
		_r("can_mold",          "Can Mold",          "metal", {"iron_bar": 2, "steel_sheet": 1}),
		# carry 400 lb of fruit (CarryState) — pushed, slow, can't go underground
		_r("wheelbarrow",       "Wheelbarrow",       "metal", {"steel_sheet": 2, "iron_bar": 2, "beam": 1}),
	]

	# Placeable equipment/fixtures built from metal parts → FloorInventory (the
	# Metal Shop's "Build Equipment" mode). Some need insulation from the
	# Woodworking Bench (cross-station), like the barrel needs iron hoops.
	_metal_fixtures = [
		_placeable("tap_tower_4",  "Tap Tower (4)",     "metal", {"pipe": 4, "steel_sheet": 1, "tap": 4}),
		_placeable("tap_tower_8",  "Tap Tower (8)",     "metal", {"pipe": 8, "steel_sheet": 2, "tap": 8}),
		_placeable("taphouse_bar", "Taphouse Bar",      "metal", {"steel_sheet": 4, "pipe": 4}),
		_placeable("malt_silo",    "Malt Silo",         "metal", {"steel_sheet": 6, "pipe": 2, "valve": 1}),
		_placeable("pallet_jack",  "Pallet Jack",       "metal", {"iron_bar": 4, "pipe": 2, "valve": 1}),
		_placeable("forklift",     "Forklift",          "metal", {"steel_sheet": 6, "iron_bar": 8, "pipe": 4, "valve": 2}),
		_placeable("coldbox",      "Coldbox Walk-In",   "metal", {"steel_sheet": 6, "insulation": 4}),
		_placeable("tapbox",       "Tapbox",            "metal", {"steel_sheet": 2, "insulation": 2, "tap": 2}),
		# Cave-sourced taproom decor (slate / marble / quartz / copper).
		_placeable("hammered_copper_bar_top", "Hammered Copper Bar Top", "metal", {"copper": 8, "limestone": 2}),
		_placeable("slate_copper_inlay_bar_top", "Slate & Copper-Inlay Bar Top", "metal", {"slate": 6, "copper": 4}),
		_placeable("veined_cave_marble_flight_rail", "Veined Cave Marble Flight Rail", "metal", {"marble": 6, "copper": 3}),
		_placeable("cave_rock_mosaic", "Cave Rock Mosaic", "metal", {"slate": 4, "marble": 3, "quartz": 2, "copper": 2}),
		_placeable("raw_quartz_copper_accents", "Raw Quartz & Copper Accents", "metal", {"quartz": 4, "quartz_crystal": 1, "copper": 3}),
	]

	_glass_prep = [
		_r("glass_batch",   "Glass Batch",   "glass", {"quartz": 1, "soda_ash": 1, "limestone": 1}),
		_r("molten_glass",  "Molten Glass",  "glass", {"glass_batch": 1}),
		_r("sight_glass",   "Sight Glass",   "glass", {"molten_glass": 1, "steel_frame": 1}),
		_r("manway_window", "Manway Window", "glass", {"molten_glass": 1, "steel_frame": 2}),
		_r("mason_jar",     "Glass Jars (6)", "glass", {"molten_glass": 1}, 6),   # the still's quart jars
		_r("agar_plate",    "Settle Plates (6)",            "glass", {"molten_glass": 1}, 6),                 # plain agar — shows everything (cave seasons)
		_r("lcsm_plate",    "Lin's Copper Settle Plates (6)", "glass", {"molten_glass": 1, "copper": 1}, 6),   # only wild yeast grows
		_r("glass_jug",     "Glass Jugs (2)", "glass", {"molten_glass": 1}, 2),   # gallon jugs (user 11-30)
		_r("liquor_bottle", "Liquor Bottles (4)", "glass", {"molten_glass": 1}, 4),   # 750s for the legal distillery
	]

	# Blow targets = best-fit zones of the REAL Blender glass shapes (art work/glasses 3d/
	# export_profiles.py; full cavities in res://data/glass_profiles.json → GlassProfiles).
	# Re-run that export and paste its zones here if a glass shape changes.
	_glass_shapes = [
		# ── Tier 1: 3 zones [rim, body, base], plain cylindrical, no mold ──
		_glass_shape("shaker_pint",   "Shaker Pint",   1, [0.74, 0.69, 0.57], [0.17, 0.17, 0.66]),
		_glass_shape("nonic_pint",    "Nonic Pint",    1, [0.72, 0.57, 0.54], [0.66, 0.17, 0.17]),
		_glass_shape("pilsner_glass", "Pilsner Glass", 1, [0.52, 0.34, 0.19], [0.37, 0.37, 0.26]),
		_glass_shape("weizen_glass",  "Weizen Glass",  1, [0.40, 0.27, 0.29], [0.66, 0.17, 0.17]),
		_glass_shape("willi_becher",  "Willi Becher",  1, [0.61, 0.67, 0.54], [0.17, 0.25, 0.58]),
		_glass_shape("taster",        "Taster (4oz)",  1, [0.88, 0.75, 0.71], [0.66, 0.17, 0.17]),
		# ── Tier 2: 5 zones [rim, upper body, mid body, lower body, base] ──
		_glass_shape("tulip_glass",   "Tulip",             2, [0.83, 0.75, 0.90, 0.83, 0.49], [0.11, 0.17, 0.44, 0.11, 0.17]),
		_glass_shape("snifter",       "Snifter",           2, [0.65, 0.91, 0.97, 0.88, 0.51], [0.23, 0.23, 0.23, 0.14, 0.17]),
		_glass_shape("teku",          "Teku",              2, [0.77, 0.67, 0.67, 0.79, 0.20], [0.11, 0.11, 0.16, 0.41, 0.21]),
		_glass_shape("dimple_mug",    "Stout/Dimple Mug",  2, [0.91, 0.89, 0.89, 0.89, 0.87], [0.07, 0.07, 0.29, 0.29, 0.28]),
		_glass_shape("stein",         "Stein (Maßkrug)",   2, [0.62, 0.62, 0.63, 0.65, 0.65], [0.07, 0.07, 0.30, 0.30, 0.26]),
		_glass_shape("goblet",        "Goblet/Chalice",    2, [0.97, 0.92, 0.83, 0.74, 0.43], [0.28, 0.32, 0.16, 0.08, 0.16]),
		_glass_shape("ipa_glass",     "IPA Glass",         2, [0.59, 0.65, 0.64, 0.57, 0.16], [0.20, 0.15, 0.10, 0.15, 0.40]),
		_glass_shape("stout_glass",   "Stout Glass",       2, [0.55, 0.64, 0.64, 0.52, 0.18], [0.25, 0.11, 0.14, 0.29, 0.21]),
		_glass_shape("stemmed_sour",  "Stemmed Sour",      2, [0.88, 0.97, 0.95, 0.87, 0.54], [0.40, 0.25, 0.10, 0.10, 0.15]),
		# ── Tier 3: 5 zones, needs a mold (owned tool, not consumed) ────
		_glass_shape("growler", "Growler (64oz)", 3, [0.15, 0.17, 0.46, 0.59, 0.59], [0.11, 0.11, 0.17, 0.17, 0.44], 2, "handle_mold"),
		_glass_shape("crowler", "Crowler (32oz)",  3, [0.60, 0.61, 0.61, 0.61, 0.61], [0.07, 0.07, 0.29, 0.29, 0.28], 1, "can_mold"),
	]

static func wood_recipes() -> Array:
	if _wood.is_empty(): _build()
	return _wood

## Furniture/fixtures crafted from wood parts (the bench's "Craft Furniture" mode).
static func wood_furniture_recipes() -> Array:
	if _wood_furniture.is_empty(): _build()
	return _wood_furniture

static func metal_recipes() -> Array:
	if _metal.is_empty(): _build()
	return _metal

## Placeable equipment/fixtures crafted from metal parts ("Build Equipment" mode).
static func metal_fixture_recipes() -> Array:
	if _metal_fixtures.is_empty(): _build()
	return _metal_fixtures

static func glass_prep_recipes() -> Array:
	if _glass_prep.is_empty(): _build()
	return _glass_prep

static func glass_shape_recipes() -> Array:
	if _glass_shapes.is_empty(): _build()
	return _glass_shapes

static func recipes_for_station(station: String) -> Array:
	match station:
		"wood":  return wood_recipes() + wood_furniture_recipes()
		"metal": return metal_recipes() + metal_fixture_recipes()
		"glass": return glass_prep_recipes()
	return []

static func find_recipe(station: String, output_var: String) -> Recipe:
	for r in recipes_for_station(station):
		if r.output == output_var:
			return r
	return null

static func find_glass_shape(glass_var: String) -> Recipe:
	for r in glass_shape_recipes():
		if r.output == glass_var:
			return r
	return null

## Glass shapes attemptable at a given furnace tier (tier N unlocks bands 1..N).
static func glass_shapes_for_tier(furnace_tier: int) -> Array:
	var out: Array = []
	for r in glass_shape_recipes():
		if r.tier <= furnace_tier:
			out.append(r)
	return out
