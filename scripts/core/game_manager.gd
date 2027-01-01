# game_manager.gd — Autoload singleton. Add to Project > Autoload as "GameManager"
extends Node

enum GameState { MAIN_MENU, PLAYING, PAUSED, CUTSCENE, TAPROOM }
enum Borough { MAPLE_MEADOWS, THE_HEIGHTS, CLONEWOOD, VISTA_POINT, CRYSTAL_OASIS }

signal game_paused
signal game_resumed
signal new_day
## Emitted when the brewery flips between brewing and taproom-serving mode.
## Plan A: the taproom is a MODE within main.tscn — we do NOT change scenes.
signal taproom_mode_changed(is_open: bool)
## Emitted whenever brand_color is assigned, so anything already rendering the
## epoxy floor (or other branded surfaces) can repaint live instead of waiting
## for a full rebuild.
signal brand_color_changed(color: Color)

var current_state: int = GameState.MAIN_MENU
var player_name: String = "Brewer"
## The brewery's name (set by the player on a new game; defaults to Liquid Bliss).
## Used to brand home-made malt bags and anywhere the business is named.
var brewery_name: String = "Liquid Bliss"
## Optional separate name for the farm. Blank means "same as the brewery".
var farm_name: String = ""
## The brewery's logo design, authored in the Livery Editor right after naming.
## Stored as a LiveryDesign dictionary (see LiveryDesign.to_dict). Empty until set.
var brewery_logo: Dictionary = {}
## Your own designs for the FESTs you host: { "tent" / "flag" / "arch" / "stage" → LiveryDesign
## dict } (FestLook). A missing piece is plain brewery colour + logo.
var fest_look: Dictionary = {}
## The brewery's BRAND color, chosen in the Livery Editor alongside the logo. Used
## to tint the epoxy brewery floor (and other branded surfaces later). Defaults to a
## brewery teal until the player picks one.
var brand_color: Color = Color(0.20, 0.34, 0.34):
	set(value):
		brand_color = value
		brand_color_changed.emit(value)
## Taproom bar counter + stool look (TaproomBarArt.STYLES: rustic, industrial, pub,
## modern, deco, barrel). Persisted; setting it re-skins the bar live.
signal bar_style_changed(style: String)
var bar_style: String = "rustic":
	set(value):
		bar_style = value
		bar_style_changed.emit(value)
## Taproom BACK WALL decor (TaproomWallDecor): label posters, logo signs, chalkboards.
## Array of item dicts {kind, beer, finish, x, h, size, lamp}. Persisted; emit
## wall_decor_changed after changing it so the wall redraws.
signal wall_decor_changed
var taproom_wall_decor: Array = []
## Cave-sourced taproom decorations (CaveTaproomDecor catalog ids). Persisted.
signal cave_decor_changed
var taproom_cave_decor: Array = []
## Potted plants on the taproom tables + the bar top between seats (TablePlants):
## {spot_id: {plant, pot}}, spot "table:<TableN>" or "bar:<StoolN>" (gap right of that
## stool). Persisted; emit table_plants_changed after changing it.
signal table_plants_changed
var taproom_table_plants: Dictionary = {}
## Brewer's Desk look (BrewersDeskArt): desk / computer / radio picked separately.
## Persisted; setting any of them re-skins the desk live.
signal desk_style_changed
var desk_style: String = "steel":
	set(value):
		desk_style = value
		desk_style_changed.emit()
var computer_style: String = "retro":
	set(value):
		computer_style = value
		desk_style_changed.emit()
var radio_style: String = "tape":
	set(value):
		radio_style = value
		desk_style_changed.emit()
## Saved color swatches the player builds up in the Livery Editor. HTML hex
## strings; most-recent first. Persisted so the palette carries across sessions.
## Defaults match LiveryPalette.STARTER_COLORS (originals + ROYGBIV + house colours).
var livery_palette: Array = [
	"ffffffff", "000000ff", "d4a832ff", "8b1e1eff", "1e5f8bff", "2e7d32ff",
	"ff0000ff", "ff7f00ff", "ffff00ff", "00aa00ff", "0055ffff", "4b0082ff", "8b00ffff",
	"ffa914ff", "f2cf7eff", "fbf5f0ff", "2f5f78ff", "1b3342ff",
	"335757ff", "8c1a1fff", "b5652cff", "8b5a3cff", "ccccd1ff",
]
## Reusable "logos" the player has flattened from layers in the Livery Editor.
## Each entry is { "name": String, "design": <LiveryDesign dict> }. Persisted so
## a saved logo (e.g. the brewery mark) can be dropped onto cans/bottles later.
var saved_logos: Array = []
## Competition award vinyls unlocked by Fest wins and Cup medals. Stamp ids
## such as "award_irish_fest_cup". Persisted; rebuilt from BeerStats on load.
var unlocked_award_stamps: Array = []
## Dash gauge look (CarGauge.DEFAULT_STYLE keys: face, face_color, rim, needle, art_alpha). Edited from the driving pause menu.
var gauge_style: Dictionary = {}
var starting_borough: int = Borough.VISTA_POINT

## The farm's display name — its own name if set, otherwise the brewery's.
func get_farm_name() -> String:
	return farm_name if farm_name.strip_edges() != "" else brewery_name

## How many poured pints can sit staged on the bar at once. Starts small; the
## player upgrades it as the taproom grows busier. Persisted in the save.
var bar_pint_capacity: int = 5

## The bar's SERVING STATION (user 11-09): a black bar mat at the right end of the
## bar where poured pints wait, braced by chrome rails, with no stool in front. Each
## slot is one stool-width and holds PINTS_PER_SERVING_SLOT pints — widening it
## removes a bar seat but lets more pints be poured ahead (1 slot = 5, 2 = 10, …).
## bar_pint_capacity follows it. Persisted.
const PINTS_PER_SERVING_SLOT := 5
const MAX_SERVING_SLOTS := 4
signal serving_slots_changed(slots: int)
var serving_slots: int = 1:
	set(v):
		serving_slots = clampi(v, 1, MAX_SERVING_SLOTS)
		bar_pint_capacity = serving_slots * PINTS_PER_SERVING_SLOT
		serving_slots_changed.emit(serving_slots)

## Raise the bar's staging capacity (a taproom upgrade) = widen the serving station.
func upgrade_bar_capacity(extra: int) -> void:
	serving_slots += maxi(1, ceili(float(extra) / PINTS_PER_SERVING_SLOT))
	print("[GameManager] Serving station %d slot(s) — bar pint capacity %d." % [serving_slots, bar_pint_capacity])

# Set by the title screen's slot picker before switching to main.tscn.
# true = brand-new save, false = loading existing save.
var is_new_game: bool = true
## "fast" | "medium" | "detailed" — chosen on the title screen for a new game.
var new_game_setup_tier: String = "detailed"
## Fast / Medium already applied a starter identity, so main.tscn skips the
## naming → livery → character-creator overlay chain.
var skip_setup_overlays: bool = false
## A new game from the title screen: OG left the bottling and canning lines broken (LineRepair).
var lines_start_broken: bool = false

# ─── Brew-day mini-game accuracy tracking ────────────────────────────────────
# These persist across the current brew so True to Brand can be computed at knockout.
var _last_grain_accuracy: float = 1.0
var _last_hop_accuracy: float = 1.0

func set_last_grain_accuracy(acc: float) -> void:
	_last_grain_accuracy = acc
	print("[GameManager] Grain accuracy set: %.1f%%" % (acc * 100.0))

func get_last_grain_accuracy() -> float:
	return _last_grain_accuracy

func set_last_hop_accuracy(acc: float) -> void:
	_last_hop_accuracy = acc
	print("[GameManager] Hop accuracy set: %.1f%%" % (acc * 100.0))

func get_last_hop_accuracy() -> float:
	return _last_hop_accuracy

func reset_brew_accuracy() -> void:
	_last_grain_accuracy = 1.0
	_last_hop_accuracy = 1.0

func _ready() -> void:
	# TimeManager is an autoload loaded before GameManager (see project.godot order)
	if Engine.has_singleton("TimeManager") or has_node("/root/TimeManager"):
		var tm = get_node_or_null("/root/TimeManager")
		if tm and tm.has_signal("day_changed"):
			tm.day_changed.connect(_on_new_day)
	# Don't auto-start — main_scene.gd on main.tscn calls start_game() when ready.

func start_game() -> void:
	current_state = GameState.PLAYING
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("start_time"):
		tm.start_time()
	var borough_keys = Borough.keys()
	var b_idx = clampi(starting_borough, 0, borough_keys.size() - 1)
	print("[GameManager] Game started. Borough: ", borough_keys[b_idx])

func pause_game() -> void:
	if current_state != GameState.PLAYING:
		return
	current_state = GameState.PAUSED
	get_tree().paused = true
	game_paused.emit()

func resume_game() -> void:
	if current_state != GameState.PAUSED:
		return
	current_state = GameState.PLAYING
	get_tree().paused = false
	game_resumed.emit()

## Called by the taproom sign when the player flips to OPEN.
## Plan A: open the taproom IN PLACE (no scene change). Saves first, flips mode,
## and lets main_scene.gd react (lighting, disable brewing, spawn customers).
func enter_taproom() -> void:
	if current_state != GameState.PLAYING:
		return
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("save_game"):
		ss.save_game()
	current_state = GameState.TAPROOM
	var dp = get_node_or_null("/root/DayPlan")
	if dp and dp.has_method("note_taproom_opened"):
		dp.note_taproom_opened()
	taproom_mode_changed.emit(true)

## Flip back to brewing mode in place. Saves (some kegs/cases may have sold).
func leave_taproom() -> void:
	if current_state != GameState.TAPROOM:
		return
	current_state = GameState.PLAYING
	taproom_mode_changed.emit(false)
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("save_game"):
		ss.save_game()

## True while the brewery is in taproom-serving mode. Interaction scripts check
## this to disable brewing/filtering/crafting while serving.
func is_taproom_mode() -> bool:
	return current_state == GameState.TAPROOM

## Taproom service style, flipped by the wall sign next to the bar:
##   false = TABLE SERVICE  → guests sit and wait; the player visits each table.
##   true  = ORDER AT BAR   → a party's spokesperson comes up to the bar to order.
## Slow night → wait tables; packed → send them to the bar.
var taproom_order_at_bar: bool = false

## Flip the service style. Returns the new value (true = order at bar). Only
## affects parties that arrive AFTER the flip; already-seated guests stay put.
func toggle_taproom_service() -> bool:
	taproom_order_at_bar = not taproom_order_at_bar
	print("[GameManager] Taproom service: %s" % ("ORDER AT BAR" if taproom_order_at_bar else "TABLE SERVICE"))
	return taproom_order_at_bar

## Brewing interaction scripts call this at the top of their open-menu / interact
## entry points. In taproom mode it shows a "can't use" toast and returns true
## (caller should return early). Returns false during normal brewing.
## Kegs/cases do NOT call this — they stay usable while serving.
func block_brewing_if_taproom() -> bool:
	if current_state != GameState.TAPROOM:
		return false
	show_toast("Taproom is open — close it to use brewing equipment.")
	return true

## Lightweight auto-dismissing on-screen message. Replaces any prior toast.
func show_toast(msg: String, seconds: float = 2.0) -> void:
	var root := get_tree().root
	var old := root.get_node_or_null("GameToast")
	if old:
		old.queue_free()
	var layer := CanvasLayer.new()
	layer.name = "GameToast"
	layer.layer = 120
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	var half := 220.0 if msg.length() <= 50 else 400.0   # a long one wraps instead of running off the screen
	panel.offset_left = -half
	panel.offset_right = half
	panel.offset_top = 70
	panel.offset_bottom = 110
	var lbl := Label.new()
	lbl.text = msg
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", Color(1.0, 0.9, 0.55))
	panel.add_child(lbl)
	layer.add_child(panel)
	root.add_child(layer)
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(layer):
		layer.queue_free()

func quit_to_menu() -> void:
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("save_game"):
		ss.save_game()
	current_state = GameState.MAIN_MENU
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")

func _on_new_day(day: int, month: int, year: int) -> void:
	# Tick managers found in the scene tree
	var scene_root = get_tree().current_scene
	if scene_root == null:
		return
	# EmployeeManager was a scene node; staff now live in the StaffRoster
	# autoload and are ticked below with the other autoloads.
	# BrewhouseManager is NOT ticked here: EndDayHud._start_sleep() ticks it
	# itself (after refreshing its tank lists) before calling this, and a second
	# tick would advance every fermentor two days per night.
	for node_path in ["World/Taproom", "World/Farm"]:
		var node = scene_root.get_node_or_null(node_path)
		if node and node.has_method("tick_day"):
			node.tick_day()
	# Tick autoload managers
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_method("tick_day"):
		em.tick_day()
	# Staff: station days, practice, chemistry, cohesion, fulfilment, notices,
	# wages — in that order (see StaffRoster.tick_day).
	var sr = get_node_or_null("/root/StaffRoster")
	if sr and sr.has_method("tick_day"):
		sr.tick_day()
	# Postings mature into applicant pools; filed candidates age out at 6 months.
	var hs = get_node_or_null("/root/HiringState")
	if hs and hs.has_method("tick_day"):
		hs.tick_day()
	# Brewers get stuck and need a hand; lapsed favours cost goodwill.
	var br = get_node_or_null("/root/BrewerRelations")
	if br and br.has_method("tick_day"):
		br.tick_day()
	# Bookkeeping: generate/age the weekly overhead bill (late fees & interest).
	var bk = get_node_or_null("/root/BookkeepingState")
	if bk and bk.has_method("tick_day"):
		bk.tick_day()
