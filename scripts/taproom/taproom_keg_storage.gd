# taproom_keg_storage.gd
#
# Cold storage unit behind the bar in the taproom.
# Player approaches and presses [E] to pick up a keg.
#
# KEG SOURCE:
#   - Reads BrewLog for packaged/completed batches that have volume remaining.
#   - If BrewLog is empty (early game), spawns a placeholder test keg so the
#     taproom is always playable even without a full brew pipeline.
#
# HOW TO SET UP IN GODOT:
#   1. Add an Area2D to the taproom scene (behind the bar). Name it "KegStorage".
#   2. Attach this script to it.
#   3. Add a CollisionShape2D child (e.g. 80×60 px rectangle).
#   4. Assign keg_scene (keg_item.tscn) in the Inspector.
#   5. Add a Label child named "StorageLabel" to show available keg names.
#   6. Add a Label child named "PromptLabel" for the [E] prompt.

extends Area2D

## The keg scene to instantiate. Assign keg_item.tscn in the Inspector.
@export var keg_scene: PackedScene

## Visual labels
@onready var storage_label: Label = get_node_or_null("StorageLabel")
@onready var prompt_label:  Label = get_node_or_null("PromptLabel")

var _player_nearby: bool = false
var _player_node:   Node  = null

# Tracks which BrewLog batches have been tapped out (keg given to player).
# Key = brew_id (int), value = oz remaining.
var _tapped_out: Dictionary = {}

func _ready() -> void:
	add_to_group("keg_storage")   # so taproom_scene can find us to auto-tap
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_refresh_label()
	if prompt_label:
		prompt_label.visible = false

func _input(event: InputEvent) -> void:
	if not _player_nearby or not event.is_action_pressed("interact"):
		return
	if _player_node == null or _player_node.is_carrying_keg:
		return   # player already has a keg

	var keg := _spawn_next_keg()
	if keg == null:
		print("[KegStorage] No kegs available.")
		if storage_label:
			storage_label.text = "No kegs ready!"
		return

	# Give keg to player
	if _player_node.has_method("pick_up_keg"):
		_player_node.pick_up_keg(keg)
		_refresh_label()

# ── Keg spawning ──────────────────────────────────────────────────────────────

func _spawn_next_keg() -> Node:
	if keg_scene == null:
		push_error("[KegStorage] keg_scene not assigned in Inspector!")
		return null

	# Try to get a real brew from BrewLog first
	var batch := _find_available_batch()
	var keg: Node = keg_scene.instantiate()

	if batch.is_empty():
		# No real brews yet — make a test keg so the taproom still works
		keg.set("beer_name",         "Test IPA")
		keg.set("beer_style",        "ipa")
		keg.set("beer_abv",          6.2)
		keg.set("total_volume_oz",   1984.0)
		keg.set("current_volume_oz", 1984.0)
		keg.set("keg_id",            "test_keg_%d" % Time.get_ticks_msec())
		keg.set("label_color",       Color(0.20, 0.55, 0.85))
		print("[KegStorage] No real brews found — spawning test keg.")
	else:
		keg.set("beer_name",         batch.get("beer_name", "Unknown"))
		keg.set("beer_style",        batch.get("style", ""))
		keg.set("beer_abv",          batch.get("target_abv", 0.0))
		keg.set("keg_id",            str(batch.get("brew_id", 0)))
		# Volume: default to a sixth-barrel (661 oz ≈ 41 pints) for taproom use
		var oz: float = batch.get("taproom_oz_remaining", 661.0)
		keg.set("total_volume_oz",   oz)
		keg.set("current_volume_oz", oz)
		# Label color from recipe if available
		var recipe = _find_recipe(batch.get("beer_name", ""))
		if recipe and recipe.get("label_color") != null:
			keg.set("label_color", Color(str(recipe["label_color"])))
		# Mark this batch as tapped out from storage
		_tapped_out[batch.get("brew_id", -1)] = oz

	# Add to scene at storage position, then pick_up_keg re-parents
	get_tree().current_scene.add_child(keg)
	keg.global_position = global_position
	return keg

# ── Auto-tap from a tap-list social post ──────────────────────────────────────
# When the taproom opens, put the beers the player DECLARED in their tap-list post
# onto any empty taps — the "sets the ready ones" half of the post. Best-effort: a
# declared beer is tapped only if a real packaged keg for it exists (else it stays a
# promise the player must keg) and a tap is free. Called by taproom_scene on open.
func auto_tap_declared_list() -> void:
	var sm = get_node_or_null("/root/SocialMediaState")
	if sm == null or not ("declared_taplist" in sm):
		return
	var declared: Array = sm.declared_taplist
	if declared.is_empty():
		return

	# Gather empty tap slots and the names already pouring.
	var empty_slots: Array = []
	var on_tap: Dictionary = {}
	for slot in get_tree().get_nodes_in_group("tap_slot"):
		if slot.get("connected_keg") == null:
			empty_slots.append(slot)
		elif slot.has_method("get_beer_name"):
			on_tap[slot.get_beer_name()] = true

	for entry in declared:
		if empty_slots.is_empty():
			break
		var nm: String = str(entry.get("name", ""))
		if nm == "" or on_tap.has(nm):
			continue
		var batch := _find_available_batch_by_name(nm)
		if batch.is_empty():
			continue   # no real keg for it yet — the player still owes this one
		var keg := _spawn_keg_for_batch(batch)
		if keg == null:
			continue
		var slot = empty_slots.pop_front()
		if slot.has_method("snap_loose_keg") and slot.snap_loose_keg(keg):
			on_tap[nm] = true
		else:
			keg.queue_free()   # couldn't connect — don't leak the node

## Like _find_available_batch, but for a specific beer by name — and it returns the
## FRESHEST matching batch (most recent brew_day, tiebreak newest brew_id). So a beer
## you just made / declared straight from the cellar pours dead-fresh (best freshness
## score) instead of an older keg that's been sitting in cold storage.
func _find_available_batch_by_name(beer_name: String) -> Dictionary:
	var bl := get_node_or_null("/root/BrewLog")
	if bl == null:
		return {}
	var best: Dictionary = {}
	var best_key: int = -1
	for batch in bl.all_brews:
		if batch.get("status", "") not in ["Packaged", "On Tap"]:
			continue
		if _tapped_out.has(batch.get("brew_id", -1)):
			continue
		if str(batch.get("beer_name", "")) != beer_name:
			continue
		var key: int = int(batch.get("brew_day", 0)) * 100000 + int(batch.get("brew_id", 0))
		if key > best_key:
			best_key = key
			best = batch
	return best

## Instantiates a keg node for a real BrewLog batch (shared by manual + auto-tap).
func _spawn_keg_for_batch(batch: Dictionary) -> Node:
	if keg_scene == null:
		return null
	var keg: Node = keg_scene.instantiate()
	keg.set("beer_name",         batch.get("beer_name", "Unknown"))
	keg.set("beer_style",        batch.get("style", ""))
	keg.set("beer_abv",          batch.get("target_abv", 0.0))
	keg.set("keg_id",            str(batch.get("brew_id", 0)))
	var oz: float = batch.get("taproom_oz_remaining", 661.0)
	keg.set("total_volume_oz",   oz)
	keg.set("current_volume_oz", oz)
	var recipe = _find_recipe(batch.get("beer_name", ""))
	if recipe and recipe.get("label_color") != null:
		keg.set("label_color", Color(str(recipe["label_color"])))
	_tapped_out[batch.get("brew_id", -1)] = oz
	get_tree().current_scene.add_child(keg)
	keg.global_position = global_position
	return keg

## Finds a packaged batch from BrewLog that hasn't been fully taken yet.
func _find_available_batch() -> Dictionary:
	var bl := get_node_or_null("/root/BrewLog")
	if bl == null:
		return {}
	for batch in bl.all_brews:
		var status: String = batch.get("status", "")
		if status not in ["Packaged", "On Tap"]:
			continue
		var bid: int = batch.get("brew_id", -1)
		if _tapped_out.has(bid):
			continue   # already taken this one
		return batch
	return {}

## Looks up the recipe in RecipeLibrary to get the label_color.
func _find_recipe(beer_name: String) -> Dictionary:
	var rl := get_node_or_null("/root/RecipeLibrary")
	if rl == null:
		return {}
	if rl.has_method("get_recipe"):
		var r = rl.get_recipe(beer_name)
		return r if r is Dictionary else {}
	# Fallback: search recipes array. rl is typed Node, so use the 1-arg
	# Object.get() to read the "recipes" property (NOT Dictionary.get with a default).
	var recipes_arr = rl.get("recipes")
	if recipes_arr is Array:
		for r in recipes_arr:
			if r is Dictionary and r.get("name", "") == beer_name:
				return r
	return {}

# ── Label ─────────────────────────────────────────────────────────────────────

func _refresh_label() -> void:
	if storage_label == null:
		return
	var bl := get_node_or_null("/root/BrewLog")
	if bl == null:
		storage_label.text = "Cold Storage\n[Test keg ready]"
		return
	var available := 0
	for batch in bl.all_brews:
		if batch.get("status", "") in ["Packaged", "On Tap"]:
			if not _tapped_out.has(batch.get("brew_id", -1)):
				available += 1
	if available > 0:
		storage_label.text = "Cold Storage\n%d keg(s) ready" % available
	else:
		storage_label.text = "Cold Storage\n[Test keg ready]"

# ── Proximity ─────────────────────────────────────────────────────────────────

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = true
		_player_node   = body
		if prompt_label:
			prompt_label.text    = "[E] Grab keg"
			prompt_label.visible = true

func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = false
		_player_node   = null
		if prompt_label:
			prompt_label.visible = false
