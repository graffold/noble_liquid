extends Node2D
class_name TapLayout
## Player-added taproom TAPS (user 11-09). A new tap costs TAP_COST plus one Tap Handle
## from storage (made at the wood bench) and goes against a wall:
##   • the BACK wall, in the tap row (y 70), 50 px bays like the starting four
##   • the EAST wall (faces west into the room)
##   • the WEST wall = the cold room's outside wall behind the bar (faces east)
## Side-wall taps use the turned-90° Blender bay (tap_handle_taproom bb_facing).
## Added taps are saved in FixtureMover.added_taps and re-spawned on load, BEFORE
## the saved kegs reconnect to their nearest tap.
##
## TapLayout.open_add_tap(scene) starts placement: a ghost follows the mouse and snaps
## to the nearest free wall slot (green = OK, red = blocked); click places it, right
## click / Esc cancels.

const TAP_COST := 250.0
const SPACING := 50.0
const BACK_Y := 70.0                 # the back-wall tap row (TapHandle1-4)
const BACK_X := 1475.0               # TapHandle1 — 11 bays 1475…1975. (12-11 user: moved one bay south from 1425 so the player fits in the gap to the OPEN/CLOSED sign)
const EAST_WALL_X := 2000.0
const TAPROOM := Rect2(1150, 20, 850, 1180)
## Footprints (world px) used to keep taps off each other + off fixtures.
const BACK_FOOT := Rect2(-25, -46, 50, 90)          # wall top → cooler bottom
const SIDE_DEPTH := 18.0                            # wall → counter front
## Side-wall taps are PARKED (user 11-09: none of the side looks were good enough —
## revisit later). Flip to true to offer east / west wall slots again.
const SIDE_WALLS_ENABLED := false

# ── spawn saved taps ──────────────────────────────────────────────────────────
static func ensure(main: Node) -> void:
	var taproom := main.get_node_or_null("World/Taproom")
	var fm := main.get_node_or_null("/root/FixtureMover")
	if taproom == null or fm == null:
		return
	# patio taps saved on the 12-06 container front move to its new front (12-07 layout)
	var ps := main.get_node_or_null("/root/PatioState")
	if ps:
		for t in fm.get("added_taps"):
			if absf(float(t["y"]) - ps.OLD_CONTAINER_FRONT_Y) < 1.0 and float(t["x"]) > 1600.0:
				t["x"] = float(t["x"]) + ps.OLD_TAP_DX
				t["y"] = ps.CONTAINER_FRONT_Y
			# 12-07 #1 → #2: the walk-in container lines its 8 taps up with its bays
			var dx: float = float(t["x"]) - float(ps.OLD_TAP_X0)
			if absf(float(t["y"]) - ps.CONTAINER_FRONT_Y) < 1.0 and dx > -5.0 and dx < 270.0 \
					and absf(dx - 50.0 * round(dx / 50.0)) < 1.0:
				t["x"] = float(ps.OLD2_TAP_X0) + (float(t["x"]) - float(ps.OLD_TAP_X0))
		# 12-07 #2 → 12-08: the double-wide's 8 bay taps (1823 + 50k) become the single
		# reefer container's 4 (one per bay), west to east; a 5th+ tap has no bay left.
		var old2: Array = []
		for t in fm.get("added_taps"):
			var d2: float = float(t["x"]) - float(ps.OLD2_TAP_X0)
			if absf(float(t["y"]) - ps.CONTAINER_FRONT_Y) < 1.0 and d2 > -2.0 and d2 < 360.0 \
					and absf(d2 - ps.OLD2_TAP_DX * round(d2 / ps.OLD2_TAP_DX)) < 1.0:
				old2.append(t)
		if not old2.is_empty():
			old2.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			for i in old2.size():
				if i < int(ps.TAP_SLOTS):
					old2[i]["x"] = float(ps.TAP_X0) + float(ps.TAP_DX) * i
				else:
					print("[TapLayout] patio tap %s has no bay in the single container — removed" % str(old2[i].get("name", "")))
					(fm.get("added_taps") as Array).erase(old2[i])
	_shift_saved_back_row(main, fm)
	for t in fm.get("added_taps"):
		var nm: String = str(t.get("name", ""))
		if nm != "" and taproom.get_node_or_null(nm) != null:
			continue
		TapHandleTaproom_spawn(taproom, Vector2(float(t["x"]), float(t["y"])), nm, str(t.get("facing", "south")))

## (12-11) The back-wall row moved one bay south (BACK_X 1425 → 1475) so the
## player fits past tap 1 to the OPEN/CLOSED sign. Taps saved on the old row
## move with it; one that would land past the last bay is refunded.
static func _shift_saved_back_row(main: Node, fm: Node) -> void:
	var old_x: float = float(fm.get("back_tap_row_x")) if fm.get("back_tap_row_x") != null else BACK_X
	if absf(old_x - BACK_X) < 0.5:
		return
	var dx: float = BACK_X - old_x
	var last_x: float = TAPROOM.end.x - 25.0
	var gone: Array = []
	for t in fm.get("added_taps"):
		if str(t.get("facing", "south")) != "south" or absf(float(t["y"]) - BACK_Y) > 1.0:
			continue
		var x: float = float(t["x"])
		if x < old_x - 1.0 or x > TAPROOM.end.x:
			continue   # not on the back-wall row (patio taps etc.)
		if x + dx > last_x + 0.5:
			gone.append(t)
		else:
			t["x"] = x + dx
	for t in gone:
		(fm.get("added_taps") as Array).erase(t)
		var em = main.get_node_or_null("/root/EconomyManager")
		if em and em.has_method("add_money"):
			em.add_money(TAP_COST)
		var fi = main.get_node_or_null("/root/FloorInventory")
		if fi and fi.has_method("remove_one"):
			fi.remove_one("tap_handle")   # placed → back in storage
		print("[TapLayout] back-row tap %s had no bay after the row moved — refunded" % str(t.get("name", "")))
	fm.set("back_tap_row_x", BACK_X)

static func TapHandleTaproom_spawn(parent: Node, pos: Vector2, nm: String, facing: String) -> Node2D:
	var script: GDScript = load("res://scripts/taproom/tap_handle_taproom.gd")
	return script.spawn_back_bar_tap(parent, pos, nm, facing)

static func next_tap_name(main: Node) -> String:
	var hi := 0
	for t in main.get_tree().get_nodes_in_group("tap_handles"):
		var digits := ""
		for ch in str(t.name):
			if ch >= "0" and ch <= "9":
				digits += ch
		if digits != "":
			hi = maxi(hi, int(digits))
	return "TapHandle%d" % (hi + 1)

# ── placement mode ────────────────────────────────────────────────────────────
static func open_add_tap(main: Node) -> TapLayout:
	var gm := main.get_node_or_null("/root/GameManager")
	var why := cant_add_reason(main)
	if why != "":
		if gm and gm.has_method("show_toast"):
			gm.show_toast(why, 3.5)
		return null
	# Under World/Taproom: slots, taps and this ghost all work in ROOM-LOCAL coords (the
	# room is turned so the tap wall is the east wall — TaproomView).
	var host := main.get_node_or_null("World/Taproom")
	if host == null:
		host = main.get_node_or_null("World")
	var tl := TapLayout.new()
	tl.name = "TapPlacer"
	tl.z_index = 200
	(host if host else main).add_child(tl)
	return tl

## "" when the player can afford a new tap, else why not.
static func cant_add_reason(main: Node) -> String:
	var eco := main.get_node_or_null("/root/EconomyManager")
	if eco and not eco.can_afford(TAP_COST):
		return "A new tap costs $%d." % int(TAP_COST)
	var fi := main.get_node_or_null("/root/FloorInventory")
	if fi and int(fi.in_storage("tap_handle")) <= 0:
		return "You need a Tap Handle — make one at the woodworking bench."
	return ""

var _slot: Dictionary = {}     # {pos, facing, ok, why}
var _hint: CanvasLayer = null
var _hint_lbl: Label = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.has_method("clear"):
		ms.clear()
	_hint = CanvasLayer.new()
	_hint.layer = 90
	add_child(_hint)
	_hint_lbl = Label.new()
	_hint_lbl.add_theme_font_size_override("font_size", 15)
	_hint_lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.8))
	_hint_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_hint_lbl.add_theme_constant_override("outline_size", 4)
	_hint_lbl.position = Vector2(24, 24)
	_hint.add_child(_hint_lbl)
	_update(get_local_mouse_position())

func _process(_d: float) -> void:
	_update(get_local_mouse_position())   # room-local

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			_try_place()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			queue_free()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_try_place()

func _update(mouse: Vector2) -> void:
	_slot = best_slot(get_tree().current_scene, mouse)
	var txt := "Add a tap: $%d + 1 Tap Handle.  Point at the tap wall or the patio container bar.  Click to place · right-click / Esc to cancel" % int(TAP_COST)
	if not _slot.is_empty() and not bool(_slot["ok"]):
		txt += "\n" + str(_slot["why"])
	_hint_lbl.text = txt
	queue_redraw()

func _draw() -> void:
	if _slot.is_empty():
		return
	var r: Rect2 = footprint(_slot["pos"], _slot["facing"])
	var col := Color(0.3, 0.85, 0.35, 0.45) if bool(_slot["ok"]) else Color(0.9, 0.25, 0.2, 0.45)
	draw_rect(r, col)
	draw_rect(r, Color(col, 0.95), false, 2.0)
	var arrow_from: Vector2 = r.get_center()
	var dir := Vector2(0, 1)
	match str(_slot["facing"]):
		"east": dir = Vector2(1, 0)
		"west": dir = Vector2(-1, 0)
	draw_line(arrow_from, arrow_from + dir * 30.0, Color(1, 1, 1, 0.9), 2.0)   # which way it faces

func _try_place() -> void:
	if _slot.is_empty() or not bool(_slot["ok"]):
		return
	var main := get_tree().current_scene
	var why := cant_add_reason(main)
	var gm := get_node_or_null("/root/GameManager")
	if why != "":
		if gm and gm.has_method("show_toast"):
			gm.show_toast(why, 3.5)
		return
	get_node("/root/EconomyManager").spend_money(TAP_COST)
	get_node("/root/FloorInventory").place_one("tap_handle")   # storage → placed on the new tap
	var nm := next_tap_name(main)
	var taproom := main.get_node("World/Taproom")
	TapHandleTaproom_spawn(taproom, _slot["pos"], nm, _slot["facing"])
	var fm := get_node_or_null("/root/FixtureMover")
	if fm:
		fm.added_taps.append({"x": _slot["pos"].x, "y": _slot["pos"].y, "facing": _slot["facing"], "name": nm})
	if gm and gm.has_method("show_toast"):
		gm.show_toast("New tap added (%s) — load a keg into it to pour." % nm, 3.0)
	queue_free()

# ── slots ─────────────────────────────────────────────────────────────────────
## World footprint of a tap at pos with that facing.
static func footprint(pos: Vector2, facing: String) -> Rect2:
	match facing:
		"east": return Rect2(pos.x, pos.y - 25.0, SIDE_DEPTH, 50.0)
		"west": return Rect2(pos.x - SIDE_DEPTH, pos.y - 25.0, SIDE_DEPTH, 50.0)
	return Rect2(pos + BACK_FOOT.position, BACK_FOOT.size)

## Every wall slot a tap could go: back-wall row, east wall, cold room's east wall.
static func all_slots(main: Node) -> Array:
	var out: Array = []
	var x := BACK_X
	while x <= TAPROOM.end.x - 25.0:
		out.append({"pos": Vector2(x, BACK_Y), "facing": "south"})
		x += SPACING
	# the patio container bar's front (user 12-04): 6 more bays, same taps
	var ps := main.get_node_or_null("/root/PatioState")
	if ps:
		for k in int(ps.TAP_SLOTS):
			out.append({"pos": Vector2(float(ps.TAP_X0) + float(ps.TAP_DX) * k, float(ps.CONTAINER_FRONT_Y)), "facing": "south"})
	if not SIDE_WALLS_ENABLED:
		return out
	var y := 95.0
	while y <= TAPROOM.end.y - 30.0:
		out.append({"pos": Vector2(EAST_WALL_X, y), "facing": "west"})
		y += SPACING
	var sg := main.get_node_or_null("/root/SiteGrid")
	if sg and sg.get("cold_rect") is Array and (sg.cold_rect as Array).size() == 4:
		var cr: Array = sg.cold_rect
		var cold := Rect2(float(cr[0]), float(cr[1]), float(cr[2]), float(cr[3]))
		var wx: float = cold.end.x + 6.0               # outside face of the cold wall
		if wx > TAPROOM.position.x:
			y = cold.position.y + 75.0
			while y <= cold.end.y - 25.0:
				out.append({"pos": Vector2(wx, y), "facing": "east"})
				y += SPACING
	return out

static func best_slot(main: Node, near: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 140.0
	for s in all_slots(main):
		var d: float = footprint(s["pos"], s["facing"]).get_center().distance_to(near)
		if d < best_d:
			best_d = d
			best = s
	if best.is_empty():
		return best
	var why := blocked_reason(main, best["pos"], best["facing"])
	best["ok"] = why == ""
	best["why"] = why
	return best

## "" when nothing is in the way of a tap there.
static func blocked_reason(main: Node, pos: Vector2, facing: String) -> String:
	var r := footprint(pos, facing).grow(-1.0)
	for t in main.get_tree().get_nodes_in_group("tap_handles"):
		var tf := footprint((t as Node2D).position, str(t.get("bb_facing")) if t.get("bb_facing") != null else "south")
		if tf.grow(-1.0).intersects(r):
			return "There's already a tap there."
	for n in ["World/Taproom/GlassStorage", "World/Taproom/Dishwasher", "World/Taproom/BarCounter"]:
		var node := main.get_node_or_null(n) as Node2D
		if node == null:
			continue
		var v := node.get_node_or_null("Visual") as Control
		if v and Rect2(node.position + v.position, v.size).intersects(r):   # room-local
			return "%s is in the way — move it first." % str(node.name).replace("Dishwasher", "Glass Sink")
	var player := main.find_child("Player", true, false) as Node2D
	var room := main.get_node_or_null("World/Taproom") as Node2D
	if player and r.grow(10.0).has_point(room.to_local(player.global_position) if room else player.global_position):
		return "Step out of the way first."
	return ""
