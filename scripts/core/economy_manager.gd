# economy_manager.gd — Autoload singleton. Add to Project > Autoload as "EconomyManager"
extends Node

signal money_changed(new_amount: float)
signal day_profit_calculated(profit: float, expenses: float)

@export var money: float = 1_000_000.0  # TEMP: bumped for testing (was 5000)
@export var pint_price: float = 7.0
@export var daily_rent: float = 50.0

var _daily_revenue: float = 0.0
var _daily_expenses: float = 0.0
## Wholesale / distribution income today (flagship beers sold to bars & stores).
## Tracked separately from taproom revenue so the report can show it on its own
## line. Reset in tick_day().
var _daily_wholesale: float = 0.0
## Event income today (FEST hosting ticket gate). Reset in tick_day().
var _daily_event_income: float = 0.0
## Taproom pints sold today (for the end-of-day report). Reset in tick_day().
var daily_pints_sold: int = 0
## What the taproom took on each Saturday { total day → $ } (pints, tips you kept, beer
## to go). Hosting a FEST pays a multiple of a good one. Only the recent ones are kept.
var saturday_sales: Dictionary = {}
const SATURDAYS_KEPT := 8
## Tips that went to HIRED bartenders today (their pocket, not the brewery's —
## the player only keeps tips on pints they served themselves). Reset in tick_day().
var daily_staff_tips: float = 0.0

## Beer WASTED at the taps today (oz) — spilled over the glass lip (split beer /
## foam) or poured then dumped / abandoned. For the end-of-day report. Reset in tick_day().
var daily_spill_beer_oz: float = 0.0
var daily_spill_foam_oz: float = 0.0
var daily_dumped_oz: float = 0.0

## Taproom money just came in (call alongside add_money): remembered if it's Saturday.
func note_taproom_income(amount: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm == null or int(tm.day_of_week()) != 5 or amount <= 0.0:
		return
	var today := int(tm.total_day_count())
	saturday_sales[today] = float(saturday_sales.get(today, 0.0)) + amount
	while saturday_sales.size() > SATURDAYS_KEPT + 1:      # + today
		saturday_sales.erase(saturday_sales.keys().min())

## The best of your recent Saturdays, not counting today (0 = none yet).
func good_saturday() -> float:
	var tm = get_node_or_null("/root/TimeManager")
	var today := int(tm.total_day_count()) if tm else -1
	var best := 0.0
	for d in saturday_sales:
		if int(d) != today:
			best = maxf(best, float(saturday_sales[d]))
	return best

## Record pour waste (PourMinigame._report_waste).
func note_pour_waste(spill_beer_oz: float, spill_foam_oz: float, dumped_oz: float) -> void:
	daily_spill_beer_oz += maxf(spill_beer_oz, 0.0)
	daily_spill_foam_oz += maxf(spill_foam_oz, 0.0)
	daily_dumped_oz += maxf(dumped_oz, 0.0)

func daily_waste_oz() -> float:
	return daily_spill_beer_oz + daily_spill_foam_oz + daily_dumped_oz

func add_staff_tip(amount: float) -> void:
	daily_staff_tips += maxf(amount, 0.0)

func add_money(amount: float) -> void:
	money += amount
	_daily_revenue += amount
	money_changed.emit(money)

## Add wholesale/distribution income (kept out of _daily_revenue so the report
## can show "taproom revenue" and "distribution" separately; both feed net).
func add_wholesale(amount: float) -> void:
	if amount <= 0.0:
		return
	money += amount
	_daily_wholesale += amount
	money_changed.emit(money)

func get_daily_wholesale() -> float:
	return _daily_wholesale

## Event income — e.g. ticket gate when the brewery HOSTS a FEST. Tracked on its
## own line; folds into net like wholesale.
func add_event_income(amount: float) -> void:
	if amount <= 0.0:
		return
	money += amount
	_daily_event_income += amount
	money_changed.emit(money)

func get_daily_event_income() -> float:
	return _daily_event_income

## Count a taproom pint sale (revenue is added separately via add_money).
func note_pint_sold(n: int = 1) -> void:
	daily_pints_sold += n

func get_daily_revenue() -> float:
	return _daily_revenue

func get_daily_expenses() -> float:
	return _daily_expenses

func spend_money(amount: float) -> bool:
	if money < amount:
		return false
	money -= amount
	_daily_expenses += amount
	money_changed.emit(money)
	return true

## Money back for something handed in again: undoes the spending, it isn't income.
func refund(amount: float) -> void:
	money += amount
	_daily_expenses -= amount
	money_changed.emit(money)

func can_afford(amount: float) -> bool:
	return money >= amount

func tick_day() -> void:
	spend_money(daily_rent)
	day_profit_calculated.emit(_daily_revenue, _daily_expenses)
	_daily_revenue  = 0.0
	_daily_expenses = 0.0
	_daily_wholesale = 0.0
	_daily_event_income = 0.0
	daily_pints_sold = 0
	daily_staff_tips = 0.0
	daily_spill_beer_oz = 0.0
	daily_spill_foam_oz = 0.0
	daily_dumped_oz = 0.0
