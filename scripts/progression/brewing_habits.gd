# brewing_habits.gd — Autoload "BrewingHabits".
#
# Learns the player's habitual weigh-out deviations — how far off the
# recipe's called-for weight they typically land, per ingredient — from the
# REAL grain and hop weighing minigames (weigh_grain_minigame.gd /
# weigh_hops_minigame.gd). It only ever learns from the SCALE-POUR portion of
# a weigh-out (bags and silo pulls are exact, so they carry no habit signal),
# and only from brews the player actually weighed by hand — never from an
# employee's own auto-brewed work, so the game only ever learns from you.
#
# BrewhouseManager's auto-brew reads this (see _habit_adjusted_grain_lbs() /
# _habit_adjusted_hop_oz()) to nudge an off-screen employee's result toward
# your habits instead of aiming dead-center at the textbook recipe number —
# e.g. if you consistently run 0.75 lb light on C-60, so does the worker.
# The Computer's "Habits" tab (computer_menu.gd) shows what's been learned.
extends Node

signal habits_changed

## How strongly an auto-brew employee leans into a learned habit (0 = ignore
## it, 1 = copy it exactly). Kept under 1 on purpose: this is a nudge, not a
## carbon copy, so an off-screen brew still varies day to day.
const NUDGE_WEIGHT: float = 0.6

## Each new sample is blended into the running average at this weight, so
## recent habits count more than one from a long time ago — a single bad
## pour years back shouldn't keep dragging the average around forever.
const SAMPLE_BLEND: float = 0.2

## A habit needs at least this many samples before the Habits tab calls it
## a pattern rather than a fluke.
const MIN_SAMPLES_TO_SHOW: int = 3

var _grain: Dictionary = {}   # inventory_var -> {display_name, avg_deviation (lbs), samples}
var _hops:  Dictionary = {}   # inventory_var -> {display_name, avg_deviation (oz),  samples}


## Called by the real grain-weighing minigame once a grain's scale portion is
## fully poured. target/actual are both the SCALE portion only, in lbs (bag
## and silo lbs are exact and excluded, since they carry no habit signal).
func record_grain(inventory_var: String, display_name: String,
		target_lbs: float, actual_lbs: float) -> void:
	_record(_grain, inventory_var, display_name, actual_lbs - target_lbs)


## Called by the real hop-weighing minigame once a hop's scale portion is
## fully poured. target/actual are both the SCALE portion only, in oz.
func record_hop(inventory_var: String, display_name: String,
		target_oz: float, actual_oz: float) -> void:
	_record(_hops, inventory_var, display_name, actual_oz - target_oz)


func _record(store: Dictionary, key: String, display_name: String, deviation: float) -> void:
	if key == "":
		return
	var entry: Dictionary = store.get(key, {})
	var samples: int = int(entry.get("samples", 0))
	var avg: float = deviation if samples == 0 else \
			lerpf(float(entry.get("avg_deviation", 0.0)), deviation, SAMPLE_BLEND)
	entry["display_name"]  = display_name
	entry["avg_deviation"] = avg
	entry["samples"]       = samples + 1
	store[key] = entry
	habits_changed.emit()


## The nudge (lbs) to add to a grain's recipe target for an auto-brew. 0 with
## no history yet.
func grain_nudge(inventory_var: String) -> float:
	return _nudge(_grain, inventory_var)


## The nudge (oz) to add to a hop's recipe target for an auto-brew. 0 with no
## history yet.
func hop_nudge(inventory_var: String) -> float:
	return _nudge(_hops, inventory_var)


func _nudge(store: Dictionary, key: String) -> float:
	if not store.has(key):
		return 0.0
	return float(store[key].get("avg_deviation", 0.0)) * NUDGE_WEIGHT


## Learned malt habits worth showing on the Habits tab: {display_name,
## avg_deviation, samples} per grain with enough history behind it.
func learned_grain_habits(min_samples: int = MIN_SAMPLES_TO_SHOW) -> Array:
	return _learned(_grain, min_samples)


## Learned hop habits worth showing on the Habits tab.
func learned_hop_habits(min_samples: int = MIN_SAMPLES_TO_SHOW) -> Array:
	return _learned(_hops, min_samples)


func _learned(store: Dictionary, min_samples: int) -> Array:
	var out: Array = []
	for key in store:
		var e: Dictionary = store[key]
		if int(e.get("samples", 0)) >= min_samples:
			out.append({
				"display_name":  e.get("display_name", key),
				"avg_deviation": e.get("avg_deviation", 0.0),
				"samples":       e.get("samples", 0),
			})
	return out


## Forget a learned habit (e.g. a "reset" button on the Habits tab).
func reset_grain(inventory_var: String) -> void:
	_grain.erase(inventory_var)
	habits_changed.emit()

func reset_hop(inventory_var: String) -> void:
	_hops.erase(inventory_var)
	habits_changed.emit()


func get_save_data() -> Dictionary:
	return {"grain": _grain, "hops": _hops}

func load_save_data(data: Dictionary) -> void:
	_grain = data.get("grain", {})
	_hops  = data.get("hops", {})
