# bookkeeping_state.gd — Autoload singleton. Add to Project > Autoload as
# "BookkeepingState".
#
# BusinessBookkeeping: a single recurring overhead bill (utilities, permits,
# the everyday paperwork of running a brewery). A fresh bill generates every
# Monday once the last one is settled. Pay it by the due day (Friday) and
# that's the end of it; leave it unpaid and it picks up a one-time late fee,
# then daily interest, until you pay.
#
# "Close the Books" is the weekly ritual (see scripts/ui/bookkeeping_screen.gd)
# that can shave a bit off the current bill (catching a billing error) or turn
# up a little extra cash (overlooked savings) — both skill-tree gated.
extends Node

signal bill_changed

# ── Config ────────────────────────────────────────────────────────────────────

const BASE_BILL_AMOUNT: float = 200.0
const DUE_OFFSET_DAYS: int = 4          # Monday(0) generates it, due by Friday(4)
const LATE_FEE_PCT: float = 15.0        # one-time, the first day it's overdue
const DAILY_INTEREST_PCT: float = 3.0   # compounds once per day after that

## BusinessBookkeeping QUALITY: shaved off the current bill when Close the
## Books catches a billing error.
const ERROR_CATCH_SAVINGS: float = 25.0
## BusinessBookkeeping QUANTITY: straight cash found in "overlooked savings".
const OVERLOOKED_SAVINGS: float = 50.0
## BusinessBookkeeping SPEED tunes this down; see close_books_minutes_cost().
const CLOSE_BOOKS_BASE_MINUTES: float = 15.0

# ── State ─────────────────────────────────────────────────────────────────────

## The current bill, or {} if none has been generated yet. Fields:
## generated_day, due_day (TimeManager.total_day_count() values),
## base_amount, amount_owed, late_fee_applied, paid.
var current_bill: Dictionary = {}

## Lifetime counters — not consumed anywhere yet, but handy for a future
## notebook entry or end-of-year summary.
var bills_paid_count: int = 0
var bills_paid_late_count: int = 0

# ── Daily tick (called from GameManager._on_new_day) ─────────────────────────

func tick_day() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	var today: int = tm.total_day_count()
	if current_bill.is_empty() or bool(current_bill.get("paid", false)):
		if tm.day_of_week() == 0:   # Monday — start a fresh bill
			_generate_bill(today)
	else:
		_apply_late_penalty_if_due(today)


func _generate_bill(today: int) -> void:
	var ds = get_node_or_null("/root/DistilleryState")
	var spirits_tax: float = float(ds.take_tax()) if ds else 0.0
	current_bill = {
		"generated_day": today,
		"due_day": today + DUE_OFFSET_DAYS,
		"base_amount": BASE_BILL_AMOUNT,
		"amount_owed": BASE_BILL_AMOUNT + spirits_tax,
		"spirits_tax": spirits_tax,
		"late_fee_applied": false,
		"paid": false,
	}
	bill_changed.emit()


func _apply_late_penalty_if_due(today: int) -> void:
	var due_day: int = int(current_bill.get("due_day", 0))
	if today <= due_day:
		return   # still within the grace window
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessBookkeeping", "EFFICIENCY", "percent", SkillTreeProgress.unlocked)
	var soften: float = 1.0 - pct / 100.0
	var owed: float = float(current_bill.get("amount_owed", 0.0))
	if not bool(current_bill.get("late_fee_applied", false)):
		current_bill["amount_owed"] = owed + owed * (LATE_FEE_PCT / 100.0) * soften
		current_bill["late_fee_applied"] = true
	else:
		current_bill["amount_owed"] = owed + owed * (DAILY_INTEREST_PCT / 100.0) * soften
	bill_changed.emit()

# ── Public queries ────────────────────────────────────────────────────────────

func has_open_bill() -> bool:
	return not current_bill.is_empty() and not bool(current_bill.get("paid", false))


func is_bill_overdue() -> bool:
	if not has_open_bill():
		return false
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null:
		return false
	return tm.total_day_count() > int(current_bill.get("due_day", 0))


## One-line status for the computer tab / bookkeeping screen.
func status_summary() -> String:
	if not has_open_bill():
		return "No bill currently owed — next one lands Monday."
	var owed: float = float(current_bill.get("amount_owed", 0.0))
	if is_bill_overdue():
		return "OVERDUE — $%.2f owed (late fee + interest applied)" % owed
	var tm = get_node_or_null("/root/TimeManager")
	var today: int = tm.total_day_count() if tm else int(current_bill.get("due_day", 0))
	var days_left: int = int(current_bill.get("due_day", 0)) - today
	var tax: float = float(current_bill.get("spirits_tax", 0.0))
	return "$%.2f due in %d day%s%s" % [owed, days_left, "" if days_left == 1 else "s",
			"  ($%.2f of it is spirits tax)" % tax if tax > 0.0 else ""]

# ── Actions ───────────────────────────────────────────────────────────────────

## Pay the current bill in full. Returns false if there's nothing to pay or
## the player can't afford it.
func pay_bill() -> bool:
	if not has_open_bill():
		return false
	var owed: float = float(current_bill.get("amount_owed", 0.0))
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.has_method("spend_money") or not em.spend_money(owed):
		return false
	current_bill["paid"] = true
	bills_paid_count += 1
	if bool(current_bill.get("late_fee_applied", false)):
		bills_paid_late_count += 1
	bill_changed.emit()
	return true


func close_books_minutes_cost() -> float:
	var pct: float = SkillTreeDatabase.max_effect(
			"BusinessBookkeeping", "SPEED", "percent", SkillTreeProgress.unlocked)
	return CLOSE_BOOKS_BASE_MINUTES * (1.0 - pct / 100.0)


## The weekly "Close the Books" ritual: spends a little time, then rolls
## BusinessBookkeeping QUALITY (chance to catch a billing error and shave a
## bit off the current bill) and QUANTITY (chance to turn up a little
## overlooked cash) independently. Returns a result dict the screen can turn
## into a message: {caught_error, error_savings, found_savings, found_amount}.
func close_the_books() -> Dictionary:
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(close_books_minutes_cost())

	var result := {
		"caught_error": false, "error_savings": 0.0,
		"found_savings": false, "found_amount": 0.0,
	}

	var quality_chance: float = SkillTreeDatabase.max_effect(
			"BusinessBookkeeping", "QUALITY", "percent", SkillTreeProgress.unlocked) / 100.0
	if quality_chance > 0.0 and has_open_bill() and randf() < quality_chance:
		var owed: float = float(current_bill.get("amount_owed", 0.0))
		var shave: float = minf(ERROR_CATCH_SAVINGS, owed)
		current_bill["amount_owed"] = owed - shave
		result["caught_error"] = true
		result["error_savings"] = shave
		bill_changed.emit()

	var quantity_chance: float = SkillTreeDatabase.max_effect(
			"BusinessBookkeeping", "QUANTITY", "percent", SkillTreeProgress.unlocked) / 100.0
	if quantity_chance > 0.0 and randf() < quantity_chance:
		var em = get_node_or_null("/root/EconomyManager")
		if em and em.has_method("add_money"):
			em.add_money(OVERLOOKED_SAVINGS)
		result["found_savings"] = true
		result["found_amount"] = OVERLOOKED_SAVINGS

	return result

# ── Save / Load ───────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"current_bill": current_bill.duplicate(true),
		"bills_paid_count": bills_paid_count,
		"bills_paid_late_count": bills_paid_late_count,
	}

func load_save_data(data: Dictionary) -> void:
	var bill = data.get("current_bill", {})
	current_bill = bill.duplicate(true) if bill is Dictionary else {}
	bills_paid_count = int(data.get("bills_paid_count", 0))
	bills_paid_late_count = int(data.get("bills_paid_late_count", 0))
