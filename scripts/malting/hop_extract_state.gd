# hop_extract_state.gd — Autoload "HopExtractState".
#
# CO₂ hop-extraction tank (SE corner of the pelletizer plant). Takes PELLET hops only
# and concentrates their alpha acids into a small amount of high-AA extract, using CO₂.
#
# Yield:  4 lb of pellets → 1 oz of extract.
# Extract AA% = base_AA% × (raw_oz / extract_oz) × EXTRACTION
#   e.g. Citra 16% AA, 4 lb (64 oz) → 1 oz @ 64% AA   (EXTRACTION = 0.0625)
#
# The run is instant (unlike the overnight malt/pellet lines) — it's gated by CO₂, a
# consumable tank. The tank is a small onboard cylinder (100 lb) that the player tops
# up from the brewery's shared CO2 supply (Co2Supply) — a Refill pulls only as much as
# that shared stock actually has. Saved via SaveSystem key "hop_extract".
extends Node

signal changed

const OZ_PER_LB: float          = 16.0
const LBS_PER_OZ_EXTRACT: float = 4.0     # 4 lb pellets → 1 oz extract
const EXTRACTION: float         = 0.0625  # AA capture efficiency (pins the example)
const MIN_LBS: float            = 4.0     # smallest run = 1 oz extract

const CO2_MAX: float            = 100.0   # lb — this station's onboard CO2 cylinder
const CO2_PER_OZ_EXTRACT: float = 10.0    # a full 100 lb tank ≈ 10 oz of extract

var co2_level: float = CO2_MAX

# ── CO₂ ───────────────────────────────────────────────────────────────────────
func co2_frac() -> float:
	return clampf(co2_level / CO2_MAX, 0.0, 1.0)

## Top up this station's onboard cylinder from the brewery's shared CO2 supply.
## Pulls only as much as that shared stock has — an empty supply means a
## partial (or zero) refill.
func refill_co2() -> void:
	var needed: float = CO2_MAX - co2_level
	if needed <= 0.0:
		changed.emit()
		return
	var supply = get_node_or_null("/root/Co2Supply")
	var drawn: float = needed
	if supply != null:
		drawn = minf(needed, supply.co2_lbs)
		supply.consume(drawn)
	co2_level += drawn
	changed.emit()

# ── Math ──────────────────────────────────────────────────────────────────────
static func extract_oz_for(raw_lbs: float) -> float:
	return raw_lbs / LBS_PER_OZ_EXTRACT

func co2_for(raw_lbs: float) -> float:
	return extract_oz_for(raw_lbs) * CO2_PER_OZ_EXTRACT

## Extract AA% from a base AA% and the batch size (lbs of pellets).
static func extract_aa(base_aa: float, raw_lbs: float) -> float:
	var raw_oz := raw_lbs * OZ_PER_LB
	var ext_oz := extract_oz_for(raw_lbs)
	if ext_oz <= 0.0:
		return 0.0
	return base_aa * (raw_oz / ext_oz) * EXTRACTION

# ── Hop lookups ───────────────────────────────────────────────────────────────
static func _hop_for_var(hop_var: String):
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return h
	return null

static func hop_display(hop_var: String) -> String:
	var h = _hop_for_var(hop_var)
	return String(h.display_name) if h else hop_var.replace("_oz", "").capitalize()

static func base_aa_of(hop_var: String) -> float:
	var h = _hop_for_var(hop_var)
	return float(h.alpha_acid_pct()) if h else 0.0

# ── Sources (PELLET hops only — home pellets + bought pellets) ─────────────────
## Array of { kind:"home"/"purchased", hop_var, star, oz, base_aa, display }.
func available_sources() -> Array:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return []
	var out: Array = []
	for hv in inv.home_hops.keys():
		var grades: Dictionary = inv.home_hops[hv]
		for gk in grades.keys():
			if IngredientInventory.grade_form(String(gk)) != "pellet":
				continue
			var oz := float(grades[gk])
			if oz <= 0.5:
				continue
			var star := IngredientInventory.grade_star(String(gk))
			out.append({
				"kind": "home", "hop_var": hv, "star": star, "oz": oz, "base_aa": base_aa_of(hv),
				"display": "%s  %s Pellet  (home, %d oz · %.0f%% AA)" % [
					hop_display(hv), MaltQuality.stars(MaltQuality.quality_for_star(star)), int(oz), base_aa_of(hv)],
			})
	for h in HopDatabase.all_hops():
		var v: String = String(h.inventory_var)
		if v == "":
			continue
		var oz := float(inv.get(v))
		if oz <= 0.5:
			continue
		out.append({
			"kind": "purchased", "hop_var": v, "star": -1, "oz": oz, "base_aa": float(h.alpha_acid_pct()),
			"display": "%s Pellet  (bought, %d oz · %.0f%% AA)" % [String(h.display_name), int(oz), float(h.alpha_acid_pct())],
		})
	out.sort_custom(func(a, b): return String(a["display"]) < String(b["display"]))
	return out

func max_lbs_for(src: Dictionary) -> float:
	return float(src.get("oz", 0.0)) / OZ_PER_LB

# ── Run (instant) ─────────────────────────────────────────────────────────────
## Returns "" on success, else an error message.
func run(src: Dictionary, raw_lbs: float) -> String:
	if raw_lbs < MIN_LBS:
		return "Minimum run is %d lb of pellets (1 oz extract)." % int(MIN_LBS)
	var raw_oz := raw_lbs * OZ_PER_LB
	if raw_oz > float(src.get("oz", 0.0)) + 0.01:
		return "Not enough pellets on hand."
	var need_co2 := co2_for(raw_lbs)
	if need_co2 > co2_level + 0.01:
		return "Not enough CO₂ — refill the tank."
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return "Inventory unavailable."
	var hv := String(src.get("hop_var", ""))
	var ok = inv.consume_home_hops(hv, "pellet", int(src.get("star", 3)), raw_oz) if String(src.get("kind", "")) == "home" else inv.consume(hv, raw_oz)
	if not ok:
		return "Couldn't pull those pellets."
	co2_level = maxf(0.0, co2_level - need_co2)
	var ext_oz := extract_oz_for(raw_lbs)
	var aa := extract_aa(float(src.get("base_aa", 0.0)), raw_lbs)
	inv.add_hop_extract(hv, ext_oz, aa)
	changed.emit()
	return "Extracted %.1f oz of %s extract @ %.0f%% AA" % [ext_oz, hop_display(hv), aa]

# ── Save ──────────────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "co2_level": co2_level }

func load_save_data(data: Dictionary) -> void:
	co2_level = float(data.get("co2_level", CO2_MAX))
	changed.emit()
