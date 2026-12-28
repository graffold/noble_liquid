# beer_rack.gd — a steel barrel rack on the brewery floor: two 53-gal barrels of stout (user 12-28:
# "both cave or racks inside brewery"). Clean oak only: sours stay in the Sour Warehouse.
#
# The barrels and the rack's spot live in CaveCellarState (beer_racks / brew_racks), so they age
# while you're somewhere else, by the same rules as the cave (BeerBarrels). In here the spot is:
#   • the middle of the floor is steady: little wood
#   • an outer wall, or the door to outside, swings with the weather: more wood
#   • the door and the sunny south and west walls are dry: too much air gets in
extends StaticBody2D
class_name BeerRack

const SLOTS := 2
const PRICE := 700.0
const FLOOR_SIZE := Vector2(110, 60)
const ART_PX_PER_M := 54.68
const INDOOR := 0.12
const WALL := 0.2
const WALL_REACH := 250.0
const DOOR := 0.45
const DOOR_REACH := 500.0
const DRY_NEAR := 0.5           # this close (0-1) to the door or a sunny wall is dry

var rack_id := 1
var _label: Label

static func _cc():
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("CaveCellarState")

static func catalog() -> Array:
	return [{"type": "beer_rack", "label": "Barrel Rack (2 barrels)", "price": PRICE, "available": true,
		"description": "For Barrel-Aged Stout. Comes with two empty 53-gal barrels. Near an outer wall the beer takes more wood than in the middle of the floor."}]

## A new rack at `pos`, with its two empty barrels.
static func buy(parent: Node, pos: Vector2) -> BeerRack:
	var cc = _cc()
	var id := 1
	while cc.brew_racks.has(str(id)):
		id += 1
	cc.brew_racks[str(id)] = {"x": pos.x, "y": pos.y, "exposure": INDOOR, "humidity": "normal"}
	var ci = cc.get_node_or_null("/root/CraftingInventory")
	if ci:
		ci.add(str(CaveAging.SIZES[BeerBarrels.SIZE].item), SLOTS)
	return _spawn(parent, id)

static func _spawn(parent: Node, id: int) -> BeerRack:
	var r := BeerRack.new()
	r.rack_id = id
	r.name = "BeerRack%d" % id
	r.position = Vector2(float(_cc().brew_racks[str(id)].x), float(_cc().brew_racks[str(id)].y))
	parent.add_child(r)
	return r

## Put every rack the player owns on the floor (after a load). One already there takes its saved place.
static func restore(tree: SceneTree, parent: Node) -> void:
	var cc = _cc()
	if cc == null:
		return
	var there := {}
	for r in tree.get_nodes_in_group("beer_racks"):
		if cc.brew_racks.has(str(r.rack_id)):
			there[str(r.rack_id)] = true
			r.position = Vector2(float(cc.brew_racks[str(r.rack_id)].x), float(cc.brew_racks[str(r.rack_id)].y))
		else:
			r.queue_free()
	for id in cc.brew_racks:
		if not there.has(str(id)):
			_spawn(parent, int(str(id)))

func _ready() -> void:
	add_to_group("beer_racks")
	add_to_group("movable_fixtures")
	var art := BarrelArt._stack_tex("rack_base") if BarrelArt.has_stack_art() else null
	var visual := ColorRect.new()      # the placement ghost and floor checks measure this one
	visual.name = "Visual"
	visual.position = -FLOOR_SIZE / 2.0
	visual.size = FLOOR_SIZE
	visual.color = Color(0.45, 0.3, 0.16, 0.0 if art else 1.0)
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(visual)
	if art:
		var k := BarrelArt._stack_k(ART_PX_PER_M)
		var m: Dictionary = BarrelArt.stack_meta()["rack"]
		var spr := Sprite2D.new()
		spr.name = "Art"
		spr.texture = art
		spr.centered = false
		spr.scale = Vector2(k, k)
		spr.position = -Vector2(m.anchor[0], m.anchor[1]) * k
		add_child(spr)
	var col := CollisionShape2D.new()
	col.name = "Col"
	var sh := RectangleShape2D.new()
	sh.size = FLOOR_SIZE
	col.shape = sh
	add_child(col)
	_label = Label.new()
	_label.name = "Label"
	_label.position = Vector2(-70, FLOOR_SIZE.y / 2.0 + 2)
	_label.size = Vector2(140, 16)
	_label.add_theme_font_size_override("font_size", 11)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)
	_reach()
	var cc = _cc()
	if cc:
		cc.changed.connect(_refresh_label)
	var vmm = get_node_or_null("/root/VesselMoveManager")
	if vmm:
		vmm.vessel_moved.connect(_on_moved)
	_refresh_label()

func get_display_name() -> String:
	return "Barrel Rack %d" % rack_id

func cell(slot: int) -> Vector3i:
	return CaveAging.brewery_cell(rack_id, slot)

func _barrel(slot: int) -> Dictionary:
	var r: Array = _cc().beer_racks.get(CaveAging.key(cell(slot)), [])
	return {} if r.is_empty() else r[0]

func _refresh_label() -> void:
	var n := range(SLOTS).filter(func(s): return not _barrel(s).is_empty()).size()
	_label.text = "Barrel Rack: %s" % ("empty" if n == 0 else "%d of %d full" % [n, SLOTS])

# ── The spot ─────────────────────────────────────────────────────────────────

func _on_moved(vessel: Node2D) -> void:
	if vessel == self:
		settle_spot()

## The rack stands somewhere new: the barrels keep what the old spot gave them.
func settle_spot() -> void:
	var cc = _cc()
	for s in SLOTS:
		BeerBarrels.settle(cc, cell(s))
	cc.brew_racks[str(rack_id)] = {"x": position.x, "y": position.y}.merged(spot())

## { exposure, humidity } where it stands now.
func spot() -> Dictionary:
	var world := get_tree().current_scene.get_node_or_null("World") if get_tree().current_scene else null
	if world == null:
		return {"exposure": INDOOR, "humidity": "normal"}
	var p := global_position
	var door := 0.0
	var dn := world.get_node_or_null("DoorToOutside") as Node2D
	if dn:
		door = 1.0 - clampf(p.distance_to(dn.global_position) / DOOR_REACH, 0.0, 1.0)
	var wall := 0.0
	var sun := 0.0
	for w in [["WallLeft", "x", true], ["WallRight", "x", false], ["WallTop", "y", false], ["WallBotL", "y", true]]:
		var n := world.get_node_or_null(w[0]) as Node2D
		if n:
			var d := absf(p.x - n.global_position.x if w[1] == "x" else p.y - n.global_position.y)
			var near := 1.0 - clampf(d / WALL_REACH, 0.0, 1.0)
			wall = maxf(wall, near)
			if w[2]:
				sun = maxf(sun, near)
	return {"exposure": INDOOR + WALL * wall + DOOR * door, "humidity": "dry" if maxf(door, sun) > DRY_NEAR else "normal"}

func _spot_line() -> String:
	var st: Dictionary = _cc().brew_racks[str(rack_id)]
	var ex := float(st.exposure)
	var air := "very steady air, so it takes little wood" if ex < 0.18 else ("the air moves a little" if ex < 0.27 else "the air moves a lot, so it takes wood faster")
	return "This spot: %s%s." % [air, ". It's dry here, and that lets air into the barrel" if str(st.humidity) == "dry" else ""]

# ── Menu ─────────────────────────────────────────────────────────────────────

func _reach() -> void:
	var area := Area2D.new()
	area.name = "InteractArea"
	area.input_pickable = true
	area.collision_layer = 0
	area.collision_mask = 1
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = FLOOR_SIZE + Vector2(60, 70)
	col.shape = sh
	area.add_child(col)
	add_child(area)
	area.body_entered.connect(func(b):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if b is CharacterBody2D and vim:
			vim.register(self, self, get_display_name()))
	area.body_exited.connect(func(b):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if b is CharacterBody2D and vim:
			vim.unregister(self))
	area.input_event.connect(func(_vp, event, _i):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			interact_from_manager())

func interact_from_manager() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if (ms and ms.is_open()) or get_tree().current_scene.has_node("BeerRackMenu"):
		return
	open_menu()

func open_menu(said: String = "") -> void:
	var cc = _cc()
	var layer := CanvasLayer.new()
	layer.name = "BeerRackMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	get_tree().current_scene.add_child(layer)
	var chrome: Dictionary = TankMenuLayout.build(layer, get_display_name(), _spot_line() + ("\n" + said if said != "" else ""), 400.0)
	var body: VBoxContainer = chrome["body"]
	for s in SLOTS:
		var b := _barrel(s)
		if b.is_empty():
			continue
		var c := cell(s)
		var lbl := Label.new()
		lbl.text = BeerBarrels.line(BeerBarrels.now(cc, b, c))
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 13)
		body.add_child(lbl)
		_btn(body, layer, "Sample it", func():
			cc._spend(5.0)
			return "The stout: %s." % BeerBarrels.taste(BeerBarrels.now(cc, b, c)))
		_btn(body, layer, "Take it down", func():
			BeerBarrels.take_down(cc, c)
			return "It's waiting. Pour it into an empty bright tank, or rack it somewhere else.")
	var free := range(SLOTS).filter(func(s): return _barrel(s).is_empty())
	for w in BeerBarrels.waiting_rows(cc):
		if not free.is_empty():
			_btn(body, layer, w.text, func():
				BeerBarrels.rack_it(cc, cell(free[0]), w.i)
				return "Racked. Come back in a few months.")
	if cc.beer_waiting.is_empty() and free.size() == SLOTS:
		var tip := Label.new()
		tip.text = "Empty. Brew a Barrel-Aged Stout, then choose Fill Barrels on its fermenter once it's done fermenting."
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(tip)
	var move := Button.new()
	move.text = "Move Rack"
	move.custom_minimum_size = Vector2(0, 38)
	move.pressed.connect(func():
		_close(layer)
		get_node("/root/VesselMoveManager").start_move(self))
	body.add_child(move)
	chrome["close_btn"].pressed.connect(_close.bind(layer))

## A button that does something, then shows the menu again with what happened.
func _btn(body: VBoxContainer, layer: CanvasLayer, text: String, what: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 38)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.pressed.connect(func():
		var said: String = what.call()
		_close(layer)
		open_menu(said))
	body.add_child(b)

func _close(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.name = "Closing"
	layer.queue_free()
