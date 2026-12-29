# brewhouse_manager.gd
extends Node
class_name BrewhouseManager

signal brew_started(recipe: Dictionary)
signal brew_complete(batch: Dictionary)
signal step_completed(step: String)
signal step_changed(step: int)
signal thickness_shifted(chosen: String, actual: String)
signal mash_stuck()
signal mash_rest_started(duration_sec: float)
signal mash_rest_complete()
signal lauter_blocked(reason: String)
signal lauter_started()
signal lauter_finished(result: Dictionary)
signal prereq_status_changed()
signal whirlpool_rest_started(target_minutes: float)
signal whirlpool_rest_complete()
signal boil_started(target_minutes: float)
signal boil_complete()

enum BrewStep { TRANSFER_MALT, MASH_IN, MASH_REST, LAUTER, HEAT_TO_BOIL, BOIL, WHIRLPOOL, KNOCKOUT }

## Human-readable labels for each brew step (used by the HUD).
const STEP_LABELS: Array = [
	"Transfer Malt", "Mash In", "Mash Rest", "Lauter",
	"Heat to Boil", "Boil", "Whirlpool", "Knock Out"
]

## For scale_recipe_data()/recipe_fits() — the same recipe-scaling math the
## player's own brewhouse menu uses, reused so an auto-brew gets a correctly
## sized recipe for THIS rig rather than a second copy of that math.
const BrewhouseMenuScript := preload("res://scripts/ui/brewhouse_menu.gd")
## For _build_grain_bill_from_recipe() — turns a recipe's grain_total_lbs +
## base_malt_pct + specialty_malts into a real per-grain lbs list, same as
## the player's own grain-weighing screen uses.
const GrainScaleScript := preload("res://scripts/brewing/grain_scale_interaction.gd")
## For build_hop_bill_from_recipe()/build_dry_hop_bill() — same per-variety
## oz breakdown the player's own hop-weighing screen uses.
const WeighHopsScript := preload("res://scripts/brewing/weigh_hops_minigame.gd")

@export var vessel_count: int = 2
@export var size_bbl: int     = 5

var fermentor_tanks: Array = []
var bright_tanks: Array    = []
var active_recipe: Dictionary = {}
var current_step: int = -1
var is_brewing: bool  = false

# ─── Mash Thickness Tracking ─────────────────────────────────────────────
## The player's chosen thickness (set at mash tun before mashing in).
var chosen_thickness: int = MashCalculator.MashThickness.STANDARD
## The actual thickness after water delivery (may differ if flow rate is off).
var actual_thickness: int = MashCalculator.MashThickness.STANDARD
## Actual water-to-grain ratio achieved during mash-in.
var actual_water_ratio: float = 2.6
## Total grain weight for the current brew (must be weighed out before mashing in).
var grain_weight_lbs: float = 0.0
## Total water delivered in lbs during mash-in.
var water_delivered_lbs: float = 0.0
## Whether the thickness drifted from the player's choice (flow rate mismatch).
var thickness_drifted: bool = false
## Whether the mash got stuck during lautering.
var had_stuck_mash: bool = false
## Lauter quality result (0-1) from the minigame.
var lauter_quality: float = 1.0
## Wort clarity from the lauter (0-1).
var lauter_clarity: float = 1.0
## Time penalty in game-minutes from stuck mash events.
var lauter_time_penalty_min: int = 0
## (Lauter now runs as a background Node, no scene file needed)

# ─── Grain-Out Tracking ─────────────────────────────────────────────────
## Whether the mash tun currently has spent grain waiting to be removed.
var grain_out_pending: bool = false
## How many days the spent grain has been sitting (0 = same day, 1+ = overnight).
var grain_out_days_waiting: int = 0
## Whether the mash tun rakes are broken (need repair before brewing again).
var rakes_broken: bool = false

## Auto grain-out (power rakes) — a set-and-forget background process on bigger
## brewhouses: the rakes auger the spent grain out over a short time, no raking.
const AUTO_GRAIN_OUT_SEC: float = 6.0
var grain_out_auto_active: bool = false
var _grain_out_elapsed: float = 0.0
var _grain_out_key: String = ""

# ─── Mash Rest ───────────────────────────────────────────────────────────
## Fallback mash-rest wait (real seconds) if the clock rate is unavailable.
const MASH_REST_DURATION_SEC: float = 5.0

## Game-minutes this brewhouse spends on one matrix step.
func _step_game_min(step_key: String) -> float:
	return BrewhouseTimeMatrix.step_minutes(size_bbl, step_key)

## Game-minutes the mash rest represents (from the brewhouse time matrix).
func mash_rest_game_min() -> float:
	return _step_game_min("mash_rest")

## One-shot brew-step minutes (indexed by BrewStep). Timed steps are 0 here
## — they spend world-clock minutes continuously as they tick.
func _one_shot_step_min(step: int) -> float:
	match step:
		BrewStep.TRANSFER_MALT:
			return _step_game_min("grain")
		BrewStep.MASH_IN:
			return _step_game_min("mash_in")
		BrewStep.LAUTER:
			return _step_game_min("lauter")
		BrewStep.HEAT_TO_BOIL:
			return _step_game_min("heat")
		BrewStep.KNOCKOUT:
			return _step_game_min("ko")
	return 0.0

## Advance the world clock by brew-day game-minutes. CIP timers read
## TimeManager, so a CIP running alongside a brew ticks on the same clock
## the player sees — walking to the cooler no longer finishes a PAA cycle
## early, and a full brew actually moves the day forward.
func _spend_brew_minutes(mins: float) -> void:
	if auto_brew_active or mins <= 0.0:
		return
	var tm = get_node_or_null("/root/TimeManager")
	if tm != null and tm.has_method("spend_minutes"):
		tm.spend_minutes(mins)

## Kept so older callers still compile; CIP now follows TimeManager.
func _credit_cip(mins: float, _real_delta: float = 0.0) -> void:
	_spend_brew_minutes(mins)

## Timer tracking mash rest progress.
var _mash_rest_elapsed: float = 0.0
## Whether mash rest is currently active.
var _mash_rest_active: bool = false

# ─── Whirlpool Rest (background timer) ──────────────────────────────────
## Whirlpool rest runs in the background after the spin minigame closes.
## The player can walk around and do other things while it ticks.
var whirlpool_rest_active: bool = false
var whirlpool_rest_done: bool = false          # True once target rest time reached
var _whirlpool_rest_elapsed_sec: float = 0.0   # Real seconds elapsed
var _whirlpool_rest_target_min: float = 15.0   # Player-chosen rest time (game minutes)
var _whirlpool_spin_score: float = 0.0         # Spin quality from minigame
var _whirlpool_spin_minutes: float = 0.0       # How long they spun
var _whirlpool_wort_srm: float = 8.0
var _whirlpool_start_hour: int = 0
## Same time scale as the whirlpool minigame: 1 real sec = 2 game minutes
const WHIRLPOOL_TIME_SCALE: float = 2.0

# ─── Boil (background timer) ─────────────────────────────────────────────
## A real boil now takes real time instead of finishing the instant hops go
## in. Normal boils run 60-90 game-minutes (the player picks when they start
## it, at the boil kettle) — same time-scale idea as the whirlpool rest: 1
## real second stands in for this many game-minutes actually boiling.
var boil_active: bool = false
var _boil_elapsed_sec: float = 0.0
var _boil_target_min: float = 60.0       # game-minutes this boil is set to run
var _boil_hop_weigh_accuracy: float = 1.0
## Boil-tier hop additions (boil_min > 0 — "add with this many minutes left
## in the boil") for the CURRENT boil, rebuilt fresh each start_boil(). Each
## entry: { "label", "boil_min", "ibu", "added", "added_at_elapsed_min" }.
var _boil_additions: Array = []
## Whirlpool/flameout-tier additions (boil_min <= 0) from the same recipe —
## these go in at the whirlpool step instead, not during the boil.
var _whirlpool_hop_additions: Array = []
## Whether the recipe's one weighed hop batch has been picked up yet this
## brew (consumed from WeighedBatches once, the first time ANY addition —
## boil or whirlpool — actually goes in).
var _boil_batch_consumed: bool = false
const BOIL_TIME_SCALE: float = 2.0

# ─── Auto-Brew (an employee's off-screen brew day) ──────────────────────
# A "black box" day: no mash tun, hoses or vessels are simulated — nobody's
# there to run them. The whole day resolves as one background timer, and
# the outcome (True to Brand) is rolled from the assigned employee's own
# skill instead of coming from minigame input. See start_auto_brew().
const AUTO_BREW_DAY_SEC: float = 240.0
var auto_brew_active: bool = false
var _auto_brew_elapsed: float = 0.0
var _auto_brew_tank: FermentorTank = null

# ─── Vessel State ────────────────────────────────────────────────────────
## Tracks what's currently in each hot-side vessel.
## Values: "" (empty), or a recipe name / status string.
var vessel_contents: Dictionary = {
	"mash_tun":       "",
	"lauter_tun":     "",
	"holding_vessel": "",
	"boil_kettle":    "",
	"whirlpool":      "",
}

func _ready() -> void:
	add_to_group("brewhouse_manager")
	refresh_tank_lists()

## Re-scan the scene tree for all fermentor and bright tanks.
## Called on _ready and should also be called after loading a save
## or dynamically creating new tanks so the sleep fast-forward finds them.
func refresh_tank_lists() -> void:
	fermentor_tanks = get_tree().get_nodes_in_group("fermentor_tanks")
	bright_tanks    = get_tree().get_nodes_in_group("bright_tanks")
	print("[BrewhouseManager] Tank lists refreshed. Fermentors: %d  Brights: %d" % [fermentor_tanks.size(), bright_tanks.size()])

# ─── Skill Tree Bonuses (Brew* families) ──────────────────────────────────
# Same pattern as canning_run.gd's Packaging wiring: read the current %
# unlocked in one tree+branch, apply it as a plain multiplier/roll. Nothing
# here costs anything or is gated beyond the skill tree's own prerequisites.

## Current % unlocked in one Brew* tree's branch (0 if nothing unlocked yet).
func _skill_percent(tree_key: String, branch_name: String) -> float:
	return SkillTreeDatabase.max_effect(tree_key, branch_name, "percent", SkillTreeProgress.unlocked)

## Rolls a tree's QUALITY branch chance ("X% chance of premium batch").
## Returns true on a proc — caller forces that stage's accuracy to perfect.
func _roll_quality(tree_key: String) -> bool:
	var chance: float = _skill_percent(tree_key, "QUALITY") / 100.0
	return chance > 0.0 and randf() < chance

## Rolls a tree's QUANTITY branch chance ("X% chance of +1 bonus wort/
## fermentables") and returns a bonus BBL amount to add to the batch (0 if
## it didn't proc). Scaled off the batch's own size so the bonus feels
## proportional on a 5 BBL system and a 100 BBL system alike.
func _roll_quantity_bbl(tree_key: String, base_bbl: float) -> float:
	var chance: float = _skill_percent(tree_key, "QUANTITY") / 100.0
	if chance <= 0.0 or not (randf() < chance):
		return 0.0
	return maxf(0.05, base_bbl * 0.02)

func _process(delta: float) -> void:
	if _mash_rest_active:
		_mash_rest_elapsed += delta
		# The rest stands in for mash_rest_game_min() world-clock minutes —
		# spend them as the rest ticks so CIP and the day clock stay in sync.
		_spend_brew_minutes(mash_rest_game_min() * delta / maxf(_effective_mash_rest_duration(), 0.01))
		if _mash_rest_elapsed >= _effective_mash_rest_duration():
			_mash_rest_active = false
			mash_rest_complete.emit()
			print("[BrewhouseManager] Mash rest complete (%.1f sec)" % _mash_rest_elapsed)
			# Advance to LAUTER step — player clicks Mash Tun to start lautering
			complete_step()

	_tick_souring()

	if whirlpool_rest_active and not whirlpool_rest_done:
		_whirlpool_rest_elapsed_sec += delta
		_spend_brew_minutes(delta * WHIRLPOOL_TIME_SCALE)
		var game_min = _whirlpool_rest_elapsed_sec * WHIRLPOOL_TIME_SCALE
		if game_min >= _whirlpool_rest_target_min:
			whirlpool_rest_done = true
			whirlpool_rest_complete.emit()
			print("[BrewhouseManager] Whirlpool rest complete! (%.0f game-min)" % game_min)

	if grain_out_auto_active:
		_grain_out_elapsed += delta
		if _grain_out_elapsed >= AUTO_GRAIN_OUT_SEC:
			grain_out_auto_active = false
			_finish_auto_grain_out()

	if boil_active:
		_boil_elapsed_sec += delta
		_spend_brew_minutes(delta * _effective_boil_time_scale())
		var boil_game_min = _boil_elapsed_sec * _effective_boil_time_scale()
		if boil_game_min >= _boil_target_min:
			# Auto-add any boil-tier addition the player never got to, so the
			# brew can't get stuck waiting forever. This is worst-case timing
			# for that addition, so it eats the biggest bitterness/
			# True-to-Brand hit.
			for i in range(_boil_additions.size()):
				if not _boil_additions[i].get("added", false):
					var err: String = try_add_boil_hops(i)
					if err != "":
						print("[BrewhouseManager] Couldn't auto-add boil hops: %s" % err)
			boil_active = false
			_finalize_boil()
			boil_complete.emit()
			print("[BrewhouseManager] Boil complete! (%.0f game-min)" % _boil_target_min)
			complete_step()  # advance to WHIRLPOOL
			if Seltzer.is_seltzer(active_recipe):
				complete_step()  # no hops or trub to spin out: on to KNOCKOUT

	if auto_brew_active:
		_auto_brew_elapsed += delta
		if _auto_brew_elapsed >= AUTO_BREW_DAY_SEC:
			auto_brew_active = false
			var tank := _auto_brew_tank
			_auto_brew_tank = null
			# staff brew days wear the wort pump too
			for p in get_tree().get_nodes_in_group("pumps"):
				if p.has_method("add_use_wear") and p.has_method("flow_mult"):
					p.add_use_wear(1.0)
					break
			_finish_brew(tank)

## Kick off the power-rake auto grain-out for a vessel — set it and walk away.
func start_auto_grain_out(vessel_key: String) -> void:
	if grain_out_auto_active:
		return
	_grain_out_key = vessel_key
	_grain_out_elapsed = 0.0
	grain_out_auto_active = true
	prereq_status_changed.emit()
	print("[BrewhouseManager] Power rakes started auto grain-out of '%s'." % vessel_key)

## 0-1 progress of the current auto grain-out (for the menu label).
func grain_out_progress() -> float:
	if not grain_out_auto_active:
		return 0.0
	return clampf(_grain_out_elapsed / AUTO_GRAIN_OUT_SEC, 0.0, 1.0)

func _finish_auto_grain_out() -> void:
	var v := _find_vessel_node(_grain_out_key)
	if v:
		v.clear_contents()
	clear_vessel(_grain_out_key)
	grain_out_pending = false
	_grain_out_key = ""
	prereq_status_changed.emit()
	print("[BrewhouseManager] Auto grain-out (power rakes) complete.")

func start_brew(recipe: Dictionary) -> bool:
	if is_brewing:
		return false
	# Block brewing if a hosted private event has the taproom (and the whole
	# crew) tied up today — TaproomEvents skill tree.
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.has_method("blocks_brewing_today") and tes.blocks_brewing_today():
		print("[BrewhouseManager] Can't brew — hosting a taproom event today!")
		return false
	# Block brewing if spent grain hasn't been removed
	if grain_out_pending:
		print("[BrewhouseManager] Can't brew — grain out still pending!")
		return false
	# Block brewing if rakes are broken (need repair first)
	if rakes_broken:
		print("[BrewhouseManager] Can't brew — rakes are broken, repair needed!")
		return false
	# Fermentor check — skip if no fermentor tanks are set up yet
	if not fermentor_tanks.is_empty():
		var tank = _get_empty_fermentor()
		if tank == null:
			print("[BrewhouseManager] No empty fermentor available!")
			return false
	active_recipe = recipe
	is_brewing    = true
	current_step  = BrewStep.TRANSFER_MALT
	# Counts toward today's plan (DayPlan — Brew + Errand = 1, Double Brew = 2).
	var dp = get_node_or_null("/root/DayPlan")
	if dp and dp.has_method("note_brew_started"):
		dp.note_brew_started()
	_draw_brew_water()

	# Initialize thickness from recipe
	chosen_thickness = recipe.get("mash_thickness", MashCalculator.MashThickness.STANDARD)
	grain_weight_lbs = float(recipe.get("grain_total_lbs", 0.0))
	water_delivered_lbs = 0.0
	thickness_drifted = false
	had_stuck_mash = false

	# Mark the mash tun as occupied with grain
	vessel_contents["mash_tun"] = recipe.get("name", "Unknown")
	set_vessel_contents("mash_tun", recipe.get("name", "Unknown"), Vessel.ContentsType.GRAIN)

	brew_started.emit(recipe)
	step_changed.emit(current_step)
	print("[BrewhouseManager] Brew started: ", recipe.get("name", "Unknown"),
		" | Thickness: ", MashCalculator.thickness_label(chosen_thickness),
		" (", MashCalculator.water_ratio_for_thickness(chosen_thickness), " lbs water/lb malt)")

	# Spawn the Brew Day HUD so the player can see brew progress
	_spawn_hud()

	# Auto-complete the TRANSFER_MALT step (grain is already weighed and ready)
	complete_transfer_malt()
	return true

## A hard seltzer (Seltzer): nothing to mash, so the sugar goes straight in the boil kettle and
## the brew picks up at Heat to Boil. The mash tun stays empty, so there's no spent grain after.
func start_seltzer(recipe: Dictionary) -> bool:
	recipe["beer_ph"] = Seltzer.PH
	if not start_brew(recipe):
		return false
	clear_vessel("mash_tun")
	set_vessel_contents("boil_kettle", recipe.get("name", "Unknown"), Vessel.ContentsType.WORT)
	current_step = BrewStep.HEAT_TO_BOIL
	step_changed.emit(current_step)
	prereq_status_changed.emit()
	return true

## Starts an off-screen brew for an employee — a "black box" day: the same
## big-picture gates as start_brew() (a taproom event not hogging the day,
## grain-out clear, rakes working, an empty+clean fermentor available), but
## none of the physical mash-tun/hose/vessel simulation runs, since nobody's
## there to operate it. The vessels stay visually empty; only `is_brewing`
## is set, so the player can't ALSO start a manual brew on this rig while it
## runs. Real grain, hops and a yeast packet ARE pulled from purchased stock
## up front (see _auto_brew_can_afford()/_auto_brew_consume_ingredients()) —
## this fails and consumes nothing if stock can't cover the whole recipe.
## The whole day resolves after AUTO_BREW_DAY_SEC of real time, with a True
## to Brand score rolled from `employee_id`'s own skill.
## Brewing water: drawn from the hot liquor tank (WaterState). The batch carries
## the water it was brewed with ("water" → fermentor batch_data → beer score).
func _draw_brew_water() -> void:
	var ws = get_node_or_null("/root/WaterState")
	if ws == null:
		return
	var bbl: float = float(active_recipe.get("water_bbl", active_recipe.get("target_bbl", 0.0)))
	if bbl <= 0.0:
		var bl = get_node_or_null("/root/BrewhouseLoadout")
		bbl = float(bl.size_bbl) if bl else 5.0
	active_recipe.merge(ws.brew_water_info(bbl), true)
	active_recipe["water"] = ws.draw_for_brew(bbl)
	_use_brew_salts()
	# Tell the brewer how the water suits this style (right +, wrong −).
	var style: String = str(active_recipe.get("style", active_recipe.get("target_style", "")))
	var w: String = str(active_recipe["water"])
	var gm = get_node_or_null("/root/GameManager")
	if style != "" and gm and gm.has_method("show_toast"):
		var m: int = Waters.match_for(w, style)
		if m > 0:
			gm.show_toast("%s water — great for %s (+%d)." % [Waters.water_name(w), style, int(Waters.MATCH_BONUS)], 3.0)
		elif m < 0:
			gm.show_toast("Heads up: %s water is wrong for %s (−%d). %s" % [Waters.water_name(w), style,
					int(Waters.MISMATCH_PENALTY), Waters.hint_for(style)], 4.0)

## The salts picked before the brew (BrewSaltsPopup) come out of stock now.
func _use_brew_salts() -> void:
	var want := BrewSalts.doses(active_recipe.get("salts", {}))
	if want.is_empty():
		return
	active_recipe["salts"] = BrewSalts.use_up(want, float(active_recipe.get("brewhouse_size", 5)),
			get_node_or_null("/root/CraftingInventory"))
	var nb = get_node_or_null("/root/BrewersNotebook")
	if nb and not (active_recipe["salts"] as Dictionary).is_empty():
		nb.unlock_entry("brewing_salts")

func start_auto_brew(recipe: Dictionary, employee_id: String) -> bool:
	if is_brewing or auto_brew_active:
		return false
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes and tes.has_method("blocks_brewing_today") and tes.blocks_brewing_today():
		return false
	if grain_out_pending or rakes_broken:
		return false
	var tank := _get_clean_unlocked_fermentor()
	if tank == null:
		return false
	if not _auto_brew_can_afford(recipe):
		return false
	_auto_brew_consume_ingredients(recipe)
	active_recipe = recipe.duplicate(true)
	active_recipe["auto_employee_id"] = employee_id
	_draw_brew_water()
	active_recipe["true_to_brand"] = _roll_auto_true_to_brand(employee_id)
	grain_weight_lbs = float(recipe.get("grain_total_lbs", 0.0))
	is_brewing = true
	auto_brew_active = true
	_auto_brew_elapsed = 0.0
	_auto_brew_tank = tank
	print("[BrewhouseManager] Auto-brew started: %s (employee %s)" % [
		recipe.get("name", "Unknown"), employee_id])
	return true


## True only if PURCHASED stock (and the silos, for grain) covers this recipe's whole grain bill, hop
## bill (boil + dry hop), and one yeast packet of the called-for strain.
## Auto-brew draws from purchased stock only — not farm-grown malt/hops or
## harvested yeast, which each have their own separate pools and quality
## bookkeeping (star bands, blend-on-add) that a "black box" day has no
## player present to pick between. A recipe leaning on farm ingredients
## just can't be auto-brewed yet; buying stock always works.
func _auto_brew_can_afford(recipe: Dictionary) -> bool:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return false
	if Seltzer.is_seltzer(recipe) and Seltzer.missing(recipe, inv) != "":
		return false
	for entry in GrainScaleScript._build_grain_bill_from_recipe(recipe):
		var inv_var: String = entry.get("inventory_var", "")
		var need: float = _habit_adjusted_grain_lbs(inv_var, float(entry.get("weight_lbs", 0.0)))
		if inv_var == "" or float(inv.get(inv_var)) + SiloManager.total_lbs_of(inv_var) < need:
			return false
	var hop_bill: Array = WeighHopsScript.build_hop_bill_from_recipe(recipe)
	hop_bill.append_array(WeighHopsScript.build_dry_hop_bill(recipe))
	for entry in hop_bill:
		if not _auto_brew_hop_available(inv, entry):
			return false
	var yeast = YeastDatabase.get_yeast_by_display(String(recipe.get("yeast", "")))
	if yeast == null or yeast.inventory_var == "" or int(inv.get(yeast.inventory_var)) < 1:
		return false
	return true


func _auto_brew_hop_available(inv: Node, entry: Dictionary) -> bool:
	var hop = HopDatabase.get_hop_by_display(String(entry.get("hop", "")))
	if hop == null or hop.inventory_var == "":
		return false
	var need: float = _habit_adjusted_hop_oz(hop.inventory_var, float(entry.get("oz", 0.0)))
	return float(inv.get(hop.inventory_var)) >= need


## The lbs of a grain an auto-brew employee actually uses, after leaning
## toward the player's learned weighing habit (BrewingHabits) instead of the
## textbook recipe number — e.g. if you always run light on C-60, so do
## they. Used both here and in _auto_brew_consume_ingredients() so a recipe
## is checked against, and consumes, the exact same number. Never nudges
## below 10% of the recipe target, so a habit can't zero an ingredient out.
func _habit_adjusted_grain_lbs(inv_var: String, target_lbs: float) -> float:
	var hb = get_node_or_null("/root/BrewingHabits")
	if hb == null:
		return target_lbs
	return maxf(target_lbs * 0.1, target_lbs + hb.grain_nudge(inv_var))


## Same idea as _habit_adjusted_grain_lbs(), for a hop's oz.
func _habit_adjusted_hop_oz(inv_var: String, target_oz: float) -> float:
	var hb = get_node_or_null("/root/BrewingHabits")
	if hb == null:
		return target_oz
	return maxf(target_oz * 0.1, target_oz + hb.hop_nudge(inv_var))


## Actually deducts the grain, hops, and one yeast packet for `recipe` from
## purchased stock. Only call once _auto_brew_can_afford() has confirmed
## there's enough — this doesn't re-check, same as a player weighing out
## more than they meant to.
func _auto_brew_consume_ingredients(recipe: Dictionary) -> void:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return
	if Seltzer.is_seltzer(recipe):
		Seltzer.use_up(recipe, inv)
	for entry in GrainScaleScript._build_grain_bill_from_recipe(recipe):
		var inv_var: String = entry.get("inventory_var", "")
		if inv_var != "":
			var need: float = _habit_adjusted_grain_lbs(inv_var, float(entry.get("weight_lbs", 0.0)))
			need -= SiloManager.pull_grain(inv_var, need)      # silos first, then bags
			if need > 0.0:
				inv.consume(inv_var, minf(need, float(inv.get(inv_var))))
	var hop_bill: Array = WeighHopsScript.build_hop_bill_from_recipe(recipe)
	hop_bill.append_array(WeighHopsScript.build_dry_hop_bill(recipe))
	for entry in hop_bill:
		var hop = HopDatabase.get_hop_by_display(String(entry.get("hop", "")))
		if hop != null and hop.inventory_var != "":
			inv.consume(hop.inventory_var, _habit_adjusted_hop_oz(hop.inventory_var, float(entry.get("oz", 0.0))))
	var yeast = YeastDatabase.get_yeast_by_display(String(recipe.get("yeast", "")))
	if yeast != null and yeast.inventory_var != "":
		inv.consume(yeast.inventory_var, 1)
	print("[BrewhouseManager] Auto-brew consumed ingredients for: %s" % recipe.get("name", "Unknown"))


## Same as _get_empty_fermentor(), but also requires the tank to be clean —
## an auto-brew has no player to notice and clean a dirty one first.
func _get_clean_unlocked_fermentor() -> FermentorTank:
	var _vmm = get_node_or_null("/root/VesselMoveManager")
	for tank in fermentor_tanks:
		if _vmm and _vmm.is_vessel_locked_today(tank):
			continue
		if tank.state == FermentorTank.FermentorState.EMPTY and tank.is_clean:
			return tank
	return null


## Rolls a True to Brand score for an auto-brew, blended with the same
## weights _compute_true_to_brand() uses for a player-run brew (grain 20%,
## hop 20%, lauter 20%, knockout 15%, mash 10%, yeast 15% — yeast is always
## 1.0 here since an employee brews the recipe's own called-for yeast).
func _roll_auto_true_to_brand(employee_id: String) -> float:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return 85.0
	var grain_acc: float = ls.skill_roll("mash_chemistry", employee_id)
	var hop_acc: float = ls.skill_roll("hop_utilization", employee_id)
	var lauter_score: float = ls.skill_roll("lautering", employee_id)
	var ko_score: float = ls.skill_roll("heat_exchange", employee_id)
	var mash_score: float = ls.skill_roll("mash_chemistry", employee_id)
	var ttb: float = (grain_acc * 0.20 + hop_acc * 0.20 + lauter_score * 0.20
		+ ko_score * 0.15 + mash_score * 0.10 + 1.0 * 0.15) * 100.0
	return clampf(ttb, 0.0, 100.0)


## Called during mash-in as water is delivered to the mash tun.
## water_lbs = amount of water added this tick.
## Returns the current actual water-to-grain ratio.
func add_mash_water(water_lbs: float) -> float:
	water_delivered_lbs += water_lbs
	if grain_weight_lbs > 0.0:
		actual_water_ratio = water_delivered_lbs / grain_weight_lbs
		actual_thickness = MashCalculator.actual_thickness_tier(actual_water_ratio)

		# Check if thickness shifted away from what the player chose
		if actual_thickness != chosen_thickness:
			if not thickness_drifted:
				thickness_drifted = true
				thickness_shifted.emit(
					MashCalculator.thickness_label(chosen_thickness),
					MashCalculator.thickness_label(actual_thickness))
				print("[BrewhouseManager] Thickness shifted! Chose ",
					MashCalculator.thickness_label(chosen_thickness),
					" but actual is ", MashCalculator.thickness_label(actual_thickness),
					" (ratio: %.2f)" % actual_water_ratio)
	return actual_water_ratio

## Returns the target water in lbs for the chosen thickness.
func target_water_lbs() -> float:
	return MashCalculator.strike_water_lbs(grain_weight_lbs, chosen_thickness)

## Returns how much water is still needed (positive) or overshot (negative).
func water_remaining_lbs() -> float:
	return target_water_lbs() - water_delivered_lbs

## Roll for stuck mash during LAUTER step. Call once when lautering begins.
## Returns true if the mash is stuck (player will need to fix it).
func roll_stuck_mash() -> bool:
	var base_chance = MashCalculator.stuck_mash_base_chance(actual_thickness)
	# TODO: Add grain bill modifier here (wheat, rye, oats increase chance)
	var roll = randf()
	had_stuck_mash = roll < base_chance
	if had_stuck_mash:
		mash_stuck.emit()
		print("[BrewhouseManager] STUCK MASH! (roll %.2f < chance %.2f)" % [roll, base_chance])
	return had_stuck_mash

# ─── Mash Rest ───────────────────────────────────────────────────────────

## Mash rest duration, shortened by the BrewMash Speed skill tree.
func _effective_mash_rest_duration() -> float:
	var speed_pct: float = _skill_percent("BrewMash", "SPEED")
	return maxf(1.0, MASH_REST_DURATION_SEC * (1.0 - speed_pct / 100.0))

## Start the mash rest phase. Called after the mash-in minigame completes.
## The mash sits for MASH_REST_DURATION_SEC (or less, with BrewMash Speed
## unlocked) while enzymes convert starch. Nothing else happens gameplay-wise
## — it's a timed wait.
func start_mash_rest() -> void:
	if current_step != BrewStep.MASH_REST:
		push_warning("[BrewhouseManager] start_mash_rest called but current step is not MASH_REST")
		return
	_mash_rest_elapsed = 0.0
	_mash_rest_active = true
	var duration: float = _effective_mash_rest_duration()
	mash_rest_started.emit(duration)
	print("[BrewhouseManager] Mash rest started (%.1f sec)" % duration)

# ─── Kettle Sour (SourBeer) ──────────────────────────────────────────────
# After the mash rest the player can cover the mash and leave it: the pH falls hour by
# hour on the world clock, so it keeps souring while they sleep or leave the building.
# Lautering waits until they take the cover off.

## Absolute game-minute the mash was covered; -1 = not souring.
var sour_start_gm: float = -1.0
var _sour_ready_told: bool = false

func _now_gm() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	return float(tm.total_day_count()) * 1440.0 + float(tm.minute_of_day) if tm else 0.0

func is_souring() -> bool:
	return sour_start_gm >= 0.0

func sour_hours() -> float:
	return maxf(_now_gm() - sour_start_gm, 0.0) / 60.0 if is_souring() else 0.0

## The covered mash's pH right now.
func sour_ph() -> float:
	return SourBeer.ph_after_hours(sour_hours())

func can_cover_mash() -> bool:
	return is_brewing and current_step == BrewStep.LAUTER and _active_lauter == null \
		and not is_souring() and not active_recipe.has("beer_ph")

func cover_mash() -> void:
	if not can_cover_mash():
		return
	sour_start_gm = _now_gm()
	_sour_ready_told = false
	_show_souring()
	prereq_status_changed.emit()
	print("[BrewhouseManager] Mash covered to sour")

## Takes the cover off: the mash keeps the pH it got to, and can be lautered.
func uncover_mash() -> void:
	if not is_souring():
		return
	var hours: float = sour_hours()
	active_recipe["beer_ph"] = SourBeer.ph_after_hours(hours)
	active_recipe["kettle_share"] = 1.0
	active_recipe["sour_hours"] = hours
	sour_start_gm = -1.0
	_show_souring()
	prereq_status_changed.emit()
	print("[BrewhouseManager] Mash uncovered after %.0f h at pH %.2f" % [hours, float(active_recipe["beer_ph"])])

## The mash tun wears its cover while this rig's mash sours (Vessel.show_souring).
func _show_souring() -> void:
	var tun := _find_vessel_node("mash_tun")
	if tun:
		tun.show_souring(sour_ph() if is_souring() else -1.0, SourBeer.vinegar_after_hours(sour_hours()))

func _tick_souring() -> void:
	if not is_souring():
		return
	_show_souring()
	if _sour_ready_told or sour_ph() > SourBeer.SOUR_HIGH:
		return
	_sour_ready_told = true
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast("The covered mash is sour (pH %.1f). Uncover it at the Mash Tun when you like it." % sour_ph(), 5.0)

# ─── Save / Load ─────────────────────────────────────────────────────────
# A brew in progress isn't saved in general — but a souring mash sits overnight, so it is.

const _SAVED_WHILE_SOURING := ["size_bbl", "vessel_count", "active_recipe", "chosen_thickness", "actual_thickness",
	"actual_water_ratio", "grain_weight_lbs", "water_delivered_lbs", "thickness_drifted", "sour_start_gm"]

func get_save_data() -> Dictionary:
	var data := {"grain_out_pending": grain_out_pending, "grain_out_days_waiting": grain_out_days_waiting}
	if is_souring():
		for v in _SAVED_WHILE_SOURING:
			data[v] = get(v)
		data["active_recipe"] = active_recipe.duplicate(true)
		data["vessel_contents"] = {"mash_tun": vessel_contents["mash_tun"]}
	elif grain_out_pending:
		data["vessel_contents"] = {"mash_tun": "Spent grain"}
	return data

func load_save_data(data: Dictionary) -> void:
	grain_out_pending = bool(data.get("grain_out_pending", false))
	grain_out_days_waiting = int(data.get("grain_out_days_waiting", 0))
	if float(data.get("sour_start_gm", -1.0)) < 0.0:
		return
	for v in _SAVED_WHILE_SOURING:
		if data.has(v):
			set(v, data[v])   # typed vars: JSON's 5.0 lands back as int 5
	is_brewing = true
	current_step = BrewStep.LAUTER
	for site in get_tree().get_nodes_in_group("brewhouse_site"):
		if site.has_method("manager") and site.manager() == self:
			active_site = site
	_spawn_hud.call_deferred()

# ─── Vessel Checks ───────────────────────────────────────────────────────

## Returns the name of the vessel that wort transfers INTO during lautering.
## 5 BBL, 15 BBL  → boil_kettle  (no holding vessel at these sizes)
## 50, 100, 250 BBL → holding_vessel (wort goes to grant/holding first)
func lauter_destination_vessel() -> String:
	if size_bbl >= 50:
		return "holding_vessel"
	else:
		return "boil_kettle"

## Returns a human-readable name for a vessel key.
func vessel_display_name(vessel_key: String) -> String:
	match vessel_key:
		"mash_tun":       return "Mash Tun"
		"lauter_tun":     return "Lauter Tun"
		"holding_vessel": return "Holding Vessel"
		"boil_kettle":    return "Boil Kettle"
		"whirlpool":      return "Whirlpool"
		_:                return vessel_key

## Check if a vessel is currently empty (no wort/beer in it).
func is_vessel_empty(vessel_key: String) -> bool:
	return vessel_contents.get(vessel_key, "") == ""

## Check if lautering can begin. The destination vessel must be empty.
## Returns "" if OK, or an error message string if blocked.
func can_start_lauter() -> String:
	if is_souring():
		return "Mash is covered and souring: pH %.1f after %.0f h" % [sour_ph(), sour_hours()]
	var dest = lauter_destination_vessel()
	if not is_vessel_empty(dest):
		var dest_name = vessel_display_name(dest)
		var occupant = vessel_contents[dest]
		return "Can't lauter — %s is occupied (%s). Empty it first." % [dest_name, occupant]
	return ""

## Mark a vessel as occupied (contents + visual type).
func set_vessel_contents(vessel_key: String, contents: String, type: int = -1) -> void:
	vessel_contents[vessel_key] = contents
	# Sync to the actual Vessel scene node if it exists
	var vessel_node = _find_vessel_node(vessel_key)
	if vessel_node:
		if type < 0:
			type = Vessel.ContentsType.WORT  # default
		vessel_node.set_contents(contents, type)
	print("[BrewhouseManager] Vessel '%s' now contains: '%s'" % [vessel_key, contents])

## Clear a vessel (mark it as empty).
func clear_vessel(vessel_key: String) -> void:
	vessel_contents[vessel_key] = ""
	var vessel_node = _find_vessel_node(vessel_key)
	if vessel_node:
		vessel_node.clear_contents()
	print("[BrewhouseManager] Vessel '%s' is now empty" % vessel_key)

## The brewhouse the player is currently brewing at (its BrewhouseSite). Set when a
## brew menu opens so the process targets THAT brewhouse's vessels, not the first.
var active_site: Node = null

## Find the Vessel scene node for a given vessel key — preferring the active
## brewhouse when one is set (multi-brewhouse), else the first in the group.
func _find_vessel_node(vessel_key: String) -> Vessel:
	if active_site != null and is_instance_valid(active_site):
		for v in active_site.get_children():
			if v is Vessel and v.vessel_key == vessel_key:
				return v
	var vessels = get_tree().get_nodes_in_group("vessels")
	for v in vessels:
		if v is Vessel and v.vessel_key == vessel_key:
			return v
	return null

# ─── Lautering (Background Mode) ────────────────────────────────────────

## The active lauter simulation node (child of this manager, runs in background).
var _active_lauter: LauterMinigame = null

## Public retry: call this when the player clears the destination vessel
## and wants to attempt lautering again.
func try_start_lauter() -> bool:
	if current_step != BrewStep.LAUTER:
		return false
	return start_lauter()

## Start lautering in the background. The simulation runs as a child node
## of this manager. The player is free to walk around and check in by
## clicking the Mash Tun to open the flow control panel.
## Returns true if lauter started, false if blocked (vessel occupied).
func start_lauter() -> bool:
	if current_step != BrewStep.LAUTER:
		push_warning("[BrewhouseManager] start_lauter called but current step is not LAUTER")
		return false

	# Don't start a second lauter
	if _active_lauter != null:
		print("[BrewhouseManager] Lauter already running")
		return true

	# Check if the destination vessel is empty
	var blocked = can_start_lauter()
	if blocked != "":
		lauter_blocked.emit(blocked)
		print("[BrewhouseManager] Lauter blocked: %s" % blocked)
		return false

	# Create the lauter simulation as a background child of this manager
	_active_lauter = LauterMinigame.new()
	_active_lauter.name = "LauterMinigame"
	add_child(_active_lauter)

	# Lauter-Fast (β-glucanase) dosed in the mash → less bed compaction this lauter.
	var lf_strength: float = EnzymeDatabase.brew_strength(active_recipe, "lauter_fast")
	var lf_mult: float = lerpf(1.0,
		float(EnzymeDatabase.get_by_id("lauter_fast").get("effect", {}).get("stuck_mash_mult", 1.0)),
		lf_strength)
	_active_lauter.start(actual_thickness, active_recipe.get("name", ""), grain_weight_lbs, lf_mult)
	_active_lauter.lauter_complete.connect(_on_lauter_result)
	_active_lauter.wort_progress_changed.connect(_on_wort_progress)
	_active_lauter.stuck_mash_event.connect(_on_stuck_event)

	lauter_started.emit()
	print("[BrewhouseManager] Lauter started (background). Thickness: %s" % MashCalculator.thickness_label(actual_thickness))
	return true

## Returns the active lauter simulation (or null if not lautering).
func get_active_lauter() -> LauterMinigame:
	return _active_lauter

## Called as wort fills the destination vessel (throttled to whole percents).
func _on_wort_progress(percent: float) -> void:
	# Update the boil kettle (or holding vessel) fill label in the world
	var dest = lauter_destination_vessel()
	var dest_node = _find_vessel_node(dest)
	if dest_node:
		dest_node.set_fill_percent(percent)
	prereq_status_changed.emit()

## Called when the mash gets stuck during lautering.
func _on_stuck_event(_count: int) -> void:
	prereq_status_changed.emit()

## Called when the lauter simulation finishes (100% wort collected).
func _on_lauter_result(result: Dictionary) -> void:
	lauter_quality = result.get("quality", 1.0)
	lauter_clarity = result.get("clarity", 1.0)
	lauter_time_penalty_min = result.get("time_penalty_min", 0)
	had_stuck_mash = result.get("stuck_count", 0) > 0

	# Store results in active recipe for downstream scoring
	active_recipe["lauter_quality"] = lauter_quality
	active_recipe["lauter_clarity"] = lauter_clarity
	active_recipe["lauter_time_penalty_min"] = lauter_time_penalty_min
	active_recipe["had_stuck_mash"] = had_stuck_mash
	active_recipe["lauter_stuck_count"] = result.get("stuck_count", 0)

	# ── Mark grain-out as pending ──
	grain_out_pending = true
	grain_out_days_waiting = 0

	# Move wort: mash tun keeps spent grain, destination vessel gets wort
	# Store the spent grain weight on the vessel BEFORE _finish_brew resets grain_weight_lbs.
	# Spent grain weighs ~1.5x the dry grain (absorbed water during mash).
	var mash_tun_node = _find_vessel_node("mash_tun")
	if mash_tun_node:
		mash_tun_node.spent_grain_lbs = grain_weight_lbs * 1.5
		var tm_b = get_node_or_null("/root/TimeManager")
		if tm_b and mash_tun_node.get("spent_grain_day") != null:
			mash_tun_node.spent_grain_day = int(tm_b.total_day_count())
		print("[BrewhouseManager] Stored spent grain weight: %.1f lbs on mash tun" % mash_tun_node.spent_grain_lbs)
	set_vessel_contents("mash_tun", "Spent grain", Vessel.ContentsType.SPENT_GRAIN)
	var dest = lauter_destination_vessel()
	set_vessel_contents(dest, active_recipe.get("name", "Unknown"), Vessel.ContentsType.WORT)

	# Hide the fill percentage (it's now full, the status label shows "Wort: ...")
	var dest_node = _find_vessel_node(dest)
	if dest_node:
		dest_node.set_fill_percent(-1.0)

	# Clean up the lauter node
	if _active_lauter:
		_active_lauter.queue_free()
		_active_lauter = null

	lauter_finished.emit(result)
	print("[BrewhouseManager] Lauter complete! Quality: %.2f  Clarity: %.2f  Stuck: %s" % [
		lauter_quality, lauter_clarity, str(had_stuck_mash)])

	# Advance to HEAT_TO_BOIL
	complete_step()

# ─── Step Management ─────────────────────────────────────────────────────

## Called when grain has been transferred into the mash tun.
## In the current flow this happens automatically at brew start.
func complete_transfer_malt() -> void:
	if current_step != BrewStep.TRANSFER_MALT:
		push_warning("[BrewhouseManager] complete_transfer_malt called but step is not TRANSFER_MALT")
		return
	complete_step()  # advances to MASH_IN
	print("[BrewhouseManager] Malt transferred — ready for mash-in")

## Called when the mash-in minigame finishes. Advances MASH_IN → MASH_REST.
func on_mash_in_complete() -> void:
	if current_step != BrewStep.MASH_IN:
		push_warning("[BrewhouseManager] on_mash_in_complete called but step is not MASH_IN")
		return
	# Mash tun now has grain + water = mash
	set_vessel_contents("mash_tun", active_recipe.get("name", "Unknown"), Vessel.ContentsType.MASH)
	# Advance to MASH_REST and start the rest timer
	complete_step()
	start_mash_rest()

func complete_step() -> void:
	# One-shot steps (minigames / player actions) finish in seconds but stand in
	# for real brew-day time — advance the world clock by that much.
	if current_step >= 0:
		var mins: float = _one_shot_step_min(current_step)
		if current_step == BrewStep.LAUTER:
			mins += float(lauter_time_penalty_min)
		_spend_brew_minutes(mins)
	step_completed.emit(BrewStep.keys()[current_step])
	current_step += 1
	step_changed.emit(current_step)
	prereq_status_changed.emit()
	if current_step > BrewStep.KNOCKOUT:
		_finish_brew()

# ─── Whirlpool Rest (background) ────────────────────────────────────────

## Called by the whirlpool minigame after the spin phase + rest time choice.
## Closes the minigame and starts rest ticking in the background.
func start_whirlpool_rest(spin_score: float, spin_minutes: float, rest_target_minutes: float, wort_srm: float, start_hour: int) -> void:
	_whirlpool_spin_score = spin_score
	_whirlpool_spin_minutes = spin_minutes
	_spend_brew_minutes(spin_minutes)   # the spin minigame paused the world — spend its minutes
	_whirlpool_rest_target_min = rest_target_minutes
	# BrewWhirlpool Speed skill tree shortens the required rest time.
	var wp_speed_pct: float = _skill_percent("BrewWhirlpool", "SPEED")
	if wp_speed_pct > 0.0:
		_whirlpool_rest_target_min = maxf(1.0, _whirlpool_rest_target_min * (1.0 - wp_speed_pct / 100.0))
	_whirlpool_wort_srm = wort_srm
	_whirlpool_start_hour = start_hour
	_whirlpool_rest_elapsed_sec = 0.0
	whirlpool_rest_active = true
	whirlpool_rest_done = false
	whirlpool_rest_started.emit(rest_target_minutes)
	print("[BrewhouseManager] Whirlpool rest started: %.0f game-min target (spin score: %.0f%%)" % [rest_target_minutes, spin_score * 100.0])

## Returns whirlpool rest progress 0.0–1.0 (for HUD display).
func get_whirlpool_rest_progress() -> float:
	if not whirlpool_rest_active:
		return 0.0
	var game_min = _whirlpool_rest_elapsed_sec * WHIRLPOOL_TIME_SCALE
	return clampf(game_min / _whirlpool_rest_target_min, 0.0, 1.0)

## Called when KO starts — stops the rest timer and returns the final whirlpool data.
## The player may have waited longer than the target rest time (that's fine, more settling).
func finalize_whirlpool_rest() -> Dictionary:
	whirlpool_rest_active = false
	var actual_rest_min = _whirlpool_rest_elapsed_sec * WHIRLPOOL_TIME_SCALE

	# Cone quality: 60% spin, 40% rest
	# Rest score: longer rest = tighter cone (diminishing returns)
	# At minimum (20 min): 0.6, at target: 0.8, extra time beyond target adds up to 1.0
	var rest_ratio = clampf((actual_rest_min - 20.0) / 15.0, 0.0, 1.0)
	var rest_score = 0.6 + rest_ratio * 0.4
	var cone_quality = _whirlpool_spin_score * 0.6 + rest_score * 0.4
	# BrewWhirlpool Quality skill tree: chance of a "premium" tight cone
	# regardless of how the spin/rest actually went.
	if _roll_quality("BrewWhirlpool"):
		cone_quality = 1.0

	# Yield: tight cone (1.0) = 98%, loose cone (0.0) = 88%
	var yield_pct = 0.88 + cone_quality * 0.10
	# BrewWhirlpool Efficiency skill tree: less hops/adjuncts used means less
	# material bound up in the trub cone, so whatever's still lost to it
	# shrinks by the same %.
	var _wp_eff_pct: float = _skill_percent("BrewWhirlpool", "EFFICIENCY")
	if _wp_eff_pct > 0.0:
		yield_pct = 1.0 - (1.0 - yield_pct) * (1.0 - _wp_eff_pct / 100.0)

	var total_min = _whirlpool_spin_minutes + actual_rest_min

	# ── Whirlpool/flameout hop additions ──
	# These barely bitter the beer at all either way (0-min utilization is
	# real brewing) — they only count if the player actually added them
	# (see add_whirlpool_hops). Skipped ones just aren't in the beer.
	var wp_ibu: float = 0.0
	for wp_addition in _whirlpool_hop_additions:
		if wp_addition.get("added", false):
			wp_ibu += float(wp_addition.get("ibu", 0.0))
	if wp_ibu > 0.0:
		active_recipe["ibu"] = float(active_recipe.get("ibu", 0.0)) + wp_ibu
		active_recipe["actual_ibu"] = float(active_recipe.get("actual_ibu", 0.0)) + wp_ibu

	# Store on active recipe
	active_recipe["whirlpool_cone_quality"] = cone_quality
	active_recipe["whirlpool_yield_percent"] = yield_pct
	active_recipe["whirlpool_total_minutes"] = total_min
	active_recipe["whirlpool_start_hour"] = _whirlpool_start_hour
	active_recipe["whirlpool_wort_srm"] = _whirlpool_wort_srm

	print("[BrewhouseManager] Whirlpool finalized: rest %.0f min (target %.0f), cone %.0f%%, yield %.1f%%, +%.1f whirlpool-hop IBU" % [
		actual_rest_min, _whirlpool_rest_target_min, cone_quality * 100.0, yield_pct * 100.0, wp_ibu])

	return {
		"cone_quality": cone_quality,
		"yield_percent": yield_pct,
		"spin_minutes": _whirlpool_spin_minutes,
		"rest_minutes": actual_rest_min,
		"total_whirlpool_minutes": total_min,
		"whirlpool_start_hour": _whirlpool_start_hour,
		"wort_srm": _whirlpool_wort_srm,
		"rested_enough": actual_rest_min >= _whirlpool_rest_target_min,
	}

# ─── Boil (background timer) ────────────────────────────────────────────

## How many game-minutes pass per real second while boiling. BrewBoil Speed
## makes the brewer more efficient at managing the boil (venting, watching
## the kettle) so the real WAIT shrinks — the boil itself still really runs
## the full 60-90 game-minutes the player chose, so color/bitterness/gravity
## come out exactly the same either way.
func _effective_boil_time_scale() -> float:
	var speed_pct: float = _skill_percent("BrewBoil", "SPEED")
	return BOIL_TIME_SCALE * (1.0 + speed_pct / 100.0)

## Called when the player picks a boil length at the boil kettle ("Boil 60
## min", "75 min", "90 min"). Just starts the timer and lays out this
## brew's hop-addition schedule — hops themselves go in separately, one
## click per addition, via try_add_boil_hops() below, whenever the player
## gets to the kettle at the right moment.
func start_boil(target_minutes: float = 60.0) -> void:
	if current_step != BrewStep.BOIL:
		push_warning("[BrewhouseManager] start_boil called but current step is not BOIL")
		return
	var boil_default: float = _step_game_min("boil")
	_boil_target_min = clampf(target_minutes if target_minutes > 0.0 else boil_default, 60.0, 90.0)
	if Seltzer.is_seltzer(active_recipe):
		_boil_target_min = Seltzer.BOIL_MIN
	_boil_elapsed_sec = 0.0
	boil_active = true
	_boil_batch_consumed = false
	var built: Dictionary = _build_hop_additions()
	_boil_additions = built["boil"]
	_whirlpool_hop_additions = built["whirlpool"]
	boil_started.emit(_boil_target_min)
	print("[BrewhouseManager] Boil started: %.0f game-min target, %d boil-hop addition(s), %d whirlpool addition(s)" % [
		_boil_target_min, _boil_additions.size(), _whirlpool_hop_additions.size()])

## Splits the recipe's hop schedule into boil-tier additions (boil_min > 0
## — "add with this many minutes left in the boil") and whirlpool-tier
## additions (boil_min <= 0 — added at flameout/whirlpool instead, and
## barely bitter the beer at all either way — that's real brewing).
func _build_hop_additions() -> Dictionary:
	var target_ibu: float = float(active_recipe.get("target_ibu", 0))
	var raw: Array = active_recipe.get("hop_additions", [])
	var boil_list: Array = []
	var wp_list: Array = []
	if Seltzer.is_seltzer(active_recipe):
		return {"boil": boil_list, "whirlpool": wp_list}
	if raw.is_empty():
		# No per-addition detail on this recipe — treat it as one 60-min
		# start-of-boil addition (the old, simple behavior).
		boil_list.append({"label": "Hops (60 min)", "boil_min": 60.0, "ibu": target_ibu,
			"added": false, "added_at_elapsed_min": -1.0})
		return {"boil": boil_list, "whirlpool": wp_list}
	for addition in raw:
		if not (addition is Dictionary):
			continue
		var a_boil_min: float = float(addition.get("boil_min", 0))
		var a_ibu: float = float(addition.get("ibu", 0.0))
		if a_ibu <= 0.0 and addition.has("ibu_share"):
			a_ibu = target_ibu * float(addition.get("ibu_share", 0.0)) / 100.0
		var entry: Dictionary = {
			"label": ("%d-min hops" % int(a_boil_min)) if a_boil_min > 0.0 else "Whirlpool hops",
			"boil_min": a_boil_min,
			"ibu": a_ibu,
			"added": false,
			"added_at_elapsed_min": -1.0,
		}
		if a_boil_min > 0.0:
			boil_list.append(entry)
		else:
			wp_list.append(entry)
	# Earliest-due addition (biggest boil_min) first, for a sane UI order.
	boil_list.sort_custom(func(a, b): return a["boil_min"] > b["boil_min"])
	return {"boil": boil_list, "whirlpool": wp_list}

## Read-only view of this boil's per-addition hop schedule, for the vessel
## action menu. Each entry: { label, boil_min, ibu, added, added_at_elapsed_min }.
func get_boil_additions() -> Array:
	return _boil_additions.duplicate(true)

## Whirlpool/flameout-tier additions from the same recipe (added at the
## whirlpool step — see add_whirlpool_hops below).
func get_whirlpool_hop_additions() -> Array:
	return _whirlpool_hop_additions.duplicate(true)

## Game-minutes left in the boil right now (for UI + "is it due yet" checks).
func get_boil_remaining_min() -> float:
	if not boil_active:
		return 0.0
	var elapsed_min: float = _boil_elapsed_sec * _effective_boil_time_scale()
	return maxf(0.0, _boil_target_min - elapsed_min)

## True once an addition is due (boil_min minutes or less remain) — it can
## still be added after that too, just with a small lateness penalty.
func is_boil_addition_due(addition: Dictionary) -> bool:
	return get_boil_remaining_min() <= float(addition.get("boil_min", 0))

## Picks up the recipe's one weighed hop batch (shared by every addition,
## boil and whirlpool alike — it was all weighed out together before
## brewing) the first time anything actually goes in. Returns "" on
## success, or a short reason it couldn't (e.g. hops not weighed yet).
func _consume_hop_batch_if_needed() -> String:
	if _boil_batch_consumed:
		return ""
	var wb = _get_autoload("WeighedBatches")
	var rname: String = active_recipe.get("name", "")
	var hop_count: int = 0
	if wb:
		var hop_entry = wb.hop_batches.get(rname, {})
		hop_count = hop_entry.get("count", 0) if hop_entry is Dictionary else 0
	if wb == null or hop_count <= 0:
		return "Hops aren't weighed out yet — weigh them out first!"
	_boil_hop_weigh_accuracy = wb.get_hop_accuracy(rname)
	wb.apply_hop_info(rname, active_recipe)   # hop grade + crop age → the batch
	wb.use_hop_batch(rname)
	active_recipe["hop_weigh_accuracy"] = _boil_hop_weigh_accuracy
	_boil_batch_consumed = true
	return ""

## Called when the player clicks to add one specific boil-tier addition
## (index into get_boil_additions()). Returns "" on success, or a short
## reason it couldn't — shown to the player so they know what's going on.
func try_add_boil_hops(addition_index: int) -> String:
	if not boil_active:
		return "The boil isn't running."
	if addition_index < 0 or addition_index >= _boil_additions.size():
		return "Nothing to add."
	if _boil_additions[addition_index].get("added", false):
		return "Already added."
	var err: String = _consume_hop_batch_if_needed()
	if err != "":
		return err
	var elapsed_min: float = _boil_elapsed_sec * _effective_boil_time_scale()
	_boil_additions[addition_index]["added"] = true
	_boil_additions[addition_index]["added_at_elapsed_min"] = elapsed_min
	print("[BrewhouseManager] %s added at %.0f game-min elapsed (target boil %.0f min)" % [
		_boil_additions[addition_index].get("label", "Hops"), elapsed_min, _boil_target_min])
	return ""

## Called at the whirlpool step to add one whirlpool/flameout-tier
## addition (index into get_whirlpool_hop_additions()). No bitterness
## effect either way (real flameout/whirlpool hops barely bitter the beer
## at all) — but skipping it means that addition's character never makes
## it into the beer at all. Returns "" on success or a short reason it
## couldn't.
func add_whirlpool_hops(addition_index: int) -> String:
	if addition_index < 0 or addition_index >= _whirlpool_hop_additions.size():
		return "Nothing to add."
	if _whirlpool_hop_additions[addition_index].get("added", false):
		return "Already added."
	var err: String = _consume_hop_batch_if_needed()
	if err != "":
		return err
	_whirlpool_hop_additions[addition_index]["added"] = true
	print("[BrewhouseManager] %s added at whirlpool" % _whirlpool_hop_additions[addition_index].get("label", "Whirlpool hops"))
	return ""

## Returns boil progress 0.0-1.0 (for the HUD / action label).
func get_boil_progress() -> float:
	if not boil_active:
		return 0.0
	var boil_game_min = _boil_elapsed_sec * _effective_boil_time_scale()
	return clampf(boil_game_min / _boil_target_min, 0.0, 1.0)

## Applies the boil's real consequences once the real timer finishes. Longer
## boils (up toward 90 min) come out darker, more bitter, and higher gravity
## than a standard 60-min boil — compared against a 60-min baseline, since
## that's what the recipe's target numbers were designed around.
func _finalize_boil() -> void:
	var actual_min: float = _boil_target_min
	var baseline_min: float = 60.0
	var extra_min: float = maxf(0.0, actual_min - baseline_min)

	# ── Bitterness, per addition ──
	# Each boil-tier addition is "due" when the boil has this many minutes
	# left to run (a 15-min addition is due with 15 min left, not at the
	# very start). A small grace window (2 game-min) past its due moment
	# costs nothing — that's normal kettle-management time, same as a real
	# brewer walking over with the next addition. Later than that, the
	# addition steeps for less time than the recipe called for, so it's a
	# bit less bitter — floored so a late add is never crushed to nothing,
	# just noticeably weaker. This is compared against THAT ADDITION'S OWN
	# designed steep time (not a fixed 60 min), so a perfectly-timed add
	# always reproduces the recipe's intended IBU exactly, whatever boil
	# length the recipe was designed around.
	var grace_min: float = 2.0
	var total_ibu: float = 0.0
	var total_late_frac: float = 0.0
	var addition_count: int = maxi(_boil_additions.size(), 1)
	for addition in _boil_additions:
		var a_boil_min: float = float(addition.get("boil_min", 0))
		var a_ibu: float = float(addition.get("ibu", 0.0))
		var added_at: float = float(addition.get("added_at_elapsed_min", -1.0))
		var due_at: float = maxf(0.0, actual_min - a_boil_min)
		var lateness_min: float = 0.0
		if added_at >= 0.0:
			lateness_min = maxf(0.0, (added_at - due_at) - grace_min)
		var steep_cap: float = minf(a_boil_min, actual_min)
		var steep_min: float = clampf(a_boil_min - lateness_min, 5.0, steep_cap)
		var util_design: float = (1.0 - exp(-0.04 * a_boil_min)) / 4.15
		var util_actual: float = (1.0 - exp(-0.04 * steep_min)) / 4.15
		var ibu_mult: float = (util_actual / util_design) if util_design > 0.0 else 1.0
		total_ibu += a_ibu * ibu_mult
		total_late_frac += clampf(lateness_min / maxf(a_boil_min, 1.0), 0.0, 1.0)
	active_recipe["hop_add_lateness_frac"] = total_late_frac / float(addition_count)
	active_recipe["actual_ibu"] = total_ibu * _boil_hop_weigh_accuracy
	active_recipe["ibu"] = total_ibu * _boil_hop_weigh_accuracy

	# ── Evaporation ── Real rolling boils run roughly 6-8%/hr — used for
	# both the color concentration below and the final gravity/volume hit
	# applied in _finish_brew().
	var evap_frac: float = clampf((extra_min / 60.0) * 0.08, 0.0, 0.12)
	active_recipe["boil_evap_frac"] = evap_frac
	active_recipe["boil_actual_minutes"] = actual_min

	# ── Color (SRM) ──
	# Two effects, same as a real boil: (1) concentration — the same water
	# loss that raises gravity also concentrates whatever color the grain
	# bill gave the wort, and this is the bigger of the two; (2) a small
	# direct darkening from extra time at a boil (Maillard/caramelization),
	# which on its own is a minor effect.
	var base_srm: float = str(active_recipe.get("est_srm", "0")).to_float()
	var concentration_mult: float = 1.0 / (1.0 - evap_frac)
	var direct_darkening_mult: float = 1.0 + (extra_min / 60.0) * 0.03
	active_recipe["actual_srm"] = base_srm * concentration_mult * direct_darkening_mult

	print("[BrewhouseManager] Boil finalized: %.0f min | %d addition(s), avg %.0f%% late | IBU %.1f | SRM %.1f | evap %.1f%%" % [
		actual_min, _boil_additions.size(), active_recipe["hop_add_lateness_frac"] * 100.0,
		active_recipe["ibu"], active_recipe["actual_srm"], evap_frac * 100.0])

# ─── Prerequisite Checking ───────────────────────────────────────────────
## Returns "" if the prerequisite for the given step is met,
## or a human-readable reason string if it's blocked.
func check_prereq(step: int) -> String:
	match step:
		BrewStep.TRANSFER_MALT:
			# Mash tun must not contain spent grain from a previous brew
			if grain_out_pending:
				if grain_out_days_waiting > 0:
					return "Mash tun has old spent grain (%d day(s)) — grain out first!" % grain_out_days_waiting
				return "Mash tun has spent grain — need to grain out first!"
			if not is_vessel_empty("mash_tun"):
				return "Mash tun has spent grain — clean it first"
		BrewStep.MASH_IN:
			# Grain must be in the mash tun (transfer malt must be done)
			if current_step < BrewStep.MASH_IN:
				return "Transfer malt to mash tun first"
		BrewStep.MASH_REST:
			pass  # automatic after mash-in
		BrewStep.LAUTER:
			var blocked = can_start_lauter()
			if blocked != "":
				return blocked
		BrewStep.HEAT_TO_BOIL:
			pass  # automatic after lauter wort is in the kettle
		BrewStep.BOIL:
			if Seltzer.is_seltzer(active_recipe):
				return ""      # no hops in it
			# Hops must be weighed out
			var wb = Engine.get_singleton("WeighedBatches") if Engine.has_singleton("WeighedBatches") else null
			if wb == null:
				wb = _get_autoload("WeighedBatches")
			if wb != null:
				var rname = active_recipe.get("name", "")
				var hop_entry = wb.hop_batches.get(rname, {})
				var hop_count = hop_entry.get("count", 0) if hop_entry is Dictionary else 0
				if hop_count <= 0:
					return "Hops must be weighed out before boiling"
		BrewStep.WHIRLPOOL:
			# If system has a whirlpool vessel, it must be empty
			var loadout = _get_autoload("BrewhouseLoadout")
			if loadout and loadout.vessels.get("whirlpool", false):
				if not is_vessel_empty("whirlpool"):
					return "Whirlpool vessel is occupied — empty it first"
		BrewStep.KNOCKOUT:
			# If a hose runs from the boil kettle / whirlpool to the Outside
			# Transfer Panel, the knockout routes to the Sour Warehouse coolship —
			# no clean fermentor needed.
			if _is_transfer_panel_connected():
				return ""
			# Otherwise a hose must be connected from the boil kettle to a fermentor
			var connected_fmt = get_hose_connected_fermentor()
			if connected_fmt == null:
				return _ko_hose_hint()
			# A fermentor moved today is unsettled — it can't take a knockout yet.
			var _vmm = get_node_or_null("/root/VesselMoveManager")
			if _vmm and _vmm.is_vessel_locked_today(connected_fmt):
				return "FMT #%d was moved today — let it settle. Hose to a different fermentor." % connected_fmt.tank_id
			# The connected fermentor must be clean and empty
			if connected_fmt.state != FermentorTank.FermentorState.EMPTY:
				return "FMT #%d is not empty — transfer or clean it first" % connected_fmt.tank_id
			if not connected_fmt.is_clean:
				return "FMT #%d is dirty — run CIP first" % connected_fmt.tank_id
	return ""

## Returns all prereq statuses for all steps as an Array of Strings.
## Empty string means the step is clear.
func get_all_prereqs() -> Array:
	var result: Array = []
	for step_idx in range(BrewStep.size()):
		result.append(check_prereq(step_idx))
	return result

## Returns a progress ratio (0.0 to 1.0) for the given step.
## Timed steps (mash rest, etc.) return elapsed / duration.
## Completed steps return 1.0. Future steps return 0.0.
## Player-action steps (lauter, boil, etc.) return 0.0 until complete.
func get_step_progress(step: int) -> float:
	if step < current_step:
		return 1.0  # already done
	if step > current_step:
		return 0.0  # hasn't started
	# Current step — check if it's a timed/progressing step
	match step:
		BrewStep.TRANSFER_MALT:
			return 1.0  # instant
		BrewStep.MASH_IN:
			return 0.0  # minigame controls this, no simple ratio
		BrewStep.MASH_REST:
			if MASH_REST_DURATION_SEC > 0.0:
				return clampf(_mash_rest_elapsed / MASH_REST_DURATION_SEC, 0.0, 1.0)
			return 0.0
		BrewStep.LAUTER:
			# Lauter progress = wort collected (0-100) / 100
			if _active_lauter:
				return clampf(_active_lauter.wort_collected / 100.0, 0.0, 1.0)
			if is_souring():
				return clampf(sour_hours() / SourBeer.SOUR_DAY_H, 0.01, 1.0)
			return 0.0
		BrewStep.BOIL:
			return get_boil_progress()
		_:
			return 0.0  # player-action steps — no fill until done

## Helper to find an autoload node by name.
func _get_autoload(node_name: String) -> Node:
	var root = get_tree().root if get_tree() else null
	if root == null:
		return null
	return root.get_node_or_null(node_name)

## Find a clean fermentor tank.
func _get_clean_fermentor() -> FermentorTank:
	for tank in fermentor_tanks:
		if tank.state == FermentorTank.FermentorState.EMPTY and tank.is_clean:
			return tank
	return null

## Find the fermentor that is connected to the boil kettle via a hose.
## Checks the HoseSystem for a connection from the boil kettle's output valve
## to any fermentor tank. Returns the FermentorTank node, or null if none.
## True when a ground hose links the boil kettle or whirlpool directly to an
## Outside Transfer Panel (group "transfer_panels"). Used to route knockout to
## the Sour Warehouse instead of an in-house fermentor.
func _is_transfer_panel_connected() -> bool:
	var panels = get_tree().get_nodes_in_group("transfer_panels")
	if panels.is_empty():
		return false
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var so = hose.get("source_owner")
		var to = hose.get("target_owner")
		var panel_end = (so in panels) or (to in panels)
		if not panel_end:
			continue
		var other = to if (so in panels) else so
		if other is Vessel and "vessel_key" in other and other.vessel_key in ["boil_kettle", "whirlpool"]:
			return true
	return false

func get_hose_connected_fermentor() -> FermentorTank:
	# Find ALL fermentors reachable from the boil kettle through any connection
	# method (direct hose, HoseSystem ports, or through parts). Ignores valve
	# states — the prereq just checks physical connectivity. The KO minigame
	# handles valve control.
	var boil_kettle = _find_vessel_node("boil_kettle")
	if boil_kettle == null:
		return null

	var reachable_fmts: Array = _find_all_reachable_fermentors(boil_kettle)

	if reachable_fmts.is_empty():
		print("[BrewhouseManager] get_hose_connected_fermentor: no FMTs reachable from BK")
		return null

	var _vmm = get_node_or_null("/root/VesselMoveManager")

	# Return the first empty + clean FMT that wasn't moved today (best KO candidate).
	# A tank moved today is "unsettled" — skip it so the knockout finds another.
	for fmt in reachable_fmts:
		if _vmm and _vmm.is_vessel_locked_today(fmt):
			continue
		if fmt.state == FermentorTank.FermentorState.EMPTY and fmt.is_clean:
			print("[BrewhouseManager] get_hose_connected_fermentor: found FMT #%d (empty+clean)" % fmt.tank_id)
			return fmt

	# If no empty+clean, return the first one (prereq will show the right error).
	# Prefer a non-moved tank so the prereq reports the real blocker, not the move.
	for fmt in reachable_fmts:
		if not (_vmm and _vmm.is_vessel_locked_today(fmt)):
			print("[BrewhouseManager] get_hose_connected_fermentor: found FMT #%d (not empty/clean)" % fmt.tank_id)
			return fmt
	print("[BrewhouseManager] get_hose_connected_fermentor: only moved-today FMTs reachable")
	return reachable_fmts[0]

## Why no fermentor is reachable for knockout — so the player knows what to fix
## instead of a generic "connect a hose" when a hose IS there.
func _ko_hose_hint() -> String:
	if bool(active_recipe.get("coolship", false)):
		return "This one's for the coolship: run the kettle hose to the Outside Transfer Panel (or to a fermentor, if you've changed your mind)"
	_write_ko_debug()
	var bk = _find_vessel_node("boil_kettle")
	if bk == null:
		return "Connect a hose from the boil kettle outlet to a fermentor first"
	# Still dragging a hose that started at the kettle?
	var scene = get_tree().current_scene
	if scene:
		for c in scene.get_children():
			if c is HoseDrag and c._is_dragging and c.source_owner == bk:
				return "Finish attaching the hose — walk to the part or fermentor and press Attach"
	var hosed_to_parts := false
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var src = hose.get("source_owner")
		var tgt = hose.get("target_owner")
		var other = tgt if src == bk else (src if tgt == bk else null)
		if other is ConnectablePart:
			hosed_to_parts = true
	if hosed_to_parts:
		return "The kettle hose reaches your parts, but they don't connect to a fermentor — attach the parts to a fermentor's valve"
	return "Connect a hose from the boil kettle outlet to a fermentor first"


## Diagnostic: when Knock Out is refused, write what the plumbing actually looks
## like to user://ko_debug.txt (every hose end, every part + its links, the
## kettle's outlet) — so a refused KO can be diagnosed from the player's game.
var _ko_debug_last: String = ""

func _write_ko_debug() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var scene := tree.current_scene
	var L: Array = []
	var bk = _find_vessel_node("boil_kettle")
	L.append("KO refused — %s" % Time.get_datetime_string_from_system())
	L.append("step=%d brewing=%s" % [current_step, str(is_brewing)])
	if bk:
		var ov = bk.get_node_or_null("OutputValve")
		L.append("kettle: %s  OutputValve=%s port_connected=%s" % [str(scene.get_path_to(bk)),
			str(ov != null), str(ov.port_connected) if ov else "-"])
		var vnames: Array = []
		for c in bk.get_children():
			if c is TankValve:
				vnames.append("%s(%s, hose=%s)" % [c.name, c.valve_id, str(c.port_connected)])
		L.append("kettle valves: %s" % str(vnames))
	else:
		L.append("kettle: NOT FOUND")
	var _desc := func(n) -> String:
		if n == null or not is_instance_valid(n):
			return "null"
		var k: String = str(n.get("part_key")) if n.get("part_key") != null else (str(n.get("vessel_key")) if n.get("vessel_key") != null else "")
		return "%s[%s%s]" % [str(n.name), n.get_class(), (" " + k) if k != "" else ""]
	L.append("-- ground hoses (%d)" % tree.get_nodes_in_group("ground_hoses").size())
	for h in tree.get_nodes_in_group("ground_hoses"):
		if is_instance_valid(h):
			L.append("  %s via %s  →  %s via %s" % [_desc.call(h.get("source_owner")), _desc.call(h.get("source_valve")),
				_desc.call(h.get("target_owner")), _desc.call(h.get("target_valve"))])
	var drags: Array = []
	for c in scene.get_children():
		if c is HoseDrag and c._is_dragging:
			drags.append(_desc.call(c.source_owner))
	L.append("-- hoses still being dragged: %s" % str(drags))
	var hs = null
	var hsn := tree.get_nodes_in_group("hose_system")
	if not hsn.is_empty():
		hs = hsn[0]
	L.append("-- parts (%d)" % tree.get_nodes_in_group("connectable_parts").size())
	for p in tree.get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart):
			continue
		var links: Array = []
		for i in range(p.ports.size()):
			var c = p.ports[i].get("connected_to_part")
			links.append("%d:%s%s" % [i, _desc.call(c) if c else "-", " (used)" if p.ports[i].get("is_occupied", false) else ""])
		var tl: Array = []
		if hs:
			for pi in hs.get_ports_for_owner(p):
				if pi.is_occupied and hs.ports.has(pi.connected_to):
					var o = hs.ports[pi.connected_to].owner_node
					if not (o is ConnectablePart):
						tl.append("%s→%s.%s" % [pi.valve_id, _desc.call(o), hs.ports[pi.connected_to].valve_id])
		L.append("  #%d %s at %s  ports %s  tanks %s  attached_to=%s" % [p.part_id, p.part_key,
			str(p.global_position.round()), str(links), str(tl),
			_desc.call(p.get_meta("attached_to")) if p.has_meta("attached_to") else "-"])
	if hs and bk:
		var kp: Array = []
		for owner in [bk] + bk.get_children():
			for pi in hs.get_ports_for_owner(owner):
				kp.append("%s %s used=%s → %s" % [_desc.call(owner), pi.valve_id, str(pi.is_occupied),
					_desc.call(hs.ports[pi.connected_to].owner_node) if hs.ports.has(pi.connected_to) else "-"])
		L.append("-- hose-system ports on the kettle: %s" % str(kp))
	var txt := "\n".join(L)
	if txt.substr(txt.find("\n")) == _ko_debug_last:
		return   # nothing changed since the last write
	_ko_debug_last = txt.substr(txt.find("\n"))
	var f := FileAccess.open("user://ko_debug.txt", FileAccess.WRITE)
	if f:
		f.store_string(txt + "\n")
		f.close()


## A node on the plumbing network that IS (or belongs to) a fermentor: the tank
## itself, or one of its valves (3D Plumbing joins parts to the tank's valve).
func _as_fermentor(n) -> FermentorTank:
	if n is FermentorTank:
		return n
	if n is TankValve and n.get_parent() is FermentorTank:
		return n.get_parent()
	return null


## Find ALL FermentorTanks reachable from a vessel, through any connection method.
## Uses a unified BFS that walks through HoseSystem ports, ground hoses, and
## ConnectablePart port references. Ignores valve open/close state.
func _find_all_reachable_fermentors(vessel: Node) -> Array:
	var found_fmts: Array = []  # Array of FermentorTank

	# Collect all connection info we'll need
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	var hs: Node = null
	var hs_nodes = get_tree().get_nodes_in_group("hose_system")
	if not hs_nodes.is_empty():
		hs = hs_nodes[0]

	# ── Gather every node directly connected to the vessel ──
	var seed_nodes: Array = []  # Mix of ConnectablePart and FermentorTank

	# (A) Ground hoses from/to the vessel — resolves through swing panels transparently
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		var src = hose.get("source_owner")
		var tgt = hose.get("target_owner")
		if src == vessel and tgt != null:
			var tv = hose.get("target_valve")
			var resolved = SwingPanel.resolve_endpoint(tgt, tv.valve_id if tv != null else "")
			if _as_fermentor(resolved) != null: resolved = _as_fermentor(resolved)
			if resolved not in seed_nodes:
				seed_nodes.append(resolved)
		elif tgt == vessel and src != null:
			var sv = hose.get("source_valve")
			var resolved = SwingPanel.resolve_endpoint(src, sv.valve_id if sv != null else "")
			if _as_fermentor(resolved) != null: resolved = _as_fermentor(resolved)
			if resolved not in seed_nodes:
				seed_nodes.append(resolved)

	# (B) HoseSystem ports owned by the vessel
	if hs:
		var vessel_ports = hs.get_ports_for_owner(vessel)
		for port_info in vessel_ports:
			if not port_info.is_occupied:
				continue
			var other_port_id = port_info.connected_to
			if hs.ports.has(other_port_id):
				var other_owner = hs.ports[other_port_id].owner_node
				if _as_fermentor(other_owner) != null: other_owner = _as_fermentor(other_owner)
				if other_owner != null and other_owner not in seed_nodes:
					seed_nodes.append(other_owner)

	# (C) Also check for the vessel's TankValve children — they may own HoseSystem ports
	for child in vessel.get_children():
		if child is TankValve and hs:
			var valve_ports = hs.get_ports_for_owner(child)
			for port_info in valve_ports:
				if not port_info.is_occupied:
					continue
				var other_port_id = port_info.connected_to
				if hs.ports.has(other_port_id):
					var other_owner = hs.ports[other_port_id].owner_node
					if _as_fermentor(other_owner) != null: other_owner = _as_fermentor(other_owner)
					if other_owner != null and other_owner not in seed_nodes:
						seed_nodes.append(other_owner)

	# (D) ConnectableParts that reference this vessel via port data or meta
	var all_scene_parts = get_tree().get_nodes_in_group("connectable_parts")
	for part in all_scene_parts:
		if not is_instance_valid(part) or not (part is ConnectablePart):
			continue
		if part in seed_nodes:
			continue
		var dominated := false
		for port_data in part.ports:
			var connected = port_data.get("connected_to_part")
			if _as_fermentor(connected) != null: connected = _as_fermentor(connected)
			if connected == vessel:
				dominated = true
				break
		if not dominated and part.has_meta("attached_to") and part.get_meta("attached_to") == vessel:
			dominated = true
		if dominated:
			seed_nodes.append(part)

	print("[BrewhouseManager] _find_all_reachable_fermentors: %d seed nodes from vessel" % seed_nodes.size())

	# Check if any seed is already a FermentorTank
	for seed_node in seed_nodes:
		if seed_node is FermentorTank and seed_node not in found_fmts:
			found_fmts.append(seed_node)

	# ── BFS through ConnectableParts to find FermentorTanks ──
	var visited: Dictionary = {}
	var queue: Array = []
	for seed_node in seed_nodes:
		if seed_node is ConnectablePart:
			queue.append(seed_node)
			visited[seed_node.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()

		# Check ALL ways this part might connect to a FermentorTank:

		# (1) Port references on the part itself
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if _as_fermentor(connected) != null: connected = _as_fermentor(connected)
			if connected is FermentorTank and connected not in found_fmts:
				found_fmts.append(connected)

		# (2) Ground hoses from/to this part — resolves through swing panels
		for hose in ground_hoses:
			if not is_instance_valid(hose):
				continue
			var src = hose.get("source_owner")
			var tgt = hose.get("target_owner")
			if src == current:
				var tv = hose.get("target_valve")
				var resolved = SwingPanel.resolve_endpoint(tgt, tv.valve_id if tv != null else "") if tgt != null else tgt
				if _as_fermentor(resolved) != null: resolved = _as_fermentor(resolved)
				if resolved is FermentorTank and resolved not in found_fmts:
					found_fmts.append(resolved)
				elif resolved is ConnectablePart and not visited.has(resolved.get_instance_id()):
					visited[resolved.get_instance_id()] = true
					queue.append(resolved)
			elif tgt == current:
				var sv = hose.get("source_valve")
				var resolved = SwingPanel.resolve_endpoint(src, sv.valve_id if sv != null else "") if src != null else src
				if _as_fermentor(resolved) != null: resolved = _as_fermentor(resolved)
				if resolved is FermentorTank and resolved not in found_fmts:
					found_fmts.append(resolved)
				elif resolved is ConnectablePart and not visited.has(resolved.get_instance_id()):
					visited[resolved.get_instance_id()] = true
					queue.append(resolved)

		# (3) HoseSystem ports owned by this part
		if hs:
			var part_ports = hs.get_ports_for_owner(current)
			for port_info in part_ports:
				if not port_info.is_occupied:
					continue
				var other_port_id = port_info.connected_to
				if not hs.ports.has(other_port_id):
					continue
				var other_owner = hs.ports[other_port_id].owner_node
				if _as_fermentor(other_owner) != null: other_owner = _as_fermentor(other_owner)
				if other_owner is FermentorTank and other_owner not in found_fmts:
					found_fmts.append(other_owner)
				elif other_owner is ConnectablePart and not visited.has(other_owner.get_instance_id()):
					visited[other_owner.get_instance_id()] = true
					queue.append(other_owner)

		# (4) ConnectablePart port connections (BFS to neighbors)
		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if _as_fermentor(connected) != null: connected = _as_fermentor(connected)
			if connected == null or not is_instance_valid(connected):
				continue
			if connected is ConnectablePart and not visited.has(connected.get_instance_id()):
				visited[connected.get_instance_id()] = true
				queue.append(connected)

	if not found_fmts.is_empty():
		var ids = []
		for fmt in found_fmts:
			ids.append(fmt.tank_id)
		print("[BrewhouseManager] _find_all_reachable_fermentors: found FMTs %s" % str(ids))

	return found_fmts

## Spawn the Brew Day HUD (progress bar at the top of the screen).
## Called from start_brew(). Lives on the BrewhouseManager so it doesn't
## depend on any UI menu that might get freed.
var _hud: BrewDayHud = null

func _spawn_hud() -> void:
	# One HUD per manager — concurrent brews on different rigs each show their own
	# progress bar, stacked vertically so they don't overlap.
	if _hud != null and is_instance_valid(_hud):
		return
	var slot := get_tree().get_nodes_in_group("brew_day_hud").size()
	var hud := BrewDayHud.new()
	hud.name = "BrewDayHud"
	hud.add_to_group("brew_day_hud")
	hud.offset.y = float(slot) * float(BrewDayHud.HUD_HEIGHT)   # stack below existing HUDs
	get_tree().current_scene.add_child(hud)
	hud.bind_to_manager(self)
	_hud = hud
	print("[BrewhouseManager] Brew Day HUD spawned (slot %d)" % slot)

## Auto-advance through brew steps that don't have gameplay yet.
## These will be replaced with real minigames/interactions later.
func _auto_advance_placeholder_steps() -> void:
	# HEAT_TO_BOIL → BOIL → WHIRLPOOL → KNOCKOUT
	# Each of these will eventually be its own phase with gameplay.
	# For now, advance through them so the brew can finish.
	# WHIRLPOOL removed — now has its own minigame
	# KNOCKOUT removed — launched from vessel_interaction after whirlpool
	var placeholder_steps: Array = [
		BrewStep.HEAT_TO_BOIL,
		BrewStep.BOIL,
	]
	for step in placeholder_steps:
		if current_step == step:
			var prereq = check_prereq(step)
			if prereq != "":
				print("[BrewhouseManager] Step %s blocked: %s" % [BrewStep.keys()[step], prereq])
				return  # Stop auto-advancing — blocked by prerequisite
			print("[BrewhouseManager] Auto-advancing placeholder step: %s" % BrewStep.keys()[step])
			complete_step()

## The fermentor that received the last knock-out — used to place the knock-out
## floor spill under the correct FV.
var last_knockout_fermentor: Node = null

## Set by an in-world knockout: the fermentor the open valve path actually
## filled. _finish_brew uses it (then clears it) instead of guessing from hoses.
var ko_target_override: Node = null

## `auto_tank`: set only by an auto-brew (start_auto_brew) — that brew was
## never hose-routed at all, so this skips the hose lookup and the Sour
## Warehouse transfer-panel path entirely and just uses the tank picked at
## start_auto_brew() time. Every player-run brew passes null here and this
## behaves exactly as before.
func _finish_brew(auto_tank: FermentorTank = null) -> void:
	# Knockout cooling water comes out of the cold liquor tank (WaterState).
	var ws_ko = get_node_or_null("/root/WaterState")
	if ws_ko:
		ws_ko.draw_for_knockout(float(active_recipe.get("water_bbl", 0.0)))
	# If a hose runs from the boil kettle / whirlpool to the Outside Transfer
	# Panel, this knockout is bound for the Sour Warehouse coolship instead of an
	# in-house fermentor.
	var st = _get_autoload("SourTransfer")
	var armed: bool = auto_tank == null and _is_transfer_panel_connected()

	var tank = auto_tank
	if tank == null and not armed:
		# In-world KO told us which tank the open path filled; else find the
		# fermentor connected via hose to the boil kettle.
		if ko_target_override != null and is_instance_valid(ko_target_override) and ko_target_override is FermentorTank:
			tank = ko_target_override
		else:
			tank = get_hose_connected_fermentor()
		ko_target_override = null
		# Fallback to any empty fermentor if no hose connection (shouldn't happen
		# since prereq check requires it, but just in case)
		if tank == null and not fermentor_tanks.is_empty():
			tank = _get_empty_fermentor()
	if tank or armed:
		# Pass thickness data into the recipe for fermentation tracking
		active_recipe["actual_thickness"] = actual_thickness
		active_recipe["thickness_drifted"] = thickness_drifted
		active_recipe["had_stuck_mash"] = had_stuck_mash

		# ── Parse recipe estimates into proper float keys for fermentation ──
		# est_abv is a label string like "5.20 %" — strip the " %" and convert
		var abv_str: String = str(active_recipe.get("est_abv", "0"))
		abv_str = abv_str.replace("%", "").strip_edges()
		active_recipe["abv"] = abv_str.to_float()

		# IBU — use actual_ibu if set by the boil step (adjusted for hop weighing
		# accuracy and the actual boil length), otherwise fall back to the
		# recipe target
		if not active_recipe.has("actual_ibu"):
			active_recipe["ibu"] = float(active_recipe.get("target_ibu", 0))
		# else: "ibu" was already set by _finalize_boil() when the real boil finished

		# est_srm is a label string like "8.2" — convert to float. If the real
		# boil ran long enough to darken it further, actual_srm (set by
		# _finalize_boil()) takes over instead.
		if active_recipe.has("actual_srm"):
			active_recipe["srm"] = active_recipe["actual_srm"]
		else:
			active_recipe["srm"] = str(active_recipe.get("est_srm", "0")).to_float()

		# bbl volume — recipe stores "est_volume" as a string like "4.5 BBL"
		# This is the actual beer output, NOT the full brewhouse capacity
		if not active_recipe.has("bbl"):
			var vol_str: String = str(active_recipe.get("est_volume", ""))
			vol_str = vol_str.replace("BBL", "").replace("bbl", "").strip_edges()
			if vol_str.is_valid_float():
				active_recipe["bbl"] = vol_str.to_float()
			else:
				active_recipe["bbl"] = float(active_recipe.get("brewhouse_size", 5.0))
		# Starter / default recipes charge enough water that typical losses
		# still leave the KO floor (≥ 4.5 BBL on the 5 BBL rig).
		var _is_default_recipe: bool = bool(active_recipe.get("starter_brand", false)) \
				or float(active_recipe.get("target_ko_bbl", 0.0)) > 0.0
		if _is_default_recipe:
			var _water_need: float = DefaultRecipes.water_bbl_for_ko(size_bbl)
			if float(active_recipe.get("water_bbl", 0.0)) < _water_need:
				active_recipe["water_bbl"] = _water_need
			if float(active_recipe.get("bbl", 0.0)) < _water_need:
				active_recipe["bbl"] = maxf(float(active_recipe.get("bbl", 0.0)), _water_need)

		# ── Lauter retention loss: wort absorbed by the spent grain bed / left
		# behind in the lauter tun. Real brewing rule of thumb is roughly 0.08
		# gal retained per lb of grain. BrewLautering Efficiency skill tree:
		# less wort left behind.
		if grain_weight_lbs > 0.0 and active_recipe.has("bbl"):
			var _lauter_loss_gal: float = grain_weight_lbs * 0.08
			var _laut_eff_pct: float = _skill_percent("BrewLautering", "EFFICIENCY")
			if _laut_eff_pct > 0.0:
				_lauter_loss_gal *= (1.0 - _laut_eff_pct / 100.0)
			if _lauter_loss_gal > 0.05:
				active_recipe["bbl"] = maxf(0.1, float(active_recipe["bbl"]) - _lauter_loss_gal / 31.0)
				print("[BrewhouseManager] Lauter retention loss: %.1f gal (%.0f lbs grain) → %.2f BBL" % [
					_lauter_loss_gal, grain_weight_lbs, float(active_recipe["bbl"])])

		# ── Boil evaporation: a longer real boil (see BOIL step) boils off more
		# water, concentrating what's left — slightly less final volume, but a
		# stronger beer. Sugar/extract doesn't go anywhere, so the same points
		# packed into less water means higher gravity → higher ABV.
		var _evap_frac: float = float(active_recipe.get("boil_evap_frac", 0.0))
		if _evap_frac > 0.0 and active_recipe.has("bbl"):
			var _pre_evap_bbl: float = active_recipe["bbl"]
			active_recipe["bbl"] = _pre_evap_bbl * (1.0 - _evap_frac)
			var _gravity_mult: float = 1.0 / (1.0 - _evap_frac)
			active_recipe["abv"] = float(active_recipe.get("abv", 0.0)) * _gravity_mult
			print("[BrewhouseManager] Boil evaporation: -%.1f%% volume, gravity x%.3f (%.2f → %.2f BBL)" % [
				_evap_frac * 100.0, _gravity_mult, _pre_evap_bbl, float(active_recipe["bbl"])])

		# ── Apply whirlpool cone yield to volume ──
		# Tight cone = ~98% yield, loose cone = ~88% yield
		var wp_yield: float = active_recipe.get("whirlpool_yield_percent", 0.95)
		if active_recipe.has("bbl"):
			var pre_wp_bbl: float = active_recipe["bbl"]
			active_recipe["bbl"] = pre_wp_bbl * wp_yield
			print("[BrewhouseManager] Whirlpool yield: %.1f%% (%.2f → %.2f BBL)" % [
				wp_yield * 100.0, pre_wp_bbl, active_recipe["bbl"]])

		# ── Wort reserved for yeast propagation (chosen at knockout) ──
		# The player set some wort aside for the yeast lab; take it out of the
		# fermentor volume now the batch size is final, and bank it in the reserve.
		var _wort_reserved: float = float(active_recipe.get("wort_reserved_gal", 0.0))
		if _wort_reserved > 0.0 and active_recipe.has("bbl"):
			var _avail_gal: float = float(active_recipe["bbl"]) * 31.0
			_wort_reserved = clampf(_wort_reserved, 0.0, maxf(_avail_gal - 3.0, 0.0))
			active_recipe["bbl"] = maxf(0.1, float(active_recipe["bbl"]) - _wort_reserved / 31.0)
			var _yp = get_node_or_null("/root/YeastPropagation")
			if _yp and _yp.has_method("add_wort_reserve"):
				_yp.add_wort_reserve(_wort_reserved)
			var _gm = get_node_or_null("/root/GameManager")
			if _gm and _gm.has_method("show_toast"):
				_gm.show_toast("Set aside %d gal of wort — now in the QA lab." % int(round(_wort_reserved)), 4.0)
			print("[BrewhouseManager] Reserved %.0f gal wort for yeast → %.2f BBL to FV" % [
				_wort_reserved, float(active_recipe["bbl"])])

		# ── Dead-leg loss: wort left in header pipe that didn't lead to the FV. ──
		# BrewKnockout Efficiency skill tree: less wort lost in transfer (a
		# guaranteed % cut, every brew).
		var _dead_leg: float = float(active_recipe.get("ko_dead_leg_gal", 0.0))
		var _ko_eff_pct: float = _skill_percent("BrewKnockout", "EFFICIENCY")
		if _ko_eff_pct > 0.0:
			_dead_leg *= (1.0 - _ko_eff_pct / 100.0)
		# BrewKnockout Quantity skill tree: chance to save the REST of the
		# dead-leg loss too. You can't knock out more beer than you actually
		# made, so "bonus wort" here means the same thing as Efficiency does —
		# less wasted — just as an occasional bigger save instead of a small
		# guaranteed one.
		var _ko_qty_pct: float = _skill_percent("BrewKnockout", "QUANTITY")
		if _dead_leg > 0.05 and _ko_qty_pct > 0.0 and randf() < _ko_qty_pct / 100.0:
			print("[BrewhouseManager] BrewKnockout Quantity proc: saved the rest of the dead-leg loss (%.1f gal)" % _dead_leg)
			_dead_leg = 0.0
		if _dead_leg > 0.05 and active_recipe.has("bbl"):
			active_recipe["bbl"] = maxf(0.1, float(active_recipe["bbl"]) - _dead_leg / 31.0)
			print("[BrewhouseManager] Dead-leg loss %.1f gal → %.2f BBL to FV" % [
				_dead_leg, float(active_recipe["bbl"])])

		# ── Wort the in-world KO sent down the drain / into a second FV ──
		# (KnockoutMinigame._account_losses). The toast told the player it was
		# lost — so it isn't in this batch either.
		var _ko_lost: float = float(active_recipe.get("ko_lost_gal", 0.0))
		if _ko_lost > 0.05 and active_recipe.has("bbl"):
			active_recipe["bbl"] = maxf(0.1, float(active_recipe["bbl"]) - _ko_lost / 31.0)
			print("[BrewhouseManager] KO drain/split loss %.1f gal → %.2f BBL to FV" % [
				_ko_lost, float(active_recipe["bbl"])])

		# ── Skill tree bonus volume: each of these Brew* trees' Quantity branch
		# has a small chance to add a splash of bonus wort/fermentables to the
		# batch. BrewKnockout is handled above instead — it saves loss rather
		# than adding volume from nowhere, since you can't knock out more beer
		# than you actually brewed. ──
		# Starter / default recipes keep at least the calibrated KO volume.
		var _ko_floor: float = float(active_recipe.get("target_ko_bbl", 0.0))
		if _ko_floor <= 0.0 and bool(active_recipe.get("starter_brand", false)):
			_ko_floor = DefaultRecipes.min_ko_bbl(size_bbl)
		if _ko_floor > 0.0 and active_recipe.has("bbl") and float(active_recipe["bbl"]) < _ko_floor:
			active_recipe["bbl"] = _ko_floor

		var _base_bbl_for_bonus: float = float(active_recipe.get("bbl", 0.0))
		for _qty_tree in ["BrewMilling", "BrewMash", "BrewLautering", "BrewBoil", "BrewWhirlpool"]:
			var _bonus_bbl: float = _roll_quantity_bbl(_qty_tree, _base_bbl_for_bonus)
			if _bonus_bbl > 0.0:
				active_recipe["bbl"] = float(active_recipe.get("bbl", 0.0)) + _bonus_bbl
				print("[BrewhouseManager] %s Quantity bonus: +%.2f BBL" % [_qty_tree, _bonus_bbl])

		# Wrong yeast for the style → the beer score. Staff brews never see the yeast menu,
		# and brews saved before 12-28 have it under another name.
		active_recipe["yeast_substitution_penalty"] = YeastDatabase.brew_penalty(active_recipe)

		# ── Compute True to Brand score from brew-day mini-game results ──
		# (An auto-brew already rolled this at start_auto_brew() time, since
		# there's no minigame input here to compute it from.)
		if not active_recipe.has("true_to_brand"):
			active_recipe["true_to_brand"] = _compute_true_to_brand()

		# ── Calculate total_hop_oz from recipe hop data ──
		# Boil hop weights are stored as strings like "0.56 lbs" in hop_additions rows.
		# Dry hops are stored as { "lbs": float } in dry_hops array.
		# Convert everything to oz (×16) so fermentor_tank can calculate lb/bbl.
		var _boil_hop_oz: float = 0.0
		var _dry_hop_oz: float = 0.0
		for addition in active_recipe.get("hop_additions", []):
			for row in addition.get("rows", []):
				var wt_str: String = str(row.get("weight", "0"))
				# Parse weight string — could be "0.56 lbs" or legacy "9.0 oz"
				if "lbs" in wt_str or "lb" in wt_str:
					var val_str = wt_str.replace("lbs", "").replace("lb", "").strip_edges()
					_boil_hop_oz += val_str.to_float() * 16.0
				elif "oz" in wt_str:
					var val_str = wt_str.replace("oz", "").strip_edges()
					_boil_hop_oz += val_str.to_float()
				else:
					_boil_hop_oz += wt_str.to_float() * 16.0  # assume lbs if no unit
		for dh in active_recipe.get("dry_hops", []):
			_dry_hop_oz += float(dh.get("lbs", 0.0)) * 16.0
		# CO₂ extract weighed for bittering this brew is near-massless in the kettle —
		# remove that much pellet weight from the hop load so the yield reflects the
		# lighter hop bill (extract = no leaf/trub → better yield).
		var _extract_bit_oz: float = 0.0
		var _wb = get_node_or_null("/root/WeighedBatches")
		if _wb and _wb.has_method("get_extract_bittering_oz"):
			_extract_bit_oz = float(_wb.get_extract_bittering_oz(str(active_recipe.get("name", ""))))
		_boil_hop_oz = maxf(0.0, _boil_hop_oz - _extract_bit_oz)
		# BrewBoil Efficiency skill tree: less hops used for the same bittering
		# — you weighed what you weighed, but a skilled boil gets full
		# character out of less of it, so less of it counts toward the hop
		# load downstream (flavor/aroma extraction stays the same).
		var _boil_eff_pct: float = _skill_percent("BrewBoil", "EFFICIENCY")
		if _boil_eff_pct > 0.0:
			_boil_hop_oz *= (1.0 - _boil_eff_pct / 100.0)
		active_recipe["total_hop_oz"] = _boil_hop_oz + _dry_hop_oz
		active_recipe["dry_hop_oz"] = _dry_hop_oz
		print("[BrewhouseManager] Hop totals: boil=%.1f oz, dry=%.1f oz, total=%.1f oz" % [
			_boil_hop_oz, _dry_hop_oz, _boil_hop_oz + _dry_hop_oz])

		# Report real brew-day volume + execution quality to LearningSystem —
		# this is what drives the player's Brewing skill/Level (see
		# LearningSystem.add_bbl_practice and BBL_LEVELS).
		var _ls = get_node_or_null("/root/LearningSystem")
		if _ls:
			var _practice_owner: String = active_recipe.get("auto_employee_id", "")
			if _practice_owner == "":
				_practice_owner = _ls.PLAYER
			_ls.add_bbl_practice("brewing", float(active_recipe.get("bbl", 0.0)),
				_practice_owner, clampf(float(active_recipe.get("true_to_brand", 100.0)) / 100.0, 0.0, 1.0))

		if armed and st:
			# Divert the finished batch to the sour program (cross-scene handoff). It's a brew like
			# any other, so it goes in the log and you get to know the brand.
			var _bl = get_node_or_null("/root/BrewLog")
			if _bl:
				var _entry: Dictionary = _bl.register_brew(active_recipe)
				_entry.merge({"status": "Souring", "fermentation_phase": "Souring", "current_vessel": "Sour Warehouse", "current_abv": SourFinish.recipe_abv(active_recipe),
					"water": str(active_recipe.get("water", "city")), "water_ppm": float(active_recipe.get("water_ppm", -1.0)), "water_read": bool(active_recipe.get("water_read", false))}, true)
				active_recipe["brew_id"] = _entry["brew_id"]
				active_recipe["brand_brews"] = _entry["brand_brews"]
			st.receive_batch(active_recipe.duplicate(true))
			last_knockout_fermentor = null
			print("[BrewhouseManager] Knockout routed to Sour Warehouse via transfer panel")
		elif tank:
			# Never soured → an ordinary beer pH. (Staff brews stay unmeasured: SourBeer.acid_adj.)
			if auto_tank == null and not active_recipe.has("beer_ph"):
				active_recipe["beer_ph"] = SourBeer.CLEAN_BEER_PH
			tank.start_fermentation(active_recipe)
			last_knockout_fermentor = tank   # so the knock-out spill lands under this FV
			print("[BrewhouseManager] Beer transferred to FMT #%d via hose" % tank.tank_id)
	print("[BrewhouseManager] Brew complete: %s" % active_recipe.get("name", "Unknown"))
	var finished_recipe = active_recipe.duplicate()
	is_brewing    = false
	active_recipe = {}
	current_step  = -1
	# Reset thickness and lauter state
	chosen_thickness = MashCalculator.MashThickness.STANDARD
	actual_thickness = MashCalculator.MashThickness.STANDARD
	actual_water_ratio = 2.6
	grain_weight_lbs = 0.0
	water_delivered_lbs = 0.0
	thickness_drifted = false
	had_stuck_mash = false
	lauter_quality = 1.0
	lauter_clarity = 1.0
	lauter_time_penalty_min = 0
	_mash_rest_elapsed = 0.0
	_mash_rest_active = false
	sour_start_gm = -1.0
	_show_souring()
	# Reset mini-game accuracy for next brew
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("reset_brew_accuracy"):
		gm.reset_brew_accuracy()
	# Clear all vessel tracking data (but NOT the actual vessel visuals —
	# spent grain stays in the mash tun until the player shovels it out)
	for key in vessel_contents.keys():
		# Mash tun keeps its spent grain visual until the player shovels it out
		if key == "mash_tun":
			continue
		# Clear the vessel visual + tracking data
		clear_vessel(key)
	brew_complete.emit(finished_recipe)

## Compute a 0–100 True to Brand score from brew-day mini-game results.
## Weighted: Grain 25%, Hops 25%, Lauter 20%, Knockout 20%, Mash 10%
func _compute_true_to_brand() -> float:
	var gm = get_node_or_null("/root/GameManager")

	# ── Grain accuracy (0-1 scale, 1.0 = perfect) ──
	var grain_acc: float = 1.0
	if gm and gm.has_method("get_last_grain_accuracy") and not Seltzer.is_seltzer(active_recipe):
		grain_acc = gm.get_last_grain_accuracy()
	# BrewMilling Quality skill tree: chance of a premium batch regardless
	# of how the grain weigh-in actually went.
	if _roll_quality("BrewMilling"):
		grain_acc = 1.0

	# ── Hop accuracy (0-1 scale, 1.0 = perfect) ──
	# Prefer the accuracy stored on the recipe by the boil step (from WeighedBatches),
	# then fall back to GameManager, then default to 1.0
	var hop_acc: float = active_recipe.get("hop_weigh_accuracy", -1.0)
	if hop_acc < 0.0:
		if gm and gm.has_method("get_last_hop_accuracy"):
			hop_acc = gm.get_last_hop_accuracy()
		else:
			hop_acc = 1.0
	# Small penalty if "Add Hops" was clicked late during the boil — a
	# little less bitterness/character made it in than the recipe called
	# for. Capped small on purpose (at most -15% of this factor).
	var hop_late_frac: float = active_recipe.get("hop_add_lateness_frac", 0.0)
	hop_acc *= (1.0 - hop_late_frac * 0.15)
	# BrewBoil Quality skill tree: chance of a premium batch (also forgives
	# a late hop add, same as it forgives a bad weigh-in).
	if _roll_quality("BrewBoil"):
		hop_acc = 1.0

	# ── Lauter score from quality & clarity (both 0-1, averaged) ──
	var lauter_q: float = active_recipe.get("lauter_quality", 1.0)
	var lauter_c: float = active_recipe.get("lauter_clarity", 1.0)
	var lauter_score: float = (lauter_q + lauter_c) / 2.0
	# BrewLautering Quality skill tree: chance of a premium batch.
	if _roll_quality("BrewLautering"):
		lauter_score = 1.0

	# ── Knockout temp accuracy ──
	var ko_temp: float = active_recipe.get("knockout_temp_f", 68.0)
	var target_ko: float = active_recipe.get("target_ko_temp_f", ko_temp)
	var ko_deviation: float = abs(ko_temp - target_ko)
	# Perfect = 0°F off, loses 10% per degree off, floors at 0
	var ko_score: float = clampf(1.0 - (ko_deviation * 0.1), 0.0, 1.0)
	# BrewKnockout Quality skill tree: chance of a premium batch.
	if _roll_quality("BrewKnockout"):
		ko_score = 1.0

	# ── Mash thickness penalty ──
	var mash_score: float = 1.0
	if active_recipe.get("thickness_drifted", false):
		mash_score = 0.7  # Drifted thickness costs 30%
	if active_recipe.get("had_stuck_mash", false):
		mash_score = minf(mash_score, 0.5)  # Stuck mash costs up to 50%
	# BrewMash Quality skill tree: chance of a premium batch, even overriding
	# a drifted thickness or stuck mash.
	if _roll_quality("BrewMash"):
		mash_score = 1.0

	# ── Yeast substitution penalty ──
	# If player chose a different yeast than the recipe calls for, apply
	# the same penalty used for True to Style (from BeerStyleDatabase)
	var yeast_sub_penalty: float = active_recipe.get("yeast_substitution_penalty", 0.0)
	var yeast_score: float = clampf(1.0 - yeast_sub_penalty, 0.0, 1.0)

	# ── Weighted total → 0-100 scale ──
	var ttb: float = (grain_acc * 0.20 + hop_acc * 0.20 + lauter_score * 0.20
		+ ko_score * 0.15 + mash_score * 0.10 + yeast_score * 0.15) * 100.0
	ttb = clampf(ttb, 0.0, 100.0)

	print("[BrewhouseManager] True to Brand: %.1f%% (grain=%.0f%% hop=%.0f%% lauter=%.0f%% ko=%.0f%% mash=%.0f%% yeast=%.0f%%)" % [
		ttb, grain_acc * 100, hop_acc * 100, lauter_score * 100, ko_score * 100, mash_score * 100, yeast_score * 100])
	return ttb

func _get_empty_fermentor() -> FermentorTank:
	var _vmm = get_node_or_null("/root/VesselMoveManager")
	for tank in fermentor_tanks:
		if _vmm and _vmm.is_vessel_locked_today(tank):
			continue   # moved today — unsettled, can't fill it
		if tank.state == FermentorTank.FermentorState.EMPTY:
			return tank
	return null

## Called when the grain-out minigame finishes successfully.
## Resets the grain-out tracking state.
func on_grain_out_done(result: Dictionary = {}) -> void:
	grain_out_pending = false
	grain_out_days_waiting = 0
	# Check if rakes broke during grain out
	if result.get("rakes_broken", false):
		rakes_broken = true
		print("[BrewhouseManager] Grain-out complete — RAKES BROKEN, need repair!")
	else:
		print("[BrewhouseManager] Grain-out complete — mash tun clear")

## Returns true if grain out is required before a new brew can start.
func needs_grain_out() -> bool:
	return grain_out_pending

func tick_day() -> void:
	# Track how long spent grain has been sitting in the mash tun
	if grain_out_pending:
		grain_out_days_waiting += 1
		print("[BrewhouseManager] Grain-out pending — now %d day(s) waiting" % grain_out_days_waiting)
	for tank in fermentor_tanks:
		tank.tick_day()
	for tank in bright_tanks:
		tank.tick_day()
	# Age stored yeast batches (viability decay, cone-to-cone expiry)
	var yi = get_node_or_null("/root/YeastInventory")
	if yi:
		yi.tick_day()
	# _try_auto_brew() is NOT called here: this runs before the calendar
	# advances, so "is today a brew day?" would read yesterday's plan. EndDayHud
	# calls it from _advance_offscene_day_systems(), once the new day has begun.


## Checked once each morning: if today's WeeklyPlan focus is BREW, a recipe
## is set for today, and someone's weekly focus is "brewing", that employee
## auto-brews it (see start_auto_brew()). Silently does nothing if any of
## that isn't true yet — same "planned, not enforced" philosophy as the rest
## of WeeklyPlan: miss the conditions and the day just goes unbrewed.
func _try_auto_brew() -> void:
	if is_brewing or auto_brew_active:
		return
	var wp = get_node_or_null("/root/WeeklyPlan")
	var tm = get_node_or_null("/root/TimeManager")
	var sr = get_node_or_null("/root/StaffRoster")
	if wp == null or tm == null or sr == null:
		return
	var today: int = tm.total_day_count()
	if not wp.is_brew_day(today):
		return
	var design_recipe: Dictionary = _find_recipe_by_name(wp.get_day_recipe(today))
	if design_recipe.is_empty():
		return
	var brewer_id: String = _find_auto_brewer(sr, wp)
	if brewer_id == "":
		return
	var recipe_data: Dictionary = BrewhouseMenuScript.scale_recipe_data(
		design_recipe, size_bbl, "2-roller")
	start_auto_brew(recipe_data, brewer_id)


## Looks up a saved recipe by name in RecipeLibrary. Returns {} if there's
## no library, or nothing by that name (e.g. the player deleted it after
## planning the day).
func _find_recipe_by_name(recipe_name: String) -> Dictionary:
	if recipe_name == "":
		return {}
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null:
		return {}
	for r in lib.recipes:
		if String((r as Dictionary).get("name", "")) == recipe_name:
			return r
	return {}


## The employee whose weekly focus is "brewing" this week (see
## WeeklyPlan.worker_rota) — prefers their team's lead if more than one
## qualifies, for a consistent "who gets the practice credit" pick. Returns
## "" if nobody's assigned to brew this week.
func _find_auto_brewer(sr, wp) -> String:
	var candidates: Array = []
	for e in sr.all_employees():
		var emp: Employee = e
		if wp.get_worker_focus(emp.id) == "brewing":
			candidates.append(emp)
	if candidates.is_empty():
		return ""
	for emp in candidates:
		if sr.is_lead(emp.id):
			return emp.id
	return String(candidates[0].id)
