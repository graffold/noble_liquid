# pellet_press_state.gd — Autoload "PelletPressState".
#
# The second hop-processing stage. Takes DRIED WHOLE CONES the player already
# collected from the Kiln (IngredientInventory home_hops, form "whole_cone") and
# mills + pelletizes them into long-life T90 pellets. Load-and-walk-away: pick a
# variety/grade + amount, it runs overnight, ready next morning — collected at
# the Pellet Press. Wet hops never come here (they're used fresh).
#
# Mirrors PelletizerState (the Kiln) so the two stations behave identically.
# Saved via SaveSystem key "pellet_press".
extends Node

signal batch_changed

const MIN_BATCH_OZ: float      = 4.0        # a quarter-pound of dried cones
const BASE_CAPACITY_OZ: float  = 8000.0
const DAYS_REQUIRED: int       = 1          # ready next morning
const PELLET_YIELD: float      = 0.95       # milling/pelletizing loses a little to dust

const STAGES: Array = ["Milling", "Pelletizing", "Ready"]

var capacity_oz: float = BASE_CAPACITY_OZ
# Active batch (empty = idle):
#   { hop_var, hop_display, star, cone_oz, out_oz, day_started, start_minute_of_day }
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
	if d0 > today:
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

## Current visual stage index, or -1 idle.
func stage() -> int:
	if batch.is_empty():
		return -1
	if is_ready():
		return STAGES.size() - 1
	var steps := STAGES.size() - 1
	return clampi(int(progress() * float(steps)), 0, steps - 1)

func stage_name() -> String:
	var s := stage()
	if s < 0:
		return "Idle"
	return String(STAGES[s])

# ─── Hop lookups (shared shape with PelletizerState) ────────────────────────────
static func hop_display(hop_var: String) -> String:
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return String(h.display_name)
	return hop_var.replace("_oz", "").capitalize()

static func hop_aa(hop_var: String) -> float:
	for h in HopDatabase.all_hops():
		if h.inventory_var == hop_var:
			return float(h.alpha_acid_pct())
	return 0.0

# ─── Sources / capacity ───────────────────────────────────────────────────────
## Dried whole cones on hand, split by star band. Array of {hop_var, star, display, oz}.
func available_sources() -> Array:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return []
	var out: Array = []
	for hv in inv.home_hops.keys():
		var grades: Dictionary = inv.home_hops[hv]
		for gk in grades.keys():
			if inv.grade_form(gk) != "whole_cone":
				continue
			var oz := float(grades[gk])
			if oz <= 0.5:
				continue
			var star: int = inv.grade_star(gk)
			out.append({
				"hop_var": hv, "star": star,
				"display": "%s  %s" % [hop_display(hv), MaltQuality.stars(MaltQuality.quality_for_star(star))],
				"oz": oz,
			})
	out.sort_custom(func(a, b):
		if String(a["hop_var"]) == String(b["hop_var"]):
			return int(a["star"]) > int(b["star"])
		return String(a["display"]) < String(b["display"])
	)
	return out

func max_batch_for(hop_var: String, star: int) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	return min(capacity_oz, inv.home_hops_oz(hop_var, "whole_cone", star))

## Pellet oz produced from `cone_oz` of dried whole cones.
static func estimate_output(cone_oz: float) -> float:
	return cone_oz * PELLET_YIELD

# ─── Start / collect ──────────────────────────────────────────────────────────
func start_batch(hop_var: String, star: int, cone_oz: float) -> String:
	if is_busy():
		return "The pellet press is already running a batch."
	if cone_oz < MIN_BATCH_OZ:
		return "Minimum batch is %d oz of dried cones." % int(MIN_BATCH_OZ)
	if cone_oz > capacity_oz:
		return "That's over the press's %d oz capacity." % int(capacity_oz)
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return "Inventory unavailable."
	if not inv.consume_home_hops(hop_var, "whole_cone", star, cone_oz):
		return "Not enough %d★ %s whole cones on hand." % [star, hop_display(hop_var)]

	batch = {
		"hop_var":      hop_var,
		"hop_display":  hop_display(hop_var),
		"star":         star,
		"cone_oz":      cone_oz,
		"out_oz":       estimate_output(cone_oz),
		"day_started":  _today(),
		"start_minute_of_day": _now_minute(),
	}
	batch_changed.emit()
	return ""

## Collect finished pellets into inventory (home_hops pellet + star). Returns a summary.
func collect() -> String:
	if not is_ready():
		return ""
	var inv = get_node_or_null("/root/IngredientInventory")
	var hv := String(batch.get("hop_var", ""))
	var star := int(batch.get("star", 3))
	var out_oz := float(batch.get("out_oz", 0.0))
	var disp := String(batch.get("hop_display", "hops"))
	if inv and hv != "":
		inv.add_home_hops(hv, "pellet", star, out_oz)
	batch = {}
	batch_changed.emit()
	return "%s %s Pellet (T90) — %d oz ready  (%.1f%% AA)" % [disp, MaltQuality.stars(MaltQuality.quality_for_star(star)), int(round(out_oz)), hop_aa(hv)]

# ─── Save / Load ──────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return { "capacity_oz": capacity_oz, "batch": batch.duplicate(true) }

func load_save_data(data: Dictionary) -> void:
	capacity_oz = float(data.get("capacity_oz", BASE_CAPACITY_OZ))
	batch = (data.get("batch", {}) as Dictionary).duplicate(true)
	batch_changed.emit()
