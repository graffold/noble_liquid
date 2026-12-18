# player_look.gd — Autoload singleton. Add to Project > Autoload as "PlayerLook".
#
# Holds the player's appearance on its own so nothing in your existing
# GameManager has to change. The character creator writes to it, the
# PlayerController reads from it, and SaveSystem can persist it in one line.
extends Node

signal changed

var appearance: CharacterAppearance = CharacterAppearance.new()

## True once the player has actually built (or loaded) a brewer in the character
## creator. `appearance` always holds a valid default, so the in-game player only
## swaps to the created-look sprite when this is set — old saves and pre-creation
## players keep the hand-authored brewer art.
var customized: bool = false


func set_appearance(look: CharacterAppearance) -> void:
	if look == null:
		return
	appearance = look
	customized = true
	changed.emit()


func notify_changed() -> void:
	changed.emit()


# --- save / load helpers -------------------------------------------------
# In your SaveSystem.save_game() add:      "player_look": PlayerLook.to_dict(),
# In your SaveSystem.load_game() add:      PlayerLook.from_dict(data.get("player_look", {}))

func to_dict() -> Dictionary:
	return appearance.to_dict() if appearance else {}


func from_dict(d: Dictionary) -> void:
	if not (d is Dictionary) or d.is_empty():
		return
	if appearance == null:
		appearance = CharacterAppearance.new()
	appearance.from_dict(d)
	customized = true
	changed.emit()


func has_look() -> bool:
	return appearance != null


func randomise() -> void:
	var look := CharacterAppearance.new()
	look.hairstyle   = _pick(CharacterBuilder.hair_ids())
	look.hat         = _pick(CharacterBuilder.hat_ids())
	look.facial_hair = _pick(CharacterBuilder.facial_hair_ids())
	look.outfit      = _pick(CharacterBuilder.outfit_ids())
	var hair := CharacterBuilder.hair_swatches()
	if not hair.is_empty():
		look.hair_color = Color(hair[randi() % hair.size()]["value"])
	look.shirt_color = _pick_colour("shirt", look.shirt_color)
	look.apron_color = _pick_colour("apron", look.apron_color)
	look.pants_color = _pick_colour("pants", look.pants_color)
	look.shoe_color  = _pick_colour("shoes", look.shoe_color)
	set_appearance(look)


func _pick(list: Array) -> String:
	return "" if list.is_empty() else list[randi() % list.size()]


func _pick_colour(kind: String, fallback: Color) -> Color:
	var list := CharacterBuilder.swatches(kind)
	if list.is_empty():
		return fallback
	return Color(String(list[randi() % list.size()]))
