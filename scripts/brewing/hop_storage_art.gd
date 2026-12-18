extends Node2D
class_name HopStorageArt
## Blender-rendered HOP STORAGE for the cold room (art work/cold room 3d/):
##   kind "shelf" — chrome wire shelf with 44 lb hop boxes (4 x 11 lb Mylar foil bags).
##                  It shows the REAL hop stock: one box per 4 bags, filled bottom-left
##                  → up; the top box stands open showing the bags left in it (1-4).
##                  Sprites: hops/hop_shelf_<facing>_<boxes>_<bags>.png (or _0 = empty).
##   kind "scale" — stainless hop weighing station (platform scale + indicator + tray).
##                  Sprites: hops/hop_scale_<facing>.png.
## Both fixtures are movable AND rotatable (RotatableFixture + FixtureMover), so this
## node redraws for the fixture's `facing`. Sprites are rendered at 2x (109.4 px/m) with
## the anchor = the floor point under the footprint centre = the fixture pivot.

const DIR := "res://assets/cold/hops/"
const SPRITE_SCALE := 0.5
const OZ_PER_BAG := 11.0 * 16.0
const BAGS_PER_BOX := 4
const BOXES_MAX := 8

var kind := "shelf"
var _meta: Dictionary = {}
var _tex: Texture2D = null
var _rect := Rect2()
var _key := ""

## Turn the scene's HopStagingArea + HopScale into Blender-art, movable, rotatable
## fixtures (idempotent). Called from main_scene._ready.
static func ensure(main: Node) -> void:
	var cs := main.get_node_or_null("World/ColdStorage")
	if cs == null or not ResourceLoader.exists(DIR + "hop_scale_south.png"):
		return
	var shelf := cs.get_node_or_null("HopStagingArea") as Node2D
	if shelf and shelf.get_node_or_null("HopArt") == null and ResourceLoader.exists(DIR + "hop_shelf_south_0.png"):
		_add_solid(shelf)
		RotatableFixture.adopt(shelf, {
			"facing": "east", "footprint_ns": Vector2(70, 26), "interact_ns": Vector2(84, 40),
			"solid_path": "Solid", "interact_path": "HopStagingInteraction",
			"title_path": "Label", "hint_path": "HopStagingInteraction/InteractLabel",
			"north_label_lift": 70.0})
		_attach(shelf, "shelf")
	var station := cs.get_node_or_null("HopScale") as Node2D
	if station and station.get_node_or_null("HopArt") == null:
		# The scale root is itself a StaticBody2D: its own box collider is replaced by a
		# child "Solid" that RotatableFixture resizes per facing.
		var own := station.get_node_or_null("Col") as CollisionShape2D
		if own:
			own.set_deferred("disabled", true)
		_add_solid(station)
		RotatableFixture.adopt(station, {
			"facing": "east", "footprint_ns": Vector2(44, 22), "interact_ns": Vector2(60, 36),
			"solid_path": "Solid", "interact_path": "HopScaleInteraction",
			"title_path": "Label", "hint_path": "HopScaleInteraction/InteractLabel",
			"north_label_lift": 50.0})
		_attach(station, "scale")

static func _add_solid(root: Node2D) -> void:
	if root.get_node_or_null("Solid") != null:
		return
	var body := StaticBody2D.new()
	body.name = "Solid"
	var col := CollisionShape2D.new()
	col.name = "Col"
	col.shape = RectangleShape2D.new()
	body.add_child(col)
	root.add_child(body)

static func _attach(root: Node2D, k: String) -> void:
	# allowed to stand inside the cold box (VesselMoveManager / cold-box extend rules)
	root.add_to_group("cold_box_ok")
	var art := HopStorageArt.new()
	art.name = "HopArt"
	art.kind = k
	art.set_meta("fixture_art", true)
	root.add_child(art)
	root.move_child(art, 0)
	# the old flat placeholder rect + its legend stay hidden
	var vis := root.get_node_or_null("Visual") as CanvasItem
	if vis:
		vis.visible = false
		vis.set_meta("keep_hidden", true)

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_meta = _read_json(DIR + ("hop_shelf_meta.json" if kind == "shelf" else "hop_scale_meta.json"))
	var par := get_parent()
	if par and par.has_signal("facing_changed"):
		par.facing_changed.connect(func(_f): refresh())
	var tvw = get_node_or_null("/root/TaproomView")
	if tvw:
		tvw.view_swapped.connect(func(_t): refresh(); _upright())
		tvw.angle_changed.connect(func(_a): _upright())
	if kind == "shelf":
		var inv := get_node_or_null("/root/IngredientInventory")
		if inv and inv.has_signal("inventory_changed"):
			inv.inventory_changed.connect(refresh)
		# Safety net: some code edits hop amounts directly without emitting the signal.
		# refresh() only redraws when the boxes / tag actually change, so this is cheap.
		var t := Timer.new()
		t.wait_time = 1.0
		t.autostart = true
		t.timeout.connect(refresh)
		add_child(t)
	refresh()

## Hop stock levels for the shelf tag: under one full box (44 lb) reads as LOW.
const LOW_LB := 44.0
var _lbs := 0.0

func stock_state() -> String:
	if _lbs <= 0.01:
		return "out"
	return "low" if _lbs < LOW_LB else "ok"

## The render to show = how the fixture faces ON SCREEN. The walk-in stays in the
## turned taproom view (user 12-08), where world east reads as up.
func _facing() -> String:
	var f = get_parent().get("facing") if get_parent() else null
	var fc: String = str(f) if f != null else "south"
	var tv = get_node_or_null("/root/TaproomView")
	if tv and tv.has_method("facing_on_screen") and get_parent() is Node2D:
		fc = tv.facing_on_screen(fc, get_parent() as Node2D)
	return fc

## Stand upright on screen (turns with the camera about the fixture's floor centre).
func _upright() -> void:
	var tv = get_node_or_null("/root/TaproomView")
	var want: float = 0.0
	if tv and bool(tv.get("turned")) and get_parent() is Node2D:
		want = float(tv.angle) - (get_parent() as Node2D).global_rotation
	if absf(rotation - want) > 0.001:
		rotation = want

## Total hop stock → [boxes on the shelf, bags in the open top box].
static func stock_layout(total_oz: float) -> Vector2i:
	if total_oz <= 0.01:
		return Vector2i(0, 0)
	var bags := ceili(total_oz / OZ_PER_BAG)
	var boxes := mini(BOXES_MAX, ceili(float(bags) / BAGS_PER_BOX))
	var top := clampi(bags - BAGS_PER_BOX * (boxes - 1), 1, BAGS_PER_BOX)
	return Vector2i(boxes, top)

func total_hop_oz() -> float:
	var inv := get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var tot := 0.0
	for group in HopDatabase.hops_grouped_by_season():
		for hop in group["hops"]:
			if hop.inventory_var == "":
				continue
			var oz = inv.get(hop.inventory_var)
			if oz != null and float(oz) > 0.0:
				tot += float(oz)
	return tot

func refresh() -> void:
	var fc := _facing()
	_upright()
	var key: String
	if kind == "shelf":
		var oz := total_hop_oz()
		var lbs := snappedf(oz / 16.0, 0.1)
		if not is_equal_approx(lbs, _lbs):
			_lbs = lbs
			queue_redraw()          # the stock tag changes even when the boxes don't
		var s := stock_layout(oz)
		key = "hop_shelf_%s_0" % fc if s.x == 0 else "hop_shelf_%s_%d_%d" % [fc, s.x, s.y]
	else:
		key = "hop_scale_%s" % fc
	if key == _key:
		return
	_key = key
	var p := DIR + key + ".png"
	_tex = load(p) if ResourceLoader.exists(p) else null
	var v: Dictionary = _meta.get("views", {}).get(fc, {})
	var an: Array = v.get("anchor", [0, 0])
	var w := float(v.get("w", 0)); var h := float(v.get("h", 0))
	_rect = Rect2(Vector2(-float(an[0]), -float(an[1])) * SPRITE_SCALE, Vector2(w, h) * SPRITE_SCALE)
	queue_redraw()

func _draw() -> void:
	if _tex:
		draw_texture_rect(_tex, _rect, false)
	if kind == "shelf":
		_draw_stock_tag()

## Small tag above the shelf: total hop stock, amber when LOW, red when OUT.
func _draw_stock_tag() -> void:
	var st := stock_state()
	var txt: String
	var col: Color
	match st:
		"out":
			txt = "OUT OF HOPS"; col = Color(1.0, 0.42, 0.38)
		"low":
			txt = "HOPS LOW · %s lb" % _fmt_lb(_lbs); col = Color(1.0, 0.72, 0.30)
		_:
			txt = "Hops: %s lb" % _fmt_lb(_lbs); col = Color(0.70, 0.95, 0.65)
	var font := ThemeDB.fallback_font
	var fs := 7
	var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var top := _rect.position.y if _rect.size.y > 0 else -60.0
	var at := Vector2(-ts.x * 0.5, top - 3.0)
	draw_rect(Rect2(at.x - 3, at.y - ts.y + 1, ts.x + 6, ts.y + 2), Color(0.05, 0.06, 0.08, 0.80))
	if st != "ok":
		draw_rect(Rect2(at.x - 3, at.y - ts.y + 1, ts.x + 6, ts.y + 2), col, false, 1.0)
	draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

static func _fmt_lb(lb: float) -> String:
	return ("%d" % int(round(lb))) if lb >= 10.0 else ("%.1f" % lb)

## For tools/tests.
func current_key() -> String:
	return _key

static func _read_json(p: String) -> Dictionary:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}
