# tree_node.gd — Area2D for a choppable tree (Oak/Cherry/Cork).
#
# Species-specific tool gate: only felling species use this script (the axe).
# Rubber trees are tapped instead — see rubber_tree_node.gd. Registers with
# VesselInteractionManager (scripts/core/vessel_interaction_manager.gd) so E-key
# chopping reuses the same contract as every other world interactable.
#
# Each hit is now a real swing, not a guaranteed tick: pressing E starts a
# ChopSwingHud (a lightweight, NON-pausing power-bar over the player's head —
# see chop_swing_hud.gd for why this deliberately isn't a full-screen modal
# like pour_minigame.gd/glass_blowing_minigame.gd), releasing E locks in
# Miss/Good/Perfect. Miss wastes the swing (still costs time); Good behaves
# like the old flat hit; Perfect gives bonus wood and counts toward
# ChoppingSkill's per-species record.
extends Area2D
class_name TreeNode

@export var node_id: String = ""            # unique within the scene, e.g. "oak_1"
@export var species_label: String = "Oak"
@export var yield_var: String = "oak_wood"   # CraftingInventory key
@export var hits_to_fell: int = 3
@export var yield_per_hit: int = 2
@export var fell_bonus_yield: int = 6        # extra logs on the felling hit
@export var regrow_days: int = 3
## Physical blocking footprint — deliberately smaller than the Visual trunk
## (44x68) and much smaller than the Area2D's own interaction shape (56x56,
## "Col" below), so the player can still walk up close enough to reach E
## without the solid body itself feeling like it starts too far out.
@export var block_size: Vector2 = Vector2(34, 50)
## Sweet-zone half-width (fraction of the Chop Swing HUD's bar, 0..1) — this
## species' own base difficulty. Oak (tough) should be narrower than Cork
## (soft). ChoppingSkill.sweet_zone_bonus() widens this a little further with
## practice, but never erases the difference between species.
@export var sweet_zone_width: float = 0.12

# Time (real in-game minutes) spent per resolved swing — same _spend_time
# convention every other timed action in the game already uses (see
# cave_dig_controller.gd's identical 4-line helper). Chopping used to be the
# one free action in the whole game; this closes that gap.
const CHOP_TIME_MIN: float = 8.0
const PERFECT_YIELD_MULT: float = 1.5

var _hits_taken: int = 0
var _block_shape: CollisionShape2D
var _nearby_player: Node2D = null
var _active_hud: Control = null
var _holding_last_frame: bool = false

@onready var _visual: ColorRect = get_node_or_null("Visual")
@onready var _label: Label = get_node_or_null("Label")

# ── tree life (step 2): every tree has an age (ForestState) ──────────────────
#   Sapling  can't be cut — leave it to grow
#   Young    1 swing, a little wood
#   Mature   as before
#   Old      2 more swings, more wood per swing, a big felling bonus, and long
#            straight beams (oak, cherry) for barrels
# A stump can be dug out (root wood); a dug spot you keep walking stays clear.
const OLD_EXTRA_HITS := 2
const OLD_YIELD_BONUS := 1
const OLD_FELL_MULT := 1.5
const OLD_BEAMS := {"Oak": 2, "Cherry": 1}
var stage: int = ForestState.Stage.MATURE
var _stage_day: int = -999999
var _old_stand: bool = false

func _ready() -> void:
	if node_id == "":
		node_id = "%s_%d" % [species_label.to_lower(), get_instance_id()]
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_old_stand = ForestGround.zone_id(global_position if is_inside_tree() else position) == "oldgrowth"
	_build_solid_block()
	_update_stage()
	_refresh_visual()

func _fs():
	return get_node_or_null("/root/ForestState")

## Re-read this tree's age once a day (cheap to poll).
func _update_stage() -> void:
	var fs = _fs()
	if fs == null:
		return
	var today: int = fs._today()
	if today == _stage_day:
		return
	_stage_day = today
	var st: int = fs.tree_stage(node_id, _old_stand)
	if st != stage:
		stage = st
		var art = get_node_or_null("Art")
		if art and art.has_method("on_stage_changed"):
			art.on_stage_changed()

func is_dug() -> bool:
	var fs = _fs()
	return fs != null and fs.is_dug(node_id)

func display_name() -> String:
	if _is_stump():
		return "%s Stump" % species_label
	match stage:
		ForestState.Stage.SAPLING: return "%s Sapling" % species_label
		ForestState.Stage.YOUNG: return "Young %s" % species_label
		ForestState.Stage.OLD: return "Old %s" % species_label
	return species_label

func eff_hits() -> int:
	match stage:
		ForestState.Stage.YOUNG: return 1
		ForestState.Stage.OLD: return hits_to_fell + OLD_EXTRA_HITS
	return hits_to_fell

func eff_yield_per_hit() -> int:
	match stage:
		ForestState.Stage.YOUNG: return 1
		ForestState.Stage.OLD: return yield_per_hit + OLD_YIELD_BONUS
	return yield_per_hit

func eff_fell_bonus() -> int:
	match stage:
		ForestState.Stage.YOUNG: return 2
		ForestState.Stage.OLD: return int(round(fell_bonus_yield * OLD_FELL_MULT))
	return fell_bonus_yield

## A living tree physically blocks movement (you used to be able to walk
## straight through one) — a StaticBody2D sibling of this Area2D's own
## interaction shape, not a replacement for it. Disabled once felled (see
## _refresh_visual) so a stump doesn't keep blocking the path.
func _build_solid_block() -> void:
	var body := StaticBody2D.new()
	body.name = "SolidBlock"
	add_child(body)
	_block_shape = CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = block_size
	_block_shape.shape = shape
	body.add_child(_block_shape)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_nearby_player = body
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, _prompt())

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		if _nearby_player == body:
			_nearby_player = null
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _is_stump() -> bool:
	var fs = get_node_or_null("/root/ForestState")
	return fs != null and fs.is_felled(node_id)

func _spend_time(minutes: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm._day_timer += (minutes / 1440.0) * float(tm.REAL_SECONDS_PER_DAY)

## VesselInteractionManager only ever calls this on the initial E PRESS (it
## consumes that one event and never forwards the release) — this just STARTS
## a swing if one isn't already running. The actual resolve happens in
## _process() below, watching for the player letting go of E.
func _prompt() -> String:
	if _is_stump():
		return "" if is_dug() else "%s Stump (dig it out)" % species_label
	if stage == ForestState.Stage.SAPLING:
		return "%s Sapling" % species_label
	return "%s Tree" % display_name() if stage != ForestState.Stage.MATURE else "%s Tree" % species_label

func interact_from_manager() -> void:
	if _is_stump():
		_dig_stump()
		return
	if stage == ForestState.Stage.SAPLING:
		var gm0 = get_node_or_null("/root/GameManager")
		if gm0:
			gm0.show_toast("A %s sapling — too young to cut. Give it a season and it's a tree." % species_label.to_lower(), 2.5)
		return
	if _active_hud and is_instance_valid(_active_hud):
		return   # already mid-swing — a second E "press" while holding shouldn't restart it
	_start_swing()

func _start_swing() -> void:
	if _nearby_player == null:
		return
	var hud := ChopSwingHud.new()
	_nearby_player.add_child(hud)
	var skill = get_node_or_null("/root/ChoppingSkill")
	var bonus: float = skill.sweet_zone_bonus() if skill else 0.0
	hud.setup(randf_range(0.2, 0.8), sweet_zone_width + bonus)
	hud.swing_resolved.connect(_on_swing_resolved)
	_active_hud = hud
	# Seed as "already holding" — a very fast tap can already read as released
	# by the next _process() tick, and without this the falling-edge check
	# below would never fire, leaving the HUD stuck open forever.
	_holding_last_frame = true

func _on_swing_resolved(tag: String) -> void:
	if is_instance_valid(_active_hud):
		_active_hud.queue_free()
	_active_hud = null
	_spend_time(CHOP_TIME_MIN)
	var skill = get_node_or_null("/root/ChoppingSkill")
	if skill:
		skill.record_attempt(species_label, tag)
	var gm = get_node_or_null("/root/GameManager")
	if tag == "miss":
		if gm:
			gm.show_toast("Miss — swing again.", 1.0)
		return

	var inv = get_node_or_null("/root/CraftingInventory")
	_hits_taken += 1
	var felling := _hits_taken >= eff_hits()
	var base_amount := eff_yield_per_hit() + (eff_fell_bonus() if felling else 0)
	var amount := int(round(base_amount * PERFECT_YIELD_MULT)) if tag == "perfect" else base_amount
	if inv:
		inv.add(yield_var, amount)
	var beams: int = int(OLD_BEAMS.get(species_label, 0)) if felling and stage == ForestState.Stage.OLD else 0
	if inv and beams > 0:
		inv.add("beam", beams)
	if gm:
		var wood_label: String = yield_var.replace("_", " ").capitalize()
		var swing_word: String = "Perfect swing" if tag == "perfect" else "Hit"
		if felling:
			var extra: String = (" + %d long straight beam%s from the old trunk" % [beams, "" if beams == 1 else "s"]) if beams > 0 else ""
			gm.show_toast("%s! +%d %s%s — %s felled!" % [swing_word, amount, wood_label, extra, display_name()], 2.5)
		else:
			gm.show_toast("%s! +%d %s  (%d/%d hits)" % [swing_word, amount, wood_label, _hits_taken, eff_hits()], 1.2)
	if felling:
		var fs = get_node_or_null("/root/ForestState")
		if fs:
			fs.fell(node_id, ForestState.STUMP_DAYS, global_position)
		# a tree down near the hidden still = less cover (MoonshineState suspicion)
		var msh = get_node_or_null("/root/MoonshineState")
		if msh:
			msh.on_tree_felled(global_position)
		# felled by the creek → it comes down across it as a log crossing (ForestGround)
		var log_msg: String = ForestGround.on_tree_felled(global_position, species_label)
		if log_msg != "" and gm:
			gm.show_toast(log_msg, 3.5)
		_hits_taken = 0
	_refresh_visual()

const POLL_SEC := 0.25
var _poll_t: float = randf() * POLL_SEC   # spread out: ~300 trees share the frames

func _process(delta: float) -> void:
	# Poll for regrowth — there's no signal for "a day passed while I was in
	# another scene", so we just re-check a few times a second.
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL_SEC
		_refresh_visual()
	if _active_hud and is_instance_valid(_active_hud):
		var holding := Input.is_action_pressed("interact")
		if not holding and _holding_last_frame:
			_active_hud.resolve()
		_holding_last_frame = holding

var _was_stump: bool = false
var _clear_day: int = -1

func _refresh_visual() -> void:
	var stump := _is_stump()
	if stump != _was_stump:
		_was_stump = stump
		_stage_day = -999999   # a stump just sprouted (or a tree just fell): re-read the age now
		var art0 = get_node_or_null("Art")
		if art0 and art0.has_method("on_stage_changed"):
			art0.on_stage_changed()
	_update_stage()
	if stump and is_dug():
		_keep_clear_if_walked()
	if _visual:
		_visual.color = Color(0.35, 0.25, 0.15) if stump else Color(0.2, 0.45, 0.15)
	if _label == null:
		_label = get_node_or_null("Label")
	if _label:
		_label.text = "" if (stump and is_dug()) else display_name()
	if _block_shape:
		# a low stump (or a sapling) doesn't block the path, only a real trunk does
		_block_shape.disabled = stump or stage == ForestState.Stage.SAPLING

## A dug-out stump spot you keep walking over (a worn track) doesn't come back.
func _keep_clear_if_walked() -> void:
	var fs = _fs()
	if fs == null:
		return
	var today: int = fs._today()
	if today == _clear_day:
		return
	_clear_day = today
	var ts = get_node_or_null("/root/TrailState")
	if ts and ts.has_method("stage_at") and int(ts.stage_at(global_position)) >= 2:
		fs.keep_clear(node_id)

## E on a stump: dig it out — a bit of root wood, and the spot stays bare a while.
func _dig_stump() -> void:
	if is_dug():
		return
	var fs = _fs()
	if fs == null:
		return
	fs.dig_stump(node_id)
	_spend_time(ForestState.DIG_MINUTES)
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(yield_var, ForestState.DIG_WOOD)
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast("Dug out the %s stump (+%d %s). Squirrels will plant it again in a month or so, unless the spot gets walked." % [
				species_label.to_lower(), ForestState.DIG_WOOD, yield_var.replace("_", " ")], 3.5)
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim:
		vim.unregister(self)
	_refresh_visual()
	var art = get_node_or_null("Art")
	if art:
		art.queue_redraw()
