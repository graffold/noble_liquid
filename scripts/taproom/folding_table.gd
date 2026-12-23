# folding_table.gd — the folding sales table for bottle releases.
#
# A movable, turnable fixture ("FoldingTable" in FixtureMover). The player stands it
# in FRONT of a pallet of full cases: the pallet goes behind, customers line up on
# the front side. It holds the release's price, per-person limit and can pack size
# (saved inside TaproomEventsState.bottle_release), and opens the sales menu.
# ReleaseDay does the actual selling.
extends ReleaseFixture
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
var _card: Label = null
var _menu: CanvasLayer = null
var _look := ""
var queue: ReleaseLine = null      # where people stand (a sibling, in world space)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # its menu pauses the game (MenuStack)
	footprint_ns = TABLE_NS
	menu_label = "Folding table"
	super()
	add_to_group("folding_table")
	queue = ReleaseLine.new()
	queue.table = self
	get_parent().add_child.call_deferred(queue)
	var vmm := get_node_or_null("/root/VesselMoveManager")
	if vmm:
		vmm.vessel_moved.connect(_on_vessel_moved)

func _on_vessel_moved(n: Node2D) -> void:
	if n == self:
		queue.on_table_moved()

## Out while a release is booked (main_scene calls this on load and on changes).
static func ensure(main: Node) -> FoldingTable:
	return ensure_out(main, "FoldingTable", func(): return FoldingTable.new()) as FoldingTable

## Clear of the taproom, which is out of bounds to the player while a release is on.
func on_brewery_side() -> bool:
	return global_position.x + footprint().x * 0.5 < ReleaseRope.X - 60.0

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

## VesselInteractionManager: during the release, E here puts out a case — even with the
## case pallet right behind you.
func claims_interact() -> bool:
	var rd := _release()
	return rd != null and rd.selling and rd.case_behind() and _player_behind()

## You restock from the pallet side. From the customers' side, E opens the menu.
func _player_behind() -> bool:
	var pl := get_tree().get_first_node_in_group("player") as Node2D
	return pl == null or (pl.global_position - global_position).dot(front_vec()) < footprint_ns.y * 0.5

func interact_from_manager() -> void:
	if claims_interact():
		var no := _release().put_out_case()
		if no != "":
			_toast(no)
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
	_menu.process_mode = Node.PROCESS_MODE_ALWAYS   # sits under the scene, which pauses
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

const NEEDS_TAPROOM := "That starts the release too."

## The same as walking over and flipping the taproom sign, questions and all.
func open_taproom() -> void:
	var sign_node := get_tree().current_scene.get_node_or_null("World/TaproomSign")
	if sign_node != null:
		sign_node._flip_sign()

func _fill_menu(box: VBoxContainer, rd: ReleaseDay) -> void:
	_text(box, "🍾 Bottle release table", 18)
	var selling := rd != null and rd.selling
	var p = rd.pallet if selling and FoldingTable.is_sellable(rd.pallet) else find_pallet()
	if p == null and not selling:
		_text(box, "No beer here yet. Park a pallet of full cases right behind the table.", 13)
	elif p == null:
		_text(box, "%s — %s" % [sold_beer, "this pallet is empty. Bring the next one!" if rd._more_somewhere()
				else "what's on the table is all that's left."], 13)
	else:
		_text(box, "%s — %d cases on the pallet, %d %s in each" % [sold_beer if sold_beer != "" else "Beer",
				p.cargo_qty, units_per_case(), unit_name(2)], 13)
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
	for perk in queue.perks():
		_text(box, perk, 12)
	if selling:
		_button(box, "Move the belts", func():
			close_menu()
			queue.start_editing(true))
		_staff_row(box)
		if rd.sign_up():
			_button(box, "Take the \"line ends here\" sign down", func():
				close_menu()
				rd.take_down_sign())
		else:
			_button(box, "Put up the \"line ends here\" sign", func():
				close_menu()
				if rd.line.is_empty():
					rd.put_up_sign(null)
				else:
					queue.start_sign())
		first = _button(box, "End the release", func():
			close_menu()
			rd.close_sales())
	else:
		var why: String = rd.open_block_reason() if rd != null else _not_yet_reason()
		if rd == null and why == NEEDS_TAPROOM:      # (once it's open, sales start by themselves)
			first = _button(box, "Open the taproom", func():
				close_menu()
				open_taproom())
		if why != "":
			_text(box, why, 12)
		queue.rebuild()
		var fits := "Room for %d people in line indoors." % queue.capacity()
		if not queue.has_belts():
			fits += " Belts let you fit more."
		elif queue.blocked:
			fits = "The belts block the way in from the door."
		_text(box, fits, 12)
		var line_row := _row(box)
		_button(line_row, "Change the line" if queue.has_belts() else "Set up the line", func():
			close_menu()
			queue.start_editing(rd != null and not rd.line.is_empty()))
		if not queue.has_belts() and queue.has_layout():
			_button(line_row, "Use last time's line", func():
				if not queue.use_layout():
					_toast("Something's in the way now, so only part of the line fits. Finish it with \"Change the line\".")
				close_menu()
				open_menu())
		if queue.has_belts():
			_button(line_row, "Put the belts away", func():
				queue.clear_belts()
				close_menu()
				open_menu())
		_staff_row(box)
		if rd == null:
			var far := get_tree().get_nodes_in_group("pallets").filter(func(q): return q != p and FoldingTable.is_sellable(q) \
					and str(beer_of(q).get("recipe_name", "")) == sold_beer and not ReleaseRope.reachable(get_tree(), q.global_position)).size()
			if p != null and far > 0:
				_text(box, "%d more on the taproom side. Bring them over first: the taproom's roped off during the release." % far, 12)
		var tender := StaffBartender.pick(get_tree())
		_text(box, "%s has the taproom." % tender.employee_name if tender != null
				else "Nobody's hired: a temp will run the taproom and keep half the money.", 12)
		var last_row := _row(box)
		_button(last_row, "Test walk", func():
			close_menu()
			test_walk())
		_button(last_row, "Move table", func():
			close_menu()
			var vmm = get_node_or_null("/root/VesselMoveManager")
			if vmm:
				vmm.start_move(self, vmm.ROOM_BOUNDS))
	var close := _button(box, "Close", close_menu)
	(close if first == null or first.disabled or selling else first).grab_focus()

## Who's on this job in the line today: "guide" (tours) or "server" (serving station).
## Whoever has the taproom can't be, so with one person hired it's always null.
func helper(job: String) -> Employee:
	var sr = get_node_or_null("/root/StaffRoster")
	var e: Employee = sr.get_employee(str(_state().get(job, ""))) if sr else null
	return e if e != null and e != StaffBartender.pick(get_tree()) else null

func guide() -> Employee:
	return helper("guide")

func _helper_name(job: String) -> String:
	var e := helper(job)
	return e.employee_name.get_slice(" ", 0) if e != null else "nobody"

## Step to the next person the taproom can spare (then back to nobody), taking them off
## the other job if they're on it. False when there's nobody to spare.
func next_helper(job: String) -> bool:
	var sr = get_node_or_null("/root/StaffRoster")
	var bar := StaffBartender.pick(get_tree())
	var ids: Array = sr.employees.keys().filter(func(id): return bar == null or str(id) != bar.id) if sr else []
	if ids.is_empty():
		_state()[job] = ""
		return false
	var i := ids.find(str(_state().get(job, ""))) + 1
	_state()[job] = str(ids[i]) if i < ids.size() else ""
	var other := "server" if job == "guide" else "guide"
	if i < ids.size() and str(_state().get(other, "")) == str(ids[i]):
		_state()[other] = ""
	return true

func next_guide() -> bool:
	return next_helper("guide")

func _staff_row(box: Node) -> void:
	var row := _row(box)
	for job in ["guide", "server"]:
		var b := _button(row, ("Tour guide: %s" if job == "guide" else "Pint pourer: %s") % _helper_name(job), func():
			if not next_helper(job):
				var bar := StaffBartender.pick(get_tree())
				_toast("Hire someone first. The first person runs the taproom, the next can help here." if bar == null
						else "%s is needed in the taproom. Hire one more person to help here." % bar.employee_name)
			var rd := _release()
			if rd != null:
				rd._staff_the_line()
			close_menu()
			open_menu())
		b.clip_text = true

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
	return NEEDS_TAPROOM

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
	super()

func _text(box: Node, t: String, size: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return l

## Two buttons side by side, so the menu fits the screen.
func _row(box: Node) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	box.add_child(r)
	return r

func _button(box: Node, t: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	# D-pad: left/right stays on this row, up/down keeps to the same side. Left to
	# itself, "right" from − jumps to the wide button underneath.
	var minus := row.get_child(0) as Button
	var plus := row.get_child(2) as Button
	for b: Button in [minus, plus]:
		b.focus_neighbor_left = b.get_path_to(minus)
		b.focus_neighbor_right = b.get_path_to(plus)
	var above = box.get_meta("stepper") if box.has_meta("stepper") else null
	if above != null:
		for i in [0, 2]:
			var up := (above as Node).get_child(i) as Button
			var here := row.get_child(i) as Button
			here.focus_neighbor_top = here.get_path_to(up)
			up.focus_neighbor_bottom = up.get_path_to(here)
	box.set_meta("stepper", row)

# ── Art ──────────────────────────────────────────────────────────────────────

func _refresh_look() -> void:
	var now := "%s|%s|%d|%d|%d" % [sold_beer, _unit_key(), price(), limit(), _on_show()]
	if now != _look:
		_look = now
		_rebuild_art()

## Bottles standing on the table. While selling it's exactly what's left of the open
## case, so the player can count them.
func _on_show() -> int:
	var rd := _release()
	if (rd != null and rd.selling) or bool(_state().get("done", false)):
		return int(_state().get("loose", 0))
	return 5

func _draw_art(s: Vector2) -> void:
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
	var per_row := maxi(1, int((s.x - 16.0) / 7.0))
	for i in _on_show():
		var x := l + 9 + (i % per_row) * 7.0
		var y := top + (i / per_row) * 8.0
		if sold_cargo == "can_cases_full":
			_rect(Rect2(x, y - 2, 5, 10), tint)
			_rect(Rect2(x, y - 3, 5, 1.5), Color(0.80, 0.82, 0.85))
		else:
			_rect(Rect2(x, y - 4, 5, 12), Color(0.30, 0.17, 0.07))
			_rect(Rect2(x + 1.5, y - 10, 2, 6), Color(0.30, 0.17, 0.07))
			_rect(Rect2(x, y - 1, 5, 5), tint)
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
