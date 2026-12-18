# sour_transfer.gd — Autoload singleton. Register as "SourTransfer".
#
# Cross-scene handoff for wort knocked out to the SOUR program. The brewery's
# Outside Transfer Panel "arms" routing; at knockout, BrewhouseManager diverts
# the finished batch data here instead of starting fermentation in a clean
# fermentor. The Sour Warehouse coolship later pulls the pending batch.
#
# This exists because the brewery and sour warehouse are separate scenes — the
# batch has to live in a persistent autoload to survive the scene change.
extends Node

signal changed

## When true, the NEXT knockout routes to the sour program (consumed on use).
var route_next_ko: bool = false

## Queue of batch snapshots (active_recipe dicts) awaiting the coolship.
var pending_batches: Array = []


func arm() -> void:
	route_next_ko = true
	changed.emit()

func disarm() -> void:
	route_next_ko = false
	changed.emit()

## Flip armed state; returns the new value.
func toggle() -> bool:
	route_next_ko = not route_next_ko
	changed.emit()
	return route_next_ko

func is_armed() -> bool:
	return route_next_ko

## Called by BrewhouseManager at knockout when the panel is armed.
func receive_batch(batch: Dictionary) -> void:
	pending_batches.append(batch)
	route_next_ko = false   # consume the arm
	changed.emit()

func has_pending() -> bool:
	return not pending_batches.is_empty()

func peek_batch() -> Dictionary:
	return pending_batches[0] if not pending_batches.is_empty() else {}

## Remove and return the oldest pending batch (for the coolship to take).
func take_batch() -> Dictionary:
	if pending_batches.is_empty():
		return {}
	var b: Dictionary = pending_batches.pop_front()
	changed.emit()
	return b


# ─── Save / Load ─────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"route_next_ko": route_next_ko,
		"pending_batches": pending_batches.duplicate(true),
	}

func load_save_data(data: Dictionary) -> void:
	route_next_ko = bool(data.get("route_next_ko", false))
	pending_batches = data.get("pending_batches", [])
	changed.emit()
