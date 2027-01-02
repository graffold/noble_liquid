# plumbing_mode.gd — "Connect Tanks" on the real brewery floor (2026-11-25).
#
# Click tanks / equipment to pick them (click again to un-pick). Once two are
# picked a ghost of the header HeaderRouter would lay is drawn on the floor;
# Connect (Enter) builds it for real. Esc / Done leaves. The game keeps running
# (no pause) — you can walk around to reach tanks that are off screen.
#
# Clicking the equipment body picks its main valve (FV/BBT cone, filter inlet,
# packaging inlet, kettle outlet); clicking right on a valve square picks that
# exact valve (e.g. a filter's outlet).
extends Node2D
class_name PlumbingMode

const PICK_VALVE_PX := 18.0
const SNAP_VALVE_PX := 10.0     # right on a valve square beats a pipe under it
const PICK_PART_PX := 7.0
const PICK_BODY_PX := 70.0
const COL_FREE := Color(1.0, 0.80, 0.30, 0.85)
const COL_USED := Color(0.55, 0.55, 0.58, 0.7)
const COL_PICK := Color(0.35, 0.95, 0.45, 1.0)
const COL_GHOST := Color(0.45, 0.85, 1.0, 0.55)
const COL_LEG := Color(0.90, 0.30, 0.55, 0.7)
const COL_DIRT := Color(0.45, 0.28, 0.10, 0.6)
const COL_HEADER := Color(0.40, 0.70, 1.0, 0.9)   # on a header — can join another

## Valve → "free" | "header" (on a header, can branch) | "used" (hose / other).
## Cached (header_branch walks parts); rebuilt on _refresh and twice a second.
var _states: Dictionary = {}
var _states_age: float = 0.0
var _dead_legs: Dictionary = {}          # welded part → true (HardPipe.dead_legs), worked out with _states

var _picked: Array = []          # TankValves, in click order (order doesn't matter)
var _plan: Dictionary = {}
var _short: String = ""          # HeaderRouter.missing(): parts the plan needs that aren't in stock
var _equip: Array = []
var _hover_valve: TankValve = null
var _hover_part: ConnectablePart = null
var _menu: PopupMenu
var _menu_part: ConnectablePart = null
var _menu_point := Vector2.ZERO
var _menu_actions: Dictionary = {}
var _hover_point := Vector2.ZERO
var _hover_screen := Vector2.ZERO
var _tip: Label
var _t: float = 0.0

var _layer: CanvasLayer
var _status: Label
var _connect_btn: Button
var _way_btn: Button
var _meter_btn: Button
var _menu_tank: Node = null              # the menu is for this tank, not for a part
var _way: Array[ConnectablePart] = []     # the pipe between two picked tanks that are joined already

## Open plumbing mode in the current scene (only one at a time). `first` =
## equipment to start picked (the tank whose menu opened it).
static func open(tree: SceneTree, first: Node = null) -> PlumbingMode:
	var scene: Node = tree.current_scene
	if scene == null:
		return null
	var pm: PlumbingMode = scene.get_node_or_null("PlumbingMode")
	if pm == null:
		pm = PlumbingMode.new()
		pm.name = "PlumbingMode"
		scene.add_child(pm)
	if first != null:
		var v: TankValve = HeaderRouter.default_valve(first)
		if v != null and not pm._picked.has(v) and HeaderRouter.join_blocker(v) == "":
			pm._picked.append(v)
			pm._refresh()
	return pm

func _ready() -> void:
	z_index = 60
	z_as_relative = false
	add_to_group("plumbing_mode")
	_build_ui()
	_refresh()

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 60
	add_child(_layer)
	var panel := PanelContainer.new()
	# Bottom centre, above the clock bar (the top is the brew-day bar + hints).
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -300
	panel.offset_right = 300
	panel.offset_top = -150
	panel.offset_bottom = -52
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.11, 0.92)
	sb.border_color = Color(0.45, 0.85, 1.0, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)
	_layer.add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var title := Label.new()
	title.text = "PLUMBING — click tanks to join them · click a pipe or fitting to change it"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	vb.add_child(title)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_status)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 12)
	vb.add_child(hb)
	_connect_btn = Button.new()
	_connect_btn.text = "Connect  [Enter]"
	_connect_btn.pressed.connect(_connect)
	hb.add_child(_connect_btn)
	_way_btn = Button.new()
	_way_btn.text = "Open the way"
	_way_btn.pressed.connect(_open_way)
	hb.add_child(_way_btn)
	_meter_btn = Button.new()
	_meter_btn.text = "Meters"
	_meter_btn.pressed.connect(_open_tank_menu)
	hb.add_child(_meter_btn)
	var clear := Button.new()
	clear.text = "Clear"
	clear.pressed.connect(func(): _picked.clear(); _refresh())
	hb.add_child(clear)
	var done := Button.new()
	done.text = "Done  [Esc]"
	done.pressed.connect(close)
	hb.add_child(done)
	_tip = Label.new()
	_tip.add_theme_font_size_override("font_size", 15)
	_tip.add_theme_constant_override("outline_size", 5)
	_tip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_tip)
	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu)
	_layer.add_child(_menu)

func close() -> void:
	queue_free()

# ─── Picking ─────────────────────────────────────────────────────────────

func _refresh() -> void:
	_equip = HeaderRouter.pickable_equipment(get_tree()) if is_inside_tree() else []
	_picked = _picked.filter(func(v): return is_instance_valid(v))
	_states.clear()
	_plan = HeaderRouter.plan(_picked) if _picked.size() >= 2 else {}
	_short = HeaderRouter.missing(get_tree(), _plan) if is_inside_tree() else ""
	_way = HardPipe.way(_picked[0].get_parent(), _picked[1].get_parent()) if _picked.size() == 2 and is_inside_tree() else ([] as Array[ConnectablePart])
	if _way_btn != null:
		_way_btn.visible = not _way.is_empty()
		_way_btn.disabled = HardPipe.valves_wrong(_way).is_empty()
		_meter_btn.visible = _picked.size() == 1 and "meters" in _picked[0].get_parent()
	if _status != null:
		var names: Array = []
		for v in _picked:
			names.append(HeaderRouter.display_name(v.get_parent()))
		if _picked.is_empty():
			_status.text = "Nothing picked yet."
		elif _picked.size() == 1:
			_status.text = "Picked: %s — pick at least one more." % names[0]
		elif not _way.is_empty():
			var wrong := HardPipe.valves_wrong(_way)
			var hand := wrong.filter(func(w: Array) -> bool: return not w[0].auto).size()
			_status.text = "%s and %s are joined. " % names + ("The way is open." if wrong.is_empty() else
					"%d valve%s wrong%s." % [wrong.size(), " is" if wrong.size() == 1 else "s are", ", %d to turn by hand" % hand if hand > 0 else ""])
		elif _plan.get("ok", false):
			_status.text = "Picked: %s\n%s" % [", ".join(names), _plan["msg"]]
			if _short != "":
				_status.text += "\n⚠ " + _short
		else:
			_status.text = "Picked: %s\n⚠ %s" % [", ".join(names), _plan.get("msg", "")]
		var bad: bool = _picked.size() >= 2 and _way.is_empty() and (not _plan.get("ok", false) or _short != "")
		_status.modulate = Color(1, 0.6, 0.5) if bad else Color.WHITE
		_connect_btn.visible = _way.is_empty()       # joined once is enough
		_connect_btn.disabled = not _way.is_empty() or not _plan.get("ok", false) or _short != ""
	queue_redraw()

## What a click at `wp` means: {"valve": TankValve} (pick a tank) or
## {"part": ConnectablePart} (edit it) or {}. Right on a valve square → that
## valve; on a pipe / fitting → the part; near a valve → it; on a tank body →
## its main valve.
func _target_at(wp: Vector2) -> Dictionary:
	var v: TankValve = _valve_near(wp, SNAP_VALVE_PX)
	var p: ConnectablePart = _part_at(wp)
	# The drop valve sits right on the cone valve: whichever centre is nearer wins.
	if v != null and (p == null or wp.distance_to(v.global_position) <= wp.distance_to(p.global_position)):
		return {"valve": v}
	if p != null:
		return {"part": p}
	v = _valve_at(wp)
	return {"valve": v} if v != null else {}

func _valve_near(wp: Vector2, radius: float) -> TankValve:
	var best: TankValve = null
	var best_d := radius
	for e in _equip:
		for v in HeaderRouter.valves_of(e):
			var d: float = v.global_position.distance_to(wp)
			if d < best_d:
				best_d = d
				best = v
	return best

## Pipe / fitting under a world point (its centre-to-port arms, or the whole
## run of a long pipe). Fittings win a near-tie with the pipe they sit on.
func _part_at(wp: Vector2) -> ConnectablePart:
	var best: ConnectablePart = null
	var best_d := PICK_PART_PX
	for p in get_tree().get_nodes_in_group("connectable_parts"):
		if not (p is ConnectablePart) or not is_instance_valid(p) or p.is_queued_for_deletion():
			continue
		var pp: Array = p._get_port_positions()
		var segs: Array = []
		if PipeEditor.is_run_pipe(p) and pp.size() >= 2:
			segs.append([p.to_global(pp[0]), p.to_global(pp[1])])
		else:
			for q in pp:
				segs.append([p.global_position, p.to_global(q)])
		for s in segs:
			var d: float = Geometry2D.get_closest_point_to_segment(wp, s[0], s[1]).distance_to(wp)
			if p is PipePart:
				d += 2.0
			if d < best_d:
				best_d = d
				best = p
	return best

## Valve under a world point: a valve square directly, else the nearest
## equipment body's main valve.
func _valve_at(wp: Vector2) -> TankValve:
	var best: TankValve = _valve_near(wp, PICK_VALVE_PX)
	if best != null:
		return best
	var best_e: Node2D = null
	var best_ed := PICK_BODY_PX
	for e in _equip:
		var d2: float = (e as Node2D).global_position.distance_to(wp)
		if d2 < best_ed:
			best_ed = d2
			best_e = e
	return HeaderRouter.default_valve(best_e) if best_e != null else null

func _toggle(v: TankValve) -> void:
	if _picked.has(v):
		_picked.erase(v)
	elif HeaderRouter.join_blocker(v) != "":
		_toast(HeaderRouter.join_blocker(v))
		return
	else:
		_picked.append(v)
	_refresh()

## Opens the valves between the two picked tanks, and shuts those that lead off.
func _open_way() -> void:
	_toast(HardPipe.open_way(_way)["msg"])
	_refresh()

func _connect() -> void:
	if not _way.is_empty():
		_open_way()
		return
	if not _plan.get("ok", false):
		return
	_short = HeaderRouter.missing(get_tree(), _plan)
	if _short != "":
		_toast(_short)
		_refresh()
		return
	var msg: String = _plan["msg"]
	var parts: Array = HeaderRouter.build(_plan, get_tree().current_scene)
	_toast("Connected — %s" % msg if not parts.is_empty() else "Couldn't lay the header.")
	_picked.clear()
	# Valves just got plugged in (next frame) — refresh after the wiring lands.
	get_tree().create_timer(0.1).timeout.connect(func(): if is_instance_valid(self): _refresh())
	_refresh()

# ─── Editing a laid header (PipeEditor) ──────────────────────────────────

func _open_part_menu(part: ConnectablePart, wp: Vector2, screen: Vector2) -> void:
	_menu_part = part
	_menu_tank = null
	_menu_point = wp
	_menu.clear()
	_menu_actions.clear()
	var key: String = part.part_key
	var tree := get_tree()
	if PipeEditor.is_run_pipe(part):
		_menu.add_separator("Pipe — %.0f ft" % maxf(part.length_ft_override, 0.5))
		var horiz: bool = part.orientation == 0
		_menu_item("Add Valve", {"do": "insert", "key": "butterfly_valve"}, "butterfly_valve")
		_menu_item("Add Sight Glass", {"do": "insert", "key": "sight_glass_part"}, "sight_glass_part")
		if horiz:
			_menu_item("Add T — branch down", {"do": "insert", "key": "t_fitting", "branch": Vector2.DOWN}, "t_fitting")
			_menu_item("Add T — branch up", {"do": "insert", "key": "t_fitting", "branch": Vector2.UP}, "t_fitting")
		else:
			_menu_item("Add T — branch left", {"do": "insert", "key": "t_fitting", "branch": Vector2.LEFT}, "t_fitting")
			_menu_item("Add T — branch right", {"do": "insert", "key": "t_fitting", "branch": Vector2.RIGHT}, "t_fitting")
		_menu_item("Add Cross", {"do": "insert", "key": "cross_fitting"}, "cross_fitting")
	else:
		_menu.add_separator(PipeEditor.label(key))
		var pdef = PartsDatabase.get_part_by_key(key)
		if pdef != null and pdef.can_open_close:
			_menu_item("Close valve" if part.is_open else "Open valve", {"do": "toggle"})
		var swaps: Dictionary = {
			"butterfly_valve": ["sight_glass_part"], "sight_glass_part": ["butterfly_valve"],
			"t_fitting": ["cross_fitting"], "cross_fitting": ["t_fitting"],
		}
		for to in swaps.get(key, []):
			_menu_item("Swap to %s" % PipeEditor.label(to), {"do": "swap", "key": to}, to)
		if key in swaps:
			var why: String = PipeEditor.remove_blocker(part)
			_menu_item(("Cut it out (it's lost)" if part.welded else "Remove") if why == "" else "Remove — %s" % why, {"do": "remove"}, "", why == "")
	_hard_pipe_items(part)
	if not part._is_valve_part():
		_meter_items(part)
	if PipePump.can_fit(part):
		_pump_items(part)
	_menu.reset_size()
	_menu.position = Vector2i(screen)
	_menu.popup()

## Welding, washing and automatic valves (HardPipe).
func _hard_pipe_items(part: ConnectablePart) -> void:
	var line := HardPipe.line_of(part)
	var loose := line.filter(HardPipe.can_weld)
	_menu.add_separator("Welded%s" % (", dirty" if HardPipe.is_dirty(part) else "") if part.welded else "Clamped")
	if HardPipe.can_weld(part):
		_weld_item("Weld this piece", [part])
	if loose.size() > 1 or (part.welded and not loose.is_empty()):
		_weld_item("Weld the whole line", loose)
	if part.welded:
		var why := HardPipe.clean_blocker(line)
		var washed := HardPipe.washed_by(line)
		var need := HardPipe.clean_needs(washed)
		var beer := HardPipe.beer_in_the_way(washed)
		_menu_item("Wash the line: %d min, %d oz caustic, %d oz sanitizer" % [int(HardPipe.CLEAN_MINUTES), ceili(need["caustic"]), ceili(need["sani"])]
				if why == "" else "Wash the line (%s)" % why, {"do": "wash"}, "", why == "")
		if why == "" and not beer.is_empty():
			_menu_item("It would ruin the beer in %s (valve open)" % HardPipe.names(beer), {}, "", false)
		if part.auto:
			_menu_item("Take the automatic valve off", {"do": "hand"})
		elif HardPipe.can_fit_auto(part):
			var have: int = get_node("/root/CraftingInventory").get_count(HardPipe.AUTO_VALVE["item"])
			_menu_item("Make the valve automatic (%s)" % ("you have %d" % have if have > 0 else "buy, $%d" % int(HardPipe.AUTO_VALVE["buy"])), {"do": "auto"})
	elif HardPipe.can_fit_auto(part):
		_menu_item("Make the valve automatic (weld it in first)", {}, "", false)

## Meters on the part or tank the menu is for: what they read, and what else fits (PipeMeters).
func _meter_items(on: Node) -> void:
	_menu.add_separator("Meters")
	for m: Dictionary in on.meters:
		_menu_item("%s: %s. Take it off" % [PipeMeters.kind(m["type"])["name"], PipeMeters.text(on, m["type"])], {"do": "meter_off", "type": m["type"]})
	for type: String in PipeMeters.ON_PIPE if on is ConnectablePart else PipeMeters.ON_TANK:
		if PipeMeters.can_fit(on, type):
			var k := PipeMeters.kind(type)
			var have: int = get_node("/root/CraftingInventory").get_count(k["item"])
			_menu_item("Add a %s (%s)" % [String(k["name"]).to_lower(), "you have %d" % have if have > 0 else "buy, $%d" % int(k["buy"])], {"do": "meter", "type": type})

## A pump in this pipe, for a control panel to run (PipePump).
func _pump_items(part: ConnectablePart) -> void:
	_menu.add_separator("Pump")
	if part.pump != "":
		_menu_item("%s. Take it off" % PipePump.title(part), {"do": "pump_off"})
		return
	for kind: String in CipPump.KINDS:
		var k: Dictionary = CipPump.KINDS[kind]
		var have: int = get_node("/root/CraftingInventory").get_count(k["item"])
		_menu_item("Add a %s pump: %s (%s)" % [String(k["name"]).to_lower(), PipePump.words(kind), "you have %d" % have if have > 0 else "buy, $%d" % int(k["buy"])],
				{"do": "pump", "kind": kind}, "", part.meters.is_empty())

func _open_tank_menu() -> void:
	_menu_part = null
	_menu_tank = _picked[0].get_parent()
	_menu.clear()
	_menu_actions.clear()
	_meter_items(_menu_tank)
	_menu.reset_size()
	_menu.position = Vector2i(_meter_btn.global_position - Vector2(0, _menu.size.y + 6))
	_menu.popup()

func _weld_item(text: String, parts: Array) -> void:
	var some: Array[ConnectablePart] = []
	some.assign(parts)
	_menu_item("%s: %s" % [text, HardPipe.bill_text(HardPipe.bill(maxi(HardPipe.joints(some), 1)))], {"do": "weld", "parts": some})

## One menu line. `needs` = a part key it uses up (shows how many you own).
func _menu_item(text: String, action: Dictionary, needs: String = "", enabled: bool = true) -> void:
	var id: int = _menu_actions.size() + 1
	if needs != "":
		var n: int = PipeEditor.owned(get_tree(), needs)
		text += "  (%d)" % n if n > 0 else "  (none — craft or buy)"
		enabled = enabled and n > 0
	_menu.add_item(text, id)
	_menu.set_item_disabled(_menu.get_item_index(id), not enabled)
	_menu_actions[id] = action

func _on_menu(id: int) -> void:
	var a: Dictionary = _menu_actions.get(id, {})
	var part: ConnectablePart = _menu_part
	var on: Node = _menu_tank if _menu_tank != null else part
	if a.is_empty() or on == null or not is_instance_valid(on):
		return
	var res: Dictionary = {}
	match str(a.get("do", "")):
		"insert":
			res = PipeEditor.insert_on_pipe(part, _menu_point, a["key"], a.get("branch", Vector2.ZERO))
		"swap":
			res = PipeEditor.swap_part(part, a["key"])
		"remove":
			res = PipeEditor.remove_part(part)
		"toggle":
			part._toggle_valve()
			res = {"ok": true, "msg": "Valve %s." % ("opened" if part.is_open else "closed")}
		"meter":
			res = PipeMeters.fit(on, a["type"])
		"meter_off":
			res = PipeMeters.take_off(on, a["type"])
		"pump":
			res = PipePump.fit(part, a["kind"])
		"pump_off":
			res = PipePump.take_off(part)
		"weld":
			res = HardPipe.weld(a["parts"])
		"wash":
			res = HardPipe.clean(HardPipe.line_of(part))
		"auto":
			res = HardPipe.fit_auto(part)
		"hand":
			res = HardPipe.take_off_auto(part)
	if res.has("msg"):
		_toast(res["msg"])
	_hover_part = null
	get_tree().create_timer(0.1).timeout.connect(func(): if is_instance_valid(self): _refresh())

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("show_toast"):
		gm.show_toast(msg, 3.0)

# ─── Input ───────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_connect()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B:
		close()
		get_viewport().set_input_as_handled()
		return
	if _menu != null and _menu.visible:
		return          # the part menu has the mouse
	if event is InputEventMouseMotion:
		_hover_point = _event_world(event)
		_hover_screen = event.position
		var tg: Dictionary = _target_at(_event_world(event))
		_hover_valve = tg.get("valve", null)
		_hover_part = tg.get("part", null)
		return
	if event is InputEventMouseButton and event.pressed:
		# Clicks on OUR banner buttons belong to the GUI. Any other control
		# (a tank's name label → rename…) must not get floor clicks.
		var hc: Control = get_viewport().gui_get_hovered_control()
		if hc != null and _layer.is_ancestor_of(hc):
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			var wp: Vector2 = _event_world(event)
			var tg: Dictionary = _target_at(wp)
			if tg.has("valve"):
				_toggle(tg["valve"])
			elif tg.has("part"):
				_open_part_menu(tg["part"], wp, event.position)
			# Eat every floor click while plumbing — no tank menus / walking.
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if not _picked.is_empty():
				_picked.pop_back()
				_refresh()
			get_viewport().set_input_as_handled()

## World position of a mouse event (from the event itself, not the OS cursor).
func _event_world(event: InputEvent) -> Vector2:
	return to_global((make_input_local(event) as InputEventMouse).position)

func _process(dt: float) -> void:
	_t += dt
	_states_age += dt
	if _states_age > 0.5:
		_find_dead_legs()
		_states.clear()
		_states_age = 0.0
	queue_redraw()

func _find_dead_legs() -> void:
	_dead_legs.clear()
	var seen := {}
	for p: ConnectablePart in get_tree().get_nodes_in_group("connectable_parts"):
		if p.welded and not seen.has(p) and not p.is_queued_for_deletion():
			var line := HardPipe.line_of(p)
			for q in line:
				seen[q] = true
			for q in HardPipe.dead_legs(line):
				_dead_legs[q] = true

func _valve_state(v: TankValve) -> String:
	if not _states.has(v):
		if not HeaderRouter.valve_in_use(v):
			_states[v] = "free"
		else:
			_states[v] = "header" if not HeaderRouter.header_branch(v).is_empty() else "used"
	return _states[v]

# ─── Drawing (world space) ───────────────────────────────────────────────

## Camera zoom (labels keep the same on-screen size at any zoom).
func _zoom() -> float:
	return maxf(get_viewport().get_canvas_transform().get_scale().x, 0.05)

## Outlined text `px` tall on screen, whatever the zoom.
func _text(at: Vector2, s: String, px: int, col: Color = Color.WHITE) -> void:
	draw_set_transform(at, 0.0, Vector2.ONE / _zoom())      # drawn at its size on screen, so it stays sharp
	draw_string_outline(ThemeDB.fallback_font, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0, 0, 0, 0.85))
	draw_string(ThemeDB.fallback_font, Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	var pulse: float = 0.5 + 0.5 * sin(_t * 4.0)
	# Ghost of the header that Connect would lay
	if _plan.get("ok", false) and _way.is_empty():
		for it in _plan["items"]:
			var c: Vector2 = to_local(it["pos"])
			for p in it["ports"]:
				draw_line(c, to_local(p), COL_GHOST, 5.0)
			if it["key"] != "pipe_3ft":
				draw_circle(c, 4.0, COL_GHOST)
	# Welded pipe that's dirty, and dead legs that no wash gets to
	for p: ConnectablePart in get_tree().get_nodes_in_group("connectable_parts"):
		if p.welded and not p.is_queued_for_deletion() and (HardPipe.is_dirty(p) or _dead_legs.has(p)):
			for q: Vector2 in p._get_port_positions():
				draw_line(to_local(p.global_position), to_local(p.to_global(q)), COL_LEG if _dead_legs.has(p) else COL_DIRT, 4.0)
	# Every pickable valve
	for e in _equip:
		for v in HeaderRouter.valves_of(e):
			if not is_instance_valid(v):
				continue
			var p: Vector2 = to_local(v.global_position)
			var st: String = _valve_state(v)
			var picked: bool = _picked.has(v)
			if picked:
				draw_circle(p, 11.0, Color(COL_PICK, 0.35))
				draw_arc(p, 11.0, 0, TAU, 24, COL_PICK, 2.5)
				var n: int = _picked.find(v) + 1
				_text(p + Vector2(-4, -15), str(n), 15, COL_PICK)
			elif st == "used":
				draw_arc(p, 9.0, 0, TAU, 20, COL_USED, 2.0)
			else:
				var col: Color = COL_HEADER if st == "header" else COL_FREE
				var r: float = 9.0 + (2.0 * pulse if v == _hover_valve else 0.0)
				draw_arc(p, r, 0, TAU, 20, Color(col, 0.5 + 0.5 * pulse) if v == _hover_valve else col, 2.0)
	# The numbers a control panel knows its valves by
	for p in ControlPanel.valves():
		_text(to_local(p.global_position) + Vector2(5.0, -7.0), "V%d" % p.part_id, 13)
	for p in PipePump.all():
		_text(to_local(p.global_position) + Vector2(-8.0, 24.0), "P%d" % p.part_id, 13)
	# What the meters read
	for group: String in ["connectable_parts", "fermentor_tanks", "bright_tanks", "yeast_prop_tanks"]:
		for on: Node in get_tree().get_nodes_in_group(group):
			if not on.is_queued_for_deletion() and not on.meters.is_empty():
				var words: Array = on.meters.map(func(m: Dictionary) -> String: return PipeMeters.text(on, m["type"]))
				var at := to_local(PipeMeters.spot(on))
				for i: int in words.size():            # under a pipe, over a tank's row
					var down := 8.0 + (i + 1) * 16.0 / _zoom() if on is ConnectablePart else -8.0 - (words.size() - 1 - i) * 16.0 / _zoom()
					_text(at + Vector2(-14.0, down), words[i], 14)
	var tip_text := ""
	if _hover_valve != null and is_instance_valid(_hover_valve):
		var hp: Vector2 = to_local(_hover_valve.global_position)
		var label: String = HeaderRouter.display_name(_hover_valve.get_parent())
		if HeaderRouter.valves_of(_hover_valve.get_parent()).size() > 1:
			label += " (%s)" % _hover_valve.valve_id.replace("_", " ")
		if not _picked.has(_hover_valve):
			match _valve_state(_hover_valve):
				"used": label += " — valve in use"
				"header": label += " — on a header (pick to add another; its T becomes a Cross)"
		tip_text = label
	# Pipe / fitting under the mouse: glow along it + what a click does
	var hpart: ConnectablePart = _hover_part
	if hpart != null and is_instance_valid(hpart) and not hpart.is_queued_for_deletion():
		var pp: Array = hpart._get_port_positions()
		var glow := Color(COL_GHOST, 0.35 + 0.3 * pulse)
		if PipeEditor.is_run_pipe(hpart):
			draw_line(to_local(hpart.to_global(pp[0])), to_local(hpart.to_global(pp[1])), glow, 10.0)
		else:
			for q in pp:
				draw_line(to_local(hpart.global_position), to_local(hpart.to_global(q)), glow, 10.0)
			draw_circle(to_local(hpart.global_position), 6.0, glow)
		var tip: String = "Pipe %.0f ft — click to add a part" % maxf(hpart.length_ft_override, 0.5) \
			if PipeEditor.is_run_pipe(hpart) else "%s — click to change" % PipeEditor.label(hpart.part_key)
		if hpart.welded:
			tip = "Welded. " + tip
			if HardPipe.is_dirty(hpart):
				tip = "Being washed. " + tip if HardPipe.being_cleaned(hpart) else "Dirty. " + tip
			if _dead_legs.has(hpart):
				tip = "Dead leg: no wash gets in here. Open a valve, give it a way out, or cut it off. " + tip
		tip_text = tip
	# What a click here does — an on-screen label by the cursor (crisp at any zoom).
	if _tip != null:
		_tip.text = tip_text
		_tip.visible = tip_text != "" and not (_menu != null and _menu.visible)
		_tip.position = _hover_screen + Vector2(16, -26)
