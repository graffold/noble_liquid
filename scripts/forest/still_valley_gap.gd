# still_valley_gap.gd — the one RAVINE through the mountain round the still
# (still_valley.gd), plugged at its inner mouth by an old rockfall grown over
# with brambles. User 12-02: it can ONLY be cleared from the STILL SIDE — from
# the forest you can walk up the ravine and look at it, but there's no shifting
# it from out there. Clearing it ("expand") makes a real forest path into the
# hollow — quicker hauling, but now hikers and the ranger can walk up too.
extends ForestMenuNode

func _ms():
	return get_node_or_null("/root/MoonshineState")

## Is the player on the still's side of the rockfall (inside the hollow)?
func _player_inside() -> bool:
	var pm = get_node_or_null("/root/PlayerMover")
	var p = pm.get("player") if pm else null
	if p == null:
		p = get_tree().get_first_node_in_group("player")
	if p == null or not (p is Node2D):
		return false
	return (p as Node2D).global_position.distance_to(Moonshine.STILL_POS) < Moonshine.VALLEY_RADIUS

func _ready() -> void:
	prompt = "Rockfall"
	zone_size = Vector2(260, 260)   # you can walk up to it from inside the hollow or up the ravine
	super._ready()
	var ms = _ms()
	if ms:
		ms.changed.connect(_sync_prompt)
	_sync_prompt()

func _sync_prompt() -> void:
	var ms = _ms()
	prompt = "Cleared path" if ms and ms.valley_opened else "Rockfall"

func interact_from_manager() -> void:
	var ms = _ms()
	var gm = get_node_or_null("/root/GameManager")
	if ms and not ms.valley_opened and not _player_inside():
		if gm:
			gm.show_toast("A wall of fallen rock grown through with brambles. Whatever's on the other side, you can't shift it from here.", 3.0)
		return
	if ms and not ms.still_found:
		if gm:
			gm.show_toast("Fallen rock and brambles. No way through.", 2.5)
		return
	open_menu()

func _title() -> String:
	return "The ravine"

func _subtitle() -> String:
	return "The one way through the mountain — plugged by an old rockfall."

func _fill(body: VBoxContainer) -> void:
	var ms = _ms()
	if ms.valley_opened:
		body.add_child(_lbl("Cleared. A path runs from the forest into the valley — anyone can walk up to the still now.", 13, Color(0.9, 0.75, 0.55)))
		return
	body.add_child(_lbl("Right now the only way into the hollow is through the cave. Nobody knows the still's here.", 13, Color(0.75, 0.85, 0.85)))
	body.add_child(_lbl("Shift the rockfall from this side and you get a quick path out to the forest — but hikers and the ranger can follow it too (+%d suspicion now, +%d every day after)." % [
			int(Moonshine.SUS_TREE_NEAR), int(Moonshine.SUS_OPEN_PATH_DAY)], 12, Color(1.0, 0.7, 0.45)))
	var why: String = ms.clear_valley_block_reason()
	body.add_child(_btn("Clear the rockfall (%d h · +%d oak from the brambles)" % [int(Moonshine.VALLEY_CLEAR_MINUTES / 60.0), Moonshine.VALLEY_CLEAR_WOOD],
			func(): _do(ms.clear_valley_path(), "Cleared. There's a path to the still now."), why != ""))
