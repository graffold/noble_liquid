# supply_rack.gd — the rack where boxes of crowns, lids and labels wait for the lines the player laid
# out (LineStock fetches from it). Bought by the box, here or in the line's set-up, and there at once.
# Auto-order buys the next box as soon as one of them runs low.
#   FixtureMover.supplies = {crowns, lids, labels: boxes, auto: [names], left: what came off a line
#   that was taken apart, set_out: the first rack has been put down}
# The racks themselves are CellarGear pieces ("supply_rack"): more of them hold more boxes.
# Art: tools/blender/build_supply_rack.py. The screen: supply_rack_menu.gd.
class_name SupplyRack
extends Area2D

const KINDS := {
	"crowns": {"name": "Crowns", "price": 215, "pic": "crowns", "what": "10,000 to a box, for bottles"},
	"lids": {"name": "Lids", "price": 360, "pic": "lids", "what": "6,864 to a box, for cans"},
	"labels": {"name": "Labels", "price": 240, "pic": "labels", "what": "4 rolls to a box, cut to fit your labeler"},
}
const PIECE := "supply_rack"
const HOLDS := 6               # boxes on one rack
const START := 2               # of each, to begin with
const LOW := 1                 # this many boxes left shows red, and auto-order buys another
const DIR := "res://assets/brewery/supply_rack/"
const ROW := 3
const ACROSS := 54.7           # px per metre, as MaltStorageArt
const UP := 35.0

static var _pics := {}
var _drawn := ""

# ── What's on it ──────────────────────────────────────────────────

static func _root(n: String) -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node(n)

static func stock() -> Dictionary:
	var fm := _root("FixtureMover")
	if not fm.supplies.has("left"):
		fm.supplies.merge({"crowns": START, "lids": START, "labels": START, "auto": [], "left": {}, "set_out": false})
	return fm.supplies

static func boxes(kind: String) -> int:
	return int(stock()[kind])

static func racks() -> int:
	return _root("FixtureMover").gear.filter(func(g: Array) -> bool: return str(g[0]) == PIECE).size()

static func room() -> int:
	var n := racks() * HOLDS
	for k: String in KINDS:
		n -= boxes(k)
	return maxi(n, 0)

static func is_low(kind: String) -> bool:
	return boxes(kind) <= LOW

static func is_auto(kind: String) -> bool:
	return kind in stock()["auto"]

## Buy a box. Why it couldn't be done, or "".
static func order(kind: String) -> String:
	if racks() == 0:
		return "There's no supply rack to put it on. Build Mode has them under Place Gear."
	if room() == 0:
		return "The rack is full. Build Mode has more racks under Place Gear."
	if not _root("EconomyManager").spend_money(KINDS[kind]["price"]):
		return "You can't afford that yet."
	stock()[kind] = boxes(kind) + 1
	return ""

static func toggle_auto(kind: String) -> void:
	if is_auto(kind):
		stock()["auto"].erase(kind)
	else:
		stock()["auto"].append(kind)
		_top_up(kind)

static func _top_up(kind: String) -> void:
	while is_auto(kind) and is_low(kind) and order(kind) == "":
		pass

## Is there a box to fetch?
static func has(kind: String) -> bool:
	if boxes(kind) == 0:
		_top_up(kind)
	return boxes(kind) > 0

static func take(kind: String) -> bool:
	if not has(kind):
		return false
	stock()[kind] = boxes(kind) - 1
	_top_up(kind)
	return true

# ── The lines that use it ─────────────────────────────────────────

static func kind_of(s: LineSim, what: String) -> String:
	return LineStock.cap_name(s) if what == "caps" else "labels"

## Line `s` starts work: it fetches from here, and a new one begins with a box of each, or with
## what was left over when the last one was taken apart.
static func supply(s: LineSim) -> void:
	s.has_supply = func(what: String) -> bool: return has(kind_of(s, what))
	s.take_supply = func(what: String) -> bool: return take(kind_of(s, what))
	var st := LineStock.state(s)
	if st.get("bought", false):
		return
	st["bought"] = true
	var left: Dictionary = stock()["left"]
	var full := int(s.kind("labeler").get("roll", 0))
	if left.has(LineStock.cap_name(s)):
		var was: Dictionary = left[LineStock.cap_name(s)]
		left.erase(LineStock.cap_name(s))
		st.merge(was["stock"], true)
		s.live["roll"] = mini(int(was["roll"]), full)
		return
	var caps := take(LineStock.cap_name(s))
	st["caps"] = LineStock.HOPPER[s.is_bottle] if caps else 0
	st["box"] = LineStock.BOX[s.is_bottle] - int(st["caps"]) if caps else 0
	var labels := take("labels")
	st["rolls"] = LineStock.ROLLS - 1 if labels else 0
	s.live["roll"] = full if labels else 0

## Line `s` was taken apart.
static func put_by(s: LineSim) -> void:
	LineStock.take_off(s)
	stock()["left"][LineStock.cap_name(s)] = {"stock": LineStock.state(s).duplicate(), "roll": s.live["roll"]}

# ── On the floor ──────────────────────────────────────────────────

## The first rack, put down once near the pallets of empties (main_scene).
static func ensure(main: Node) -> void:
	if stock()["set_out"]:
		return
	var tree := main.get_tree()
	await tree.physics_frame                  # so it sees what stands there
	await tree.physics_frame
	if not is_instance_valid(main) or main != tree.current_scene or stock()["set_out"]:
		return
	var store := main.get_node_or_null("World/Brewery/KegsStorage") as Node2D
	if store == null:
		return
	stock()["set_out"] = true
	var from: Vector2 = store.global_position
	for d: Vector2 in SPOTS:
		if CellarGear.blocked(tree, PIECE, from + d, false) == "":
			CellarGear.put(tree, PIECE, from + d, false)
			return
	push_warning("[SupplyRack] no room for the first rack")

const SPOTS := [Vector2(-190, 20), Vector2(-240, 20), Vector2(-290, 20), Vector2(-190, 70), Vector2(-240, 70), Vector2(-340, 20), Vector2(190, 20), Vector2(240, 20)]

static func add_to(g: CellarGear, foot: Rect2) -> void:
	var r := SupplyRack.new()
	r.name = "Supplies"
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = foot.size + Vector2(50, 50)
	r.add_child(shape)
	g.add_child(r)

func _ready() -> void:
	add_to_group("supply_racks")
	body_entered.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").register(self, get_parent(), "Supply rack"))
	body_exited.connect(func(b: Node2D) -> void:
		if b is CharacterBody2D:
			get_node("/root/VesselInteractionManager").unregister(self))

func interact_from_manager() -> void:
	SupplyRackMenu.open(get_tree())

func _process(_dt: float) -> void:
	var now := "%s%d" % [_mine(), _first()]
	if now != _drawn:
		_drawn = now
		queue_redraw()

## The boxes standing on this rack, when there are several.
func _mine() -> Array:
	var all := []
	for k: String in KINDS:
		for i in boxes(k):
			all.append(k)
	var at := get_tree().get_nodes_in_group("supply_racks").find(self) * HOLDS
	return all.slice(at, at + HOLDS)

func _first() -> int:
	return get_tree().get_nodes_in_group("supply_racks").find(self)

static func pic(n: String) -> Texture2D:
	if not _pics.has(n):
		_pics[n] = load(DIR + n + ".png")
	return _pics[n]

func _put(n: String, at: Vector2) -> void:
	var size := pic(n).get_size() * 0.5
	draw_texture_rect(pic(n), Rect2(at - size * 0.5, size), false)

func _draw() -> void:
	var mine := _mine()
	for shelf in 2:
		_put("shelf_%d" % shelf, Vector2.ZERO)
		for i in ROW:
			var n := (1 - shelf) * ROW + i                # the top shelf first: it's easier to see
			if n < mine.size():
				_put("box_" + str(mine[n]), Vector2((i - 1) * 0.45 * ACROSS, -(0.10 + shelf * 0.48) * UP))
	if _first() != 0:
		return
	var low := KINDS.keys().filter(is_low)
	if low.is_empty():
		return
	var text := "LOW: " + ", ".join(low)
	var f := ThemeDB.fallback_font
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0
	draw_style_box(_tag(), Rect2(-w * 0.5, -62, w, 17))
	draw_string(f, Vector2(-w * 0.5 + 6.0, -49.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)

const RED := Color("d8402f")

static func _tag() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = RED
	s.set_corner_radius_all(5)
	return s
