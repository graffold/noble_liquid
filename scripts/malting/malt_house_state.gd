# malt_house_state.gd — Autoload "MaltHouseState".
#
# The malt house turns RAW farm grain (IngredientInventory.raw_grain_lbs) into
# finished, brewable malt (the individual *_lbs vars in IngredientInventory).
#
# Flow (load-and-walk-away): the player picks a SOURCE grain, an AMOUNT, and a
# TARGET malt at the steeping tank. The raw grain is consumed immediately and a
# batch starts. The batch runs through the line (steep → germinate → dry → kiln)
# overnight and is ready the NEXT MORNING — finalized by the sleep day-roll
# (`_on_day_changed`, driven from end_day_hud, since TimeManager.day_changed is
# never emitted). On completion the finished malt is deposited into inventory.
#
# This autoload is the single source of truth for the malt house and is saved
# via SaveSystem key "malt_house", so a batch survives sleeping / leaving the
# scene (the calendar stamp `day_started` makes maturity scene-independent).
extends Node

signal batch_changed   # active batch started / finished / changed

# ─── Tuning ───────────────────────────────────────────────────────────────────
## Smallest batch the line will run. Kept below a ruined plot's yield (crops
## floor at 10% of base — ~8-10 lb) so even a bad harvest, or a few pounds left
## in one star grade, can still be malted.
const MIN_BATCH_LBS: float   = 5.0
const BASE_CAPACITY_LBS: float = 5000.0   # un-upgraded line, max lbs per batch
const DAYS_REQUIRED: int      = 1          # ready next morning

# Visual malting stages the batch runs through over the day (purely cosmetic —
# maturity is still "next morning"). 4 = finished/ready to collect.
const STAGE_STEEP: int   = 0
const STAGE_GERM: int    = 1
const STAGE_DRY: int     = 2
const STAGE_KILN: int    = 3
const STAGE_READY: int   = 4
const STAGE_NAMES: Array = ["Steeping", "Germinating", "Drying", "Kilning", "Ready"]

# Raw grains that malt into ONE specific product (barley is special-cased below).
# NOTE: FLAKED grains (wheat/oats/corn → flakes) are a SEPARATE process handled by
# FlakingState at the gelatinization station — not here. Corn is flake-only.
const NON_BARLEY_MALTS := {
	"wheat":         "wheat_malt_lbs",
	"rye":           "rye_malt_lbs",
	"oats":          "malted_oats_lbs",
	"winter_barley": "winter_two_row_lbs",
}
# Finished-malt inventory_vars that belong to a NON-barley grain — excluded from
# the "any barley malt" list so barley doesn't offer wheat/rye/etc.
const _OTHER_GRAIN_VARS := [
	"wheat_malt_lbs", "rye_malt_lbs", "malted_oats_lbs", "oats_lbs",
	"flaked_wheat_lbs", "flaked_corn_lbs", "rice_lbs", "winter_two_row_lbs",
]

# ─── State ────────────────────────────────────────────────────────────────────
var capacity_lbs: float = BASE_CAPACITY_LBS

# Malt-house quality (0–100), blended with each batch's grow quality to set the
# finished malt's star rating. Rises with future malt-house upgrades. Basic house
# starts at 60 (a "Standard" facility).
var malt_quality_level: int = 60

# Active batch. Empty dict = idle. Keys:
#   source_key (raw grain), source_name, malt_var, malt_display,
#   raw_lbs, out_lbs, day_started
var batch: Dictionary = {}

# ─── Helpers: time ────────────────────────────────────────────────────────────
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
	# Self-heal a stamp that's somehow in the future (e.g. a batch started before
	# the calendar-reset fix, when total_day_count() could rewind). Re-stamp to
	# today so it matures normally instead of being stuck forever.
	if d0 > today:
		d0 = today
		batch["day_started"] = today
	return max(0, DAYS_REQUIRED - (today - d0))

func is_ready() -> bool:
	return is_busy() and days_remaining() <= 0

## 0..1 progress through the malting run, from when the batch started to the
## next morning (when it's ready). Drives the visual stage in the malt house.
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
	var ready_min := float(d0 + 1) * 1440.0           # next midnight = day rolls over
	var now_min := float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day)
	var span := ready_min - start_min
	if span <= 0.0:
		return 1.0
	return clampf((now_min - start_min) / span, 0.0, 1.0)

## Current visual stage (STAGE_STEEP..STAGE_READY), or -1 when idle.
func stage() -> int:
	if batch.is_empty():
		return -1
	if is_ready():
		return STAGE_READY
	var p := progress()
	if p < 0.25:
		return STAGE_STEEP
	elif p < 0.5:
		return STAGE_GERM
	elif p < 0.75:
		return STAGE_DRY
	return STAGE_KILN

func stage_name() -> String:
	var s := stage()
	if s < 0:
		return "Idle"
	return STAGE_NAMES[s]

# ─── Grain → malt mapping ─────────────────────────────────────────────────────
## True if `grain` (a GrainDatabase.Grain) is a barley-derived malt.
static func _is_barley_malt(grain) -> bool:
	return not (grain.inventory_var in _OTHER_GRAIN_VARS)

## The finished malts a given raw grain may become (Array of GrainDatabase.Grain).
func producible_malts(source_key: String) -> Array:
	if source_key == "barley":
		var out: Array = []
		for g in GrainDatabase.all_grains():
			if g.inventory_var != "" and _is_barley_malt(g):
				out.append(g)
		return out
	# Non-barley grains malt into a single product.
	var var_name: String = String(NON_BARLEY_MALTS.get(source_key, ""))
	if var_name == "":
		return []
	for g in GrainDatabase.all_grains():
		if g.inventory_var == var_name:
			return [g]
	return []

## Yield fraction for a target malt (0–1). Malting loses weight to rootlets,
## moisture and kiln burn-off; darker malts lose more.
static func yield_for(grain) -> float:
	match grain.category:
		GrainDatabase.Category.BASE:      return 0.92
		GrainDatabase.Category.CRYSTAL:   return 0.88
		GrainDatabase.Category.ROASTED:   return 0.82
		GrainDatabase.Category.SPECIALTY: return 0.90
	return 0.90

## Finished lbs produced from `raw_lbs` of grain malted into `grain`.
static func estimate_output(grain, raw_lbs: float) -> float:
	return raw_lbs * yield_for(grain)

## Largest batch allowed for a source grain BAND: capped by line capacity AND how
## much of that star band is on hand.
## Star 0 = an OFF-BOOKS source (MoonshineState.off_books, from harvest skimming).
const OFF_BOOKS_STAR: int = 0
## Malt-house "shrink": log this share of a normal batch as malting loss and stash it.
const SHRINK_PCT: float = 0.05

func _moon():
	return get_node_or_null("/root/MoonshineState")

func max_batch_for(source_key: String, star: int = -1) -> float:
	if star == OFF_BOOKS_STAR:
		var m = _moon()
		return min(capacity_lbs, float(m.off_books_lbs(source_key))) if m else 0.0
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var have: float = inv.raw_grain_band_lbs(source_key, star) if star >= 0 else inv.raw_grain(source_key)
	return min(capacity_lbs, have)

## Raw grain the player has, split BY STAR BAND, so you malt each grade separately
## (e.g. Barley 4★ and Barley 3★ are two sources). Array of { key, star, display, lbs }.
func available_sources() -> Array:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return []
	var out: Array = []
	for key in inv.raw_grain_bands.keys():
		if producible_malts(key).is_empty():
			continue   # e.g. corn — flake-only, handled by FlakingState
		var bands: Dictionary = inv.raw_grain_bands[key]
		for sk in bands.keys():
			var lbs := float(bands[sk])
			if lbs <= 0.5:
				continue
			var star := int(sk)
			out.append({
				"key": key,
				"star": star,
				"display": "%s  %s" % [_source_display(key), MaltQuality.stars(MaltQuality.quality_for_star(star))],
				"lbs": lbs,
			})
	# Off-books grain (skimmed at harvest) — malts into the still's stash, not bags.
	var moon = _moon()
	if moon:
		for key in (moon.off_books as Dictionary).keys():
			if str(key) == "malt" or producible_malts(str(key)).is_empty():
				continue
			var ol: float = float(moon.off_books_lbs(str(key)))
			if ol >= 0.5:
				out.append({"key": str(key), "star": OFF_BOOKS_STAR,
						"display": "%s  (off the books)" % _source_display(str(key)), "lbs": ol})
	# Group by crop, best stars first.
	out.sort_custom(func(a, b):
		if String(a["key"]) == String(b["key"]):
			return int(a["star"]) > int(b["star"])
		return String(a["key"]) < String(b["key"])
	)
	return out

static func _source_display(key: String) -> String:
	return String(key).capitalize()

# ─── Start / finish a batch ───────────────────────────────────────────────────
## Begin malting. Returns "" on success, otherwise an error message.
func start_batch(source_key: String, star: int, raw_lbs: float, malt_var: String) -> String:
	if is_busy():
		return "The malting line is already running a batch."
	if raw_lbs < MIN_BATCH_LBS:
		return "Minimum batch is %d lbs." % int(MIN_BATCH_LBS)
	if raw_lbs > capacity_lbs:
		return "That's over the line's %d lb capacity." % int(capacity_lbs)

	# Resolve the target malt and confirm it's valid for this grain.
	var grain = null
	for g in producible_malts(source_key):
		if g.inventory_var == malt_var:
			grain = g
			break
	if grain == null:
		return "That malt can't be made from %s." % _source_display(source_key)

	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return "Inventory unavailable."
	var off_books: bool = star == OFF_BOOKS_STAR
	if off_books:
		var moon = _moon()
		if moon == null or not moon.take_off_books(source_key, raw_lbs):
			return "Not enough off-books %s." % _source_display(source_key)
	elif not inv.consume_raw_grain_band(source_key, star, raw_lbs):
		return "Not enough %d★ %s on hand." % [star, _source_display(source_key)]

	# off-books grain has no logged grade — treat it as average
	var grow_q := MaltQuality.PURCHASED if off_books else MaltQuality.quality_for_star(star)   # the band's grade carries through
	batch = {
		"source_key":   source_key,
		"source_name":  "%s %s" % [_source_display(source_key), MaltQuality.stars(grow_q)],
		"malt_var":     malt_var,
		"malt_display": grain.display_name,
		"raw_lbs":      raw_lbs,
		"out_lbs":      estimate_output(grain, raw_lbs),
		"day_started":  _today(),
		"start_minute_of_day": _now_minute(),
		"grow_quality": grow_q,
		"off_books":    off_books,
	}
	if off_books:
		batch["source_name"] = "%s (off the books)" % _source_display(source_key)
	batch_changed.emit()
	return ""

## The brand a freshly malted bag carries: "<malt type>, <brewery name>".
func bag_label() -> String:
	var gm = get_node_or_null("/root/GameManager")
	var brewery := String(gm.brewery_name) if gm else "Liquid Bliss"
	return "%s, %s" % [batch.get("malt_display", "malt"), brewery]

## Finished malt quality (0–100) = the plant's grow quality, modified by the malt
## house, and gated at 4 stars unless an opener is present.
func final_quality() -> float:
	var grow := float(batch.get("grow_quality", MaltQuality.PURCHASED))
	return MaltQuality.combine(grow, float(malt_quality_level), _has_5star_opener(grow))

## Any of: a 5-star plant (maxed farming), a top-tier malt house, or a top malter
## unlocks 5-star malt. (Facility upgrades + worker skill = Phase C; for now only
## the farmer path is live.)
func _has_5star_opener(grow: float) -> bool:
	if grow >= 85.0:
		return true                    # 5-star plant → farmer path
	if malt_quality_level >= 85:
		return true                    # upgraded facility (Phase C)
	return false

## Collect a finished batch into 50 lb bags (the normal brewable malt stock).
## Returns a short summary, or "" if nothing was ready.
## shrink = log SHRINK_PCT of a normal batch as malting loss and stash it off the
## books (MoonshineState.off_books["malt"]). An off-books batch goes to the stash whole.
func collect_to_bags(shrink: bool = false) -> String:
	if not is_ready():
		return ""
	var out_lbs := float(batch.get("out_lbs", 0.0))
	var moon = _moon()
	if bool(batch.get("off_books", false)) and moon:
		moon.add_off_books("malt", out_lbs)
		batch = {}
		batch_changed.emit()
		return "Stashed %d lbs of malt off the books (for the still)." % int(round(out_lbs))
	var shrunk := 0.0
	if shrink and moon:
		shrunk = out_lbs * SHRINK_PCT
		out_lbs -= shrunk
		moon.add_off_books("malt", shrunk)
		moon.note_shrink(shrunk)
	var malt_var := String(batch.get("malt_var", ""))
	var label := bag_label()
	var q := final_quality()
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv and malt_var != "":
		inv.add_farm_malt(malt_var, out_lbs, q)   # farm-grown stock, separate from purchased
	batch = {}
	batch_changed.emit()
	var bagged := "Bagged %d lbs — %s  %s" % [int(round(out_lbs)), label, MaltQuality.stars(q)]
	if shrunk > 0.0:
		bagged += "  ·  %d lbs logged as shrink, stashed off the books" % int(round(shrunk))
	return bagged

## Collect a finished batch into a silo. Fills the silo to capacity; any leftover
## that doesn't fit is bagged automatically. Returns a short summary, or "".
func collect_to_silo(silo_id: int) -> String:
	if not is_ready():
		return ""
	if bool(batch.get("off_books", false)):
		return collect_to_bags()   # off-books malt never goes in a silo
	var out_lbs := float(batch.get("out_lbs", 0.0))
	var malt_var := String(batch.get("malt_var", ""))
	var malt_display := String(batch.get("malt_display", "malt"))
	var q := final_quality()
	var sm = get_node_or_null("/root/SiloManager")
	var inv = get_node_or_null("/root/IngredientInventory")
	if sm == null or malt_var == "":
		return collect_to_bags()

	# Silos keep quality as FIFO layers — this batch stacks on top at its own grade.
	var into_silo: float = sm.fill(silo_id, malt_var, out_lbs, q)
	var leftover := out_lbs - into_silo
	if leftover > 0.0 and inv:
		inv.add_farm_malt(malt_var, leftover, q)

	batch = {}
	batch_changed.emit()
	var summary := "Filled %s with %d lbs of %s  %s" % [
		sm.display_name_for(silo_id), int(round(into_silo)), malt_display, MaltQuality.stars(q)]
	if leftover > 0.5:
		summary += "  ·  %d lbs to bags" % int(round(leftover))
	return summary

# ─── Day roll (driven by end_day_hud sleep path) ─────────────────────────────
# Maturity is calendar-based (is_ready() compares day_started to today), so the
# batch simply becomes "ready to collect" the next morning. The player chooses
# silo vs bags at the malt house — nothing is deposited automatically here.
func _on_day_changed(_day: int = 0, _month: int = 0, _year: int = 0) -> void:
	pass

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"capacity_lbs": capacity_lbs,
		"malt_quality_level": malt_quality_level,
		"batch": batch.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	capacity_lbs = float(data.get("capacity_lbs", BASE_CAPACITY_LBS))
	malt_quality_level = int(data.get("malt_quality_level", 60))
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
