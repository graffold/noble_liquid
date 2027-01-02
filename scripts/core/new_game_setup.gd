# new_game_setup.gd — shared Fast / Medium / Detailed new-game helpers.
#
# Title-screen Quick Start and the Medium essentials screen apply a curated
# starter identity here, then drop the player onto the brewery floor. Detailed
# still runs the original naming → livery → character-creator chain.
class_name NewGameSetup
extends RefCounted

const TIER_FAST := "fast"
const TIER_MEDIUM := "medium"
const TIER_DETAILED := "detailed"

const TIERS := [
	{"id": "fast", "label": "Fast (Instant Play)", "blurb": "One click. Starter name, logo, and brewer — Day 1 on the floor."},
	{"id": "medium", "label": "Medium (Quick Essentials)", "blurb": "Pick a name, a brewer, and a logo, then open the brewery."},
	{"id": "detailed", "label": "Detailed (Full Custom)", "blurb": "Save slot, naming, full logo editor, and the 8-tab brewer creator."},
]

const STARTER_BREWERY_NAMES := [
	"Liquid Bliss",
	"Hearth & Kettle",
	"Copper Kettleworks",
	"Willow & Wort",
	"North Barrel Brewing",
	"Sunday Mash House",
]

const STARTER_BREWER_PRESETS := [
	{"id": "hearth", "label": "Hearth Brewer", "body": "masc", "hairstyle": "short", "hat": "brewcap", "facial_hair": "stubble", "outfit": "apron", "accessory": "none", "hair_color": "6b3f22", "shirt_color": "b5652c", "apron_color": "e2d3b0"},
	{"id": "cellar", "label": "Cellar Hand", "body": "fem", "hairstyle": "bun", "hat": "bandana", "facial_hair": "none", "outfit": "overalls", "accessory": "freckles", "hair_color": "3a2d20", "shirt_color": "5a7f86", "apron_color": "e2d3b0"},
	{"id": "taproom", "label": "Taproom Lead", "body": "masc", "hairstyle": "fade", "hat": "none", "facial_hair": "goatee", "outfit": "vest", "accessory": "glasses", "hair_color": "1b1410", "shirt_color": "3c4552", "apron_color": "f5efe0"},
	{"id": "orchard", "label": "Orchard Brewer", "body": "fem", "hairstyle": "wavy", "hat": "none", "facial_hair": "none", "outfit": "flannel", "accessory": "pendant", "hair_color": "8a4f2a", "shirt_color": "8b1e1e", "apron_color": "e2d3b0"},
	{"id": "nightshift", "label": "Night Shift", "body": "masc", "hairstyle": "undercut", "hat": "beanie", "facial_hair": "full", "outfit": "hoodie", "accessory": "none", "hair_color": "241b12", "shirt_color": "2b323c", "apron_color": "c9b48a"},
	{"id": "garden", "label": "Garden Brewer", "body": "fem", "hairstyle": "pixie", "hat": "seedcap", "facial_hair": "none", "outfit": "henley", "accessory": "towel", "hair_color": "a1701a", "shirt_color": "4f8a5c", "apron_color": "f5efe0"},
]

const STARTER_LOGO_PRESETS := [
	{"id": "gold_hop", "label": "Gold Hop", "shape": "hop", "base_color": "d4a832ff", "mark_color": "2f5f78ff", "brand_color": "335757"},
	{"id": "copper_pint", "label": "Copper Pint", "shape": "pint", "base_color": "b5652cff", "mark_color": "fbf5f0ff", "brand_color": "6b3f22"},
	{"id": "teal_barrel", "label": "Teal Barrel", "shape": "barrel", "base_color": "2f5f78ff", "mark_color": "f2cf7eff", "brand_color": "24506a"},
	{"id": "orchard_leaf", "label": "Orchard Leaf", "shape": "leaf", "base_color": "2e7d32ff", "mark_color": "f4f1eaff", "brand_color": "2e5a34"},
	{"id": "night_moon", "label": "Night Moon", "shape": "moon", "base_color": "4a3b57ff", "mark_color": "f9d27aff", "brand_color": "3a2d44"},
	{"id": "hearth_sun", "label": "Hearth Sun", "shape": "sun", "base_color": "e3a345ff", "mark_color": "8b1e1eff", "brand_color": "7a4a22"},
]


## First empty save slot, or -1 when every SaveSystem.MAX_SLOTS slot is occupied.
static func first_open_slot() -> int:
	for i in SaveSystem.MAX_SLOTS:
		if not SaveSystem.slot_exists(i):
			return i
	return -1


static func skips_setup_overlays(tier: String) -> bool:
	# Fast and Medium skip the naming / livery / creator chain.
	# Detailed keeps the original overlay flow.
	if tier == "detailed":
		return false
	return tier == "fast" or tier == "medium"


static func random_brewery_name() -> String:
	return STARTER_BREWERY_NAMES[randi() % STARTER_BREWERY_NAMES.size()]


static func default_brewery_name() -> String:
	return STARTER_BREWERY_NAMES[0]


static func brewer_preset(index: int) -> Dictionary:
	return STARTER_BREWER_PRESETS[posmod(index, STARTER_BREWER_PRESETS.size())]


static func logo_preset(index: int) -> Dictionary:
	return STARTER_LOGO_PRESETS[posmod(index, STARTER_LOGO_PRESETS.size())]


static func look_from_preset(preset: Dictionary) -> CharacterAppearance:
	var look := CharacterAppearance.new()
	look.from_dict(preset)
	return look


static func logo_design_from_preset(preset: Dictionary, brewery_name: String) -> Dictionary:
	var design := LiveryDesign.new()
	design.transparent_bg = true
	design.base_color = Color.from_string("#" + str(preset.get("base_color", "d4a832ff")), design.base_color)
	var mark := LiveryDesign.new_shape(str(preset.get("shape", "hop")))
	mark["color"] = str(preset.get("mark_color", "ffffffff"))
	mark["u"] = 0.5
	mark["v"] = 0.42
	mark["size"] = 0.42
	mark["size_x"] = 0.42
	mark["size_y"] = 0.42
	var caption := LiveryDesign.new_text(brewery_name if brewery_name.strip_edges() != "" else default_brewery_name(), 28.0)
	caption["v"] = 0.78
	caption["color"] = str(preset.get("mark_color", "ffffffff"))
	design.elements = [mark, caption]
	return design.to_dict()


static func apply_identity(brewery_name: String, logo_preset_data: Dictionary, brewer_preset_data: Dictionary) -> void:
	var gm := _game_manager()
	var name := brewery_name.strip_edges()
	if name == "":
		name = default_brewery_name()
	if gm:
		gm.brewery_name = name
		gm.farm_name = ""
		gm.brewery_logo = logo_design_from_preset(logo_preset_data, name)
		gm.brand_color = Color.from_string("#" + str(logo_preset_data.get("brand_color", "335757")), gm.brand_color)
	LookSource.set_look(look_from_preset(brewer_preset_data))


static func apply_fast_defaults() -> void:
	var name := random_brewery_name()
	var logo: Dictionary = STARTER_LOGO_PRESETS[randi() % STARTER_LOGO_PRESETS.size()]
	var brewer: Dictionary = STARTER_BREWER_PRESETS[randi() % STARTER_BREWER_PRESETS.size()]
	apply_identity(name, logo, brewer)


## Prepare GameManager / SaveSystem and enter the brewery. Fast applies starters
## here; Medium applies them on its own screen first. Detailed leaves identity
## to the original overlay chain.
static func launch_new_game(tree: SceneTree, slot: int, tier: String) -> void:
	SaveSystem.active_slot = slot
	SaveSystem.save_label = ""
	var gm := _game_manager()
	if gm:
		gm.is_new_game = true
		gm.new_game_setup_tier = tier
		gm.skip_setup_overlays = skips_setup_overlays(tier)
		gm.unlocked_award_stamps = []
		gm.lines_start_broken = slot >= 0                  # not on a test day
	TankView.reset()
	if tier == TIER_FAST:
		apply_fast_defaults()
	preload("res://scripts/ui/nl_pour_loading.gd").go_to(tree, "res://scenes/main.tscn")


## The slot page's "Test Release" button: straight into a bottle release day. Uses no
## save slot, so it can't touch a real game.
static func launch_test_release(tree: SceneTree) -> void:
	apply_identity(TestSetup.RELEASE_NAME, STARTER_LOGO_PRESETS[0], STARTER_BREWER_PRESETS[0])
	launch_new_game(tree, -1, TIER_MEDIUM)


static func _game_manager() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("GameManager")
	return null
