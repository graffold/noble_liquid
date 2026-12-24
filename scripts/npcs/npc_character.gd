# npc_character.gd — Generic NPC that wanders and can chat
extends CharacterBody2D
class_name NPCCharacter

@export var npc_name: String   = "Villager"
@export var walk_speed: float  = 50.0
@export var dialogue: Array    = ["Hello!", "Nice brewery!", "Love this place."]

## Optional portrait variant PNG (e.g. "beard") — see PortraitLibrary.
@export var portrait_variant: String = ""
## How close the player must be to talk with [E].
@export var talk_radius: float = 90.0

## Which NpcAppearances roster entry dresses this NPC. Empty = use npc_name; if
## neither resolves to a known brewer, the sprite is left as-authored in the scene.
@export var appearance_id: String = ""
## World scale for the built brewer sprite (24 px cell). 2 == a customised player.
@export var sprite_scale: float = 2.0

var _wander_target: Vector2 = Vector2.ZERO
var _wander_timer: float    = 0.0
var _talking: bool          = false
var _visual: AnimatedSprite2D = null
var _facing: String = "down"
var _walk_phase: float = 0.0

## Walk bob — a springy step bounce while moving, so single-frame sheet sprites
## still read as walking. Real leg-cycling comes from a 2nd-pose turnaround later.
const BOB_FREQ: float = 2.4    # step cycles per second
const BOB_AMP: float = 2.5     # px of vertical bounce

func _ready() -> void:
	add_to_group("npc")
	_build_look()
	_pick_wander_target()


## Dress this NPC from the shared CharacterBuilder using its roster look. Finds a
## child AnimatedSprite2D named "Visual" (creates one if absent) so it works whether
## or not the scene authored a sprite node.
func _build_look() -> void:
	var key := appearance_id if appearance_id != "" else npc_name
	var canon := NpcAppearances.canonical(key) if NpcAppearances.has(key) else key
	var slug := PortraitLibrary.slugify(canon)
	_visual = get_node_or_null("Visual") as AnimatedSprite2D

	# Prefer an authored art sheet (res://art/characters/<slug>.png) if present.
	if CharacterSheets.has(slug):
		if _visual == null:
			_visual = AnimatedSprite2D.new()
			_visual.name = "Visual"
			add_child(_visual)
		_visual.sprite_frames = CharacterSheets.frames_for(slug)
		_visual.centered = true
		_visual.offset = CharacterSheets.sprite_offset()
		_visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_visual.scale = Vector2.ONE
		_visual.play("idle_down")
		return

	# Otherwise fall back to the procedural paper-doll.
	if not NpcAppearances.has(key):
		return
	var look := NpcAppearances.look_for(key)
	if _visual == null:
		_visual = AnimatedSprite2D.new()
		_visual.name = "Visual"
		add_child(_visual)
	_visual.sprite_frames = CharacterBuilder.build_frames(look)
	_visual.offset = CharacterBuilder.SPRITE_OFFSET
	_visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_visual.scale = Vector2(sprite_scale, sprite_scale)
	_visual.play("idle_down")


## Drive the built frames from velocity: 4 logical directions (west == east flipped).
func _update_anim() -> void:
	if _visual == null or _visual.sprite_frames == null:
		return
	var moving := velocity.length() > 4.0
	if moving:
		if absf(velocity.x) > absf(velocity.y):
			_facing = "side"
			_visual.flip_h = velocity.x < 0.0
		else:
			_facing = "down" if velocity.y >= 0.0 else "up"
	var anim := ("walk_" if moving else "idle_") + _facing
	if _visual.animation != anim and _visual.sprite_frames.has_animation(anim):
		_visual.play(anim)

func _physics_process(delta: float) -> void:
	if _talking:
		velocity = Vector2.ZERO
		_update_anim()
		_apply_walk_bob(delta)
		return
	_wander_timer -= delta
	if _wander_timer <= 0.0:
		_pick_wander_target()
	if global_position.distance_to(_wander_target) > 8.0:
		velocity = global_position.direction_to(_wander_target) * walk_speed
	else:
		velocity = Vector2.ZERO
	move_and_slide()
	_update_anim()
	_apply_walk_bob(delta)


func _apply_walk_bob(delta: float) -> void:
	if _visual == null:
		return
	if velocity.length() > 4.0:
		_walk_phase += delta * BOB_FREQ * TAU
		_visual.position.y = -absf(sin(_walk_phase)) * BOB_AMP
	else:
		_walk_phase = 0.0
		_visual.position.y = lerpf(_visual.position.y, 0.0, clampf(delta * 12.0, 0.0, 1.0))

func _pick_wander_target() -> void:
	_wander_target = global_position + Vector2(
		randf_range(-80.0, 80.0), randf_range(-80.0, 80.0))
	_wander_timer = randf_range(3.0, 8.0)

## Press [E] near an NPC to talk. Skipped while any menu/dialogue is open so it
## never competes with the panel's own advance input (the tree is paused then,
## which also stops this _unhandled_input from firing — this is a belt-and-braces
## guard for the same-frame case).
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("interact"):
		return
	if MenuStack.is_open() or PortraitDialogue.is_open():
		return
	var player = get_tree().get_first_node_in_group("player")
	if player == null:
		return
	if global_position.distance_to(player.global_position) > talk_radius:
		return
	interact(player)
	get_viewport().set_input_as_handled()

func interact(_player) -> void:
	# First time you talk to a rival brewer, play their scripted first meeting
	# (their eulogy for the OG + borough pitch + a standing-nudging choice).
	var canon := NpcAppearances.canonical(npc_name)
	# A teaching lesson that's ready for this NPC takes priority (Brad's yeast
	# harvest IS his first meeting — see LessonRunner / LessonDatabase).
	var lr = get_node_or_null("/root/LessonRunner")
	if lr and lr.try_start_for_npc(canon, self):
		return
	# Their first meeting IS a lesson that isn't ready yet: don't play the old
	# FirstMeetings scene (it would mark them met and the lesson would never run).
	if lr and lr.gated_visitors().has(canon):
		PortraitDialogue.say(PortraitLibrary.slugify(npc_name),
			["Oh — hi. Can't stop, I'm in the middle of something. Catch you another day."],
			npc_name, portrait_variant)
		return
	var rel = get_node_or_null("/root/BrewerRelations")
	if FirstMeetings.has(canon) and rel != null and rel.has_method("has_met") and not rel.has_met(canon):
		_run_first_meeting(canon)
		return
	if ask_birding():
		return
	if dialogue.is_empty():
		return
	# One random line for now; pass the whole array to walk every line in order.
	var line = dialogue[randi() % dialogue.size()]
	PortraitDialogue.say(PortraitLibrary.slugify(npc_name), line, npc_name, portrait_variant)


## They saw "gone birding" on Lauter and want to know (BirdingTalk). True if they asked.
func ask_birding() -> bool:
	var canon := NpcAppearances.canonical(npc_name)
	if not BirdingTalk.wants_to_ask(self, canon):
		return false
	_run_birding(canon)
	return true


func _run_birding(canon: String) -> void:
	_talking = true
	await BirdingTalk.run(self, canon, npc_name, portrait_variant)
	_talking = false


func _run_first_meeting(canon: String) -> void:
	_talking = true
	PortraitDialogue.say_with_choices(
		PortraitLibrary.slugify(canon),
		FirstMeetings.lines_for(canon),
		canon,
		FirstMeetings.choices_for(canon),
		portrait_variant)
	var id = await PortraitDialogue.choice_made
	FirstMeetings.apply(canon, id)
	_talking = false
