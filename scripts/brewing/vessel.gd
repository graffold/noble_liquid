# vessel.gd
# Attach to any hot-side vessel (MashTun, BoilKettle, Whirlpool, HoldingVessel).
# Tracks what's inside and changes the vessel's visual color to reflect state.
# Other scripts read vessel.contents and vessel.contents_type to know what's in it.
extends StaticBody2D
class_name Vessel

signal contents_changed(vessel_name: String, old_contents: String, new_contents: String)

## What kind of vessel this is (used by BrewhouseManager).
@export_enum("mash_tun", "boil_kettle", "whirlpool", "holding_vessel", "lauter_tun") var vessel_key: String = "mash_tun"

## What's currently inside this vessel.
enum ContentsType { EMPTY, GRAIN, MASH, WORT, SPENT_GRAIN, BOILING_WORT, WHIRLPOOL_WORT }

var contents: String = ""            # recipe name or description
var contents_type: int = ContentsType.EMPTY

## Spent grain weight (lbs) stored when vessel transitions to SPENT_GRAIN.
## Read by the grain-out minigame to know how much grain to remove.
var spent_grain_lbs: float = 0.0
## Of that, how much a hand grain-out already raked out before its window closed —
## the next grain-out picks up where it left off instead of a full tun again.
var spent_grain_removed_lbs: float = 0.0
## Game day the spent grain went in (InspectionState: grain from TODAY's brew is fine,
## grain left over from an earlier day draws pests). -1 = none.
var spent_grain_day: int = -1

# Visual colors for each state
const COLORS: Dictionary = {
	ContentsType.EMPTY:          Color(0.50, 0.52, 0.56, 1.0),   # steel grey
	ContentsType.GRAIN:          Color(0.72, 0.62, 0.38, 1.0),   # golden grain
	ContentsType.MASH:           Color(0.65, 0.55, 0.30, 1.0),   # darker grain/water mix
	ContentsType.WORT:           Color(0.70, 0.50, 0.15, 1.0),   # amber wort
	ContentsType.SPENT_GRAIN:    Color(0.85, 0.20, 0.15, 1.0),   # RED — needs grain out!
	ContentsType.BOILING_WORT:   Color(0.75, 0.55, 0.10, 1.0),   # bright boiling amber
	ContentsType.WHIRLPOOL_WORT: Color(0.68, 0.48, 0.12, 1.0),   # slightly darker
}

## If true, this vessel gets a front valve (for the last vessel in the brewhouse).
## Set by the scene or by BrewhouseManager after determining which vessel is last.
@export var has_output_valve: bool = false

## Brewhouse vessel size (drives the shared 2.5D VesselSilhouette look). Wide+squat,
## but sized to a 5 bbl house: only a bit wider than a 5 bbl FV (ø3ft), and shorter.
@export var brewhouse_footprint_tiles: float = 1.8
@export var brewhouse_height_ft: float = 5.6

var _feet_local_y: float = 40.0

## Set by BrewhouseBuilder for a dynamically-laid-out brewhouse — overrides the
## vessel_key-derived defaults so each vessel gets its own size/fitting/door.
var _bh_configured: bool = false
var _bh_fitting: String = ""
var _bh_manway: float = 0.0
var _bh_grain: bool = false
var _bh_simple: bool = false   # 5 BBL nano rig → simple straight-wall kettle look
var _bh_art_hidden: bool = false   # a rendered rig sprite (BrewhouseArt) draws this vessel instead

# Rendered vessel (12-14: the brewhouse in the FVs' house style) — set by
# BrewhouseBuilder; the paint is the whole brewhouse's (BrewhouseSite.paint).
var _art_key: String = ""
var _art_paint: Dictionary = {}
var _rig: TankArtRig = null
var _moving: BrewhouseMoving = null # its rake motor and the steam from its vent
var _art_player: Node2D = null

var _cover: MashCoverArt = null    # the cloth over a souring mash
var _sour_ph: float = -1.0         # -1 = not souring
var _sour_vinegar: float = 0.0

var _visual: ColorRect = null
var _status_label: Label = null
var _warning_label: Label = null   # "Need to Grain Out" warning overlay
var _fill_label: Label = null      # big fill % shown during lautering
var _fill_percent: float = -1.0    # -1 = not showing
var _output_valve: TankValve = null

func _ready() -> void:
	# Find the Visual ColorRect child (already exists in the scene)
	_visual = get_node_or_null("Visual")

	# Create a small status label below the existing label
	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.add_theme_font_size_override("font_size", 10)
	_status_label.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6, 0.9))
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.offset_left = -100.0
	_status_label.offset_top = 60.0
	_status_label.offset_right = 100.0
	_status_label.offset_bottom = 76.0
	_status_label.text = ""
	add_child(_status_label)

	# Create "Need to Grain Out" warning label (shown when spent grain is present)
	_warning_label = Label.new()
	_warning_label.name = "WarningLabel"
	_warning_label.add_theme_font_size_override("font_size", 11)
	_warning_label.add_theme_color_override("font_color", Color(1.0, 1.0, 0.2, 1.0))
	_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning_label.offset_left = -80.0
	_warning_label.offset_top = 76.0
	_warning_label.offset_right = 80.0
	_warning_label.offset_bottom = 92.0
	_warning_label.text = ""
	_warning_label.visible = false
	add_child(_warning_label)

	# Create a big fill percentage label (centered on vessel, visible while lautering)
	_fill_label = Label.new()
	_fill_label.name = "FillLabel"
	_fill_label.add_theme_font_size_override("font_size", 20)
	_fill_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7, 1.0))
	_fill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fill_label.offset_left = -60.0
	_fill_label.offset_top = -16.0
	_fill_label.offset_right = 60.0
	_fill_label.offset_bottom = 16.0
	_fill_label.text = ""
	_fill_label.visible = false
	add_child(_fill_label)

	# Register with the brewhouse_manager group so BrewhouseManager can find us
	add_to_group("vessels")
	_update_visual()

	# Spawn output valve if this is the last vessel in the brewhouse
	if has_output_valve:
		_spawn_output_valve()

## Set what's inside this vessel. Pass "" and EMPTY to clear.
func set_contents(recipe_name: String, type: int) -> void:
	var old = contents
	contents = recipe_name
	contents_type = type
	_update_visual()
	contents_changed.emit(vessel_key, old, recipe_name)

## Clear this vessel back to empty.
func clear_contents() -> void:
	spent_grain_lbs = 0.0
	spent_grain_removed_lbs = 0.0
	spent_grain_day = -1
	set_contents("", ContentsType.EMPTY)
	set_fill_percent(-1.0)  # Hide the fill percentage label

## Check if the vessel is empty.
func is_empty() -> bool:
	return contents_type == ContentsType.EMPTY


## The brewhouse vessel holding the brew right now — where "Brewhouse" (or an
## empty mash tun) should send the player mid-brew. Wort / mash beats grain
## beats spent grain, so an emptied mash tun never wins over the kettle.
static func active_brew_vessel(tree: SceneTree) -> Vessel:
	var rank := {
		ContentsType.WHIRLPOOL_WORT: 0,
		ContentsType.BOILING_WORT: 1,
		ContentsType.WORT: 2,
		ContentsType.MASH: 3,
		ContentsType.GRAIN: 4,
		ContentsType.SPENT_GRAIN: 5,
	}
	var best: Vessel = null
	var best_r: int = 99
	for v in tree.get_nodes_in_group("vessels"):
		if not (v is Vessel):
			continue
		var r: int = int(rank.get(int(v.contents_type), 99))
		if r < best_r:
			best_r = r
			best = v
	return best

## Human-readable status string.
func status_text() -> String:
	if _sour_ph >= 0.0:
		if _sour_vinegar > 0.0:
			return "Turning to vinegar! pH %.1f" % _sour_ph
		return ("Sour! pH %.1f: uncover it" if _sour_ph <= SourBeer.SOUR_HIGH else "Covered, souring: pH %.1f") % _sour_ph
	match contents_type:
		ContentsType.EMPTY:          return ""
		ContentsType.GRAIN:          return "Grain: %s" % contents
		ContentsType.MASH:           return "Mashing: %s" % contents
		ContentsType.WORT:           return "Wort: %s" % contents
		ContentsType.SPENT_GRAIN:    return "Spent grain"
		ContentsType.BOILING_WORT:   return "Boiling: %s" % contents
		ContentsType.WHIRLPOOL_WORT: return "Whirlpool: %s" % contents
	return contents

## Show a big fill percentage on this vessel (e.g. during lautering).
## Pass -1 to hide it.
func set_fill_percent(percent: float) -> void:
	_fill_percent = percent
	if _fill_label == null:
		return
	if percent < 0.0:
		_fill_label.visible = false
		_fill_label.text = ""
	else:
		_fill_label.visible = true
		_fill_label.text = "%d%%" % int(percent)
		# Color shifts from dim amber to bright gold as it fills
		var t = clampf(percent / 100.0, 0.0, 1.0)
		var color = Color(0.7, 0.55, 0.2).lerp(Color(1.0, 0.9, 0.4), t)
		_fill_label.add_theme_color_override("font_color", color)

## Build the 2.5D brewhouse silhouette (dome, dished bottom, legs, stack/rake) in
## the given body color, matching the fermentor/bright-tank look. Rebuilt on each
## state change so all the shaded pieces reflect the contents color.
## Configure this vessel's brewhouse look (size + fittings) explicitly, then rebuild.
## Used by BrewhouseBuilder so each vessel in a dynamic layout is sized per its role.
func configure_brewhouse(tiles: float, height: float, fitting: String, manway: float, grain: bool, simple: bool = false) -> void:
	brewhouse_footprint_tiles = tiles
	brewhouse_height_ft = height
	_bh_fitting = fitting
	_bh_manway = manway
	_bh_grain = grain
	_bh_simple = simple
	_bh_configured = true
	_update_visual()

func _build_look(body_color: Color) -> void:
	if _visual == null:
		return
	var fitting := "none"
	# manway_side: which side the platform-height door faces — toward the central
	# stairs (mash tun sits left → door on its right; kettle sits right → door left).
	var manway := 0.0
	var grain_door := false
	if _bh_configured:
		fitting = _bh_fitting
		manway = _bh_manway
		grain_door = _bh_grain
	else:
		match vessel_key:
			"mash_tun", "lauter_tun":
				fitting = "rake"
				manway = 1.0
				grain_door = true   # spent-grain rake-out door on the outer side
			"boil_kettle", "whirlpool":
				fitting = "stack"
				manway = -1.0
	var r := VesselSilhouette.build(self, {
		"style": "kettle" if _bh_simple else "brewhouse",
		"footprint_tiles": brewhouse_footprint_tiles,
		"height_ft": brewhouse_height_ft,
		"cone_drop_ft": 0.5,
		"top_fitting": fitting,
		"manway_side": manway,
		"grain_door": grain_door,
		"body_color": body_color,
	})
	_feet_local_y = r["feet_local_y"]
	if _bh_art_hidden:
		_hide_silhouette()
	if _art_key != "":
		_hide_silhouette()
		if _rig == null:
			_rig = TankArtRig.new()
			_moving = BrewhouseMoving.new()
		_rig.setup(self, _art_key, brewhouse_footprint_tiles * VesselSilhouette.PX_PER_TILE, _feet_local_y, _art_paint)
		_moving.setup(_rig)
		for ln in ["Label", "StatusLabel", "WarningLabel", "FillLabel"]:   # text over the skid
			var lb := get_node_or_null(ln) as CanvasItem
			if lb:
				lb.z_index = 3
		if _output_valve:                         # the valve square on the render's outlet
			_output_valve.valve_offset = _rig.outlet_local()
			_output_valve.position = _rig.outlet_local()

## Draw this vessel as its Blender render (assets/tanks/bh_<size>_<role>).
func set_tank_art(key: String, paint: Dictionary) -> void:
	_art_key = key if TankArtRig.has_art(key) else ""
	_art_paint = TankPaint.normalized(paint)
	_update_visual()

func set_brewhouse_paint(paint: Dictionary) -> void:
	_art_paint = TankPaint.normalized(paint)
	if _rig:
		_rig.set_paint(_art_paint)

## What's in the vessel as a fraction of its working volume, and its colour.
func contents_fill() -> float:
	match contents_type:
		ContentsType.GRAIN: return 0.3
		ContentsType.MASH: return 0.62
		ContentsType.SPENT_GRAIN: return 0.3
		ContentsType.WORT, ContentsType.BOILING_WORT, ContentsType.WHIRLPOOL_WORT: return 0.78
	return 0.0

## A covered mash going sour (BrewhouseManager calls this as the pH drops): the cloth, its
## pH paper, and the words under the tun. ph < 0 = the cover's off.
func show_souring(ph: float, vinegar: float = 0.0) -> void:
	if ph < 0.0 and _sour_ph < 0.0:
		return
	_sour_ph = ph
	_sour_vinegar = vinegar
	if ph < 0.0:
		if _cover:
			_cover.lift_off()
			_cover = null
		_tuck_rake()
	else:
		if _cover == null:
			_put_cover_on()
		if _cover:
			_cover.show_ph(ph, vinegar)
	_refresh_status()

func _put_cover_on() -> void:
	if _visual == null:
		return
	_cover = MashCoverArt.new()
	if _rig != null and _rig.meta.has("lid"):
		var l: Array = _rig.meta.lid
		_rig.art.add_child(_cover)     # on the picture, so it goes behind / in front of the player with it
		_cover.setup(Vector2(l[0], l[1]) + _rig.art.offset, l[2], null, true)
		return
	var rig_art: BrewhouseArt = null
	if _bh_art_hidden:
		for c in get_parent().get_children():
			if c is BrewhouseArt and not c.is_queued_for_deletion():
				rig_art = c
	if rig_art:
		var lid: Vector3 = rig_art.mash_lid()
		rig_art.add_child(_cover)      # on the picture, so it goes behind / in front of the player with it
		_cover.setup(Vector2(lid.x, lid.y), lid.z, rig_art.material)
	else:
		add_child(_cover)
		_cover.setup(Vector2(0, _visual.position.y - 7.0), _visual.size.x * 0.52, null)
	_tuck_rake()

## The drawn rake motor stands taller than the cloth: it's under there, so don't draw it.
func _tuck_rake() -> void:
	for c in get_children():
		if str(c.name).begins_with("Rake"):
			c.visible = _cover == null and not _bh_art_hidden
	if _cover and _cover.get_parent() == self:
		move_child(_cover, -1)

func _refresh_status() -> void:
	var text := status_text()
	if _status_label == null or _status_label.text == text:
		return
	_status_label.text = text
	var ready: bool = _sour_ph >= 0.0 and _sour_ph <= SourBeer.SOUR_HIGH
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3) if ready else Color(0.8, 0.75, 0.6, 0.9))

func _process(delta: float) -> void:
	if _rig == null or _rig.art == null:
		return
	if _art_player == null or not is_instance_valid(_art_player):
		var scene := get_tree().current_scene
		_art_player = (scene.find_child("Player", true, false) as Node2D) if scene else null
	var behind := false
	if _art_player:
		behind = _art_player.global_position.y + 28.0 < global_position.y + _feet_local_y
	_rig.art.z_index = 1 if behind else 0      # over the player when she's behind it
	var foam := 0.025 if contents_type == ContentsType.BOILING_WORT else 0.0
	_rig.tick(delta, _art_player, behind, contents_fill(), COLORS.get(contents_type, COLORS[ContentsType.EMPTY]), foam)
	_moving.covered = _cover != null
	_moving.raking = contents_type == ContentsType.MASH
	_moving.steam = {ContentsType.BOILING_WORT: 1.0, ContentsType.WHIRLPOOL_WORT: 0.4, ContentsType.MASH: 0.25}.get(contents_type, 0.0)

## Hide the drawn silhouette (a rendered BrewhouseArt sprite shows this vessel) but keep
## the collision, click Visual (made transparent) and labels working.
func set_art_hidden(on: bool) -> void:
	_bh_art_hidden = on
	_update_visual()

func _hide_silhouette() -> void:
	for c in get_children():
		if c is Polygon2D or c is Line2D:
			c.visible = false
	if _visual:
		_visual.self_modulate = Color(1, 1, 1, 0)

func _update_visual() -> void:
	_build_look(COLORS.get(contents_type, COLORS[ContentsType.EMPTY]))
	_refresh_status()
	if _cover:
		_tuck_rake()   # the look was just redrawn
	# Show/hide the "Need to Grain Out" warning when spent grain is present
	if _warning_label:
		if contents_type == ContentsType.SPENT_GRAIN:
			_warning_label.text = "Need to Grain Out"
			_warning_label.visible = true
		else:
			_warning_label.text = ""
			_warning_label.visible = false

## Spawn a valve on the front of this vessel (for knockout/transfer connections).
func _spawn_output_valve() -> void:
	_output_valve = TankValve.new()
	_output_valve.name = "OutputValve"
	_output_valve.valve_id = "bottom_cone"
	_output_valve.valve_size = 12.0
	# Position at the bottom edge of the vessel visual (not below it)
	if _visual:
		# Visual offset_bottom gives the bottom edge relative to the vessel origin
		_output_valve.valve_offset = Vector2(0, _visual.offset_bottom)
	else:
		_output_valve.valve_offset = Vector2(0, 40)
	add_child(_output_valve)
	_output_valve.valve_clicked.connect(_on_output_valve_clicked)

func _on_output_valve_clicked(_valve: TankValve) -> void:
	# Future: open hose connection for knockout/transfer
	print("[Vessel] Output valve clicked on '%s'" % vessel_key)

# ─── Save / Load ────────────────────────────────────────────────────────────
func get_save_data() -> Dictionary:
	return {
		"vessel_key": vessel_key,
		"contents": contents,
		"contents_type": contents_type,
		"spent_grain_lbs": spent_grain_lbs,
		"spent_grain_removed_lbs": spent_grain_removed_lbs,
		"spent_grain_day": spent_grain_day,
	}

func load_save_data(data: Dictionary) -> void:
	spent_grain_lbs = data.get("spent_grain_lbs", 0.0)
	spent_grain_removed_lbs = float(data.get("spent_grain_removed_lbs", 0.0))
	# older saves didn't stamp the day: assume grain still in the tun went in today
	var tm_v = get_node_or_null("/root/TimeManager")
	spent_grain_day = int(data.get("spent_grain_day", (tm_v.total_day_count() if tm_v and spent_grain_lbs > 0.0 else -1)))
	set_contents(data.get("contents", ""), data.get("contents_type", ContentsType.EMPTY))
