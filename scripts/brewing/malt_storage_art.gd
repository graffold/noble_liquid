extends Node2D
class_name MaltStorageArt
## The Blender-drawn malt storage on the brewery floor (tools/blender/build_malt_storage.py),
## always showing the REAL stock as MaltStorage.plan() lays it out. Every bag's stripe has the
## malt's own colour.
##   "area"   the Malt Staging spot: the first rack with the first two pallets before it
##   "pallet" / "rack" / "bins"   one more of each, set out in Build Mode (CellarGear)
## ensure() also puts the grain scale's picture in.

const DIR := "res://assets/brewery/malt_storage/"
const PXM := 54.7                    # game px per metre, across and into the room
const UPM := 35.0                    # …and up
const DECK := 0.14
const BAG_H := 0.13
const RACK_LEVELS := 3               # kept low, so the rack never hides the grain scale behind it
const RACK_ROW := 10
const RACK_PITCH := 0.40
const SACK_SIZE := 0.7
const AREA_FOOT := Vector2(136, 80)
## Where the bags of a layer lie (metres; x, y into the room) and whether they lie deep.
const FIVE := [[Vector2(-0.4, 0.2), true], [Vector2(0, 0.2), true], [Vector2(0.4, 0.2), true],
	[Vector2(-0.3, -0.3), false], [Vector2(0.3, -0.3), false]]
const FOUR := [[Vector2(-0.3, 0.24), false], [Vector2(-0.3, -0.24), false], [Vector2(0.3, 0.24), false], [Vector2(0.3, -0.24), false]]
const THREE := [[Vector2(-0.4, -0.1), true], [Vector2(0, -0.1), true], [Vector2(0.4, -0.1), true]]
const BIN_AT := [Vector2(-0.24, 0.22), Vector2(0.24, 0.22), Vector2(-0.24, -0.22), Vector2(0.24, -0.22)]

var kind := "area"
static var _meta: Dictionary = {}
static var _tex: Dictionary = {}

static func meta() -> Dictionary:
	if _meta.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(DIR + "meta.json"))
		_meta = d if d is Dictionary else {}
	return _meta

static func tex(n: String) -> Texture2D:
	if not _tex.has(n):
		_tex[n] = load(DIR + n + ".png")
	return _tex[n]

## The picture's anchor, in its own (double size) pixels.
static func anchor(n: String) -> Vector2:
	var a: Array = meta().get(n, {}).get("anchor", [0, 0])
	return Vector2(float(a[0]), float(a[1]))

## What the kernels look like at each roast (degrees Lovibond). Beer's own colour scale
## goes black at 40, which would make C-40 and Black Patent the same.
const KERNEL := [[1.5, "#ead29a"], [3.5, "#dfbf80"], [8.0, "#d3a862"], [12.0, "#c6924c"], [20.0, "#b67a3a"],
	[25.0, "#a96c33"], [40.0, "#8f5128"], [60.0, "#723a1f"], [80.0, "#5e2d1b"], [120.0, "#4a2218"],
	[165.0, "#3e1d16"], [300.0, "#341e17"], [400.0, "#2a1914"], [450.0, "#2b1510"], [525.0, "#1a1311"]]
## Grains that aren't malted barley have a colour of their own.
const KERNEL_OWN := {"rice_lbs": "#f1ebdb", "flaked_corn_lbs": "#eec653", "oats_lbs": "#e6d5b0",
	"flaked_wheat_lbs": "#e8d3a4", "wheat_malt_lbs": "#dfb878", "rye_malt_lbs": "#bfa873"}

static func malt_colour(v: String) -> Color:
	if KERNEL_OWN.has(v):
		return Color.html(KERNEL_OWN[v])
	for g in GrainDatabase.all_grains():
		if g.inventory_var == v:
			for i in range(1, KERNEL.size()):
				if g.lovibond <= KERNEL[i][0]:
					var t := clampf(inverse_lerp(KERNEL[i - 1][0], KERNEL[i][0], g.lovibond), 0.0, 1.0)
					return Color.html(KERNEL[i - 1][1]).lerp(Color.html(KERNEL[i][1]), t)
			return Color.html(KERNEL[-1][1])
	return Color.html("#c9a54a")

## Dress the scene's Malt Staging spot and Grain Scale (once). Called from main_scene._ready.
static func ensure(main: Node) -> void:
	var spot := main.get_node_or_null("World/Brewery/MaltStagingArea") as Node2D
	if spot and spot.get_node_or_null("MaltArt") == null:
		_hide_block(spot, AREA_FOOT)
		var body := StaticBody2D.new()
		body.name = "Solid"
		var col := CollisionShape2D.new()
		col.name = "Col"
		var shape := RectangleShape2D.new()
		shape.size = AREA_FOOT - Vector2(4, 4)
		col.shape = shape
		body.add_child(col)
		spot.add_child(body)
		var near := spot.get_node("MaltStagingInteraction/Col") as CollisionShape2D
		var reach := RectangleShape2D.new()
		reach.size = AREA_FOOT + Vector2(40, 40)
		near.shape = reach
		(spot.get_node("Label") as Control).position.y = AREA_FOOT.y * 0.5 + 2.0
		(spot.get_node("MaltStagingInteraction/InteractLabel") as Control).position.y = AREA_FOOT.y * 0.5 + 16.0
		add_to(spot, "area")
	var station := main.get_node_or_null("World/Brewery/GrainScale") as Node2D
	if station and station.get_node_or_null("ScaleArt") == null:
		_hide_block(station)
		var s := Sprite2D.new()
		s.name = "ScaleArt"
		s.texture = tex("grain_scale")
		s.centered = false
		s.offset = -anchor("grain_scale")
		s.scale = Vector2.ONE * 0.5
		s.position = Vector2(-6, 6)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		s.set_meta("fixture_art", true)
		station.add_child(s)
		station.move_child(s, 0)
		# its names go over the read-out: the malt rack may stand right in front
		(station.get_node("Label") as Control).position.y = -92.0
		(station.get_node("GrainScaleInteraction/InteractLabel") as Control).position.y = -78.0

static func _hide_block(root: Node, foot := Vector2.ZERO) -> void:
	var vis := root.get_node("Visual") as ColorRect
	if foot != Vector2.ZERO:
		vis.position = -foot * 0.5
		vis.size = foot
	vis.visible = false
	vis.set_meta("keep_hidden", true)

static func add_to(root: Node, k: String) -> MaltStorageArt:
	var art := MaltStorageArt.new()
	art.name = "MaltArt"
	art.kind = k
	art.set_meta("fixture_art", true)
	root.add_child(art)
	root.move_child(art, 0)
	return art

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var store := get_node_or_null("/root/MaltStorage")
	if store:
		store.changed.connect(queue_redraw)

## Which of its kind this one is, counting the ones that came with the brewery.
func _index() -> int:
	var i := 0
	for g in get_tree().get_nodes_in_group(CellarGear.GROUP):
		if g == get_parent():
			break
		if g.item == get_parent().item:
			i += 1
	return i

func _draw() -> void:
	var store = get_node_or_null("/root/MaltStorage")
	if store == null:
		return
	var p: Dictionary = store.plan()
	match kind:
		"area":
			_draw_rack(Vector2(0, -27), p["rack"].slice(0, store.RACK_SLOTS))
			_draw_pallet(Vector2(-34, 12), p["pallets"][0])
			_draw_pallet(Vector2(34, 12), p["pallets"][1])
		"pallet":
			var i: int = store.START_PALLETS + _index()
			_draw_pallet(Vector2.ZERO, p["pallets"][i] if i < p["pallets"].size() else [])
		"rack":
			var i: int = (store.START_RACKS + _index()) * store.RACK_SLOTS
			_draw_rack(Vector2.ZERO, p["rack"].slice(i, i + store.RACK_SLOTS))
		"bins":
			var i: int = _index() * store.BINS_PER_SET
			_draw_bins(store.sealed().slice(i, i + store.BINS_PER_SET))

func _put(n: String, at: Vector2, tint := Color.WHITE, size := 1.0) -> void:
	var t := tex(n)
	draw_texture_rect(t, Rect2(at - anchor(n) * 0.5 * size, t.get_size() * 0.5 * size), false, tint)

static func _at(base: Vector2, p: Vector2, up: float) -> Vector2:
	return base + Vector2(p.x, -p.y) * PXM - Vector2(0, up * UPM)

func _draw_pallet(base: Vector2, load_: Array) -> void:
	var cells: Array = [FIVE, FIVE, FOUR, THREE][load_.size()]
	# How many bags stand in each column, and of what.
	var cols: Array = []
	var top := 0
	for e in load_:
		var c: int = 5 if load_.size() == 1 else int(e["cols"])
		for j in c:
			var n := int(e["bags"]) / c + (1 if j < int(e["bags"]) % c else 0)
			cols.append([n, malt_colour(e["var"])])
			top = maxi(top, n)
	_put("pallet_%d" % mini(top, 8), base)
	for layer in top:
		var row: Array = []
		for j in cols.size():
			if layer < int(cols[j][0]):
				var at: Vector2 = cells[j][0]
				if layer % 2 == 1 and cells == FIVE:
					at = -at                    # every other layer is turned, to lock the stack
				row.append([at, cells[j][1], cols[j][1]])
		row.sort_custom(func(a, b): return a[0].y > b[0].y)
		for b in row:
			var n := "bag_deep" if b[1] else "bag_wide"
			var at := _at(base, b[0], DECK + BAG_H * layer)
			_put(n, at)
			_put(n + "_band", at, b[2])

func _draw_rack(base: Vector2, stock: Array) -> void:
	_put("rack_floor", base)
	for lv in RACK_LEVELS:
		_put("rack_shelf", _at(base, Vector2.ZERO, DECK + lv * RACK_PITCH))
		var first := (RACK_LEVELS - 1 - lv) * RACK_ROW    # the top shelf fills first
		for i in RACK_ROW:
			if first + i < stock.size():
				var at := _at(base, Vector2((i - (RACK_ROW - 1) * 0.5) * 0.215, -0.08), DECK + 0.015 + lv * RACK_PITCH)
				_put("rack_sack", at, Color.WHITE, SACK_SIZE)
				_put("rack_sack_band", at, malt_colour(stock[first + i]["var"]), SACK_SIZE)

func _draw_bins(malts: Array) -> void:
	_put("bin_floor", Vector2.ZERO)
	for i in BIN_AT.size():
		var at := _at(Vector2.ZERO, BIN_AT[i], 0.0)
		_put("bin", at)
		if i < malts.size():
			_put("bin_band", at, malt_colour(malts[i]))
