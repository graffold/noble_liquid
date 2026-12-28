# cave_dig_controller.gd — root script of scenes/cave.tscn.
#
# Owns the pixel<->cell mapping and rendering for the diggable cave (data
# lives in CaveState, cave_state.gd). TOP-DOWN (user 11-30): one FLOOR at a
# time seen from above, square tiles. Screen u = col (west→east), screen v =
# DEPTH-1-depth (north is up). Q / tap B digs or climbs DOWN a floor, Z / hold
# B goes UP; the TileMapLayer is repainted for the new floor. Floors are a
# pyramid — the deeper, the wider (CaveState.floor_rect); everything outside a
# floor's rectangle is solid mountain. Flat-colored placeholder art.
extends Node2D

# TEMPORARY testing toggle — set back to true to restore cave-ins. Skips the
# structural-integrity tick entirely (no decay, no collapse to RUBBLE) so
# tunnels never cave in while exploring.
const CAVE_IN_ENABLED := false

# Square tiles (user 11-30). The cave player's collision is a small 28×28
# footprint, so a one-square tunnel fits easily either way.
const CELL_W := 64
const CELL_H := 64
const GRID_ORIGIN := Vector2(60, 60)
const ROCK_ATLAS_TOUGH := Vector2i(7, 0)   # veined rock — Steel Pickaxe
const WATER_ATLAS := Vector2i(8, 0)        # a flooded channel (cave seasons) — solid

# 4 rock shades (light -> dark = soft -> unbreakable, see CaveState.RockHardness)
# plus rubble + the walkable cavern floor tint.
const ROCK_ATLAS_SOFT := Vector2i(0, 0)
const ROCK_ATLAS_MEDIUM := Vector2i(1, 0)
const ROCK_ATLAS_HARD := Vector2i(2, 0)
const ROCK_ATLAS_UNBREAKABLE := Vector2i(3, 0)
const RUBBLE_ATLAS := Vector2i(4, 0)
const CAVERN_ATLAS := Vector2i(5, 0)   # walkable — no collision polygon added for this one
# Any hollow cell with a pipe in it (any part type) glows gold — a path is
# stored in true (col,row,depth) space, so this renders correctly in
# WHICHEVER 2D slice currently contains that cell, including right after a
# Q view-switch. Takes precedence over the cavern tint if both apply.
const PIPED_FLOOR_ATLAS := Vector2i(6, 0)   # walkable — no collision, same as cavern

# Small colored dot shown on any ROCK cell carrying ore (cell.ore_var) so
# players can see what's inside before digging — matches every "var" key
# used across CaveState.ENTRANCE_ORES/MID_ORES/DEEP_ORES. Disappears for
# free the instant the cell is dug (dig() clears ore_var on the resulting
# HOLLOW cell), no extra bookkeeping needed.
const ORE_SPOT_COLORS: Dictionary = {
	"copper": Color(0.80, 0.45, 0.22),
	"quartz": Color(0.88, 0.88, 0.92),
	"iron_ore": Color(0.55, 0.30, 0.22),
	"nickel_ore": Color(0.62, 0.62, 0.58),
	"limestone": Color(0.80, 0.78, 0.68),
	"clay": Color(0.70, 0.42, 0.30),
	"gravel": Color(0.55, 0.55, 0.52),
	"large_stone": Color(0.40, 0.40, 0.40),
	"pebbles": Color(0.60, 0.58, 0.55),
	"tin_ore": Color(0.75, 0.75, 0.80),
	"zinc_ore": Color(0.70, 0.72, 0.65),
	"cobalt_ore": Color(0.20, 0.35, 0.85),
	"manganese_ore": Color(0.78, 0.42, 0.62),   # pinkish — Band 3 only, the bridge metal
	# (12-02) band minerals: batteries, solar, paint
	"malachite": Color(0.2, 0.7, 0.45),
	"ochre": Color(0.8, 0.45, 0.2),
	"graphite": Color(0.15, 0.15, 0.17),
	"bat_guano": Color(0.42, 0.36, 0.26),
	"saltpeter": Color(0.92, 0.92, 0.86),
	"rock_salt": Color(0.95, 0.85, 0.85),
	"gypsum": Color(0.96, 0.90, 0.74),
	"baking_soda": Color(0.98, 0.98, 0.98),
	"calcium_chloride": Color(0.72, 0.86, 0.95),
	"lead_ore": Color(0.42, 0.44, 0.5),
	"silver_ore": Color(0.85, 0.87, 0.92),
	"azurite": Color(0.2, 0.45, 0.95),
	"lithium_ore": Color(0.75, 0.6, 0.85),
	"quartz_crystal": Color(0.9, 0.97, 1.0),
}

# Per-level rock tint — a low-alpha translucent color overlay on every ROCK
# cell, keyed by CaveState.level_of(). Level 1 gets no tint at all (keeps
# today's familiar starting-area look); levels 2-4 shift the palette toward
# a distinct "biome" so crossing a level boundary is immediately obvious.
# Layered ON TOP of the existing hardness-shaded tile — hardness still reads
# via brightness, level reads via hue.
## Each band's rock colour (a modulate on the whole tile layer, so 6000-tile
## deep floors stay cheap). Upper floors are pale and dry.
const BAND_TINTS: Dictionary = {
	0: Color(1.15, 1.08, 0.92),   # upper floors — sun-dried sandstone
	1: Color(1, 1, 1),            # Limestone
	2: Color(0.85, 0.80, 0.78),   # Iron Seams — rusty grey
	3: Color(0.72, 0.88, 1.05),   # Flooded Galleries — cold, wet blue
	4: Color(1.15, 0.78, 0.62),   # Hot Vents — warm red
	5: Color(0.78, 0.66, 0.95),   # Deep Dark — purple
}
const PAD_HOLD_UP_SEC := 0.45   # hold B this long to go UP instead of down

const SUPPORT_TICK_SEC := 1.0
const SUPPORT_CHECK_RADIUS := 4   # 3D radius around the player checked each tick
const BEAM_COST := 2

# Time is the player's real limiting resource here, not health/energy — every
# action spends real in-game minutes off the same clock that governs brewing,
# farming, and the taproom (see scripts/farming/watershed_editor.gd's
# _advance_time for the pattern this reuses). A cave-in is a "risk vs the
# clock" punishment, not a death: clearing rubble costs dramatically more time
# than a normal dig (2 hits x 90 min = 3 hours, matching the intended
# "greedy mining costs you the rest of your day" consequence).
const DIG_TIME_MIN := 15.0
const CLEAN_DIG_TIME_MIN := 10.0   # a well-timed swing (pick_swing.gd)
const BEAM_TIME_MIN := 20.0
const RUBBLE_CLEAR_TIME_MIN := 90.0

# Asphyxiation — deep, gassy pockets (see CaveState.is_gassy) drain this while
# unprotected; hitting 0 is a TIME penalty (blackout, wake at the brewery next
# morning), never health/death. Air Keg is a personal timed resource (crack
# one, it buys ~60s of safe breathing regardless of position) rather than a
# placed prop with a spatial radius — a deliberate simplification to keep this
# pass self-contained; see the plan for the fuller "dropped keg" idea.
const ASPHYX_DRAIN_PER_SEC := 1.0 / 25.0
const ASPHYX_REGEN_PER_SEC := 1.0 / 6.0
const AIR_KEG_DURATION_SEC := 60.0
const AIR_KEG_COST := 1

const PIPE_COST := 1

# ─── Pipe part picker — 1/2/3/4/5 sets which part P places next (STRAIGHT is
# the default/reset so a player who never touches these keys sees zero
# behavior change from before). Each part consumes a distinct inventory item
# (see PIPE_PART_ITEM/PIPE_PART_COST) kept separate from the brewery's own
# t_fitting_part/butterfly_valve_part economy. ELBOW behaves identically to
# STRAIGHT for connectivity (CaveState's BFS doesn't care about declared
# type except VALVE) — it's purely a visual/inventory distinction for a
# corner turn, matching player expectation from the brewery's elbow_90_part.
const PIPE_PART_ITEM := {
	0: "pipe", 1: "cave_t_fitting", 2: "cave_cross_fitting", 3: "cave_valve", 4: "cave_elbow",
}   # keyed by CaveState.PipePartType (STRAIGHT/T_JUNCTION/CROSS_JUNCTION/VALVE/ELBOW)
const PIPE_PART_COST := { 0: 1, 1: 1, 2: 1, 3: 1, 4: 1 }
const PIPE_PART_LABEL := { 0: "Straight", 1: "T-Junction", 2: "Cross-Junction", 3: "Valve", 4: "Elbow" }

# Placeable Air Keg — a real world object alongside the personal instant
# crack above, so the player can build a "base camp" bubble of safe air to
# explore around instead of just a personal countdown. Lasts 3x longer than
# the personal crack (a deliberate camp vs. a quick fix) and has real radius,
# not just a player-attached timer.
const PLACED_KEG_DURATION_SEC := 180.0
const PLACED_KEG_RADIUS_CELLS := 2
const PLACED_KEG_COST := 1

# Changing floors fades the world to black and back (the new floor is
# repainted behind the dark).
const FLOOR_FADE_SEC := 0.22
var _view_transition_rect: ColorRect = null
var _view_transitioning: bool = false

@onready var _world: Node2D = get_node("World")
@onready var _layer: TileMapLayer = get_node_or_null("World/TileLayer")
@onready var _exit_door = get_node_or_null("World/ExitDoor")

var _source_id: int = -1
var _tick_accum: float = 0.0

## The floor (CaveState row) currently shown. Every way into the cave lands on
## Floor 1 (the mouth, the back exit and the pantry door are all there).
var _floor: int = 2
var _pad_b_held: float = -1.0   # >= 0 while a pad B press is being timed (tap = down, hold = up)

var _status_label: Label
var _ore_dots: Dictionary = {}       # Vector2i(u,v) -> Color, for the visible floor (drawn by _ore_layer)
var _ore_layer: Node2D = null
var _gallery_layer: Node2D = null   # stored pallets in a Band 3 cold gallery (CaveFreight)
var _season_layer: Node2D = null    # cave seasons: channels, mud seams, the waterfall, wall bloom
var _shaft_visuals: Dictionary = {}  # Vector2i(u,v) -> Node2D (hole down / ladder up)
var _lift_area: Area2D = null        # the mine lift on this floor (E inside it opens LiftMenu)
var _lift_visual: Node2D = null
var _player_in_lift: bool = false
var _lift_label: Label = null
var _beam_visuals: Dictionary = {}   # Vector2i(u,v) -> Node2D (timber-frame marker), only for the visible slice
var _pipe_visuals: Dictionary = {}   # Vector2i(u,v) -> ColorRect (thin pipe segment), only for the visible slice
var _ore_spot_visuals: Dictionary = {}   # Vector2i(u,v) -> ColorRect (small colored dot), only for the visible slice
var _level_tint_visuals: Dictionary = {}   # Vector2i(u,v) -> ColorRect (per-level rock tint), only for the visible slice
var _corner_visuals: Dictionary = {}   # Vector2i(u,v) -> ColorRect (white glow overlay), only for the visible slice
var _keg_visuals: Dictionary = {}   # placed_kegs() index -> Node2D (keg prop + safe-air bubble), only for the visible slice
var _dig_indicator: Polygon2D   # red triangle — always points at whichever cell E would dig next
var _cave_map: CanvasLayer = null   # persistent bottom-left widget, created once in _ready(); Tab toggles .visible
var _exit_glow: Control = null   # gold "sunlight" radial glow over the exit door
var _exit_visual: Node2D = null   # rocky archway + dark opening shape, so it actually reads as a cave mouth
var _exit_cell3: Vector3i = Vector3i.ZERO   # (col,row,depth) the exit door actually sits at
var _showing_exit_path: bool = false   # M toggles a breadcrumb trail back to the exit
var _exit_path_cells: Array = []   # cached CaveState.shortest_hollow_path() result, current -> exit
var _exit_path_last_from: Vector3i = Vector3i(-99999, -99999, -99999)   # recompute only when this changes
var _water_pipe_visuals: Dictionary = {}   # Vector2i(u,v) -> Node2D (the old iron pipe from the limestone spring)
var _spring_art: Node2D = null   # WaterSourceArt "limestone" cave pool at CaveState.SPRING_CELL (once found)
var _back_exit_door: Area2D = null   # SceneDoor -> the forest beside the still (only once the spring is found)
var _back_exit_visual: Node2D = null
var _pantry_door: Area2D = null       # the OG's pantry, off the crawlway (user 11-26)
var _pantry_visual: Node2D = null
var _spring_pump: Area2D = null      # the pump station at the spring (spring_pump.gd)
var _spring_hint_cooldown: float = 0.0
var _exit_path_visuals: Dictionary = {}   # Vector2i(u,v) -> ColorRect, only for the visible slice (same pattern as _corner_visuals)

# Per-session only (not saved) — resets each time you enter the cave, same as
# view mode.
var _asphyx: float = 1.0
var _air_keg_timer: float = 0.0
var _passed_out: bool = false   # guards against re-triggering mid-scene-change
var _pending_pipe_part: int = 0   # CaveState.PipePartType.STRAIGHT — which part P places next
## Which rotation option (see CaveState.port_options_for) the keyboard flow
## will use for Elbow/T-Junction/Cross-Junction — R cycles this. Straight/
## Valve ignore it (their ports are always just src+-src, nothing to choose).
var _pending_pipe_rotation: int = 0

func _ready() -> void:
	if _layer == null:
		push_warning("[CaveDigController] World/TileLayer not found — cave will render nothing.")
		return
	var cs0 = get_node_or_null("/root/CaveState")
	if cs0:
		_floor = cs0.ENTRY_ROW
		if int(cs0.arrive_row) >= 0:   # came in through the back exit (Upper Level 2)
			_floor = int(cs0.arrive_row)
			cs0.arrive_row = -1
	_layer.position = GRID_ORIGIN
	_layer.tile_set = _build_tileset()
	_ore_layer = Node2D.new()
	_ore_layer.name = "OreDots"
	_ore_layer.z_index = 1
	_ore_layer.draw.connect(_draw_ore_dots)
	_world.add_child(_ore_layer)
	_gallery_layer = Node2D.new()
	_gallery_layer.name = "FreightGallery"
	_gallery_layer.z_index = 3
	_gallery_layer.draw.connect(_draw_gallery)
	_world.add_child(_gallery_layer)
	_season_layer = Node2D.new()
	_season_layer.name = "SeasonLayer"
	_season_layer.z_index = 2
	_season_layer.draw.connect(_draw_seasons)
	_world.add_child(_season_layer)
	var tmd = get_node_or_null("/root/TimeManager")
	if tmd and tmd.has_signal("day_changed"):
		tmd.day_changed.connect(func(_a = 0, _b = 0, _c = 0): _paint_all())
	var cfr = get_node_or_null("/root/CaveFreight")
	if cfr and cfr.has_signal("changed"):
		cfr.changed.connect(_gallery_layer.queue_redraw)
	# barrel racks, chimneys + draft doors (CaveCellarState) drawn over the floor
	var cellar := Node2D.new()
	cellar.name = "CellarOverlay"
	cellar.set_script(load("res://scripts/cave/cellar_overlay.gd"))
	cellar.set("ctrl", self)
	_world.add_child(cellar)
	var cs_t = get_node_or_null("/root/CaveState")
	if cs_t and cs_t.has_method("start_trip"):
		cs_t.start_trip()   # this trip's finds (a blackout drops some)
	_build_exploring()
	_build_status_label()
	_build_lift()
	_paint_all()
	_update_floor_props()
	_update_status_label()
	_refresh_placed_keg_visuals()
	_dig_indicator = _make_dig_indicator()
	_world.add_child(_dig_indicator)
	if _exit_door:
		var exit_uv := world_to_uv(_exit_door.position)
		_exit_cell3 = _cell3(exit_uv.x, exit_uv.y)
		_exit_glow = _make_exit_glow()
		_world.add_child(_exit_glow)
		_exit_visual = _make_exit_visual()
		_world.add_child(_exit_visual)
		_update_exit_glow_visibility()
	_cave_map = CaveMapView.new()
	_cave_map.controller = self
	_cave_map.visible = true   # auto-shown on entering the cave; Tab closes/reopens it
	add_child(_cave_map)

	var cs = get_node_or_null("/root/CaveState")
	if cs and not cs.cell_changed.is_connected(_on_cell_changed):
		cs.cell_changed.connect(_on_cell_changed)
	if cs and not cs.pipes_changed.is_connected(_on_pipes_changed_vents):
		cs.pipes_changed.connect(_on_pipes_changed_vents)
		_yeast_all_shut = cs.all_yeast_valves_shut()
	add_to_group("leave_guard")   # SceneDoor asks leave_warning() before the player leaves
	_place_landmark(cs, "GoldPan1", cs.pool_room_center() if cs else Vector3i.ZERO)
	_place_landmark(cs, "Cellar1", cs.cellar_room_center() if cs else Vector3i.ZERO)
	_build_back_exit()
	_build_pantry_door()
	_refresh_spring_features()
	_resume_theo.call_deferred()
	_continue_pending_vent_routes.call_deferred()

	# Godot's default CharacterBody2D.safe_margin (0.08px) is far too tight for
	# sliding along a wall built from many abutting per-tile collision
	# polygons — together with the seam padding above, this is the standard
	# fix for the "internal edge" jankiness/hitching Godot is known for on
	# tile-grid collision. Scoped to just the cave's own Player instance so it
	# doesn't change movement feel anywhere else in the game.
	var player := _player_node()
	if player and player is CharacterBody2D:
		player.safe_margin = 1.5

## GoldPan1/Cellar1 are already in the scene — snap them onto the generated
## room centers on Floor 1 instead of hand-picked pixels.
func _place_landmark(cs, node_name: String, cell: Vector3i) -> void:
	if cs == null:
		return
	var n: Node2D = get_node_or_null("World/" + node_name)
	if n:
		n.global_position = uv_to_world_center(_uv_of(cell))

## Things that only exist on Floor 1 (the mouth, the manifold, the pool, the
## cellar room) hide + stop triggering on every other floor; the floor's
## background, the band colour and the lift follow the current floor.
const ENTRY_FLOOR_NODES := ["ExitDoor", "ExitLbl", "CaveEntranceManifold", "GoldPan1", "Cellar1", "Title", "Subtitle"]

func _update_floor_props() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var on_entry: bool = _floor == cs.ENTRY_ROW
	for nm in ENTRY_FLOOR_NODES:
		var n = get_node_or_null("World/" + nm)
		if n == null:
			continue
		n.visible = on_entry
		if n is Area2D:
			n.set_deferred("monitoring", on_entry)
			n.set_deferred("monitorable", on_entry)
	var bg: ColorRect = get_node_or_null("World/Floor")
	if bg:
		var r: Rect2i = cs.floor_rect(_floor)
		var tl := uv_to_world_center(_uv_of(Vector3i(r.position.x, _floor, r.end.y - 1))) - Vector2(CELL_W, CELL_H) / 2.0
		bg.position = tl
		bg.size = Vector2(r.size.x * CELL_W, r.size.y * CELL_H)
	# the forklift, its pallet + the Freight Lift only exist on the Main Entrance Floor
	for n in get_tree().get_nodes_in_group("entry_floor_only"):
		n.visible = on_entry
		if n is CollisionObject2D:
			n.set_deferred("process_mode", Node.PROCESS_MODE_INHERIT if on_entry else Node.PROCESS_MODE_DISABLED)
	if _gallery_layer:
		_gallery_layer.queue_redraw()
	var band: int = 0 if _floor < cs.ENTRY_ROW else cs.band_of_row(_floor)
	_layer.modulate = BAND_TINTS.get(band, Color(1, 1, 1))
	_update_exit_glow_visibility()
	_refresh_spring_features()
	_refresh_lift()

# ─── TileSet (procedural — no external art) ──────────────────────────────────
func _build_tileset() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(CELL_W, CELL_H)
	ts.add_physics_layer()

	var img := Image.create(CELL_W * 9, CELL_H, false, Image.FORMAT_RGBA8)
	img.fill_rect(Rect2i(CELL_W * 8, 0, CELL_W, CELL_H), Color(0.16, 0.34, 0.55))   # WATER_ATLAS
	for i in 4:
		for x in range(6, CELL_W - 6):
			img.set_pixel(CELL_W * 8 + x, 10 + i * 14 + int(round(sin(float(x) * 0.3 + i) * 2.0)), Color(0.45, 0.65, 0.85))
	# TOUGH: near-black rock shot through with pale blue-grey veins
	img.fill_rect(Rect2i(CELL_W * 7, 0, CELL_W, CELL_H), Color(0.13, 0.13, 0.16))
	for i in 5:
		var y0: int = 8 + i * 12
		for x in CELL_W:
			var y: int = clampi(y0 + int(round(sin(float(x) * 0.21 + i * 1.7) * 3.0)), 0, CELL_H - 2)
			img.set_pixel(CELL_W * 7 + x, y, Color(0.45, 0.52, 0.62))
			img.set_pixel(CELL_W * 7 + x, y + 1, Color(0.32, 0.36, 0.44))
	img.fill_rect(Rect2i(0, 0, CELL_W, CELL_H), Color(0.48, 0.45, 0.42))         # ROCK_ATLAS_SOFT
	img.fill_rect(Rect2i(CELL_W, 0, CELL_W, CELL_H), Color(0.35, 0.32, 0.30))    # ROCK_ATLAS_MEDIUM (today's rock color)
	img.fill_rect(Rect2i(CELL_W * 2, 0, CELL_W, CELL_H), Color(0.20, 0.18, 0.17)) # ROCK_ATLAS_HARD
	img.fill_rect(Rect2i(CELL_W * 3, 0, CELL_W, CELL_H), Color(0.07, 0.065, 0.06)) # ROCK_ATLAS_UNBREAKABLE
	img.fill_rect(Rect2i(CELL_W * 4, 0, CELL_W, CELL_H), Color(0.30, 0.18, 0.14)) # RUBBLE_ATLAS
	img.fill_rect(Rect2i(CELL_W * 5, 0, CELL_W, CELL_H), Color(0.22, 0.5, 0.38))  # CAVERN_ATLAS
	img.fill_rect(Rect2i(CELL_W * 6, 0, CELL_W, CELL_H), Color(0.40, 0.34, 0.25)) # PIPED_FLOOR_ATLAS — a worn tan floor, so the pipe on it stands out (user 12-21)
	var tex := ImageTexture.create_from_image(img)

	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = Vector2i(CELL_W, CELL_H)
	var rock_coords := [ROCK_ATLAS_SOFT, ROCK_ATLAS_MEDIUM, ROCK_ATLAS_HARD, ROCK_ATLAS_UNBREAKABLE, ROCK_ATLAS_TOUGH]
	for coord in rock_coords:
		atlas.create_tile(coord)
	atlas.create_tile(RUBBLE_ATLAS)
	atlas.create_tile(CAVERN_ATLAS)        # walkable floor tint — no collision added below
	atlas.create_tile(PIPED_FLOOR_ATLAS)   # walkable — no collision added below
	atlas.create_tile(WATER_ATLAS)         # flooded channel — collides

	_source_id = ts.add_source(atlas)

	var half_w := float(CELL_W) / 2.0
	var half_h := float(CELL_H) / 2.0
	# Padded a couple px past the tile's true edge so adjacent rock tiles'
	# collision polygons overlap slightly instead of touching exactly
	# edge-to-edge. Zero-gap abutting rectangles are the classic Godot/Box2D
	# "internal edge" seam — a CharacterBody2D sliding along a wall built from
	# many stacked tile colliders can catch on the seam between two tiles even
	# though it looks like one flat wall, producing the janky little
	# hitches/jumps players feel moving through the cave's corridors. The
	# overlap is invisible (the drawn tile art is still exactly CELL_W/CELL_H)
	# and harmless for solid rock.
	var COLLISION_SEAM_PAD := 3.0
	var poly := PackedVector2Array([
		Vector2(-half_w - COLLISION_SEAM_PAD, -half_h - COLLISION_SEAM_PAD),
		Vector2(half_w + COLLISION_SEAM_PAD, -half_h - COLLISION_SEAM_PAD),
		Vector2(half_w + COLLISION_SEAM_PAD, half_h + COLLISION_SEAM_PAD),
		Vector2(-half_w - COLLISION_SEAM_PAD, half_h + COLLISION_SEAM_PAD),
	])
	for coord in rock_coords + [RUBBLE_ATLAS, WATER_ATLAS]:
		var td := atlas.get_tile_data(coord, 0)
		td.add_collision_polygon(0)
		td.set_collision_polygon_points(0, 0, poly)

	return ts

func _rock_atlas_for(hardness: int) -> Vector2i:
	match hardness:
		1: return ROCK_ATLAS_MEDIUM
		2: return ROCK_ATLAS_HARD
		3: return ROCK_ATLAS_UNBREAKABLE
		4: return ROCK_ATLAS_TOUGH
		_: return ROCK_ATLAS_SOFT

# No hand-built walls: _paint_all() paints a one-square ring of the mountain's
# solid edge round every floor, and those tiles collide like any rock.

# ─── Status banner ────────────────────────────────────────────────────────────
func _build_status_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6))
	_status_label.position = Vector2(16, 16)
	# PadUI swaps these on a controller: tap/hold B for down/up, D-pad ▲ + right stick for the map
	_status_label.set_meta("pad_prompts", {"Q: down · Z: up": "B: down · hold B: up",
			"X: strike it · C: tune it": "Hold RB: tune and strike it",
			"Tab: map (drag it to turn)": "D-pad ▲: map (right stick turns it, RT/LT zoom)"})
	layer.add_child(_status_label)
	# the right stick turns the cube map here, not PadUI's pointer
	add_to_group("pad_right_stick_camera")
	_build_pipe_legend(layer)

	_build_view_transition_overlay()

# ─── Exploring (user 12-28): the fog, clues to the wild yeast, the Echo Fork ──
# What you know lives in CaveState.explore; these nodes draw it.
const NOWHERE := Vector3i(-99999, -99999, -99999)
var _fog: ColorRect = null         # cave_fog.gd
var _rock_marks: Node2D = null     # cave_marks.gd — cracks + yeast bloom
var _pick_swing: Node2D = null     # pick_swing.gd
var _echo_rings: Node2D = null     # echo_fork.gd
var _look_cell: Vector3i = NOWHERE   # where the lamp last looked from
var _fog_floor: int = -1
var _smell: Dictionary = {}        # the wild yeast you can smell here (CaveExplore.smell_at)
var _smelled: Dictionary = {}      # cavern id -> strongest stage already told
var _pad_rb_held: float = -1.0     # >= 0 while RB is down

func _build_exploring() -> void:
	_fog = preload("res://scripts/cave/cave_fog.gd").new()
	_rock_marks = preload("res://scripts/cave/cave_marks.gd").new()
	_pick_swing = preload("res://scripts/cave/pick_swing.gd").new()
	_echo_rings = preload("res://scripts/cave/echo_fork.gd").new()
	for n in [_rock_marks, _pick_swing, _fog, _echo_rings]:
		n.ctrl = self
		_world.add_child(n)
	_world.move_child(_rock_marks, _layer.get_index() + 1)   # on the rock, under the player's feet

## Each new square: the lamp lights what it can reach, and you sniff the air.
func _look_around() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _player_node() == null:
		return
	var here := current_true_cell()
	if here == _look_cell:
		return
	_look_cell = here
	if _fog_floor != _floor:
		_fog_floor = _floor
		_fog.show_floor(_floor)
		_echo_rings.clear()
	var radius: float = cs.explore.lamp_radius(_floor)
	_fog.light(cs.explore.look_from(here, radius), radius)
	_smell = cs.explore.smell_at(here)
	if _smell.is_empty() or int(_smell["stage"]) <= int(_smelled.get(_smell["id"], 0)):
		return
	_smelled[_smell["id"]] = int(_smell["stage"])
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast(cs.explore.smell_text(_smell), 3.5)

func strike_echo_fork() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or gm == null or _view_transitioning or not _echo_rings.ready_to_strike():
		return
	var ex = cs.explore
	var item: String = ex.fork()
	if item == "":
		gm.show_toast("You need an Echo Fork for that. Make one at the metal shop: 4 copper + 1 plank.", 3.0)
		return
	var here := current_true_cell()
	var echoes: Array = ex.listen(here)
	var yeast: bool = ex.tuning == ex.YEAST
	var reach: float = ex.FORKS[item]["yeast" if yeast else "metal"]
	_echo_rings.ring(here, echoes, reach, _echo_rings.YEAST_COLOR if yeast else ORE_SPOT_COLORS[ex.tuning].lightened(0.35), item)
	_spend_time(_echo_rings.STRIKE_MIN)
	if echoes.is_empty():
		gm.show_toast("The fork hums and fades. No %s within reach." % ex.tuning_name().to_lower(), 2.5)
	elif yeast and _cave_map and is_instance_valid(_cave_map):
		_cave_map.refresh_terrain()   # what it heard is on the map now

func open_echo_menu() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var ms = get_node_or_null("/root/MenuStack")
	if cs == null or _view_transitioning or (ms and ms.is_open()):
		return
	if cs.explore.fork() == "":
		strike_echo_fork()   # says how to get one
		return
	var m := EchoForkMenu.new()
	m.name = "EchoForkMenu"
	m.ctrl = self
	get_tree().current_scene.add_child(m)

# ─── Pipe legend (user 12-23: "easy for the player to know which pipe is
# which") — top-right, each row a short run of the real pipe art beside its
# name. Shows once the player has laid a yeast vent or an air pipe.
const LEGEND_W := 272.0
var _pipe_legend: PanelContainer = null

func _build_pipe_legend(hud: CanvasLayer) -> void:
	var panel := PanelContainer.new()
	panel.name = "PipeLegend"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.offset_left = -LEGEND_W - 16.0
	panel.offset_right = -16.0
	panel.offset_top = 16.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN   # grows left, never off the screen
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.1, 0.16, 0.86)
	sb.border_color = Color(0.78, 0.62, 0.32)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(7)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	var title := Label.new()
	title.text = "PIPES"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.9, 0.78, 0.5))
	box.add_child(title)
	box.add_child(_legend_row("yeast", "Yeast vent", "silver duct", Color(0.85, 0.87, 0.9)))
	box.add_child(_legend_row("air", "Air pipe", "blue", CavePipeRoles.color_for_role(CavePipeRoles.ROLE_AIRFLOW)))
	box.add_child(_legend_row("water", "Water pipe", "rusty brown", WATER_PIPE_HILITE))
	panel.visible = false
	hud.add_child(panel)
	_pipe_legend = panel

## One legend row: a 64-px run of that pipe's art, then its name.
func _legend_row(kind: String, name_txt: String, look: String, col: Color) -> Control:
	var row := HBoxContainer.new()
	row.name = "Legend_" + kind
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sw := Control.new()
	sw.custom_minimum_size = Vector2(64, 30)
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sw.clip_contents = true
	var mid := Vector2(32, 15)
	match kind:
		"yeast":
			if VentArt.has_art():
				var d := VentArt.make_duct([Vector2i(1, 0), Vector2i(-1, 0)], false, false, 0)
				d.position = mid
				sw.add_child(d)
		"air":
			if VentArt.has_air_art():
				var a := VentArt.make_air_pipe([Vector2i(1, 0), Vector2i(-1, 0)], false, false, 0, col)
				a.position = mid
				sw.add_child(a)
		"water":
			var ln := Line2D.new()
			ln.width = 7.0
			ln.default_color = WATER_PIPE_COLOR
			ln.points = PackedVector2Array([Vector2(0, 15), Vector2(64, 15)])
			sw.add_child(ln)
			var hl := Line2D.new()
			hl.width = 2.0
			hl.default_color = WATER_PIPE_HILITE
			hl.points = PackedVector2Array([Vector2(0, 13), Vector2(64, 13)])
			sw.add_child(hl)
	row.add_child(sw)
	var lbl := Label.new()
	lbl.text = "%s  (%s)" % [name_txt, look]
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", col.lightened(0.2))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	return row

func _refresh_pipe_legend() -> void:
	if _pipe_legend == null or not is_instance_valid(_pipe_legend):
		return
	var cs = get_node_or_null("/root/CaveState")
	_pipe_legend.visible = cs != null and (not (cs.piped_cells(cs.LAYER_VENT) as Array).is_empty() or not (cs.piped_cells() as Array).is_empty())

## Full-screen black used to fade between floors (_change_floor) — masks the
## tile-grid repaint. Below CaveMapView's layer so the map stays visible.
func _build_view_transition_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 45
	add_child(layer)
	_view_transition_rect = ColorRect.new()
	_view_transition_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_view_transition_rect.anchor_right = 1.0
	_view_transition_rect.anchor_bottom = 1.0
	_view_transition_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_view_transition_rect)

## "Pipes here: …" for the square you stand on (user 12-23: easy to know
## which pipe is which) — the yeast vent, the air pipe, the water pipe.
func pipes_here_text(c: Vector3i) -> String:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return ""
	var names: Array = []
	if cs.is_piped(c.x, c.y, c.z, cs.LAYER_VENT):
		names.append("Yeast vent (silver duct)")
	if cs.is_piped(c.x, c.y, c.z):
		var role: String = CavePipeRoles.role_for_cell(cs, c)
		var t := _pipe_role_text(role)
		names.append(t.substr(0, 1).to_upper() + t.substr(1) if role != "" else "Pipe")
	if cs.is_water_pipe_cell(c.x, c.y, c.z):
		names.append("Water pipe (rusty brown)")
	if names.is_empty():
		return ""
	return "Pipes here: " + "  +  ".join(names) + "  (click one, or V: its menu)"

func _update_status_label() -> void:
	if _status_label == null:
		return
	var here := current_true_cell()
	var cs_lvl = get_node_or_null("/root/CaveState")
	if cs_lvl == null:
		return
	var band: int = cs_lvl.band_of_row(_floor)
	var floor_txt: String = "%s  —  %s" % [cs_lvl.floor_name(_floor), "the upper floors" if _floor < cs_lvl.ENTRY_ROW else "Band %d: %s" % [band, cs_lvl.band_name(band)]]
	var pos_txt := "Position: Col %d, Depth %d  ·  above you: %s" % [here.x, here.z, cs_lvl.surface_above(here.x, here.z)]
	var air_txt: String
	if _air_keg_timer > 0.0:
		air_txt = "Air Keg active (%ds left)" % int(ceil(_air_keg_timer))
	else:
		air_txt = "Air: %d%%" % int(round(_asphyx * 100.0))
	var lines: Array = [floor_txt, "Q: down · Z: up", "Tab: map (drag it to turn)", pos_txt, air_txt]
	var hl = get_node_or_null("/root/HeadlampState")
	if hl and hl.is_dark(_floor):   # only where it's dark (Band 3 down)
		lines.append(hl.text())
	if not cs_lvl.spring_found() and _floor == cs_lvl.ENTRY_ROW:
		var sp: Vector3i = cs_lvl.SPRING_CELL
		lines.append("Spring (blue on map): Col %d, Depth %d" % [sp.x, sp.z])
	if not _smell.is_empty():
		lines.append(cs_lvl.explore.smell_line(_smell))
	if cs_lvl.explore.fork() != "":
		lines.append("Echo Fork (%s)" % cs_lvl.explore.tuning_name())
		lines.append("X: strike it · C: tune it")
	if _player_in_lift:
		lines.append("E: use the mine lift")
	if _pending_pipe_part != 0:
		var rotate_txt := ", R / D-pad left to rotate" if _pending_pipe_part in [1, 2, 4] else ""
		lines.append("Pipe mode: %s (1-5 / RB to change, P / Y to place, V / D-pad right to toggle valve%s)" % [String(PIPE_PART_LABEL.get(_pending_pipe_part, "Straight")), rotate_txt])
	var cs = get_node_or_null("/root/CaveState")
	if cs:
		var here_pipes := pipes_here_text(here)
		if here_pipes != "":
			lines.append(here_pipes)
	if cs and cs.is_network_shorted():
		lines.append("WARNING: pipe network shorted between Intake and Exhaust")
	_status_label.text = "\n".join(lines)

# ─── Coordinate mapping (top-down, one floor) ────────────────────────────────
const _GRID_DEPTH := 190   # = CaveState.DEPTH (v = depth flipped so north is up)
const _VIEW_OX := 91      # = CaveState.VIEW_OX / VIEW_OZ: the Main Entrance Floor keeps its old screen spot
const _VIEW_OZ := 132

## Screen-grid (u,v) -> true (col,row,depth) on the floor being shown.
func _cell3(u: int, v: int) -> Vector3i:
	return Vector3i(u + _VIEW_OX, _floor, _GRID_DEPTH - 1 - (v + _VIEW_OZ))

## True (col,row,depth) -> screen-grid (u,v) (the row is ignored).
func _uv_of(cell: Vector3i) -> Vector2i:
	return Vector2i(cell.x - _VIEW_OX, _GRID_DEPTH - 1 - cell.z - _VIEW_OZ)

## Is this cell on the floor currently being shown?
func is_cell_visible(c: Vector3i) -> bool:
	return c.y == _floor

func current_floor() -> int:
	return _floor

func world_to_uv(pos: Vector2) -> Vector2i:
	return Vector2i(floori((pos.x - GRID_ORIGIN.x) / CELL_W), floori((pos.y - GRID_ORIGIN.y) / CELL_H))

func uv_to_world_center(uv: Vector2i) -> Vector2:
	return GRID_ORIGIN + Vector2(uv.x * CELL_W + CELL_W / 2.0, uv.y * CELL_H + CELL_H / 2.0)

# ─── Rendering ────────────────────────────────────────────────────────────────
func _paint_all() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _layer == null:
		return
	_layer.clear()
	for k in _beam_visuals.keys():
		if is_instance_valid(_beam_visuals[k]):
			_beam_visuals[k].queue_free()
	_beam_visuals.clear()
	for k in _pipe_visuals.keys():
		if is_instance_valid(_pipe_visuals[k]):
			_pipe_visuals[k].queue_free()
	_pipe_visuals.clear()
	for k in _vent_visuals.keys():
		if is_instance_valid(_vent_visuals[k]):
			_vent_visuals[k].queue_free()
	_vent_visuals.clear()
	for k in _ore_spot_visuals.keys():
		if is_instance_valid(_ore_spot_visuals[k]):
			_ore_spot_visuals[k].queue_free()
	_ore_spot_visuals.clear()
	for k in _corner_visuals.keys():
		if is_instance_valid(_corner_visuals[k]):
			_corner_visuals[k].queue_free()
	_corner_visuals.clear()
	for k in _level_tint_visuals.keys():
		if is_instance_valid(_level_tint_visuals[k]):
			_level_tint_visuals[k].queue_free()
	_level_tint_visuals.clear()
	for k in _water_pipe_visuals.keys():
		if is_instance_valid(_water_pipe_visuals[k]):
			_water_pipe_visuals[k].queue_free()
	_water_pipe_visuals.clear()
	for k in _shaft_visuals.keys():
		if is_instance_valid(_shaft_visuals[k]):
			_shaft_visuals[k].queue_free()
	_shaft_visuals.clear()
	_ore_dots.clear()
	# This floor's rectangle + a one-square ring of the mountain's solid edge
	# (out-of-floor cells are UNBREAKABLE rock, so the ring is the wall).
	var r: Rect2i = cs.floor_rect(_floor)
	for col in range(r.position.x - 1, r.end.x + 1):
		for depth in range(r.position.y - 1, r.end.y + 1):
			var uv := _uv_of(Vector3i(col, _floor, depth))
			_paint_uv(uv.x, uv.y)
	if _season_layer:
		_season_layer.queue_redraw()
	if _ore_layer:
		_ore_layer.queue_redraw()
	_refresh_vent_feed()
	_refresh_pipe_legend()
	_rock_marks.show_floor(_floor)

func _draw_ore_dots() -> void:
	for uv in _ore_dots:
		_ore_layer.draw_rect(Rect2(GRID_ORIGIN + Vector2(uv.x * CELL_W + CELL_W - 22, uv.y * CELL_H + 8), Vector2(14, 14)), _ore_dots[uv])

const SHOW_CORNER_GLOW := false

## LADDERS (user 12-09: "ladders show people when they can go down a level",
## and they couldn't tell how to come back up). A ladder sticking DOWN into a
## dark hole = you can go down; a ladder rising into a lit opening = you can go
## up. Either way a sign says which button, and standing on it shows the prompt
## over the player (_update_ladder_hint).
func _refresh_shaft_visual(u: int, v: int, cell3: Vector3i, state: int) -> void:
	var key := Vector2i(u, v)
	if _shaft_visuals.has(key):
		if is_instance_valid(_shaft_visuals[key]):
			_shaft_visuals[key].queue_free()
		_shaft_visuals.erase(key)
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or state != 1:   # 1 == CellState.HOLLOW
		return
	if cs.is_waterfall_cell(cell3.x, cell3.y, cell3.z):
		return   # the waterfall draws its own ice / falling water (cave seasons)
	var down: bool = cell3.y + 1 < cs.ROWS and cs.is_hollow(cell3.x, cell3.y + 1, cell3.z)
	var up: bool = cell3.y - 1 >= 0 and cs.is_hollow(cell3.x, cell3.y - 1, cell3.z)
	if not down and not up:
		return
	var m := Node2D.new()
	m.z_index = 2
	var wood := Color(0.72, 0.52, 0.28)
	var wood_dark := Color(0.42, 0.29, 0.15)
	if down:
		# a dark square hole with a rim, the ladder's top poking out of it
		var rim := Polygon2D.new()
		rim.polygon = PackedVector2Array([Vector2(6, 6), Vector2(58, 6), Vector2(58, 58), Vector2(6, 58)])
		rim.color = Color(0.22, 0.2, 0.18)
		m.add_child(rim)
		var hole := Polygon2D.new()
		hole.polygon = PackedVector2Array([Vector2(11, 11), Vector2(53, 11), Vector2(53, 53), Vector2(11, 53)])
		hole.color = Color(0.02, 0.02, 0.03)
		m.add_child(hole)
	if up:
		# a pool of light falling from the opening above
		var light := Polygon2D.new()
		light.polygon = PackedVector2Array([Vector2(4, 4), Vector2(60, 4), Vector2(60, 60), Vector2(4, 60)])
		light.color = Color(1.0, 0.92, 0.65, 0.28)
		m.add_child(light)
	# the ladder: rails + rungs (brighter at the top when it goes up)
	for x in [21.0, 43.0]:
		var rail := Line2D.new()
		rail.width = 5.0
		rail.default_color = wood_dark
		rail.points = PackedVector2Array([Vector2(x, 4 if up else 14), Vector2(x, 60 if down else 52)])
		m.add_child(rail)
		var rail_hi := Line2D.new()
		rail_hi.width = 2.0
		rail_hi.default_color = wood
		rail_hi.points = rail.points
		m.add_child(rail_hi)
	for i in 5:
		var y: float = 12.0 + i * 10.0
		var rung := Line2D.new()
		rung.width = 4.0
		rung.default_color = wood.darkened(0.1 * i) if down and not up else wood   # fading into the dark below
		rung.points = PackedVector2Array([Vector2(21, y), Vector2(43, y)])
		m.add_child(rung)
	# a sign: which way + which button
	var sign_txt: String = ("▲ Z  ▼ Q" if up and down else ("▼ Q · down" if down else "▲ Z · up"))
	var tag := Label.new()
	tag.text = sign_txt
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", Color(1.0, 0.93, 0.6))
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tag.add_theme_constant_override("outline_size", 4)
	tag.position = Vector2(2, -18)
	m.add_child(tag)
	m.position = GRID_ORIGIN + Vector2(u * CELL_W, v * CELL_H)
	_world.add_child(m)
	_shaft_visuals[key] = m

func _paint_uv(u: int, v: int) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _layer == null:
		return
	var cell3 := _cell3(u, v)
	var cell: Dictionary = cs.get_cell(cell3.x, cell3.y, cell3.z)
	var state: int = int(cell.get("state", 0))
	var coord := Vector2i(u, v)
	if state == cs.CellState.HOLLOW:
		if cs.is_flooded(cell3.x, cell3.y, cell3.z):
			_layer.set_cell(coord, _source_id, WATER_ATLAS)   # spring flood — wade-proof
		elif cs.is_piped_any(cell3.x, cell3.y, cell3.z):
			_layer.set_cell(coord, _source_id, PIPED_FLOOR_ATLAS)   # glows gold — a built path, visible from either view
		elif cs.is_cavern_cell(cell3.x, cell3.y, cell3.z):
			_layer.set_cell(coord, _source_id, CAVERN_ATLAS)   # walkable, no collision
		else:
			_layer.erase_cell(coord)
	elif state == cs.CellState.RUBBLE:
		_layer.set_cell(coord, _source_id, RUBBLE_ATLAS)
	else:
		var hardness: int = int(cell.get("hardness", 0))
		_layer.set_cell(coord, _source_id, _rock_atlas_for(hardness))
	_refresh_beam_visual(u, v, cell3)
	_refresh_pipe_visual(u, v, cell3)
	_refresh_ore_spot_visual(u, v, state, cell)
	_refresh_corner_visual(u, v, cell3)
	_refresh_water_pipe_visual(u, v, cell3)
	_refresh_shaft_visual(u, v, cell3, state)

## A small colored dot on any ROCK cell carrying ore — see ORE_SPOT_COLORS.
## Kept in _ore_dots and drawn by ONE node (_draw_ore_dots), since a deep
## floor can carry thousands of them.
func _refresh_ore_spot_visual(u: int, v: int, state: int, cell: Dictionary) -> void:
	var key := Vector2i(u, v)
	var ore_var := String(cell.get("ore_var", ""))
	if state != 0 or ore_var == "" or not ORE_SPOT_COLORS.has(ore_var):   # 0 == CaveState.CellState.ROCK
		if _ore_dots.erase(key) and _ore_layer:
			_ore_layer.queue_redraw()
		return
	_ore_dots[key] = ORE_SPOT_COLORS[ore_var]
	if _ore_layer:
		_ore_layer.queue_redraw()

## A bright white radial glow (brighter in the middle, fading toward the
## edges) over any cell that's a real cross-view "corner" in the player's
## own dug tunnel network (CaveState.is_corner — only bends that mix the col
## axis with the depth axis, i.e. ones you'd actually need to press Q to
## follow, per the caller-side design note there) — so players can spot
## those turning points at a glance and navigate back through a maze of
## tunnels more easily.
##
## This actually DOES render correctly (confirmed by driving the real game
## scene and reading back real rendered pixels, not just checking that a
## node exists) — an earlier reported "not showing up" was the glow being
## real but too washed-out at low alpha over this cave's dark floor color.
## z_index above the TileMapLayer's own redraw keeps it unmistakably on top.
func _refresh_corner_visual(u: int, v: int, cell3: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var key := Vector2i(u, v)
	if _corner_visuals.has(key):
		var old: Control = _corner_visuals[key]
		if is_instance_valid(old):
			old.queue_free()
		_corner_visuals.erase(key)
	# (user 12-09) the white turn-glow is retired — it was for the old side-view
	# turns; ladders (_refresh_shaft_visual) now show the ways up and down.
	if not SHOW_CORNER_GLOW or not cs.is_corner(cell3.x, cell3.y, cell3.z):
		return
	var w := CELL_W - 10
	var h := CELL_H - 10
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.95))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = w
	tex.height = h
	var glow := TextureRect.new()
	glow.texture = tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.size = Vector2(w, h)
	glow.position = GRID_ORIGIN + Vector2(u * CELL_W + 5, v * CELL_H + 5)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.z_index = 10
	_world.add_child(glow)
	_corner_visuals[key] = glow

## A small pipe segment hanging just below the beam marker — only ever shown
## where CaveState.pipe_part_at() != -1. Rebuilt (not diffed) on every call,
## which only happens when the cell actually changes (place/remove/valve
## toggle via cell_changed), not every frame — cheap and always correct,
## including reflecting a freshly-toggled valve's color.
## Both pipe layers (user 12-23: "they all need to be able to share a
## square"): the yeast vent duct in the middle of the square (_vent_visuals),
## the air pipe in its lane toward the top-left (_pipe_visuals). When both have
## a valve here, the air valve's readout goes under the square so the two
## readouts don't sit on each other.
var _vent_visuals: Dictionary = {}   # Vector2i(u,v) -> the vent duct marker

func _refresh_pipe_visual(u: int, v: int, cell3: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var key := Vector2i(u, v)
	for d in [_pipe_visuals, _vent_visuals]:
		if d.has(key):
			var old: Node2D = d[key]
			if is_instance_valid(old):
				old.queue_free()
			d.erase(key)
	var vent_part: int = cs.pipe_part_at(cell3.x, cell3.y, cell3.z, cs.LAYER_VENT)
	var air_part: int = cs.pipe_part_at(cell3.x, cell3.y, cell3.z)
	if vent_part != -1:
		var vm := _make_pipe_part_marker(vent_part, cs.is_valve_open(cell3.x, cell3.y, cell3.z, cs.LAYER_VENT),
			cs.ports_at(cell3.x, cell3.y, cell3.z, cs.LAYER_VENT), CavePipeRoles.ROLE_YEAST,
			cs.valve_percent(cell3.x, cell3.y, cell3.z, cs.LAYER_VENT), cs.LAYER_VENT)
		_world.add_child(vm)
		vm.position = uv_to_world_center(key)
		_vent_visuals[key] = vm
	if air_part != -1:
		var role: String = CavePipeRoles.role_for_cell(cs, cell3)
		var am := _make_pipe_part_marker(air_part, cs.is_valve_open(cell3.x, cell3.y, cell3.z),
			cs.ports_at(cell3.x, cell3.y, cell3.z), role, cs.valve_percent(cell3.x, cell3.y, cell3.z), cs.LAYER_AIR)
		_world.add_child(am)
		am.position = uv_to_world_center(key) + (VentArt.AIR_LANE if VentArt.has_air_art() else Vector2.ZERO)
		var ro := am.get_node_or_null("ValveReadout") as Control
		if ro and vent_part == 3:
			ro.position.y = CELL_H / 2.0 - VentArt.AIR_LANE.y + 4.0   # under the square
		_pipe_visuals[key] = am

## Sentinel returned by _port_dir_to_screen_offset() for a port direction
## that isn't representable on the CURRENT 2D slice at all (the depth axis
## while in Front View, or the col axis while in Side View — the one axis
## this view holds fixed).
const _PORT_NOT_IN_VIEW := Vector2i(-99, -99)

## Maps one real CaveState.NEIGHBOR_OFFSETS direction to a 2D screen offset
## (-1/0/1 per axis) under the CURRENT view — Front View shows col(x)/row(y),
## Side View shows depth(x)/row(y), matching _cell3()/_uv_of()'s own mapping.
func _port_dir_to_screen_offset(off: Vector3i) -> Vector2i:
	if off.y != 0:
		return _PORT_NOT_IN_VIEW   # up/down a shaft — drawn as a dot instead
	return Vector2i(off.x, -off.z)

## Draws one stub per REAL port direction (CaveState.ports_at) instead of a
## fixed shape per part type — this is what makes an Elbow/T-Junction's 2D
## marker actually match which way it bends/branches in real 3D space
## (Pipe Builder v2 gave pipes real, chosen directions; before that a static
## per-type shape was a fine approximation, but now it can visibly disagree
## with the real connection, which is exactly the "elbow is wrong way" bug
## this fixes). A port along the CURRENT view's fixed/invisible axis (depth
## in Front View, col in Side View) simply isn't drawn — it still exists,
## just isn't representable on this particular 2D slice.
func _make_pipe_part_marker(part: int, open: bool, ports: Array, role: String = "", pct: int = 100, layer: String = "air") -> Node2D:
	# Drawn big and clear on the tunnel floor (user 12-21): every stub runs to
	# the square's edge so neighbours join up, a dark outline makes it read on
	# any rock, the hub shows the part (T / Cross bigger), and a valve shows
	# its % — click it (or stand on it and press V) to change it.
	if layer == "vent" and VentArt.has_art():
		return _make_vent_duct_marker(part, open, ports, pct)
	if layer != "vent" and VentArt.has_air_art():
		return _make_air_pipe_marker(part, open, ports, role, pct)
	var marker := Node2D.new()
	marker.name = "PipeMarker"
	var stub_color := CavePipeRoles.color_for_role(role) if role != "" else Color(0.62, 0.65, 0.7)
	var outline := Color(0.08, 0.07, 0.06, 0.85)
	var thick := 10.0
	var half := CELL_W / 2.0
	for pass_i in 2:
		var col: Color = outline if pass_i == 0 else stub_color
		var grow: float = 3.0 if pass_i == 0 else 0.0
		for off in ports:
			var screen: Vector2i = _port_dir_to_screen_offset(off)
			if screen == _PORT_NOT_IN_VIEW:
				# runs up (hollow ring) or down (solid dot) the shaft
				if off.y > 0:
					marker.add_child(_pipe_disc(Vector2(0, 0), 12.0 + grow, col))
				else:
					marker.add_child(_pipe_disc(Vector2(0, 0), 15.0 + grow, col))
					if pass_i == 1:
						marker.add_child(_pipe_disc(Vector2(0, 0), 9.0, outline))
				continue
			var stub := ColorRect.new()
			stub.color = col
			stub.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var w := thick + grow * 2.0
			if screen.x != 0:
				stub.size = Vector2(half + grow, w)
				stub.position = Vector2(0.0 if screen.x > 0 else -half - grow, -w / 2.0)
			else:
				stub.size = Vector2(w, half + grow)
				stub.position = Vector2(-w / 2.0, 0.0 if screen.y > 0 else -half - grow)
			marker.add_child(stub)
	match part:
		1:   # T-Junction
			marker.add_child(_pipe_disc(Vector2.ZERO, 13.0, outline))
			marker.add_child(_pipe_disc(Vector2.ZERO, 10.0, stub_color.lightened(0.25)))
		2:   # Cross
			var sq := ColorRect.new()
			sq.color = outline
			sq.size = Vector2(28, 28)
			sq.position = Vector2(-14, -14)
			sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
			marker.add_child(sq)
			var sq2 := ColorRect.new()
			sq2.color = stub_color.lightened(0.25)
			sq2.size = Vector2(22, 22)
			sq2.position = Vector2(-11, -11)
			sq2.mouse_filter = Control.MOUSE_FILTER_IGNORE
			marker.add_child(sq2)
		3:   # Valve: a wheel, green (open) → amber (part way) → red (shut), with its %
			var wheel := Color(0.8, 0.25, 0.2) if not open else (Color(0.25, 0.75, 0.35) if pct >= 100 else Color(0.92, 0.68, 0.2))
			marker.add_child(_pipe_disc(Vector2.ZERO, 14.0, outline))
			marker.add_child(_pipe_disc(Vector2.ZERO, 11.0, wheel))
			marker.add_child(_pipe_disc(Vector2.ZERO, 4.0, outline))
			marker.add_child(_valve_readout(pct, open, role))
		_:
			marker.add_child(_pipe_disc(Vector2.ZERO, 5.0, stub_color))   # rounds the joint
	return marker

## The yeast vents as real air duct (user 12-22): Blender pieces from
## CaveVentArt, put together per square from its ports. A valve keeps its
## state light and % (click it, or stand on it and press V, to change it).
const VentArt := preload("res://scripts/cave/cave_vent_art.gd")

# ─── the duct across the cave mouth, up to the blower (user 12-22) ───────────
# The whole entrance pocket counts as joined to the Cave Entrance Manifold, so
# a yeast line is "on the vents" as soon as it reaches the pocket's edge — but
# nothing showed between that edge and the manifold ("it stops instead of
# going up to it"). Draw the feed: duct from every yeast line that enters the
# pocket, through the pocket, up into the blower's outlet. Drawing only — the
# air already flowed.
var _vent_feed_visuals: Array = []
var _blower: Node2D = null

## The manifold's square (the blower sits on it and the square above; its
## duct drops out into the square below).
func manifold_cell() -> Vector3i:
	var mf := get_tree().current_scene.find_child("CaveEntranceManifold", true, false) as Node2D if get_tree().current_scene else null
	if mf == null:
		return Vector3i(-99999, -99999, -99999)
	var uv := world_to_uv(mf.global_position)
	var c := _cell3(uv.x, uv.y)
	var cs = get_node_or_null("/root/CaveState")
	return Vector3i(c.x, cs.ENTRY_ROW if cs else c.y, c.z)

## {cell: [ports]} for the feed duct through the pocket (empty if no yeast
## line reaches it). The last square has a port into the manifold.
func vent_feed_cells() -> Dictionary:
	var cs = get_node_or_null("/root/CaveState")
	var out: Dictionary = {}
	if cs == null:
		return out
	var mcell := manifold_cell()
	if not cs.is_entrance_pocket(mcell.x, mcell.y, mcell.z):
		return out
	var end := mcell + Vector3i(0, 0, -1)          # the square below the manifold on screen
	if not cs.is_entrance_pocket(end.x, end.y, end.z):
		return out
	var flat := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	var add_port := func(c: Vector3i, d: Vector3i) -> void:
		if not out.has(c):
			out[c] = []
		if not (out[c] as Array).has(d):
			(out[c] as Array).append(d)
	for p in cs.entrance_pocket_cells():
		if p == mcell:
			continue
		for d in flat:
			var n: Vector3i = p + d
			if cs.is_entrance_pocket(n.x, n.y, n.z) or cs.pipe_part_at(n.x, n.y, n.z, cs.LAYER_VENT) == -1:
				continue
			if not (cs.ports_at(n.x, n.y, n.z, cs.LAYER_VENT) as Array).has(-d):
				continue
			# a yeast line enters the pocket at p: run it to `end`, inside the pocket
			var path := _pocket_path(cs, p, end, mcell)
			if path.is_empty():
				continue
			add_port.call(p, d)
			for i in path.size():
				var c: Vector3i = path[i]
				if i > 0:
					add_port.call(c, path[i - 1] - c)
				if i < path.size() - 1:
					add_port.call(c, path[i + 1] - c)
	if not out.is_empty():
		add_port.call(end, Vector3i(0, 0, 1))      # up into the blower's outlet
	return out

func _pocket_path(cs, from: Vector3i, to: Vector3i, avoid: Vector3i) -> Array:
	var prev := {from: from}
	var queue: Array = [from]
	var qi := 0
	var flat := [Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]
	while qi < queue.size():
		var cur: Vector3i = queue[qi]
		qi += 1
		if cur == to:
			var path: Array = [cur]
			while prev[cur] != cur:
				cur = prev[cur]
				path.push_front(cur)
			return path
		for d in flat:
			var n: Vector3i = cur + d
			if prev.has(n) or n == avoid or not cs.is_entrance_pocket(n.x, n.y, n.z):
				continue
			prev[n] = cur
			queue.append(n)
	return []

func _refresh_vent_feed() -> void:
	for n in _vent_feed_visuals:
		if is_instance_valid(n):
			n.queue_free()
	_vent_feed_visuals.clear()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _world == null or not VentArt.has_art():
		return
	_place_blower(cs)
	if _floor != cs.ENTRY_ROW:
		return
	var feed := vent_feed_cells()
	for c in feed:
		var part := 1 if (feed[c] as Array).size() == 3 else (2 if (feed[c] as Array).size() >= 4 else 0)
		var mark := _make_vent_duct_marker(part, true, feed[c], 100)
		mark.name = "VentFeed"
		_world.add_child(mark)
		mark.position = uv_to_world_center(_uv_of(c))
		_vent_feed_visuals.append(mark)

## See-through when the player is behind it (user 12-22: "make the vent
## transparent when the player is behind it"): any duct square, the feed
## duct or the blower that overlaps the player fades, and comes back once
## they step out. Only the squares round the player are checked.
const VENT_FADE_ALPHA := 0.35
const VENT_FADE_SPEED := 8.0
var _vent_fading: Dictionary = {}      # node → true while not fully opaque

func _player_rect() -> Rect2:
	var pl := _player_node()
	if pl == null:
		return Rect2()
	return Rect2(pl.global_position + Vector2(-14, -30), Vector2(28, 52))

## Does this duct / blower actually cover part of the player? First the
## square, then the art's own pixels (the duct is a 22 px band in a 64 px
## square: standing beside it doesn't fade it).
func _vent_hides_player(n: Node2D, size: Vector2, pr: Rect2) -> bool:
	if not Rect2(n.global_position - size / 2.0, size).intersects(pr):
		return false
	for ch in n.get_children():
		var spr := ch as Sprite2D
		if spr == null or spr.texture == null:
			continue
		for ix in 5:
			for iy in 5:
				var pt := pr.position + pr.size * Vector2(ix / 4.0, iy / 4.0)
				if spr.is_pixel_opaque(spr.to_local(pt)):
					return true
	return false

func _update_vent_fade(delta: float) -> void:
	var pr := _player_rect()
	var behind: Dictionary = {}
	if pr.size != Vector2.ZERO:
		var uv := world_to_uv(pr.get_center())
		for du in range(-1, 2):
			for dv in range(-1, 2):
				for dict in [_vent_visuals, _pipe_visuals]:
					var m = dict.get(Vector2i(uv.x + du, uv.y + dv))
					if m and is_instance_valid(m) and m.has_meta("vent_duct") and _vent_hides_player(m, Vector2(64, 64), pr):
						behind[m] = true
		for m in _vent_feed_visuals:
			if is_instance_valid(m) and _vent_hides_player(m, Vector2(52, 52), pr):
				behind[m] = true
		if _blower and is_instance_valid(_blower) and _vent_hides_player(_blower, Vector2(116, 116), pr):
			behind[_blower] = true
	for m in behind:
		_vent_fading[m] = true
	for m in _vent_fading.keys():
		if not is_instance_valid(m):
			_vent_fading.erase(m)
			continue
		var want: float = VENT_FADE_ALPHA if behind.has(m) else 1.0
		var a: float = move_toward(float(m.get_meta("vent_alpha", 1.0)), want, VENT_FADE_SPEED * delta)
		m.set_meta("vent_alpha", a)
		for ch in (m as Node).get_children():   # the valve readout stays solid: it's what they're reading
			if ch is CanvasItem and not ch.has_meta("readout"):
				(ch as CanvasItem).modulate.a = a
		if a >= 1.0 and not behind.has(m):
			_vent_fading.erase(m)

## The blower + manifold header art on the Cave Entrance Manifold, in place
## of its plain box: 2 × 2 squares, the manifold's square and the one above,
## its duct dropping into the square below. The fan turns while the vents run.
func _place_blower(cs) -> void:
	var mf := get_tree().current_scene.find_child("CaveEntranceManifold", true, false) as Node2D if get_tree().current_scene else null
	if mf == null:
		return
	if _blower == null or not is_instance_valid(_blower):
		_blower = VentArt.Blower.new()
		_blower.name = "VentBlower"
		_blower.z_index = 3          # over the haulage way's rails
		_blower.z_as_relative = false
		mf.add_child(_blower)
		mf.move_child(_blower, 0)
		var box := mf.get_node_or_null("V") as CanvasItem
		if box:
			box.visible = false
		var lbl := mf.get_node_or_null("L") as Control
		if lbl:
			lbl.position = Vector2(lbl.position.x, -112.0)
	var uv := world_to_uv(mf.global_position)
	var centre := uv_to_world_center(uv) + Vector2(0, -CELL_H / 2.0)   # bottom edge = the manifold square's bottom
	_blower.position = centre - mf.global_position
	var al = get_node_or_null("/root/CaveAirline")
	_blower.running = al != null and al.is_active()

## An air pipe square (user 12-23): the small brewery-style pipe from
## CaveVentArt, tinted by its job (sky blue = air), with its valve readout.
func _make_air_pipe_marker(part: int, open: bool, ports: Array, role: String, pct: int) -> Node2D:
	var edges: Array = []
	var up := false
	var down := false
	for off in ports:
		var screen: Vector2i = _port_dir_to_screen_offset(off)
		if screen == _PORT_NOT_IN_VIEW:
			if off.y > 0:
				down = true
			else:
				up = true
			continue
		if not edges.has(screen):
			edges.append(screen)
	var marker := VentArt.make_air_pipe(edges, up, down, part, CavePipeRoles.color_for_role(role))
	marker.name = "PipeMarker"
	marker.set_meta("vent_duct", true)   # fades when the player is behind it, too
	if part == 3:
		marker.add_child(_valve_readout(pct, open, CavePipeRoles.ROLE_AIRFLOW if role == "" else role))
	return marker

func _make_vent_duct_marker(part: int, open: bool, ports: Array, pct: int) -> Node2D:
	var edges: Array = []
	var up := false
	var down := false
	for off in ports:
		var screen: Vector2i = _port_dir_to_screen_offset(off)
		if screen == _PORT_NOT_IN_VIEW:
			if off.y > 0:
				down = true
			else:
				up = true
			continue
		if not edges.has(screen):
			edges.append(screen)
	var marker := VentArt.make_duct(edges, up, down, part)
	marker.name = "PipeMarker"
	marker.set_meta("vent_duct", true)   # fades when the player is behind it (_update_vent_fade)
	if part == 3:
		var light := Color(0.8, 0.25, 0.2) if not open else (Color(0.25, 0.85, 0.4) if pct >= 100 else Color(0.95, 0.7, 0.2))
		marker.add_child(_pipe_disc(Vector2(13, 13), 6.0, Color(0.05, 0.05, 0.05, 0.9)))
		marker.add_child(_pipe_disc(Vector2(13, 13), 4.0, light))
		marker.add_child(_valve_readout(pct, open, CavePipeRoles.ROLE_YEAST))
	return marker

## A valve's readout (user 12-23: "the readout should be easy to read for the
## human player without having to swint or move closer to the srceen"): a
## navy plate with a brass rim over the valve square, the % in big bold
## outlined type coloured by state (green full open, amber part way, red
## SHUT), and a bar filled to how far open it is. Drawn over everything
## around it, and it stays solid when the duct fades round the player.
const READOUT_W := 106.0
const READOUT_H := 64.0
static var _readout_font: Font = null

## `role` names the pipe on the plate (YEAST VENT / AIR PIPE …) in its colour,
## so two valves in one square — or one beside another line — say which is which.
## The two kinds also have their own LAYOUT (user 12-23: "yeast and air readouts
## need to look different"): the yeast vent gets a riveted brass plate with the
## % in the middle and its bar along the bottom; air pipes get a round-ended
## tag in the pipe's colour with a tall gauge on the left. Red / amber / green
## mean the same on both (shut / part open / full).
func _valve_readout(pct: int, open: bool, role: String = "") -> Control:
	if role != CavePipeRoles.ROLE_YEAST:
		return _air_valve_readout(pct, open, role)
	var shut := not open or pct <= 0
	var col := _readout_state_color(pct, open)
	var plate := Panel.new()
	plate.name = "ValveReadout"
	plate.set_meta("readout", true)
	plate.set_meta("readout_style", "yeast")
	plate.size = Vector2(READOUT_W, READOUT_H)
	plate.position = Vector2(-READOUT_W / 2.0, -CELL_H / 2.0 - READOUT_H + 8.0)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.z_index = 6
	plate.z_as_relative = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.1, 0.16, 0.94)
	sb.border_color = Color(0.8, 0.64, 0.34)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(7)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(1, 2)
	plate.add_theme_stylebox_override("panel", sb)
	var cap := Label.new()
	cap.name = "Caption"
	cap.text = _readout_caption(role)
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", CavePipeRoles.color_for_role(role).lightened(0.25))
	cap.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	cap.add_theme_constant_override("outline_size", 3)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.position = Vector2(0, 2)
	cap.size = Vector2(READOUT_W, 16)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(cap)
	var lbl := Label.new()
	lbl.name = "Value"
	lbl.text = "SHUT" if shut else "%d%%" % pct
	lbl.add_theme_font_override("font", _readout_value_font())
	lbl.add_theme_font_size_override("font_size", 28)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.position = Vector2(0, 14)
	lbl.size = Vector2(READOUT_W, READOUT_H - 26.0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(lbl)
	var track := ColorRect.new()
	track.color = Color(0.0, 0.0, 0.0, 0.6)
	track.position = Vector2(9, READOUT_H - 13.0)
	track.size = Vector2(READOUT_W - 18.0, 7)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(track)
	var fill := ColorRect.new()
	fill.color = col
	fill.position = track.position
	fill.size = Vector2((READOUT_W - 18.0) * clampf((0 if shut else pct) / 100.0, 0.0, 1.0), 7)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(fill)
	for corner in [Vector2(5, 5), Vector2(READOUT_W - 9, 5), Vector2(5, READOUT_H - 9), Vector2(READOUT_W - 9, READOUT_H - 9)]:
		var rivet := ColorRect.new()   # a riveted brass plate, like the duct's own fittings
		rivet.color = Color(0.86, 0.7, 0.4)
		rivet.position = corner
		rivet.size = Vector2(4, 4)
		rivet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_child(rivet)
	return plate

func _readout_state_color(pct: int, open: bool) -> Color:
	if not open or pct <= 0:
		return Color(1.0, 0.5, 0.44)
	return Color(0.55, 1.0, 0.62) if pct >= 100 else Color(1.0, 0.86, 0.38)

func _readout_value_font() -> Font:
	if _readout_font == null:
		var f := FontVariation.new()
		f.base_font = load("res://assets/fonts/Nunito-Variable.ttf")
		f.variation_embolden = 1.1             # heavy, so it reads at a glance
		_readout_font = f
	return _readout_font

const AIR_READOUT_W := 118.0
const AIR_READOUT_H := 50.0

## The air pipe's valve tag: round ends, the pipe's colour (blue for air) as
## the frame, a tall fill gauge on the left and the % to its right.
func _air_valve_readout(pct: int, open: bool, role: String) -> Control:
	var shut := not open or pct <= 0
	var col := _readout_state_color(pct, open)
	var pipe_col: Color = CavePipeRoles.color_for_role(CavePipeRoles.ROLE_AIRFLOW if role == "" else role)
	var tag := Panel.new()
	tag.name = "ValveReadout"
	tag.set_meta("readout", true)
	tag.set_meta("readout_style", "air")
	tag.size = Vector2(AIR_READOUT_W, AIR_READOUT_H)
	tag.position = Vector2(-AIR_READOUT_W / 2.0, -CELL_H / 2.0 - AIR_READOUT_H + 10.0)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.z_index = 6
	tag.z_as_relative = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.12, 0.16, 0.94)
	sb.border_color = pipe_col
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(int(AIR_READOUT_H / 2.0))
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(1, 2)
	tag.add_theme_stylebox_override("panel", sb)
	var gh := AIR_READOUT_H - 18.0   # the gauge: fills from the bottom up
	var track := ColorRect.new()
	track.name = "Gauge"
	track.color = Color(0, 0, 0, 0.65)
	track.position = Vector2(16, 9)
	track.size = Vector2(9, gh)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(track)
	var amt: float = clampf((0 if shut else pct) / 100.0, 0.0, 1.0)
	var fill := ColorRect.new()
	fill.color = col
	fill.size = Vector2(9, gh * amt)
	fill.position = track.position + Vector2(0, gh * (1.0 - amt))
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(fill)
	var cap := Label.new()
	cap.name = "Caption"
	cap.text = _readout_caption(role if role != "" else CavePipeRoles.ROLE_AIRFLOW)
	cap.add_theme_font_size_override("font_size", 12)
	cap.add_theme_color_override("font_color", pipe_col.lightened(0.3))
	cap.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	cap.add_theme_constant_override("outline_size", 3)
	cap.position = Vector2(32, 3)
	cap.size = Vector2(AIR_READOUT_W - 44.0, 14)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(cap)
	var lbl := Label.new()
	lbl.name = "Value"
	lbl.text = "SHUT" if shut else "%d%%" % pct
	lbl.add_theme_font_override("font", _readout_value_font())
	lbl.add_theme_font_size_override("font_size", 26)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.position = Vector2(32, 13)
	lbl.size = Vector2(AIR_READOUT_W - 40.0, AIR_READOUT_H - 15.0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(lbl)
	return tag

func _readout_caption(role: String) -> String:
	match role:
		CavePipeRoles.ROLE_YEAST: return "YEAST VENT"
		CavePipeRoles.ROLE_AIRFLOW: return "AIR PIPE"
		CavePipeRoles.ROLE_CIP: return "CIP PIPE"
		CavePipeRoles.ROLE_TRANSFER: return "PIPE"
	return "VALVE"

func _pipe_disc(center: Vector2, rad: float, col: Color) -> Polygon2D:
	var dot := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 16:
		pts.append(center + Vector2(cos(TAU * i / 16.0), sin(TAU * i / 16.0)) * rad)
	dot.polygon = pts
	dot.color = col
	return dot

## A placed beam gets a visible marker near the TOP of its (now much taller)
## cell — reads as an overhead support prop, and the player has real room to
## stand underneath it rather than the beam filling the whole tile. Built as
## a small timber-frame (crossbeam + two hanging posts) instead of one flat
## color strip, so it reads as an actual mine support, not a color smear —
## and gives the pipe visual something to visibly "hang from."
func _make_beam_marker() -> Node2D:
	# Seen from above: four corner posts with two timbers across the ceiling.
	var marker := Node2D.new()
	var span := float(CELL_W - 16)
	for y in [0.0, span - 6.0]:
		var timber := ColorRect.new()
		timber.color = Color(0.55, 0.4, 0.22, 0.85)
		timber.size = Vector2(span, 6)
		timber.position = Vector2(0, y)
		timber.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.add_child(timber)
	for p in [Vector2(-2, -2), Vector2(span - 8, -2), Vector2(-2, span - 8), Vector2(span - 8, span - 8)]:
		var post := ColorRect.new()
		post.color = Color(0.42, 0.30, 0.15)
		post.size = Vector2(10, 10)
		post.position = p
		post.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.add_child(post)
	return marker

func _refresh_beam_visual(u: int, v: int, cell3: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var key := Vector2i(u, v)
	var beamed: bool = cs.has_beam(cell3.x, cell3.y, cell3.z)
	if beamed:
		var mark: Node2D = _beam_visuals[key] if _beam_visuals.has(key) else null
		if mark == null:
			mark = _make_beam_marker()
			_world.add_child(mark)
			_beam_visuals[key] = mark
		mark.position = GRID_ORIGIN + Vector2(u * CELL_W + 8, v * CELL_H + 8)
	elif _beam_visuals.has(key):
		var old: Node2D = _beam_visuals[key]
		if is_instance_valid(old):
			old.queue_free()
		_beam_visuals.erase(key)

## Repaints the changed cell AND its 6 neighbors (whichever are currently
## visible in the active slice) — not just the cell itself. Every OTHER
## visual here only ever depends on the cell's own data, so repainting just
## the one changed cell was always enough; CaveState.is_corner() is the
## first one that depends on NEIGHBORS too, so digging a new branch off an
## already-dug corridor needs to refresh that corridor cell's glow as well,
## not just the freshly-dug one.
func _on_cell_changed(col: int, row: int, depth: int) -> void:
	_ladder_hint_cell = Vector3i(-99999, -99999, -99999)   # a shaft may have just opened
	var cs = get_node_or_null("/root/CaveState")
	var changed := Vector3i(col, row, depth)
	var cells_to_repaint: Array = [changed]
	if cs:
		for off in cs.NEIGHBOR_OFFSETS:
			cells_to_repaint.append(changed + off)
	for c in cells_to_repaint:
		if not is_cell_visible(c):
			continue
		var uv := _uv_of(c)
		_paint_uv(uv.x, uv.y)
	if _season_layer and cs and row == _floor and cs.is_haulage_cell(col, row, depth):
		_season_layer.queue_redraw()   # a haulage-way cave-in cleared
	if cs and row == cs.ENTRY_ROW:
		_refresh_vent_feed()
	if row == _floor:
		_rock_marks.cell_changed(changed)
		_look_cell = NOWHERE   # the lamp may reach further now

# ─── Input: dig, place support/pipe, switch view, air kegs (crack/place) ─────
func _unhandled_input(event: InputEvent) -> void:
	# Driving the forklift in the cave mouth: E / Q belong to the forklift (CaveFreight)
	var pmv = get_node_or_null("/root/PlayerMover")
	if pmv and pmv.has_method("is_in_forklift") and pmv.is_in_forklift():
		return
	# Click a pipe square to swap its part / set its valve (user 12-21).
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var ms_c = get_node_or_null("/root/MenuStack")
		var map_busy: bool = _cave_map != null and is_instance_valid(_cave_map) and _cave_map.builder_mode_active
		if not map_busy and not (ms_c and ms_c.is_open()):
			var pc := _pipe_cell_under_mouse()
			var cs_c = get_node_or_null("/root/CaveState")
			if cs_c and cs_c.is_piped_any(pc.x, pc.y, pc.z):
				open_pipe_menu(pc, _pipe_layer_under_mouse(pc))
				get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("track_menu"):
		# T: the cave cellar at your feet (barrels, chimney, draft doors)
		if get_tree().current_scene.find_child("CellarMenu", false, false) == null:
			var m := CellarMenu.new()
			m.name = "CellarMenu"
			m.cell = current_true_cell()
			get_tree().current_scene.add_child(m)
		get_viewport().set_input_as_handled()
		return
	# Down / up a floor: Q (or a quick tap of pad B) = down, Z (or holding pad
	# B) = up. A pad press is timed in _process() so a hold can mean "up".
	if event.is_action_pressed("switch_view"):
		if event is InputEventJoypadButton:
			_pad_b_held = 0.0
		else:
			_try_vertical(1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_released("switch_view") and event is InputEventJoypadButton:
		if _pad_b_held >= 0.0:
			_pad_b_held = -1.0
			_try_vertical(1)
		return
	# RB: a tap picks the next pipe part, holding it opens the Echo Fork's dial
	if event is InputEventJoypadButton and event.is_action("pipe_part_next"):
		if event.pressed:
			_pad_rb_held = 0.0
		elif _pad_rb_held >= 0.0:
			_pad_rb_held = -1.0
			_set_pending_pipe_part((_pending_pipe_part + 1) % 5)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("cave_up"):
		_try_vertical(-1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact"):
		if _player_in_lift:
			_open_lift_menu()
		else:
			_pick_swing.press()
	elif event.is_action_pressed("echo_ping"):
		strike_echo_fork()
	elif event.is_action_pressed("echo_tune"):
		open_echo_menu()
	elif event.is_action_pressed("place_support"):
		_try_place_beam()
	elif event.is_action_pressed("use_air_keg"):
		_try_use_air_keg()
	elif event.is_action_pressed("place_pipe"):
		_try_place_pipe_part()
	elif event.is_action_pressed("place_air_keg"):
		_try_place_air_keg()
	elif event.is_action_pressed("pipe_mode_straight"):
		_set_pending_pipe_part(0)
	elif event.is_action_pressed("pipe_mode_t"):
		_set_pending_pipe_part(1)
	elif event.is_action_pressed("pipe_mode_cross"):
		_set_pending_pipe_part(2)
	elif event.is_action_pressed("pipe_mode_valve"):
		_set_pending_pipe_part(3)
	elif event.is_action_pressed("pipe_mode_elbow"):
		_set_pending_pipe_part(4)
	elif event.is_action_pressed("toggle_pipe_valve"):
		_try_open_pipe_menu_here()
	elif event.is_action_pressed("rotate_pipe_part"):
		_rotate_pending_pipe_part()
	elif event.is_action_pressed("toggle_pipe_builder"):
		_try_toggle_pipe_builder()
	elif event.is_action_pressed("show_path_to_exit"):
		_toggle_exit_path()

## Opens/closes the full-screen interactive pipe builder (CaveMapView's
## builder mode) — a real mode switch (pauses via MenuStack, same as the
## brewery's own tank-parts builder), not the always-live small corner map.
func _try_toggle_pipe_builder() -> void:
	if _cave_map == null or not is_instance_valid(_cave_map):
		return
	if _cave_map.builder_mode_active:
		_cave_map.exit_builder_mode()
	else:
		_cave_map.enter_builder_mode()

## Public entry point for the Cave Entrance Manifold's own menu (see
## cave_entrance_manifold.gd) — always OPENS the builder (idempotent if
## already open), unlike the B-key toggle above which flips either way.
func open_pipe_builder() -> void:
	if _cave_map == null or not is_instance_valid(_cave_map):
		return
	if not _cave_map.builder_mode_active:
		_cave_map.enter_builder_mode()

## Handled in _input() (fires BEFORE Godot's built-in GUI focus-navigation
## stage), not _unhandled_input() — Tab doubles as the engine's default
## ui_focus_next action, and if any Button anywhere (e.g. a manifold menu
## opened earlier this session) is still holding keyboard focus, Godot's
## Viewport silently consumes Tab for focus-cycling before it ever reaches
## _unhandled_input, so the map would never open. Consuming it here first
## and marking it handled sidesteps that regardless of focus state.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_cave_map"):
		_try_toggle_cave_map()
		get_viewport().set_input_as_handled()

## Shows/hides the rotatable 3D cube map (scripts/cave/cave_map_view.gd) — a
## persistent bottom-left HUD widget created once in _ready(), not a modal
## popup, so toggling it doesn't stop the game clock or asphyxiation and its
## camera orbit/zoom persist across show/hide.
func _try_toggle_cave_map() -> void:
	if _cave_map != null and is_instance_valid(_cave_map):
		_cave_map.visible = not _cave_map.visible

## Picking a part defaults its rotation to whichever orientation actually
## matches the tunnel dug at the player's CURRENT cell (see
## CaveState.best_rotation_for) instead of always starting at option 0 —
## since pipes can only go in already-dug cells, this is usually exactly
## the bend/branch a player wants for free. Still just a starting point:
## press R to cycle to something else, especially where two or more dug
## pathways meet and there's no single obviously-right guess.
func _set_pending_pipe_part(part: int) -> void:
	_pending_pipe_part = part
	_pending_pipe_rotation = 0
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs and player and part in [1, 2, 4]:
		var here_uv := world_to_uv(player.global_position)
		var here3 := _cell3(here_uv.x, here_uv.y)
		var src := _keyboard_mandatory_src(here3)
		_pending_pipe_rotation = cs.best_rotation_for(part, src, here3)
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		var hint := " (R to rotate)" if part in [1, 2, 4] else ""
		gm.show_toast("Pipe mode: %s%s — press P to place" % [String(PIPE_PART_LABEL.get(part, "Straight")), hint], 1.5)
	_update_status_label()

## Converts CaveDigController's own 2D _facing_offset() (screen-space u,v)
## into a real 3D CaveState.NEIGHBOR_OFFSETS direction under the CURRENT
## view — same col/row-vs-depth/row mapping _cell3()/_uv_of() already use
## everywhere else in this file.
func _facing_offset_3d() -> Vector3i:
	var f2 := _facing_offset()
	return Vector3i(f2.x, 0, -f2.y)

## Ports for a keyboard-placed pipe part at `here3`. Straight/Valve keep the
## old snapshot behavior (whichever real neighbors are ALREADY connected) —
## that's always correct for a simple through-line. Elbow/T/Cross need a
## real, deliberate SECOND (or third/fourth) direction chosen, since
## snapshotting only ever finds the ONE neighbor you just came FROM, and a
## port set is static once placed — it can never retroactively pick up a
## direction dug/connected later. That gap is exactly the "I want the elbow
## to also go horizontal but it just won't" bug: without this, an elbow
## placed at a fresh frontier silently ends up with only 1 real port,
## permanently unable to bend anywhere. `src` here is "the direction behind
## you" (opposite of current facing) when that's already a real connection;
## otherwise it falls back to whichever real neighbor DOES already exist
## (e.g. placing an elbow while backtracking). `_pending_pipe_rotation`
## (cycled with R) then picks which of the remaining valid orientations —
## exactly mirroring the full-screen builder's rotate step, just for
## players who never open it.
func _keyboard_ports_for(part: int, here3: Vector3i) -> Array:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return []
	if part == 0 or part == 3:   # STRAIGHT / VALVE
		return cs.snapshot_adjacency_ports(here3)
	var src := _keyboard_mandatory_src(here3)
	var options: Array = cs.port_options_for(part, src)
	if options.is_empty():
		return []
	var idx: int = clampi(_pending_pipe_rotation, 0, options.size() - 1)
	return options[idx]

## The mandatory "src" direction fed into CaveState.port_options_for() for
## the keyboard flow — see _keyboard_ports_for()'s doc for the reasoning.
func _keyboard_mandatory_src(here3: Vector3i) -> Vector3i:
	var cs = get_node_or_null("/root/CaveState")
	var back := -_facing_offset_3d()
	var behind: Vector3i = here3 + back
	var behind_is_real: bool = cs != null and (cs.is_piped(behind.x, behind.y, behind.z) or cs.is_entrance_pocket(behind.x, behind.y, behind.z) or behind == cs.INTAKE_ANCHOR)
	if behind_is_real:
		return back
	if cs:
		var snapshot: Array = cs.snapshot_adjacency_ports(here3)
		if not snapshot.is_empty():
			return snapshot[0]
	return back

## Cycles which orientation Elbow/T-Junction/Cross-Junction will use when
## placed next (R key) — Straight/Valve have nothing to rotate (their ports
## are always just the fixed src/-src pair).
func _rotate_pending_pipe_part() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if _pending_pipe_part != 1 and _pending_pipe_part != 2 and _pending_pipe_part != 4:
		if gm:
			gm.show_toast("Straight/Valve don't need rotating.", 1.5)
		return
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null:
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	var src := _keyboard_mandatory_src(here3)
	var options: Array = cs.port_options_for(_pending_pipe_part, src)
	var count: int = maxi(options.size(), 1)
	_pending_pipe_rotation = posmod(_pending_pipe_rotation + 1, count)
	if gm:
		gm.show_toast("Orientation %d/%d — press P to place." % [_pending_pipe_rotation + 1, count], 1.5)

func _try_use_air_keg() -> void:
	var gm = get_node_or_null("/root/GameManager")
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove("air_keg", AIR_KEG_COST):
		if gm:
			gm.show_toast("No air kegs on hand.", 2.0)
		return
	_air_keg_timer = AIR_KEG_DURATION_SEC
	if gm:
		gm.show_toast("Cracked an air keg — safe to breathe for a minute.", 2.5)
	_update_status_label()

## Drops a real, persistent keg at the player's current cell instead of just
## buffing the player — creates a standing safe-air bubble (PLACED_KEG_RADIUS_CELLS)
## that lasts PLACED_KEG_DURATION_SEC, so the player can walk away from it and
## explore nearby tunnels rather than racing a personal countdown.
func _try_place_air_keg() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or player == null:
		return
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove("air_keg", PLACED_KEG_COST):
		if gm:
			gm.show_toast("No air kegs on hand.", 2.0)
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	cs.place_air_keg(here3.x, here3.y, here3.z, PLACED_KEG_DURATION_SEC)
	_refresh_placed_keg_visuals()
	if gm:
		gm.show_toast("Placed an air keg — safe to explore nearby for a few minutes.", 2.5)

func _player_node() -> Node2D:
	var tree := get_tree()
	if tree == null:
		return null   # this node's own scene is mid-teardown (a scene transition in progress)
	var scene = tree.current_scene
	return scene.find_child("Player", true, false) if scene else null

func _facing_offset() -> Vector2i:
	var pm = get_node_or_null("/root/PlayerMover")
	var f: Vector2 = pm.last_facing if pm else Vector2.DOWN
	if absf(f.x) > absf(f.y):
		return Vector2i(1 if f.x > 0.0 else -1, 0)
	return Vector2i(0, 1 if f.y > 0.0 else -1)

# ─── Live-state getters (used by the red dig-direction triangle below and by
# CaveMapView, scripts/cave/cave_map_view.gd — a single source of truth so
# neither can drift out of sync with what E actually targets) ────────────────
func current_true_cell() -> Vector3i:
	var player := _player_node()
	if player == null:
		return Vector3i.ZERO
	var uv := world_to_uv(player.global_position)
	return _cell3(uv.x, uv.y)

func current_view_info() -> Dictionary:
	return { "mode": 0, "floor": _floor }

## The exact cell a swing would target right now, as a delta in true
## (col,row,depth) space from the player's current cell.
func current_facing_cell_offset() -> Vector3i:
	var player := _player_node()
	if player == null:
		return Vector3i.ZERO
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	var target_uv := here_uv + _facing_offset()
	var target3 := _cell3(target_uv.x, target_uv.y)
	return target3 - here3

# ─── Dig-direction indicator — a red triangle showing exactly which cell E
# will dig next, so facing is never a guess. Reuses _facing_offset() directly
# (the same function swing_target() uses), so it can never drift out of
# sync with what E actually does.
func _make_dig_indicator() -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = Color(0.9, 0.15, 0.1)
	poly.polygon = PackedVector2Array([Vector2(14, 0), Vector2(-8, 8), Vector2(-8, -8)])
	poly.z_index = 5
	return poly

func _update_dig_indicator() -> void:
	if _dig_indicator == null:
		return
	var player := _player_node()
	if player == null:
		return
	var f := _facing_offset()
	var dir := Vector2(float(f.x), float(f.y))
	var offset := Vector2(dir.x * (CELL_W / 2.0 + 14.0), dir.y * (CELL_H / 2.0 + 14.0))
	_dig_indicator.position = player.global_position + offset
	_dig_indicator.rotation = dir.angle()

	# Cheap discoverability win: warn before a hit is spent, not after.
	var cs = get_node_or_null("/root/CaveState")
	if cs:
		var here_uv := world_to_uv(player.global_position)
		var target_uv := here_uv + f
		var target3 := _cell3(target_uv.x, target_uv.y)
		var target_cell: Dictionary = cs.get_cell(target3.x, target3.y, target3.z)
		var unbreakable: bool = int(target_cell.get("state", 0)) == cs.CellState.ROCK \
			and int(target_cell.get("hardness", 0)) == cs.RockHardness.UNBREAKABLE
		_dig_indicator.color = Color(0.15, 0.13, 0.12) if unbreakable else Color(0.9, 0.15, 0.1)

# ─── Exit glow — a warm gold "sunlight" radial glow over the exit door so
# players always know which way is out, same TextureRect + radial
# GradientTexture2D technique as the corner-glow, just warmer and bigger
# (a landmark, not a per-tile hint) and gold instead of white. Created once
# in _ready() (the door never moves) — only its .visible toggles, whenever
# the view actually shows the door's own (col,row,depth).
func _make_exit_glow() -> TextureRect:
	var w := CELL_W + 40
	var h := CELL_H + 40
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.85, 0.35, 0.95))
	gradient.set_color(1, Color(1.0, 0.85, 0.35, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = w
	tex.height = h
	var glow := TextureRect.new()
	glow.texture = tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.size = Vector2(w, h)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.z_index = 10
	return glow

## A rounded, natural-looking archway (a stone frame around a dark opening)
## so the exit reads as an actual cave mouth at a glance, not just a colored
## square with a label. Points are built bottom-up around a local origin at
## the shape's own bottom-center (floor level) — a rectangle up to
## `straight_h`, then a semicircular arch over the top — so both the outer
## stone frame and the inner dark opening can reuse the same shape function
## at two different sizes.
func _arch_points(width: float, height: float) -> PackedVector2Array:
	var straight_h: float = height * 0.55
	var radius: float = width / 2.0
	var pts := PackedVector2Array()
	pts.append(Vector2(-radius, 0.0))
	pts.append(Vector2(-radius, -straight_h))
	const SEGMENTS := 14
	for i in range(SEGMENTS + 1):
		var t: float = float(i) / float(SEGMENTS)
		var angle: float = PI - t * PI
		pts.append(Vector2(cos(angle) * radius, -straight_h - sin(angle) * radius))
	pts.append(Vector2(radius, 0.0))
	return pts

## Outer warm-stone frame + inner near-black opening, in that draw order —
## the gold "sunlight" glow (z_index 10, well above this shape's z_index 4)
## then sits on top, reading as daylight glowing out through the dark hole.
## Top-down the cave mouth is daylight spilling in through the west wall of
## the entrance pocket: a bright strip along the whole pocket.
func _make_exit_visual() -> Node2D:
	var root := Node2D.new()
	root.z_index = 4
	var cs = get_node_or_null("/root/CaveState")
	var n: int = (cs.ENTRANCE_DEPTH_HI - cs.ENTRANCE_DEPTH_LO + 1) if cs else 4
	var strip := Polygon2D.new()
	strip.polygon = PackedVector2Array([Vector2(-14, 0), Vector2(0, 0), Vector2(0, n * CELL_H), Vector2(-14, n * CELL_H)])
	strip.color = Color(0.95, 0.88, 0.55)
	root.add_child(strip)
	var spill := Polygon2D.new()   # light falling in across the floor
	spill.polygon = PackedVector2Array([Vector2(0, 0), Vector2(60, 16), Vector2(60, n * CELL_H - 16), Vector2(0, n * CELL_H)])
	spill.color = Color(1.0, 0.92, 0.6, 0.16)
	root.add_child(spill)
	return root

## The cave mouth only exists on Floor 1.
func _update_exit_glow_visibility() -> void:
	if _exit_glow == null:
		return
	_exit_glow.visible = _floor == _exit_cell3.y
	if _exit_glow.visible:
		var center := uv_to_world_center(_uv_of(_exit_cell3))
		_exit_glow.position = center - _exit_glow.size / 2.0
	if _exit_visual:
		_exit_visual.visible = _exit_glow.visible
		var cs = get_node_or_null("/root/CaveState")
		if _exit_visual.visible and cs:
			# top-left of the pocket's north-west cell, on the west wall
			var nw := Vector3i(cs.ENTRANCE_COL_LO, cs.ENTRY_ROW, cs.ENTRANCE_DEPTH_HI)
			_exit_visual.position = uv_to_world_center(_uv_of(nw)) - Vector2(CELL_W, CELL_H) / 2.0

# ─── "Show me the way back to the exit" (M) — a pure navigation aid over
# already-dug tunnels, both in this 2D view and on CaveMapView's 3D widget.
# Toggled on/off; while on, the route recomputes whenever the player's true
# cell changes (see _process()'s _update_exit_path_if_moved() call).
func _toggle_exit_path() -> void:
	_showing_exit_path = not _showing_exit_path
	var gm = get_node_or_null("/root/GameManager")
	if _showing_exit_path:
		_exit_path_last_from = Vector3i(-99999, -99999, -99999)   # force an immediate recompute
		_update_exit_path_if_moved()
		if _exit_path_cells.is_empty() and gm:
			gm.show_toast("No walkable route back to the exit right now.", 2.0)
	else:
		_exit_path_cells = []
		_refresh_exit_path_visuals()
	if _cave_map and is_instance_valid(_cave_map):
		_cave_map.call("refresh_exit_path")

func _update_exit_path_if_moved() -> void:
	var here := current_true_cell()
	if here == _exit_path_last_from:
		return
	_exit_path_last_from = here
	var cs = get_node_or_null("/root/CaveState")
	_exit_path_cells = cs.shortest_hollow_path(here, _exit_cell3) if cs else []
	_refresh_exit_path_visuals()
	if _cave_map and is_instance_valid(_cave_map):
		_cave_map.call("refresh_exit_path")

## Small gold breadcrumb dots (matching the exit glow's own color) at every
## cached exit-path cell that falls within the CURRENTLY VISIBLE slice — same
## "only draw what the current Front/Side view actually shows" convention as
## every other per-cell 2D marker in this file. Cleared and fully rebuilt on
## every call rather than diffed, matching _refresh_corner_visual()'s own
## pattern — cheap since this only runs on a toggle or an actual cell move,
## never every frame.
func _refresh_exit_path_visuals() -> void:
	for k in _exit_path_visuals.keys():
		var old: Control = _exit_path_visuals[k]
		if is_instance_valid(old):
			old.queue_free()
	_exit_path_visuals.clear()
	if not _showing_exit_path:
		return
	for cell3 in _exit_path_cells:
		if not is_cell_visible(cell3):
			continue
		var uv := _uv_of(cell3)
		var key := Vector2i(uv.x, uv.y)
		if _exit_path_visuals.has(key):
			continue
		var dot := ColorRect.new()
		dot.color = Color(1.0, 0.85, 0.35, 0.8)
		dot.size = Vector2(18, 18)
		dot.position = GRID_ORIGIN + Vector2(uv.x * CELL_W + CELL_W / 2.0 - 9, uv.y * CELL_H + CELL_H / 2.0 - 9)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.z_index = 8
		_world.add_child(dot)
		_exit_path_visuals[key] = dot

## Spends real in-game minutes off the SAME clock as everything else in the
## game — reuses the exact formula scripts/farming/watershed_editor.gd already
## uses for its landscaping tools (_day_timer is real seconds; a full day is
## TimeManager.REAL_SECONDS_PER_DAY seconds = 1440 in-game minutes).
func _spend_time(minutes: float) -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm._day_timer += (minutes / 1440.0) * float(tm.REAL_SECONDS_PER_DAY)

const DIG_HIT_FLASH_SEC := 0.16

## A quick glint on the target cell for EVERY successful hit, not just
## the one that finally breaks through. Multi-hit rock (HARD/UNBREAKABLE-
## adjacent tiers can take several presses — see CaveState.HARDNESS_HITS_BONUS)
## previously gave zero feedback on a non-final hit: the tile looked
## identical before and after, so mashing E while holding a direction into
## the wall felt like the input was being dropped/"buffered" — this is the
## fix, not a collision change. Purely cosmetic, self-frees via tween.
func _flash_dig_hit(uv: Vector2i) -> void:
	var flash := ColorRect.new()
	flash.size = Vector2(CELL_W, CELL_H)
	flash.position = GRID_ORIGIN + Vector2(uv.x * CELL_W, uv.y * CELL_H)
	flash.color = Color(1.0, 1.0, 1.0, 0.3)   # just a glint: the pick and chips show the hit
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.z_index = 10
	_world.add_child(flash)
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.0, DIG_HIT_FLASH_SEC)
	tw.finished.connect(flash.queue_free)

# ─── The pickaxe swing (pick_swing.gd) asks these three ──────────────────────
## The rock a swing would hit right now, NOWHERE if it's already open.
func swing_target() -> Vector3i:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _player_node() == null:
		return NOWHERE
	var t: Vector3i = current_true_cell() + current_facing_cell_offset()
	return NOWHERE if cs.is_hollow(t.x, t.y, t.z) else t

## Holding E keeps swinging, unless you're climbing, at the lift or on the forklift.
func can_swing() -> bool:
	var pmv = get_node_or_null("/root/PlayerMover")
	if _view_transitioning or _passed_out or _player_in_lift or (pmv and pmv.has_method("is_in_forklift") and pmv.is_in_forklift()):
		return false
	return swing_target() != NOWHERE

## The pick lands. {} if you've walked away from that rock.
func swing_landed(target3: Vector3i, clean: bool) -> Dictionary:
	var here3 := current_true_cell()
	var off := target3 - here3
	if _view_transitioning or off.y != 0 or absi(off.x) + absi(off.z) != 1 or get_node("/root/CaveState").is_hollow(target3.x, target3.y, target3.z):
		return {}
	return _dig_cell(here3, target3, _uv_of(target3), CLEAN_DIG_TIME_MIN if clean else DIG_TIME_MIN)

## One hit on `target3` from `here3` (sideways, or straight up/down a shaft).
## Returns the CaveState.dig() result.
func _dig_cell(here3: Vector3i, target3: Vector3i, flash_uv: Vector2i, minutes: float = DIG_TIME_MIN) -> Dictionary:
	var cs = get_node_or_null("/root/CaveState")
	var was_rubble: bool = cs.is_blocked(target3.x, target3.y, target3.z)
	var result: Dictionary = cs.dig(target3.x, target3.y, target3.z, here3)
	if not bool(result.get("ok", false)):
		var reason := String(result.get("reason", ""))
		var gm2 = get_node_or_null("/root/GameManager")
		if gm2:
			if reason == "too hard":
				gm2.show_toast("Solid bedrock — nothing breaks this.", 2.0)
			elif reason == "needs_tool":
				gm2.show_toast("This rock needs %s." % String(result.get("tool", "a better pickaxe")), 2.5)
			elif reason == "needs_band":
				var b: int = int(result.get("band", 2))
				gm2.show_toast("Below here is the %s. To dig down into it you need %s." % [cs.band_name(b), String(result.get("need", ""))], 4.0)
		return result
	_flash_dig_hit(flash_uv)
	_spend_time(RUBBLE_CLEAR_TIME_MIN if was_rubble else minutes)
	var gm = get_node_or_null("/root/GameManager")
	var done: bool = bool(result.get("done", false))
	if was_rubble:
		if done and gm:
			gm.show_toast("Rubble cleared — that cost you hours of daylight.", 2.5)
	elif done:
		var ov := String(result.get("ore_var", ""))
		if ov != "" and gm:
			gm.show_toast("Mined %s!" % ov.replace("_", " ").capitalize(), 2.0)
	if result.has("level_unlocked") and gm:
		var nb: int = int(result["level_unlocked"])
		gm.show_toast("You broke through into Band %d: the %s!" % [nb, cs.band_name(nb)], 3.5)
	if result.has("spring_found"):
		_on_spring_found()
	elif done and cs.near_spring(target3.x, target3.y, target3.z) and _spring_hint_cooldown <= 0.0 and gm:
		_spring_hint_cooldown = 20.0
		gm.show_toast("You hear water dripping somewhere close by…", 2.5)
	if result.has("cave_spring"):
		_refresh_cave_springs()
		if gm:
			gm.show_toast("A spring! This is %s — the same water as up in the forest. You could pipe it up through the cave." % Waters.water_name(String(result["cave_spring"])), 4.0)
	elif done and cs.near_cave_spring(target3) != "" and _spring_hint_cooldown <= 0.0 and gm:
		_spring_hint_cooldown = 20.0
		gm.show_toast("You hear running water behind the rock…", 2.5)
	return result

func _try_place_beam() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or player == null:
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove("beam", BEAM_COST):
		if gm:
			gm.show_toast("Need %d beams to shore this up." % BEAM_COST, 2.5)
		return
	if cs.place_beam(here3.x, here3.y, here3.z):
		_spend_time(BEAM_TIME_MIN)
		if gm:
			gm.show_toast("Beam placed — nearby tunnel is supported.", 2.0)
	else:
		inv.add("beam", BEAM_COST)   # refund — wasn't a valid spot

## Pipes hang wherever the cave is dug out (beam no longer required — see
## CaveState.PIPES_REQUIRE_BEAM, a temporary toggle). Laying an unbroken,
## valve-open chain all the way from a discovered cavern back to the
## entrance (or to the Intake anchor) is what makes
## CaveState.is_cavern_piped()/intake_is_live() true, which is what the
## Manifolds/gas-suppression actually gate on (not just discovery/placement).
## `target` defaults to the sentinel (matches CaveState.dig()'s `from`
## convention) meaning "use the player's current cell" — the existing
## keyboard flow (P key), which places whatever's pending (see
## _set_pending_pipe_part) and computes its ports via _keyboard_ports_for()
## (a simple adjacency snapshot for Straight/Valve; a facing+R-cycled
## rotation choice for Elbow/T/Cross — see that function's own doc for why).
## The full-screen pipe builder (CaveMapView, in builder mode) instead
## passes an explicit `explicit_part` + `explicit_ports` chosen via its own
## select-end -> pick-part -> rotate flow, sharing this exact same
## cost-check/toast/placement logic rather than duplicating it.
func _try_place_pipe_part(target: Vector3i = Vector3i(-99999, -99999, -99999), explicit_part: int = -1, explicit_ports: Array = []) -> bool:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return false
	var here3: Vector3i
	if target.x <= -99999:
		var player := _player_node()
		if player == null:
			return false
		var here_uv := world_to_uv(player.global_position)
		here3 = _cell3(here_uv.x, here_uv.y)
	else:
		here3 = target
	var part: int = explicit_part if explicit_part >= 0 else _pending_pipe_part
	if cs.PIPES_REQUIRE_BEAM and not cs.has_beam(here3.x, here3.y, here3.z):
		if gm:
			gm.show_toast("Pipe needs a board here first — place a beam.", 2.5)
		return false
	var item := String(PIPE_PART_ITEM.get(part, "pipe"))
	var cost := int(PIPE_PART_COST.get(part, 1))
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove(item, cost):
		if gm:
			gm.show_toast("Need %d %s to place a %s here." % [cost, item.replace("_", " "), String(PIPE_PART_LABEL.get(part, "Straight"))], 2.5)
		return false
	var ports: Array = explicit_ports if explicit_part >= 0 else _keyboard_ports_for(part, here3)
	if cs.place_pipe_part(here3.x, here3.y, here3.z, part, ports):
		if gm:
			gm.show_toast("%s hung in place." % String(PIPE_PART_LABEL.get(part, "Straight")), 2.0)
		return true
	else:
		inv.add(item, cost)   # refund — wasn't a valid spot
		return false

## Toggles an already-placed VALVE cell open/closed — a distinct action from
## placement (the player might walk back to a junction they built earlier
## and change their mind about which branch is live).
func _try_toggle_pipe_valve(target: Vector3i = Vector3i(-99999, -99999, -99999)) -> void:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return
	var here3: Vector3i
	if target.x <= -99999:
		var player := _player_node()
		if player == null:
			return
		var here_uv := world_to_uv(player.global_position)
		here3 = _cell3(here_uv.x, here_uv.y)
	else:
		here3 = target
	var vlayer := ""   # the yeast vent's valve first, then the air pipe's
	for l in [cs.LAYER_VENT, cs.LAYER_AIR]:
		if vlayer == "" and cs.pipe_part_at(here3.x, here3.y, here3.z, l) == 3:   # CaveState.PipePartType.VALVE
			vlayer = l
	if vlayer == "":
		if gm:
			gm.show_toast("No valve here.", 1.5)
		return
	var now_open: bool = not cs.is_valve_open(here3.x, here3.y, here3.z, vlayer)
	cs.set_valve_open(here3.x, here3.y, here3.z, now_open, vlayer)
	if gm:
		gm.show_toast("%s valve %s. (Set an exact %% in its menu.)" % ["Yeast vent" if vlayer == cs.LAYER_VENT else "Air pipe", "opened to 100%" if now_open else "closed"], 1.8)
	_update_status_label()

## Places a whole bulk straight run (3 or 5 cells) in one action, extending
## from an open end `source` along `dir` — the pipe builder's "select an
## end, pick a bulk-run part, Place" flow (nothing to rotate, it's just N
## Straights in a fixed axis). Rejects the WHOLE span (spends nothing) if
## CaveState.validate_bulk_from_end() finds any problem, rather than
## silently placing a partial run.
func _try_place_bulk_pipe_run(source: Vector3i, dir: Vector3i, n: int) -> bool:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return false
	var result: Dictionary = cs.validate_bulk_from_end(source, dir, n)
	if not bool(result.get("ok", false)):
		if gm:
			gm.show_toast("Can't lay that run — %s." % String(result.get("reason", "invalid")), 2.5)
		return false
	var item := "cave_pipe_3" if n == 3 else "cave_pipe_5"
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove(item, 1):
		if gm:
			gm.show_toast("Need a %s to lay this run." % item.replace("_", " "), 2.5)
		return false
	var cells: Array = result.get("cells", [])
	for c in cells:
		cs.place_pipe_part(c.x, c.y, c.z, 0, [dir, -dir])   # STRAIGHT, uniform in-line ports
	if gm:
		gm.show_toast("Laid a %d-cell pipe run." % n, 2.0)
	return true

## Swaps an already-placed part for a different one at the SAME cell — the
## pipe builder's "click an existing part to edit it" flow. Refunds the old
## part's cost back to inventory and charges the new one, same as a fresh
## placement. `new_part`/`ports` come from the builder's own pick+rotate
## step (see CaveMapView._on_place_pressed's editing branch).
func _try_replace_pipe_part(cell: Vector3i, new_part: int, ports: Array, layer: String = "air") -> bool:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return false
	var old_part: int = cs.pipe_part_at(cell.x, cell.y, cell.z, layer)
	if old_part == -1:
		return false
	var new_item := String(PIPE_PART_ITEM.get(new_part, "pipe"))
	var new_cost := int(PIPE_PART_COST.get(new_part, 1))
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv == null or not inv.remove(new_item, new_cost):
		if gm:
			gm.show_toast("Need %d %s to swap in a %s here." % [new_cost, new_item.replace("_", " "), String(PIPE_PART_LABEL.get(new_part, "Straight"))], 2.5)
		return false
	var old_item := String(PIPE_PART_ITEM.get(old_part, "pipe"))
	var old_cost := int(PIPE_PART_COST.get(old_part, 1))
	cs.remove_pipe_part(cell.x, cell.y, cell.z, layer)
	cs.place_pipe_part(cell.x, cell.y, cell.z, new_part, ports, layer)
	inv.add(old_item, old_cost)   # refund the part that got swapped out
	if gm:
		gm.show_toast("Swapped in a %s." % String(PIPE_PART_LABEL.get(new_part, "Straight")), 2.0)
	return true

## Q / Z (pad: tap / hold B): go DOWN (dir = +1) or UP (dir = -1) a floor
## right where you stand. If the square above/below is already open you climb
## through; otherwise you dig at it (same hits, tools and time as sideways)
## and climb through the moment it breaks open.
func _try_vertical(dir: int) -> void:
	if _view_transitioning:
		return
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or player == null:
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	var target3 := here3 + Vector3i(0, dir, 0)
	if target3.y < 0:
		if gm:
			gm.show_toast("This is the top of the mountain.", 2.0)
		return
	if target3.y >= cs.ROWS:
		if gm:
			gm.show_toast("Nothing below this but the mountain's roots.", 2.0)
		return
	if not cs.in_floor(target3):
		if gm:
			gm.show_toast("Solid mountain %s this spot — the floor %s is smaller here." % ["above" if dir < 0 else "below", "above" if dir < 0 else "below"], 2.5)
		return
	if cs.waterfall_blocks(here3, target3):
		if gm:
			gm.show_toast("The waterfall pours down too hard to climb — it freezes over in winter.", 3.0)
		return
	var carry = get_node_or_null("/root/CarryState")
	if carry and carry.has_method("is_wheelbarrow") and carry.is_wheelbarrow():
		if gm:
			gm.show_toast("You can't climb a ladder pushing a wheelbarrow — the lift takes it once it has a cart deck.", 3.0)
		return
	if not cs.is_hollow(target3.x, target3.y, target3.z):
		var result := _dig_cell(here3, target3, here_uv)
		if not bool(result.get("done", false)):
			return   # still chipping away (or blocked — the toast said why)
	else:
		# already open below (a landing chamber, a natural drop): the band's
		# gate still has to be passed the first time down (12-02)
		var why: String = cs.enter_band_check(here3, target3)
		if why != "":
			if gm:
				gm.show_toast("To go down into %s you need %s." % [cs.band_name(cs.band_of_row(target3.y)), why], 3.5)
			return
	_change_floor(target3.y)

## Fade out, show `row`, fade back in. The player keeps the same (col, depth).
func _change_floor(row: int) -> void:
	if _view_transitioning or row == _floor:
		return
	_view_transitioning = true
	var fade_in := create_tween()
	fade_in.tween_property(_view_transition_rect, "color:a", 1.0, FLOOR_FADE_SEC)
	await fade_in.finished
	_set_floor(row)
	var fade_out := create_tween()
	fade_out.tween_property(_view_transition_rect, "color:a", 0.0, FLOOR_FADE_SEC)
	await fade_out.finished
	_view_transitioning = false
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs and gm:
		gm.show_toast(cs.floor_name(row) + ("" if row < cs.ENTRY_ROW else "  ·  " + cs.band_name(cs.band_of_row(row))), 1.6)

## Switch the shown floor instantly (no fade) — the player stays on the same
## square; `land_at` (optional) moves them to that cell instead (the lift).
func _set_floor(row: int, land_at: Vector3i = Vector3i(-99999, -99999, -99999)) -> void:
	var player := _player_node()
	var keep: Vector3i = current_true_cell()
	_floor = row
	var cs = get_node_or_null("/root/CaveState")
	if cs:
		cs.note_floor_reached(row)
	# paint the new floor and bring its collision up to date BEFORE moving the
	# player — otherwise they can land inside the old floor's rock for a frame
	# and get shoved out (floors don't line up under the real map, 12-02)
	_paint_all()
	if _layer and _layer.has_method("update_internals"):
		_layer.update_internals()
	if player:
		var to: Vector3i = land_at if land_at.x > -99999 else keep
		player.global_position = uv_to_world_center(_uv_of(to))
		if player is CharacterBody2D:
			player.velocity = Vector2.ZERO
	_update_floor_props()
	_update_status_label()
	_refresh_exit_path_visuals()
	_refresh_placed_keg_visuals()
	if _cave_map and is_instance_valid(_cave_map) and _cave_map.has_method("refresh_terrain"):
		_cave_map.refresh_terrain()

## Wild Yeast Cavern discovery — a cheap O(1) dict lookup, so it runs every
## frame (unlike the structural tick below, which is gated to once a second
## because it's a real neighborhood scan).
func _check_cavern_discovery() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null:
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	_check_push_spots(cs, here3)
	var sea = get_node_or_null("/root/CaveSeasons")
	if sea and cs.is_cavern_cell(here3.x, here3.y, here3.z):
		sea.note_seen(cs.cavern_id_at(here3.x, here3.y, here3.z))
	var found: Dictionary = cs.check_discovery(here3.x, here3.y, here3.z)
	if found.is_empty():
		_check_yeast_vent_prompt(cs, here3)
		return
	_rock_marks.refresh_bloom(_floor)   # found: its trail of bloom has done its job
	_look_cell = NOWHERE
	# Cavern discovery doesn't fire CaveState.cell_changed (just an internal
	# flag flip), so the map needs an explicit nudge to show it in green.
	if _cave_map and is_instance_valid(_cave_map):
		_cave_map.refresh_terrain()
	var gm = get_node_or_null("/root/GameManager")
	if gm == null:
		return
	var tier: int = int(found.get("tier", 1))
	var note_key: String = String(found.get("note_key", ""))
	var display := note_key.capitalize()
	if FlavorDatabase.has_note(note_key):
		display = FlavorDatabase.get_note(note_key).display
	if tier >= 3:
		gm.show_toast("RARE FIND — a Wild Yeast Cavern: %s! Worth a fortune, once you can tap it safely." % display, 4.0)
	else:
		gm.show_toast("You've broken into a Wild Yeast Cavern: %s!" % display, 3.0)

# ─── Yeast vents (user 12-21, Cave_Yeast_Pipework_Design.md §2) ──────────────
# Step into a discovered Wild Yeast Cavern that isn't on the vents yet and the
# game offers to lay the OG's pipe back to your network (CaveState's auto
# layer). Unlocked by Brad + Wren's lesson. "Not now" stays quiet for that
# cavern until a later day.
const VENT_LESSON_ID := "brad_wren_yeast_vents"
var _vent_prompt: CanvasLayer = null
var _vent_snoozed: Dictionary = {}   # cavern_id -> game day of "Not now"

func yeast_vents_unlocked() -> bool:
	var lr = get_node_or_null("/root/LessonRunner")
	return lr != null and (lr.has_flag("yeast_vents_unlocked") or lr.completed.has(VENT_LESSON_ID))

func _vent_today() -> int:
	var tm = get_node_or_null("/root/TimeManager")
	return tm.total_day_count() if tm else 0

func _check_yeast_vent_prompt(cs, here3: Vector3i) -> void:
	if (_vent_prompt != null and is_instance_valid(_vent_prompt)) or is_walking_route():
		return
	if _cave_map and is_instance_valid(_cave_map) and _cave_map.builder_mode_active:
		return
	if not cs.is_cavern_cell(here3.x, here3.y, here3.z):
		return
	var cid: int = cs.cavern_id_at(here3.x, here3.y, here3.z)
	if cid < 0 or not cs._cavern_discovered.has(cid) or cs.is_cavern_piped(cid) or cs.has_pending_route(cid):
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return
	if not yeast_vents_unlocked():
		# Brad + Wren's tutorial starts right here, any day (user 12-22); its
		# dialogue unlocks the vents, and then this prompt opens on its own.
		var lr = get_node_or_null("/root/LessonRunner")
		if lr and lr.has_method("try_start_cavern_lesson"):
			lr.try_start_cavern_lesson()
		return
	if int(_vent_snoozed.get(cid, -1)) == _vent_today():
		return
	show_yeast_vent_prompt(cid)

func _cavern_note_display(cs, cid: int) -> String:
	for c in cs._cavern_defs():
		if int(c["id"]) == cid:
			return YeastBlend.note_display(String(c["note_key"]))
	return "Wild Yeast"

func _pipe_count() -> int:
	var inv = get_node_or_null("/root/CraftingInventory")
	return int(inv.get_count("pipe")) if inv else 0

## The "Connect this cavern to the OG's yeast vents?" note.
func show_yeast_vent_prompt(cid: int) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var plan: Dictionary = cs.plan_yeast_route(cid)
	var layer := CanvasLayer.new()
	layer.name = "YeastVentPrompt"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_vent_prompt = layer
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.35)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -230
	panel.offset_right = 230
	panel.offset_top = -120
	panel.offset_bottom = 120
	layer.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Wild Yeast Cavern: %s" % _cavern_note_display(cs, cid)
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var body := Label.new()
	body.add_theme_font_size_override("font_size", 13)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	var pipes := _pipe_count()
	if bool(plan.get("ok", false)):
		var cost: int = int(plan["cost"])
		body.text = "Connect this cavern to the OG's yeast vents?\nShortest path: %d squares, %s.\nOr walk the route yourself and the pipe follows you.\nYou have %d pipe." % [cost, _join_text(cs, plan["attach"]), pipes]
		if pipes < cost:
			body.text += "\n(Short on pipe? It lays what it can and finishes when you bring more.)"
		_vent_btn(row, "Shortest path", func():
			_close_vent_prompt()
			lay_yeast_plan(plan))
		_vent_btn(row, "Walk it", func():
			_close_vent_prompt()
			start_route_walk(cid))
	else:
		body.text = String(plan.get("reason", "This cavern can't be piped yet."))
	_vent_btn(row, "Not now", func():
		_vent_snoozed[cid] = _vent_today()
		_close_vent_prompt())
	add_child(layer)
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
		ms.focus_first_control(layer)

# ─── "All your yeast vent valves are shut" (user 12-23) ────────────────────────
# A message the moment the last one is shut, and a question at the way out
# (the front exit and the back exit to the forest) while they all stay shut.
# "Leave anyway" isn't asked again until a valve changes.
var _yeast_all_shut := false
var _leave_ok_while_shut := false
var _leave_prompt: CanvasLayer = null

const ALL_SHUT_TEXT := "All your yeast vent valves are shut. No wild yeast air reaches the vents until you open one."

func _on_pipes_changed_vents() -> void:
	_refresh_pipe_legend()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var shut: bool = cs.all_yeast_valves_shut()
	if shut != _yeast_all_shut:
		_leave_ok_while_shut = false
	if shut and not _yeast_all_shut:
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("show_toast"):
			gm.show_toast(ALL_SHUT_TEXT, 5.0)
	_yeast_all_shut = shut

## SceneDoor's leave guard: text to ask about before the player leaves, or "".
func leave_warning() -> String:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _leave_ok_while_shut or not cs.all_yeast_valves_shut():
		return ""
	return ALL_SHUT_TEXT

func confirm_leave(door: Node2D, go: Callable) -> void:
	if _leave_prompt != null and is_instance_valid(_leave_prompt):
		return
	var layer := CanvasLayer.new()
	layer.name = "LeaveCavePrompt"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_leave_prompt = layer
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.35)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -240
	panel.offset_right = 240
	panel.offset_top = -100
	panel.offset_bottom = 100
	layer.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Yeast vent valves all shut"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.6, 0.5))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var body := Label.new()
	body.text = ALL_SHUT_TEXT + "\nLeave the cave anyway?"
	body.add_theme_font_size_override("font_size", 15)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	_vent_btn(row, "Stay", func():
		_close_leave_prompt()
		_step_back_from(door))
	_vent_btn(row, "Leave anyway", func():
		_leave_ok_while_shut = true
		_close_leave_prompt()
		go.call())
	add_child(layer)
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
		ms.focus_first_control(layer)

func _close_leave_prompt() -> void:
	if _leave_prompt != null and is_instance_valid(_leave_prompt):
		_leave_prompt.queue_free()
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
	_leave_prompt = null

## "Stay": put the player a step back inside, off the door, so it doesn't ask again at once.
func _step_back_from(door: Node2D) -> void:
	var pl := _player_node()
	if pl == null or door == null:
		return
	var away: Vector2 = pl.global_position - door.global_position
	var dirs: Array = [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]
	dirs.sort_custom(func(a, b): return a.dot(away) > b.dot(away))
	var cs = get_node_or_null("/root/CaveState")
	for d in dirs:   # the way back in: open floor, a square off the door
		var p: Vector2 = door.global_position + d * 72.0
		var c := _cell3(world_to_uv(p).x, world_to_uv(p).y)
		if cs == null or cs.is_hollow(c.x, c.y, c.z):
			pl.global_position = p
			return
	pl.global_position = door.global_position + (away.normalized() if away.length() > 1.0 else Vector2.RIGHT) * 72.0

func _vent_btn(row: HBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(120, 36)
	b.pressed.connect(cb)
	row.add_child(b)

func _close_vent_prompt() -> void:
	if _vent_prompt != null and is_instance_valid(_vent_prompt):
		_vent_prompt.queue_free()
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
	_vent_prompt = null

## Lay a planned route with the pipe in the bag (1 a square); whatever's left
## waits as a ghost for the next visit.
func lay_yeast_plan(plan: Dictionary) -> Dictionary:
	var cs = get_node_or_null("/root/CaveState")
	var inv = get_node_or_null("/root/CraftingInventory")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or not bool(plan.get("ok", false)):
		return {"laid": 0, "remaining": 0}
	var r: Dictionary = cs.lay_or_queue_yeast_route(plan, _pipe_count())
	if inv and int(r["laid"]) > 0:
		inv.remove("pipe", int(r["laid"]))
	var cid: int = int(plan.get("cavern_id", -1))
	var nm := _cavern_note_display(cs, cid)
	if gm:
		if int(r["remaining"]) == 0:
			gm.show_toast("Laid %d pipe — %s is on the yeast vents! Turn them on at a manifold." % [int(r["laid"]), nm], 4.0)
		else:
			gm.show_toast("Laid %d pipe toward %s — %d squares to go. Bring more pipe and it'll finish next visit." % [int(r["laid"]), nm, int(r["remaining"])], 4.5)
	var lr = get_node_or_null("/root/LessonRunner")
	if lr and int(r["remaining"]) == 0:
		lr.notify("yeast_cavern_piped", {"cavern_id": cid})
	_update_status_label()
	return r

## Coming back into the cave with pipe finishes any half-laid route.
func _continue_pending_vent_routes() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var inv = get_node_or_null("/root/CraftingInventory")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or cs.pending_yeast_routes().is_empty():
		return
	var report: Array = cs.continue_pending_routes(_pipe_count())
	var lines: Array = []
	for e in report:
		if inv and int(e["laid"]) > 0:
			inv.remove("pipe", int(e["laid"]))
		var nm := _cavern_note_display(cs, int(e["cavern_id"]))
		if bool(e["blocked"]):
			lines.append("The pipe route to %s is blocked — walk into the cavern to pick a new one." % nm)
		else:
			lines.append("Laid %d more pipe toward %s: %d squares left." % [int(e["laid"]), nm, int(e["remaining"])])
			if int(e["remaining"]) == 0:
				var lr = get_node_or_null("/root/LessonRunner")
				if lr:
					lr.notify("yeast_cavern_piped", {"cavern_id": int(e["cavern_id"])})
	if gm and not lines.is_empty():
		gm.show_toast("\n".join(lines), 4.0)

## "joining your yeast pipe" / "joining at the cave entrance" for a plan's attach square.
func _join_text(cs, attach: Vector3i) -> String:
	if cs.is_entrance_pocket(attach.x, attach.y, attach.z):
		return "running to the cave entrance"
	return "joining your nearest yeast pipe (the T goes in free)"

# ─── "Walk it" (user 12-21): the pipe follows your steps ─────────────────────
# Start in the cavern. A gold dotted trail follows each square you step on;
# stepping back over it erases it. Reach any yeast pipe (or the cave
# entrance) and it asks "Lay pipe here?" — the T goes in where you joined.
var _walk_cid: int = -1
var _walk_trail: Array = []            # Vector3i, cavern end first
var _walk_last: Vector3i = Vector3i(-99999, -99999, -99999)
var _walk_off: bool = false            # stepped off the trail; waiting to come back
var _walk_attach: Dictionary = {}      # yeast_attach_cells() cache
var _walk_layer: Node2D = null
var _walk_hud: CanvasLayer = null
var _walk_hud_label: Label = null
var _walk_confirm: CanvasLayer = null

func is_walking_route() -> bool:
	return _walk_cid >= 0

func walk_trail() -> Array:
	return _walk_trail.duplicate()

func start_route_walk(cid: int) -> bool:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return false
	var here := current_true_cell()
	if not cs.is_cavern_cell(here.x, here.y, here.z) or cs.cavern_id_at(here.x, here.y, here.z) != cid:
		if gm:
			gm.show_toast("Stand in the cavern to start walking a pipe route.", 2.5)
		return false
	end_route_walk()
	_walk_cid = cid
	_walk_trail = [here]
	_walk_last = here
	_walk_off = false
	_refresh_walk_attach()
	if not cs.pipes_changed.is_connected(_refresh_walk_attach):
		cs.pipes_changed.connect(_refresh_walk_attach)
	_walk_layer = Node2D.new()
	_walk_layer.name = "VentWalkTrail"
	_walk_layer.z_index = 2
	_walk_layer.draw.connect(_draw_walk_trail)
	_world.add_child(_walk_layer)
	_build_walk_hud()
	_walk_redraw()
	if gm:
		gm.show_toast("Walk to a yeast pipe or the cave entrance — the gold trail is where the pipe goes. Step back to erase.", 4.0)
	return true

func end_route_walk() -> void:
	_close_walk_confirm()
	var cs = get_node_or_null("/root/CaveState")
	if cs and cs.pipes_changed.is_connected(_refresh_walk_attach):
		cs.pipes_changed.disconnect(_refresh_walk_attach)
	if _walk_layer and is_instance_valid(_walk_layer):
		_walk_layer.queue_free()
	if _walk_hud and is_instance_valid(_walk_hud):
		_walk_hud.queue_free()
	_walk_layer = null
	_walk_hud = null
	_walk_hud_label = null
	_walk_cid = -1
	_walk_trail = []
	_walk_off = false

func _refresh_walk_attach() -> void:
	_walk_attach = {}
	var cs = get_node_or_null("/root/CaveState")
	if cs:
		for c in cs.yeast_attach_cells():
			_walk_attach[c] = true
	if _walk_layer and is_instance_valid(_walk_layer):
		_walk_layer.queue_redraw()

## Called every frame while walking; only acts when you reach a new square.
func _update_route_walk() -> void:
	if not is_walking_route() or (_walk_confirm != null and is_instance_valid(_walk_confirm)):
		return
	if _player_node() == null:
		return
	var here := current_true_cell()
	if here == _walk_last:
		return
	_walk_last = here
	walk_step(here)

## One step of the walk onto `here` (public so tests can walk it).
func walk_step(here: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null or not is_walking_route():
		return
	var idx: int = _walk_trail.find(here)
	if idx >= 0:   # back over the trail: erase everything past this square
		_walk_trail.resize(idx + 1)
		_walk_off = false
		_walk_redraw()
		return
	var end: Vector3i = _walk_trail[-1]
	var adjacent: bool = (here - end).length_squared() == 1
	if adjacent and _walk_attach.has(here):
		_walk_off = true   # you're past the trail's end until you choose
		_show_walk_confirm(here)
		_walk_redraw()
		return
	if cs.is_cavern_cell(here.x, here.y, here.z) and cs.cavern_id_at(here.x, here.y, here.z) == _walk_cid:
		_walk_trail = [here]   # still in the cavern: the trail starts where you leave it
		_walk_off = false
		_walk_redraw()
		return
	if _walk_off:
		return
	if not adjacent:
		_walk_off = true
		if gm:
			gm.show_toast("You've left the trail — step back onto the gold dots.", 2.5)
		_walk_redraw()
		return
	if not cs.is_route_cell_ok(here):
		_walk_off = true
		if gm:
			if cs.pipe_part_at(here.x, here.y, here.z, cs.LAYER_VENT) == 3:
				gm.show_toast("A valve is in the way — join next to it, or step back.", 2.5)
			elif cs.pipe_part_at(here.x, here.y, here.z, cs.LAYER_VENT) != -1:
				gm.show_toast("That yeast vent isn't flowing — step back and go around.", 2.5)
			else:
				gm.show_toast("The pipe can't go through here — step back.", 2.5)
		_walk_redraw()
		return
	_walk_trail.append(here)
	_walk_redraw()

func _walk_redraw() -> void:
	if _walk_layer and is_instance_valid(_walk_layer):
		_walk_layer.queue_redraw()
	if _walk_hud_label and is_instance_valid(_walk_hud_label):
		var cs = get_node_or_null("/root/CaveState")
		var nm := _cavern_note_display(cs, _walk_cid) if cs else "the cavern"
		var squares: int = max(0, _walk_trail.size() - 1)
		if _walk_confirm != null and is_instance_valid(_walk_confirm):
			_walk_hud_label.text = "You've reached the yeast vents."
		elif _walk_off:
			_walk_hud_label.text = "Off the trail — step back onto the gold dots."
		else:
			_walk_hud_label.text = "Walking a yeast-vent route from %s · %d squares · You have %d pipe\nWalk to a yeast pipe or the cave entrance." % [nm, squares, _pipe_count()]

func _build_walk_hud() -> void:
	_walk_hud = CanvasLayer.new()
	_walk_hud.name = "VentWalkHud"
	_walk_hud.layer = 90
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -260
	panel.offset_right = 260
	panel.offset_top = 10
	panel.offset_bottom = 70
	_walk_hud.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	_walk_hud_label = Label.new()
	_walk_hud_label.add_theme_font_size_override("font_size", 13)
	_walk_hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_walk_hud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_walk_hud_label)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(end_route_walk)
	row.add_child(cancel)
	add_child(_walk_hud)

func _draw_walk_trail() -> void:
	if _walk_layer == null:
		return
	var gold := Color(1.0, 0.82, 0.3)
	var dark := Color(0.1, 0.07, 0.02, 0.8)
	# Faint gold boxes on every square you can join (yeast pipe / entrance).
	for c in _walk_attach.keys():
		if c.y != _floor:
			continue
		var p := uv_to_world_center(_uv_of(c))
		_walk_layer.draw_rect(Rect2(p - Vector2(28, 28), Vector2(56, 56)), Color(1.0, 0.82, 0.3, 0.55), false, 2.0)
	for i in _walk_trail.size():
		var c: Vector3i = _walk_trail[i]
		if c.y != _floor:
			continue
		var p := uv_to_world_center(_uv_of(c))
		if i + 1 < _walk_trail.size():
			var n: Vector3i = _walk_trail[i + 1]
			if n.y == _floor:
				var q := uv_to_world_center(_uv_of(n))
				for k in [0.25, 0.5, 0.75]:
					_walk_layer.draw_circle(p.lerp(q, k), 4.0, dark)
					_walk_layer.draw_circle(p.lerp(q, k), 3.0, gold)
			else:
				_walk_layer.draw_arc(p, 16.0, 0.0, TAU, 20, gold, 3.0)   # up / down a floor
		if i > 0 and _walk_trail[i - 1].y != _floor:
			_walk_layer.draw_arc(p, 16.0, 0.0, TAU, 20, gold, 3.0)
		var r: float = 9.0 if i == 0 else 6.0
		_walk_layer.draw_circle(p, r + 1.5, dark)
		_walk_layer.draw_circle(p, r, Color(0.55, 0.9, 0.45) if i == 0 else gold)

func _show_walk_confirm(attach: Vector3i) -> void:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return
	var plan: Dictionary = cs.plan_from_walk(_walk_cid, _walk_trail + [attach])
	if not bool(plan.get("ok", false)):
		if gm:
			gm.show_toast(String(plan.get("reason", "Can't lay pipe along that walk.")), 3.0)
		return
	var cost: int = int(plan["cost"])
	var pipes := _pipe_count()
	var layer := CanvasLayer.new()
	layer.name = "VentWalkConfirm"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_walk_confirm = layer
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -220
	panel.offset_right = 220
	panel.offset_top = -170
	panel.offset_bottom = -20
	layer.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Lay pipe here?"
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var body := Label.new()
	body.add_theme_font_size_override("font_size", 13)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var where := "It joins at the cave entrance." if cs.is_entrance_pocket(attach.x, attach.y, attach.z) \
		else "A T goes in here, on your yeast pipe (free)."
	body.text = "%d squares · You have %d pipe\n%s" % [cost, pipes, where]
	if pipes < cost:
		body.text += "\n(It lays what it can and finishes when you bring more pipe.)"
	vb.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vb.add_child(row)
	_vent_btn(row, "Lay pipe", func():
		end_route_walk()
		lay_yeast_plan(plan))
	_vent_btn(row, "Keep walking", func():
		_close_walk_confirm()
		_walk_redraw())
	_vent_btn(row, "Cancel", func():
		end_route_walk())
	add_child(layer)
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
		ms.focus_first_control(layer)

func _close_walk_confirm() -> void:
	if _walk_confirm != null and is_instance_valid(_walk_confirm):
		_walk_confirm.queue_free()
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
	_walk_confirm = null

# ─── Click a pipe to change it (user 12-21) ──────────────────────────────────
# Click any pipe square in the cave (or stand on one and press V) for a small
# menu: Straight / Elbow / T / Cross / Valve, plus the % slider on a valve.
# A T or Cross (or elbow) that could face more than one way asks which side
# the new opening goes.
const _DIR_LABEL := {
	Vector3i(1, 0, 0): "→ East", Vector3i(-1, 0, 0): "← West",
	Vector3i(0, 0, 1): "↑ North", Vector3i(0, 0, -1): "↓ South",
	Vector3i(0, -1, 0): "Up a floor", Vector3i(0, 1, 0): "Down a floor",
}
const _MENU_PARTS := [0, 4, 1, 2, 3]   # Straight, Elbow, T, Cross, Valve
const _MENU_PART_SHORT := { 0: "Straight", 1: "T", 2: "Cross", 3: "Valve", 4: "Elbow" }
var _pipe_menu: CanvasLayer = null
var _pipe_menu_cell: Vector3i = Vector3i(-99999, -99999, -99999)
var _pipe_menu_box: VBoxContainer = null
var _pipe_menu_readout: Label = null
var _pipe_menu_title: Label = null

func is_pipe_menu_open() -> bool:
	return _pipe_menu != null and is_instance_valid(_pipe_menu)

var _pipe_menu_layer := "air"   # which pipe in the square the menu is for

## `layer` "" = the square's yeast vent if it has one, else its air pipe.
func open_pipe_menu(cell: Vector3i, pipe_layer: String = "") -> bool:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return false
	var layers: Array = cs.pipe_layers_at(cell.x, cell.y, cell.z)
	if layers.is_empty():
		return false
	if pipe_layer == "" or not layers.has(pipe_layer):
		pipe_layer = String(layers[0])
	_pipe_menu_layer = pipe_layer
	if not is_pipe_menu_open():
		var layer := CanvasLayer.new()
		layer.name = "CavePipeMenu"
		layer.layer = 93
		layer.process_mode = Node.PROCESS_MODE_ALWAYS
		var panel := PanelContainer.new()
		panel.anchor_left = 0.5
		panel.anchor_right = 0.5
		panel.anchor_top = 1.0
		panel.anchor_bottom = 1.0
		panel.offset_left = -250
		panel.offset_right = 250
		panel.offset_top = -230
		panel.offset_bottom = -16
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		layer.add_child(panel)
		_pipe_menu_box = VBoxContainer.new()
		_pipe_menu_box.add_theme_constant_override("separation", 8)
		panel.add_child(_pipe_menu_box)
		_pipe_menu = layer
		add_child(layer)
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.push()
	_pipe_menu_cell = cell
	_build_pipe_menu(-1)
	return true

## Focus the menu's first button once it's settled (pad / keyboard play).
func _focus_pipe_menu() -> void:
	if not is_pipe_menu_open() or _pipe_menu_box == null:
		return
	for b in _pipe_menu_box.find_children("*", "BaseButton", true, false):
		if b.is_inside_tree() and not b.is_queued_for_deletion() and not b.disabled:
			b.grab_focus()
			return

func close_pipe_menu() -> void:
	if is_pipe_menu_open():
		_pipe_menu.queue_free()
		var ms = get_node_or_null("/root/MenuStack")
		if ms:
			ms.pop()
	_pipe_menu = null
	_pipe_menu_box = null
	_pipe_menu_readout = null

func _pipe_role_text(role: String, layer: String = "air") -> String:
	if layer == "vent":
		return "yeast vent (silver duct)"
	match role:
		"yeast": return "small yeast pipe"
		"cip": return "cleaning pipe"
		"transfer": return "transfer pipe"
		"airflow": return "air pipe (blue)"
	return "pipe"

## picking = -1: the part list (and valve slider); else the "which way does
## the opening face?" step for that part.
func _build_pipe_menu(picking: int) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _pipe_menu_box == null:
		return
	for ch in _pipe_menu_box.get_children():
		_pipe_menu_box.remove_child(ch)
		ch.queue_free()
	_pipe_menu_readout = null
	var cell := _pipe_menu_cell
	var L := _pipe_menu_layer
	var part: int = cs.pipe_part_at(cell.x, cell.y, cell.z, L)
	if part == -1:
		close_pipe_menu()
		return
	var role: String = CavePipeRoles.role_for_cell(cs, cell, L)
	var title := Label.new()
	title.add_theme_font_size_override("font_size", 17)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var nm := String(PIPE_PART_LABEL.get(part, "Pipe"))
	if part == 3:
		nm += " (%d%%)" % cs.valve_percent(cell.x, cell.y, cell.z, L)
	title.text = "%s · %s" % [nm, _pipe_role_text(role, L)]
	title.add_theme_color_override("font_color", CavePipeRoles.color_for_role(role).lightened(0.3))
	_pipe_menu_box.add_child(title)
	_pipe_menu_title = title
	var other: String = cs.LAYER_AIR if L == cs.LAYER_VENT else cs.LAYER_VENT
	if cs.pipe_part_at(cell.x, cell.y, cell.z, other) != -1 and picking < 0:
		var sw := Button.new()   # both pipes share this square: switch to the other one
		sw.text = "Switch to the %s here" % ("air pipe" if other == cs.LAYER_AIR else "yeast vent")
		sw.custom_minimum_size = Vector2(240, 30)
		sw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		sw.pressed.connect(func():
			_pipe_menu_layer = other
			_build_pipe_menu(-1))
		_pipe_menu_box.add_child(sw)
	if picking >= 0:
		_build_direction_step(cs, cell, picking)
		return
	var hint := Label.new()
	hint.add_theme_font_size_override("font_size", 12)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.text = "Swap this part — the old one goes back in your bag."
	_pipe_menu_box.add_child(hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	_pipe_menu_box.add_child(row)
	var inv = get_node_or_null("/root/CraftingInventory")
	for p in _MENU_PARTS:
		var b := Button.new()
		var have: int = int(inv.get_count(String(PIPE_PART_ITEM[p]))) if inv else 0
		b.text = "%s (%d)" % [_MENU_PART_SHORT[p], have]
		b.tooltip_text = "Uses 1 %s" % String(PIPE_PART_ITEM[p]).replace("_", " ")
		b.custom_minimum_size = Vector2(86, 34)
		var turnable: bool = p in [1, 2, 4]
		if p == part and not turnable:
			b.disabled = true
		elif p == part:
			b.text = "Turn %s" % _MENU_PART_SHORT[p]
		b.pressed.connect(_on_pipe_menu_part.bind(p))
		row.add_child(b)
	if part == 3:
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.step = cs.VALVE_STEP
		slider.value = cs.valve_percent(cell.x, cell.y, cell.z, L)
		slider.custom_minimum_size = Vector2(360, 24)
		slider.value_changed.connect(_on_pipe_menu_slider)
		_pipe_menu_box.add_child(slider)
		_pipe_menu_readout = Label.new()
		_pipe_menu_readout.add_theme_font_size_override("font_size", 12)
		_pipe_menu_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_pipe_menu_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_pipe_menu_box.add_child(_pipe_menu_readout)
		_update_pipe_menu_readout()
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(100, 32)
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(close_pipe_menu)
	_pipe_menu_box.add_child(done)
	_focus_pipe_menu.call_deferred()

func _build_direction_step(cs, cell: Vector3i, p: int) -> void:
	var opts: Array = _sorted_options(cs.swap_port_options(cell, p, _pipe_menu_layer), cs.linked_ports(cell, _pipe_menu_layer))
	var linked: Array = cs.linked_ports(cell, _pipe_menu_layer)
	var ask := Label.new()
	ask.add_theme_font_size_override("font_size", 13)
	ask.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ask.text = "Which way should the %s's new opening face?" % _MENU_PART_SHORT[p]
	_pipe_menu_box.add_child(ask)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_pipe_menu_box.add_child(grid)
	for opt in opts:
		var b := Button.new()
		b.text = _opening_text(opt, linked)
		b.custom_minimum_size = Vector2(140, 34)
		b.pressed.connect(_apply_pipe_swap.bind(p, opt))
		grid.add_child(b)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(100, 32)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_build_pipe_menu.bind(-1))
	_pipe_menu_box.add_child(back)
	_focus_pipe_menu.call_deferred()

## Sideways openings first (East, West, North, South), then up / down a floor.
func _sorted_options(opts: Array, linked: Array) -> Array:
	var order: Array = _DIR_LABEL.keys()
	var rank := func(opt: Array) -> int:
		var r := 0
		for o in opt:
			if not linked.has(o):
				r = r * 10 + order.find(o)
		return r
	var out := opts.duplicate()
	out.sort_custom(func(a, b): return rank.call(a) < rank.call(b))
	return out

## "→ East" — the ports this option opens that aren't joined to anything yet.
func _opening_text(opt: Array, linked: Array) -> String:
	var names: Array = []
	for o in opt:
		if not linked.has(o):
			names.append(String(_DIR_LABEL.get(o, str(o))))
	if names.is_empty():
		for o in opt:
			names.append(String(_DIR_LABEL.get(o, str(o))))
	return " & ".join(names)

func _on_pipe_menu_part(p: int) -> void:
	var cs = get_node_or_null("/root/CaveState")
	var gm = get_node_or_null("/root/GameManager")
	if cs == null:
		return
	var opts: Array = cs.swap_port_options(_pipe_menu_cell, p, _pipe_menu_layer)
	if opts.is_empty():
		if gm:
			gm.show_toast("A %s won't fit here." % _MENU_PART_SHORT[p], 2.0)
		return
	if opts.size() == 1:
		_apply_pipe_swap(p, opts[0])
	else:
		_build_pipe_menu(p)   # the player picks which side the opening goes

func _apply_pipe_swap(p: int, ports: Array) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var c := _pipe_menu_cell
	var role: String = cs.pipe_role_at(c.x, c.y, c.z, _pipe_menu_layer)
	if _try_replace_pipe_part(c, p, ports, _pipe_menu_layer) and role != "":
		cs.set_pipe_role(c.x, c.y, c.z, role, _pipe_menu_layer)   # a yeast line stays a yeast line
	_update_status_label()
	_build_pipe_menu(-1)

func _on_pipe_menu_slider(value: float) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	cs.set_valve_percent(_pipe_menu_cell.x, _pipe_menu_cell.y, _pipe_menu_cell.z, int(value), _pipe_menu_layer)
	_update_pipe_menu_readout()

func _update_pipe_menu_readout() -> void:
	if _pipe_menu_readout == null:
		return
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var c := _pipe_menu_cell
	var pct: int = cs.valve_percent(c.x, c.y, c.z, _pipe_menu_layer)
	if _pipe_menu_title and is_instance_valid(_pipe_menu_title):
		_pipe_menu_title.text = "Valve (%d%%) · %s" % [pct, _pipe_role_text(CavePipeRoles.role_for_cell(cs, c, _pipe_menu_layer), _pipe_menu_layer)]
	var blend: Dictionary = cs.current_blend()
	var mix: Dictionary = blend.get("mix", {})
	var txt := "Valve %d%%" % pct
	if mix.is_empty():
		txt += " · No yeast air reaching the vents."
	else:
		txt += " · Yeast vents get: %s (strength %d%%, %d°F)" % [YeastBlend.blend_text(mix), int(round(float(blend.get("strength", 0.0)) * 100.0)), roundi(float(blend.get("air_f", 56.0)))]
	_pipe_menu_readout.text = txt

## V while standing on a pipe (or a click on one) opens its menu.
func _try_open_pipe_menu_here() -> void:
	var here := current_true_cell()
	if not open_pipe_menu(here):
		var gm = get_node_or_null("/root/GameManager")
		if gm:
			gm.show_toast("Stand on a pipe (or click one) to change it.", 1.8)

func _pipe_cell_under_mouse() -> Vector3i:
	var uv := world_to_uv(get_global_mouse_position())
	return _cell3(uv.x, uv.y)

## Which pipe in `cell` the mouse is on: with both a yeast vent (middle) and
## an air pipe (its lane toward the top-left), whichever line is nearer.
func _pipe_layer_under_mouse(cell: Vector3i) -> String:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return ""
	var layers: Array = cs.pipe_layers_at(cell.x, cell.y, cell.z)
	if layers.size() != 2:
		return "" if layers.is_empty() else String(layers[0])
	var m: Vector2 = get_global_mouse_position() - uv_to_world_center(_uv_of(cell))
	var lane: Vector2 = VentArt.AIR_LANE
	var d_air: float = minf(absf(m.x - lane.x), absf(m.y - lane.y))
	var d_vent: float = minf(absf(m.x), absf(m.y))
	return cs.LAYER_AIR if d_air < d_vent else cs.LAYER_VENT

# ─── Push your luck (user 12-02): headlamp, camps, finds that come back ──────
var _last_push_cell: Vector3i = Vector3i(-99999, -99999, -99999)
var _hl_label_ms: int = 0

func _check_push_spots(cs, here3: Vector3i) -> void:
	if here3 == _last_push_cell:
		return
	_last_push_cell = here3
	var gm = get_node_or_null("/root/GameManager")
	var camp: Dictionary = cs.check_camp(here3)
	if not camp.is_empty():
		_show_camp(camp)
		if _season_layer:
			_season_layer.queue_redraw()
	var got: Array = cs.collect_renewable(here3)
	if not got.is_empty() and gm:
		gm.show_toast("It's built back up — %d %s." % [int(got[1]), String(got[0]).replace("_", " ")], 2.5)
		if _season_layer:
			_season_layer.queue_redraw()
	var nug: Dictionary = cs.collect_nuggets(here3)
	if not nug.is_empty() and gm:
		var parts: Array = []
		for k in nug:
			parts.append("%d %s" % [int(nug[k]), String(k).replace("_", " ")])
		gm.show_toast("The spring flood washed nuggets down this channel: %s." % ", ".join(parts), 3.0)
		if _season_layer:
			_season_layer.queue_redraw()

## The OG's camp: his note + what he stashed.
func _show_camp(camp: Dictionary) -> void:
	var layer := CanvasLayer.new()
	layer.name = "OGCamp"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.anchor_right = 1.0; dim.anchor_bottom = 1.0
	layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_top = 0.5; panel.anchor_right = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -300; panel.offset_right = 300; panel.offset_top = -190; panel.offset_bottom = 190
	layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var t := Label.new()
	t.text = String(camp.get("title", "The OG's camp"))
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	v.add_child(t)
	var body := Label.new()
	body.text = String(camp.get("text", ""))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(560, 0)
	body.add_theme_font_size_override("font_size", 14)
	v.add_child(body)
	var parts: Array = []
	for k in camp.get("items", {}):
		parts.append("%d %s" % [int(camp["items"][k]), String(k).replace("_", " ")])
	var loot := Label.new()
	loot.text = "You take: " + ", ".join(parts)
	loot.add_theme_color_override("font_color", Color(0.7, 0.95, 0.6))
	v.add_child(loot)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size = Vector2(0, 34)
	v.add_child(close)
	close.pressed.connect(func():
		if ms:
			ms.pop()
		layer.queue_free())
	get_tree().current_scene.add_child(layer)
	close.grab_focus.call_deferred()

## Every frame: the headlamp drains on dark floors (Band 3 down).
func _update_headlamp() -> void:
	var hl = get_node_or_null("/root/HeadlampState")
	if hl == null or _passed_out:
		return
	var r: String = hl.tick(_floor)
	if hl.is_dark(_floor) and Time.get_ticks_msec() - _hl_label_ms > 1000:
		_hl_label_ms = Time.get_ticks_msec()
		_update_status_label()
	if r == "":
		return
	var gm = get_node_or_null("/root/GameManager")
	match r:
		"warn":
			if gm:
				gm.show_toast("Your headlamp's getting low — %s. Turn back, or push on?" % hl.text(), 3.0)
		"swapped":
			if gm:
				gm.show_toast("Lamp died — you swap in a spare battery. %s" % hl.text(), 3.0)
		"dead":
			_pass_out("Your headlamp dies. Pitch black — you feel your way along the wall until you can't...")
	_update_status_label()

## Standing on a ladder: say which button climbs which way, right over the
## player (user 12-09 couldn't tell how to get back up).
var _ladder_hint: Label = null
var _ladder_hint_cell: Vector3i = Vector3i(-99999, -99999, -99999)

func _update_ladder_hint() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null:
		return
	if _ladder_hint == null:
		_ladder_hint = Label.new()
		_ladder_hint.name = "LadderHint"
		_ladder_hint.z_index = 20
		_ladder_hint.add_theme_font_size_override("font_size", 15)
		_ladder_hint.add_theme_color_override("font_color", Color(1.0, 0.94, 0.62))
		_ladder_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		_ladder_hint.add_theme_constant_override("outline_size", 5)
		_ladder_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ladder_hint.custom_minimum_size = Vector2(320, 0)
		_world.add_child(_ladder_hint)
	var c: Vector3i = current_true_cell()
	if c != _ladder_hint_cell:
		_ladder_hint_cell = c
		var lines: Array = []
		if _view_transitioning:
			lines = []
		else:
			if c.y - 1 >= 0 and cs.is_hollow(c.x, c.y, c.z) and cs.is_hollow(c.x, c.y - 1, c.z) and not cs.waterfall_blocks(c, c + Vector3i(0, -1, 0)):
				lines.append("▲ Z  (hold B)  climb up to %s" % cs.floor_name(c.y - 1))
			if c.y + 1 < cs.ROWS and cs.is_hollow(c.x, c.y, c.z) and cs.is_hollow(c.x, c.y + 1, c.z) and not cs.waterfall_blocks(c, c + Vector3i(0, 1, 0)):
				lines.append("▼ Q  (tap B)  climb down to %s" % cs.floor_name(c.y + 1))
		_ladder_hint.text = "\n".join(lines)
		_ladder_hint.visible = not lines.is_empty()
	if _ladder_hint.visible:
		_ladder_hint.position = player.global_position + Vector2(-160, -78 - 18 * (_ladder_hint.get_line_count() - 1))

func _draw_push(cs, font: Font) -> void:
	# a landing chamber round the shaft
	if cs.is_landing_row(_floor):
		var lc := uv_to_world_center(_uv_of(cs.lift_cell(_floor)))
		_season_layer.draw_string(font, lc + Vector2(-60, -150), "LANDING — a lift stop", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.85, 0.55))
	# the OG's camp
	var b: int = cs.camp_band_at(cs.camp_center(cs.band_of_row(_floor))) if _floor > cs.ENTRY_ROW else 0
	if b != 0:
		var cc: Vector3i = cs.camp_center(b)
		if cc.y == _floor and cs.is_hollow(cc.x, cc.y, cc.z):
			var p := uv_to_world_center(_uv_of(cc))
			_season_layer.draw_rect(Rect2(p + Vector2(-40, -10), Vector2(56, 22)), Color(0.45, 0.32, 0.2))       # bedroll
			_season_layer.draw_circle(p + Vector2(30, -20), 10.0, Color(1.0, 0.8, 0.4, 0.25 if cs.camp_found(b) else 0.6))   # his lantern
			_season_layer.draw_string(font, p + Vector2(-40, -40), "the OG's camp" + (" (searched)" if cs.camp_found(b) else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.55))
	# finds that have built back up
	for s in cs.renew_spots_on(_floor):
		if bool(s[2]):
			var q := uv_to_world_center(_uv_of(s[0]))
			_season_layer.draw_circle(q, 9.0, Color(ORE_SPOT_COLORS.get(String(s[1]), Color(0.9, 0.9, 0.9)), 0.9))
			_season_layer.draw_arc(q, 14.0, 0.0, TAU, 14, Color(1, 1, 1, 0.5), 1.5)
	# nuggets washed into the channels by the spring flood
	for c in cs._channels:
		if c.y == _floor and cs.channel_has_nuggets(c):
			var g := uv_to_world_center(_uv_of(c))
			_season_layer.draw_circle(g + Vector2(-10, 6), 3.0, Color(1.0, 0.85, 0.3))
			_season_layer.draw_circle(g + Vector2(8, -6), 2.5, Color(1.0, 0.85, 0.3))

# ─── Asphyxiation (gas hazard + Air Keg) ──────────────────────────────────────
func _update_asphyxiation(delta: float) -> void:
	if _passed_out:
		return
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null:
		return
	if _air_keg_timer > 0.0:
		_air_keg_timer = maxf(0.0, _air_keg_timer - delta)
	cs.tick_placed_kegs(delta)
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	var protected: bool = _air_keg_timer > 0.0 \
		or cs.is_within_placed_keg_radius(here3.x, here3.y, here3.z, PLACED_KEG_RADIUS_CELLS) \
		or cs.is_intake_suppressed_at(here3.x, here3.y, here3.z)
	var gassy: bool = not protected and cs.is_gassy(here3.x, here3.y, here3.z)

	var prev := _asphyx
	if gassy:
		_asphyx = maxf(0.0, _asphyx - ASPHYX_DRAIN_PER_SEC * delta)
	else:
		_asphyx = minf(1.0, _asphyx + ASPHYX_REGEN_PER_SEC * delta)

	var gm = get_node_or_null("/root/GameManager")
	if gm:
		if prev > 0.5 and _asphyx <= 0.5:
			gm.show_toast("The air is getting thin down here...", 2.0)
		elif prev > 0.2 and _asphyx <= 0.2:
			gm.show_toast("You can barely breathe! Get to clean air or crack an air keg!", 2.5)

	if _asphyx <= 0.0 and prev > 0.0:
		_pass_out()

	_update_status_label()

## Hitting 0 air is a TIME penalty, not death — reproduces the same low-level
## day-advance end_day_hud.gd's sleep button does (stop timer, advance day,
## reset to 6 AM, emit hour_changed) plus its offscene-systems roll, since
## EndDayHud is an autoload reachable regardless of current scene. Calling its
## full _start_sleep() isn't safe here — that references brewery-only UI.
func _pass_out(why: String = "You black out from the fumes...") -> void:
	_passed_out = true
	var gm = get_node_or_null("/root/GameManager")
	# (12-02) a blackout leaves some of this trip's finds in the dark
	var cs_b = get_node_or_null("/root/CaveState")
	var lost: Dictionary = cs_b.blackout_loss() if cs_b and cs_b.has_method("blackout_loss") else {}
	if gm:
		var msg := why
		if not lost.is_empty():
			var parts: Array = []
			for k in lost:
				parts.append("%d %s" % [int(lost[k]), String(k).replace("_", " ")])
			msg += "  You lost %s in the dark." % ", ".join(parts)
		gm.show_toast(msg, 4.5)
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		tm._running = false
		tm._advance_day()
		tm.hour = 6
		tm._day_timer = (6.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
		tm._prev_hour = 6
		tm._running = true
		tm.hour_changed.emit(6)
		var edh = get_node_or_null("/root/EndDayHud")
		if edh and edh.has_method("_advance_offscene_day_systems"):
			edh._advance_offscene_day_systems(tm)
	_asphyx = 1.0
	_air_keg_timer = 0.0
	var pm = get_node_or_null("/root/PlayerMover")
	if pm:
		pm.go_to("res://scenes/main.tscn", Vector2(1000, 1150))

# ─── Periodic structural-integrity tick (true 3D neighborhood, not just the
# currently-visible slice — a tunnel doesn't stop being at risk just because
# you're looking at the other view) ───────────────────────────────────────────
func _process(delta: float) -> void:
	if _pad_b_held >= 0.0:
		_pad_b_held += delta
		if _pad_b_held >= PAD_HOLD_UP_SEC:
			_pad_b_held = -1.0
			_try_vertical(-1)
	var cs_p = get_node_or_null("/root/CaveState")
	if cs_p and _player_node():
		cs_p.player_cell = current_true_cell()
	if _pad_rb_held >= 0.0:
		_pad_rb_held += delta
		if _pad_rb_held >= PAD_HOLD_UP_SEC:
			_pad_rb_held = -1.0
			open_echo_menu()
	_check_cavern_discovery()
	_look_around()
	_update_route_walk()
	_update_vent_fade(delta)
	_check_spring_discovery(delta)
	_update_asphyxiation(delta)
	_update_headlamp()
	_update_ladder_hint()
	_update_dig_indicator()
	if _showing_exit_path:
		_update_exit_path_if_moved()
	if _passed_out:
		return
	_tick_accum += delta
	if _tick_accum < SUPPORT_TICK_SEC:
		return
	_tick_accum = 0.0
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null:
		return
	if CAVE_IN_ENABLED:
		var here_uv := world_to_uv(player.global_position)
		var center := _cell3(here_uv.x, here_uv.y)
		var nearby: Array = []
		for dx in range(-SUPPORT_CHECK_RADIUS, SUPPORT_CHECK_RADIUS + 1):
			for dy in range(-SUPPORT_CHECK_RADIUS, SUPPORT_CHECK_RADIUS + 1):
				for dz in range(-SUPPORT_CHECK_RADIUS, SUPPORT_CHECK_RADIUS + 1):
					nearby.append(Vector3i(center.x + dx, center.y + dy, center.z + dz))
		var collapsed: Array = cs.tick_support(nearby)
		if not collapsed.is_empty():
			var gm = get_node_or_null("/root/GameManager")
			if gm:
				gm.show_toast("Cave-in! Unsupported tunnel collapsed — clearing it will cost hours.", 3.0)
	_refresh_placed_keg_visuals()

## Placed Air Kegs get a visible prop + a faint translucent bubble showing
## the safe-air radius, so the player can actually see how far they can
## wander (PLACED_KEG_RADIUS_CELLS) — only rebuilt once a second (alongside
## the structural tick above) since kegs are few and this isn't hot-path.
func _make_keg_marker() -> Node2D:
	var marker := Node2D.new()
	var span := float(PLACED_KEG_RADIUS_CELLS) * 2.0 + 1.0
	var bubble := ColorRect.new()
	bubble.color = Color(0.3, 0.6, 0.9, 0.12)
	bubble.size = Vector2(span * CELL_W, span * CELL_H)
	bubble.position = Vector2(-bubble.size.x / 2.0, -bubble.size.y / 2.0)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.z_index = -1
	marker.add_child(bubble)

	var keg := ColorRect.new()
	keg.color = Color(0.5, 0.55, 0.5)
	keg.size = Vector2(28, 34)
	keg.position = Vector2(-14, -17)
	keg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_child(keg)

	var lbl := Label.new()
	lbl.name = "ChargeLbl"
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	lbl.position = Vector2(-30, 18)
	lbl.custom_minimum_size = Vector2(60, 0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker.add_child(lbl)
	return marker

func _refresh_placed_keg_visuals() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	for k in _keg_visuals.keys():
		if is_instance_valid(_keg_visuals[k]):
			_keg_visuals[k].queue_free()
	_keg_visuals.clear()

	var kegs: Array = cs.placed_kegs()
	for i in kegs.size():
		var k: Dictionary = kegs[i]
		var col: int = int(k.get("col", 0))
		var row: int = int(k.get("row", 0))
		var depth: int = int(k.get("depth", 0))
		var is_kv: bool = row == _floor
		if not is_kv:
			continue
		var uv := _uv_of(Vector3i(col, row, depth))
		var marker := _make_keg_marker()
		_world.add_child(marker)
		marker.position = uv_to_world_center(uv)
		var lbl: Label = marker.get_node_or_null("ChargeLbl")
		if lbl:
			lbl.text = "%ds" % int(ceil(float(k.get("charge_sec", 0.0))))
		_keg_visuals[i] = marker


# ─── Secret limestone spring + old pipe + back exit (user 11-21) ─────────────
# CaveState.SPRING_CELL is Deepstone Dark (limestone) water — the moonshine
# still's secret water. Found by digging into it; then the old iron pipe (and
# the crawlway it runs along) shows up, leading to a BACK EXIT in the top wall
# that climbs out into the forest right next to the still. Nothing here exists
# (no pipe, no exit) until the spring is found.
const WATER_PIPE_COLOR := Color(0.55, 0.36, 0.24)      # old rusty iron
const WATER_PIPE_HILITE := Color(0.72, 0.52, 0.36)
const BACK_EXIT_SCENE := "res://scenes/forest.tscn"

## Where the forest side's walk-in drops you in the cave: one cell below the
## back exit (so you don't land on the door and bounce straight back out).
func back_exit_spawn() -> Vector2:
	var cs = get_node_or_null("/root/CaveState")
	var c: Vector3i = cs.BACK_EXIT_CELL if cs else Vector3i(83, 0, 79)
	return uv_to_world_center(_uv_of(c + Vector3i(0, 0, -1)))   # one square south of the ladder, on the crawlway

func _check_spring_discovery(delta: float) -> void:
	_spring_hint_cooldown = maxf(0.0, _spring_hint_cooldown - delta)
	var cs = get_node_or_null("/root/CaveState")
	var player := _player_node()
	if cs == null or player == null or cs.spring_found():
		return
	var here_uv := world_to_uv(player.global_position)
	var here3 := _cell3(here_uv.x, here_uv.y)
	if cs.check_spring_discovery(here3.x, here3.y, here3.z):
		_on_spring_found()

func _on_spring_found() -> void:
	_refresh_spring_features()
	if _cave_map and is_instance_valid(_cave_map) and _cave_map.has_method("refresh_terrain"):
		_cave_map.refresh_terrain()
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast("A hidden spring — Deepstone Dark limestone water! An old iron pipe runs off from it… follow the pipe.", 5.0)
	_resume_theo()

## Theo turns up when the spring is found (theo_mythical_still), or picks his
## lesson back up when you come back down after a save cut it short.
func _resume_theo() -> void:
	var ms = get_node_or_null("/root/MoonshineState")
	if ms and ms.has_method("maybe_start_theo"):
		ms.maybe_start_theo()
	# Saves that took the first cave trip before the OG's lift existed (12-02):
	# Theo fixed it back then, off-screen.
	var cs = get_node_or_null("/root/CaveState")
	var lr = get_node_or_null("/root/LessonRunner")
	if cs and lr and lr.has_method("has_flag") and lr.has_flag("brad_cave_trip_done") and not cs.og_lift_running():
		cs.fix_og_lift()
		_refresh_lift()

## The old pipe: a rusty line through each visible route cell toward its
## neighbors on the route (a turn along the hidden axis just isn't drawn).
func _refresh_water_pipe_visual(u: int, v: int, cell3: Vector3i) -> void:
	var key := Vector2i(u, v)
	if _water_pipe_visuals.has(key):
		var old: Node2D = _water_pipe_visuals[key]
		if is_instance_valid(old):
			old.queue_free()
		_water_pipe_visuals.erase(key)
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or not cs.is_water_pipe_cell(cell3.x, cell3.y, cell3.z):
		return
	var mark := Node2D.new()
	mark.z_index = 3
	# its own lane (user 12-23, pipes share a square): bottom-right, clear of the
	# yeast vent in the middle and the air pipe toward the top-left
	var center := Vector2(CELL_W / 2.0, CELL_H / 2.0) + VentArt.WATER_LANE
	var drew := false
	for off in cs.water_pipe_neighbors(cell3):
		var screen: Vector2i = _port_dir_to_screen_offset(off)
		if screen == _PORT_NOT_IN_VIEW:
			continue
		var end := center + Vector2(screen.x * CELL_W / 2.0, screen.y * CELL_H / 2.0)
		var ln := Line2D.new()
		ln.width = 7.0
		ln.default_color = WATER_PIPE_COLOR
		ln.points = PackedVector2Array([center, end])
		mark.add_child(ln)
		var hl := Line2D.new()
		hl.width = 2.0
		hl.default_color = WATER_PIPE_HILITE
		hl.points = PackedVector2Array([center + Vector2(-2, -2), end + Vector2(-2, -2)])
		mark.add_child(hl)
		drew = true
	if not drew:   # the pipe runs straight into/out of the screen here — show its cut end
		var cap := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in 12:
			pts.append(center + Vector2(cos(TAU * i / 12.0), sin(TAU * i / 12.0)) * 7.0)
		cap.polygon = pts
		cap.color = WATER_PIPE_COLOR
		mark.add_child(cap)
	var joint := ColorRect.new()   # a flange at every joint
	joint.color = WATER_PIPE_HILITE
	joint.size = Vector2(12, 4)
	joint.position = center - Vector2(6, 2)
	joint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.add_child(joint)
	mark.position = GRID_ORIGIN + Vector2(u * CELL_W, v * CELL_H)
	_world.add_child(mark)
	_water_pipe_visuals[key] = mark

## The back exit: a SceneDoor to the forest (beside the still) + a shaft of
## daylight with a ladder, in the top wall at CaveState.BACK_EXIT_CELL.
func _build_back_exit() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	_back_exit_door = Area2D.new()
	_back_exit_door.name = "BackExitDoor"
	_back_exit_door.set_script(load("res://scripts/player/door.gd"))
	_back_exit_door.set("target_scene", BACK_EXIT_SCENE)
	_back_exit_door.set("spawn_position", Moonshine.CAVE_EXIT_POS + Moonshine.CAVE_EXIT_SPAWN_OFFSET)
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(30.0, 30.0)
	col.shape = sh
	_back_exit_door.add_child(col)
	var c: Vector3i = cs.BACK_EXIT_CELL
	_back_exit_door.position = uv_to_world_center(_uv_of(c)) + Vector2(0, -12)   # the ladder at the north end of the crawlway (Upper Level 2)
	_world.add_child(_back_exit_door)
	_back_exit_visual = Node2D.new()
	_back_exit_visual.name = "BackExitVisual"
	_back_exit_visual.z_index = 4
	var shaft := Polygon2D.new()   # daylight falling in from the hole above
	shaft.polygon = PackedVector2Array([Vector2(14, 0), Vector2(CELL_W - 14, 0), Vector2(CELL_W + 6, CELL_H), Vector2(-6, CELL_H)])
	shaft.color = Color(1.0, 0.95, 0.7, 0.22)
	_back_exit_visual.add_child(shaft)
	var hole := Polygon2D.new()
	hole.polygon = PackedVector2Array([Vector2(10, 0), Vector2(CELL_W - 10, 0), Vector2(CELL_W - 16, 14), Vector2(16, 14)])
	hole.color = Color(0.75, 0.9, 0.55)   # leaves + sky through the opening
	_back_exit_visual.add_child(hole)
	for x in [20.0, CELL_W - 20.0]:   # ladder rails
		var rail := Line2D.new()
		rail.width = 3.0
		rail.default_color = Color(0.45, 0.32, 0.2)
		rail.points = PackedVector2Array([Vector2(x, 4), Vector2(x, 60)])
		_back_exit_visual.add_child(rail)
	for i in 5:
		var rung := Line2D.new()
		rung.width = 3.0
		rung.default_color = Color(0.45, 0.32, 0.2)
		rung.points = PackedVector2Array([Vector2(20, 10 + i * 11), Vector2(CELL_W - 20, 10 + i * 11)])
		_back_exit_visual.add_child(rung)
	var lbl := Label.new()
	lbl.text = "BACK EXIT ↑ (the still)"
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.95, 0.65))
	lbl.position = Vector2(CELL_W + 4, 8)
	_back_exit_visual.add_child(lbl)
	_back_exit_visual.position = uv_to_world_center(_uv_of(c)) - Vector2(CELL_W, CELL_H) / 2.0
	_world.add_child(_back_exit_visual)

## Show/hide the spring pool, the back exit (and turn its door on/off) for the
## current slice — nothing shows until the spring is found.
## Forest waters that come up in the cave (CaveState.FOREST_SPRINGS, 12-02): a
## found one shows its pool + the forest's spring/pump menu (in_cave) on its floor.
var _cave_spring_nodes: Dictionary = {}   # water -> WaterSpring node

func _refresh_cave_springs() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	for w in cs.FOREST_SPRINGS:
		var c: Vector3i = cs.cave_spring_cell(w)
		var show: bool = cs.cave_spring_found(w) and c.y == _floor
		if show and not _cave_spring_nodes.has(w):
			var n := Area2D.new()
			n.name = "CaveSpring_" + String(w)
			n.set_script(load("res://scripts/forest/water_spring.gd"))
			n.set("water", w)
			n.set("in_cave", true)
			n.z_index = 3
			n.position = uv_to_world_center(_uv_of(c))
			_world.add_child(n)
			_cave_spring_nodes[w] = n
		if _cave_spring_nodes.has(w) and is_instance_valid(_cave_spring_nodes[w]):
			_cave_spring_nodes[w].visible = show
			_cave_spring_nodes[w].set_deferred("monitoring", show)

func _refresh_spring_features() -> void:
	_refresh_cave_springs()
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	var found: bool = cs.spring_found()
	var exit_here: bool = found and _floor == cs.BACK_EXIT_CELL.y
	if _back_exit_door:
		_back_exit_door.visible = exit_here
		_back_exit_door.set_deferred("monitoring", exit_here)
	if _back_exit_visual:
		_back_exit_visual.visible = exit_here
	var pantry_here: bool = found and _floor == cs.PANTRY_DOOR_CELL.y
	if _pantry_door:
		_pantry_door.visible = pantry_here
		_pantry_door.set_deferred("monitoring", pantry_here)
	if _pantry_visual:
		_pantry_visual.visible = pantry_here
	var sc: Vector3i = cs.SPRING_CELL
	var spring_here: bool = found and _floor == sc.y
	if spring_here and _spring_art == null:
		_spring_art = Node2D.new()
		_spring_art.name = "LimestoneSpring"
		_spring_art.z_index = 2
		var art := WaterSourceArt.new()
		art.water = cs.SPRING_WATER
		art.piped = false
		art.scale = Vector2(0.55, 0.9)
		_spring_art.add_child(art)
		var lbl := Label.new()
		lbl.text = "Deepstone Dark spring"
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.85))
		lbl.position = Vector2(-50, -60)
		lbl.size = Vector2(100, 14)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_spring_art.add_child(lbl)
		_world.add_child(_spring_art)
	if _spring_art:
		_spring_art.visible = spring_here
		if spring_here:
			_spring_art.position = uv_to_world_center(_uv_of(sc)) + Vector2(0, 14)
	if spring_here and _spring_pump == null:
		_spring_pump = Area2D.new()
		_spring_pump.name = "SpringPump"
		_spring_pump.set_script(load("res://scripts/cave/spring_pump.gd"))
		_spring_pump.z_index = 3
		_world.add_child(_spring_pump)
	if _spring_pump:
		_spring_pump.visible = spring_here
		_spring_pump.set_deferred("monitoring", spring_here)
		if spring_here:
			_spring_pump.position = uv_to_world_center(_uv_of(sc))

# ─── The OG's pantry door (user 11-26) ────────────────────────────────────────
# A plank door in the west wall of the old pipe's crawlway (CaveState.
# PANTRY_DOOR_CELL), there once the spring is found. Walk into the alcove →
# scenes/pantry.tscn (PantryState), a brewery-style storeroom.
const PANTRY_SCENE := "res://scenes/pantry.tscn"

## Where you come back into the cave from the pantry: the crawlway cell east of
## the door (so you don't land on the door and bounce straight back in).
func pantry_spawn() -> Vector2:
	var c: Vector3i = CaveState.PANTRY_DOOR_CELL
	return uv_to_world_center(_uv_of(c + Vector3i(1, 0, 0)))

func _build_pantry_door() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null:
		return
	cs.ensure_pantry_door()   # saves from before the pantry
	var c: Vector3i = cs.PANTRY_DOOR_CELL
	_pantry_door = Area2D.new()
	_pantry_door.name = "PantryDoor"
	_pantry_door.set_script(load("res://scripts/player/door.gd"))
	_pantry_door.set("target_scene", PANTRY_SCENE)
	_pantry_door.set("spawn_position", PantryScene.door_spawn())
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(28.0, CELL_H - 30.0)
	col.shape = sh
	_pantry_door.add_child(col)
	_pantry_door.position = uv_to_world_center(_uv_of(c)) + Vector2(-CELL_W * 0.5 + 16.0, 0)
	_world.add_child(_pantry_door)
	_pantry_visual = Node2D.new()
	_pantry_visual.name = "PantryDoorVisual"
	_pantry_visual.z_index = 4
	var frame := Polygon2D.new()   # rough timber frame set into the rock
	frame.polygon = PackedVector2Array([Vector2(2, 14), Vector2(30, 14), Vector2(30, CELL_H - 6), Vector2(2, CELL_H - 6)])
	frame.color = Color(0.35, 0.24, 0.14)
	_pantry_visual.add_child(frame)
	var door := Polygon2D.new()
	door.polygon = PackedVector2Array([Vector2(6, 20), Vector2(26, 20), Vector2(26, CELL_H - 10), Vector2(6, CELL_H - 10)])
	door.color = Color(0.55, 0.38, 0.22)
	_pantry_visual.add_child(door)
	for i in 3:   # planks
		var pl := Line2D.new()
		pl.width = 1.5
		pl.default_color = Color(0.4, 0.27, 0.15)
		pl.points = PackedVector2Array([Vector2(6, 28 + i * 9), Vector2(26, 28 + i * 9)])
		_pantry_visual.add_child(pl)
	var glow := Polygon2D.new()    # lantern light under the door
	glow.polygon = PackedVector2Array([Vector2(26, CELL_H - 14), Vector2(48, CELL_H - 6), Vector2(26, CELL_H - 6)])
	glow.color = Color(1.0, 0.8, 0.45, 0.45)
	_pantry_visual.add_child(glow)
	var lbl := Label.new()
	lbl.text = "← PANTRY"
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55))
	lbl.position = Vector2(30, 2)
	_pantry_visual.add_child(lbl)
	_pantry_visual.position = uv_to_world_center(_uv_of(c)) - Vector2(CELL_W, CELL_H) / 2.0
	_world.add_child(_pantry_visual)

# ─── Mine lift (one shaft, same square on every floor) ───────────────────────
# Floor 1's stop is always there (beside the entrance pocket); a lower floor's
# stop exists once its band's lift is built and you've reached that floor.
# Stand in it and press E → LiftMenu.
const LIFT_MINUTES_BASE := 5.0
const LIFT_MINUTES_PER_FLOOR := 1.5

func _build_lift() -> void:
	_lift_area = Area2D.new()
	_lift_area.name = "MineLift"
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = Vector2(40, 40)
	col.shape = sh
	_lift_area.add_child(col)
	_lift_area.body_entered.connect(func(b):
		if b.name == "Player":
			_player_in_lift = true
			_update_status_label())
	_lift_area.body_exited.connect(func(b):
		if b.name == "Player":
			_player_in_lift = false
			_update_status_label())
	_world.add_child(_lift_area)
	_lift_visual = Node2D.new()
	_lift_visual.name = "MineLiftVisual"
	_lift_visual.z_index = 3
	var cage := Line2D.new()   # the cage, seen from above
	cage.width = 4.0
	cage.default_color = Color(0.55, 0.57, 0.6)
	cage.closed = true
	cage.points = PackedVector2Array([Vector2(8, 8), Vector2(56, 8), Vector2(56, 56), Vector2(8, 56)])
	_lift_visual.add_child(cage)
	var deck := Polygon2D.new()
	deck.polygon = PackedVector2Array([Vector2(12, 12), Vector2(52, 12), Vector2(52, 52), Vector2(12, 52)])
	deck.color = Color(0.42, 0.32, 0.2, 0.85)
	_lift_visual.add_child(deck)
	for y in [20.0, 32.0, 44.0]:
		var plank := Line2D.new()
		plank.width = 1.5
		plank.default_color = Color(0.3, 0.22, 0.13)
		plank.points = PackedVector2Array([Vector2(12, y), Vector2(52, y)])
		_lift_visual.add_child(plank)
	var lbl := Label.new()
	lbl.text = "MINE LIFT (E)"
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6))
	lbl.position = Vector2(2, -14)
	_lift_visual.add_child(lbl)
	_lift_label = lbl
	_world.add_child(_lift_visual)

func _refresh_lift() -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _lift_area == null:
		return
	var here: bool = _floor <= cs.ENTRY_ROW or cs.lift_serves_row(_floor)
	var c: Vector3i = cs.lift_cell(_floor)
	if _lift_label:
		_lift_label.text = ("OG'S LIFT (E)" if cs.og_lift_running() else "BROKEN LIFT (E) — ladder beside it") \
				if _floor <= cs.ENTRY_ROW else "MINE LIFT (E)"
	var center := uv_to_world_center(_uv_of(c))
	_lift_area.position = center
	_lift_area.set_deferred("monitoring", here)
	_lift_visual.visible = here
	_lift_visual.position = center - Vector2(CELL_W, CELL_H) / 2.0
	if not here:
		_player_in_lift = false

func _open_lift_menu() -> void:
	if get_tree().current_scene.find_child("LiftMenu", false, false) != null:
		return
	var m := LiftMenu.new()
	m.name = "LiftMenu"
	m.ctrl = self
	get_tree().current_scene.add_child(m)

## Ride the lift to `row` (a stop the lift serves, or Floor 1).
func ride_lift(row: int) -> void:
	var cs = get_node_or_null("/root/CaveState")
	if cs == null or _view_transitioning or row == _floor:
		return
	if row != cs.ENTRY_ROW and not cs.lift_destinations().has(row):
		return
	var gm0 = get_node_or_null("/root/GameManager")
	if (row < cs.ENTRY_ROW or _floor < cs.ENTRY_ROW) and not cs.og_lift_running():
		if gm0:
			gm0.show_toast("The OG's lift is broken — climb the ladder beside it.", 2.5)
		return
	var carry = get_node_or_null("/root/CarryState")
	if carry and carry.has_method("is_wheelbarrow") and carry.is_wheelbarrow() and cs.og_lift_tier < 3:
		if gm0:
			gm0.show_toast("The cage is too small for a loaded wheelbarrow — it needs the cart deck.", 3.0)
		return
	_view_transitioning = true
	var fade_in := create_tween()
	fade_in.tween_property(_view_transition_rect, "color:a", 1.0, FLOOR_FADE_SEC * 2.0)
	await fade_in.finished
	_spend_time(LIFT_MINUTES_BASE + LIFT_MINUTES_PER_FLOOR * absf(float(row - _floor)))
	_set_floor(row, cs.lift_cell(row))
	var fade_out := create_tween()
	fade_out.tween_property(_view_transition_rect, "color:a", 0.0, FLOOR_FADE_SEC * 2.0)
	await fade_out.finished
	_view_transitioning = false
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.show_toast("The lift clanks to a stop — %s." % cs.floor_name(row), 2.0)

# ─── Band 3 cold galleries (CaveFreight) ──────────────────────────────────────
## On a Band 3 floor, every cleared square is a pallet bay (stacks of 3): draw
## the pallets stored here on them, and a faint frost mark on empty bays.
func _draw_gallery() -> void:
	var cf = get_node_or_null("/root/CaveFreight")
	var cs = get_node_or_null("/root/CaveState")
	if cf == null or cs == null or cs.band_of_row(_floor) != 3:
		return
	var bays: Array = cf.bay_cells(_floor)
	var list: Array = cf.stored_on(_floor)
	var font := ThemeDB.fallback_font
	for i in bays.size():
		var tl: Vector2 = uv_to_world_center(_uv_of(bays[i])) - Vector2(CELL_W, CELL_H) / 2.0
		var n: int = clampi(list.size() - i * cf.PER_BAY, 0, cf.PER_BAY)
		if n <= 0:
			_gallery_layer.draw_rect(Rect2(tl + Vector2(6, 6), Vector2(CELL_W - 12, CELL_H - 12)), Color(0.75, 0.9, 1.0, 0.12), false, 1.5)
			continue
		for s in n:   # a little offset per stacked pallet
			var o := Vector2(0, -6 * s)
			_gallery_layer.draw_rect(Rect2(tl + Vector2(10, 18) + o, Vector2(CELL_W - 20, CELL_H - 26)), Color(0.55, 0.4, 0.22))
			_gallery_layer.draw_rect(Rect2(tl + Vector2(14, 20) + o, Vector2(CELL_W - 28, CELL_H - 34)), Color(0.35, 0.45, 0.6))
		_gallery_layer.draw_string(font, tl + Vector2(4, CELL_H - 4), "x%d" % n, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.9, 0.95, 1.0))

# ─── Cave seasons (CaveSeasons + CaveState's natural features) ───────────────
## Wall bloom in found caverns (thicker the more active the yeast is today), dry
## channel beds, mud seams (wet in a rainy spring), and the waterfall / ice climb.
## The OG's haulage way (user 12-02): rail ties down the middle, a warm pool of
## light at each old lantern, "CAVE-IN" over rubble still to clear, and a sign
## at the drop to Lower Level 1. Up top, "what's above you" in the corner is the
## status label's job; here it's just the way.
var _haulage_sign: Label = null

func _draw_haulage_way(cs, font: Font) -> void:
	if _haulage_sign and is_instance_valid(_haulage_sign):
		_haulage_sign.visible = _floor == cs.ENTRY_ROW
	if _floor != cs.ENTRY_ROW:
		if _floor == cs.ENTRY_ROW + 1:
			var dc := uv_to_world_center(_uv_of(Vector3i(cs.HAULAGE_DOWN.x, _floor, cs.HAULAGE_DOWN.z)))
			_season_layer.draw_string(font, dc + Vector2(-30, -26), "↑ haulage way", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.55))
		return
	for d in range(cs.HAULAGE_LO, cs.HAULAGE_HI + 1):
		var a := uv_to_world_center(_uv_of(Vector3i(cs.F1X + 1, _floor, d)))
		var b := uv_to_world_center(_uv_of(Vector3i(cs.F1X + 2, _floor, d)))
		var mid := (a + b) / 2.0
		if cs.is_hollow(cs.F1X + 1, _floor, d):
			for k in 3:
				var y := mid.y - 24.0 + float(k) * 24.0
				_season_layer.draw_line(Vector2(mid.x - 26, y), Vector2(mid.x + 26, y), Color(0.36, 0.26, 0.16, 0.8), 5.0)
			_season_layer.draw_line(mid + Vector2(-14, -32), mid + Vector2(-14, 32), Color(0.5, 0.5, 0.52, 0.9), 2.0)
			_season_layer.draw_line(mid + Vector2(14, -32), mid + Vector2(14, 32), Color(0.5, 0.5, 0.52, 0.9), 2.0)
	for c in cs.haulage_lanterns():
		var p := uv_to_world_center(_uv_of(c)) + Vector2(-26, 0)
		_season_layer.draw_circle(p, 46.0, Color(1.0, 0.78, 0.4, 0.10))
		_season_layer.draw_circle(p, 22.0, Color(1.0, 0.8, 0.45, 0.16))
		_season_layer.draw_rect(Rect2(p - Vector2(5, 7), Vector2(10, 14)), Color(0.2, 0.18, 0.15))
		_season_layer.draw_rect(Rect2(p - Vector2(3, 5), Vector2(6, 9)), Color(1.0, 0.85, 0.45))
	for d in cs.HAULAGE_CAVE_INS:
		if cs.is_blocked(cs.F1X + 1, _floor, d) or cs.is_blocked(cs.F1X + 2, _floor, d):
			var p2 := uv_to_world_center(_uv_of(Vector3i(cs.F1X + 1, _floor, d)))
			_season_layer.draw_string(font, p2 + Vector2(-26, -36), "CAVE-IN — dig to clear", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.7, 0.45))
	var dn := uv_to_world_center(_uv_of(cs.HAULAGE_DOWN))
	_season_layer.draw_string(font, dn + Vector2(-30, -36), "drop ▼ Lower Level 1", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.55))
	var hw := uv_to_world_center(_uv_of(Vector3i(cs.F1X + 1, _floor, cs.HAULAGE_LO)))
	# a Label over the vents' blower (it sits on the way's first squares), not drawn under it
	if _haulage_sign == null or not is_instance_valid(_haulage_sign):
		_haulage_sign = Label.new()
		_haulage_sign.name = "HaulageSign"
		_haulage_sign.text = "HAULAGE WAY ▲"
		_haulage_sign.add_theme_font_size_override("font_size", 12)
		_haulage_sign.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
		_haulage_sign.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_haulage_sign.add_theme_constant_override("outline_size", 4)
		_haulage_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_haulage_sign.z_index = 4
		_haulage_sign.z_as_relative = false
		_world.add_child(_haulage_sign)
	_haulage_sign.position = hw + Vector2(-20, 30)

func _draw_seasons() -> void:
	var cs = get_node_or_null("/root/CaveState")
	var sea = get_node_or_null("/root/CaveSeasons")
	if cs == null or sea == null:
		return
	var font := ThemeDB.fallback_font
	_draw_haulage_way(cs, font)
	_draw_push(cs, font)
	var today: int = sea._today()
	var wet: bool = sea.is_wet()
	var frozen: bool = sea.is_frozen()
	# wall bloom
	for c in cs._cavern_defs():
		if int(c["row"]) != _floor or not cs._cavern_discovered.has(int(c["id"])):
			continue
		var act: float = sea.activity(int(c["id"]), today)
		var spots: int = 1 + int(act * 9.0)
		for cell in c["cells"]:
			var tl: Vector2 = uv_to_world_center(_uv_of(cell)) - Vector2(CELL_W, CELL_H) / 2.0
			for i in spots:
				var h: int = abs(hash([cell, i]))
				var p := tl + Vector2(6 + (h % 52), 6 + ((h / 53) % 52))
				_season_layer.draw_circle(p, 2.0 + act * 2.5, Color(0.85, 0.95, 0.55, 0.25 + act * 0.5))
	# channels + mud seams on this floor
	for cell in cs._channels:
		if cell.y != _floor or not cs.is_hollow(cell.x, cell.y, cell.z):
			continue
		var tl2: Vector2 = uv_to_world_center(_uv_of(cell)) - Vector2(CELL_W, CELL_H) / 2.0
		if not wet:   # a dry stream bed (the flood itself is a water tile)
			_season_layer.draw_rect(Rect2(tl2 + Vector2(4, 4), Vector2(CELL_W - 8, CELL_H - 8)), Color(0.45, 0.55, 0.62, 0.35))
			for i in 5:
				var h2: int = abs(hash([cell, i, 7]))
				_season_layer.draw_circle(tl2 + Vector2(10 + (h2 % 44), 10 + ((h2 / 45) % 44)), 2.5, Color(0.6, 0.62, 0.6, 0.7))
	for cell in cs._mud_seams:
		if cell.y != _floor or cs.is_hollow(cell.x, cell.y, cell.z):
			continue
		var tl3: Vector2 = uv_to_world_center(_uv_of(cell)) - Vector2(CELL_W, CELL_H) / 2.0
		if wet:
			_season_layer.draw_rect(Rect2(tl3 + Vector2(3, 3), Vector2(CELL_W - 6, CELL_H - 6)), Color(0.42, 0.3, 0.18, 0.85))
			_season_layer.draw_string(font, tl3 + Vector2(6, CELL_H - 8), "soft mud", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.95, 0.85, 0.6))
		else:   # dried hard — just cracks to hint at it
			for i in 3:
				var y0: float = 14.0 + i * 16.0
				_season_layer.draw_line(tl3 + Vector2(8, y0), tl3 + Vector2(CELL_W - 10, y0 + 6), Color(0.45, 0.35, 0.25, 0.6), 1.5)
	# the waterfall (lip on the floor above, foot down in the grotto's floor)
	for cell in [cs.waterfall_top, cs.waterfall_bottom]:
		if cell == cs.NO_CELL or cell.y != _floor:
			continue
		var tl4: Vector2 = uv_to_world_center(_uv_of(cell)) - Vector2(CELL_W, CELL_H) / 2.0
		var r := Rect2(tl4 + Vector2(4, 4), Vector2(CELL_W - 8, CELL_H - 8))
		if frozen:
			_season_layer.draw_rect(r, Color(0.8, 0.92, 1.0, 0.5))   # see-through: you stand on it
			for i in 4:
				_season_layer.draw_line(r.position + Vector2(8 + i * 13, 4), r.position + Vector2(4 + i * 13, r.size.y - 4), Color(0.6, 0.78, 0.95), 2.0)
			var arrow := "ICE CLIMB ▼" if cell == cs.waterfall_top else "ICE CLIMB ▲"
			_season_layer.draw_string(font, tl4 + Vector2(0, -4), arrow, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.85, 0.95, 1.0))
		else:
			_season_layer.draw_rect(r, Color(0.2, 0.45, 0.75, 0.45))
			for i in 6:
				var x := r.position.x + 6 + i * 9
				_season_layer.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0.75, 0.88, 1.0, 0.7), 1.5)
			_season_layer.draw_string(font, tl4 + Vector2(0, -4), "waterfall", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.75, 0.88, 1.0))
