# flaking_state.gd — Autoload "FlakingState".
#
# The gelatinization / flaking line — the malt house's SECOND, smaller process. It
# turns raw WHEAT, OATS and CORN into FLAKED adjuncts. Flaking is a different process
# from malting (no steeping/germination): the grain is gelatinized with steam and
# rolled, not sprouted — so it gets its own small station in the SW corner.
#
# Flow (load-and-walk-away, same as MaltHouseState): pick a SOURCE grain + AMOUNT at
# the flaker; the raw grain is consumed immediately; the batch runs overnight through
# De-hulling → Gelatinization → Flaking → Drying and is ready the NEXT MORNING
# (finalized by the sleep day-roll). The player then collects to bags or a silo, and
# the grade (star band) carries through exactly like malt.
#
# Saved via SaveSystem key "flaking".
extends Node

signal batch_changed

# ─── Tuning (mirrors MaltHouseState; time + grades identical) ──────────────────
const MIN_BATCH_LBS: float     = 100.0
const BASE_CAPACITY_LBS: float = 5000.0
const DAYS_REQUIRED: int       = 1
const FLAKE_YIELD: float       = 0.85   # de-hull + moisture loss (no kiln burn-off)

# Visual flaking stages over the day. 4 = finished/ready.
const STAGE_DEHULL: int  = 0
const STAGE_GELAT: int   = 1
const STAGE_FLAKE: int   = 2
const STAGE_DRY: int     = 3
const STAGE_READY: int   = 4
const STAGE_NAMES: Array = ["De-hulling", "Gelatinizing", "Flaking", "Drying", "Ready"]

# Raw grain → the flaked product it becomes.
const FLAKE_MAP := {
	"wheat": "flaked_wheat_lbs",
	"oats":  "oats_lbs",
	"corn":  "flaked_corn_lbs",
}

# ─── State ────────────────────────────────────────────────────────────────────
var capacity_lbs: float = BASE_CAPACITY_LBS
var flaker_quality_level: int = 60           # facility grade, like malt_quality_level
var batch: Dictionary = {}                   # empty = idle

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
	if d0 > today:
		d0 = today
		batch["day_started"] = today
	return max(0, DAYS_REQUIRED - (today - d0))

func is_ready() -> bool:
	return is_busy() and days_remaining() <= 0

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
	if span <= 0.0:
		return 1.0
	return clampf((now_min - start_min) / span, 0.0, 1.0)

func stage() -> int:
	if batch.is_empty():
		return -1
	if is_ready():
		return STAGE_READY
	var p := progress()
	if p < 0.25:
		return STAGE_DEHULL
	elif p < 0.5:
		return STAGE_GELAT
	elif p < 0.75:
		return STAGE_FLAKE
	return STAGE_DRY

func stage_name() -> String:
	var s := stage()
	if s < 0:
		return "Idle"
	return STAGE_NAMES[s]

# ─── Sources / mapping ────────────────────────────────────────────────────────
static func _source_display(key: String) -> String:
	return String(key).capitalize()

## True if this raw grain can be flaked.
static func can_flake(source_key: String) -> bool:
	return FLAKE_MAP.has(source_key)

## The finished flaked product (a GrainDatabase.Grain) for a raw grain, or null.
func flake_grain_for(source_key: String):
	var var_name: String = String(FLAKE_MAP.get(source_key, ""))
	if var_name == "":
		return null
	for g in GrainDatabase.all_grains():
		if g.inventory_var == var_name:
			return g
	return null

static func estimate_output(raw_lbs: float) -> float:
	return raw_lbs * FLAKE_YIELD

func max_batch_for(source_key: String, star: int = -1) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var have: float = inv.raw_grain_band_lbs(source_key, star) if star >= 0 else inv.raw_grain(source_key)
	return min(capacity_lbs, have)

## Raw flakeable grain on hand, split by star band. Array of { key, star, display, lbs }.
func available_sources() -> Array:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return []
	var out: Array = []
	for key in inv.raw_grain_bands.keys():
		if not FLAKE_MAP.has(key):
			continue
		var bands: Dictionary = inv.raw_grain_bands[key]
		for sk in bands.keys():
			var lbs := float(bands[sk])
			if lbs <= 0.5:
				continue
			var star := int(sk)
			out.append({
				"key": key, "star": star,
				"display": "%s  %s" % [_source_display(key), MaltQuality.stars(MaltQuality.quality_for_star(star))],
				"lbs": lbs,
			})
	out.sort_custom(func(a, b):
		if String(a["key"]) == String(b["key"]):
			return int(a["star"]) > int(b["star"])
		return String(a["key"]) < String(b["key"])
	)
	return out

# ─── Start / collect ──────────────────────────────────────────────────────────
func start_batch(source_key: String, star: int, raw_lbs: float) -> String:
	if is_busy():
		return "The flaking line is already running a batch."
	if raw_lbs < MIN_BATCH_LBS:
		return "Minimum batch is %d lbs." % int(MIN_BATCH_LBS)
	if raw_lbs > capacity_lbs:
		return "That's over the line's %d lb capacity." % int(capacity_lbs)
	var grain = flake_grain_for(source_key)
	if grain == null:
		return "%s can't be flaked." % _source_display(source_key)
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return "Inventory unavailable."
	if not inv.consume_raw_grain_band(source_key, star, raw_lbs):
		return "Not enough %d★ %s on hand." % [star, _source_display(source_key)]

	var grow_q := MaltQuality.quality_for_star(star)
	batch = {
		"source_key":   source_key,
		"source_name":  "%s %s" % [_source_display(source_key), MaltQuality.stars(grow_q)],
		"flake_var":    grain.inventory_var,
		"flake_display": grain.display_name,
		"raw_lbs":      raw_lbs,
		"out_lbs":      estimate_output(raw_lbs),
		"day_started":  _today(),
		"start_minute_of_day": _now_minute(),
		"grow_quality": grow_q,
	}
	batch_changed.emit()
	return ""

func bag_label() -> String:
	var gm = get_node_or_null("/root/GameManager")
	var brewery := String(gm.brewery_name) if gm else "Liquid Bliss"
	return "%s, %s" % [batch.get("flake_display", "flakes"), brewery]

func final_quality() -> float:
	var grow := float(batch.get("grow_quality", MaltQuality.PURCHASED))
	return MaltQuality.combine(grow, float(flaker_quality_level), _has_5star_opener(grow))

func _has_5star_opener(grow: float) -> bool:
	if grow >= 85.0:
		return true
	if flaker_quality_level >= 85:
		return true
	return false

func collect_to_bags() -> String:
	if not is_ready():
		return ""
	var out_lbs := float(batch.get("out_lbs", 0.0))
	var flake_var := String(batch.get("flake_var", ""))
	var label := bag_label()
	var q := final_quality()
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv and flake_var != "":
		inv.add_farm_malt(flake_var, out_lbs, q)   # flaked stock rides the farm-malt bands
	batch = {}
	batch_changed.emit()
	return "Bagged %d lbs — %s  %s" % [int(round(out_lbs)), label, MaltQuality.stars(q)]

func collect_to_silo(silo_id: int) -> String:
	if not is_ready():
		return ""
	var out_lbs := float(batch.get("out_lbs", 0.0))
	var flake_var := String(batch.get("flake_var", ""))
	var flake_display := String(batch.get("flake_display", "flakes"))
	var q := final_quality()
	var sm = get_node_or_null("/root/SiloManager")
	var inv = get_node_or_null("/root/IngredientInventory")
	if sm == null or flake_var == "":
		return collect_to_bags()
	var into_silo: float = sm.fill(silo_id, flake_var, out_lbs, q)
	var leftover := out_lbs - into_silo
	if leftover > 0.0 and inv:
		inv.add_farm_malt(flake_var, leftover, q)
	batch = {}
	batch_changed.emit()
	var summary := "Filled %s with %d lbs of %s  %s" % [
		sm.display_name_for(silo_id), int(round(into_silo)), flake_display, MaltQuality.stars(q)]
	if leftover > 0.5:
		summary += "  ·  %d lbs to bags" % int(round(leftover))
	return summary

# ─── Day roll / save ──────────────────────────────────────────────────────────
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	pass   # calendar-based maturity; player collects at the flaker

func get_save_data() -> Dictionary:
	return {
		"capacity_lbs": capacity_lbs,
		"flaker_quality_level": flaker_quality_level,
		"batch": batch.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	capacity_lbs = float(data.get("capacity_lbs", BASE_CAPACITY_LBS))
	flaker_quality_level = int(data.get("flaker_quality_level", 60))
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
