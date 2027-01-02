# save_system.gd — Autoload singleton. Add as "SaveSystem"
#
# Supports 6 save slots (the last is the "KO-test" test save). Each slot is its own JSON file.
# The active_slot is set before save/load calls so other systems
# don't need to know which file is in use.
extends Node

## Slot 6 (index 5) is the "KO-test" test save (tools/make_ko_test_save.gd).
const MAX_SLOTS: int = 6
## Loading a save with this label stages a fresh boiled Pale Ale at the
## WHIRLPOOL step (TestSetup.stage_ko_test) — ready to whirlpool + knock out.
const KO_TEST_LABEL: String = "KO-test"
## Hidden slot for automated tests + the brewery bot — never shown on the title
## screen, so they can save/delete freely without touching a player's slot.
const BOT_SLOT: int = 9
const SAVE_DIR: String = "user://"
const SAVE_PREFIX: String = "liquid_bliss_slot_"
## Save format version, written into every save. Bump it when a change means old
## saves need converting, and add the conversion to _upgrade_save() so players'
## saves from earlier builds keep working.
const SAVE_VERSION: int = 2

## Path of the brewery scene. Scene-instance data (tanks, kegs, vessels…) only
## exists while this scene is loaded.
const BREWERY_SCENE_PATH: String = "res://scenes/main.tscn"

## Path of the sour warehouse scene. Its foeders + coolship only exist while it's
## loaded, so they get the same snapshot-on-exit / restore-on-entry treatment.
const SOUR_WAREHOUSE_SCENE_PATH: String = "res://scenes/sour_warehouse.tscn"

## Scene-instance keys owned by the sour warehouse scene.
## (barrel_pallets is separate from the brewery's "pallets" key so the two scenes
## don't clobber each other's cache.)
const SOUR_KEYS := ["foeders", "coolship", "barrel_pallets", "sour_bottler", "sour_blend_tank", "sour_case_pallets"]

## Keys whose values come from BREWERY scene-instance nodes — only valid while the
## brewery is loaded. They're cached in _pending_scene_data so the brewery's live
## state survives a scene change (e.g. stepping outside to the farm) and a save made
## from another scene doesn't overwrite the tanks with empty data.
## NOTE: taproom_furniture is deliberately NOT here — it's owned by the taproom
## scene and is handled on its own so a brewery save can't blank it (and vice versa).
const BREWERY_EQUIP_KEYS := [
	"brewhouse_manager", "grain_out_pending", "grain_out_days_waiting",
	"fermentor_tanks", "bright_tanks", "vessels", "connectable_parts",
	"beer_kegs", "yeast_kegs", "pallets", "filters",
	"brewhouses", "brewhouse_primary_pos", "brewhouse_primary_mill",
	"brewhouse_primary_paint", "brewhouse_primary_size", "brewhouse_primary_sold",
]

# Which slot is currently being played (0, 1, or 2). Set by the title screen.
var active_slot: int = -1
## Optional name shown on the slot button (test saves, e.g. "Test: driving"). Kept across saves.
var save_label: String = ""
## Set when the "KO-test" slot is loaded; main_scene consumes it (once) to stage
## a boiled Pale Ale at the WHIRLPOOL step.
var ko_test_pending: bool = false

## Names that changed after players may already have saved them. Applied to a save's
## text as it is read, so past awards, unlocked stamps and finished labels all follow.
const RENAMED := {
	"Kölsh FEST": "Kölsch FEST",
	"award_kolsh_fest": "award_kolsch_fest",
	"Dark Arts Cup": "Midnight Malt Cup",
	"award_dark_arts_cup_": "award_midnight_malt_cup_",
	# "GABC" is short enough to be somebody's beer name, so only award and calendar records match.
	"\"event\":\"GABC\"": "\"event\":\"Stars & Steins Cup\"",
	"\"title\":\"GABC\"": "\"title\":\"Stars & Steins Cup\"",   # calendar notes
	":GABC\":": ":Stars & Steins Cup\":",
	"award_gabc_": "award_stars_and_steins_cup_",
}

static func update_old_names(text: String) -> String:
	for old in RENAMED:
		text = text.replace(old, RENAMED[old])
	return text

# ─── Path helpers ───────────────────────────────────────────────────────────
func _slot_path(slot: int) -> String:
	return SAVE_DIR + SAVE_PREFIX + str(slot) + ".json"

# ─── Slot metadata (for the title-screen slot picker) ───────────────────────
# Returns a Dictionary with preview info, or null if the slot is empty.
func get_slot_info(slot: int) -> Variant:
	var path = _slot_path(slot)
	if not FileAccess.file_exists(path):
		return null
	var file = FileAccess.open(path, FileAccess.READ)
	if not file:
		return null
	var text = file.get_as_text()
	file.close()
	var data = JSON.parse_string(text)
	if data == null:
		return null
	return {
		"player_name":  data.get("player_name", "Brewer"),
		"brewery_name": data.get("brewery_name", "Liquid Bliss"),
		"day":          data.get("day", 1),
		"month":        data.get("month", 3),
		"year":         data.get("year", 1),
		"money":        data.get("money", 1_000_000.0),
		"save_label":   data.get("save_label", ""),
	}

# Returns true if the slot has a save file.
func slot_exists(slot: int) -> bool:
	return FileAccess.file_exists(_slot_path(slot))

## Reads the active slot's full save dictionary WITHOUT applying it.
## Used by the taproom to mirror the brewery's saved tank layout. Returns {}.
func read_active_save_data() -> Dictionary:
	if active_slot < 0:
		return {}
	var path := _slot_path(active_slot)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	var text := file.get_as_text()
	file.close()
	var data = JSON.parse_string(update_old_names(text))
	return data if data is Dictionary else {}

# ─── Save ───────────────────────────────────────────────────────────────────
func save_game() -> void:
	if active_slot < 0 or (active_slot >= MAX_SLOTS and active_slot != BOT_SLOT):
		push_warning("[SaveSystem] No active slot set — cannot save.")
		return
	var data = {}
	data["save_version"] = SAVE_VERSION

	# ── Core managers ────────────────────────────────────────────────────────
	var tm = get_node_or_null("/root/TimeManager")
	var em = get_node_or_null("/root/EconomyManager")
	var gm = get_node_or_null("/root/GameManager")
	if tm:
		data["day"]   = tm.day
		data["month"] = tm.month
		data["year"]  = tm.year
		data["hour"]  = tm.hour
	if em:
		data["money"] = em.money
		data["saturday_sales"] = em.saturday_sales.duplicate()
	if gm:
		data["player_name"]      = gm.player_name
		data["brewery_name"]     = gm.brewery_name
		data["farm_name"]        = gm.farm_name
		data["brewery_logo"]     = gm.brewery_logo
		data["fest_look"]        = gm.fest_look
		data["brand_color"]      = gm.brand_color.to_html()
		data["bar_style"]        = gm.bar_style
		data["taproom_wall_decor"] = gm.taproom_wall_decor
		data["taproom_cave_decor"] = gm.taproom_cave_decor
		data["taproom_table_plants"] = gm.taproom_table_plants
		data["desk_style"]       = gm.desk_style
		data["computer_style"]   = gm.computer_style
		data["radio_style"]      = gm.radio_style
		data["livery_palette"]   = gm.livery_palette
		data["saved_logos"]      = gm.saved_logos
		data["unlocked_award_stamps"] = gm.unlocked_award_stamps
		data["gauge_style"]      = gm.gauge_style
		data["starting_borough"] = gm.starting_borough
		data["bar_pint_capacity"] = gm.bar_pint_capacity
		data["serving_slots"] = gm.serving_slots
	if save_label != "":
		data["save_label"] = save_label
	# Player's brewer appearance (character creator).
	var pl_save = get_node_or_null("/root/PlayerLook")
	if pl_save and pl_save.has_method("to_dict"):
		data["player_look"] = pl_save.to_dict()
	data["tank_view"] = TankView.get_save_data()

	# ── Autoload singletons with get_save_data() ────────────────────────────
	# Each key maps to an autoload name. We call get_save_data() if available.
	var _autoloads := {
		"brew_log":               "/root/BrewLog",
		"yeast_knowledge":        "/root/YeastKnowledge",
		"flavor_knowledge":       "/root/FlavorKnowledge",
		"farm_knowledge":         "/root/FarmKnowledge",
		"hop_knowledge":          "/root/HopKnowledge",
		"xp_system":              "/root/XPSystem",
		"learned_styles":         "/root/LearnedStyles",
		"recipe_library":         "/root/RecipeLibrary",
		"calendar_events":        "/root/CalendarEvents",
		"farming_plan":           "/root/FarmingPlan",
		"farm_state":             "/root/FarmState",
		"day_plan":               "/root/DayPlan",
		"nursery":                "/root/NurseryState",
		"watershed":              "/root/WatershedManager",
		"hop_harvest_sop":        "/root/HopHarvestSOP",
		"brewing_habits":         "/root/BrewingHabits",
		"resource_priority":      "/root/ResourcePriority",
		"malt_house":             "/root/MaltHouseState",
		"flaking":                "/root/FlakingState",
		"pelletizer":             "/root/PelletizerState",
		"pellet_press":           "/root/PelletPressState",
		"hop_extractor":          "/root/HopExtractState",
		"silos":                  "/root/SiloManager",
		"malting_priority":       "/root/MaltingPriority",
		"flaking_priority":       "/root/FlakingPriority",
		"hop_pelletizing_priority": "/root/HopPelletizingPriority",
		"hop_extract_priority":   "/root/HopExtractPriority",
		"charring_automation":    "/root/CharringAutomation",
		"yeast_prop":             "/root/YeastPropagation",
		"sour_transfer":          "/root/SourTransfer",
		"weather":                "/root/WeatherManager",
		"crafting_inventory":     "/root/CraftingInventory",
		"packaged_beer_inventory":"/root/PackagedBeerInventory",
		"floor_inventory":        "/root/FloorInventory",
		"brewhouse_loadout":      "/root/BrewhouseLoadout",
		"ingredient_inventory":   "/root/IngredientInventory",
		"weighed_batches":        "/root/WeighedBatches",
		"yeast_inventory":        "/root/YeastInventory",
		"parts_inventory":        "/root/PartsInventory",
		"cip_supplies":           "/root/CipSupplies",
		"co2_supply":             "/root/Co2Supply",
		"messes":                 "/root/MessManager",
		"parts_build_library":    "/root/PartsBuildLibrary",
		"brewers_notebook":       "/root/BrewersNotebook",
		"brewery_reputation":     "/root/BreweryReputation",
		"flagship_tracker":       "/root/FlagshipTracker",
		"cup_tracker":            "/root/CupTracker",
		"sales_demand":           "/root/SalesDemand",
		"malt_supply":            "/root/MaltSupplyState",
		"malt_storage":           "/root/MaltStorage",
		"hop_supply":             "/root/HopSupplyState",
		"flavor_supply":          "/root/FlavorSupplyState",
		"venue_accounts":         "/root/VenueAccounts",
		"delivery_routes":        "/root/DeliveryRoutes",
		"sku_lineup":             "/root/SkuLineup",
		"beer_stats":             "/root/BeerStats",
		"fixture_mover":          "/root/FixtureMover",
		"site_grid":              "/root/SiteGrid",
		"forest":                 "/root/ForestState",
		"charring_pit":           "/root/CharringPitState",
		"cave":                   "/root/CaveState",
		"cave_airline":           "/root/CaveAirline",
		"glassblowing_skill":     "/root/GlassblowingSkill",
		"chopping_skill":         "/root/ChoppingSkill",
		"woodworking":            "/root/WoodworkingState",
		"metal_shop":             "/root/MetalShopState",
		"glass_station":          "/root/GlassStationState",
		"glass_auto_shape":       "/root/GlassAutoShapeState",
		"learning_system":        "/root/LearningSystem",
		"research_state":         "/root/ResearchState",
		"staff_roster":           "/root/StaffRoster",
		"hiring_state":           "/root/HiringState",
		"weekly_plan":            "/root/WeeklyPlan",
		"social_media":           "/root/SocialMediaState",
		"social_feed":            "/root/SocialFeed",
		"brewer_relations":       "/root/BrewerRelations",
		"collaboration":          "/root/CollaborationState",
		"lessons":                "/root/LessonRunner",
		"brew_town_usa":          "/root/BrewTownUSA",
		"fest_hosts":             "/root/FestHosts",
		"fest_day":               "/root/FestDay",
		"fest_morning":           "/root/FestMorning",
		"brewery_openings":       "/root/BreweryOpenings",
		"skill_tree_progress":    "/root/SkillTreeProgress",
		"taproom_events":         "/root/TaproomEventsState",
		"bookkeeping":            "/root/BookkeepingState",
		"auctions":               "/root/AuctionsState",
		"tap_lines":              "/root/TapLineState",
		"inspections":            "/root/InspectionState",
		"pumps":                  "/root/PumpState",
		"moonshine":              "/root/MoonshineState",
		"distillery":             "/root/DistilleryState",
		"water":                  "/root/WaterState",
		"trails":                 "/root/TrailState",
		"patio":                  "/root/PatioState",
		"forest_life":            "/root/ForestLife",
		"forest_plants":          "/root/ForestPlants",
		"forest_map":             "/root/ForestMapState",
		"cave_cellar":            "/root/CaveCellarState",
		"carry":                  "/root/CarryState",
		"greenhouse":             "/root/GreenhouseState",
		"pantry":                 "/root/PantryState",
		"cave_freight":           "/root/CaveFreight",
		"cave_seasons":           "/root/CaveSeasons",
		"paint":                  "/root/PaintState",
		"headlamp":               "/root/HeadlampState",
		"cellar_loops":           "/root/CellarLoops",
	}
	for key in _autoloads:
		var node = get_node_or_null(_autoloads[key])
		if node and node.has_method("get_save_data"):
			data[key] = node.get_save_data()

	# ── Scene-instance nodes (tanks, kegs, vessels, foeders, furniture…) ─────
	# These live on scene nodes that only exist while their scene is loaded. We
	# keep a persistent cache (_pending_scene_data) so saving from ANY scene writes
	# the latest known state for every scene — not just the one we're standing in.
	# First refresh the cache from whatever scene we're currently in:
	snapshot_scene_data()
	# Then write every cached scene-instance key to disk:
	for k in BREWERY_EQUIP_KEYS:
		if _pending_scene_data.has(k):
			data[k] = _pending_scene_data[k]
	for k in SOUR_KEYS:
		if _pending_scene_data.has(k):
			data[k] = _pending_scene_data[k]
	# Taproom furniture is owned by the taproom scene: gather it live if the manager
	# is in this scene, otherwise fall back to the cache.
	var tf := _gather_taproom_furniture()
	if not tf.is_empty():
		data["taproom_furniture"] = tf
	elif _pending_scene_data.has("taproom_furniture"):
		data["taproom_furniture"] = _pending_scene_data["taproom_furniture"]

	# ── Write to disk ────────────────────────────────────────────────────────
	var file = FileAccess.open(_slot_path(active_slot), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))
		file.close()
		print("[SaveSystem] Game saved to slot %d. Data keys: %s" % [active_slot, str(data.keys())])

## True when the brewery scene (main.tscn) is the active scene, so its tanks,
## kegs and vessels are present in the tree and safe to read.
func _is_brewery_loaded() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == BREWERY_SCENE_PATH

## True when the sour warehouse scene is active (its foeders + coolship exist).
func _is_sour_warehouse_loaded() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == SOUR_WAREHOUSE_SCENE_PATH

## Capture the CURRENT scene's live state into the cache so it survives a scene
## change. Call this BEFORE leaving a scene (stepping outside, quitting to menu).
## Handles the brewery and the sour warehouse; a no-op in other scenes, so it's
## safe to call from any transition.
func snapshot_scene_data() -> void:
	if _is_brewery_loaded():
		var scene_data := _gather_scene_data()
		for k in scene_data:
			_pending_scene_data[k] = scene_data[k]
		print("[SaveSystem] Brewery snapshot captured (%d FMTs, %d BBTs)." % [
			get_tree().get_nodes_in_group("fermentor_tanks").size(),
			get_tree().get_nodes_in_group("bright_tanks").size()])
	elif _is_sour_warehouse_loaded():
		var sour_data := _gather_sour_data()
		for k in sour_data:
			_pending_scene_data[k] = sour_data[k]
		print("[SaveSystem] Sour warehouse snapshot captured (%d foeders)." %
			get_tree().get_nodes_in_group("foeders").size())

## Gathers all scene-instance state from the CURRENT tree into a dictionary.
## Only meaningful while the brewery is loaded. Returns brewery-equipment keys
## plus taproom_furniture.
func _gather_scene_data() -> Dictionary:
	var data: Dictionary = {}

	# BrewhouseManager — full brew state. Each rig owns its manager (concurrent
	# brews); the PRIMARY rig's manager saves under this legacy key, and each bought
	# rig's manager is saved inside its brewhouses[] entry below.
	var bm = null
	for _s in get_tree().get_nodes_in_group("brewhouse_site"):
		if _s.get("is_primary") and _s.has_method("manager"):
			bm = _s.manager()
			break
	if bm == null:
		var bm_nodes = get_tree().get_nodes_in_group("brewhouse_manager")
		bm = bm_nodes[0] if not bm_nodes.is_empty() else null
	if bm != null and bm.has_method("get_save_data"):
		data["brewhouse_manager"] = bm.get_save_data()
		# Keep legacy keys for backward compat
		data["grain_out_pending"] = bm.grain_out_pending
		data["grain_out_days_waiting"] = bm.grain_out_days_waiting

	# Fermentor tanks — save each by tank_id
	var fmt_data: Array = []
	var fmt_group = get_tree().get_nodes_in_group("fermentor_tanks")
	print("[SaveSystem] Found %d fermentor tanks in group." % fmt_group.size())
	for fmt in fmt_group:
		if fmt.has_method("get_save_data"):
			var d = fmt.get_save_data()
			fmt_data.append(d)
			print("[SaveSystem]   FMT #%d: state=%d, recipe='%s', bbl=%.1f" % [
				d.get("tank_id", -1), d.get("state", 0), d.get("recipe_name", ""), d.get("current_bbl", 0.0)])
	# Fallback: scan for FermentorTank class instances
	if fmt_data.is_empty():
		var scene_root = get_tree().current_scene
		if scene_root:
			var found = _find_fermentor_tanks(scene_root)
			print("[SaveSystem] Fallback: found %d FermentorTank instances." % found.size())
			for node in found:
				if node.has_method("get_save_data"):
					fmt_data.append(node.get_save_data())
	data["fermentor_tanks"] = fmt_data

	# Bright tanks — save each by tank_id
	var bbt_data: Array = []
	var bbt_group = get_tree().get_nodes_in_group("bright_tanks")
	print("[SaveSystem] Found %d bright tanks in group." % bbt_group.size())
	for bbt in bbt_group:
		if bbt.has_method("get_save_data"):
			var d = bbt.get_save_data()
			bbt_data.append(d)
			print("[SaveSystem]   BBT #%d: state=%d, pints=%.0f" % [
				d.get("tank_id", -1), d.get("state", 0), d.get("pints_remaining", 0.0)])
	if bbt_data.is_empty():
		var scene_root = get_tree().current_scene
		if scene_root:
			var found = _find_bright_tanks(scene_root)
			print("[SaveSystem] Fallback: found %d BrightTank instances." % found.size())
			for node in found:
				if node.has_method("get_save_data"):
					bbt_data.append(node.get_save_data())
	data["bright_tanks"] = bbt_data

	# Vessels (mash tun, kettle, etc.) — save each by vessel_key
	var vessel_data: Array = []
	var vessel_group = get_tree().get_nodes_in_group("vessels")
	print("[SaveSystem] Found %d vessels in group." % vessel_group.size())
	for v in vessel_group:
		if v.has_method("get_save_data"):
			vessel_data.append(v.get_save_data())
	data["vessels"] = vessel_data

	# Filters (DE / cross-flow / centrifuge) — persist floor position + clean state
	# so a moved filter keeps its spot across scene changes and saves. Keyed by
	# filter_kind + filter_id on restore.
	var filter_data: Array = []
	for f in get_tree().get_nodes_in_group("filters"):
		if f.has_method("get_save_data"):
			filter_data.append(f.get_save_data())
	data["filters"] = filter_data

	# Bought (dynamic) brewhouses — size + position. The primary/OG brewhouse is
	# hand-placed in the scene, so it isn't saved here unless it was sold and
	# another rig was promoted.
	var bh_list: Array = []
	var primary_alive := false
	for site in get_tree().get_nodes_in_group("brewhouse_site"):
		if site.get("is_primary"):
			primary_alive = true
			data["brewhouse_primary_pos"] = [site.position.x, site.position.y]
			data["brewhouse_primary_mill"] = String(site.mill_type)
			data["brewhouse_primary_paint"] = site.get("paint")
			data["brewhouse_primary_size"] = int(site.size_bbl)
			continue
		if site.get_meta("is_dynamic", false) or not site.get("is_primary"):
			var _entry := {"size_bbl": int(site.size_bbl),
				"position_x": site.position.x, "position_y": site.position.y,
				"mill_type": String(site.mill_type),
				"paint": site.get("paint")}
			# This rig's own manager brew state (concurrent brews persist per rig).
			if site.has_method("manager"):
				var _m = site.manager()
				if _m != null and _m.has_method("get_save_data"):
					_entry["manager"] = _m.get_save_data()
			bh_list.append(_entry)
	data["brewhouse_primary_sold"] = not primary_alive
	data["brewhouses"] = bh_list

	# Connectable parts (pipes, valves, couplers, etc.) — player-placed
	var parts_data: Array = []
	var parts_group = get_tree().get_nodes_in_group("connectable_parts")
	print("[SaveSystem] Found %d connectable parts in group." % parts_group.size())
	for p in parts_group:
		if p.has_method("get_save_data"):
			parts_data.append(p.get_save_data())
	data["connectable_parts"] = parts_data

	# Damageable equipment (wort pump, mash-tun rakes…) — save each by equipment_id
	var equip_data: Array = []
	for e in get_tree().get_nodes_in_group("damageable_equipment"):
		if e.has_method("get_save_data"):
			equip_data.append(e.get_save_data())
	data["damageable_equipment"] = equip_data

	# Beer kegs — dynamically spawned by KegStorageManager, save each by keg_id
	var beer_keg_data: Array = []
	var beer_keg_group = get_tree().get_nodes_in_group("beer_kegs")
	print("[SaveSystem] Found %d beer kegs in group." % beer_keg_group.size())
	for bk in beer_keg_group:
		if bk.has_method("get_save_data"):
			var d = bk.get_save_data()
			beer_keg_data.append(d)
			if int(d.get("state", 0)) != 0:  # not EMPTY
				print("[SaveSystem]   BeerKeg #%d: state=%d, pints=%.0f, recipe='%s'" % [
					d.get("keg_id", -1), d.get("state", 0), d.get("pints_in_keg", 0.0),
					d.get("batch_data", {}).get("recipe_name", "")])
	data["beer_kegs"] = beer_keg_data

	# Yeast kegs — scene-placed, save each by keg_id
	var yeast_keg_data: Array = []
	var yeast_keg_group = get_tree().get_nodes_in_group("yeast_kegs")
	print("[SaveSystem] Found %d yeast kegs in group." % yeast_keg_group.size())
	for yk in yeast_keg_group:
		if yk.has_method("get_save_data"):
			yeast_keg_data.append(yk.get_save_data())
	data["yeast_kegs"] = yeast_keg_data

	# Pallets — home keg/empties pallets AND dynamic full-case pallets. Saving
	# these persists the player's cases (case pallets weren't saved at all before).
	var pallet_data: Array = []
	var pallet_group = get_tree().get_nodes_in_group("pallets")
	print("[SaveSystem] Found %d pallets in group." % pallet_group.size())
	for pal in pallet_group:
		if pal.has_method("get_save_data"):
			pallet_data.append(pal.get_save_data())
	data["pallets"] = pallet_data

	# ── Taproom furniture layout ─────────────────────────────────────────────
	var tf := _gather_taproom_furniture()
	if not tf.is_empty():
		data["taproom_furniture"] = tf

	return data

## Reads the placed-furniture layout from whatever scene currently hosts the
## TaproomFurnitureManager. Returns [] when no manager is present (e.g. outside).
func _gather_taproom_furniture() -> Array:
	var fm_nodes = get_tree().get_nodes_in_group("taproom_furniture_manager")
	if not fm_nodes.is_empty():
		var fm = fm_nodes[0]
		if fm.has_method("get_placed_furniture_data"):
			return fm.get_placed_furniture_data()
	# Fallback: check by node name if not in group
	var scene_root = get_tree().current_scene
	if scene_root:
		var fm = scene_root.get_node_or_null("TaproomFurnitureManager")
		if fm and fm.has_method("get_placed_furniture_data"):
			return fm.get_placed_furniture_data()
	return []

## Gathers the sour warehouse's live state (foeders + coolship) from the CURRENT
## tree. Only meaningful while the sour warehouse is loaded.
func _gather_sour_data() -> Dictionary:
	var data: Dictionary = {}
	var foeder_data: Array = []
	for f in get_tree().get_nodes_in_group("foeders"):
		if f.has_method("get_save_data"):
			foeder_data.append(f.get_save_data())
	data["foeders"] = foeder_data
	# Single coolship per warehouse — save the first found.
	for cs in get_tree().get_nodes_in_group("coolships"):
		if cs.has_method("get_save_data"):
			data["coolship"] = cs.get_save_data()
			break
	# Barrel racks (each holds 2 barrels with their own beer + aging).
	var barrel_data: Array = []
	for bp in get_tree().get_nodes_in_group("barrel_pallets"):
		if bp.has_method("get_save_data"):
			barrel_data.append(bp.get_save_data())
	data["barrel_pallets"] = barrel_data
	# Sour bottler (PackagingLine) — position so a moved line reloads in place.
	var bottler_data: Array = []
	for pl in get_tree().get_nodes_in_group("packaging_lines"):
		if pl.has_method("get_save_data"):
			bottler_data.append(pl.get_save_data())
	data["sour_bottler"] = bottler_data
	# Case pallets in the warehouse (bottles conditioning, empties) — never the
	# barrel racks (their own key above).
	var case_data: Array = []
	for p in get_tree().get_nodes_in_group("pallets"):
		if p is BarrelPallet or not p.has_method("get_save_data") or not (p as Node).is_inside_tree():
			continue
		case_data.append(p.get_save_data())
	data["sour_case_pallets"] = case_data
	# Sour Blending Tank (one per warehouse).
	for bt in get_tree().get_nodes_in_group("sour_blend_tanks"):
		if bt.has_method("get_save_data"):
			data["sour_blend_tank"] = bt.get_save_data()
			break
	return data

## Returns the saved state for a foeder by id (for self-restore in foeder._ready),
## or {} if none cached.
func get_pending_foeder_data(foeder_id: int) -> Dictionary:
	for d in _pending_scene_data.get("foeders", []):
		if int(d.get("foeder_id", -1)) == foeder_id:
			return d
	return {}

## Saved case pallets of the sour warehouse (sour_warehouse_scene restores them).
func get_pending_sour_case_pallets() -> Array:
	var a = _pending_scene_data.get("sour_case_pallets", [])
	return a if a is Array else []

## Sealed, conditioned sour bottles leave the warehouse through its hatch: the
## pallet is added to the BREWERY's cached pallets, next to its empty-bottle
## pallet, and appears there the next time the brewery loads. Returns where.
func ship_pallet_to_brewery(pd: Dictionary) -> Vector2:
	var list: Array = _pending_scene_data.get("pallets", [])
	var base := Vector2(420, 420)
	var n := 0
	for d in list:
		if str(d.get("name", "")) == "EmptyBottlesPallet":
			base = Vector2(float(d.get("position_x", base.x)), float(d.get("position_y", base.y)))
		if str(d.get("name", "")).begins_with("SourBottles_"):
			n += 1
	var pos := base + Vector2(110.0 * float(n % 4), 120.0 + 110.0 * float(n / 4))
	var out := pd.duplicate(true)
	out.erase("stacked_on")
	out["name"] = "SourBottles_%d_%d" % [n, Time.get_ticks_msec() % 1000000]
	out["position_x"] = pos.x
	out["position_y"] = pos.y
	list.append(out)
	_pending_scene_data["pallets"] = list
	return pos

## Returns the saved Sour Blending Tank state (self-restore in _ready), or {}.
func get_pending_sour_blend_tank_data() -> Dictionary:
	var d = _pending_scene_data.get("sour_blend_tank", {})
	return d if d is Dictionary else {}

## Biggest brewhouse in the last brewery snapshot (BBL), 0 if there isn't one yet.
func get_pending_max_brewhouse_bbl() -> int:
	var best := 0
	if not bool(_pending_scene_data.get("brewhouse_primary_sold", false)):
		best = int(_pending_scene_data.get("brewhouse_primary_size", 0))
	for bh in _pending_scene_data.get("brewhouses", []):
		best = maxi(best, int(bh.get("size_bbl", 0)))
	return best

## The roof tanks (RoofTank) in the last brewery snapshot: their saved data + "kind" ("fv" / "bbt").
func get_pending_roof_tanks() -> Array:
	var out: Array = []
	for list in [["fermentor_tanks", "fv"], ["bright_tanks", "bbt"]]:
		for d in _pending_scene_data.get(list[0], []):
			if TankFarm.is_outdoor_or_roof_tank(int(d.get("capacity_bbl", 0))) and d.has("position_x") and d.has("footprint_tiles"):
				var t: Dictionary = d.duplicate()
				t["kind"] = list[1]
				out.append(t)
	return out

## Returns the saved coolship state (for self-restore in coolship._ready), or {}.
func get_pending_coolship_data() -> Dictionary:
	var d = _pending_scene_data.get("coolship", {})
	return d if d is Dictionary else {}

## Returns the saved state for a barrel rack by node name (for self-restore in
## barrel_pallet._ready), or {} if none cached.
func get_pending_barrel_pallet_data(pallet_name: String) -> Dictionary:
	for d in _pending_scene_data.get("barrel_pallets", []):
		if str(d.get("name", "")) == pallet_name:
			return d
	return {}

## Returns the saved state for a packaging line by node name (for self-restore in
## packaging_line._ready), or {} if none cached. Only the sour-warehouse bottler
## is cached here; brewery lines get {} and keep their scene-placed position.
func get_pending_packaging_line_data(line_node_name: String) -> Dictionary:
	for d in _pending_scene_data.get("sour_bottler", []):
		if str(d.get("name", "")) == line_node_name:
			return d
	return {}

# ─── Load ───────────────────────────────────────────────────────────────────
# Phase 1: load_game() restores autoloads (called BEFORE scene change).
# Phase 2: load_scene_data() restores scene nodes (called AFTER main.tscn loads).
# The save data is cached in _pending_scene_data between phases.
var _pending_scene_data: Dictionary = {}

## Brings a save from an older build up to SAVE_VERSION. Saves made before
## versioning count as version 0. Add one step per version bump, e.g.
##     if from < 2: data["new_thing"] = default_value
func _upgrade_save(data: Dictionary) -> Dictionary:
	var from: int = int(data.get("save_version", 0))
	# v2: saved livery swatches gained a ROYGBIV set and the game's house colours.
	# Keep every colour the player already saved; append any starter that is missing.
	if from < 2:
		var pal = data.get("livery_palette", null)
		if pal is Array:
			data["livery_palette"] = LiveryPalette.merge_starters(pal)
	data["save_version"] = SAVE_VERSION
	return data

func load_game() -> bool:
	if active_slot < 0 or (active_slot >= MAX_SLOTS and active_slot != BOT_SLOT):
		push_warning("[SaveSystem] No active slot set — cannot load.")
		return false
	var path = _slot_path(active_slot)
	if not FileAccess.file_exists(path):
		return false
	var file = FileAccess.open(path, FileAccess.READ)
	if not file:
		return false
	var text = file.get_as_text()
	file.close()
	var data = JSON.parse_string(update_old_names(text))
	if data == null:
		return false
	if data is Dictionary:
		data = _upgrade_save(data)
	save_label = str(data.get("save_label", ""))
	# KO-test slot: stage a fresh boiled Pale Ale once the brewery is up.
	ko_test_pending = save_label == KO_TEST_LABEL

	# ── Core managers ────────────────────────────────────────────────────────
	var tm = get_node_or_null("/root/TimeManager")
	var em = get_node_or_null("/root/EconomyManager")
	var gm = get_node_or_null("/root/GameManager")
	TankView.load_save_data(data.get("tank_view", {}))
	if tm:
		# Restore the CURRENT date directly. start_day/month/year are the
		# campaign's start date (new-game setup + LessonRunner.game_day());
		# start_time() never copies them on a load, so writing the saved date
		# there left the calendar at Jan 1, Year 1 and game_day() negative.
		tm.day         = clampi(int(data.get("day", 1)), 1, tm.DAYS_PER_MONTH)
		tm.month       = clampi(int(data.get("month", 3)), 1, tm.MONTHS_PER_YEAR)
		tm.year        = maxi(int(data.get("year", 1)), 1)
		tm.current_season = tm._calculate_season()
		tm.start_hour  = clampi(int(data.get("hour", 6)), 0, 23)
		tm.hour        = clampi(int(data.get("hour", 6)), 0, 23)
		# the clock's minutes too, so anything reading the time before the brewery starts the clock
		# (e.g. loading straight into a drive) sees the saved hour, not midnight
		tm.minute_of_day = tm.hour * 60.0
		tm._day_timer = (tm.hour / 24.0) * tm.REAL_SECONDS_PER_DAY
	if em:
		em.money = data.get("money", 1_000_000.0)  # TEMP: testing fallback (was 5000)
		em.saturday_sales = {}
		var sats: Dictionary = data.get("saturday_sales", {})
		for d in sats:                    # (saved as text keys)
			em.saturday_sales[int(d)] = float(sats[d])
	if gm:
		gm.player_name = data.get("player_name", "Brewer")
		gm.brewery_name = data.get("brewery_name", "Liquid Bliss")
		gm.farm_name = data.get("farm_name", "")
		gm.brewery_logo = data.get("brewery_logo", {})
		gm.fest_look = data.get("fest_look", {})
		gm.brand_color = Color.from_string(str(data.get("brand_color", "")), gm.brand_color)
		gm.bar_style = str(data.get("bar_style", "rustic"))
		var wd = data.get("taproom_wall_decor", [])
		gm.taproom_wall_decor = (wd as Array).duplicate(true) if wd is Array else []
		var cd = data.get("taproom_cave_decor", [])
		gm.taproom_cave_decor = (cd as Array).duplicate(true) if cd is Array else []
		if gm.has_signal("cave_decor_changed"):
			gm.cave_decor_changed.emit()
		gm.wall_decor_changed.emit()
		var tpl = data.get("taproom_table_plants", {})
		gm.taproom_table_plants = (tpl as Dictionary).duplicate(true) if tpl is Dictionary else {}
		gm.table_plants_changed.emit()
		gm.desk_style = str(data.get("desk_style", "steel"))
		gm.computer_style = str(data.get("computer_style", "retro"))
		gm.radio_style = str(data.get("radio_style", "tape"))
		gm.livery_palette = data.get("livery_palette", gm.livery_palette)
		gm.saved_logos = data.get("saved_logos", gm.saved_logos)
		var stamps = data.get("unlocked_award_stamps", [])
		gm.unlocked_award_stamps = (stamps as Array).duplicate() if stamps is Array else []
		gm.gauge_style = data.get("gauge_style", {})
		gm.starting_borough = clampi(int(data.get("starting_borough", 3)), 0, 4)
		# serving station slots drive the capacity; older saves derive it (5 pints = 1 slot)
		gm.serving_slots = int(data.get("serving_slots", ceili(float(data.get("bar_pint_capacity", 5)) / 5.0)))
	# Player's brewer appearance (character creator).
	var pl_load = get_node_or_null("/root/PlayerLook")
	if pl_load and pl_load.has_method("from_dict"):
		pl_load.from_dict(data.get("player_look", {}))

	# ── Autoload singletons ──────────────────────────────────────────────────
	var _autoloads := {
		"brew_log":               "/root/BrewLog",
		"yeast_knowledge":        "/root/YeastKnowledge",
		"flavor_knowledge":       "/root/FlavorKnowledge",
		"farm_knowledge":         "/root/FarmKnowledge",
		"hop_knowledge":          "/root/HopKnowledge",
		"xp_system":              "/root/XPSystem",
		"learned_styles":         "/root/LearnedStyles",
		"recipe_library":         "/root/RecipeLibrary",
		"calendar_events":        "/root/CalendarEvents",
		"farming_plan":           "/root/FarmingPlan",
		"farm_state":             "/root/FarmState",
		"day_plan":               "/root/DayPlan",
		"nursery":                "/root/NurseryState",
		"watershed":              "/root/WatershedManager",
		"hop_harvest_sop":        "/root/HopHarvestSOP",
		"brewing_habits":         "/root/BrewingHabits",
		"resource_priority":      "/root/ResourcePriority",
		"malt_house":             "/root/MaltHouseState",
		"flaking":                "/root/FlakingState",
		"pelletizer":             "/root/PelletizerState",
		"pellet_press":           "/root/PelletPressState",
		"hop_extractor":          "/root/HopExtractState",
		"silos":                  "/root/SiloManager",
		"malting_priority":       "/root/MaltingPriority",
		"flaking_priority":       "/root/FlakingPriority",
		"hop_pelletizing_priority": "/root/HopPelletizingPriority",
		"hop_extract_priority":   "/root/HopExtractPriority",
		"charring_automation":    "/root/CharringAutomation",
		"yeast_prop":             "/root/YeastPropagation",
		"sour_transfer":          "/root/SourTransfer",
		"weather":                "/root/WeatherManager",
		"crafting_inventory":     "/root/CraftingInventory",
		"packaged_beer_inventory":"/root/PackagedBeerInventory",
		"floor_inventory":        "/root/FloorInventory",
		"brewhouse_loadout":      "/root/BrewhouseLoadout",
		"ingredient_inventory":   "/root/IngredientInventory",
		"weighed_batches":        "/root/WeighedBatches",
		"yeast_inventory":        "/root/YeastInventory",
		"parts_inventory":        "/root/PartsInventory",
		"cip_supplies":           "/root/CipSupplies",
		"co2_supply":             "/root/Co2Supply",
		"messes":                 "/root/MessManager",
		"parts_build_library":    "/root/PartsBuildLibrary",
		"brewers_notebook":       "/root/BrewersNotebook",
		"brewery_reputation":     "/root/BreweryReputation",
		"flagship_tracker":       "/root/FlagshipTracker",
		"cup_tracker":            "/root/CupTracker",
		"sales_demand":           "/root/SalesDemand",
		"malt_supply":            "/root/MaltSupplyState",
		"malt_storage":           "/root/MaltStorage",
		"hop_supply":             "/root/HopSupplyState",
		"flavor_supply":          "/root/FlavorSupplyState",
		"venue_accounts":         "/root/VenueAccounts",
		"delivery_routes":        "/root/DeliveryRoutes",
		"sku_lineup":             "/root/SkuLineup",
		"beer_stats":             "/root/BeerStats",
		"fixture_mover":          "/root/FixtureMover",
		"site_grid":              "/root/SiteGrid",
		"forest":                 "/root/ForestState",
		"charring_pit":           "/root/CharringPitState",
		"cave":                   "/root/CaveState",
		"cave_airline":           "/root/CaveAirline",
		"glassblowing_skill":     "/root/GlassblowingSkill",
		"chopping_skill":         "/root/ChoppingSkill",
		"woodworking":            "/root/WoodworkingState",
		"metal_shop":             "/root/MetalShopState",
		"glass_station":          "/root/GlassStationState",
		"glass_auto_shape":       "/root/GlassAutoShapeState",
		"learning_system":        "/root/LearningSystem",
		"research_state":         "/root/ResearchState",
		"staff_roster":           "/root/StaffRoster",
		"hiring_state":           "/root/HiringState",
		"weekly_plan":            "/root/WeeklyPlan",
		"social_media":           "/root/SocialMediaState",
		"social_feed":            "/root/SocialFeed",
		"brewer_relations":       "/root/BrewerRelations",
		"collaboration":          "/root/CollaborationState",
		"lessons":                "/root/LessonRunner",
		"brew_town_usa":          "/root/BrewTownUSA",
		"fest_hosts":             "/root/FestHosts",
		"fest_day":               "/root/FestDay",
		"fest_morning":           "/root/FestMorning",
		"brewery_openings":       "/root/BreweryOpenings",
		"skill_tree_progress":    "/root/SkillTreeProgress",
		"taproom_events":         "/root/TaproomEventsState",
		"bookkeeping":            "/root/BookkeepingState",
		"auctions":               "/root/AuctionsState",
		"tap_lines":              "/root/TapLineState",
		"inspections":            "/root/InspectionState",
		"pumps":                  "/root/PumpState",
		"moonshine":              "/root/MoonshineState",
		"distillery":             "/root/DistilleryState",
		"water":                  "/root/WaterState",
		"trails":                 "/root/TrailState",
		"patio":                  "/root/PatioState",
		"forest_life":            "/root/ForestLife",
		"forest_plants":          "/root/ForestPlants",
		"forest_map":             "/root/ForestMapState",
		"cave_cellar":            "/root/CaveCellarState",
		"carry":                  "/root/CarryState",
		"greenhouse":             "/root/GreenhouseState",
		"pantry":                 "/root/PantryState",
		"cave_freight":           "/root/CaveFreight",
		"cave_seasons":           "/root/CaveSeasons",
		"paint":                  "/root/PaintState",
		"headlamp":               "/root/HeadlampState",
		"cellar_loops":           "/root/CellarLoops",
	}
	for key in _autoloads:
		var node = get_node_or_null(_autoloads[key])
		if node and node.has_method("load_save_data") and data.has(key):
			node.load_save_data(data[key])
	# Rebuild livery award stamps from persisted unlocks + BeerStats rows.
	LiveryAwardStamps.reconcile()
	# Saves from before tap lines existed: start every line clean.
	var tls = get_node_or_null("/root/TapLineState")
	if tls and not data.has("tap_lines") and tls.has_method("reset"):
		tls.reset()
	var insp = get_node_or_null("/root/InspectionState")
	if insp and not data.has("inspections") and insp.has_method("reset"):
		insp.reset()
	var pst = get_node_or_null("/root/PumpState")
	if pst and not data.has("pumps") and pst.has_method("reset"):
		pst.reset()
	var msh = get_node_or_null("/root/MoonshineState")
	if msh and not data.has("moonshine") and msh.has_method("reset"):
		msh.reset()
	var dst = get_node_or_null("/root/DistilleryState")
	if dst and not data.has("distillery") and dst.has_method("reset"):
		dst.reset()
	var wst = get_node_or_null("/root/WaterState")
	if wst and not data.has("water") and wst.has_method("reset"):
		wst.reset()
	var trs = get_node_or_null("/root/TrailState")
	if trs and not data.has("trails") and trs.has_method("reset"):
		trs.reset()
	var ccs = get_node_or_null("/root/CaveCellarState")
	for pk in [["social_feed", "/root/SocialFeed"], ["fest_hosts", "/root/FestHosts"], ["fest_day", "/root/FestDay"], ["fest_morning", "/root/FestMorning"], ["brewery_openings", "/root/BreweryOpenings"], ["carry", "/root/CarryState"], ["pantry", "/root/PantryState"], ["greenhouse", "/root/GreenhouseState"], ["cave_freight", "/root/CaveFreight"], ["cave_seasons", "/root/CaveSeasons"], ["paint", "/root/PaintState"], ["headlamp", "/root/HeadlampState"], ["forest_life", "/root/ForestLife"], ["forest_plants", "/root/ForestPlants"], ["forest_map", "/root/ForestMapState"]]:
		var pn = get_node_or_null(pk[1])
		if pn and not data.has(pk[0]) and pn.has_method("reset"):
			pn.reset()
	if ccs and not data.has("cave_cellar") and ccs.has_method("reset"):
		ccs.reset()

	# ── Cache scene-instance data for Phase 2 ────────────────────────────────
	_pending_scene_data = data
	print("[SaveSystem] Game loaded from slot %d (scene data pending)." % active_slot)
	return true

## Call this from main_scene.gd AFTER the scene tree is built so tanks/vessels exist.
func load_scene_data() -> void:
	var data = _pending_scene_data
	if data.is_empty():
		print("[SaveSystem] load_scene_data() — no pending data (new game or nothing to load).")
		return

	# The cached scene data describes the BREWERY's equipment. Only restore it when
	# the brewery (main.tscn) is the active scene — otherwise we'd spawn brewery
	# tanks/parts/kegs into the taproom (taproom.tscn also calls this). The taproom
	# reads what it needs (furniture) separately via get_pending_taproom_furniture().
	if not _is_brewery_loaded():
		print("[SaveSystem] load_scene_data() — not in brewery; skipping equipment restore.")
		return

	print("[SaveSystem] load_scene_data() — restoring scene data. Keys: %s" % str(data.keys()))

	# ── Bought brewhouses — respawn each saved one, then build EVERY site (OG +
	#    bought) for its own size before restoring vessel contents below. ──
	if bool(data.get("brewhouse_primary_sold", false)):
		_drop_scene_primary_brewhouse()
	if data.has("brewhouses"):
		var _brewery = get_tree().current_scene.get_node_or_null("World/Brewery")
		if _brewery:
			var _i := 0
			for _bh in data["brewhouses"]:
				_i += 1
				var _s := Node2D.new()
				_s.set_script(load("res://scripts/brewing/brewhouse_site.gd"))
				_s.name = "BrewhouseSiteL%d" % _i
				_s.set("size_bbl", int(_bh.get("size_bbl", 15)))
				_s.set("is_primary", false)
				_s.set("mill_type", String(_bh.get("mill_type", "")))
				if _s.has_method("set_paint"):
					_s.set_paint(_bh.get("paint", {}))
				_s.set_meta("is_dynamic", true)
				# Stash this rig's saved brew state — restored after rebuild creates
				# its manager (concurrent brews persist per rig).
				if _bh.has("manager"):
					_s.set_meta("_saved_manager", _bh["manager"])
				_s.position = Vector2(_bh.get("position_x", 300.0), _bh.get("position_y", 780.0))
				_brewery.add_child(_s)
	if bool(data.get("brewhouse_primary_sold", false)):
		_promote_loaded_primary()
	if data.has("brewhouse_primary_size"):
		for _psz in get_tree().get_nodes_in_group("brewhouse_site"):
			if _psz.get("is_primary"):
				_psz.set("size_bbl", int(data["brewhouse_primary_size"]))
	if data.has("brewhouse_primary_pos"):
		var _pp = data["brewhouse_primary_pos"]
		for _s2 in get_tree().get_nodes_in_group("brewhouse_site"):
			if _s2.get("is_primary") and _pp.size() >= 2:
				_s2.position = Vector2(float(_pp[0]), float(_pp[1]))
	if data.has("brewhouse_primary_paint"):
		for _sp in get_tree().get_nodes_in_group("brewhouse_site"):
			if _sp.get("is_primary") and _sp.has_method("set_paint"):
				_sp.set_paint(data["brewhouse_primary_paint"])
	if data.has("brewhouse_primary_mill"):
		for _s3 in get_tree().get_nodes_in_group("brewhouse_site"):
			if _s3.get("is_primary"):
				_s3.set("mill_type", String(data["brewhouse_primary_mill"]))
	for _bh_site in get_tree().get_nodes_in_group("brewhouse_site"):
		if _bh_site.has_method("rebuild"):
			_bh_site.rebuild(int(_bh_site.size_bbl))

	# ── BrewhouseManager — full brew state, per rig (concurrent brews) ────────
	# The PRIMARY rig restores from the legacy key; each bought rig restores from
	# the state stashed on its respawned site.
	for _bh_site in get_tree().get_nodes_in_group("brewhouse_site"):
		if not _bh_site.has_method("manager"):
			continue
		var bm = _bh_site.manager()
		if bm == null:
			continue
		if _bh_site.get("is_primary"):
			if _bh_site.has_meta("_saved_manager"):
				_restore_brewhouse_mgr(bm, _bh_site.get_meta("_saved_manager"))
				_bh_site.remove_meta("_saved_manager")
			elif data.has("brewhouse_manager"):
				_restore_brewhouse_mgr(bm, data["brewhouse_manager"])
			else:
				# Legacy fallback — old saves only had grain_out fields
				bm.grain_out_pending = data.get("grain_out_pending", false)
				bm.grain_out_days_waiting = int(data.get("grain_out_days_waiting", 0))
				if bm.grain_out_pending and bm.has_method("set_vessel_contents"):
					bm.set_vessel_contents("mash_tun", "Spent grain", Vessel.ContentsType.SPENT_GRAIN)
		elif _bh_site.has_meta("_saved_manager"):
			_restore_brewhouse_mgr(bm, _bh_site.get_meta("_saved_manager"))
			_bh_site.remove_meta("_saved_manager")

	# ── Fermentor tanks ──────────────────────────────────────────────────────
	if data.has("fermentor_tanks"):
		var fmt_list: Array = data["fermentor_tanks"]
		print("[SaveSystem]   %d fermentor tanks in save data." % fmt_list.size())
		# Build a lookup of scene FMTs by tank_id
		var scene_fmts := {}
		for fmt in get_tree().get_nodes_in_group("fermentor_tanks"):
			scene_fmts[fmt.tank_id] = fmt
		print("[SaveSystem]   %d fermentor tanks found in scene (group)." % scene_fmts.size())
		# Fallback: scan by class
		if scene_fmts.is_empty():
			var scene_root = get_tree().current_scene
			if scene_root:
				var found = _find_fermentor_tanks(scene_root)
				print("[SaveSystem]   Fallback: found %d FermentorTank instances." % found.size())
				for node in found:
					scene_fmts[node.tank_id] = node

		for fmt_data in fmt_list:
			var tid = int(fmt_data.get("tank_id", -1))
			if scene_fmts.has(tid):
				scene_fmts[tid].load_save_data(fmt_data)
				print("[SaveSystem]   Restored FMT #%d (state=%d)" % [tid, int(fmt_data.get("state", 0))])
			elif fmt_data.get("is_dynamic", false):
				# Dynamically spawned tank — recreate it
				var cap = fmt_data.get("capacity_bbl", 5.0)
				var px = fmt_data.get("position_x", 300.0)
				var py = fmt_data.get("position_y", 380.0)
				var new_fmt = VesselFactory.create_fermentor(tid, cap, Vector2(px, py))
				new_fmt.set_meta("is_dynamic", true)
				var brewery = get_tree().current_scene.get_node_or_null("World/Brewery")
				if brewery:
					brewery.add_child(new_fmt)
				else:
					get_tree().current_scene.add_child(new_fmt)
				new_fmt.load_save_data(fmt_data)
				print("[SaveSystem]   Spawned dynamic FMT #%d (cap=%.0f bbl)" % [tid, cap])

	# ── Bright tanks ─────────────────────────────────────────────────────────
	if data.has("bright_tanks"):
		var bbt_list: Array = data["bright_tanks"]
		var scene_bbts := {}
		for bbt in get_tree().get_nodes_in_group("bright_tanks"):
			scene_bbts[bbt.tank_id] = bbt
		for bbt_data in bbt_list:
			var tid = int(bbt_data.get("tank_id", -1))
			if scene_bbts.has(tid):
				scene_bbts[tid].load_save_data(bbt_data)
			elif bbt_data.get("is_dynamic", false):
				# Dynamically spawned tank — recreate it
				var cap = bbt_data.get("capacity_bbl", 5.0)
				var px = bbt_data.get("position_x", 300.0)
				var py = bbt_data.get("position_y", 550.0)
				var new_bbt = VesselFactory.create_bright_tank(tid, cap, Vector2(px, py))
				new_bbt.set_meta("is_dynamic", true)
				var brewery = get_tree().current_scene.get_node_or_null("World/Brewery")
				if brewery:
					brewery.add_child(new_bbt)
				else:
					get_tree().current_scene.add_child(new_bbt)
				new_bbt.load_save_data(bbt_data)
				print("[SaveSystem]   Spawned dynamic BBT #%d (cap=%.0f bbl)" % [tid, cap])

	# ── CO2 Tank ─────────────────────────────────────────────────────────────
	# There's only ever one. Its state (fill level, position, pending order) is
	# all on Co2Supply (already restored above) — just respawn the node itself
	# if the player owns one and the scene doesn't have it yet.
	var co2_supply = get_node_or_null("/root/Co2Supply")
	var has_co2_tank_node: bool = not get_tree().get_nodes_in_group("co2_tanks").is_empty()
	if co2_supply != null and co2_supply.tank_placed and not has_co2_tank_node:
		var new_co2_tank = VesselFactory.create_co2_tank(co2_supply.tank_position)
		var brewery3 = get_tree().current_scene.get_node_or_null("World/Brewery")
		if brewery3:
			brewery3.add_child(new_co2_tank)
		else:
			get_tree().current_scene.add_child(new_co2_tank)
		print("[SaveSystem]   Spawned CO2 Tank at %s" % co2_supply.tank_position)

	BeerRack.restore(get_tree(), get_tree().current_scene.get_node_or_null("World/Brewery") if get_tree().current_scene.has_node("World/Brewery") else get_tree().current_scene)

	# ── Vessels ──────────────────────────────────────────────────────────────
	if data.has("vessels"):
		var vessel_list: Array = data["vessels"]
		var scene_vessels := {}
		for v in get_tree().get_nodes_in_group("vessels"):
			scene_vessels[v.vessel_key] = v
		for v_data in vessel_list:
			var vkey = v_data.get("vessel_key", "")
			if scene_vessels.has(vkey):
				scene_vessels[vkey].load_save_data(v_data)

	# ── Damageable equipment (wort pump, rakes…) ─────────────────────────────
	# Static scene fixtures — match saved state to the live node by equipment_id.
	if data.has("damageable_equipment"):
		var scene_equip := {}
		for e in get_tree().get_nodes_in_group("damageable_equipment"):
			if "equipment_id" in e:
				scene_equip[e.equipment_id] = e
		for e_data in data["damageable_equipment"]:
			var eid = e_data.get("equipment_id", "")
			if scene_equip.has(eid):
				scene_equip[eid].load_save_data(e_data)

	# ── Filters (DE / cross-flow / centrifuge) ───────────────────────────────
	# Scene-placed equipment — reapply the saved floor position + clean state to the
	# live node, keyed by filter_kind + filter_id (ids alone aren't unique across
	# kinds). Restores a moved filter's new spot after a scene reload / load.
	if data.has("filters"):
		var scene_filters := {}
		for f in get_tree().get_nodes_in_group("filters"):
			if f.has_method("get_save_data") and f.has_method("load_save_data"):
				var fsd: Dictionary = f.get_save_data()
				var fk := "%s:%d" % [fsd.get("filter_kind", "?"), int(fsd.get("filter_id", -1))]
				scene_filters[fk] = f
		for f_data in data["filters"]:
			var key := "%s:%d" % [f_data.get("filter_kind", "?"), int(f_data.get("filter_id", -1))]
			if scene_filters.has(key):
				scene_filters[key].load_save_data(f_data)

	# ── Connectable parts ────────────────────────────────────────────────────
	# Player-placed parts (keg couplers, pipes, valves…) are spawned at runtime,
	# so a freshly loaded scene has none of them. We must RECREATE any saved part
	# that isn't already in the scene — otherwise they're silently lost on
	# save/sleep (the bug where keg couplers vanished off the tanks).
	if data.has("connectable_parts"):
		var parts_list: Array = data["connectable_parts"]
		var scene := get_tree().current_scene
		# Throwaway instance used only as a factory (its _create_part_by_key does
		# not touch instance state). Not added to the tree, so _ready never runs.
		var factory := ConnectablePart.new()
		for p_data in parts_list:
			var pid := int(p_data.get("part_id", 0))
			var existing = _find_part_by_id(pid)
			if existing == null and scene != null:
				# Recreate the part the scene is missing.
				var key := str(p_data.get("part_key", ""))
				var new_part = factory._create_part_by_key(key)
				if new_part != null:
					scene.add_child(new_part)   # _ready builds ports + joins group
					existing = new_part
			if existing:
				existing.load_save_data(p_data)
		factory.free()
		# Plug the plumbing back together once every part has registered its ports.
		_relink_parts.call_deferred()

	# ── Beer kegs + Yeast kegs (DEFERRED — this was the save bug) ─────────────
	# CRITICAL: KegStorageManager spawns the keg NODES via a deferred
	# _spawn_pallets(), so they do NOT exist yet during this synchronous restore.
	# Applying keg state here found zero kegs and silently dropped the data → full
	# kegs came back EMPTY after load. Defer so the kegs exist first, then apply.
	if data.has("beer_kegs") or data.has("yeast_kegs"):
		call_deferred("_restore_kegs", data.get("beer_kegs", []), data.get("yeast_kegs", []))

	# ── Pallets (kegs' home pallets + dynamic full-case pallets) ─────────────
	# Deferred so KegStorageManager's deferred _spawn_pallets() runs first; then
	# we update the home pallets that exist and recreate any dynamic case pallets.
	if data.has("pallets"):
		call_deferred("_restore_pallets", data["pallets"])

	# ── Taproom furniture (only meaningful when in taproom.tscn) ────────────
	# TaproomFurnitureManager calls load_placed_furniture() itself via
	# get_pending_taproom_furniture() below — no extra work needed here.

	# NOTE: do NOT clear _pending_scene_data here. It's our authoritative cache of
	# the brewery's scene state. Keeping it means that when the player steps outside
	# (freeing main.tscn) and walks back in, this same function restores the tanks
	# again from the cache. snapshot_scene_data() refreshes it on the way out so the
	# cache always reflects the latest live state. Clearing it was the bug that made
	# a fermenting beer vanish after an out-and-back trip + save.

	# Refresh brewhouse tank lists so sleep fast-forward finds all tanks
	var bm_refresh = get_node_or_null("/root/BrewhouseManager")
	if bm_refresh and bm_refresh.has_method("refresh_tank_lists"):
		bm_refresh.refresh_tank_lists()

	print("[SaveSystem] Scene data restored.")

## Remove the hand-placed starter brewhouse after it was sold.
func _drop_scene_primary_brewhouse() -> void:
	for s in get_tree().get_nodes_in_group("brewhouse_site"):
		if s.get("is_primary"):
			s.remove_from_group("brewhouse_site")
			if s.get_parent():
				s.get_parent().remove_child(s)
			s.free()
	var scene := get_tree().current_scene
	if scene:
		var bhi = scene.find_child("BrewhouseInteraction", true, false)
		if bhi:
			bhi.set("input_pickable", false)
			if bhi is CanvasItem:
				(bhi as CanvasItem).visible = false

## After the starter rig was sold, the first remaining saved brewhouse becomes primary.
func _promote_loaded_primary() -> void:
	var sites := get_tree().get_nodes_in_group("brewhouse_site")
	if sites.is_empty():
		return
	var site = sites[0]
	site.set("is_primary", true)
	if site.has_method("_attach_wort_pump"):
		site.call_deferred("_attach_wort_pump")

## Restore one BrewhouseManager's brew state + its vessel visuals. Used per rig so
## concurrent brews reload independently (each manager targets its own vessels).
func _restore_brewhouse_mgr(bm, mdata: Dictionary) -> void:
	if bm == null or not bm.has_method("load_save_data"):
		return
	bm.load_save_data(mdata)
	var vc: Dictionary = mdata.get("vessel_contents", {})
	for vkey in vc:
		if vc[vkey] != "":
			var vtype = Vessel.ContentsType.WORT
			if vkey == "mash_tun" and bm.grain_out_pending:
				vtype = Vessel.ContentsType.SPENT_GRAIN
			elif vkey == "mash_tun" and bm.is_souring():
				vtype = Vessel.ContentsType.MASH
			bm.set_vessel_contents(vkey, vc[vkey], vtype)

## Called by TaproomFurnitureManager.load_placed_furniture() to get saved layout.
## Returns an Array of { furniture_id, pos_x, pos_y } dicts, or empty if none.
func get_pending_taproom_furniture() -> Array:
	return _pending_scene_data.get("taproom_furniture", [])

func _find_fermentor_tanks(node: Node) -> Array:
	var result: Array = []
	if node is FermentorTank:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_fermentor_tanks(child))
	return result

## Names of the pallets that KegStorageManager spawns itself every load. We never
## recreate these (it would duplicate them); we only update them if present.
const HOME_PALLET_NAMES := ["HalfBBLPallet", "SixtelPallet", "EmptyCansPallet", "EmptyBottlesPallet"]

## Applies saved keg fill state AFTER the spawners have created the keg nodes.
## Waits a couple of frames so even deferred add_child() spawns are done, then
## matches by keg_id. This is what makes full kegs survive save/load.
func _restore_kegs(bk_list: Array, yk_list: Array) -> void:
	await get_tree().process_frame
	await get_tree().process_frame

	var scene_kegs := {}
	for bk in get_tree().get_nodes_in_group("beer_kegs"):
		scene_kegs[bk.keg_id] = bk
	# Kegs saved that this fresh scene didn't spawn (spawned later in play — a
	# respawned pallet, a test save) are RECREATED so they aren't silently lost.
	var ksm = get_tree().get_first_node_in_group("keg_storage_manager")
	var recreated := 0
	for bk_data in bk_list:
		var kid := int(bk_data.get("keg_id", -1))
		if kid < 0:
			continue
		if ksm and ksm.has_method("reserve_keg_id"):
			ksm.reserve_keg_id(kid)
		if not scene_kegs.has(kid) and ksm and ksm.has_method("create_keg_for_restore"):
			scene_kegs[kid] = ksm.create_keg_for_restore(int(bk_data.get("keg_size", 0)), kid)
			recreated += 1
	if recreated > 0:
		await get_tree().process_frame    # let new kegs run _ready before loading them
	var applied := 0
	for bk_data in bk_list:
		var kid := int(bk_data.get("keg_id", -1))
		if scene_kegs.has(kid) and scene_kegs[kid].has_method("load_save_data"):
			scene_kegs[kid].load_save_data(bk_data)
			applied += 1
	# Re-attach kegs to the pallet they were riding (any pallet, by name) once the
	# saved pallets exist (_restore_pallets runs alongside — wait it out).
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var pallets_by_name := {}
	for p in get_tree().get_nodes_in_group("pallets"):
		pallets_by_name[str(p.name)] = p
	for bk_data in bk_list:
		var kid := int(bk_data.get("keg_id", -1))
		var pname := str(bk_data.get("pallet_name", ""))
		if pname == "" or not bool(bk_data.get("on_home_pallet", false)) or not scene_kegs.has(kid):
			continue
		var keg = scene_kegs[kid]
		var pal = pallets_by_name.get(pname, null)
		if pal == null or keg.get("home_pallet") == pal:
			continue
		var old = keg.get("home_pallet")
		if old != null and is_instance_valid(old) and old.get("cargo_nodes") != null:
			(old.cargo_nodes as Array).erase(keg)
		keg.home_pallet = pal
		keg.pallet_offset = Vector2(float(bk_data.get("pallet_off_x", 0.0)), float(bk_data.get("pallet_off_y", 0.0)))
		keg.set_meta("on_pallet", true)
		if not (pal.cargo_nodes as Array).has(keg):
			pal.cargo_nodes.append(keg)
	if recreated > 0:
		print("[SaveSystem] Recreated %d kegs that weren't in the fresh scene." % recreated)

	# Reconnect kegs that were on a tap to their nearest tap slot so they pour.
	var tview = get_node_or_null("/root/TaproomView")
	for bk in get_tree().get_nodes_in_group("beer_kegs"):
		if bk.get("is_on_tap") != true:
			continue
		var best_slot = null
		var best_d := 90.0
		for slot in get_tree().get_nodes_in_group("tap_slot"):
			if slot.get("connected_keg") != null:
				continue
			var d: float = bk.global_position.distance_to(slot.global_position)
			# Saves from before the taproom turned (12-03) hold the keg at the OLD world
			# spot = the slot's room-local spot now (TaproomView turns World/Taproom).
			if tview != null:
				d = minf(d, bk.global_position.distance_to(tview.world_to_room(slot.global_position)))
			if d < best_d:
				best_d = d
				best_slot = slot
		if best_slot and best_slot.has_method("snap_loose_keg"):
			best_slot.snap_loose_keg(bk)

	var scene_ykegs := {}
	for yk in get_tree().get_nodes_in_group("yeast_kegs"):
		scene_ykegs[yk.keg_id] = yk
	for yk_data in yk_list:
		var kid := int(yk_data.get("keg_id", -1))
		if scene_ykegs.has(kid) and scene_ykegs[kid].has_method("load_save_data"):
			scene_ykegs[kid].load_save_data(yk_data)

	print("[SaveSystem] Restored keg state: %d/%d beer kegs, %d yeast kegs." % [
		applied, bk_list.size(), yk_list.size()])

## Restores saved pallets. Runs deferred so the manager's home pallets exist.
## Home pallets → update in place. Dynamic pallets (full cases) → recreate.
func _restore_pallets(pallets_list: Array) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene == null:
		return
	var existing_by_name := {}
	for p in get_tree().get_nodes_in_group("pallets"):
		existing_by_name[p.name] = p
	for p_data in pallets_list:
		var pname := str(p_data.get("name", ""))
		if existing_by_name.has(pname):
			existing_by_name[pname].load_save_data(p_data)
		elif pname in HOME_PALLET_NAMES:
			continue   # manager owns these; don't duplicate
		else:
			# Dynamic pallet (e.g. a full-case pallet) — recreate it.
			var new_pal := Pallet.new()
			new_pal.name = pname if pname != "" else "Pallet_%d" % randi()
			new_pal.custom_pallet_width = float(p_data.get("custom_width", 0.0))
			new_pal.custom_pallet_depth = float(p_data.get("custom_depth", 0.0))
			scene.add_child(new_pal)
			new_pal.load_save_data(p_data)
	print("[SaveSystem] Restored %d pallets." % pallets_list.size())

## After a load: reconnect the plumbing. Parts are re-created loose, so without
## this every pathway (kettle hose → parts → fermentor) fell apart on load.
##  1. part ↔ part links saved by id
##  2. part ↔ tank links saved by tank path + valve
##  3. repair, ONLY for old saves (ports marked "in use" with no record of what
##     they joined — relink_heal): ports sitting on top of
##     each other are joined, and an open port sitting on a tank's valve is
##     attached to that tank.
const RELINK_PORT_SNAP_PX := 6.0
const RELINK_TANK_SNAP_PX := 16.0

func _relink_parts() -> void:
	# Ports register with HoseSystem from each part's _ready (some deferred).
	await get_tree().process_frame
	await get_tree().process_frame
	var tree := get_tree()
	var scene := tree.current_scene
	if scene == null:
		return
	var parts: Array = []
	var by_id: Dictionary = {}
	for p in tree.get_nodes_in_group("connectable_parts"):
		if p is ConnectablePart and is_instance_valid(p):
			parts.append(p)
			by_id[p.part_id] = p
	var joined := 0
	var tanked := 0
	# 1) saved part ↔ part links
	for p in parts:
		for i in range(p.ports.size()):
			if p.ports[i].get("connected_to_part") != null:
				continue
			var cid: int = int(p.ports[i].get("connected_part_id", 0))
			var cp: int = int(p.ports[i].get("connected_port", -1))
			var o = by_id.get(cid)
			if cid <= 0 or o == null or o == p or cp < 0 or cp >= o.ports.size():
				continue
			if o.ports[cp].get("connected_to_part") != null:
				continue
			if p.connect_port(i, o, cp):
				joined += 1
	# 2) saved part ↔ tank links
	for p in parts:
		for link in p.get_meta("saved_tank_links", []):
			var tank = scene.get_node_or_null(NodePath(str(link.get("tank_path", ""))))
			var vid: String = str(link.get("valve_id", "bottom_cone"))
			var li: int = _tank_port_fix(p, int(link.get("port", 0)), tank, vid)
			if tank != null and _link_part_to_tank(p, li, tank, vid, str(link.get("owner_type", ""))):
				tanked += 1
		if p.has_meta("saved_tank_links"):
			p.remove_meta("saved_tank_links")
	# 3a) repair: open ports sitting on top of each other
	for a in range(parts.size()):
		var pa: ConnectablePart = parts[a]
		var pos_a: Array = pa.heal_port_positions()
		for i in range(mini(pa.ports.size(), pos_a.size())):
			if pa.ports[i].get("connected_to_part") != null or pa.ports[i].get("is_occupied", false):
				continue
			var a_freed: bool = pa.ports[i].get("relink_freed", false)
			var a_heal: bool = a_freed or pa.ports[i].get("relink_heal", false)
			if not a_heal:
				continue
			var ga: Vector2 = pa.to_global(pos_a[i])
			for b in range(parts.size()):
				var pb: ConnectablePart = parts[b]
				if pb == pa or (b < a and not a_freed):
					continue
				var pos_b: Array = pb.heal_port_positions()
				var hit := -1
				for j in range(mini(pb.ports.size(), pos_b.size())):
					if pb.ports[j].get("connected_to_part") != null or pb.ports[j].get("is_occupied", false):
						continue
					# both from an old save, or one freed by the tank-port fix
					# (the part on it was never linked at all)
					var b_heal: bool = pb.ports[j].get("relink_heal", false) or pb.ports[j].get("relink_freed", false)
					if not (b_heal or a_freed):
						continue
					if ga.distance_to(pb.to_global(pos_b[j])) <= RELINK_PORT_SNAP_PX:
						hit = j
						break
				if hit >= 0 and pa.connect_port(i, pb, hit):
					joined += 1
					break
	# 3b) repair: an open port sitting on a tank's valve → attached to that tank
	var tank_valves: Array = []
	for g in ["fermentor_tanks", "bright_tanks"]:
		for t in tree.get_nodes_in_group(g):
			for c in t.get_children():
				if c is TankValve:
					tank_valves.append(c)
	for p in parts:
		var pos_p: Array = p.heal_port_positions()
		for i in range(mini(p.ports.size(), pos_p.size())):
			if not p.ports[i].get("relink_heal", false) or p.ports[i].get("connected_to_part") != null or p.ports[i].get("is_occupied", false):
				continue
			var gp: Vector2 = p.to_global(pos_p[i])
			for tv in tank_valves:
				if gp.distance_to(tv.global_position) <= RELINK_TANK_SNAP_PX:
					if _link_part_to_tank(p, i, tv.get_parent(), tv.valve_id, ""):
						tanked += 1
					break
	if joined > 0 or tanked > 0:
		print("[SaveSystem] Relinked plumbing: %d part joins, %d tank links." % [joined, tanked])
	_reseat_plumbing(parts)


## Lay every tank's plumbing out again from its links, the way the builder
## does: the first part's tank port sits on the tank valve, every next part
## port-to-port. Saves made before parts got shorter (2026-11-25) then still
## join up, and stray drift is cleaned up too.
func _reseat_plumbing(parts: Array) -> void:
	var hs_nodes := get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return
	var hs = hs_nodes[0]
	var placed: Dictionary = {}
	var moved := 0
	for p in parts:
		if not is_instance_valid(p):
			continue
		for pinfo in hs.get_ports_for_owner(p):
			if not pinfo.is_occupied or not hs.ports.has(pinfo.connected_to):
				continue
			var other = hs.ports[pinfo.connected_to]
			var tank = other.owner_node
			if tank == null or tank is ConnectablePart or not (tank is Node):
				continue
			var idx: int = int(str(pinfo.valve_id).trim_prefix("port_"))
			var pp: Array = p._get_port_positions()
			if idx < 0 or idx >= pp.size():
				continue
			var vpos = null
			for c in tank.get_children():
				if c is TankValve and c.valve_id == str(other.valve_id):
					vpos = c.global_position
			if vpos == null:
				continue
			var delta: Vector2 = (vpos as Vector2) - p.to_global(pp[idx])
			if delta.length() > 0.5:
				p.global_position += delta
				moved += 1
			placed[p.get_instance_id()] = true
			var stack: Array = [p]
			while not stack.is_empty():
				var q = stack.pop_back()
				var qp: Array = q._get_port_positions()
				for i in range(mini(q.ports.size(), qp.size())):
					var o = q.ports[i].get("connected_to_part")
					if o == null or not is_instance_valid(o) or placed.has(o.get_instance_id()):
						continue
					var oi: int = int(q.ports[i].get("connected_to_port_index", -1))
					var op: Array = o._get_port_positions()
					if oi < 0 or oi >= op.size():
						continue
					var d2: Vector2 = q.to_global(qp[i]) - o.to_global(op[oi])
					if d2.length() > 0.5:
						o.global_position += d2
						moved += 1
					placed[o.get_instance_id()] = true
					stack.append(o)
	# HoseSystem keeps each port's world position for hose drawing
	for p in parts:
		if not is_instance_valid(p):
			continue
		var pp2: Array = p._get_port_positions()
		for i in range(mini(p.ports.size(), pp2.size())):
			var pid: String = str(p.ports[i].get("port_id", ""))
			if pid != "" and hs.ports.has(pid):
				hs.update_port_position(pid, p.to_global(pp2[i]))
		if p.has_meta("legacy_layout"):
			p.remove_meta("legacy_layout")      # now laid out at the new size
		p.queue_redraw()
	if moved > 0:
		print("[SaveSystem] Re-seated plumbing: %d parts moved to join up." % moved)


## Older builds always tank-linked a part's port 0 — wrong for a T / cross hung
## by its branch (it stole the port the next part plugs into). If the saved port
## isn't at the tank's valve but another open port is, use that one and mark the
## saved port "freed" so the part sitting on it gets rejoined.
func _tank_port_fix(p: ConnectablePart, i: int, tank: Node, valve_id: String) -> int:
	if tank == null or not (tank is Node2D):
		return i
	var vpos: Vector2 = (tank as Node2D).global_position
	var found := false
	for c in tank.get_children():
		if c is TankValve and c.valve_id == valve_id:
			vpos = c.global_position
			found = true
	var pos: Array = p.heal_port_positions()
	if not found or i < 0 or i >= mini(p.ports.size(), pos.size()):
		return i
	var d_saved: float = p.to_global(pos[i]).distance_to(vpos)
	var best := i
	var best_d := d_saved
	for j in range(mini(p.ports.size(), pos.size())):
		if j == i or p.ports[j].get("connected_to_part") != null:
			continue
		var d: float = p.to_global(pos[j]).distance_to(vpos)
		if d < best_d:
			best_d = d
			best = j
	if best != i and best_d <= RELINK_TANK_SNAP_PX and d_saved > RELINK_TANK_SNAP_PX:
		p.ports[best]["is_occupied"] = false
		p.ports[i]["is_occupied"] = false
		p.ports[i]["relink_freed"] = true
		print("[SaveSystem] %s: tank link moved from port %d to port %d (the end at the valve)" % [p.part_key, i, best])
		return best
	return i


## Attach part port `i` to `tank` at its `valve_id` through HoseSystem (as the
## parts builder does). Returns true if a new link was made.
func _link_part_to_tank(p: ConnectablePart, i: int, tank: Node, valve_id: String, owner_type: String) -> bool:
	if i < 0 or i >= p.ports.size() or p.ports[i].get("is_occupied", false):
		return false
	var hs_nodes := get_tree().get_nodes_in_group("hose_system")
	if hs_nodes.is_empty():
		return false
	var hs = hs_nodes[0]
	var part_port_id: String = str(p.ports[i].get("port_id", ""))
	if part_port_id == "" or not hs.ports.has(part_port_id) or hs.ports[part_port_id].is_occupied:
		return false
	if owner_type == "":
		owner_type = "bright_tank" if tank.has_method("tap") else ("vessel" if tank is Vessel else "fermentor")
	var pos: Vector2 = (tank as Node2D).global_position if tank is Node2D else Vector2.ZERO
	for c in tank.get_children():
		if c is TankValve and c.valve_id == valve_id:
			pos = c.global_position
	var tank_port_id: String = hs.register_port(tank, owner_type, valve_id, pos)
	if hs.ports[tank_port_id].is_occupied:
		return false
	if not hs.connect_hose(tank_port_id, part_port_id):
		return false
	p.ports[i]["is_occupied"] = true
	p.set_meta("attached_to", tank)
	# A part plugged into a tank valve is that tank's stop on a shared network
	# (dead-leg solver), same as HeaderRouter tags it when laying a header.
	if not p.has_meta("network_tank_boundary"):
		p.set_meta("network_tank_boundary", tank)
		p.set_meta("network_boundary_port", i)
	p.queue_redraw()
	return true


func _find_part_by_id(pid: int) -> ConnectablePart:
	for part in get_tree().get_nodes_in_group("connectable_parts"):
		if part is ConnectablePart and part.part_id == pid:
			return part
	return null

func _find_bright_tanks(node: Node) -> Array:
	var result: Array = []
	if node is BrightTank:
		result.append(node)
	for child in node.get_children():
		result.append_array(_find_bright_tanks(child))
	return result

## Migrate a pre-slot-system save file (liquid_bliss_save.json) into slot 0.
## Called once at startup from the title screen.
func migrate_legacy_save() -> void:
	var legacy_path = SAVE_DIR + "liquid_bliss_save.json"
	if not FileAccess.file_exists(legacy_path):
		return
	# Only migrate if slot 0 doesn't already exist
	if FileAccess.file_exists(_slot_path(0)):
		print("[SaveSystem] Legacy save found but slot 0 already exists — skipping migration.")
		return
	# Copy legacy save to slot 0
	var file = FileAccess.open(legacy_path, FileAccess.READ)
	if file == null:
		return
	var content = file.get_as_text()
	file.close()
	var dest = FileAccess.open(_slot_path(0), FileAccess.WRITE)
	if dest == null:
		return
	dest.store_string(content)
	dest.close()
	print("[SaveSystem] Migrated legacy save to slot 0.")

## Delete a save slot.
func delete_save(slot: int) -> void:
	var path = _slot_path(slot)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		print("[SaveSystem] Deleted save slot %d" % slot)
