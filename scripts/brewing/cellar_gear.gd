# cellar_gear.gd — brewery gear the player sets out on the floor (user 12-28: "things that
# make a brewery a brewery"): hoses, kegs, a pump, a ladder, boots, chiller pipe…
#
# For looks only, but for the malt_* pieces: those are real storage (MaltStorage counts them,
# MaltStorageArt draws what stands on them), the supply rack (SupplyRack) and the hot water tanks, which work (their state
# is a fifth thing in their FixtureMover.gear entry; see scripts/automation/). Build Mode's Place Gear tool (brewery_build.gd) buys it, puts it down,
# and picks it up again for the full price. What's out lives in FixtureMover.gear.
# Art: tools/blender/build_cellar_gear.py, drawn at half size; the picture's centre is
# the spot on the floor.
#
#   flat    lies on the floor: under everything, never in the way
#   solid   you walk (and drive) round it
#   (else)  stands there, but you can walk through it
class_name CellarGear
extends StaticBody2D

const ART := "res://assets/brewery/cellar_gear/%s.png"
const GROUP := "cellar_gear"
const SOLID_GROUP := "cellar_gear_solid"
const FLAT_GROUP := "floor_flat"            # TankFloor paints these under what stands
const PIPE_LEN := 218.75                    # one length of chiller pipe
const PIPE_SNAP := 26.0

## The pieces that hold malt, and how MaltStorageArt draws them.
const MALT := {"malt_pallet": "pallet", "malt_rack": "rack", "malt_bins": "bins"}

## The pieces that run themselves → true if they come with every part fitted.
const TANKS := {"hot_water_tank": false, "hot_water_tank_auto": true, "cold_water_tank": false, "cold_water_tank_auto": true,
		"caustic_tank": false, "caustic_tank_auto": true, "acid_tank": false, "acid_tank_auto": true, "cip_pathway": false, "cip_pathway_auto": true}

## foot = the floor it takes (px, from its spot).
const ITEMS := {
	"malt_pallet": {"name": "Malt pallet (40 bags)", "price": 40, "kind": "solid", "foot": Rect2(-33, -28, 66, 56)},
	"malt_rack": {"name": "Specialty malt rack (30 slots)", "price": 150, "kind": "solid", "foot": Rect2(-63, -13, 126, 26)},
	"supply_rack": {"name": "Supply rack (6 boxes of crowns, lids, labels)", "price": 120, "kind": "solid", "foot": Rect2(-41, -13, 82, 26)},
	"malt_bins": {"name": "Sealed malt bins (4)", "price": 120, "kind": "solid", "foot": Rect2(-24, -23, 48, 46)},
	"coil_wine": {"name": "Coiled red hose", "price": 60, "kind": "flat", "foot": Rect2(-58, -26, 84, 52)},
	"coil_blue": {"name": "Coiled blue hose", "price": 50, "kind": "flat", "foot": Rect2(-20, -20, 76, 46)},
	"hose_run": {"name": "Long red hose", "price": 80, "kind": "flat", "foot": Rect2(-146, -16, 292, 32)},
	"station": {"name": "Hose station", "price": 180, "kind": "solid", "foot": Rect2(-11, -10, 22, 20)},
	"pump": {"name": "Spare pump (for show)", "price": 250, "kind": "solid", "foot": Rect2(-22, -13, 52, 26)},
	"kegs": {"name": "Empty kegs", "price": 120, "kind": "solid", "foot": Rect2(-35, -23, 70, 46)},
	"keg_pallet": {"name": "Pallet of empty kegs", "price": 300, "kind": "solid", "foot": Rect2(-33, -28, 66, 56)},
	"ladder": {"name": "Rolling ladder", "price": 200, "kind": "solid", "foot": Rect2(-18, -35, 36, 70)},
	"trolley": {"name": "Parts cart", "price": 150, "kind": "solid", "foot": Rect2(-23, -14, 46, 28)},
	"co2": {"name": "CO2 bottles (for show)", "price": 140, "kind": "solid", "foot": Rect2(-18, -10, 36, 20)},
	"glycol": {"name": "Chiller pipe", "price": 90, "kind": "stand", "foot": Rect2(-109.375, -4, 218.75, 8)},
	"bucket": {"name": "Bucket + brush", "price": 20, "kind": "stand", "foot": Rect2(-9, -9, 42, 20)},
	"boots": {"name": "Rubber boots", "price": 30, "kind": "stand", "foot": Rect2(-10, -8, 20, 18)},
	"sign": {"name": "Wet floor sign", "price": 25, "kind": "stand", "foot": Rect2(-8, -11, 16, 22)},
	"hot_water_tank": {"name": "Hot water tank (empty, add parts)", "price": 350, "kind": "solid", "foot": Rect2(-35, -23, 73, 46)},
	"hot_water_tank_auto": {"name": "Self-filling hot water tank", "price": 1400, "kind": "solid", "foot": Rect2(-35, -23, 73, 46)},
	"cold_water_tank": {"name": "Cold water tank (empty, add parts)", "price": 300, "kind": "solid", "foot": Rect2(-35, -23, 73, 46)},
	"cold_water_tank_auto": {"name": "Self-filling cold water tank", "price": 1300, "kind": "solid", "foot": Rect2(-35, -23, 73, 46)},
	"caustic_tank": {"name": "Caustic tank (empty, add parts)", "price": 450, "kind": "solid", "foot": Rect2(-35, -23, 73, 70)},
	"caustic_tank_auto": {"name": "Self-dosing caustic tank", "price": 2400, "kind": "solid", "foot": Rect2(-35, -23, 73, 70)},
	"acid_tank": {"name": "Acid tank (empty, add parts)", "price": 450, "kind": "solid", "foot": Rect2(-35, -23, 73, 70)},
	"acid_tank_auto": {"name": "Self-dosing acid tank", "price": 2100, "kind": "solid", "foot": Rect2(-35, -23, 73, 70)},
	"cip_pathway": {"name": "Cleaning pathway (outlet and return)", "price": 500, "kind": "solid", "foot": Rect2(-42, -18, 92, 38)},
	"cip_pathway_auto": {"name": "Cleaning pathway with bypass, heater and meters", "price": 2900, "kind": "solid", "foot": Rect2(-42, -18, 92, 38)},
	"control_panel": {"name": "Control panel (runs your programs)", "price": 900, "kind": "solid", "foot": Rect2(-20, -10, 42, 20)},
	"yeast_prop_tank": {"name": "Yeast prop tank (grows yeast for 15 BBL)", "price": 1600, "kind": "solid", "foot": Rect2(-22, -22, 44, 44)},
}

const PANEL := "control_panel"
const PROP := "yeast_prop_tank"             # its own kind of piece: PropTank

var item: String = ""
var flipped: bool = false
var entry: Array = []                       # its line in FixtureMover.gear
static var _last_setup: Dictionary = {}     # how the last tank picked up was fitted out
static var _last_panel: Dictionary = {}     # the last panel picked up keeps its programs
static var _textures: Dictionary = {}
static var _images: Dictionary = {}         # item → Image, to tell a click on it from one beside it

static func texture_of(id: String) -> Texture2D:
	if not _textures.has(id):               # kept: a hand-drawn one would be gone by the time it paints
		_textures[id] = load(ART % id)
	return _textures[id]

static func price(id: String) -> float:
	return float(ITEMS[id]["price"])

## The floor `id` would take at `pos` (world px).
static func foot_at(id: String, pos: Vector2, flip: bool) -> Rect2:
	var f: Rect2 = ITEMS[id]["foot"]
	if flip:
		f.position.x = -f.end.x
	return Rect2(pos + f.position, f.size)

## Where the picture goes, for drawing it by hand (the Build Mode ghost).
static func art_rect(id: String, pos: Vector2, flip: bool) -> Rect2:
	var size := texture_of(id).get_size() * 0.5
	return Rect2(pos - size * 0.5, Vector2(-size.x if flip else size.x, size.y))

# ─── What's out ──────────────────────────────────────────────────────────────

## Set out everything FixtureMover remembers (once per scene load).
static func ensure_all(main: Node) -> void:
	var tree := main.get_tree()
	if not tree.get_nodes_in_group(GROUP).is_empty():
		return
	for g: Array in tree.root.get_node("FixtureMover").gear:
		if g.size() >= 4 and ITEMS.has(str(g[0])):
			_spawn(tree, g, main)

static func put(tree: SceneTree, id: String, pos: Vector2, flip: bool) -> CellarGear:
	var e := [id, pos.x, pos.y, flip]
	if TANKS.has(id):
		e.append(_tank_state(tree, id))
	elif id == PANEL:
		e.append(_last_panel if not _last_panel.is_empty() else _panels().new_state())
		_last_panel = {}
	elif id == PROP:
		e.append(_prop().new_state(_free_prop(tree)))
	tree.root.get_node("FixtureMover").gear.append(e)
	var g := _spawn(tree, e)
	if MALT.has(id):
		tree.root.get_node("MaltStorage").changed.emit()
	return g

## The lowest pathway number nobody has yet.
static func _free_number(tree: SceneTree) -> int:
	var n := 1
	while not tree.root.get_node("TankAutomation").pathway(n).is_empty():
		n += 1
	return n

## The lowest prop tank number nobody has yet.
static func _free_prop(tree: SceneTree) -> int:
	var used: Array = tree.root.get_node("FixtureMover").gear.filter(func(g: Array) -> bool: return str(g[0]) == PROP and g.size() > 4).map(func(g: Array) -> int: return int(g[4].get("prop", 0)))
	var n := 1
	while used.has(n):
		n += 1
	return n

static func _blank_tank(id: String) -> Dictionary:
	var kind := id.get_slice("_", 0)
	if kind == "cip":
		return CipPathway.new_state(1, TANKS[id])
	return ChemTank.new_state(kind, TANKS[id]) if ChemTank.KINDS.has(kind) else LevelControl.new_state(TANKS[id], kind == "cold")

## A new tank's state. One that was just picked up goes back the way it was, as far as the
## parts in the player's inventory allow.
static func _tank_state(tree: SceneTree, id: String) -> Dictionary:
	var s := _blank_tank(id)
	if CipPathway.is_path(s):
		s["pathway"] = _free_number(tree)
		return s
	if _last_setup.is_empty() or _last_setup["factory"] != s["factory"] or _last_setup["cold"] != s["cold"] or _last_setup.get("chem", "") != s.get("chem", ""):
		return s
	for k: String in ["low_at", "high_at", "start_at", "stop_at", "source", "target", "rate", "heat_to", "heat_on", "path"]:
		if s.has(k):
			s[k] = _last_setup[k]
	var parts := ChemTank.parts_for(s)
	for part: String in parts:
		if _last_setup[part] and not s[part]:
			s[part] = tree.root.get_node("CraftingInventory").remove(parts[part]["item"])
	_last_setup = {}
	return s

## Takes a ready-made tank or pathway apart: from here on it's the plain one with its parts
## fitted by hand, so any of them can come off. (Its price goes down to the plain one's too, or
## picking it up would give the parts twice.)
static func unpack(tree: SceneTree, e: Array) -> void:
	if not e[4]["factory"]:
		return
	var piece: CellarGear = null
	for g: CellarGear in tree.get_nodes_in_group(GROUP):
		if is_same(g.entry, e):
			piece = g
	e[0] = str(e[0]).trim_suffix("_auto")
	e[4]["factory"] = false
	for m: Dictionary in e[4].get("meters", []) if CipPathway.is_path(e[4]) else []:
		m["factory"] = false
	if piece != null:
		piece.item = e[0]
		(piece.get_node("Art") as Sprite2D).texture = texture_of(piece.item)

## Parts the player fitted go back in their inventory.
func _strip_tank() -> void:
	if not CipPathway.is_path(entry[4]):
		_last_setup = (entry[4] as Dictionary).duplicate()
	var parts := ChemTank.parts_for(entry[4])
	for part: String in parts:
		if entry[4][part] and not (entry[4]["factory"] and part != "radar"):
			get_node("/root/CraftingInventory").add(parts[part]["item"])
	if CipPathway.is_path(entry[4]) and entry[4]["pump"] != CipPump.OWN:
		get_node("/root/CraftingInventory").add(CipPump.KINDS[entry[4]["pump"]]["item"])
	for m: Dictionary in entry[4].get("meters", []) if CipPathway.is_path(entry[4]) else []:
		if not m["factory"]:
			get_node("/root/CraftingInventory").add(CipPathway.METERS[m["type"]]["item"])

## Why it can't be picked up ("" = it can).
func busy_reason() -> String:
	if not TANKS.has(item) or not CipPathway.is_path(entry[4]):
		return ""
	var clean: String = get_node("/root/TankAutomation").clean_on(entry[4]["pathway"])
	return "" if clean == "" else "This pathway is cleaning %s. Finish that clean first." % clean

## The piece that is pathway `n`, or null.
static func pathway_piece(tree: SceneTree, n: int) -> CellarGear:
	for g: CellarGear in tree.get_nodes_in_group(GROUP):
		if TANKS.has(g.item) and g.entry[4].get("pathway", 0) == n:
			return g
	return null

## The vessel this pathway is cleaning (-1 = none), as CipPumpCart.
func bound_tank_id() -> int:
	var cips: Dictionary = get_node("/root/CipSupplies").active_cips
	for id in cips:
		if int(cips[id].get("path", 0)) == entry[4]["pathway"]:
			return int(id)
	return -1

# A pathway's ends, for the hoses CipTankFx runs to the vessel it cleans.
func outlet_global() -> Vector2:
	return to_global(HotWaterTankArt.spot(HotWaterTankArt.PATH_OUT) * Vector2(-1.0 if flipped else 1.0, 1.0))

func inlet_global() -> Vector2:
	return to_global(HotWaterTankArt.spot(HotWaterTankArt.PATH_BACK) * Vector2(-1.0 if flipped else 1.0, 1.0))

func take_away() -> void:
	if TANKS.has(item):
		if CipPathway.is_path(entry[4]):
			CipLines.take_up("p%d" % entry[4]["pathway"])
		_strip_tank()
	elif item == PANEL:
		if _panels().running(entry[4]):
			_panels().stop(entry[4])
		_last_panel = entry[4]
	var list: Array = get_tree().root.get_node("FixtureMover").gear
	for i in list.size():
		var g: Array = list[i]
		if str(g[0]) == item and Vector2(float(g[1]), float(g[2])).distance_to(global_position) < 0.5:
			list.remove_at(i)
			break
	remove_from_group(GROUP)
	collision_layer = 0
	if MALT.has(item):
		get_node("/root/MaltStorage").changed.emit()
	queue_free()

static func _spawn(tree: SceneTree, e: Array, main := tree.current_scene) -> CellarGear:
	var id := str(e[0])
	var pos := Vector2(float(e[1]), float(e[2]))
	var parent := main.get_node_or_null("World/Brewery")
	if parent == null:
		return null
	var g: CellarGear = _prop().new() if id == PROP else CellarGear.new()
	g.item = id
	g.flipped = bool(e[3])
	if TANKS.has(id):
		if e.size() < 5:
			e.append({})
		if CipPathway.is_path(e[4]):
			CipPathway.bring_up_to_date(e[4])
		(e[4] as Dictionary).merge(_blank_tank(id))    # older saves miss the newer parts
	elif id == PANEL and e.size() < 5:
		e.append(_panels().new_state())
	elif id == PROP:
		if e.size() < 5:
			e.append({})
		(e[4] as Dictionary).merge(_prop().new_state(_free_prop(tree)))
	g.entry = e
	g.name = "Gear_" + id
	parent.add_child(g, true)
	g.global_position = pos
	if TANKS.has(id) and CipPathway.is_path(e[4]):
		CipLinesArt.ensure(parent)
	return g

func _ready() -> void:
	add_to_group(GROUP)
	var kind: String = ITEMS[item]["kind"]
	if kind == "flat":
		add_to_group(FLAT_GROUP)
	elif kind == "solid":
		add_to_group(SOLID_GROUP)
	collision_mask = 0
	if kind != "solid":
		collision_layer = 0
	var art := Sprite2D.new()
	art.name = "Art"
	art.texture = texture_of(item)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.scale = Vector2.ONE * 0.5
	art.flip_h = flipped
	art.visible = not MALT.has(item) and item != SupplyRack.PIECE
	add_child(art)
	if MALT.has(item):
		MaltStorageArt.add_to(self, MALT[item])
	elif item == SupplyRack.PIECE:
		SupplyRack.add_to(self, foot_at(item, Vector2.ZERO, flipped))
	var foot := foot_at(item, Vector2.ZERO, flipped)
	if TANKS.has(item):
		_add_tank_works(foot)
	elif item == PANEL:
		_add_zone(foot)
	var col := CollisionShape2D.new()
	col.name = "Col"
	col.shape = RectangleShape2D.new()
	(col.shape as RectangleShape2D).size = foot.size
	col.position = foot.get_center()
	add_child(col)

## The fitted parts on top of the picture, and the zone where E opens the set-up menu.
func _add_tank_works(foot: Rect2) -> void:
	var works := HotWaterTankArt.new()
	works.name = "Works"
	works.state = entry[4]
	works.scale.x = -1.0 if flipped else 1.0
	add_child(works)
	_add_zone(foot)

func _add_zone(foot: Rect2) -> void:
	var zone := Area2D.new()
	zone.name = "Interact"
	zone.set_script(load("res://scripts/automation/hot_water_tank_interact.gd"))
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = foot.size + Vector2(56, 56)
	shape.position = foot.get_center()
	zone.add_child(shape)
	add_child(zone)

# ─── Placing ─────────────────────────────────────────────────────────────────

## The front-most piece whose picture is under `pos`, or null.
static func at(tree: SceneTree, pos: Vector2) -> CellarGear:
	var best: CellarGear = null
	for g: CellarGear in tree.get_nodes_in_group(GROUP):
		if g._covers(pos) and (best == null or g._depth() > best._depth()):
			best = g
	return best

func _depth() -> float:
	return foot_at(item, global_position, flipped).end.y - (100000.0 if is_in_group(FLAT_GROUP) else 0.0)

func _covers(pos: Vector2) -> bool:
	if not _images.has(item):
		var im := texture_of(item).get_image()
		if im.is_compressed():
			im.decompress()
		_images[item] = im
	var img: Image = _images[item]
	var p := (pos - global_position) * 2.0
	if flipped:
		p.x = -p.x
	p += Vector2(img.get_size()) * 0.5
	for off: Vector2 in [Vector2.ZERO, Vector2(8, 0), Vector2(-8, 0), Vector2(0, 8), Vector2(0, -8)]:
		var q := Vector2i(p + off)
		if Rect2i(Vector2i.ZERO, img.get_size()).has_point(q) and img.get_pixelv(q).a > 0.8:
			return true                     # solid paint, not its soft shadow
	return false

## Lengths of chiller pipe click onto each other's ends.
static func settle(tree: SceneTree, id: String, pos: Vector2) -> Vector2:
	if id == "glycol":
		for g: CellarGear in tree.get_nodes_in_group(GROUP):
			if g.item != id:
				continue
			for side: float in [-1.0, 1.0]:
				var end := g.global_position + Vector2(PIPE_LEN * side, 0)
				if end.distance_to(pos) < PIPE_SNAP:
					return end
	return pos

## Why something is in the way at `pos` ("" = nothing). Whether that's brewery floor at
## all is Build Mode's to say.
static func blocked(tree: SceneTree, id: String, pos: Vector2, flip: bool) -> String:
	if ITEMS[id]["kind"] == "flat":
		return ""
	var foot := foot_at(id, pos, flip)
	for g: CellarGear in tree.get_nodes_in_group(GROUP):
		if not g.is_in_group(FLAT_GROUP) and foot_at(g.item, g.global_position, g.flipped).grow(-1.0).intersects(foot):
			return "Too close to the " + str(ITEMS[g.item]["name"]).to_lower()
	var q := PhysicsShapeQueryParameters2D.new()
	var shape := RectangleShape2D.new()
	shape.size = foot.size
	q.shape = shape
	q.transform = Transform2D(0.0, foot.get_center())
	q.collision_mask = 1
	if not tree.current_scene.get_world_2d().direct_space_state.intersect_shape(q, 1).is_empty():
		return "Something is standing there"
	return ""

## Loaded when asked for: control panels reach the whole brewhouse, and this script has to compile without it.
static func _panels() -> GDScript:
	return load("res://scripts/automation/control_panel.gd")

static func _prop() -> GDScript:
	return load("res://scripts/brewing/prop_tank.gd")
