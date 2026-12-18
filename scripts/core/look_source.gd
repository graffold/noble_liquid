# look_source.gd — resolves where the player's appearance lives.
#
# The creator and the controller both go through here so the package works
# whether you add the PlayerLook autoload or keep the look on your own
# GameManager. Nothing else needs to know which route you chose.
extends RefCounted
class_name LookSource


# Returns the live appearance, creating a default if nothing is set up yet.
static func get_look() -> CharacterAppearance:
	var pl := _node("PlayerLook")
	if pl != null and pl.get("appearance") != null:
		return pl.appearance

	var gm := _node("GameManager")
	if gm != null and gm.get("appearance") != null:
		return gm.appearance

	return CharacterAppearance.new()


# Stores the appearance everywhere that will take it, then fires change signals.
static func set_look(look: CharacterAppearance) -> void:
	if look == null:
		return

	var pl := _node("PlayerLook")
	if pl != null:
		if pl.has_method("set_appearance"):
			pl.set_appearance(look)
		else:
			pl.set("appearance", look)

	var gm := _node("GameManager")
	if gm != null and gm.get("appearance") != null:
		gm.set("appearance", look)
		if gm.has_method("notify_appearance_changed"):
			gm.notify_appearance_changed()
		elif gm.has_signal("appearance_changed"):
			gm.appearance_changed.emit()


# Connects `callable` to whichever change signal exists. Safe to call twice.
static func connect_changed(callable: Callable) -> void:
	for name in ["PlayerLook", "GameManager"]:
		var n := _node(name)
		if n == null:
			continue
		var sig := "changed" if name == "PlayerLook" else "appearance_changed"
		if n.has_signal(sig) and not n.is_connected(sig, callable):
			n.connect(sig, callable)


# Best-effort brewery name for the creator's header — checks the property names
# a brand screen is likely to have used, then gives up gracefully.
static func brewery_name() -> String:
	var gm := _node("GameManager")
	if gm != null:
		var brand = gm.get("brand")
		if brand != null:
			for key in ["brewery_name", "name", "title"]:
				var v = brand.get(key)
				if typeof(v) == TYPE_STRING and not v.is_empty():
					return v
		for key in ["brewery_name", "brewery", "company_name"]:
			var v = gm.get(key)
			if typeof(v) == TYPE_STRING and not v.is_empty():
				return v
	return ""


static func _node(name: String) -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null(name)
	return null
