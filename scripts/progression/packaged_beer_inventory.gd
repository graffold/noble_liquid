# packaged_beer_inventory.gd — Autoload singleton. Register as "PackagedBeerInventory".
#
# Tracks how many of each container (kegs / can pallets / bottles / crowlers /
# growlers) the brewery has filled with each recipe.
#
# Shape:
#   bins[recipe_name][container_name] = int
extends Node

signal changed

var bins: Dictionary = {}

func _ready() -> void:
	# Seed with an example entry so the UI shows something at start.
	# NOTE: this list is NOT the real stock (the Packaged Beer tab reads the real kegs + case pallets via
	# VenueAccounts.stock_detail). Gifting (BrewerRelations) and social posts still read it.
	add("Liquid Bliss Pale Ale", "1/2 BBL Keg", 3)
	add("Liquid Bliss Pale Ale", "12 oz Can Pallet", 1)
	add("Heights Hazy", "1/6 BBL Keg", 2)

func add(recipe: String, container: String, n: int = 1) -> void:
	if not bins.has(recipe):
		bins[recipe] = {}
	bins[recipe][container] = bins[recipe].get(container, 0) + n
	changed.emit()

func remove(recipe: String, container: String, n: int = 1) -> bool:
	var have = bins.get(recipe, {}).get(container, 0)
	if have < n: return false
	bins[recipe][container] = have - n
	changed.emit()
	return true

func get_count(recipe: String, container: String) -> int:
	return bins.get(recipe, {}).get(container, 0)

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "bins": bins.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	bins = data.get("bins", {})

## Flattened list of lines for a UI list: ["Recipe — Container: N", ...]
func as_lines() -> Array:
	var out = []
	for recipe in bins.keys():
		for container in bins[recipe].keys():
			var n = bins[recipe][container]
			if n > 0:
				out.append("%s — %s × %d" % [recipe, container, n])
	out.sort()
	return out
