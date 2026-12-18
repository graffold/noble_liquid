# yeast_inventory.gd — Autoload singleton. Add to Project > Autoload as "YeastInventory"
# ─────────────────────────────────────────────────────────────────────────────
# Manages all harvested yeast batches the player is storing.
#
# Two storage types:
#   1. Vessel Storage (keg / yeast storage tank) — yeast stays fresh 48 hours,
#      player can do cell counts, pitch precise amounts.
#   2. Cone-to-Cone queue — must be pitched the SAME brew day. No cell count.
#
# Called by:
#   - FermentorInteraction._harvest_yeast() → adds batches
#   - BrewhouseManager / recipe flow → pitches batches into new fermentations
#   - TimeManager tick_day → ages all stored batches
# ─────────────────────────────────────────────────────────────────────────────
extends Node

signal yeast_harvested(batch: YeastBatch)
signal yeast_pitched(batch: YeastBatch)
signal yeast_expired(batch: YeastBatch)
signal cell_count_taken(batch: YeastBatch)
## Part of a counted batch went into a brew. `status` = "Under"/"Optimal"/"Over".
signal yeast_partly_pitched(batch: YeastBatch, billions: float, status: String)
signal inventory_changed

# All stored yeast batches (both vessel and cone-to-cone pending)
var stored_batches: Array = []   # Array of YeastBatch

# ─── Public API ──────────────────────────────────────────────────────────────

## Add a freshly harvested yeast batch to storage.
func add_batch(batch: YeastBatch) -> void:
	stored_batches.append(batch)
	yeast_harvested.emit(batch)
	inventory_changed.emit()
	print("[YeastInventory] Stored %s (Gen %d, %.0f%% viable, %.0f B cells) — %s" % [
		batch.yeast_name, batch.generation,
		batch.viability * 100.0, batch.cell_count_billions,
		"Vessel" if batch.harvest_method == YeastBatch.HarvestMethod.VESSEL else "Cone-to-Cone"])

## Pitch a stored batch into a fermentor. Marks it as used and removes from storage.
## Returns the batch (for the fermentor to read generation/viability/cell count).
func pitch_batch(batch: YeastBatch, target_bbl: float, target_og: float, target_is_lager: bool) -> YeastBatch:
	batch.was_pitched = true
	batch.pitch_rate_status = batch.evaluate_pitch_rate(target_bbl, target_og, target_is_lager)
	stored_batches.erase(batch)
	yeast_pitched.emit(batch)
	inventory_changed.emit()
	print("[YeastInventory] Pitched %s (Gen %d) — Pitch rate: %s" % [
		batch.yeast_name, batch.generation, batch.pitch_rate_status])
	return batch

## Count a sample at the QA microscope — reveals cells + viability so the
## batch can be split across tanks.
func count_batch(batch: YeastBatch) -> void:
	if batch == null or batch.cell_count_known:
		return
	batch.cell_count_known = true
	cell_count_taken.emit(batch)
	inventory_changed.emit()

## Pitch PART of a batch (`billions` total cells) into a brew of `target_bbl`
## at `target_og`. Uncounted batches always go in whole. Returns
## { "billions": taken, "status": "Under"/"Optimal"/"Over" }.
func pitch_portion(batch: YeastBatch, billions: float, target_bbl: float, target_og: float, target_is_lager: bool) -> Dictionary:
	var amount: float = billions if batch.cell_count_known else batch.cell_count_billions
	var taken: float = batch.take_cells(amount)
	var status: String = pitch_status_for(taken * batch.viability, target_bbl, target_og, target_is_lager)
	if not batch.cell_count_known:
		batch.cell_count_billions = 0.0
		batch.was_pitched = true
	if batch.was_pitched:
		stored_batches.erase(batch)
		yeast_pitched.emit(batch)
	yeast_partly_pitched.emit(batch, taken, status)
	inventory_changed.emit()
	return { "billions": taken, "status": status }

## Pitch grade for `live_billions` live cells into a brew.
static func pitch_status_for(live_billions: float, target_bbl: float, target_og: float, target_is_lager: bool) -> String:
	var ideal: float = YeastBatch.ideal_cell_count_billions(target_bbl, target_og, target_is_lager)
	if ideal <= 0.0:
		return "Optimal"
	var ratio: float = live_billions / ideal
	if ratio < 0.75:
		return "Under"
	elif ratio > 1.50:
		return "Over"
	return "Optimal"

## Remove a batch without pitching (discard expired yeast, etc.)
func discard_batch(batch: YeastBatch) -> void:
	stored_batches.erase(batch)
	inventory_changed.emit()
	print("[YeastInventory] Discarded %s (Gen %d)" % [batch.yeast_name, batch.generation])

## Get all vessel-stored batches (not cone-to-cone, not expired, not pitched).
func get_vessel_batches() -> Array:
	var result: Array = []
	for b in stored_batches:
		if b.harvest_method == YeastBatch.HarvestMethod.VESSEL and not b.is_expired and not b.was_pitched:
			result.append(b)
	return result

## Get all cone-to-cone batches that are still usable (same day).
func get_cone_batches() -> Array:
	var result: Array = []
	for b in stored_batches:
		if b.harvest_method == YeastBatch.HarvestMethod.CONE_TO_CONE and not b.is_expired and not b.was_pitched:
			result.append(b)
	return result

## Get ALL available (non-expired, non-pitched) batches.
func get_available_batches() -> Array:
	var result: Array = []
	for b in stored_batches:
		if not b.is_expired and not b.was_pitched:
			result.append(b)
	return result

## Get available batches filtered by yeast family.
func get_batches_for_family(family: int) -> Array:
	var result: Array = []
	for b in get_available_batches():
		if b.yeast_family == family:
			result.append(b)
	return result

## Check if there's any yeast available to pitch.
func has_available_yeast() -> bool:
	return not get_available_batches().is_empty()

## Check if a specific fermentor already had its yeast harvested this session.
## Prevents double-harvesting from the same tank.
func was_harvested_from_brew(brew_id: int) -> bool:
	for b in stored_batches:
		if b.source_brew_id == brew_id:
			return true
	return false

# ─── Time Ticking ────────────────────────────────────────────────────────────

## Called each game day (by TimeManager or BrewhouseManager.tick_day).
## Ages all stored batches. Expires cone-to-cone batches after 1 day.
## Starts viability decay on vessel batches after 48 hours.
func tick_day() -> void:
	var expired_list: Array = []
	for batch in stored_batches:
		if batch.was_pitched:
			continue
		batch.tick_day()
		if batch.is_expired:
			expired_list.append(batch)

	# Notify about newly expired batches
	for batch in expired_list:
		yeast_expired.emit(batch)
		print("[YeastInventory] EXPIRED: %s (Gen %d) — %s" % [
			batch.yeast_name, batch.generation,
			"Cone-to-Cone (not used same day)" if batch.harvest_method == YeastBatch.HarvestMethod.CONE_TO_CONE
			else "Vessel (viability too low)"])

	# Auto-remove cone-to-cone batches that expired (they're useless now)
	var to_remove: Array = []
	for batch in stored_batches:
		if batch.harvest_method == YeastBatch.HarvestMethod.CONE_TO_CONE and batch.is_expired:
			to_remove.append(batch)
	for batch in to_remove:
		stored_batches.erase(batch)

	if not to_remove.is_empty():
		inventory_changed.emit()

# ─── Save / Load ─────────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	var batch_dicts: Array = []
	for b in stored_batches:
		batch_dicts.append(b.to_dict())
	return { "batches": batch_dicts }

func load_save_data(data: Dictionary) -> void:
	stored_batches.clear()
	var batch_dicts: Array = data.get("batches", [])
	for d in batch_dicts:
		stored_batches.append(YeastBatch.from_dict(d))
	print("[YeastInventory] Loaded %d yeast batches" % stored_batches.size())
