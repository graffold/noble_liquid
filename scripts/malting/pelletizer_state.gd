# pelletizer_state.gd — Autoload "PelletizerState".
#
# The hops counterpart to MaltHouseState. Turns RAW picked wet hop cones
# (IngredientInventory.wet_hops_oz) into usable, brewable hops. Load-and-walk-away:
# pick a variety + amount + FORM (Whole Cone or Pellet), and it runs the line
# overnight — ready next morning.
#
# Pipeline it represents:
#   pick → de-leaf (separate cones) → KILN dry (cones are ~75% water) →
#     • Whole Cone: bag the dried cones, or
#     • Pellet: mill → pelletize (T90) → bag.
# (Wet-hop brewing that SKIPS drying is a brewing-side, in-season thing — Phase 2.)
#
# Saved via SaveSystem key "pelletizer"; finalized by the sleep day-roll. Home hops
# land in IngredientInventory.home_hops[hop_var][form]. Purchased hops are T90 pellets.
extends Node

signal batch_changed

const MIN_BATCH_OZ: float   = 16.0        # 1 lb of wet cones minimum
const BASE_CAPACITY_OZ: float = 20000.0   # per batch, upgradeable later
const DAYS_REQUIRED: int     = 1          # ready next morning

const DRY_YIELD: float   = 0.25   # wet cones → dried (they're mostly water)
const PELLET_YIELD: float = 0.95  # pelletizing loses a little to dust

const STAGES_PELLET: Array = ["Separating", "Drying", "Milling", "Pelletizing", "Ready"]
const STAGES_CONE: Array   = ["Separating", "Drying", "Bagging", "Ready"]

# Wet-hop season = the first 3 weeks of August (month 9). Only then can fresh,
# un-dried cones go straight into a brew (Phase 2 brewing-side check).
const WET_HOP_MONTH: int    = 9
const WET_HOP_LAST_DAY: int = 21

func is_wet_hop_season() -> bool:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return false
	return int(tm.month) == WET_HOP_MONTH and int(tm.day) <= WET_HOP_LAST_DAY

var capacity_oz: float = BASE_CAPACITY_OZ
# Active batch (empty = idle):
#   { hop_var, hop_display, form, wet_oz, out_oz, day_started, start_minute_of_day }
var batch: Dictionary = {}

# ─── Time helpers ─────────────────────────────────────────────────────────────
func _today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func _now_minute() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return float(tm.minute_of_day) if tm else 0.0

func is_busy() -> bool:
	return not batch.is_empty()

func days_remaining() -> int:
	if batch.is_empty():
		return 0
	var today := _today()
	var d0 := int(batch.get("day_started", today))
	if d0 > today:                      # self-heal a stale future stamp
		d0 = today
		batch["day_started"] = today
	return max(0, DAYS_REQUIRED - (today - d0))

func is_ready() -> bool:
	return is_busy() and days_remaining() <= 0

## 0..1 progress from start to next morning.
func progress() -> float:
	if batch.is_empty():
		return 0.0
	if is_ready():
		return 1.0
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return 0.0
	var d0 := int(batch.get("day_started", _today()))
	var m0 := float(batch.get("start_minute_of_day", 0.0))
	var start_min := float(d0) * 1440.0 + m0
	var ready_min := float(d0 + 1) * 1440.0
	var now_min := float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	var span := ready_min - start_min
	return clampf((now_min - start_min) / span, 0.0, 1.0) if span > 0.0 else 1.0

func _stage_names() -> Array:
	return STAGES_PELLET if String(batch.get("form", "pellet")) == "pellet" else STAGES_CONE

## Current visual stage index, or -1 idle.
func stage() -> int:
	if batch.is_empty():
		return -1
	var names := _stage_names()
	if is_ready():
		return names.size() - 1          # "Ready"
	var steps := names.size() - 1         # working steps before Ready
	return clampi(int(progress() * float(steps)), 0, steps - 1)

func stage_name() -> String:
	var s := stage()
	if s < 0:
		return "Idle"
	var names := _stage_names()
	return String(names[s])

# ─── Hop lookups ──────────────────────────────────────────────────────────────
static func _hop_for_var(hop_var: String):
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return h
	return null

static func hop_display(hop_var: String) -> String:
	var h = _hop_for_var(hop_var)
	return String(h.display_name) if h else hop_var.replace("_oz", "").capitalize()

static func hop_aa(hop_var: String) -> float:
	var h = _hop_for_var(hop_var)
	return float(h.alpha_acid_pct()) if h else 0.0

static func form_label(form: String) -> String:
	return "Pellet" if form == "pellet" else "Whole Cone"

# ─── Sources / capacity ───────────────────────────────────────────────────────
## Wet cones on hand, split BY STAR BAND so you process each grade separately.
## Array of { hop_var, star, display, oz }. (Turning already-dried WHOLE CONES into
## pellets is the Pellet Press's job — PelletPressState — not this intake.)
func available_sources() -> Array:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return []
	var out: Array = []
	for key in inv.wet_hops_bands.keys():
		var bands: Dictionary = inv.wet_hops_bands[key]
		for sk in bands.keys():
			var oz := float(bands[sk])
			if oz <= 0.5:
				continue
			var star := int(sk)
			out.append({
				"hop_var": key, "star": star,
				"display": "%s  %s" % [hop_display(key), MaltQuality.stars(MaltQuality.quality_for_star(star))],
				"oz": oz,
			})
	out.sort_custom(func(a, b):
		if String(a["hop_var"]) == String(b["hop_var"]):
			return int(a["star"]) > int(b["star"])
		return String(a["display"]) < String(b["display"])
	)
	return out

func max_batch_for(hop_var: String, star: int = -1) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var have: float = inv.wet_hops_band_oz(hop_var, star) if star >= 0 else inv.wet_hops(hop_var)
	return min(capacity_oz, have)

## Finished output oz for `wet_oz` of wet cones. Whole cone just dries; pellet also
## gets milled + pressed, losing a little more to dust.
static func estimate_output(wet_oz: float, form: String) -> float:
	var dried := wet_oz * DRY_YIELD
	return dried * PELLET_YIELD if form == "pellet" else dried

# ─── Start / collect ──────────────────────────────────────────────────────────
## Pick the finished FORM up front: "whole_cone" (dry only) or "pellet" (dry → mill
## → press, all in one run). Whole cones can still be pelletized later at the Press;
## pellets are final and can't go back to cone.
func start_batch(hop_var: String, star: int, form: String, wet_oz: float) -> String:
	if is_busy():
		return "The pelletizer line is already running a batch."
	if wet_oz < MIN_BATCH_OZ:
		return "Minimum batch is %d oz of wet cones." % int(MIN_BATCH_OZ)
	if wet_oz > capacity_oz:
		return "That's over the line's %d oz capacity." % int(capacity_oz)
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return "Inventory unavailable."
	if not inv.consume_wet_hops_band(hop_var, star, wet_oz):
		return "Not enough %d★ wet %s cones on hand." % [star, hop_display(hop_var)]

	batch = {
		"hop_var":      hop_var,
		"hop_display":  hop_display(hop_var),
		"form":         form,          # "whole_cone" | "pellet" — chosen at intake
		"star":         star,          # grade carries through to the finished hops
		"wet_oz":       wet_oz,
		"out_oz":       estimate_output(wet_oz, form),
		"day_started":  _today(),
		"start_minute_of_day": _now_minute(),
	}
	batch_changed.emit()
	return ""

## Collect the finished hops into inventory (home_hops by form + star). Returns a summary.
func collect() -> String:
	if not is_ready():
		return ""
	var inv = get_node_or_null("/root/IngredientInventory")
	var hv := String(batch.get("hop_var", ""))
	var form := String(batch.get("form", "pellet"))
	var star := int(batch.get("star", 3))
	var out_oz := float(batch.get("out_oz", 0.0))
	var disp := String(batch.get("hop_display", "hops"))
	if inv and hv != "":
		inv.add_home_hops(hv, form, star, out_oz)
	batch = {}
	batch_changed.emit()
	return "%s %s %s — %d oz ready  (%.1f%% AA)" % [disp, MaltQuality.stars(MaltQuality.quality_for_star(star)), form_label(form), int(round(out_oz)), hop_aa(hv)]

func _on_day_changed(_d: int = 0, _m: int = 0, _y: int = 0) -> void:
	pass   # maturity is calendar-based; player collects at the pelletizer

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "capacity_oz": capacity_oz, "batch": batch.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	capacity_oz = float(data.get("capacity_oz", BASE_CAPACITY_OZ))
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
