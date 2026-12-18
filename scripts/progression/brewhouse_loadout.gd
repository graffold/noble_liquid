# brewhouse_loadout.gd — Autoload singleton. Register as "BrewhouseLoadout".
#
# Tracks the player's CURRENT brewhouse configuration:
#   - size in BBL
#   - vessels they own (mash tun, lauter tun, boil kettle, whirlpool, HX, etc.)
#   - mill + mill upgrades
#   - mash tun, lauter tun, kettle, whirlpool modifiers (per "6 ingrainces.pdf")
#
# The Recipe Creation page + Computer → Inventory tab both read from this so
# the ABV calc and the displayed spec stay in sync.
extends Node

signal changed

@export var size_bbl: int = 5

# Present vessels (true/false).
var vessels: Dictionary = {
	"mash_tun":        true,
	"lauter_tun":      false,  # combined mash/lauter at 5 BBL
	"holding_vessel":  false,
	"boil_kettle":     true,
	"whirlpool":       false,
	"heat_exchanger":  true,
}

# Mill type string (must match BrewhouseSpec.mill_efficiency keys)
@export var mill_type: String = "2-roller"

# Efficiency modifier tags (strings used by "6 ingrainces.pdf").
@export var mash_tun_mod: String      = "Standard"          # "Basic" / "Standard" / "Insulated" / ...
@export var lauter_system: String     = "Basic false bottom"  # see doc
@export var boil_kettle_mod: String   = "Standard steam-jacketed"
@export var whirlpool_mod: String     = "Basic whirlpool"
@export var heat_exchanger: String    = "extra small"       # small / medium / large / ...

func set_size(bbl: int) -> void:
	size_bbl = bbl
	changed.emit()

func set_mill(mill: String) -> void:
	mill_type = mill
	changed.emit()

func spec() -> BrewhouseSpec.Spec:
	return BrewhouseSpec.for_size(size_bbl)

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"size_bbl": size_bbl,
		"vessels": vessels.duplicate(),
		"mill_type": mill_type,
		"mash_tun_mod": mash_tun_mod,
		"lauter_system": lauter_system,
		"boil_kettle_mod": boil_kettle_mod,
		"whirlpool_mod": whirlpool_mod,
		"heat_exchanger": heat_exchanger,
	}

func load_save_data(data: Dictionary) -> void:
	size_bbl        = int(data.get("size_bbl", 5))
	mill_type       = data.get("mill_type", "2-roller")
	mash_tun_mod    = data.get("mash_tun_mod", "Standard")
	lauter_system   = data.get("lauter_system", "Basic false bottom")
	boil_kettle_mod = data.get("boil_kettle_mod", "Standard steam-jacketed")
	whirlpool_mod   = data.get("whirlpool_mod", "Basic whirlpool")
	heat_exchanger  = data.get("heat_exchanger", "extra small")
	var saved_vessels = data.get("vessels", {})
	for key in saved_vessels:
		vessels[key] = saved_vessels[key]

## Human-readable rows for the "Current Brewhouse" inventory tab.
func as_rows() -> Array:
	var s = spec()
	return [
		["Size", "%d BBL" % size_bbl],
		["Grain capacity", "%d – %d lbs" % [s.grain_min_lbs, s.grain_max_lbs]],
		["Mash Tun",         "Yes — %s" % mash_tun_mod      if vessels.mash_tun      else "—"],
		["Lauter Tun",       "Yes — %s" % lauter_system     if vessels.lauter_tun    else "Combined w/ mash"],
		["Holding Vessel",   "Yes" if vessels.holding_vessel else "—"],
		["Boil Kettle",      "Yes — %s" % boil_kettle_mod   if vessels.boil_kettle   else "—"],
		["Whirlpool",        "Yes — %s" % whirlpool_mod     if vessels.whirlpool     else "In-kettle"],
		["Heat Exchanger",   "Yes — %s" % heat_exchanger    if vessels.heat_exchanger else "—"],
		["Mill",             "%s (%.0f%% avg efficiency)" % [mill_type, BrewhouseSpec.mill_efficiency(mill_type) * 100.0]],
	]
