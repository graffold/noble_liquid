# canning_run.gd
# Manages one active canning / bottling session.
# Attach to PackagingLine or keep as a plain object that PackagingLine owns.
#
# Flow:
#   1. Player connects hose from BBT → PackagingLine input valve
#   2. Player forklifts an empties pallet to the INPUT slot
#   3. Player forklifts an empty output pallet to the OUTPUT slot
#   4. Player hits "Start" in the PackagingLine menu
#   5. tick_second() runs every in-game second → cases fill up automatically
#   6. When output pallet is full → emits signal pallet_full (HUD alert)
#   7. Player (or Packaging Operator) swaps pallets
#   8. After RUNS_BEFORE_CIP runs → emits needs_cip; line pauses until CIP done
#
# Units:
#   - Cans:    24-pack cases → 100 cases per output pallet
#   - Bottles: 12-pack cases →  50 cases per output pallet
#   - Beer drawn from BBT in pints (matches BrightTank.pour_pint)
#     1 case of 24 cans (12 oz)  = 24 × 12 / 128 pints = 2.25 pints
#     1 case of 12 bottles (12 oz) = same 2.25 pints
extends RefCounted
class_name CanningRun

# ── Signals ──────────────────────────────────────────────────────────────────
signal pallet_full(line_type: String)          # output pallet hit its limit
signal empties_empty()                         # input empties pallet ran out
signal bbt_empty()                             # BBT ran dry mid-run
signal needs_cip()                             # CIP threshold reached, line paused
signal run_started()
signal run_stopped()
signal case_produced(total_cases: int)         # fires each time a case finishes
signal units_broken(count: int, oz_lost_this_case: float)  # one or more bottles/cans broke this case

# ── Line type ─────────────────────────────────────────────────────────────────
enum LineType { CAN_LINE, BOTTLER }
var line_type: int = LineType.CAN_LINE
## When true (the sour-warehouse bottler), this line runs the 12×750ml format:
## different empties/case cargo, fewer cases per pallet, more beer per case.
var is_750ml: bool = false

# ── Format accessors (one place that knows can vs 12oz-bottle vs 750ml) ────────
func expected_empties_var() -> String:
	if line_type == LineType.CAN_LINE:
		return "empty_cans_bulk"
	return "empty_bottles_750_bulk" if is_750ml else "empty_bottles_bulk"
func expected_case_var() -> String:
	if line_type == LineType.CAN_LINE:
		return "can_cases_full"
	return "bottle750_cases_full" if is_750ml else "bottle_cases_full"
func units_per_case() -> int:
	if line_type == LineType.CAN_LINE:
		return CANS_PER_CASE
	return BOTTLES_PER_CASE   # 12 either way
func pints_per_case() -> float:
	# 12 × 750ml = 9.0 L = 19.0 US pints. Cans/12oz keep the legacy value.
	return 19.0 if (line_type == LineType.BOTTLER and is_750ml) else PINTS_PER_CASE
func output_limit() -> int:
	return _output_pallet_limit()

# ── Config (set before start()) ───────────────────────────────────────────────
var out_of_order := false            # a new game starts with broken lines (LineRepair)
## The beer source this run pulls from. Any node implementing the pkg_* interface:
## a BrightTank (brewery), a Foeder, or a BarrelPallet (sour warehouse). Named
## `bbt` for backward compatibility with the brewery packaging line.
var bbt = null

## A line the player laid out themselves (LineSim); null = the ready-made machine, which makes a
## case every so often.
var sim: LineSim = null
var _told := {}       # what the player has already been told it's waiting for

# ── Beer-source accessors (uniform across BBT / foeder / barrel rack) ──────────
func _src_valid() -> bool:
	return bbt != null and is_instance_valid(bbt) and bbt.has_method("pkg_ready")
func _src_ready() -> bool:
	return _src_valid() and bbt.pkg_ready()
func _src_pints() -> float:
	return bbt.pkg_pints() if _src_valid() else 0.0
func _src_draw_pints(p: float) -> float:
	return bbt.pkg_draw_pints(p) if _src_valid() else 0.0
## Public helpers for the PackagingLine UI.
func source_pints() -> float:
	return _src_pints()
func source_display() -> String:
	return bbt.pkg_display() if (_src_valid() and bbt.has_method("pkg_display")) else "—"

## Input pallet (empties). Must have cargo_var == "empty_cans_bulk" or "empty_bottles_bulk".
var input_pallet: Pallet = null

## Output pallet (finished cases). Must be empty or have matching cargo.
var output_pallet: Pallet = null

## Packaging Operator employee node (optional). When set, auto-handles pallet swaps.
var operator_employee = null   # Typed as Node to avoid hard dependency

# ── Line speed (upgradeable) ──────────────────────────────────────────────────
## Cases per in-game minute at base speed. Upgradeable via seamer/capper upgrades.
var cases_per_minute: float = 1.0   # base: 1 case/min (slow, tutorial feel)

# ── CIP counter ───────────────────────────────────────────────────────────────
const RUNS_BEFORE_CIP: int = 10     # every 10 cases-pallets, CIP required
var _runs_since_cip: int   = 0
var _needs_cip: bool       = false

# ── Breakage (Packaging skill trees) ──────────────────────────────────────────
## Real base loss rates — a bottle is glass and fragile, a can just doesn't
## shatter the same way. Rolled per unit (not per case) as each case is
## produced. Kegs have no equivalent — nothing here for LineType kegs since
## CanningRun doesn't model them (see beer_keg.gd).
const BASE_BREAK_CHANCE_BOTTLE: float = 0.02   # 1 bottle in 50
const BASE_BREAK_CHANCE_CAN: float    = 0.005  # 1 can in 200

## 0..1, extra relative reduction ON TOP of the Quality skill tree bonus —
## e.g. a future temporary buff. 0 by default; the skill tree bonus below is
## automatic and doesn't need this touched.
var quality_bonus: float = 0.0

var total_units_broken: int = 0    # lifetime stat for this run, for the UI
var total_oz_lost: float = 0.0     # the actual cost of breakage — beer only,
                                    # no case or empties are lost, just what
                                    # was inside the one unit that broke

func base_break_chance() -> float:
	return BASE_BREAK_CHANCE_CAN if line_type == LineType.CAN_LINE else BASE_BREAK_CHANCE_BOTTLE

## Which Packaging skill tree governs this line: Bottles or Cans. Kegs aren't
## here — CanningRun doesn't model kegs (see beer_keg.gd).
func _skill_tree_key() -> String:
	return "PackagingBottles" if line_type == LineType.BOTTLER else "PackagingCans"

func _speed_branch_name() -> String:
	return "BOTTLE SPEED" if line_type == LineType.BOTTLER else "CAN SPEED"

func _quality_branch_name() -> String:
	return "BOTTLE QUALITY" if line_type == LineType.BOTTLER else "CAN QUALITY"

## Current % bonus from the highest unlocked tier in one branch (0 if none
## unlocked yet). Reads SkillTreeProgress live — no caching, so unlocking
## mid-run takes effect on the very next case.
func _skill_percent(branch_name: String) -> float:
	return SkillTreeDatabase.max_effect(_skill_tree_key(), branch_name, "percent", SkillTreeProgress.unlocked)

## cases_per_minute after the Bottle/Can Speed skill tree bonus.
func effective_cases_per_minute() -> float:
	return cases_per_minute * (1.0 + _skill_percent(_speed_branch_name()) / 100.0)

## The chance any one bottle/can breaks right now, after the Bottle/Can
## Quality skill tree bonus (plus quality_bonus, if anything else sets it).
func effective_break_chance() -> float:
	var skill_reduction: float = _skill_percent(_quality_branch_name()) / 100.0
	var total_reduction: float = clampf(skill_reduction + quality_bonus, 0.0, 1.0)
	return base_break_chance() * (1.0 - total_reduction)

# ── Internal state ────────────────────────────────────────────────────────────
var is_running: bool       = false
var _seconds_elapsed: float = 0.0    # accumulator inside current case
var _total_cases_run: int  = 0       # lifetime cases this session

# Pints consumed per case (both 24-pk cans and 12-pk bottles are 12 oz units)
# 24 × 12 oz = 288 oz per case.  1 US pint = 16 oz.  288 / 16 = 18 pints.
# (The old value 2.25 was wrong — it divided by 128, which is oz-per-gallon, not oz-per-pint.)
const PINTS_PER_CASE: float = 18.0

# Empties consumed per case
const CANS_PER_CASE: int    = 24
const BOTTLES_PER_CASE: int = 12

# ── Output pallet limits (matches pallet_cargo_database) ─────────────────────
const CASES_PER_CAN_PALLET: int    = 100
const CASES_PER_BOTTLE_PALLET: int = 50

# ── Reserve pallet slots (auto-pull if operator is present) ──────────────────
## Pre-staged empties pallets waiting near the line. Player (or operator) fills these.
var reserve_input_pallets: Array  = []   # Array[Pallet]
var reserve_output_pallets: Array = []   # Array[Pallet]


# ─────────────────────────────────────────────────────────────────────────────
# Public API
# ─────────────────────────────────────────────────────────────────────────────

## Validate setup and start the run.
## Returns an error string if something is missing, or "" on success.
func start() -> String:
	if out_of_order:
		return "It's broken. OG's parts are in the crate beside it."
	if is_running:
		return "Already running."

	# Check if this line was moved today — if so it can't run until tomorrow.
	var vmm = Engine.get_main_loop().root.get_node_or_null("/root/VesselMoveManager")
	if vmm:
		if line_type == LineType.CAN_LINE and vmm.can_line_moved_today:
			return "Can Line was moved today — no canning until tomorrow."
		if line_type == LineType.BOTTLER and vmm.bottle_line_moved_today:
			return "Bottler was moved today — no bottling until tomorrow."

	if sim != null and sim.has_beer() and (not _src_ready() or _beer_name() != str(sim.live.get("beer", ""))):
		if output_pallet == null:
			return "No output pallet at the output slot."
		sim.live["dry"] = true          # finish what's on it first
		is_running = true
		_told.clear()
		emit_signal("run_started")
		return ""

	if not _src_valid():
		return "No beer source connected — attach a hose first."
	if not _src_ready():
		return "Beer source isn't ready (empty, or BBT not serving)."
	if input_pallet == null:
		return "No empties pallet at the input slot."
	if input_pallet.is_empty():
		return "Input pallet is empty — bring a pallet of %s." % \
			("cans" if line_type == LineType.CAN_LINE else "bottles")
	if not _input_pallet_ok():
		var expected_lbl := "empty cans" if line_type == LineType.CAN_LINE else "empty bottles"
		return "Wrong cargo in the EMPTIES slot — this line needs %s." % expected_lbl
	if output_pallet == null:
		return "No output pallet at the output slot."
	if _needs_cip:
		return "Line needs CIP before next run."

	if sim != null:
		sim.live["dry"] = false
		sim.live["beer"] = _beer_name()
		_told.clear()
	is_running = true
	_seconds_elapsed = 0.0
	emit_signal("run_started")
	return ""


## Stop the line (player-initiated or automatic on error).
func stop(reason: String = "") -> void:
	if not is_running:
		return
	is_running = false
	if reason != "":
		print("[CanningRun] Stopped: %s" % reason)
	emit_signal("run_stopped")


## Call this every in-game second while the line is running.
## delta_game_seconds: how many in-game seconds have passed (usually 1).
func tick_second(delta_game_seconds: float = 1.0) -> void:
	if not is_running:
		return

	if sim != null:
		_pay_crew(delta_game_seconds)
		sim.step(delta_game_seconds / LineSim.SECONDS * effective_cases_per_minute() / maxf(cases_per_minute, 0.01))
		if is_running and sim.is_finished():
			stop("The line has run itself empty.")
		return

	var seconds_per_case: float = 60.0 / max(effective_cases_per_minute(), 0.01)
	_seconds_elapsed += delta_game_seconds

	while _seconds_elapsed >= seconds_per_case:
		_seconds_elapsed -= seconds_per_case
		var err = _produce_one_case()
		if err != "":
			stop(err)
			return


## Run the CIP cycle. Call when player confirms CIP on the packaging line.
func do_cip() -> void:
	_runs_since_cip = 0
	_needs_cip = false
	print("[CanningRun] CIP complete — line cleared.")


## Swap the full output pallet for a fresh empty one.
## Called by player interaction OR automatically by Packaging Operator.
func swap_output_pallet(new_empty_pallet: Pallet) -> void:
	output_pallet = new_empty_pallet
	_runs_since_cip += 1
	if _runs_since_cip >= RUNS_BEFORE_CIP:
		_needs_cip = true
		stop("CIP required after %d pallets." % RUNS_BEFORE_CIP)
		emit_signal("needs_cip")
		return
	# Auto-restart if operator is present
	if operator_employee != null and is_instance_valid(operator_employee):
		var err = start()
		if err != "":
			print("[CanningRun] Operator tried to restart but: %s" % err)


## Swap the empty input pallet for a fresh full empties pallet.
func swap_input_pallet(new_empties_pallet: Pallet) -> void:
	input_pallet = new_empties_pallet
	if operator_employee != null and is_instance_valid(operator_employee) and not is_running:
		var err = start()
		if err != "":
			print("[CanningRun] Operator tried to restart but: %s" % err)


## Attach or detach the packaging operator employee.
func set_operator(emp) -> void:
	operator_employee = emp


# ─────────────────────────────────────────────────────────────────────────────
# Status helpers
# ─────────────────────────────────────────────────────────────────────────────

## Returns a summary dict for the PackagingLine UI.
func get_status() -> Dictionary:
	var out_cases: int = 0
	var out_max: int   = _output_pallet_limit()
	var in_units: int  = 0

	if output_pallet and not output_pallet.is_empty():
		out_cases = output_pallet.cargo_qty
	if input_pallet and not input_pallet.is_empty():
		in_units = input_pallet.cargo_qty

	return {
		"is_running":       is_running,
		"needs_cip":        _needs_cip,
		"has_operator":     operator_employee != null,
		"cases_per_minute": cases_per_minute,
		"effective_cases_per_minute": effective_cases_per_minute(),
		"output_cases":     out_cases,
		"output_max":       out_max,
		"input_units":      in_units,
		"total_cases":      _total_cases_run,
		"bbt_pints":        _src_pints(),
		"runs_since_cip":   _runs_since_cip,
		"break_chance":     effective_break_chance(),
		"units_broken":     total_units_broken,
		"oz_lost":          total_oz_lost,
	}


## How many cases fit on the current output pallet.
func _output_pallet_limit() -> int:
	match line_type:
		LineType.CAN_LINE: return CASES_PER_CAN_PALLET
		LineType.BOTTLER:  return 35 if is_750ml else CASES_PER_BOTTLE_PALLET
	return 100


# ─────────────────────────────────────────────────────────────────────────────
# Internal
# ─────────────────────────────────────────────────────────────────────────────

func _produce_one_case() -> String:
	# 1. Check beer supply
	if _src_pints() <= 0.0:
		emit_signal("bbt_empty")
		return "Beer source ran dry."

	# 2. Check empties
	if input_pallet == null or input_pallet.is_empty():
		# Try reserve
		if reserve_input_pallets.size() > 0:
			input_pallet = reserve_input_pallets.pop_front()
		else:
			emit_signal("empties_empty")
			return "Empties pallet is empty — add more cans/bottles."

	# 3. Check output pallet
	if output_pallet == null:
		emit_signal("pallet_full")   # no pallet at all — same alert
		return "No output pallet present."

	# 4. Draw beer from the source
	var ppc: float = pints_per_case()
	var pints_drawn = _src_draw_pints(ppc)
	if pints_drawn < ppc * 0.5:
		# Source basically empty
		emit_signal("bbt_empty")
		return "Beer source ran dry mid-case."

	# 5. Consume empties
	input_pallet.unload_cargo(units_per_case())

	# 6. Add case to output pallet
	var case_var = expected_case_var()
	var added = output_pallet.load_cargo(case_var, 1)

	if added == 0:
		# Output pallet full
		_handle_full_output_pallet()
		# Try to put this case on the next pallet
		if output_pallet != null:
			output_pallet.load_cargo(case_var, 1)

	_case_made()
	return ""


func _case_made() -> void:
	_total_cases_run += 1
	emit_signal("case_produced", _total_cases_run)

	# Roll breakage per unit in this case — tracked/reported only for now;
	# doesn't yet consume extra empties or beer to compensate (see
	# canning_run.gd's header note on this if that changes).
	var broken_this_case := 0
	var chance := effective_break_chance()
	if chance > 0.0:
		for i in range(units_per_case()):
			if randf() < chance:
				broken_this_case += 1
	if broken_this_case > 0:
		total_units_broken += broken_this_case
		# A break only costs the beer that was inside that one unit — the
		# case still comes off the line whole, no extra empties are needed.
		var oz_per_unit: float = (pints_per_case() / units_per_case()) * 16.0
		var oz_lost_this_case: float = broken_this_case * oz_per_unit
		total_oz_lost += oz_lost_this_case
		emit_signal("units_broken", broken_this_case, oz_lost_this_case)

	# Whoever's running the line practices the matching Packaging skill — a
	# clean case teaches more than one with breakage in it (same idea as
	# LearningSystem.add_practice's own quality weighting elsewhere).
	var run_quality: float = 1.0 - (float(broken_this_case) / float(max(units_per_case(), 1)))
	var learner_id: String = LearningSystem.PLAYER
	if operator_employee != null and is_instance_valid(operator_employee):
		learner_id = operator_employee.id
	if sim != null:              # your own staff on the line take turns learning from it
		var staff: Array = sim.own["crew"].filter(func(id: String) -> bool: return id != "")
		if not staff.is_empty():
			learner_id = staff[_total_cases_run % staff.size()]
	LearningSystem.add_practice("packaging_do", 1.0, learner_id, run_quality)
	# Also record real bbl into the shared Packaging Level ladder (display-only —
	# see LearningSystem.record_bbl; the skill grant above already happened).
	LearningSystem.record_bbl("packaging", pints_per_case() / 248.0, learner_id)


# ── A line the player laid out: what it takes from the floor and puts back ──

# ── The people on it ──

const LOW_PALLET := 100.0      # cases' worth of empties that still counts as plenty
var _owed := 0.0               # hired hands' pay, taken an hour's worth at a time

## Who's working: hired hands ("") or your own staff, who are quicker the better they know packaging.
func meet_crew() -> void:
	sim.hands.clear()
	for n in sim.people():
		var id := str(sim.own["crew"][n])
		if id != "" and StaffRoster.get_employee(id) == null:
			sim.own["crew"][n] = ""                    # they've left: a hired hand steps in
			id = ""
		sim.hands.append(1.0 + LineStock.STAFF_EDGE * LearningSystem.skill("packaging_do", id) / 100.0 if id != "" else 1.0)

func hired_hands() -> int:
	return sim.own["crew"].count("")

## Dollars an hour for everyone who's hired in.
func pay_rate() -> float:
	var lead := sim.lead()
	var driver := sim.driver()
	return hired_hands() * LineSim.HAND_PAY + (LineSim.LEAD_PAY - LineSim.HAND_PAY if lead >= 0 and sim.own["crew"][lead] == "" else 0.0) \
		+ (LineSim.DRIVER_PAY - LineSim.HAND_PAY if driver >= 0 and sim.own["crew"][driver] == "" else 0.0)

func _pay_crew(game_seconds: float) -> void:
	meet_crew()
	_owed += pay_rate() * game_seconds / 3600.0
	if _owed >= LineSim.HAND_PAY:
		EconomyManager.spend_money(minf(_owed, maxf(EconomyManager.money, 0.0)))     # they'll wait if you're short
		_owed = 0.0

## Run the line `s` (null = the ready-made machine again).
func use_sim(s: LineSim) -> void:
	if s == null and sim != null:
		SupplyRack.put_by(sim)
	sim = s
	if sim != null:
		SupplyRack.supply(sim)
		sim.take_empty = _take_empties
		sim.empties_left = _empties_left
		sim.take_beer = _take_beer
		sim.give_case = _give_case
		meet_crew()

func _beer_name() -> String:
	var b = bbt.pkg_batch() if _src_valid() and bbt.has_method("pkg_batch") else null
	return str(b.get("recipe_name", "")) if b is Dictionary else ""

## Say it once, until it's been put right.
func _tell(what: String, sig: Signal, args := []) -> void:
	if not _told.has(what):
		_told[what] = true
		sig.emit.callv(args)

func _take_empties() -> bool:
	if input_pallet == null or input_pallet.is_empty():
		if reserve_input_pallets.is_empty():
			_tell("empties", empties_empty)
			return false
		input_pallet = reserve_input_pallets.pop_front()
	_told.erase("empties")
	input_pallet.unload_cargo(units_per_case())
	return true

## How much there is left to unload: 1.0 until the last pallet runs down.
func _empties_left() -> float:
	if input_pallet == null or not reserve_input_pallets.is_empty():
		return 1.0
	return clampf(float(input_pallet.cargo_qty) / units_per_case() / LOW_PALLET, 0.0, 1.0)

func _take_beer() -> bool:
	if _src_pints() <= 0.0 or _src_draw_pints(pints_per_case()) < pints_per_case() * 0.5:
		_tell("beer", bbt_empty)
		return false
	return true

func _give_case() -> bool:
	if output_pallet == null or output_pallet.load_cargo(expected_case_var(), 1) == 0:
		if output_pallet == null or reserve_output_pallets.is_empty():
			_tell("pallet", pallet_full, [_line_type_label()])
			return false
		emit_signal("pallet_full", _line_type_label())
		swap_output_pallet(reserve_output_pallets.pop_front())
		if not is_running or output_pallet.load_cargo(expected_case_var(), 1) == 0:
			return false
	_told.erase("pallet")
	_case_made()
	return true


func _handle_full_output_pallet() -> void:
	emit_signal("pallet_full", _line_type_label())
	# A staged empty pallet on another cases pad (PackagingLine fills the reserves)
	# → roll straight onto it; the full one waits on its pad for the forklift.
	if reserve_output_pallets.size() > 0:
		var next_out = reserve_output_pallets.pop_front()
		swap_output_pallet(next_out)
	else:
		# Pause until player manually swaps
		stop("Output pallet full — swap it out.")


func _input_pallet_ok() -> bool:
	if input_pallet == null:
		return false
	if input_pallet.is_empty():
		return false
	return input_pallet.cargo_var == expected_empties_var()


func _line_type_label() -> String:
	return "Can Line" if line_type == LineType.CAN_LINE else "Bottler"
