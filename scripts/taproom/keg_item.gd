# keg_item.gd
#
# Attach to a keg node (StaticBody2D or Node2D) in the taproom.
# Kegs can be picked up by the player and carried to a TapSlot.
#
# HOW TO SET UP IN GODOT:
#   1. Create a scene for each keg (e.g. keg_half_barrel.tscn).
#      Structure: StaticBody2D (root) → Sprite2D + CollisionShape2D + BeerLabel (Label)
#   2. Attach this script to the root.
#   3. In cold storage, kegs are spawned from the brewing system with beer_name
#      and current_volume_oz already set.
#   4. Player picks them up with pick_up_keg() in player.gd (see PLAYER SETUP below).
#
# PLAYER SETUP (add to player.gd):
#   var carried_keg: Node = null
#
#   func pick_up_keg(keg: Node) -> void:
#       carried_keg = keg
#       set_meta("carried_keg", keg)
#       keg.get_parent().remove_child(keg)
#       add_child(keg)
#       keg.position = Vector2(14, -20)   # offset: to the side of the player
#       keg.set_slotted(false)
#
#   func drop_keg(toss: bool = false) -> void:
#       if carried_keg == null:
#           return
#       var keg = carried_keg
#       carried_keg = null
#       if has_meta("carried_keg"):
#           remove_meta("carried_keg")
#       remove_child(keg)
#       get_tree().current_scene.add_child(keg)
#       keg.global_position = global_position + Vector2(0, 28)
#
# COLD STORAGE INTERACTION:
#   The cold storage locker in the taproom has its own Area2D + interact zone.
#   When the player presses [E] near it, it spawns a keg node from the first
#   available keg in SaveSystem/BrewingManager and gives it to the player via pick_up_keg().

extends Node2D

# ── Beer data (set by the brewing/save system when this keg is spawned) ──────

## The name of the beer in this keg (e.g. "Maple Meadows IPA").
var beer_name: String = "Unknown"

## Beer style string (e.g. "ipa", "stout", "pilsner") — used by glassware logic.
var beer_style: String = ""

## ABV percentage (e.g. 6.2).
var beer_abv: float = 0.0

## Total capacity in fluid ounces. Half barrel = 1984 oz. Sixth barrel = 661 oz.
var total_volume_oz: float = 1984.0

## Current volume remaining in fluid ounces.
var current_volume_oz: float = 1984.0

## Internal keg ID so SaveSystem can match it back to the brewing record.
var keg_id: String = ""

## Borough the beer was brewed to match (affects customer satisfaction).
var borough_preference: String = ""

## Player-chosen label color from recipe creation.
## Applied to: keg body color, tap handle visual, cases/6-packs.
var label_color: Color = Color(0.83, 0.66, 0.20)

# ── State ────────────────────────────────────────────────────────────────────

## True while this keg is snapped into a TapSlot (not being carried).
var _is_slotted: bool = false

# ── Visuals ──────────────────────────────────────────────────────────────────

@onready var beer_label: Label       = get_node_or_null("BeerLabel")
@onready var keg_sprite: Node        = get_node_or_null("Sprite2D")
## Small colored swatch shown next to the beer name. ColorRect named "LabelSwatch".
@onready var label_swatch: ColorRect = get_node_or_null("LabelSwatch")

@onready var interact_zone: Area2D = get_node_or_null("InteractZone")

var _player_nearby: bool = false
var _player_node:   Node  = null

func _ready() -> void:
	_apply_label_color()
	_refresh_label()
	if interact_zone:
		interact_zone.body_entered.connect(_on_player_near)
		interact_zone.body_exited.connect(_on_player_left)

func _input(event: InputEvent) -> void:
	# Floor pickup: player presses [E] next to a dropped keg
	if _is_slotted or get_parent() is CharacterBody2D:
		return   # already slotted or being carried — not pickable from floor
	if not _player_nearby or not event.is_action_pressed("interact"):
		return
	if _player_node and _player_node.has_method("pick_up_keg"):
		if not _player_node.is_carrying_keg:
			_player_node.pick_up_keg(self)

func _on_player_near(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = true
		_player_node   = body

func _on_player_left(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = false
		_player_node   = null

# ── Public API ───────────────────────────────────────────────────────────────

## Called by TapSlot when this keg is connected or disconnected.
func set_slotted(value: bool) -> void:
	_is_slotted = value
	# Hide the keg body so only the tap handle art is visible when slotted.
	if keg_sprite:
		keg_sprite.visible = not value
	# Disable floor pickup interact zone while slotted or carried
	if interact_zone:
		interact_zone.monitoring = not value

## Called by TapSlot (taproom bar) — keeps the keg visible on the bar
## but locks it so the player can't accidentally pick it up from the floor.
func attach_to_tap_handle() -> void:
	_is_slotted = true
	if interact_zone:
		interact_zone.monitoring = false
	# Keg stays fully visible sitting on the bar next to the tap

## Reverses attach_to_tap_handle() when the keg is removed from a tap.
func detach_from_tap_handle() -> void:
	_is_slotted = false
	if interact_zone:
		interact_zone.monitoring = true

## Draw oz from the keg. Returns false if not enough beer left.
func draw_oz(oz: float) -> bool:
	if current_volume_oz < oz:
		return false
	current_volume_oz -= oz
	_refresh_label()
	if current_volume_oz <= 0.0:
		_on_empty()
	return true

## Returns how many full pints (16oz) remain.
func pints_remaining() -> int:
	return int(current_volume_oz / 16.0)

## Returns 0.0–1.0 fill fraction.
func fill_fraction() -> float:
	if total_volume_oz <= 0.0:
		return 0.0
	return clamp(current_volume_oz / total_volume_oz, 0.0, 1.0)

# ── Save data (called by SaveSystem) ─────────────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"keg_id":             keg_id,
		"beer_name":          beer_name,
		"beer_style":         beer_style,
		"beer_abv":           beer_abv,
		"total_volume_oz":    total_volume_oz,
		"current_volume_oz":  current_volume_oz,
		"borough_preference": borough_preference,
		"label_color":        label_color.to_html(),
	}

func load_save_data(d: Dictionary) -> void:
	keg_id             = d.get("keg_id",             keg_id)
	beer_name          = d.get("beer_name",          beer_name)
	beer_style         = d.get("beer_style",         beer_style)
	beer_abv           = d.get("beer_abv",           beer_abv)
	total_volume_oz    = d.get("total_volume_oz",    total_volume_oz)
	current_volume_oz  = d.get("current_volume_oz",  current_volume_oz)
	borough_preference = d.get("borough_preference", borough_preference)
	if d.has("label_color"):
		label_color = Color(str(d["label_color"]))
	_apply_label_color()
	_refresh_label()

# ── Internal ─────────────────────────────────────────────────────────────────

func _apply_label_color() -> void:
	# Tint the keg body with the label color (subtle — 50% blend toward the color).
	if keg_sprite and keg_sprite is CanvasItem:
		keg_sprite.modulate = label_color.lerp(Color.WHITE, 0.45)
	# Color the swatch rect next to the name.
	if label_swatch:
		label_swatch.color = label_color

func _refresh_label() -> void:
	if beer_label == null:
		return
	beer_label.text = "%s\n%d pints left" % [beer_name, pints_remaining()]

func _on_empty() -> void:
	print("[KegItem] Keg '%s' is empty." % beer_name)
	# The TapSlot's parent (tap_handle_taproom.gd) listens for has_beer() → false
	# and will gray out the tap handle automatically.
