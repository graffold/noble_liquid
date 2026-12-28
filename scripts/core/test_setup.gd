# test_setup.gd
# Developer testing shortcut. Naming a brand-new brewery "Test KO" drops you
# straight into a ready-to-knock-out pale ale so the whirlpool → knockout flow can
# be exercised without brewing a full batch first.
#
#   "Test KO"          → 5 BBL starter brewhouse
#   "Test KO 50bbl"    → 50 BBL brewhouse + 50 BBL fermentors
#   "Test KO 100bbl"   → 100 BBL brewhouse + 100 BBL fermentors
#   "Test KO 250bbl"   → 250 BBL brewhouse + 250 BBL fermentors
#
# (Any valid brewhouse size works — 5/15/30/50/100/250 — the number just has to
# appear after "Test KO". Case-insensitive; "bbl" is optional.)
#
# The scenario:
#   • resizes the primary (starter) brewhouse to the requested size,
#   • resizes the starter fermentors to match,
#   • stages a "Test Pale Ale" sitting at the WHIRLPOOL step with wort in the boil
#     kettle.
# From there: click the boil kettle → Whirlpool, then connect a hose from the boil
# kettle outlet to a fermentor → Knock Out. Skips the logo/livery editor.
#
# The "Test Release" button on the title screen's slot page (or that name) makes today a bottle release day: the folding table
# with a pallet behind it, a spare pallet, a keg for the serving station and an employee
# for tours. Press E at the table, open the taproom from there, then start selling.
#
# "Test Cozy" builds a small finished brewery with all kinds of tanks (CozyBrewery).
#
# Called from brewery_naming_prompt.gd when the player confirms the name.
class_name TestSetup

## Brewhouse sizes this shortcut understands (matches BrewhouseSpec.all_sizes()).
const VALID_SIZES := [5, 15, 30, 50, 100, 250]

const RELEASE_NAME := "Test Release"

## If `brewery_name` is a "Test KO", "Test Release" or "Test Cozy" trigger, build the scenario and return true.
## Returns false for any normal name (the caller then runs the usual new-game flow).
static func maybe_apply(tree: SceneTree, brewery_name: String) -> bool:
	if brewery_name.to_lower().replace(" ", "") in ["testrelease", "releasetest"]:
		_apply_release(tree)
		return true
	if brewery_name.to_lower().replace(" ", "") in ["testcozy", "cozytest"]:
		_apply_cozy(tree)
		return true
	var parsed := _parse_ko_name(brewery_name)
	if parsed.is_empty():
		return false
	_apply(tree, int(parsed["size"]))
	return true

## Parse "Test KO" / "Test KO 50bbl" (case-insensitive). Returns {"size": int} on a
## match, or {} if the name isn't a Test KO trigger.
static func _parse_ko_name(name: String) -> Dictionary:
	var n := name.strip_edges().to_lower()
	if not n.begins_with("test ko"):
		return {}
	var size := 5
	var rest := n.substr("test ko".length()).strip_edges()   # e.g. "50bbl" or ""
	var digits := ""
	for ch in rest:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif digits != "":
			break   # stop at the first non-digit AFTER the number started
	if digits != "":
		var s := int(digits)
		if s in VALID_SIZES:
			size = s
	return {"size": size}

## Release table spot: open floor with room for a few rows of belts below it.
const RELEASE_TABLE := Vector2(640, 470)

static func _apply_release(tree: SceneTree) -> void:
	var root := tree.root
	var tes := root.get_node_or_null("TaproomEventsState")
	var tm := root.get_node_or_null("TimeManager")
	var ksm := tree.get_first_node_in_group("keg_storage_manager")
	var scene := tree.current_scene
	if tes == null or tm == null or ksm == null or scene == null:
		push_warning("[TestSetup] Test Release: something's missing — aborting.")
		return
	tes.bottle_release = {"style": "stout", "day": tm.total_day_count()}
	tes.events_changed.emit()                  # brings out the table and serving station
	var table := scene.get_node_or_null("World/Brewery/FoldingTable") as Node2D
	var station := scene.get_node_or_null("World/Brewery/ReleaseStation") as Node2D
	if table == null or station == null:
		return
	table.global_position = RELEASE_TABLE
	station.global_position = RELEASE_TABLE + Vector2(-85, 150)
	# Few enough bottles that you'll have to count.
	_release_pallet(ksm, RELEASE_TABLE + Vector2(0, -110), "TestReleaseA", 3)
	_release_pallet(ksm, RELEASE_TABLE + Vector2(170, -110), "TestReleaseB", 1)
	var keg = ksm._create_beer_keg(BeerKeg.KegSize.SIXTEL, station.global_position + Vector2(-50, 0), false)
	keg.fill_with_beer({"recipe_name": "Test Lager", "target_style": "lager"}, 9999.0, tm.formatted_date(), 75.0, 75.0, true)
	var e := Employee.new()
	e.employee_name = "Sam"
	StaffRoster.hire(e)
	# Someone to pour pints, and something to pour, while you're at the table.
	var b := Employee.new()
	b.employee_name = "Robin"
	b.role = Employee.Role.BARTENDER
	StaffRoster.hire(b)
	var pours := [["Test Lager", "lager"], ["Test Pale Ale", "pale_ale"], ["Test Stout", "stout"]]
	for t in tree.get_nodes_in_group("tap_handles"):
		if pours.is_empty() or not t.back_bar or t.bb_container or t.tap_slot == null or t.tap_slot.connected_keg != null:
			continue
		var pour: Array = pours.pop_front()
		var full = ksm._create_beer_keg(BeerKeg.KegSize.HALF_BBL, t.global_position, false)
		full.fill_with_beer({"recipe_name": pour[0], "target_style": pour[1]}, 9999.0, tm.formatted_date(), 75.0, 75.0, true)
		t.tap_slot.snap_loose_keg(full)
	var gm := root.get_node_or_null("GameManager")
	if gm != null:
		gm.show_toast("TEST RELEASE: walk to the folding table and press [E], then pick \"Open the taproom\".", 8.0)

static func _apply_cozy(tree: SceneTree) -> void:
	var built := CozyBrewery.build(tree)
	for why in built["refused"]:
		push_warning("[TestSetup] Test Cozy: no room for %s" % why)
	var gm := tree.root.get_node_or_null("GameManager")
	if gm != null:
		gm.show_toast("TEST COZY: a small brewery with every style of tank. Have a walk around!", 6.0)

static func _release_pallet(ksm: Node, pos: Vector2, pname: String, cases: int) -> void:
	var pal: Pallet = ksm._spawn_pallet_node(pos, pname)
	pal.set_meta("packaged_beer_data", {"recipe_name": "Test Stout", "style": "stout", "target_style": "stout",
			"total_score": 75.0, "cases_count": cases, "package_type": "bottle"})
	pal.load_cargo("bottle_cases_full", cases)

static func _apply(tree: SceneTree, size: int) -> void:
	var scene := tree.current_scene
	if scene == null:
		push_warning("[TestSetup] No current scene — aborting.")
		return
	var brewery := scene.get_node_or_null("World/Brewery")
	if brewery == null:
		push_warning("[TestSetup] World/Brewery not found — aborting.")
		return

	print("[TestSetup] Building Test KO scenario at %d BBL." % size)

	# 1) Resize the primary (starter) brewhouse. rebuild() also re-syncs the shared
	#    BrewhouseManager (size, vessel count, active_site).
	var site := _find_primary_site(tree)
	if site != null and site.has_method("rebuild"):
		site.rebuild(size)
	else:
		push_warning("[TestSetup] Primary BrewhouseSite not found — brewhouse not resized.")

	# 2) Keep BrewhouseLoadout in step so the whirlpool/lauter/holding prereqs match
	#    the vessels that were actually built.
	_sync_loadout(tree, size)

	# 3) Resize the starter fermentors to match the brewhouse.
	_resize_fermentors(brewery, size)

	# 4) Stage the pale ale at the whirlpool step.
	var mgr := _find_primary_manager(tree, site)
	if mgr != null:
		mgr.refresh_tank_lists()   # fermentors were just resized/repositioned
		_stage_whirlpool_brew(mgr, size)
	else:
		push_warning("[TestSetup] BrewhouseManager not found — brew not staged.")

	var gm := tree.root.get_node_or_null("GameManager")
	if gm != null and gm.has_method("show_toast"):
		gm.show_toast(
			"TEST KO (%d BBL): pale ale ready. Boil kettle → Whirlpool, then hose to a fermentor → Knock Out." % size,
			7.0)

## "KO-test" save slot: on load, stage a fresh boiled Pale Ale at the WHIRLPOOL
## step on the primary brewhouse (wort in the boil kettle / whirlpool) so the
## player can whirlpool and knock out right away. Brews in progress aren't
## saved, so this runs every time that slot is loaded. Skips if a brew is
## already going. Returns true if it staged one.
static func stage_ko_test(tree: SceneTree) -> bool:
	var site := _find_primary_site(tree)
	var mgr := _find_primary_manager(tree, site)
	if mgr == null:
		push_warning("[TestSetup] KO-test: no BrewhouseManager — nothing staged.")
		return false
	if bool(mgr.get("is_brewing")):
		return false
	mgr.refresh_tank_lists()
	var size: int = int(mgr.get("size_bbl")) if mgr.get("size_bbl") != null else 5
	_stage_whirlpool_brew(mgr, size)
	if not bool(mgr.get("is_brewing")):
		return false
	var gm := tree.root.get_node_or_null("GameManager")
	if gm != null and gm.has_method("show_toast"):
		gm.show_toast("KO-TEST: Pale Ale boiled and ready. Boil kettle → Whirlpool, hose to a fermentor, then Knock Out.", 7.0)
	return true

# ─── Helpers ──────────────────────────────────────────────────────────────────

static func _find_primary_site(tree: SceneTree) -> Node:
	for s in tree.get_nodes_in_group("brewhouse_site"):
		if bool(s.get("is_primary")):
			return s
	return null

static func _find_primary_manager(tree: SceneTree, site: Node) -> Node:
	if site != null and site.has_method("manager"):
		var m = site.manager()
		if m != null:
			return m
	# Fallback: the hand-placed scene manager (not parented to a BrewhouseSite).
	for mgr in tree.get_nodes_in_group("brewhouse_manager"):
		if not (mgr.get_parent() is BrewhouseSite):
			return mgr
	return null

## Mirror the built vessel roster onto BrewhouseLoadout so step prerequisites and
## the "has a whirlpool vessel?" check line up with what was placed.
static func _sync_loadout(tree: SceneTree, size: int) -> void:
	var loadout := tree.root.get_node_or_null("BrewhouseLoadout")
	if loadout == null:
		return
	var count := BrewhouseLayout.count_for_size(size)
	var roles := BrewhouseLayout.roles_for_count(count)
	loadout.size_bbl = size
	loadout.vessels["lauter_tun"] = roles.has("lauter_tun")
	loadout.vessels["holding_vessel"] = roles.has("holding_vessel")
	loadout.vessels["whirlpool"] = roles.has("whirlpool")
	loadout.mill_type = BrewhouseSpec.for_size(size).base_mill_type
	if loadout.has_signal("changed"):
		loadout.changed.emit()

## Resize every starter fermentor under the brewery to the brewhouse size, and
## respace them horizontally so the (now larger) tanks don't overlap.
static func _resize_fermentors(brewery: Node, size: int) -> void:
	var dims := VesselFactory.fermentor_dims(size, "normal")
	var fvs: Array = []
	for c in brewery.get_children():
		if c.is_in_group("fermentor_tanks"):
			fvs.append(c)
	fvs.sort_custom(func(a, b): return int(a.get("tank_id")) < int(b.get("tank_id")))

	var width_px := float(dims["footprint_tiles"]) * BrewhouseLayout.PX_PER_TILE
	var spacing := maxf(width_px + 50.0, 110.0)
	var x := 140.0
	const FV_ROW_Y := 380.0
	for fv in fvs:
		fv.set("capacity_bbl", float(size))
		fv.set("footprint_tiles", dims["footprint_tiles"])
		fv.set("height_ft", dims["height_ft"])
		fv.set("cone_drop_ft", dims["cone_drop_ft"])
		fv.set("orientation", dims.get("orientation", "vertical"))
		fv.set("tank_form", dims.get("tank_form", "normal"))
		fv.position = Vector2(x, FV_ROW_Y)
		if fv.has_method("_apply_footprint"):
			fv._apply_footprint()
		x += spacing
	print("[TestSetup] Resized %d fermentor(s) to %d BBL." % [fvs.size(), size])

## Start a pale ale and fast-forward the brew state machine to the WHIRLPOOL step,
## with the boiled wort waiting in the boil kettle.
static func _stage_whirlpool_brew(mgr: Node, size: int) -> void:
	var recipe := _pale_ale_recipe(size)
	if not mgr.start_brew(recipe):
		push_warning("[TestSetup] start_brew failed — brew not staged (need an empty fermentor?).")
		return
	# start_brew leaves us at MASH_IN with grain in the mash tun. Jump to WHIRLPOOL
	# and hand-set the vessels as though the mash/lauter/boil already happened.
	mgr.current_step = BrewhouseManager.BrewStep.WHIRLPOOL
	mgr.grain_out_pending = false
	mgr.clear_vessel("mash_tun")                         # no spent grain to clean for the test
	mgr.set_vessel_contents("boil_kettle", recipe["name"], Vessel.ContentsType.WHIRLPOOL_WORT)
	mgr.step_changed.emit(mgr.current_step)
	mgr.prereq_status_changed.emit()
	print("[TestSetup] Staged '%s' at the WHIRLPOOL step." % recipe["name"])

## A plausible American Pale Ale sized to the brewhouse. Enough keys for the
## whirlpool, knockout, and fermentation code paths to run cleanly.
static func _pale_ale_recipe(size: int) -> Dictionary:
	return DefaultRecipes.pale_ale(size)
