# fest_morning.gd — Autoload "FestMorning".
# Start-of-day Fest / Cup trigger: on the morning of a scheduled competition
# (wake-up OR loading a save already sitting on that day) a modal offers
# Go to Fest / Stay at brewery. Going opens the cross-area beer picker, then
# travels to the host brewery for the Fest Day loop.
extends Node

signal prompted
signal answered(went: bool)

const FI := preload("res://scripts/brewtown/fest_inventory.gd")
const UI := preload("res://scripts/brewtown/fest_morning_ui.gd")

## Day key the player already answered ("year-month-day").
var answered_key := ""
## Beers chosen for today's competition [{brand, style, quality, areas}].
var selected_entries: Array = []
## True after the player chose Go to Fest / Enter Cup today.
var attending := false
var _ui: CanvasLayer = null
var _prompting := false

func reset() -> void:
	answered_key = ""
	selected_entries = []
	attending = false
	_close_ui()

func _tm():
	return get_node_or_null("/root/TimeManager")

func today_key() -> String:
	var tm = _tm()
	if tm == null:
		return ""
	return "%d-%d-%d" % [int(tm.year), int(tm.month), int(tm.day)]

## Today's CUP or FEST: { kind, name, event, host } or {}.
func todays_event() -> Dictionary:
	var tm = _tm()
	if tm == null:
		return {}
	var month := int(tm.month)
	var day := int(tm.day)
	var fest = CupsFestsDatabase.fest_on(month, day)
	if fest != null:
		var host := ""
		var fh = get_node_or_null("/root/FestHosts")
		if fh and fh.has_method("host_of"):
			host = str(fh.host_of(fest.event_name))
		return {"kind": "FEST", "name": str(fest.event_name), "event": fest, "host": host}
	var cup = CupsFestsDatabase.cup_on(month, day)
	if cup != null:
		return {"kind": "CUP", "name": str(cup.event_name), "event": cup, "host": ""}
	return {}

func should_prompt() -> bool:
	if todays_event().is_empty():
		return false
	return answered_key != today_key()

## Show the start-of-day modal if today is a Fest/Cup and the player hasn't answered.
## Safe to call on wake-up and on load-into-event-day.
func prompt_if_needed() -> void:
	if _prompting:
		return
	if not should_prompt():
		return
	# Don't cover the new-game naming prompt.
	var gm = get_node_or_null("/root/GameManager")
	if gm and bool(gm.get("is_new_game")):
		return
	_prompting = true
	_open_ui("prompt")
	prompted.emit()

func skip() -> void:
	answered_key = today_key()
	attending = false
	selected_entries = []
	_push_entries_to_judges()
	_prompting = false
	_close_ui()
	answered.emit(false)

func begin_entry() -> void:
	_open_ui("picker")

## Enter these beers. go = false: a courier takes them and you stay home.
func confirm_go(entries: Array, go := true) -> void:
	answered_key = today_key()
	attending = go
	selected_entries = entries.duplicate(true)
	for e in selected_entries:
		FI.use_up(get_tree(), str(e.get("brand", "")))
	_prompting = false
	_close_ui()
	_push_entries_to_judges()
	answered.emit(go)
	var ev := todays_event()
	if not go:
		var gm0 = get_node_or_null("/root/GameManager")
		if gm0 and gm0.has_method("show_toast"):
			gm0.show_toast("%s is on its way to %s. Results tonight!" % [", ".join(selected_entries.map(func(e): return str(e["brand"]))), str(ev.get("name", "the fest"))], 5.0)
	elif str(ev.get("kind", "")) == "FEST":
		travel_to_fest()
	else:
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast("Entries locked for %s. Judging is tonight." % str(ev.get("name", "the Cup")), 5.0)

func travel_to_fest() -> void:
	var ev := todays_event()
	if ev.is_empty() or str(ev.get("kind", "")) != "FEST":
		return
	var host := str(ev.get("host", ""))
	if host == "":
		return
	if host == "player":
		go_home_fest()
		return
	var fd = get_node_or_null("/root/FestDay")
	if fd and fd.has_method("start_visit"):
		fd.start_visit()
	_go_to_host(host)

## You're hosting: out to the festival on your own lot (this morning, or later through
## the arch on your drive).
func go_home_fest() -> void:
	var fd = get_node_or_null("/root/FestDay")
	if fd and fd.start_hosting():
		_go_to_host("player")

func _go_to_host(host: String) -> void:
	var fh = get_node_or_null("/root/FestHosts")
	if fh:
		fh.visiting = host
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and pm.has_method("go_to"):
		pm.go_to("res://scenes/npc_brewery.tscn", Vector2.ZERO, true)
	else:
		get_tree().change_scene_to_file("res://scenes/npc_brewery.tscn")

func available_beers() -> Array:
	# FestInventory.collect walks BBTs, kegs, cold box, cellar, packaged, and the save cache.
	return FI.collect(get_tree())

## Entries chosen this morning (taken along or sent), or [] on another day.
func entries_for_today() -> Array:
	if answered_key != today_key():
		return []
	return selected_entries

func _push_entries_to_judges() -> void:
	# (FESTs read entries_for_today(); beer on the Comp Entry square still counts too)
	var ct = get_node_or_null("/root/CupTracker")
	if ct and "morning_entries" in ct:
		ct.morning_entries = selected_entries.duplicate(true)

func _open_ui(mode: String) -> void:
	_close_ui()
	_ui = UI.new()
	get_tree().root.add_child(_ui)
	_ui.open_mode(mode)

func _close_ui() -> void:
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	_ui = null

func get_save_data() -> Dictionary:
	return {
		"answered_key": answered_key,
		"selected_entries": selected_entries.duplicate(true),
		"attending": attending,
	}

func load_save_data(data: Dictionary) -> void:
	answered_key = str(data.get("answered_key", ""))
	selected_entries = data.get("selected_entries", [])
	attending = bool(data.get("attending", false))
