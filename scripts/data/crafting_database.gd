# crafting_database.gd
# Static list of every raw material + crafted part in Liquid Bliss.
# Pulled from "8 Crafting LB.pdf".
class_name CraftingDatabase

enum Category { RAW_METAL, RAW_WOOD, RAW_STONE, RAW_GLASS, METAL_PART, WOOD_PART, GLASS_PART, RUBBER_PART, ADVANCED_PART }

class Item:
	var display_name: String = ""
	var inventory_var: String = ""   # Variable on CraftingInventory
	var category: int = Category.RAW_METAL
	var notes: String = ""

static var _items: Array = []

static func _make(n: String, v: String, c: int, notes: String = "") -> Item:
	var i = Item.new()
	i.display_name  = n
	i.inventory_var = v
	i.category      = c
	i.notes         = notes
	return i

static func _build() -> void:
	var M = Category.RAW_METAL
	var W = Category.RAW_WOOD
	var S = Category.RAW_STONE
	var G = Category.RAW_GLASS
	var MP = Category.METAL_PART
	var WP = Category.WOOD_PART
	var GP = Category.GLASS_PART
	var RP = Category.RUBBER_PART
	var AP = Category.ADVANCED_PART
	_items = [
		# ── Raw metals / ores ─────────────────────────────────
		_make("Copper",        "copper",        M, "For electrical / colorant"),
		_make("Nickel Ore",    "nickel_ore",    M, "Combine w/ iron for stainless"),
		_make("Iron Ore",      "iron_ore",      M, "Smelts into iron bar"),
		_make("Tin Ore",       "tin_ore",       M, "Combine w/ copper for bronze"),
		_make("Zinc Ore",      "zinc_ore",      M, "Combine w/ copper for brass"),
		_make("Cobalt Ore",    "cobalt_ore",    M, "Combine w/ iron for blued steel; oxide colors glass blue"),
		_make("Manganese Ore", "manganese_ore", M, "Only found in the Flooded Galleries (cave Band 3, Lower Levels 20-29) — smelts into manganese steel, the only metal strong enough for the forklift bridge"),
		_make("Manganese Steel", "manganese_steel", MP, "3 manganese ore + 1 iron bar + 1 charred wood (metal shop) — the bridge to the cave + the Freight Lift"),
		_make("Gold Dust",     "gold_dust",     M, "Rare — panned from cave pools; gilds accents, reds glass"),
		_make("Quartz",        "quartz",        G, "Base for glass"),
		_make("Soda Ash",      "soda_ash",      G, "Glass flux — mined, or burnt from wood at the charring pit"),
		_make("Limestone",     "limestone",     G, "Glass stabilizer"),
		_make("Cave Slate",    "slate",         S, "Cleft cave slate — taproom bar tops and mosaics"),
		_make("Cave Marble",   "marble",        S, "Veined cave marble — flight rails and mosaics"),
		_make("Fire Bricks",   "fire_brick",    S, "Furnace / kiln"),

		# ── Raw wood ──────────────────────────────────────────
		_make("Cork Wood",     "cork_wood",     W, "Corks, insulation"),
		_make("Cherry Wood",   "cherry_wood",   W, "Barrels, insulation"),
		_make("Oak Wood",      "oak_wood",      W, "Barrels, insulation"),
		_make("Rubber (raw)",  "rubber_raw",    W, "Gaskets, epoxy"),

		# ── Raw stone ─────────────────────────────────────────
		_make("Large Stones",  "large_stone",   S, "Pathways, fire pits"),
		_make("Pebbles",       "pebbles",       S, "Pathways, bricks"),
		_make("Clay",          "clay",          S, "Kiln → fire brick"),
		_make("Gravel",        "gravel",        S, "Pathways, fire brick"),

		# ── Metal parts (smelted + rolled) ────────────────────
		_make("Iron Bar",         "iron_bar",         MP, "1 iron ore → 1 bar"),
		_make("Stainless Bar",    "stainless_bar",    MP, "2 iron + 1 nickel"),
		_make("Steel Sheet",      "steel_sheet",      MP, "1 stainless bar (roller)"),
		_make("Pipe (1 ft)",      "pipe",             MP, "1 steel bar (roller)"),
		_make("Iron Hoop",        "iron_hoop",        MP, "1 iron bar (roller)"),
		_make("Spring",           "spring",           MP, "1 steel bar (coil jig)"),
		_make("Valve",            "valve",            MP, "2 pipes + 1 stainless bar"),
		_make("Racking Arm",      "racking_arm",      MP, "1 pipe + 1 valve"),
		_make("Pressure Relief",  "pressure_relief",  MP, "1 pipe + 1 spring"),
		_make("Spunding Valve",   "spunding_valve",   MP, "1 pipe + 1 valve + 1 spring"),
		_make("Tap",              "tap",              MP, "1 pipe + 1 spring"),
		_make("Man Way",          "man_way",          MP, "1 steel sheet + 2 pipes"),
		_make("Coil (heating)",   "heating_coil",     MP, "1 steel bar (coil jig)"),

		# ── Wood parts ────────────────────────────────────────
		_make("Plank",            "plank",            WP, "Planer output"),
		_make("Round Plank",      "round_plank",      WP, "2 planks (jig)"),
		_make("Beam",             "beam",             WP, "1 plank (saw mill)"),
		_make("Dowel",            "dowel",            WP, "5 dowels / 1 beam"),
		_make("Charred Wood",     "charred_wood",     WP, "Forest charring pit — barrel charring"),
		_make("Backpack",         "backpack",         WP, "Carries 100 lb of fruit (Supplies)"),
		_make("Wheelbarrow",      "wheelbarrow",      MP, "Carries 400 lb — pushed, slow, no cave"),
		_make("Small Cask (5 gal)",     "cask_5",  WP, "20 quarts of spirit — ages fastest, the angels take the most"),
		_make("Quarter Barrel (15 gal)", "cask_15", WP, "60 quarts of spirit — middle ground"),
		_make("Glass Jars",       "mason_jar",        GP, "Empty quart jars — the still fills one per jar"),
		_make("Glass Jugs",       "glass_jug",        GP, "Empty gallon jugs — 4 quarts of spirit each"),
		_make("Liquor Bottles",   "liquor_bottle",    GP, "Empty 750 ml bottles, for bottling at the legal distillery"),
		_make("Settle Plate (plain agar)", "agar_plate", GP, "Open agar dish — set it out in a yeast cavern for 15-60 min, it develops in 3 days: shows yeast, bacteria + mold, all mixed"),
		_make("Settle Plate (Lin's copper agar)", "lcsm_plate", GP, "Copper agar holds back everything but WILD yeast — a clean colony count in 2 days"),

		# ── Rubber / gasket parts ─────────────────────────────
		_make("Gasket",           "gasket",           RP, "From rubber"),
		_make("Seal & Gasket Kit", "seal_gasket_kit", AP, "Rebuilds any pump: new seals + gaskets (3 gaskets + spring + stainless bar)"),
		_make("Insulation",       "insulation",       RP, "From rubber / cork"),
		_make("Epoxy Panel",      "epoxy_panel",      RP, "Floor surfacing"),

		# ── Glass parts ───────────────────────────────────────
		_make("Glass Batch",      "glass_batch",      GP, "Quartz + soda ash + limestone"),
		_make("Molten Glass",     "molten_glass",     GP, "Glass batch in furnace"),
		_make("Sight Glass",      "sight_glass",      GP, "Needs steel frame"),
		_make("Manway Window",    "manway_window",    GP, "Molten glass + frame"),

		# ── Metal parts continued (glass-station support) ─────
		_make("Steel Frame",      "steel_frame",      MP, "1 steel sheet (roller) — frames sight glass/manway windows"),
		_make("Handle Mold",      "handle_mold",      MP, "Cast mold for growler handles"),
		_make("Can Mold",         "can_mold",         MP, "Cast mold for crowler bodies"),

		# ── Advanced parts (unlock bigger equipment) ──────────
		_make("Tri-Clamp Fitting","tri_clamp",        AP, "Connects modern brew kit"),
		_make("Spray Ball",       "spray_ball",       AP, "CIP cleaning"),
		_make("Tank Leg",         "tank_leg",         AP, "Fermenter / brite tank support"),
		_make("Ladder Rung",      "ladder_rung",      AP, "Brew deck ladder"),
		_make("Heat Exchanger Plate","hx_plate",      AP, "Wort chiller"),
		_make("Keg Spear",        "keg_spear",        AP, "Keg inner valve"),
		_make("Keg Collar",       "keg_collar",       AP, "Brand ring"),
		_make("Stainless Shelf",  "stainless_shelf",  AP, "Taproom + brewery storage"),
		_make("T-Fitting",        "t_fitting_part",   AP, "3-way splitter (3 pipes + 1 stainless bar + 3 gaskets)"),
		_make("90 Elbow",         "elbow_90_part",    AP, "90-degree turn (2 pipes + 2 gaskets)"),
		_make("Keg Coupler",      "keg_coupler_part", AP, "Keg fill connector (1 pipe + 1 keg spear + 1 spring + 1 gasket)"),
		_make("Butterfly Valve",  "butterfly_valve_part", AP, "Flow control valve (1 valve + 2 gaskets)"),
		_make("Brew Hose (1.5\")", "brew_hose_part",  RP, "Flexible 1.5\" hose (2 rubber + 2 gaskets)"),
		_make("Drain Hose (1.5\")", "drain_hose_part", RP, "Floor drain hose (1 rubber + 1 gasket)"),
		_make("Air Keg",           "air_keg",          AP, "Compressed-air keg (1 steel sheet + 1 valve + 1 gasket) — cracks open to buy safe breathing time in the cave's gas pockets"),
		_make("Blower",            "blower",           AP, "1 steel sheet + 1 valve + 1 heating coil — draws cave air toward the sour warehouse"),
		_make("Battery",           "cave_battery",     AP, "2 copper + 1 rubber — ~3 days of blower runtime"),
		_make("Cave T-Junction",     "cave_t_fitting",     AP, "2 pipes + 1 stainless bar — branches a cave pipe run 3 ways"),
		_make("Cave Cross-Junction", "cave_cross_fitting", AP, "3 pipes + 1 stainless bar — branches a cave pipe run 4 ways"),
		_make("Cave Valve",          "cave_valve",         AP, "1 pipe + 1 valve — local open/close gate on a cave pipe run"),
		_make("Cave Elbow",          "cave_elbow",         AP, "1 pipe + 1 stainless bar — turns a cave pipe run around a corner"),
		_make("Cave Pipe Run (3)",   "cave_pipe_3",        AP, "2 pipes — a pre-assembled 3-cell straight run, cheaper than 3 individual pipes but must be laid in one unbroken straight line"),
		_make("Cave Pipe Run (5)",   "cave_pipe_5",        AP, "3 pipes — a pre-assembled 5-cell straight run, cheaper than 5 individual pipes but must be laid in one unbroken straight line"),
		_make("Sump Pump",           "sump_pump",          AP, "1 steel sheet + 2 pipes + 1 valve + 1 battery — keeps a shaft dry; needed to dig down into the Flooded Galleries (Lower Levels 20-29)"),
		_make("Water Pump Kit",      "water_pump_kit",     AP, "A working battery pump for a piped forest spring — starter kit, installs free"),
		_make("Mine Lamp",           "mine_lamp",          AP, "1 steel frame + 1 glass batch + 1 battery — light for the Hot Vents (4 needed to dig down to Lower Levels 30-39)"),
		_make("Spent Yeast (bucket)", "spent_yeast",        RP, "Yeast slurry bucketed from a fermentor waste-out — work it into a farm cell before planting: free fertilizer, +15% yield"),
		# ── Cave minerals by band (user 12-02, researched: what batteries, solar
		#    panels + paint pigments are really made from) ───────────────────
		_make("Malachite",           "malachite",          M, "Band 1 — green copper carbonate in the limestone; ground up it's malachite green paint"),
		_make("Ochre",               "ochre",              S, "Band 2 — iron-oxide earth: red/yellow ochre paint, the oldest pigment there is"),
		_make("Graphite",            "graphite",           S, "Band 2 — soft black carbon; the electrode in salt + lithium batteries"),
		_make("Bat Guano",           "bat_guano",          S, "Band 2 — bat droppings on the cave floor (the piles build back up); the richest fertilizer there is"),
		_make("Saltpeter",           "saltpeter",          S, "Band 2 — nitre crusts in guano-soaked earth, the cave's old cash crop; fertilizer + gunpowder"),
		_make("Rock Salt",           "rock_salt",          S, "Band 3 — halite from the old brine seams; the sodium in a salt battery"),
		_make("Gypsum",              "gypsum",             S, "Band 1, or a bag from Supplies — brewing salt: crisp, dry bitterness for West Coast IPAs, pale ales and bitters"),
		_make("Sodium Bicarbonate (Baking Soda)", "baking_soda", S, "Band 2 (nahcolite), or a bag from Supplies — brewing salt: raises your mash pH, which dark malt pulls too low"),
		_make("Calcium Chloride",    "calcium_chloride",   S, "Band 3 (dried brine), or a bag from Supplies — brewing salt: soft and round for hazy IPAs"),
		_make("Lead Ore",            "lead_ore",           M, "Band 4 — galena; heavy, soft"),
		_make("Silver Ore",          "silver_ore",         M, "Band 4 — the conductive paste on a real solar panel's cells"),
		_make("Azurite",             "azurite",            M, "Band 4 — blue copper carbonate: azurite sky-blue paint"),
		_make("Lithium Ore",         "lithium_ore",        M, "Band 5 — spodumene; the lightest metal, the best battery"),
		_make("Clear Quartz Crystal","quartz_crystal",     G, "Band 5 — water-clear crystal; pure silicon for the best solar panels"),
		_make("Silicon",             "silicon",            G, "2 quartz + 1 charred wood (metal shop furnace) — quartz reduced with carbon, the heart of a solar cell"),
		_make("Portable Battery",    "portable_battery",   AP, "Copper + zinc + clay (a copper-zinc cell, all Band 1 finds) — a charged spare for your headlamp"),
		_make("Flat Battery",        "flat_battery",       AP, "A used-up portable battery — a solar panel recharges it at the surface (one per panel per sunny day)"),
		_make("Salt Battery",        "salt_battery",       AP, "Rock salt + graphite + steel sheet (sodium cell) — your headlamp runs much longer on it"),
		_make("Lithium Battery",     "lithium_battery",    AP, "Lithium + cobalt + nickel + graphite — the longest-running headlamp there is"),
		_make("Small Solar Panel",   "small_solar_panel",  AP, "Silicon + glass + copper contacts — at home it recharges a flat battery a day (less when it rains)"),
		_make("Cooling Coil",        "cooling_coil",       AP, "2 copper + 1 pipe — the cold part of a fridge"),
		_make("Solar Fridge",        "solar_fridge",       AP, "Solar panel + battery + cooling coil + 2 steel sheets + 2 insulation + glass — carry it out to a secret taproom or trail spot"),
		_make("Iron Pickaxe",        "iron_pickaxe",       AP, "3 iron bars + 1 plank — breaks HARD cave rock (kept, not used up)"),
		_make("Steel Pickaxe",       "steel_pickaxe",      AP, "3 stainless bars + 1 steel sheet + 1 plank — breaks the veined TOUGH rock deep down (and hard rock)"),
		_make("Echo Fork",           "echo_fork",          AP, "4 copper + 1 plank — strike it in the cave and wild yeast, or a metal you've already dug, rings back (kept, not used up)"),
		_make("Fine Echo Fork",      "echo_fork_fine",     AP, "Echo Fork + 2 stainless bars + 2 quartz — hears further, hears yeast one floor up and down, and names its flavor"),
		_make("Hammered Copper Bar Top", "hammered_copper_bar_top", AP, "8 copper + 2 limestone — warm patinated copper bar top with riveted brass trim"),
		_make("Slate & Copper-Inlay Bar Top", "slate_copper_inlay_bar_top", AP, "6 slate + 4 copper — dark cleft slate with flush copper channel strips"),
		_make("Veined Cave Marble Flight Rail", "veined_cave_marble_flight_rail", AP, "6 marble + 3 copper — polished cave marble with a recessed copper drip tray"),
		_make("Cave Rock Mosaic", "cave_rock_mosaic", AP, "4 slate + 3 marble + 2 quartz + 2 copper — geometric cave-stone mosaic"),
		_make("Raw Quartz & Copper Accents", "raw_quartz_copper_accents", AP, "4 quartz + 1 quartz crystal + 3 copper — backlit quartz sconce and hammered copper draft tower"),

		# ── Automation parts (scripts/automation/) ───────────────
		_make("Contact Level Sensor", "contact_level_sensor", AP, "1 stainless bar + 1 copper + 1 gasket — knows wet from dry; fit it at any height on a water tank"),
		_make("Empty Sensor",         "empty_level_sensor",   AP, "1 iron bar + 1 copper + 1 gasket — sits in a tank's outlet and stops the water before the pump pulls air"),
		_make("Radar Level Sensor",   "radar_level_sensor",   AP, "1 stainless bar + 2 copper + 1 silicon — reads how full a tank is; you set the levels"),
		_make("Welding Rod",          "welding_rod",          AP, "1 stainless bar makes 10 — welds pipe in place in the brewery, two joints to a rod"),
		_make("Automatic Valve",      "auto_valve",           AP, "1 valve + 1 copper + 1 iron bar — opens and closes when a control box says so"),
		_make("Control Box",          "control_box",          AP, "2 copper + 1 iron bar + 1 plank — listens to the sensors and works the valve"),
		_make("Bypass and Valve",     "bypass_valve",         AP, "3 pipes + 1 valve + 1 copper + 2 gaskets — joins a cleaning pathway's outlet to its return, so a tank can go round and mix"),
		_make("Pipe Heater",          "pipe_heater",          AP, "2 stainless bars + 2 copper + 1 pipe + 2 gaskets — heats what goes round a cleaning pathway"),
		_make("Conductivity Meter",   "conductivity_meter",   AP, "1 stainless bar + 1 copper + 1 graphite + 1 silicon — reads how strong the chemical going past it is"),
		_make("Temperature Meter",    "temperature_meter",    AP, "1 stainless bar + 1 copper — goes on any pipe or cleaning pathway; reads how hot what goes past it is"),
		_make("Flow Meter",           "flow_meter",           AP, "1 pipe + 1 copper + 1 spring — goes on any pipe or cleaning pathway; counts the gallons going past it"),
		_make("Turbidity Meter",      "turbidity_meter",      AP, "1 sight glass + 1 copper + 1 silicon — goes on any pipe or cleaning pathway; sees how cloudy what goes past it is"),
		_make("Diaphragm Pump",       "dosing_pump",          AP, "1 pipe + 1 spring + 1 copper + 1 gasket — pushes a small, exact amount every stroke; best for dosing chemical into a caustic or acid tank"),
		_make("Centrifugal Pump",     "centrifugal_pump",     AP, "2 iron bars + 2 copper + 1 pipe + 1 gasket — moves a lot and can't measure; best on a cleaning pathway"),
		_make("Lobe Pump",            "lobe_pump",            AP, "3 stainless bars + 2 copper + 1 pipe + 2 gaskets — a steady middling flow that doesn't mind a little air; washes with less water"),
		_make("Tank Heater",          "tank_heater",          AP, "1 heating coil + 1 copper + 1 gasket — keeps a caustic tank hot"),

		# ── Swing Panels ──────────────────────────────────────────
		# Each recipe produces ONE endpoint; you need TWO to make a working pair.
		# The overhead pipe is auto-generated — no extra materials needed for it.
		_make("Swing Panel (2-way)",  "swing_panel_2way", AP,
			"2 pathways — 2 steel sheets + 4 pipes + 2 valves + 4 gaskets + 2 tri-clamps"),
		_make("Swing Panel (4-way)",  "swing_panel_4way", AP,
			"4 pathways — 3 steel sheets + 6 pipes + 4 valves + 6 gaskets + 4 tri-clamps"),
		_make("Swing Panel (8-way)",  "swing_panel_8way", AP,
			"8 pathways — 5 steel sheets + 10 pipes + 8 valves + 10 gaskets + 8 tri-clamps"),
	]
	# wild volunteer saplings dug up in the forest → a greenhouse bed (user 11-27)
	for k in FruitDB.volunteer_keys():
		_items.append(_make("%s Sapling" % FruitDB.sapling_name(k), FruitDB.sapling_item(k), WP,
				"Dug up wild in the forest — won't survive the winter outside. Plant it in a greenhouse bed."))

static func all_items() -> Array:
	if _items.is_empty():
		_build()
	return _items

static func items_in_category(cat: int) -> Array:
	var out = []
	for i in all_items():
		if i.category == cat:
			out.append(i)
	return out

static func category_label(cat: int) -> String:
	match cat:
		Category.RAW_METAL:       return "Raw Metal"
		Category.RAW_WOOD:        return "Raw Wood"
		Category.RAW_STONE:       return "Raw Stone"
		Category.RAW_GLASS:       return "Raw Glass Mat."
		Category.METAL_PART:      return "Metal Part"
		Category.WOOD_PART:       return "Wood Part"
		Category.GLASS_PART:      return "Glass Part"
		Category.RUBBER_PART:     return "Rubber Part"
		Category.ADVANCED_PART:   return "Advanced Part"
	return "Item"
