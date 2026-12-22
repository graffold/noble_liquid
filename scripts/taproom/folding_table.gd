# folding_table.gd — the folding sales table for bottle releases.
#
# A movable, turnable fixture ("FoldingTable" in FixtureMover). The player stands it
# in FRONT of a pallet of full cases: the pallet goes behind, customers line up on
# the front side. It holds the release's price, per-person limit and can pack size
# (saved inside TaproomEventsState.bottle_release), and opens the sales menu.
# ReleaseDay does the actual selling.
extends RotatableFixture
class_name FoldingTable

const CASE_VARS := ["can_cases_full", "bottle_cases_full", "bottle750_cases_full"]
const TABLE_NS := Vector2(104, 30)
const TOP_H := 24.0
## Pallet edge → table edge: room for the player to stand between them.
const PALLET_REACH := 90.0
const LIMIT_MAX := 12
const DEFAULT_LIMIT := 4
## What a decent (60-point) beer fetches per unit.
const FAIR := {"bottle": 7.0, "bottle750": 20.0, "pack4": 15.0, "pack6": 20.0}

var sold_beer := ""       # recipe on sale (kept after its pallet empties)
var sold_cargo := ""
var _beer: Dictionary = {}
var _art: Node2D = null
var _card: Label = null
var _menu: CanvasLayer = null
var _look := ""
var queue: ReleaseLine = null      # where people stand (a sibling, in world space)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # its menu pauses the game (MenuStack)
	add_to_group("folding_table")
	add_to_group("movable_fixtures")
	footprint_ns = TABLE_NS
	solid_path = "Solid"
	_build_nodes()
	apply_facing()
	facing_changed.connect(func(_f): _rebuild_art())
	var tv := get_node_or_null("/root/TaproomView")
	if tv:
		tv.view_swapped.connect(func(_t): _rebuild_art())
	queue = ReleaseLine.new()
	queue.table = self
	get_parent().add_child.call_deferred(queue)
	var vmm := get_node_or_null("/root/VesselMoveManager")
	if vmm:
		vmm.vessel_moved.connect(_on_vessel_moved)
	_rebuild_art()

func _on_vessel_moved(n: Node2D) -> void:
	if n == self:
		queue.on_table_moved()

func _build_nodes() -> void:
	var vis := ColorRect.new()
	vis.name = "Visual"
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vis)
	var solid := StaticBody2D.new()
	solid.name = "Solid"
	var col := CollisionShape2D.new()
	col.name = "Col"
	solid.add_child(col)
	add_child(solid)
	# Walk-up zone all the way round — you sell from behind, set up from anywhere.
	var a := Area2D.new()
	a.name = "InteractArea"
	var ac := CollisionShape2D.new()
	var r := RectangleShape2D.new()
	r.size = Vector2.ONE * (TABLE_NS.x + 70.0)
	ac.shape = r
	a.add_child(ac)
	add_child(a)
	a.body_entered.connect(_on_body.bind(true))
	a.body_exited.connect(_on_body.bind(false))

func _on_body(body: Node2D, entered: bool) -> void:
	if not body.is_in_group("player"):
		return
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim == null:
		return
	if entered:
		vim.register(self, self, "Folding table")
	else:
		vim.unregister(self)

# ── Is it needed? ────────────────────────────────────────────────────────────

## Put the table in the brewery while a release is booked (main_scene calls this on
## load and whenever events change); fold it away afterwards.
static func ensure(main: Node) -> FoldingTable:
	var parent := main.get_node_or_null("World/Brewery")
	if parent == null:
		parent = main.get_node_or_null("World")
	if parent == null:
		return null
	var have := parent.get_node_or_null("FoldingTable") as FoldingTable
	var tes = main.get_node_or_null("/root/TaproomEventsState")
	if tes == null or tes.bottle_release.is_empty():
		if have != null:
			have.name = "FoldingTable_away"
			have.queue_free()
		return null
	if have != null:
		return have
	var t := FoldingTable.new()
	t.name = "FoldingTable"
	parent.add_child(t)
	t.global_position = _default_spot(main)
	return t

## First clear stretch of floor near the front door.
static func _default_spot(main: Node) -> Vector2:
	var door := main.get_node_or_null("World/DoorToOutside") as Node2D
	var d: Vector2 = door.global_position if door else Vector2(1000, 1204)
	var taken := ReleaseLine.obstacles(main.get_tree(), main.get_node_or_null("World/Brewery/FoldingTable"))
	for dy in [-150.0, -230.0, -310.0, -390.0]:
		for dx in [-150.0, 150.0, -280.0, 280.0, -410.0]:
			var p := d + Vector2(dx, dy)
			var r := Rect2(p - TABLE_NS * 0.5, TABLE_NS).grow(12.0)
			if not taken.any(func(o): return r.intersects(o)):
				return p
	return d + Vector2(-150, -150)

func move_block_reason() -> String:
	var rd := _release()
	return "People are lining up — end the release before moving the table." if rd != null and rd.selling else ""

# ── Pallets ──────────────────────────────────────────────────────────────────

static func beer_of(p) -> Dictionary:
	if p != null and is_instance_valid(p) and p.has_meta("packaged_beer_data"):
		return p.get_meta("packaged_beer_data")
	return {}

## Full cases, on the floor, ready to drink.
static func is_sellable(p) -> bool:
	return p is Pallet and is_instance_valid(p) and not p.is_queued_for_deletion() \
			and CASE_VARS.has(p.cargo_var) and p.cargo_qty > 0 and not p.is_conditioning()

func in_reach(p) -> bool:
	if p == null or not is_instance_valid(p) or bool(p.is_being_moved):
		return false
	return _pallet_gap(p) <= PALLET_REACH

## Gap between the table's and the pallet's footprints (INF when it's out FRONT,
## where the customers stand).
func _pallet_gap(p: Node2D) -> float:
	if (p.global_position - global_position).dot(front_vec()) > 0.0:
		return INF
	var ph := Vector2(p._pw(), p._pd()) * 0.5
	if absf(sin(p.global_rotation)) > 0.5:
		ph = Vector2(ph.y, ph.x)
	var d := (p.global_position - global_position).abs() - ph - footprint() * 0.5
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length()

## Nearest pallet of full cases behind the table (top one of a stack). With `beer`
## set, only that beer in that package.
func find_pallet(beer: String = "", cargo: String = ""):
	var best = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("pallets"):
		if not is_sellable(p) or not in_reach(p) or p.top_of_stack() != p:
			continue
		if beer != "" and (str(beer_of(p).get("recipe_name", "")) != beer or p.cargo_var != cargo):
			continue
		var d := _pallet_gap(p)
		if d < best_d:
			best_d = d
			best = p
	return best

## Remember what's on sale (null = keep the last one: its pallet just emptied).
func note_selling(p) -> void:
	if p != null:
		_beer = beer_of(p).duplicate()
		sold_beer = str(_beer.get("recipe_name", ""))
		sold_cargo = str(p.cargo_var)
	_refresh_look()

# ── Price, limit, pack size ──────────────────────────────────────────────────

func _release() -> ReleaseDay:
	return get_tree().get_first_node_in_group("release_day") as ReleaseDay if is_inside_tree() else null

func _state() -> Dictionary:
	var tes = get_node_or_null("/root/TaproomEventsState")
	return tes.bottle_release if tes else {}

func pack() -> int:
	return 6 if int(_state().get("pack", 4)) == 6 else 4

func _unit_key() -> String:
	match sold_cargo:
		"can_cases_full": return "pack%d" % pack()
		"bottle750_cases_full": return "bottle750"
	return "bottle"

func units_per_case() -> int:
	return 24 / pack() if sold_cargo == "can_cases_full" else 12

func unit_name(n: int = 1) -> String:
	var s := "%d-pack" % pack() if sold_cargo == "can_cases_full" else "bottle"
	return s if n == 1 else s + "s"

## What people think the beer is worth — quality moves it 70% … 150%.
func fair_price() -> float:
	var q: float = clampf(float(_beer.get("total_score", 60.0)) / 100.0, 0.0, 1.0)
	return float(FAIR[_unit_key()]) * lerpf(0.55, 1.3, q)

func price() -> int:
	var p := int(_state().get("price", 0))
	return p if p > 0 else maxi(1, roundi(fair_price()))

func limit() -> int:
	return clampi(int(_state().get("limit", DEFAULT_LIMIT)), 1, LIMIT_MAX)

func set_price(p: int) -> void:
	_state()["price"] = clampi(p, 1, 200)
	_refresh_look()

func set_limit(n: int) -> void:
	_state()["limit"] = clampi(n, 1, LIMIT_MAX)
	_refresh_look()

## Switching pack size re-prices to the new pack's fair price.
func toggle_pack() -> void:
	_state()["pack"] = 4 if pack() == 6 else 6
	_state()["price"] = 0
	_refresh_look()

# ── E at the table ───────────────────────────────────────────────────────────

## VesselInteractionManager: while someone's waiting to pay, E here sells — even
## with the case pallet right behind you.
func claims_interact() -> bool:
	var rd := _release()
	return rd != null and rd.can_serve()

func interact_from_manager() -> void:
	var rd := _release()
	if rd != null and rd.can_serve():
		rd.serve_next()
		return
	open_menu()

func open_menu() -> void:
	if _menu != null:
		return
	var rd := _release()
	if rd == null or not rd.selling:
		note_selling(find_pallet())
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_menu = CanvasLayer.new()
	_menu.name = "ReleaseTableMenu"
	_menu.layer = 95
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(bg)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(380, 0)
	_menu.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	get_tree().current_scene.add_child(_menu)
	_fill_menu(box, rd)

func _fill_menu(box: VBoxContainer, rd: ReleaseDay) -> void:
	_text(box, "🍾 Bottle release table", 18)
	var selling := rd != null and rd.selling
	var p = rd.pallet if selling and FoldingTable.is_sellable(rd.pallet) else find_pallet()
	if p == null and not selling:
		_text(box, "No beer here yet. Park a pallet of full cases right behind the table.", 13)
	elif p == null:
		_text(box, "%s — this pallet is empty. Bring the next one!" % sold_beer, 13)
	else:
		_text(box, "%s — %d cases on the pallet" % [sold_beer if sold_beer != "" else "Beer", p.cargo_qty], 13)
		if not ReleaseDay.style_matches(str(_state().get("style", "")), beer_of(p)):
			_text(box, "You promised people %s — fewer will come for this." % str(_state().get("style", "")).replace("_", " "), 12)
	var first: Button = null
	if sold_cargo != "":
		_stepper(box, func(): return "Price: $%d per %s" % [price(), unit_name()],
				func(d): set_price(price() + d))
		_text(box, "People think it's worth about $%.0f" % fair_price(), 12)
		_stepper(box, func(): return "Limit: %d per person" % limit(), func(d): set_limit(limit() + d))
		if sold_cargo == "can_cases_full" and not selling and int(_state().get("loose", 0)) == 0:
			_button(box, "Sell as %d-packs instead" % (4 if pack() == 6 else 6), func():
				toggle_pack()
				close_menu()
				open_menu())
	if selling:
		first = _button(box, "End the release", func():
			close_menu()
			rd.close_sales())
	else:
		var why: String = rd.open_block_reason() if rd != null else _not_yet_reason()
		first = _button(box, "Start selling", func():
			close_menu()
			var no := rd.open_sales()
			_toast(no if no != "" else "The table is open! Stand by it and press E to sell to each person."))
		first.disabled = why != ""
		if why != "":
			_text(box, why, 12)
		queue.rebuild()
		var fits := "Room for %d people in line indoors." % queue.capacity()
		if not queue.has_belts():
			fits += " Belts let you fit more."
		elif queue.blocked:
			fits = "The belts block the way in from the door."
		_text(box, fits, 12)
		_button(box, "Change the line" if queue.has_belts() else "Set up the line", func():
			close_menu()
			queue.start_editing())
		if queue.has_belts():
			_button(box, "Put the belts away", func():
				queue.clear_belts()
				close_menu()
				open_menu())
		_button(box, "Test walk", func():
			close_menu()
			test_walk())
		_button(box, "Move table", func():
			close_menu()
			var vmm = get_node_or_null("/root/VesselMoveManager")
			if vmm:
				vmm.start_move(self, vmm.ROOM_BOUNDS))
	var close := _button(box, "Close", close_menu)
	(close if first == null or first.disabled or selling else first).grab_focus()

## Send one friend through the line, door to table, so the player sees the route.
func test_walk() -> void:
	if get_tree().get_first_node_in_group("release_test_walk") != null:
		return
	queue.rebuild()
	var g: Node2D = load("res://scenes/taproom/customer_base.tscn").instantiate()
	g.set_script(load("res://scripts/taproom/release_guest.gd"))
	g.setup(CustomerBase.CustomerType.REGULAR, 0)
	g.add_to_group("release_test_walk")
	get_parent().add_child(g)
	g.join_line(queue, 0.0)
	g.say("Test walk!")
	var secs := queue.total() / ReleaseGuest.LINE_SPEED
	while is_instance_valid(g) and not g.at_spot():
		await get_tree().process_frame
	if is_instance_valid(g) and is_instance_valid(queue):
		g.go_home("Looks good!" if not queue.blocked else "I had to climb over a belt!")
		_toast("Test walk: %d seconds from the door with nobody waiting. %d people fit in line." % [roundi(secs), queue.capacity()])

func _not_yet_reason() -> String:
	var tes = get_node_or_null("/root/TaproomEventsState")
	if tes == null or tes.bottle_release_today() == "":
		return "Release day isn't here yet — you can set up early."
	return "Open the taproom to start selling."

func close_menu() -> void:
	if _menu == null:
		return
	_menu.queue_free()
	_menu = null
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()

func _input(event: InputEvent) -> void:
	if _menu != null and event.is_action_pressed("ui_cancel"):
		close_menu()
		get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	close_menu()
	if queue != null and is_instance_valid(queue):
		queue.queue_free()
	var vim = get_node_or_null("/root/VesselInteractionManager")
	if vim:
		vim.unregister(self)

func _text(box: Node, t: String, size: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return l

func _button(box: Node, t: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 38)
	b.pressed.connect(act)
	box.add_child(b)
	return b

func _stepper(box: Node, label: Callable, change: Callable) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var l := Label.new()
	l.text = label.call()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for d in [-1, 1]:
		var b := Button.new()
		b.text = "−" if d < 0 else "+"
		b.custom_minimum_size = Vector2(44, 36)
		b.pressed.connect(func():
			change.call(d)
			l.text = label.call())
		row.add_child(b)
		if d < 0:
			row.add_child(l)

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 4.0)

# ── Art (plain shapes, so the move ghost can copy it) ────────────────────────

func _refresh_look() -> void:
	var now := "%s|%s|%d|%d" % [sold_beer, _unit_key(), price(), limit()]
	if now != _look:
		_look = now
		_rebuild_art()

func _process(_d: float) -> void:
	if _art == null:
		return
	var tv := get_node_or_null("/root/TaproomView")
	var up: float = float(tv.angle) if tv else 0.0
	_art.rotation = up - global_rotation
	# Someone behind the table (up-screen) is hidden by it; someone in front isn't.
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	if pl != null:
		var behind: bool = (pl.global_position - global_position).rotated(-up).y < 0.0
		_art.z_index = pl.z_index + 1 if behind else 0

func _rebuild_art() -> void:
	if _art != null:
		remove_child(_art)
		_art.queue_free()
	_art = Node2D.new()
	_art.name = "Art"
	add_child(_art)
	var tv := get_node_or_null("/root/TaproomView")
	var turned: bool = tv != null and bool(tv.turned)
	var s := footprint()
	if turned:
		s = Vector2(s.y, s.x)
	var l := -s.x * 0.5
	var top := -s.y * 0.5 - TOP_H
	var front := s.y * 0.5 - TOP_H          # the top's near edge
	_rect(Rect2(l + 2, s.y * 0.5 - 3, s.x, 6), Color(0, 0, 0, 0.22))
	for x in [l + 5, -l - 8]:               # folding legs
		_rect(Rect2(x, front - s.y + 6, 3, TOP_H + s.y - 8), Color(0.38, 0.39, 0.42))
		_rect(Rect2(x, front, 3, TOP_H), Color(0.52, 0.53, 0.56))
	_rect(Rect2(l + 5, front + 14, s.x - 10, 2), Color(0.42, 0.43, 0.46))
	_rect(Rect2(l, top, s.x, s.y), Color(0.86, 0.85, 0.80))
	_rect(Rect2(l + 3, top + 3, s.x - 6, s.y - 6), Color(0.92, 0.91, 0.87))
	_rect(Rect2(l, front, s.x, 4), Color(0.62, 0.61, 0.57))
	if sold_cargo == "":
		return
	var tint := Color(str(_beer.get("label_color", ""))) if Color.html_is_valid(str(_beer.get("label_color", ""))) else Color(0.80, 0.55, 0.20)
	for i in 5:                             # a few on display
		var x := l + 9 + i * 7.0
		if x > -l - 10:
			break
		if sold_cargo == "can_cases_full":
			_rect(Rect2(x, top - 2, 5, 10), tint)
			_rect(Rect2(x, top - 3, 5, 1.5), Color(0.80, 0.82, 0.85))
		else:
			_rect(Rect2(x, top - 4, 5, 12), Color(0.30, 0.17, 0.07))
			_rect(Rect2(x + 1.5, top - 10, 2, 6), Color(0.30, 0.17, 0.07))
			_rect(Rect2(x, top - 1, 5, 5), tint)
	_card = Label.new()                     # price card
	_card.name = "PriceCard"
	_card.text = "$%d · limit %d" % [price(), limit()]
	_card.add_theme_font_size_override("font_size", 9)
	_card.add_theme_color_override("font_color", Color(0.15, 0.12, 0.10))
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.size = Vector2(66, 14)
	_card.position = Vector2(-33, front + 5)
	_rect(Rect2(_card.position, _card.size), Color(1.0, 0.98, 0.90))
	_art.add_child(_card)

func _rect(r: Rect2, c: Color) -> void:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	p.color = c
	_art.add_child(p)
