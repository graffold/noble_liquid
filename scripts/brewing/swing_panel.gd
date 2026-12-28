# swing_panel.gd
# A floor-mounted transfer panel endpoint. Two SwingPanels placed in the same
# "pair group" automatically connect via an overhead pipe visual.
#
# Hose connection works exactly like fermentor/BBT:
#   • Open the panel menu → click "Attach Hose" on a pathway
#   • HoseDrag starts from that pathway's TankValve
#   • Walk to another panel/vessel — "Attach to [name]" button appears
#   • E / click button → valve picker lets player choose target pathway
#   • A ground hose is laid and the valve turns green
#
# ─────────────────────────────────────────────────────────────────────────────
extends StaticBody2D
class_name SwingPanel

signal valve_toggled(pathway_index: int, is_open: bool)

# ── Config ────────────────────────────────────────────────────────────────────
@export var panel_name: String = "Swing Panel"

## 1–8 pathways (= number of valve ports on each face)
@export_range(1, 8) var pathway_count: int = 2

## Orientation of the two uprights.
## NORTH_SOUTH → frame runs top-to-bottom on screen (valves face south)
## EAST_WEST   → frame runs left-to-right (valves face east)
@export_enum("North/South", "East/West") var orientation: int = 0

## Pair ID — two panels sharing the same non-empty string are linked.
## The overhead pipe is drawn between them automatically.
@export var pair_id: String = ""

# ── Internal ──────────────────────────────────────────────────────────────────
var _valves: Array[TankValve] = []       # index 0 = pathway 1
var _valve_open: Array[bool]  = []       # open/close flow-control state
var _partner: SwingPanel = null          # the other end of this pair
var _area: Area2D = null
var _player_inside: bool = false

# Visual sizing — scaled to real-world brewery proportions.
# Player is 56px = 6ft  →  1ft ≈ 9.33px
# Panel target: 4ft tall (37px) × 3ft wide minimum (28px for 2-way)
const FRAME_THICK : float = 4.0
const VALVE_SIZE  : float = 8.0
const VALVE_GAP   : float = 2.0

# ─────────────────────────────────────────────────────────────────────────────
# Lifecycle
# ─────────────────────────────────────────────────────────────────────────────

func _ready() -> void:
	add_to_group("swing_panels")
	_init_valve_states()
	_spawn_visual_and_col()
	_spawn_valves()
	_create_proximity_area()
	call_deferred("_find_partner")
	print("[SwingPanel] '%s' ready — %d pathways, pair_id='%s'" % [panel_name, pathway_count, pair_id])


func _spawn_visual_and_col() -> void:
	var sz := _get_frame_size()
	var vis := ColorRect.new()
	vis.name         = "Visual"
	vis.size         = sz
	vis.position     = -sz * 0.5
	vis.color        = Color(0, 0, 0, 0)
	vis.visible      = false
	vis.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vis)

	var col_node  := CollisionShape2D.new()
	col_node.name  = "Col"
	var shape      := RectangleShape2D.new()
	shape.size     = sz
	col_node.shape = shape
	add_child(col_node)


func _init_valve_states() -> void:
	_valve_open.clear()
	for i in pathway_count:
		_valve_open.append(false)


# ─────────────────────────────────────────────────────────────────────────────
# Visual
# ─────────────────────────────────────────────────────────────────────────────

func _get_frame_size() -> Vector2:
	var face_w := pathway_count * (VALVE_SIZE + VALVE_GAP) + VALVE_GAP + FRAME_THICK * 2
	var face_h := 29.0 + FRAME_THICK * 2
	return Vector2(face_w, face_h)


func _draw() -> void:
	var sz := _get_frame_size()
	var hw := sz.x * 0.5
	var hh := sz.y * 0.5

	draw_rect(Rect2(-hw + 3, -hh + 3, sz.x, sz.y), Color(0, 0, 0, 0.45), true, 0, true)

	var top_bar := Rect2(-hw, -hh, sz.x, FRAME_THICK)
	draw_rect(top_bar, Color(0.22, 0.30, 0.38), true)
	draw_rect(top_bar, Color(0.38, 0.56, 0.70), false, 1.5)
	var hash_count := int(sz.x / 18.0)
	for i in hash_count:
		var hx := -hw + 10 + i * 18.0
		draw_line(Vector2(hx, -hh), Vector2(hx - 6, -hh + FRAME_THICK), Color(0.29, 0.44, 0.56), 1.2)

	draw_rect(Rect2(-hw, -hh, FRAME_THICK, sz.y), Color(0.22, 0.30, 0.38), true)
	draw_rect(Rect2(-hw, -hh, FRAME_THICK, sz.y), Color(0.38, 0.56, 0.70), false, 1.5)
	draw_rect(Rect2(hw - FRAME_THICK, -hh, FRAME_THICK, sz.y), Color(0.22, 0.30, 0.38), true)
	draw_rect(Rect2(hw - FRAME_THICK, -hh, FRAME_THICK, sz.y), Color(0.38, 0.56, 0.70), false, 1.5)

	var bot_bar := Rect2(-hw, hh - FRAME_THICK, sz.x, FRAME_THICK)
	draw_rect(bot_bar, Color(0.22, 0.30, 0.38), true)
	draw_rect(bot_bar, Color(0.38, 0.56, 0.70), false, 1.5)

	draw_rect(Rect2(-hw - 4, hh - 4, FRAME_THICK + 8, 8), Color(0.16, 0.20, 0.26), true)
	draw_rect(Rect2(hw - FRAME_THICK - 4, hh - 4, FRAME_THICK + 8, 8), Color(0.16, 0.20, 0.26), true)

	if _partner != null and is_instance_valid(_partner):
		_draw_overhead_pipe()

	if not PhotoCamera.hide_tags:     # the camera keeps name tags out of photos
		draw_string(ThemeDB.fallback_font, Vector2(-hw + 4, -hh - 5), panel_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.79, 0.56, 0.16))


func _draw_overhead_pipe() -> void:
	var my_top    := to_local(global_position + Vector2(0, -_get_frame_size().y * 0.5))
	var their_top := to_local(_partner.global_position + Vector2(0, -_partner._get_frame_size().y * 0.5))

	var total_len := my_top.distance_to(their_top)
	var dir       := (their_top - my_top).normalized()
	var dash_len  := 14.0
	var gap_len   := 6.0
	var dist      := 0.0
	while dist < total_len:
		var seg_end := minf(dist + dash_len, total_len)
		draw_line(my_top + dir * dist, my_top + dir * seg_end, Color(0.42, 0.56, 0.50), 3.5)
		dist += dash_len + gap_len

	var hash_step := 40.0
	dist = hash_step
	while dist < total_len - hash_step:
		var mid  := my_top + dir * dist
		var perp := Vector2(-dir.y, dir.x)
		draw_line(mid + perp * 5 + dir * 5, mid - perp * 5 - dir * 5, Color(0.30, 0.44, 0.38), 1.2)
		dist += hash_step


# ─────────────────────────────────────────────────────────────────────────────
# Valve spawning
# ─────────────────────────────────────────────────────────────────────────────

func _spawn_valves() -> void:
	for v in _valves:
		if is_instance_valid(v):
			v.queue_free()
	_valves.clear()

	var sz         := _get_frame_size()
	var hw         := sz.x * 0.5
	var hh         := sz.y * 0.5
	var face_y     := hh + 3.0
	var face_start := -hw + FRAME_THICK + VALVE_GAP
	var step       := VALVE_SIZE + VALVE_GAP

	for i in pathway_count:
		var v := TankValve.new()
		v.plain_box      = true
		v.name          = "Valve_%d" % (i + 1)
		v.valve_id      = "pathway_%d" % (i + 1)
		v.valve_size    = VALVE_SIZE
		v.valve_offset  = Vector2(face_start + i * step + VALVE_SIZE * 0.5, face_y)
		v.color_normal  = _pathway_color(i)
		v.color_connected = _pathway_color(i).lightened(0.3)
		add_child.call_deferred(v)
		v.valve_clicked.connect(_on_valve_clicked.bind(i))
		_valves.append(v)

	queue_redraw()


func _pathway_color(idx: int) -> Color:
	const COLORS := [
		Color(0.78, 0.56, 0.16),
		Color(0.30, 0.61, 0.25),
		Color(0.25, 0.50, 0.80),
		Color(0.70, 0.25, 0.70),
		Color(0.80, 0.28, 0.28),
		Color(0.22, 0.72, 0.72),
		Color(0.85, 0.65, 0.10),
		Color(0.55, 0.55, 0.55),
	]
	return COLORS[idx % COLORS.size()]


## Public accessor used by HoseDrag to get the TankValve node for a pathway.
func get_valve_node(idx: int) -> TankValve:
	if idx < 0 or idx >= _valves.size():
		return null
	return _valves[idx]


## Static utility: given a node that might be a SwingPanel (found at the end of a
## ground hose scan), traces through the partner panel and returns the real vessel
## on the far side.  `from_valve_id` narrows the match to the same pathway; pass ""
## to return the first non-panel endpoint found.
## All vessel interaction scripts call this so that BBT→PanelA→PanelB→CanLine,
## Brewhouse→PanelA→PanelB→FV, etc. are fully transparent.
static func resolve_endpoint(node: Node, from_valve_id: String = "") -> Node:
	if not (node is SwingPanel):
		return node
	var panel := node as SwingPanel
	if panel._partner == null or not is_instance_valid(panel._partner):
		return node
	var tree := panel.get_tree()
	if tree == null:
		return node
	for hose in tree.get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		var src: Node = hose.get("source_owner")
		var tgt: Node = hose.get("target_owner")
		if src == panel._partner:
			if tgt == null or tgt is SwingPanel:
				continue
			if from_valve_id == "":
				return tgt
			var sv = hose.get("source_valve")
			if sv != null and sv.get("valve_id") == from_valve_id:
				return tgt
		elif tgt == panel._partner:
			if src == null or src is SwingPanel:
				continue
			if from_valve_id == "":
				return src
			var tv = hose.get("target_valve")
			if tv != null and tv.get("valve_id") == from_valve_id:
				return src
	return node


## Returns the HoseSystem port ID registered for the matching valve on the partner panel.
## Called by HoseSystem._find_sibling_port() so that trace_path() can cross the panel pair
## gap transparently — e.g. BBT1→PanelA(valve)→[bridge]→PanelB(valve)→CanLine.
func get_partner_hose_port_id(my_valve_id: String) -> String:
	if _partner == null or not is_instance_valid(_partner):
		return ""
	var hs = get_node_or_null("/root/HoseSystem")
	if hs == null:
		return ""
	for port_id in hs.ports:
		var port = hs.ports[port_id]
		if port.owner_node == _partner and port.valve_id == my_valve_id:
			return port_id
	return ""


# ─────────────────────────────────────────────────────────────────────────────
# Partner / overhead pipe
# ─────────────────────────────────────────────────────────────────────────────

func _find_partner() -> void:
	if pair_id.is_empty():
		return
	for node in get_tree().get_nodes_in_group("swing_panels"):
		var sp := node as SwingPanel
		if sp == null or sp == self:
			continue
		if sp.pair_id == pair_id:
			_partner = sp
			sp._partner = self
			queue_redraw()
			sp.queue_redraw()
			print("[SwingPanel] Paired '%s' ↔ '%s'" % [panel_name, sp.panel_name])
			return


# ─────────────────────────────────────────────────────────────────────────────
# Valve open / close (flow-control state — separate from hose connection)
# ─────────────────────────────────────────────────────────────────────────────

func open_valve(idx: int) -> bool:
	if idx < 0 or idx >= pathway_count:
		return false
	_valve_open[idx] = true
	if idx < _valves.size() and is_instance_valid(_valves[idx]):
		_valves[idx].is_open = true
		_valves[idx].queue_redraw()
	valve_toggled.emit(idx, true)
	return true


func close_valve(idx: int) -> bool:
	if idx < 0 or idx >= pathway_count:
		return false
	_valve_open[idx] = false
	if idx < _valves.size() and is_instance_valid(_valves[idx]):
		_valves[idx].is_open = false
		_valves[idx].queue_redraw()
	valve_toggled.emit(idx, false)
	return true


func is_pathway_active(idx: int) -> bool:
	if idx < 0 or idx >= _valve_open.size() or not _valve_open[idx]:
		return false
	if _partner == null or not is_instance_valid(_partner):
		return false
	return idx < _partner._valve_open.size() and _partner._valve_open[idx]


# ─────────────────────────────────────────────────────────────────────────────
# Hose — uses the real HoseDrag system (same as FMT / BBT)
# ─────────────────────────────────────────────────────────────────────────────

## Start a HoseDrag from pathway idx's valve.
func _start_hose_drag_from_valve(idx: int) -> void:
	if idx >= _valves.size() or not is_instance_valid(_valves[idx]):
		push_warning("[SwingPanel] Valve %d not ready yet" % idx)
		return
	var valve := _valves[idx]
	if valve.port_connected:
		return   # already has a hose

	# Cancel any other active drag
	HoseDrag.cancel_all_active(get_tree())

	var drag := HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(valve, self)
	print("[SwingPanel] '%s' started hose drag from pathway %d" % [panel_name, idx + 1])


## Disconnect the hose on pathway idx (finds the HoseGround node and removes it).
func _disconnect_valve(idx: int) -> void:
	if idx >= _valves.size() or not is_instance_valid(_valves[idx]):
		return
	var target_valve := _valves[idx]
	var ground_hoses := get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_valve == target_valve or hose.target_valve == target_valve:
			hose.disconnect_hose()
			print("[SwingPanel] '%s' disconnected hose on pathway %d" % [panel_name, idx + 1])
			return
	# Fallback: just clear the valve flag
	target_valve.detach_hose()


func _port_occupied(idx: int) -> bool:
	if idx >= _valves.size() or not is_instance_valid(_valves[idx]):
		return false
	return _valves[idx].port_connected


# ─────────────────────────────────────────────────────────────────────────────
# Interaction
# ─────────────────────────────────────────────────────────────────────────────

func _create_proximity_area() -> void:
	_area = Area2D.new()
	_area.name = "SwingPanelArea"
	_area.input_pickable = true
	_area.collision_layer = 0
	_area.collision_mask = 1
	var col   := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = _get_frame_size() + Vector2(20, 30)
	col.shape  = shape
	_area.add_child(col)
	add_child.call_deferred(_area)
	_area.body_entered.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = true
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.register(self, self, panel_name)
	)
	_area.body_exited.connect(func(b):
		if b is CharacterBody2D:
			_player_inside = false
			var vim = get_node_or_null("/root/VesselInteractionManager")
			if vim:
				vim.unregister(self)
	)
	_area.input_event.connect(_on_area_input_event)


func _on_valve_clicked(_v: TankValve, _pathway_idx: int) -> void:
	if _any_menu_open():
		return
	# During a hose drag, let HoseDrag handle it via the Attach button
	if HoseDrag.find_active(get_tree()) != null:
		return
	_open_menu()


func _on_area_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _any_menu_open():
			return
		if HoseDrag.find_active(get_tree()) != null:
			return
		_open_menu()


func interact_from_manager() -> void:
	if _any_menu_open():
		return
	_open_menu()


# ─────────────────────────────────────────────────────────────────────────────
# Menu
# ─────────────────────────────────────────────────────────────────────────────

func _open_menu(highlight_idx: int = -1) -> void:
	if _any_menu_open():
		return

	var layer := CanvasLayer.new()
	layer.name = "SwingPanelMenu"
	layer.layer = 90
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right  = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter  = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel_h := 130 + pathway_count * 60
	var popup := PanelContainer.new()
	popup.custom_minimum_size = Vector2(460, panel_h)
	popup.anchor_left   = 0.5;  popup.anchor_top    = 0.5
	popup.anchor_right  = 0.5;  popup.anchor_bottom = 0.5
	popup.offset_left   = -230; popup.offset_top    = -panel_h / 2
	popup.offset_right  =  230; popup.offset_bottom =  panel_h / 2
	layer.add_child(popup)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	popup.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = panel_name
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Partner status
	var partner_lbl := Label.new()
	if _partner != null and is_instance_valid(_partner):
		partner_lbl.text = "Paired with: %s" % _partner.panel_name
		partner_lbl.add_theme_color_override("font_color", Color(0.4, 0.85, 0.4))
	else:
		partner_lbl.text = "⚠  No partner panel (pair_id: '%s')" % pair_id
		partner_lbl.add_theme_color_override("font_color", Color(0.85, 0.55, 0.20))
	partner_lbl.add_theme_font_size_override("font_size", 11)
	partner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(partner_lbl)

	vbox.add_child(HSeparator.new())

	# One row per pathway
	for i in pathway_count:
		var active    := is_pathway_active(i)
		var my_open: bool = i < _valve_open.size() and _valve_open[i]
		var occupied  := _port_occupied(i)
		var capture_i := i

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)

		# Color swatch
		var swatch := ColorRect.new()
		swatch.color = _pathway_color(i)
		swatch.custom_minimum_size = Vector2(10, 30)
		hbox.add_child(swatch)

		# Status label
		var lbl := Label.new()
		lbl.text = "Pathway %d" % (i + 1)
		if active:
			lbl.text += "  ▶ FLOW"
			lbl.add_theme_color_override("font_color", Color(0.4, 0.95, 0.4))
		elif occupied:
			lbl.text += "  (hose connected)"
			lbl.add_theme_color_override("font_color", Color(0.55, 0.75, 0.85))
		else:
			lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(lbl)

		# Valve open/close toggle
		var valve_btn := Button.new()
		valve_btn.text = "Close" if my_open else "Open"
		valve_btn.custom_minimum_size = Vector2(58, 28)
		valve_btn.pressed.connect(func():
			if capture_i < _valve_open.size() and _valve_open[capture_i]:
				close_valve(capture_i)
			else:
				open_valve(capture_i)
			_close_menu(layer)
			_open_menu(capture_i)
		)
		hbox.add_child(valve_btn)

		# Hose button
		var hose_btn := Button.new()
		if occupied:
			hose_btn.text = "Disconnect"
			hose_btn.add_theme_color_override("font_color", Color(0.90, 0.35, 0.35))
			hose_btn.pressed.connect(func():
				_disconnect_valve(capture_i)
				_close_menu(layer)
				_open_menu(capture_i)
			)
		else:
			hose_btn.text = "Attach Hose"
			hose_btn.pressed.connect(func():
				_close_menu(layer)
				_start_hose_drag_from_valve(capture_i)
			)
		hose_btn.custom_minimum_size = Vector2(108, 28)
		hbox.add_child(hose_btn)

		vbox.add_child(hbox)

	vbox.add_child(HSeparator.new())

	var hint := Label.new()
	hint.text = "Attach a hose, then open matching valve numbers on both panels to start flow."
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.50, 0.45, 0.35))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func(): _close_menu(layer))
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


func _close_menu(layer: CanvasLayer) -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	layer.queue_free()


func _any_menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	var scene = get_tree().current_scene
	if scene == null:
		return false
	return scene.find_child("SwingPanelMenu", true, false) != null
