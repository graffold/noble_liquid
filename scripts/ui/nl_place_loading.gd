class_name NLPlaceLoading
extends CanvasLayer
## A loading screen for each place you walk or drive into (user 12-22: "each
## loading screen should relate to the building they are entering, ex forest can
## be the map the player has drawn"). Mock-ups: the "Loading" boards on the Noble
## Liquid style canvas (13 places).
##
## Same frame everywhere so they flow: the place's name top-left with a line from
## your save under it, a chalk picture of the place in the middle, a Brewer's Tip
## for THAT place on the right, and a loading meter that belongs to the place (the
## trail inks in, the lantern goes down, the bine climbs...).
##
## PlayerMover calls try_go_to() for every scene change it makes. Places it doesn't
## know (and headless test runs) return false, and the caller changes scene the old
## way, so nothing else changes.

const NLS = preload("res://scripts/ui/nl_style.gd")
const Art = preload("res://scripts/ui/nl_place_art.gd")

const READY_AT := 0.9     # loaded: the meter fills to here, then the scene swaps. A big place
                          # freezes the game while it builds itself, so the meter only says
                          # "full" after that (user 12-23: "it just sits there")
const FILL_SPEED := 0.75  # meter per second: even an instant load shows for 1.2 s
const MAX_STEP := 0.25    # seconds: one slow frame can't make the meter jump
const FINISH := 0.25      # seconds to top the meter up once the new place is running
const FADE := 0.4
const CREEP_TOP := 0.85   # the meter heads for this until the load is really done
const CREEP_TAU := 1.6

## scene path → place key (see nl_place_art.gd).
const PLACES := {
	"res://scenes/forest.tscn": "forest",
	"res://scenes/cave.tscn": "cave",
	"res://scenes/main.tscn": "brewery",
	"res://scenes/outside.tscn": "outside",
	"res://scenes/sour_warehouse.tscn": "sour",
	"res://scenes/malt_house.tscn": "malt",
	"res://scenes/hop_nursery.tscn": "nursery",
	"res://scenes/pelletizer.tscn": "pellet",
	"res://scenes/qa_lab.tscn": "qa",
	"res://scenes/tank_farm_cellar.tscn": "tanks",
	"res://scenes/pantry.tscn": "pantry",
	"res://scenes/npc_brewery.tscn": "rival",
	"res://scenes/heights2.tscn": "drive",
	"res://scenes/maple_meadows.tscn": "drive",
	"res://scenes/new_heights.tscn": "drive",
	"res://scenes/heights_campus.tscn": "drive",
	"res://scenes/crystal_oasis.tscn": "drive",
	"res://scenes/main_district.tscn": "drive",
	"res://scenes/mill_district.tscn": "drive",
	"res://scenes/delivery_test_track_3d.tscn": "drive",
	"res://scenes/dirt_lesson.tscn": "drive",
}

const DRIVE_NAMES := {
	"res://scenes/heights2.tscn": "The Heights 2.0",
	"res://scenes/maple_meadows.tscn": "Maple Meadows",
	"res://scenes/new_heights.tscn": "New Heights",
	"res://scenes/heights_campus.tscn": "Heights Campus",
	"res://scenes/crystal_oasis.tscn": "Crystal Oasis",
	"res://scenes/main_district.tscn": "Main District",
	"res://scenes/mill_district.tscn": "Mill District",
	"res://scenes/delivery_test_track_3d.tscn": "The Test Track",
	"res://scenes/dirt_lesson.tscn": "The Dirt Driving Lesson",
}

## [lead-in, name, board colour (or null for the day board), meter label]
const TEXT := {
	"forest":  ["heading into", "Into the Forest", null, "inking the trail..."],
	"cave":    ["climbing down", "Into the Cave", Color("22313B"), "lowering the lantern..."],
	"brewery": ["back inside", "The Brewery", null, "pouring..."],
	"outside": ["stepping outside", "Out in the Yard", null, "the sun's coming round..."],
	"sour":    ["walking into the", "Sour Warehouse", Color("3E3550"), "filling the coolship..."],
	"malt":    ["walking into", "The Malt House", null, "turning the grain..."],
	"nursery": ["into the greenhouse", "Hop Nursery", null, "the bine's climbing..."],
	"pellet":  ["walking into", "The Pelletizer", null, "bagging the pellets..."],
	"qa":      ["walking into", "The QA Lab", null, "counting yeast..."],
	"tanks":   ["heading down to the", "Tank Farm Cellar", null, "counting airlock blips..."],
	"pantry":  ["ducking into", "The Old Pantry", Color("3B2F2A"), "turning up the lantern..."],
	"rival":   ["pulling up to", "A Rival Brewery", null, "pulling into the lot..."],
	"drive":   ["driving out to", "Deliveries", null, "loading the van..."],
}

## Tips that are true for each place (from how the game works).
const TIPS := {
	"forest": [
		"Climb a lookout to sketch more of your map. The higher you stand, the further you see, and summits show the most.",
		"Open your map with M, or up on the D-pad, anywhere in the forest.",
	],
	"cave": [
		"Set a settle plate in a cavern for 15 to 60 minutes, then count colonies after 2 or 3 days. Copper agar holds the junk back so only wild yeast grows.",
		"Each cavern's wild yeast has its own peak season. Air pulled on a peak day gives the beer a much stronger note.",
	],
	"brewery": [],   # uses the general brewing tips in nl_style.gd
	"outside": [
		"Hold Q by your crops to water every growing tile in reach at once.",
	],
	"sour": [
		"Sour stays in sour. The wild yeast lives in the oak and on the gear, so nothing from in here goes near your clean beer.",
		"Sour beer only leaves this building sealed, off the warehouse's own bottling line.",
	],
	"malt": [
		"Load the steep tank and walk away. A batch runs steep, germinate, dry and kiln overnight and is ready the next morning.",
	],
	"nursery": [
		"Cross an XX cone plant with an XY pollen donor. XY males can bank their pollen for later crosses.",
		"When a seedling matures, cull it or release it as your own variety, with a name and a logo.",
	],
	"pellet": [
		"Fresh hop cones are about 75% water. They kiln dry overnight, then go out as whole cones or milled and pressed into T90 pellets.",
	],
	"qa": [
		"Bank some starter wort in the lab before you start a culture. The carboy keeps it ready.",
	],
	"tanks": [
		"Cone tanks hang from the ceiling, so you can walk right under them.",
		"Pitch your yeast at its own temperature. Too warm or too cold and it struggles.",
	],
	"pantry": [
		"The ladder up through the hatch comes out in the still valley. Mind who sees you go up.",
	],
	"rival": [
		"Head to their bar to talk business. You can sell them your malt and hops, and see which fests they're hosting.",
	],
	"drive": [
		"The loop road is the long way round. Cut through the side streets to save time between stops.",
	],
}

var _path: String = ""
var _place: String = ""
var _before_swap: Callable = Callable()
var _shown: float = 0.0
var _progress: float = 0.0
var _level: float = 0.0   # what the meter shows
var _done: bool = false
var _root: Control = null
var _art = null
var _meter = null
var _meter_label: Label = null


## Shows the loading screen for `path` and changes scene when it's loaded.
## Returns false (and does nothing) for a place without its own screen, or in a
## headless run (tests), so the caller can change scene the old way.
## host: the node the screen hangs off. Use an autoload (PlayerMover), NOT the
## tree root: a new child of the root reads as "a new scene arrived".
## before_swap: called just before the scene changes (e.g. snapshot the brewery).
static func try_go_to(tree: SceneTree, path: String, host: Node = null, before_swap: Callable = Callable()) -> bool:
	if not PLACES.has(path):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	var l = load("res://scripts/ui/nl_place_loading.gd").new()
	l._path = path
	l._place = str(PLACES[path])
	l._before_swap = before_swap
	if host != null and host.is_inside_tree():
		host.add_child(l)
	else:
		tree.root.add_child(l)
	return true


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	var err := ResourceLoader.load_threaded_request(_path)
	if err != OK:
		push_warning("[NLPlaceLoading] couldn't start loading %s, changing scene directly" % _path)
		_swap(null)


func _build() -> void:
	var t: Array = TEXT.get(_place, TEXT["brewery"])
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	NLS.dress_backdrop(bg, _place == "sour")
	if t[2] != null:
		bg.color = t[2]

	var lead := Label.new()
	lead.text = str(t[0])
	NLS.chalk_label(lead, NLS.note_font(), 30, NLS.CHALK_SOFT)
	lead.position = Vector2(64, 36)
	_root.add_child(lead)

	var title := Label.new()
	title.text = _title(str(t[1]))
	NLS.chalk_label(title, NLS.title_font(), 64)
	title.position = Vector2(62, 70)
	_root.add_child(title)

	var line := _save_line()
	if line != "":
		var sl := Label.new()
		sl.text = line
		NLS.chalk_label(sl, NLS.hand_font(), 21, NLS.GOLD)
		sl.position = Vector2(66, 156)
		_root.add_child(sl)

	_art = Art.new()
	_art.place = _place
	_art.kind = "art"
	_art.extra = _art_extra()
	_art.position = Vector2(50, 200)
	_art.size = Vector2(780, 440)
	_root.add_child(_art)

	# Right column: the Brewer's Tip card, then the meter under it.
	var right := VBoxContainer.new()
	right.position = Vector2(870, 196)
	right.custom_minimum_size = Vector2(352, 0)
	right.add_theme_constant_override("separation", 10)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(right)
	var card := PanelContainer.new()
	var sb := NLS.box(Color(0, 0, 0, 0), Color(NLS.CHALK_SOFT, 0.7), 2, 18, 20.0, 16.0)
	card.add_theme_stylebox_override("panel", sb)
	right.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)
	var head := Label.new()
	head.text = "Brewer's Tip"
	NLS.chalk_label(head, NLS.header_font(), 32, NLS.GOLD)
	col.add_child(head)
	var tip := Label.new()
	tip.text = _tip()
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(312, 0)
	NLS.chalk_label(tip, NLS.note_font(), 26)
	col.add_child(tip)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	right.add_child(gap)
	_meter_label = Label.new()
	_meter_label.text = str(t[3])
	NLS.chalk_label(_meter_label, NLS.hand_font(), 21, NLS.CHALK_SOFT)
	right.add_child(_meter_label)

	_meter = Art.new()
	_meter.place = _place
	_meter.kind = "meter"
	_meter.custom_minimum_size = Vector2(352, 150)
	right.add_child(_meter)


func _process(delta: float) -> void:
	_shown += delta
	if _done:
		return
	var arr: Array = []
	var st := ResourceLoader.load_threaded_get_status(_path, arr)
	if arr.size() > 0:
		_progress = maxf(_progress, float(arr[0]))
	# Godot's own progress sits near 0.5 and then jumps, so the meter runs on a
	# steady clock that slows near the top, and only the real "loaded" finishes it.
	# A finished load fills smoothly to READY_AT and swaps; _swap() does the rest.
	var creep: float = CREEP_TOP * (1.0 - exp(-_shown / CREEP_TAU))
	var step: float = minf(delta, MAX_STEP) * FILL_SPEED
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		if _level >= READY_AT:
			_swap(ResourceLoader.load_threaded_get(_path) as PackedScene)
			return
		_set_progress(move_toward(_level, READY_AT, step))
		if _level >= READY_AT and _meter_label:
			_meter_label.text = "nearly there..."   # drawn before the swap can freeze
	elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_warning("[NLPlaceLoading] threaded load failed for %s, changing scene directly" % _path)
		_swap(null)
	else:
		var target: float = maxf(creep, _progress * 0.5)
		_set_progress(maxf(_level, minf(target, _level + step)))


func _set_progress(p: float) -> void:
	_level = p
	if _art:
		_art.progress = p
	if _meter:
		_meter.progress = p


func _swap(ps: PackedScene) -> void:
	if _done:
		return
	_done = true
	if _before_swap.is_valid():
		_before_swap.call()
	if ps:
		get_tree().change_scene_to_packed(ps)
	else:
		get_tree().change_scene_to_file(_path)
	# The new place's slow first frames pass here, so the top-up is seen moving.
	for i in 3:
		await get_tree().process_frame
	var tw := create_tween()
	tw.tween_method(_set_progress, _level, 1.0, FINISH)
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(queue_free)


func _tip() -> String:
	var list: Array = TIPS.get(_place, [])
	if list.is_empty():
		list = NLS.TIPS
	return str(list[randi() % list.size()])


func _node(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _title(fallback: String) -> String:
	if _place == "drive":
		return str(DRIVE_NAMES.get(_path, fallback))
	if _place == "rival":
		var n := _rival_name()
		if n != "":
			return n
	return fallback


func _rival_name() -> String:
	var fh := _node("FestHosts")
	if fh == null:
		return ""
	var id: String = str(fh.get("visiting"))
	if id == "" or id == "<null>":
		return ""
	var cat = load("res://scripts/brewtown/npc_brewery_catalog.gd")
	if cat == null:
		return ""
	var b: Dictionary = cat.by_id(id)
	if b.is_empty():
		b = cat.by_name(id)
	return str(b.get("name", ""))


## Extra data the picture needs from your save (e.g. the rival's name).
func _art_extra() -> Dictionary:
	var d := {}
	if _place == "rival":
		d["name"] = _rival_name()
	elif _place == "nursery":
		var ns := _node("NurseryState")
		if ns and ns.has_method("occupied_count"):
			var occ: int = ns.occupied_count()
			d["seedlings"] = occ
	elif _place == "qa":
		var yp := _node("YeastPropagation")
		if yp:
			var g: float = float(yp.get("wort_reserve_gal"))
			d["wort"] = g
	elif _place == "outside":
		var tm := _node("TimeManager")
		if tm:
			var h: int = int(tm.get("hour"))
			d["hour"] = h
		var wm := _node("WeatherManager")
		if wm and wm.has_method("condition_name"):
			var c: String = wm.condition_name()
			d["weather"] = c
	return d


## The line under the place's name, from the player's save. "" = no line.
func _save_line() -> String:
	match _place:
		"forest":
			var fm := _node("ForestMapState")
			if fm and fm.has_method("has_any"):
				var any: bool = fm.has_any()
				if not any:
					return "your map is still blank paper. It fills in as you explore"
				var share: float = fm.revealed_share()
				var seen: Dictionary = fm.get("seen") if fm.get("seen") is Dictionary else {}
				return "your map: %d%% sketched · %d lookout%s found" % [int(round(share * 100.0)), seen.size(), "" if seen.size() == 1 else "s"]
		"cave":
			var cs := _node("CaveState")
			if cs and cs.has_method("discovered_cavern_labels"):
				var found: Array = cs.discovered_cavern_labels()
				if found.is_empty():
					return "headlamp on. No wild yeast caverns found yet"
				return "%d wild yeast cavern%s found" % [found.size(), "" if found.size() == 1 else "s"]
		"outside":
			var wm := _node("WeatherManager")
			if wm and wm.has_method("condition_name") and wm.has_method("current_air_temp_f"):
				var c: String = wm.condition_name()
				var f: float = wm.current_air_temp_f()
				return "%s, %d°F" % [c, int(round(f))]
		"malt":
			var mh := _node("MaltHouseState")
			if mh and mh.has_method("is_busy"):
				var ready: bool = mh.is_ready()
				if ready:
					return "a batch is ready to bag"
				var busy: bool = mh.is_busy()
				if busy:
					var st: String = mh.stage_name()
					return "in the line: %s" % st
				return "the steep tank is empty"
		"pellet":
			var pz := _node("PelletizerState")
			if pz and pz.has_method("is_busy"):
				var ready: bool = pz.is_ready()
				if ready:
					return "a batch is ready to bag"
				var busy: bool = pz.is_busy()
				if busy:
					var st: String = pz.stage_name()
					return "in the line: %s" % st
				return "the line is empty"
		"nursery":
			var ns := _node("NurseryState")
			if ns and ns.has_method("occupied_count") and ns.has_method("slot_count"):
				var occ: int = ns.occupied_count()
				var cap: int = ns.slot_count()
				return "%d of %d benches growing" % [occ, cap]
		"qa":
			var yp := _node("YeastPropagation")
			if yp:
				var g: float = float(yp.get("wort_reserve_gal"))
				return "starter wort banked: %.1f gal" % g
	return ""
