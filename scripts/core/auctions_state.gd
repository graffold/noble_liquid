# auctions_state.gd — Autoload singleton. Add to Project > Autoload as
# "AuctionsState".
#
# BusinessPurchasing's new REGIONS branch: other breweries around the country
# occasionally sell off equipment they've outgrown or don't need anymore.
# Once a month, a handful of used-equipment listings go up — a couple from
# local sellers (folks already in NpcDirectory, plus Theo the handyman, whose
# whole bio is "great deals on used gear") and, once you've unlocked a region
# on the Purchasing tree, one more from a brewery out that way. Used gear is
# always cheaper than new, and rougher condition means a steeper discount but
# some real wear-and-tear — for fermentors that means starting infection_load
# instead of a spotless tank (bright tanks don't have that field, so their
# condition is cosmetic/price-only for now).
#
# EFFICIENCY/QUALITY/QUANTITY/SPEED all apply at purchase time, same as the
# CO2 and chemical orders in co2_supply.gd / cip_supplies.gd.
extends Node

signal listings_changed

# ── Config ────────────────────────────────────────────────────────────────────

## REGIONS branch tiers, in unlock order. Tier N unlocks this region AND every
## one before it (same "how far out does your network reach" progression as
## the branch's prereq chain).
const REGION_ORDER: Array = ["northeast", "midwest", "south", "west_coast"]
const REGION_LABELS := {
	"local": "Local", "northeast": "Northeast", "midwest": "Midwest",
	"south": "South", "west_coast": "West Coast",
}
## Days for a won auction to arrive, before BusinessPurchasing SPEED shaves it
## down. Local sellers can just drop it off; everywhere else it's a real haul.
const PICKUP_DAYS := {
	"local": 0, "northeast": 5, "midwest": 5, "south": 5, "west_coast": 6,
}

## Invented sellers for the regions the game doesn't otherwise model — local
## listings instead draw on the real NpcDirectory roster (see _local_seller()).
const REGION_BREWERIES := {
	"northeast": ["Granite Hollow Brewing", "Harborline Ale Works",
			"Old Millstone Brewing Co", "Slate Ridge Brewery"],
	"midwest": ["Prairie Wind Brewing", "Cornbelt Ale House",
			"Great Lakes Forge Brewing", "Flatland Brewing Co"],
	"south": ["Magnolia Row Brewing", "Red Clay Brewhouse",
			"Bayou Line Brewing", "Kudzu Trail Ales"],
	"west_coast": ["Redwood Coast Brewing", "Pacific Ridge Brewery",
			"Golden Fog Ale Works", "Sierra Line Brewing"],
}

## Condition tiers a listing can roll, cheapest/roughest last. price_mult is
## against the equivalent NEW catalog price; infection_start only matters for
## fermentors (see BeerQualityCalculator-adjacent infection_load on FermentorTank).
const CONDITION_TIERS: Array = [
	{"key": "like_new", "label": "Like New",  "price_mult": 0.85, "infection_start": 0.0},
	{"key": "good",     "label": "Good",      "price_mult": 0.65, "infection_start": 0.10},
	{"key": "fair",     "label": "Fair",      "price_mult": 0.45, "infection_start": 0.25},
	{"key": "rough",    "label": "Rough",     "price_mult": 0.25, "infection_start": 0.45},
]

## BusinessPurchasing QUALITY: chance a listing's condition rolls one tier
## better than what's shown, at the same price — a lucky inspection.
const QUALITY_UPGRADE_STEP: int = 1
## BusinessPurchasing QUANTITY: chance of a flat cash rebate after purchase —
## the seller throws in spare parts you end up reselling.
const BONUS_REBATE: float = 150.0

var listings: Array = []           # [{id, region, seller, type, capacity_bbl, label, ...}]
var _pending_deliveries: Array = [] # [{listing (dupe), arrival_day}]
var _next_listing_id: int = 1
var _last_refresh_month: int = -1
var _last_refresh_year: int = -1

# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		if not tm.day_changed.is_connected(_on_day_changed):
			tm.day_changed.connect(_on_day_changed)
		if not tm.hour_changed.is_connected(_on_hour_changed):
			tm.hour_changed.connect(_on_hour_changed)

func _on_day_changed(_day: int, month: int, year: int) -> void:
	if (month != _last_refresh_month or year != _last_refresh_year):
		_refresh_listings()
		_last_refresh_month = month
		_last_refresh_year = year

func _on_hour_changed(_hour: int) -> void:
	_check_pending_deliveries()

# ── Region access (BusinessPurchasing REGIONS) ───────────────────────────────

func _highest_unlocked_tier(tree_key: String, branch_name: String) -> int:
	var best: int = 0
	for n in SkillTreeDatabase.tree_nodes(tree_key):
		if String(n.get("branch", "")).to_upper() == branch_name.to_upper() \
				and SkillTreeProgress.unlocked.has(n.get("id")):
			best = maxi(best, int(n.get("tier", 0)))
	return best

func region_label(region_key: String) -> String:
	return String(REGION_LABELS.get(region_key, region_key))

## Every region the player currently has auction access to (always includes
## "local").
func unlocked_regions() -> Array:
	var out: Array = ["local"]
	var tier: int = _highest_unlocked_tier("BusinessPurchasing", "REGIONS")
	for i in range(mini(tier, REGION_ORDER.size())):
		out.append(REGION_ORDER[i])
	return out

# ── Listing generation (monthly) ──────────────────────────────────────────────

func _refresh_listings() -> void:
	listings.clear()
	var regions: Array = unlocked_regions()
	var local_count: int = randi_range(1, 2)
	for i in local_count:
		listings.append(_make_listing("local"))
	for region in regions:
		if region == "local":
			continue
		listings.append(_make_listing(region))
	listings_changed.emit()

func _brewhouse_bbl() -> int:
	var bh_bbl: int = 5
	for site in get_tree().get_nodes_in_group("brewhouse_site"):
		bh_bbl = maxi(bh_bbl, int(site.get("size_bbl")))
	return bh_bbl

func _make_listing(region: String) -> Dictionary:
	var bh_bbl: int = _brewhouse_bbl()
	var is_fermentor: bool = randf() < 0.65
	var catalog: Array = VesselFactory.get_fermentor_catalog(bh_bbl) if is_fermentor \
			else VesselFactory.get_bright_tank_catalog(bh_bbl)
	var available: Array = catalog.filter(func(c): return bool(c.get("available", false)))
	if available.is_empty():
		available = catalog
	var base: Dictionary = available[randi() % available.size()]
	var condition: Dictionary = CONDITION_TIERS[randi() % CONDITION_TIERS.size()]

	var new_price: float = float(base["price"])
	var price: float = new_price * float(condition["price_mult"])

	_next_listing_id += 1
	return {
		"id": _next_listing_id,
		"region": region,
		"seller": _seller_name(region),
		"type": base["type"],
		"capacity_bbl": base["capacity_bbl"],
		"label": base["label"],
		"dims": base.get("dims", {}),
		"new_price": new_price,
		"condition_key": condition["key"],
		"condition_label": condition["label"],
		"price": price,
	}

func _seller_name(region: String) -> String:
	if region == "local":
		return _local_seller()
	var names: Array = REGION_BREWERIES.get(region, ["An out-of-town brewery"])
	return names[randi() % names.size()]

## Local sellers draw on the real NpcDirectory roster — brewery owners, plus
## Theo the handyman (no brewery of his own, but "great deals on used gear"
## is literally his bio).
func _local_seller() -> String:
	var candidates: Array = []
	for n in NpcDirectory.all_npcs():
		if n.brewery != "":
			candidates.append("%s (%s)" % [n.brewery, n.npc_name])
	candidates.append("Theo's salvage yard")
	return candidates[randi() % candidates.size()]

# ── Purchasing ────────────────────────────────────────────────────────────────

func _purchasing_discount_mult() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	return 1.0 - pct / 100.0

func _find_listing(listing_id: int) -> Dictionary:
	for l in listings:
		if int(l["id"]) == listing_id:
			return l
	return {}

## What buying this listing right now would actually cost (EFFICIENCY applied).
func quoted_price(listing_id: int) -> float:
	var l: Dictionary = _find_listing(listing_id)
	if l.is_empty():
		return 0.0
	return float(l["price"]) * _purchasing_discount_mult()

## Buy a listing: spends money, rolls QUALITY/QUANTITY, and either spawns the
## vessel immediately (local, or SPEED shaved the trip to same-day) or queues
## a pending delivery. Returns "" on success, else a reason it couldn't be bought.
func buy_listing(listing_id: int) -> String:
	var l: Dictionary = _find_listing(listing_id)
	if l.is_empty():
		return "That listing is gone."

	var cost: float = quoted_price(listing_id)
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(cost):
		return "Not enough money (need $%.0f)." % cost
	em.spend_money(cost)
	listings.erase(l)

	# QUALITY: a chance the tank turns out to be in better shape than listed.
	var quality_chance: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0
	var condition_key: String = l["condition_key"]
	var upgraded: bool = false
	if quality_chance > 0.0 and randf() < quality_chance:
		var idx: int = _condition_index(condition_key)
		if idx > 0:
			condition_key = CONDITION_TIERS[maxi(0, idx - QUALITY_UPGRADE_STEP)]["key"]
			upgraded = true

	# QUANTITY: a chance of a flat cash rebate — spare parts you resell.
	var quantity_chance: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "QUANTITY", "percent", SkillTreeProgress.unlocked) / 100.0
	var got_rebate: bool = quantity_chance > 0.0 and randf() < quantity_chance
	if got_rebate and em:
		em.add_money(BONUS_REBATE)

	var days: int = int(PICKUP_DAYS.get(l["region"], 5))
	var speed_pct: float = SkillTreeDatabase.max_effect(
			"BusinessPurchasing", "SPEED", "percent", SkillTreeProgress.unlocked)
	days = maxi(0, int(round(float(days) * (1.0 - speed_pct / 100.0))))

	var delivery: Dictionary = l.duplicate(true)
	delivery["condition_key"] = condition_key
	delivery["upgraded"] = upgraded
	delivery["got_rebate"] = got_rebate

	if days <= 0:
		_spawn_vessel(delivery)
	else:
		var tm = get_node_or_null("/root/TimeManager")
		delivery["arrival_day"] = (tm.total_day_count() if tm else 0) + days
		_pending_deliveries.append(delivery)

	listings_changed.emit()
	return ""

func _condition_index(key: String) -> int:
	for i in CONDITION_TIERS.size():
		if CONDITION_TIERS[i]["key"] == key:
			return i
	return 0

func get_pending_deliveries() -> Array:
	return _pending_deliveries.duplicate(true)

# ── Delivery / spawning ───────────────────────────────────────────────────────

func _check_pending_deliveries() -> void:
	if _pending_deliveries.is_empty():
		return
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else 0
	var arrived: Array = []
	for d in _pending_deliveries:
		if today >= int(d.get("arrival_day", 0)):
			arrived.append(d)
	for d in arrived:
		_pending_deliveries.erase(d)
		_spawn_vessel(d)

func _spawn_vessel(listing: Dictionary) -> void:
	var scene_root = get_tree().current_scene
	if scene_root == null:
		return
	var brewery = scene_root.get_node_or_null("World/Brewery")
	if brewery == null:
		brewery = scene_root

	var condition: Dictionary = CONDITION_TIERS[_condition_index(listing["condition_key"])]
	var new_vessel: StaticBody2D

	if listing["type"] == "fermentor":
		var new_id = VesselFactory.next_fermentor_id(get_tree())
		var pos = Vector2(105 + (new_id - 1) * 100, 380)
		new_vessel = VesselFactory.create_fermentor(
				new_id, float(listing["capacity_bbl"]), pos, listing.get("dims", {}))
		new_vessel.set("infection_load", float(condition.get("infection_start", 0.0)))
	else:
		var new_id = VesselFactory.next_bright_tank_id(get_tree())
		var pos = Vector2(110 + (new_id - 1) * 120, 550)
		new_vessel = VesselFactory.create_bright_tank(
				new_id, float(listing["capacity_bbl"]), pos, listing.get("dims", {}))

	brewery.add_child(new_vessel)

	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		var msg := "Used %s arrived from %s (%s condition)." % \
				[listing["label"], listing["seller"], condition["label"]]
		if bool(listing.get("upgraded", false)):
			msg += " Turned out better than advertised!"
		if bool(listing.get("got_rebate", false)):
			msg += " Seller threw in spare parts — $%.0f back." % BONUS_REBATE
		gm.show_toast(msg, 4.0)

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"listings": listings.duplicate(true),
		"pending_deliveries": _pending_deliveries.duplicate(true),
		"next_listing_id": _next_listing_id,
		"last_refresh_month": _last_refresh_month,
		"last_refresh_year": _last_refresh_year,
	}

func load_save_data(data: Dictionary) -> void:
	var l = data.get("listings", [])
	listings = l.duplicate(true) if l is Array else []
	var p = data.get("pending_deliveries", [])
	_pending_deliveries = p.duplicate(true) if p is Array else []
	_next_listing_id = int(data.get("next_listing_id", 1))
	_last_refresh_month = int(data.get("last_refresh_month", -1))
	_last_refresh_year = int(data.get("last_refresh_year", -1))
