# packaged_beer_database.gd
# Container types the brewery can fill with finished beer.
# Counts are stored per-recipe in PackagedBeerInventory.
class_name PackagedBeerDatabase

enum ContainerKind { KEG, CAN_PALLET, BOTTLE_PALLET, CROWLER, GROWLER }

class ContainerDef:
	var display_name: String = ""
	var kind: int = ContainerKind.KEG
	var volume_gal: float = 0.0   # single-container volume
	var notes: String = ""

static var _list: Array = []

static func _make(n: String, k: int, v: float, notes: String = "") -> ContainerDef:
	var c = ContainerDef.new()
	c.display_name = n
	c.kind         = k
	c.volume_gal   = v
	c.notes        = notes
	return c

static func _build() -> void:
	var KG = ContainerKind.KEG
	var CP = ContainerKind.CAN_PALLET
	var BP = ContainerKind.BOTTLE_PALLET
	var CR = ContainerKind.CROWLER
	var GR = ContainerKind.GROWLER
	_list = [
		# ── Kegs (standard industry sizes) ────────────────────
		_make("1/6 BBL Keg",   KG, 5.16,  "Sixtel — small taps"),
		_make("1/4 BBL Keg",   KG, 7.75,  "Pony keg"),
		_make("1/2 BBL Keg",   KG, 15.5,  "Full-size keg"),

		# ── Cans (sold by pallet; ~100 cases/pallet = 2400 12oz) ──
		_make("12 oz Can Pallet", CP, 225.0, "~2400 cans"),
		_make("16 oz Can Pallet", CP, 300.0, "~2400 cans"),

		# ── Bottles ───────────────────────────────────────────
		_make("12 oz Bottle Pallet", BP, 225.0, "~2400 bottles"),
		_make("22 oz Bomber Pallet", BP, 135.0),
		_make("750 ml Belgian Pallet", BP, 198.0, "Cork-finished"),

		# ── Takeaway ──────────────────────────────────────────
		_make("Crowler (32 oz)",  CR, 0.25),
		_make("Growler (64 oz)",  GR, 0.5),
	]

static func all_containers() -> Array:
	if _list.is_empty():
		_build()
	return _list

static func kind_label(k: int) -> String:
	match k:
		ContainerKind.KEG:           return "Keg"
		ContainerKind.CAN_PALLET:    return "Can Pallet"
		ContainerKind.BOTTLE_PALLET: return "Bottle Pallet"
		ContainerKind.CROWLER:       return "Crowler"
		ContainerKind.GROWLER:       return "Growler"
	return ""
