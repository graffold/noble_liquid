# style_clone_database.gd
# ─────────────────────────────────────────────────────────────────────────────
# Authentic "clone" grain-bill & hop selections for every beer style.
# Used by Easy Mode to auto-fill a realistic starting recipe.
#
# Each entry maps a style name (must match BeerStyleDatabase exactly) to:
#   base_malt          – display_name from GrainDatabase (base_malts)
#   specialty          – Array of { "name": display_name, "pct": float }
#                        (these are % of total grain bill)
#   hops               – Array of display_names from HopDatabase (boil additions)
#   dry_hops           – Array of display_names (optional dry-hop suggestions)
#   dry_hop_lb_per_bbl – pounds of dry hops per barrel (default rate for easy mode)
#                        0.0 = no dry hops, 0.5 = pale ale minimum, up to 5.0 for hazy
# ─────────────────────────────────────────────────────────────────────────────
class_name StyleCloneDatabase

static var _clones: Dictionary = {}

static func _build() -> void:
	_clones = {
		# ═══════════════════════════════════════════════════════════════════════
		#  PACIFIC HOP / COPPER RIDGE / FOGBREAK (American Yeast Families)
		# ═══════════════════════════════════════════════════════════════════════
		"American Light Lager": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Flaked Rice", "pct": 20.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Lager": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Flaked Corn", "pct": 15.0 },
			],
			"hops": ["Cluster", "Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Wheat": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Wheat Malt", "pct": 50.0 },
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Cascade", "Centennial"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Blonde Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-10", "pct": 5.0 },
				{ "name": "Honey Malt", "pct": 3.0 },
			],
			"hops": ["Cascade"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Pale Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Victory Malt", "pct": 3.0 },
			],
			"hops": ["Cascade", "Centennial"],
			"dry_hops": ["Amarillo"],
			"dry_hop_lb_per_bbl": 0.75,
		},
		"American IPA": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Centennial", "Citra", "Simcoe"],
			"dry_hops": ["Citra", "Mosaic"],
			"dry_hop_lb_per_bbl": 2.0,
		},
		"New England IPA": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Flaked Oats", "pct": 10.0 },
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Citra", "Mosaic", "Galaxy"],
			"dry_hops": ["Citra", "Galaxy"],
			"dry_hop_lb_per_bbl": 4.0,
		},
		"Double IPA": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-40", "pct": 3.0 },
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Columbus (CTZ)", "Simcoe", "Citra"],
			"dry_hops": ["Citra", "Simcoe"],
			"dry_hop_lb_per_bbl": 3.0,
		},
		"American Amber Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-60", "pct": 8.0 },
				{ "name": "Victory Malt", "pct": 5.0 },
			],
			"hops": ["Cascade", "Centennial"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Brown Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-60", "pct": 8.0 },
				{ "name": "Chocolate Malt", "pct": 4.0 },
				{ "name": "Victory Malt", "pct": 5.0 },
			],
			"hops": ["Willamette", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Stout": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Roasted Barley", "pct": 8.0 },
				{ "name": "Chocolate Malt", "pct": 5.0 },
				{ "name": "C-80", "pct": 5.0 },
			],
			"hops": ["Cascade", "Centennial"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Porter": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Chocolate Malt", "pct": 7.0 },
				{ "name": "C-60", "pct": 6.0 },
				{ "name": "C-80", "pct": 3.0 },
			],
			"hops": ["Willamette", "Cascade"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"American Barleywine": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "C-80", "pct": 3.0 },
				{ "name": "Victory Malt", "pct": 3.0 },
			],
			"hops": ["Chinook", "Centennial", "Cascade"],
			"dry_hops": ["Cascade"],
			"dry_hop_lb_per_bbl": 0.5,
		},
		"American Sour (Kettle Sour)": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Acidulated Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Fruited Sour": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Acidulated Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Pastry Stout": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Chocolate Malt", "pct": 8.0 },
				{ "name": "C-120", "pct": 5.0 },
				{ "name": "Flaked Oats", "pct": 8.0 },
				{ "name": "Honey Malt", "pct": 5.0 },
			],
			"hops": ["Magnum"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Milkshake IPA": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Flaked Oats", "pct": 10.0 },
				{ "name": "Carapils", "pct": 5.0 },
			],
			"hops": ["Citra", "Mosaic"],
			"dry_hops": ["Citra", "Mosaic"],
			"dry_hop_lb_per_bbl": 3.5,
		},
		"Barrel-Aged Stout": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Roasted Barley", "pct": 8.0 },
				{ "name": "Chocolate Malt", "pct": 6.0 },
				{ "name": "C-120", "pct": 4.0 },
				{ "name": "Flaked Oats", "pct": 5.0 },
			],
			"hops": ["Magnum", "Chinook"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},

		# ═══════════════════════════════════════════════════════════════════════
		#  PUB CLASSIC (English Yeast Family)
		# ═══════════════════════════════════════════════════════════════════════
		"Ordinary Bitter": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Biscuit Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Best Bitter": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-60", "pct": 6.0 },
				{ "name": "Biscuit Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"ESB": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-60", "pct": 7.0 },
				{ "name": "C-80", "pct": 3.0 },
				{ "name": "Victory Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": ["East Kent Goldings"],
			"dry_hop_lb_per_bbl": 0.5,
		},
		"English Pale Ale": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Biscuit Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"English IPA": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-60", "pct": 6.0 },
				{ "name": "Victory Malt", "pct": 4.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle", "Northern Brewer"],
			"dry_hops": ["East Kent Goldings"],
			"dry_hop_lb_per_bbl": 1.0,
		},
		"English Porter": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "Chocolate Malt", "pct": 6.0 },
				{ "name": "C-80", "pct": 5.0 },
				{ "name": "Biscuit Malt", "pct": 4.0 },
			],
			"hops": ["Fuggle", "East Kent Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Oatmeal Stout": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "Flaked Oats", "pct": 10.0 },
				{ "name": "Chocolate Malt", "pct": 5.0 },
				{ "name": "Roasted Barley", "pct": 4.0 },
				{ "name": "C-60", "pct": 4.0 },
			],
			"hops": ["Fuggle", "East Kent Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		# Classic dry stout: pale base, ~10% roasted barley for the coffee/dry
		# roast and black colour, flaked wheat standing in for flaked barley
		# (creamy body + head), a touch of chocolate to round the roast.
		"Irish Red Ale": {
			"base_malt": "Pale Ale Malt",
			"specialty": [
				{ "name": "C-40", "pct": 6.0 },
				{ "name": "Victory Malt", "pct": 3.0 },
				{ "name": "Roasted Barley", "pct": 1.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Dry Irish Stout": {
			"base_malt": "Pale Ale Malt",
			"specialty": [
				{ "name": "Roasted Barley", "pct": 10.0 },
				{ "name": "Flaked Wheat", "pct": 10.0 },
				{ "name": "Chocolate Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Winter Warmer": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-80", "pct": 8.0 },
				{ "name": "Biscuit Malt", "pct": 4.0 },
				{ "name": "C-120", "pct": 3.0 },
				{ "name": "Chocolate Malt", "pct": 2.0 },
			],
			"hops": ["Fuggle", "East Kent Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Cream Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Flaked Corn", "pct": 15.0 },
				{ "name": "C-10", "pct": 3.0 },
			],
			"hops": ["Liberty", "Mt. Hood"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Pumpkin Ale": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Munich Light", "pct": 10.0 },
				{ "name": "C-60", "pct": 7.0 },
				{ "name": "Biscuit Malt", "pct": 3.0 },
			],
			"hops": ["Willamette"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Wet-Hopped IPA": {
			"base_malt": "American 2-Row",
			"specialty": [
				{ "name": "Carapils", "pct": 4.0 },
				{ "name": "C-10", "pct": 3.0 },
			],
			"hops": ["Cascade", "Centennial"],
			"dry_hops": ["Cascade"],
			"dry_hop_lb_per_bbl": 1.0,
		},
		"English Barleywine": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-80", "pct": 6.0 },
				{ "name": "Special B", "pct": 3.0 },
				{ "name": "Victory Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Old Ale": {
			"base_malt": "Maris Otter",
			"specialty": [
				{ "name": "C-80", "pct": 6.0 },
				{ "name": "Special B", "pct": 4.0 },
				{ "name": "Aromatic Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings", "Fuggle"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},

		# ═══════════════════════════════════════════════════════════════════════
		#  OLD COUNTRY LAGER / BAVARIAN WHEAT (German Yeast Families)
		# ═══════════════════════════════════════════════════════════════════════
		"Kölsch": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Tettnang"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Helles Lager": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Tettnang"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Pilsner (German)": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 2.0 },
			],
			"hops": ["Saaz", "Hallertau Mittelfrüh", "Tettnang"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Märzen": {
			"base_malt": "Vienna Malt",
			"specialty": [
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Melanoidin Malt", "pct": 4.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Tettnang"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Hefeweizen": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Wheat Malt", "pct": 60.0 },
				{ "name": "Carapils", "pct": 2.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Tettnang"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Berliner Weisse": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Acidulated Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Gose": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Acidulated Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Czech Pale Lager": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Saaz"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Czech Amber Lager": {
			"base_malt": "Vienna Malt",
			"specialty": [
				{ "name": "Munich Light", "pct": 10.0 },
				{ "name": "C-40", "pct": 5.0 },
				{ "name": "Melanoidin Malt", "pct": 3.0 },
			],
			"hops": ["Saaz"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Irish Amber Lager": {
			"base_malt": "Pale Ale Malt",
			"specialty": [
				{ "name": "Munich Light", "pct": 10.0 },
				{ "name": "C-60", "pct": 9.0 },
				{ "name": "Melanoidin Malt", "pct": 3.0 },
			],
			"hops": ["East Kent Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Czech Dark Lager": {
			"base_malt": "Munich Light",
			"specialty": [
				{ "name": "Carafa I", "pct": 3.0 },
				{ "name": "C-60", "pct": 5.0 },
				{ "name": "Melanoidin Malt", "pct": 4.0 },
			],
			"hops": ["Saaz"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},

		# ═══════════════════════════════════════════════════════════════════════
		#  ABBEY GOLD (Belgian Yeast Family)
		# ═══════════════════════════════════════════════════════════════════════
		"Saison": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Saaz", "Styrian Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Belgian Witbier": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 3.0 },
			],
			"hops": ["Saaz", "Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Belgian Dubbel": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Special B", "pct": 5.0 },
				{ "name": "C-80", "pct": 4.0 },
				{ "name": "Aromatic Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Styrian Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Belgian Tripel": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Carapils", "pct": 4.0 },
			],
			"hops": ["Saaz", "Styrian Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Belgian Dark Strong": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Special B", "pct": 5.0 },
				{ "name": "C-120", "pct": 3.0 },
				{ "name": "Aromatic Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh", "Styrian Goldings"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
		"Barrel-Aged Sour": {
			"base_malt": "Pilsner Malt",
			"specialty": [
				{ "name": "Acidulated Malt", "pct": 5.0 },
			],
			"hops": ["Hallertau Mittelfrüh"],
			"dry_hops": [],
			"dry_hop_lb_per_bbl": 0.0,
		},
	}

## Look up the clone recipe for a style.  Returns empty dict if not found.
static func get_clone(style_name: String):
	if _clones.is_empty():
		_build()
	if _clones.has(style_name):
		return _clones[style_name]
	return {}

## Convenience: get base malt display name for a style.
static func base_malt_for(style_name: String):
	var c = get_clone(style_name)
	if c.is_empty():
		return "American 2-Row"
	return c["base_malt"]

## Convenience: get specialty malt entries for a style.
static func specialties_for(style_name: String):
	var c = get_clone(style_name)
	if c.is_empty():
		return []
	return c["specialty"]

## Convenience: get boil hop display names for a style.
static func hops_for(style_name: String):
	var c = get_clone(style_name)
	if c.is_empty():
		return ["Cascade"]
	return c["hops"]

## Convenience: get dry hop display names for a style.
static func dry_hops_for(style_name: String):
	var c = get_clone(style_name)
	if c.is_empty():
		return []
	return c["dry_hops"]

## Convenience: get the dry hop rate in lb/bbl for a style.
## Returns 0.0 if the style has no dry hops or isn't found.
static func dry_hop_lb_per_bbl_for(style_name: String) -> float:
	var c = get_clone(style_name)
	if c.is_empty():
		return 0.0
	return c.get("dry_hop_lb_per_bbl", 0.0)
