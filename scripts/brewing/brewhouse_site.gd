# brewhouse_site.gd
# ONE brewhouse — a self-contained, movable container. Its vessels + access are
# CHILDREN of this node (built by BrewhouseBuilder in LOCAL coords), so a brewery
# can hold several independent brewhouses and each moves as a unit.
#
# `is_primary` marks the starter brewhouse hand-placed in the scene; it keeps the
# shared BrewhouseManager in sync and owns the wort pump. Bought brewhouses are
# secondary (placeable/movable; per-brewhouse brewing comes later).
extends Node2D
class_name BrewhouseSite

@export var size_bbl: int = 5
@export var is_primary: bool = false
## This brewhouse's mill (sets grain efficiency). Empty = the default for its size.
@export var mill_type: String = ""

var _built_size: int = -1
## Paint for the whole brewhouse (user 12-14): every vessel shares it — body /
## dome+seams / pipes+manway, each a colour + a can finish (TankPaint).
var paint: Dictionary = TankPaint.default_paint()

func set_paint(p: Dictionary) -> void:
	paint = TankPaint.normalized(p)
	for c in get_children():
		if c.has_method("set_brewhouse_paint"):
			c.set_brewhouse_paint(paint)

func get_display_name() -> String:
	return "%d BBL Brewhouse" % size_bbl

## This brewhouse's OWN BrewhouseManager — every rig brews independently, so each
## site owns exactly one manager fixed to its own vessels (its `active_site`). The
## primary adopts the hand-placed scene manager; bought rigs spawn their own.
var _manager: Node = null

func _ready() -> void:
	add_to_group("brewhouse_site")
	# Deferred: during scene setup the Brewery is "busy setting up children", so a
	# direct add_child() would fail — run the first build on the next idle frame.
	rebuild.call_deferred(size_bbl)

## (Re)build this brewhouse at `size`: clears its own pieces, lays out the new ones
## as children, and (primary only) syncs the manager + wort pump. Idempotent.
func rebuild(size: int) -> void:
	var pieces := 0
	for c in get_children():
		if c.is_in_group("brewhouse_built"):
			pieces += 1
	if size == _built_size and pieces > 0:
		return
	_built_size = size
	size_bbl = size
	BrewhouseBuilder.build(self, size, Vector2.ZERO)
	_sync_manager(size)
	_setup_move_ui(size)
	_setup_site_interaction(size)
	_setup_mill(size)
	call_deferred("_attach_wort_pump")

# ── Whole-rig click area (bought rigs) ───────────────────────────────────────
# The PRIMARY rig has a hand-placed BrewhouseInteraction in main.tscn. Bought rigs
# need their own reliable click target — the per-vessel areas are sized from a
# placeholder before configure_brewhouse resizes them, so they often miss. A
# footprint-sized Area2D over the whole rig opens THIS rig's brewhouse menu.
func _setup_site_interaction(size: int) -> void:
	if is_primary:
		return
	var fp := BrewhouseLayout.footprint_size(size)
	var area := get_node_or_null("SiteInteract") as Area2D
	if area == null:
		area = Area2D.new()
		area.name = "SiteInteract"
		area.input_pickable = true
		area.collision_layer = 0
		area.collision_mask = 0          # clicks only — never blocks the player
		var col := CollisionShape2D.new()
		col.name = "Col"
		area.add_child(col)
		add_child(area)
		area.input_event.connect(_on_site_clicked)
	var rect := RectangleShape2D.new()
	rect.size = fp
	(area.get_node("Col") as CollisionShape2D).shape = rect
	area.position = Vector2.ZERO       # footprint is centred on the site origin

## Whole-rig footprint in world coords — what WorldPickHighlight outlines when a
## menu asks "Which brewhouse?".
func pick_rect() -> Rect2:
	var fp: Vector2 = BrewhouseLayout.footprint_size(size_bbl)
	return get_global_transform() * Rect2(-fp * 0.5, fp)

func _on_site_clicked(_vp: Node, event: InputEvent, _si: int) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	_open_menu()

## Open THIS rig's brewhouse menu, bound to this rig's own manager.
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	if scene.find_child("BrewhouseMenu", true, false) != null:
		return                           # a menu is already open
	var menu_scene = load("res://scenes/brewhouse_menu.tscn")
	if menu_scene == null:
		return
	var mgr = manager()
	var menu = menu_scene.instantiate()
	menu.brew_manager = mgr
	menu.brewhouse_size_bbl = size_bbl
	menu.mill_type = effective_mill_type()
	menu.is_brewing = (mgr.is_brewing if mgr else false)
	if mgr != null and not mgr.is_brewing:
		mgr.size_bbl = size_bbl
		mgr.vessel_count = BrewhouseLayout.count_for_size(size_bbl)
		mgr.active_site = self
	scene.add_child(menu)

## This brewhouse's own BrewhouseManager (adopts the scene one if primary, else
## spawns a child). Every external caller that needs "the manager for THIS rig"
## goes through here so concurrent brews stay isolated.
func manager() -> Node:
	_ensure_manager()
	return _manager

func _ensure_manager() -> void:
	if _manager != null and is_instance_valid(_manager):
		return
	if is_primary:
		# Adopt the hand-placed scene manager — the only one NOT parented to a site.
		for m in get_tree().get_nodes_in_group("brewhouse_manager"):
			if not (m.get_parent() is BrewhouseSite):
				_manager = m
				break
	if _manager == null:
		# Spawn a fresh manager owned by this brewhouse.
		_manager = load("res://scripts/brewing/brewhouse_manager.gd").new()
		_manager.name = "BrewhouseManager"
		add_child(_manager)
	_manager.active_site = self

# ── Mill (physical, to the LEFT of the brewhouse) ────────────────────────────
func _setup_mill(size: int) -> void:
	var mt := mill_type
	if mt == "":
		mt = BrewhouseSpec.for_size(size).base_mill_type
	var mill := get_node_or_null("Mill") as Node2D
	if mill == null:
		mill = Node2D.new()
		mill.set_script(load("res://scripts/brewing/mill.gd"))
		mill.name = "Mill"
		add_child(mill)
	mill.call("configure", mt)
	var fp := BrewhouseLayout.footprint_size(size)
	mill.position = Vector2(-fp.x * 0.5 - 46.0, fp.y * 0.5)   # on the floor, left of the rig

## This brewhouse's effective mill type string (resolves the "" default).
func effective_mill_type() -> String:
	if mill_type != "":
		return mill_type
	return BrewhouseSpec.for_size(size_bbl).base_mill_type

## The grain efficiency of this brewhouse's mill — used by the recipe scaler.
func mill_efficiency() -> float:
	return float(Mill.data(effective_mill_type())["eff"])

## Change this brewhouse's mill (an upgrade purchase) and rebuild the visual.
func set_mill(mt: String) -> void:
	mill_type = mt
	_setup_mill(size_bbl)

# ── Moving the whole brewhouse ───────────────────────────────────────────────
# A faint footprint "Visual" gives VesselMoveManager a ghost size. The move itself
# is triggered from the vessel menu ("Move Brewhouse", in vessel_interaction.gd) —
# just like "Move Tank" on a fermentor — so there's no separate handle.
func _setup_move_ui(size: int) -> void:
	# Placement uses the FLOOR footprint (feet), not the full tank-height silhouette,
	# so the rig places wherever its base fits on the epoxy + clears other objects —
	# rather than demanding its whole tall outline fit inside the floor.
	var fp := BrewhouseLayout.footprint_floor_size(size)
	var vis := get_node_or_null("Visual") as ColorRect
	if vis == null:
		vis = ColorRect.new()
		vis.name = "Visual"
		vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(vis)
	vis.color = Color(0.9, 0.8, 0.4, 0.0)     # invisible; the mover only reads its size
	vis.size = fp
	vis.position = -fp * 0.5

func _sync_manager(size: int) -> void:
	_ensure_manager()
	if _manager != null:
		_manager.size_bbl = size
		_manager.vessel_count = BrewhouseLayout.count_for_size(size)
		_manager.active_site = self

func _boil_kettle() -> Node2D:
	for v in get_children():
		# Not every child is a vessel (mill, access, move handle…) — get() is null there.
		if v is Node2D and str(v.get("vessel_key")) == "boil_kettle":
			return v
	return null

## Snap the wort pump to the right of the (primary) boil kettle — it feeds knockout.
func _attach_wort_pump() -> void:
	if not is_primary:
		return
	var pump := get_parent().get_node_or_null("WortPump") as Node2D
	var kettle := _boil_kettle()
	if pump == null or kettle == null:
		return
	# A rendered rig (BrewhouseArt) already draws its own pump between the tanks:
	# hide the placeholder box + label and park the (still clickable) pump on it.
	var skid := get_node_or_null("BrewhouseSkid") as BrewhouseSkid
	if skid:                                 # the rendered skid has the pump on it
		for n in ["Visual", "Label"]:
			var c := pump.get_node_or_null(n) as CanvasItem
			if c:
				c.visible = false
		pump.global_position = skid.global_position + skid.pump_local()
		return
	var art := get_node_or_null("BrewhouseArt") as Node2D
	if art:
		for n in ["Visual", "Label"]:
			var c := pump.get_node_or_null(n) as CanvasItem
			if c:
				c.visible = false
		pump.global_position = art.global_position + Vector2(3.0, -2.0)
		return
	for n in ["Visual", "Label"]:
		var c := pump.get_node_or_null(n) as CanvasItem
		if c:
			c.visible = true
	var half_w := 45.0
	var col := kettle.get_node_or_null("Col") as CollisionShape2D
	if col and col.shape is RectangleShape2D:
		half_w = (col.shape as RectangleShape2D).size.x * 0.5
	pump.global_position = kettle.global_position + Vector2(half_w + 30.0, 0.0)
