# visual_valve_manager.gd — Visual pipeline diagram for valve control
# Walks the actual parts graph (connected_to_part links) to build a branching
# layout that matches the real 3D pipeline. T-fittings and cross-fittings
# create visible branches going downward.
#
# VESSEL VALVE: The vessel's own valve is drawn between the tank icon and the
# first part. Players can click it to open/close, blocking all downstream flow.
#
# FLOW ARROWS: Traces flow from the vessel outward. Arrows show where liquid
# will travel based on which valves are open. Closed valves block flow and
# show a red X. When you toggle a valve the arrows update instantly.
#
# DUAL-PATHWAY WARNING: If flow reaches multiple end-of-line destinations at
# once, all flow arrows turn yellow and a warning appears: "Beer is flowing
# to multiple destinations!"
#
# Used by FermentorInteraction and BrightTankInteraction popups.
extends Control
class_name VisualValveManager

signal valve_changed(part, is_now_open: bool)
signal vessel_valve_changed(is_now_open: bool)

## All parts passed in (flat list, used for open_all / close_all)
var _all_parts: Array = []
## Which parts are toggleable (valves / drains)
var _valve_set: Dictionary = {}  # instance_id -> true
## Vessel label (e.g. "FMT" or "BT")
var _vessel_label: String = "Vessel"

## The vessel's TankValve node (passed via setup). Can be null if none.
var _vessel_valve = null
## Clickable rect for the vessel valve in the diagram
var _vessel_valve_rect: Rect2 = Rect2()
## Whether the vessel valve area is hovered
var _vessel_valve_hovered: bool = false

## Layout results built by _build_layout()
## Each entry: { "part": Node, "x": float, "y": float, "index": int }
var _layout_nodes: Array = []
## Pipe segments to draw.
## { "from": Vector2, "to": Vector2, "vertical": bool,
##   "from_part_id": int, "to_part_id": int }
## from_part_id = -1 means the pipe comes from the vessel valve.
## to_part_id = -1 means a stub at the end of a pathway.
var _pipe_segments: Array = []
## Bounding rects for click detection: { "rect": Rect2, "index": int }
var _part_rects: Array = []
## Hovered layout index (-1 = none)
var _hovered_index: int = -1

## Flow state — recomputed whenever a valve is toggled
## _flow_reaches: flow arrives at this part (even if it's a closed valve)
## _flow_passes: flow passes THROUGH this part (reaches + part allows flow)
var _flow_reaches: Dictionary = {}  # instance_id -> true
var _flow_passes: Dictionary = {}   # instance_id -> true
## True when flow reaches multiple end-of-line parts at once
var _multi_path_warning: bool = false
## Number of places wort can actually LEAVE the pipeline (drain, FV, keg, open
## stub). 0 = fully blocked = the pump is dead-heading.
var _active_exits: int = 0

## Root part (closest to vessel) — stored for flow recomputation
var _root_part = null
var _root_entry_port: int = -1
var _part_id_set: Dictionary = {}

# ─── Layout Constants (base values, multiplied by display_scale) ─────────

const _BASE_PART_SPACING := 80.0
const _BASE_PART_W := 44.0
const _BASE_PART_H := 34.0
const _BASE_VALVE_ICON_W := 30.0
const _BASE_VALVE_ICON_H := 24.0
const _BASE_BRANCH_SPACING := 80.0
const _BASE_PIPE_THICK := 4.0
const _BASE_VESSEL_W := 50.0
const _BASE_VESSEL_H := 60.0
const _BASE_LABEL_FONT_SIZE := 11
const _BASE_MARGIN_LEFT := 20.0
const _BASE_MARGIN_TOP := 10.0
const _BASE_ARROW_SPACING := 28.0
const _BASE_ARROW_SIZE := 5.0

## Display scale factor — set > 1.0 to draw the diagram bigger.
## Must be set BEFORE calling setup().
var display_scale: float = 1.0

# Scaled values (computed in setup / _apply_scale)
var PART_SPACING: float = 80.0
var PART_W: float = 44.0
var PART_H: float = 34.0
var VALVE_ICON_W: float = 30.0
var VALVE_ICON_H: float = 24.0
var BRANCH_SPACING: float = 80.0
var PIPE_THICK: float = 4.0
var VESSEL_W: float = 50.0
var VESSEL_H: float = 60.0
var LABEL_FONT_SIZE: int = 11
var MARGIN_LEFT: float = 20.0
var MARGIN_TOP: float = 10.0
var ARROW_SPACING: float = 28.0
var ARROW_SIZE: float = 5.0

func _apply_scale() -> void:
	var s: float = display_scale
	PART_SPACING = _BASE_PART_SPACING * s
	PART_W = _BASE_PART_W * s
	PART_H = _BASE_PART_H * s
	VALVE_ICON_W = _BASE_VALVE_ICON_W * s
	VALVE_ICON_H = _BASE_VALVE_ICON_H * s
	BRANCH_SPACING = _BASE_BRANCH_SPACING * s
	PIPE_THICK = _BASE_PIPE_THICK * s
	VESSEL_W = _BASE_VESSEL_W * s
	VESSEL_H = _BASE_VESSEL_H * s
	LABEL_FONT_SIZE = int(_BASE_LABEL_FONT_SIZE * s)
	MARGIN_LEFT = _BASE_MARGIN_LEFT * s
	MARGIN_TOP = _BASE_MARGIN_TOP * s
	ARROW_SPACING = _BASE_ARROW_SPACING * s
	ARROW_SIZE = _BASE_ARROW_SIZE * s

# ─── Colors ──────────────────────────────────────────────────────────────

const PIPE_COLOR := Color(0.45, 0.47, 0.50)
const PIPE_LINE_COLOR := Color(0.35, 0.37, 0.40)
const VESSEL_COLOR := Color(0.40, 0.45, 0.52)
const VESSEL_OUTLINE := Color(0.30, 0.34, 0.40)
const NEUTRAL_COLOR := Color(0.50, 0.52, 0.56)
const VALVE_OPEN := Color(0.30, 0.75, 0.40)
const VALVE_CLOSED := Color(0.75, 0.28, 0.22)
const HOVER_GLOW := Color(0.90, 0.80, 0.35, 0.25)
const TEXT_COLOR := Color(0.85, 0.82, 0.75)
const TEXT_DIM := Color(0.60, 0.58, 0.52)

const FLOW_ACTIVE_COLOR := Color(0.25, 0.85, 0.45, 0.85)
const FLOW_WARN_COLOR := Color(0.90, 0.80, 0.20, 0.85)     # Yellow for multi-path
const FLOW_INACTIVE_COLOR := Color(0.45, 0.43, 0.40, 0.30)
const FLOW_BLOCKED_COLOR := Color(0.90, 0.20, 0.15, 0.80)
const FLOW_PIPE_ACTIVE := Color(0.25, 0.70, 0.40, 0.35)
const FLOW_PIPE_WARN := Color(0.80, 0.70, 0.15, 0.35)      # Yellow pipe highlight
const FLOW_PIPE_INACTIVE := Color(0.40, 0.38, 0.36, 0.15)
const WARN_TEXT_COLOR := Color(0.95, 0.80, 0.15)

# ─── KO view: beer comes IN from a kettle hose and goes INTO the tank ──────

var _src_vessel: Node = null          # boil kettle / whirlpool feeding the parts
var _src_part = null                  # the part the kettle hose plugs into
var _src_port: int = -1
var _dest_label: String = ""          # "FMT #4"
var _dest_valve = null                # the tank's own valve (TankValve)
var _dest_part = null                 # the part plugged into the tank
var _dest_port: int = -1
var _dest_valve_rect: Rect2 = Rect2()
var _dest_tank_rect: Rect2 = Rect2()
var _dest_valve_hovered: bool = false
var _dest_placed: bool = false
## KO view: pump + heat exchanger between the kettle valve and the hose.
var _pump_rect: Rect2 = Rect2()
var _hx_rect: Rect2 = Rect2()
var pump_pct: float = 0.0           # set by the HX controls on the same screen
var hx_out_f: float = -1.0          # wort temp out of the HX (-1 = not running)
## KO: what is in the line (water → wort colour; a = 0 = nothing flowing)
var liquid_color: Color = Color(0, 0, 0, 0)
var liquid_state: String = ""
## KO: what the D-pad / arrow picker has picked (part, kettle valve, tank valve)
var picked: Node = null
## KO levels 0..1 (-1 = not shown): the kettle empties, the tank fills
var kettle_level: float = -1.0
var tank_level: float = -1.0
var wort_color: Color = Color(0.86, 0.55, 0.16)
## KO: colour of what pours out of a drain hose / open valve end (a = 0: none)
var spill_color: Color = Color(0, 0, 0, 0)
var _pump_ang: float = 0.0
var _pump_last_ms: int = 0

## Call BEFORE setup(): lay the diagram out from the kettle (left) through the
## parts into the tank (right) — the way the beer actually goes in a knockout.
func set_ko_source(src_vessel: Node, src_valve, src_part, src_port: int,
		dest_label: String, dest_valve, dest_part, dest_port: int) -> void:
	_src_vessel = src_vessel
	_vessel_valve = src_valve
	_src_part = src_part
	_src_port = src_port
	_dest_label = dest_label
	_dest_valve = dest_valve
	_dest_part = dest_part
	_dest_port = dest_port

func is_ko_view() -> bool:
	return _src_part != null and is_instance_valid(_src_part)

## The kettle / whirlpool hose that feeds these parts, if any:
## { vessel, valve, part, port } (empty when no kettle hose reaches them).
static func find_kettle_feed(parts: Array, tree: SceneTree) -> Dictionary:
	var ids: Dictionary = {}
	for p in parts:
		if is_instance_valid(p):
			ids[p.get_instance_id()] = true
	for h in tree.get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(h):
			continue
		for side in [["source_owner", "source_valve", "target_owner", "target_valve"],
				["target_owner", "target_valve", "source_owner", "source_valve"]]:
			var v = h.get(side[0])
			var vv = h.get(side[1])
			var pv = h.get(side[3])
			if v == null or not (v is Vessel) or not (str(v.vessel_key) in ["boil_kettle", "whirlpool"]):
				continue
			if pv is PartPortProxy and pv.owner_part != null and ids.has(pv.owner_part.get_instance_id()):
				if vv == null or not is_instance_valid(vv):
					vv = v.get_node_or_null("OutputValve")
				return {"vessel": v, "valve": vv, "part": pv.owner_part, "port": pv.port_index}
	return {}


# ─── Setup ───────────────────────────────────────────────────────────────

## Call this before adding to tree.
## vessel_valve: the TankValve node on the vessel (can be null).
func setup(all_parts: Array, valve_parts: Array, vessel_label: String,
		vessel_valve = null) -> void:
	_vessel_label = vessel_label
	if not is_ko_view():
		_vessel_valve = vessel_valve
	else:
		_vessel_label = "Whirlpool" if str(_src_vessel.get("vessel_key")) == "whirlpool" else "Boil Kettle"
	_all_parts = all_parts.duplicate()
	_valve_set.clear()
	for vp in valve_parts:
		if is_instance_valid(vp) and str(vp.get("part_key")) != "drain_hose":   # no open/close of its own
			_valve_set[vp.get_instance_id()] = true

	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW

	# Apply display scale to layout constants
	_apply_scale()

	# Build the branching layout from the graph
	_build_layout()
	# Compute initial flow state
	_compute_flow()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

# ─── Graph Layout Builder ────────────────────────────────────────────────

func _build_layout() -> void:
	_layout_nodes.clear()
	_pipe_segments.clear()
	_root_part = null
	_part_id_set.clear()

	if _all_parts.is_empty():
		custom_minimum_size = Vector2(300, 120)
		return

	# Build a set of instance IDs for quick lookup
	for p in _all_parts:
		if is_instance_valid(p):
			_part_id_set[p.get_instance_id()] = p

	# KO view: start where the kettle hose plugs in.
	if is_ko_view() and _part_id_set.has(_src_part.get_instance_id()):
		_root_part = _src_part
		_root_entry_port = _src_port
	_dest_placed = false

	# Find the root part: the one with a port whose connected_to_part is null
	# or points outside our parts set (that port connects to the vessel).
	for p in ([] if _root_part != null else _all_parts):
		if not is_instance_valid(p):
			continue
		for pi in range(p.ports.size()):
			var connected = p.ports[pi].get("connected_to_part")
			if connected == null or not _part_id_set.has(connected.get_instance_id()):
				_root_part = p
				_root_entry_port = pi
				break
		if _root_part != null:
			break

	if _root_part == null:
		_root_part = _all_parts[0]
		_root_entry_port = 0

	# Layout x positions:
	# Vessel icon | pipe | vessel valve icon | pipe | first part | ...
	var visited: Dictionary = {}
	var main_row_y: float = 0.0
	var x_after_vessel: float = MARGIN_LEFT + VESSEL_W

	# Vessel valve position (between vessel and first part)
	var vv_x: float = x_after_vessel + 12.0
	var vv_center_x: float = vv_x + VALVE_ICON_W / 2.0
	_vessel_valve_rect = Rect2(vv_x, main_row_y - VALVE_ICON_H / 2.0, VALVE_ICON_W, VALVE_ICON_H)

	var start_x: float = vv_x + VALVE_ICON_W + 12.0 + (PART_SPACING - PART_W)
	# KO view: the wort pump and the heat exchanger sit between the kettle
	# valve and the hose (kettle → pump → HX → hose → parts → tank).
	var after_valve_id: int = -3
	if is_ko_view():
		var px: float = start_x
		_pump_rect = Rect2(px, main_row_y - PART_H / 2.0, PART_W, PART_H)
		var hx_x: float = px + PART_SPACING
		_hx_rect = Rect2(hx_x, main_row_y - PART_H * 0.8, PART_W * 1.3, PART_H * 1.6)
		_pipe_segments.append({"from": Vector2(vv_x + VALVE_ICON_W, main_row_y),
			"to": Vector2(px, main_row_y), "vertical": false, "from_part_id": -3, "to_part_id": -6})
		_pipe_segments.append({"from": Vector2(px + PART_W, main_row_y),
			"to": Vector2(hx_x, main_row_y), "vertical": false, "from_part_id": -6, "to_part_id": -7})
		start_x = hx_x + _hx_rect.size.x + (PART_SPACING - PART_W)
		_pipe_segments.append({"from": Vector2(_hx_rect.end.x, main_row_y),
			"to": Vector2(start_x, main_row_y), "vertical": false, "from_part_id": -7,
			"to_part_id": _root_part.get_instance_id()})
		after_valve_id = -99      # the plain valve → first part pipe is replaced

	# Pipe: vessel → vessel valve
	_pipe_segments.append({
		"from": Vector2(x_after_vessel, main_row_y),
		"to": Vector2(vv_x, main_row_y),
		"vertical": false,
		"from_part_id": -2,   # -2 = from vessel body (always has flow)
		"to_part_id": -3,     # -3 = vessel valve
	})
	# Pipe: vessel valve → first part (KO view: already laid via pump + HX)
	if after_valve_id == -3:
		_pipe_segments.append({
			"from": Vector2(vv_x + VALVE_ICON_W, main_row_y),
			"to": Vector2(start_x, main_row_y),
			"vertical": false,
			"from_part_id": -3,   # -3 = vessel valve
			"to_part_id": _root_part.get_instance_id(),
		})

	var walk_result = _walk_graph(_root_part, _root_entry_port, start_x, main_row_y, visited)
	var max_x: float = walk_result["max_x"]
	var max_y: float = walk_result["max_y"]
	var min_y: float = minf(walk_result.get("min_y", 0.0), 0.0)

	# Offset everything so it fits in the Control (room above for UP branches
	# and the vessel art, which is taller in the KO view)
	var top_margin: float = 30.0 + (VESSEL_H * 0.35 if is_ko_view() else 0.0)
	var bottom_margin: float = 45.0
	var y_shift: float = top_margin - min_y

	for node in _layout_nodes:
		node["y"] += y_shift
	for seg in _pipe_segments:
		seg["from"].y += y_shift
		seg["to"].y += y_shift
	_vessel_valve_rect.position.y += y_shift
	_pump_rect.position.y += y_shift
	_hx_rect.position.y += y_shift
	_dest_valve_rect.position.y += y_shift
	_dest_tank_rect.position.y += y_shift

	var total_w: float = max_x + PART_W + 40.0
	var total_h: float = max_y + y_shift + bottom_margin + PART_H
	custom_minimum_size = Vector2(maxf(total_w, 300.0), maxf(total_h, 140.0))

## Recursively walk the parts graph. Returns { max_x, max_y, min_y }.
## Fittings follow their REAL shape: the port straight across from where the
## flow comes in stays on the line; side ports branch UP or DOWN depending on
## which side of the run they're on (a cross = one up, one down).
func _walk_graph(part, entry_port: int, x: float, row_y: float,
		visited: Dictionary) -> Dictionary:
	if visited.has(part.get_instance_id()):
		return { "max_x": x, "max_y": row_y, "min_y": row_y }
	visited[part.get_instance_id()] = true

	var idx: int = _all_parts.find(part)
	_layout_nodes.append({ "part": part, "x": x, "y": row_y, "index": idx })

	var center_x: float = x + PART_W / 2.0
	var max_x: float = x + PART_W
	var max_y: float = row_y
	var min_y: float = row_y

	var exits: Array = []
	for pi in range(part.ports.size()):
		if pi == entry_port:
			continue
		if part == _dest_part and pi == _dest_port and not _dest_placed:
			exits.append({ "port_index": pi, "dest": true })
			continue
		var connected = part.ports[pi].get("connected_to_part")
		if connected != null and is_instance_valid(connected):
			if _part_id_set.has(connected.get_instance_id()) and not visited.has(connected.get_instance_id()):
				exits.append({ "port_index": pi, "connected_part": connected })

	# Which exit continues straight, which branch up / down (real geometry)
	var main_exit = null
	var up_exits: Array = []
	var down_exits: Array = []
	var pp: Array = []
	if part is Node2D:
		for lp in part._get_port_positions():
			pp.append((part as Node2D).to_global(lp) - (part as Node2D).global_position)
	var straight := Vector2.ZERO
	if entry_port >= 0 and entry_port < pp.size() and (pp[entry_port] as Vector2).length() > 0.01:
		straight = -(pp[entry_port] as Vector2).normalized()
	for ex in exits:
		var v := Vector2.ZERO
		if ex["port_index"] < pp.size():
			v = (pp[ex["port_index"]] as Vector2).normalized()
		if straight != Vector2.ZERO and v != Vector2.ZERO:
			if main_exit == null and v.dot(straight) > 0.7:
				main_exit = ex
			elif straight.cross(v) < 0.0:
				up_exits.append(ex)
			else:
				down_exits.append(ex)
		elif main_exit == null:
			main_exit = ex
		else:
			down_exits.append(ex)
	# No straight-through port (e.g. a tee entered by its branch): put the first
	# side on the line only when nothing would go above it.
	if main_exit == null and not down_exits.is_empty() and up_exits.is_empty():
		main_exit = down_exits.pop_front()

	if main_exit != null:
		var next_x: float = x + PART_SPACING
		var r: Dictionary = _place_exit(part, main_exit, Vector2(x + PART_W, row_y), next_x, row_y, visited)
		max_x = maxf(max_x, r["max_x"])
		max_y = maxf(max_y, r["max_y"])
		min_y = minf(min_y, r["min_y"])
	else:
		_pipe_segments.append({
			"from": Vector2(x + PART_W, row_y),
			"to": Vector2(x + PART_W + 15, row_y),
			"vertical": false,
			"from_part_id": part.get_instance_id(),
			"to_part_id": -1,
		})

	# Side branches: UP ones above everything drawn so far, DOWN ones below
	for dir in [-1, 1]:
		var list: Array = up_exits if dir < 0 else down_exits
		for bex in list:
			var branch_y: float = (min_y - BRANCH_SPACING) if dir < 0 else (max_y + BRANCH_SPACING)
			var to_id: int = bex["connected_part"].get_instance_id() if bex.has("connected_part") else -4
			var edge_y: float = row_y + dir * PART_H / 2.0
			_pipe_segments.append({
				"from": Vector2(center_x, edge_y),
				"to": Vector2(center_x, branch_y),
				"vertical": true,
				"from_part_id": part.get_instance_id(),
				"to_part_id": to_id,
			})
			var branch_start_x: float = center_x + PART_SPACING / 2.0
			var r2: Dictionary = _place_exit(part, bex, Vector2(center_x, branch_y), branch_start_x, branch_y, visited)
			max_x = maxf(max_x, r2["max_x"])
			max_y = maxf(max_y, r2["max_y"])
			min_y = minf(min_y, r2["min_y"])

	return { "max_x": max_x, "max_y": max_y, "min_y": min_y }


## Pipe from `from` to the next thing at (next_x, y): another part (walked on)
## or, in the KO view, the tank's valve + the tank itself.
func _place_exit(part, ex: Dictionary, from: Vector2, next_x: float, y: float,
		visited: Dictionary) -> Dictionary:
	if ex.get("dest", false):
		_dest_placed = true
		_pipe_segments.append({
			"from": from, "to": Vector2(next_x, y), "vertical": false,
			"from_part_id": part.get_instance_id(), "to_part_id": -4,
		})
		_dest_valve_rect = Rect2(next_x, y - VALVE_ICON_H / 2.0, VALVE_ICON_W, VALVE_ICON_H)
		var tank_x: float = next_x + VALVE_ICON_W + 24.0
		_pipe_segments.append({
			"from": Vector2(next_x + VALVE_ICON_W, y), "to": Vector2(tank_x, y), "vertical": false,
			"from_part_id": -4, "to_part_id": -5,
		})
		_dest_tank_rect = Rect2(tank_x, y - VESSEL_H / 2.0, VESSEL_W, VESSEL_H)
		return { "max_x": tank_x + VESSEL_W, "max_y": y + VESSEL_H * 0.5, "min_y": y - VESSEL_H * 0.5 }
	_pipe_segments.append({
		"from": from, "to": Vector2(next_x, y), "vertical": false,
		"from_part_id": part.get_instance_id(),
		"to_part_id": ex["connected_part"].get_instance_id(),
	})
	var back_port: int = _find_back_port(ex["connected_part"], part)
	return _walk_graph(ex["connected_part"], back_port, next_x, y, visited)


func _find_back_port(target_part, source_part) -> int:
	for pi in range(target_part.ports.size()):
		var connected = target_part.ports[pi].get("connected_to_part")
		if connected == source_part:
			return pi
	return 0

# ─── Flow Path Computation ──────────────────────────────────────────────

func _compute_flow() -> void:
	# Flow computation lives in the shared PipeNetworkSolver so the valve
	# diagram, the knockout minigame, and (later) a top-down plumbing view all
	# answer from ONE algorithm. The single-tank diagram is just the
	# single-source special case; numbers match the old inline BFS exactly.
	var res: Dictionary
	if is_ko_view():
		# Source = the kettle hose (its outlet valve); destination = the tank
		# port, gated by the tank's own valve.
		var bounds: Array = [{
			"part": _root_part, "port_index": _root_entry_port,
			"role": PipeNetworkSolver.ROLE_SOURCE,
			"valve_open": (_vessel_valve == null or _vessel_valve.is_open),
		}]
		if _dest_part != null and is_instance_valid(_dest_part):
			bounds.append({
				"part": _dest_part, "port_index": _dest_port,
				"role": PipeNetworkSolver.ROLE_DEST,
				"valve_open": (_dest_valve == null or _dest_valve.is_open),
			})
		res = PipeNetworkSolver.solve(_all_parts, _part_id_set, bounds)
	else:
		res = PipeNetworkSolver.solve_single_source(
			_all_parts, _root_part, _root_entry_port, _vessel_valve)
	_flow_reaches = res["reaches"]
	_flow_passes = res["passes"]
	_active_exits = res["active_exits"]
	_multi_path_warning = res["multi_path"]

# ─── Drawing ─────────────────────────────────────────────────────────────

## Get the current flow arrow color (green or yellow for multi-path)
func _get_flow_color() -> Color:
	return FLOW_WARN_COLOR if _multi_path_warning else FLOW_ACTIVE_COLOR

func _get_flow_pipe_color() -> Color:
	return FLOW_PIPE_WARN if _multi_path_warning else FLOW_PIPE_ACTIVE

func _draw() -> void:
	_part_rects.clear()

	# ── Vessel icon ──
	var vessel_y: float = 0.0
	if _layout_nodes.size() > 0:
		vessel_y = _layout_nodes[0]["y"]
	else:
		vessel_y = size.y * 0.4
	var vessel_rect := Rect2(MARGIN_LEFT, vessel_y - VESSEL_H / 2.0, VESSEL_W, VESSEL_H)
	if is_ko_view():
		_draw_kettle(vessel_rect)
	else:
		_draw_vessel(vessel_rect)

	# ── Vessel valve icon (between vessel and first part) ──
	_draw_vessel_valve()

	# ── KO view: pump + heat exchanger ──
	if is_ko_view():
		_draw_pump(_pump_rect)
		_draw_hx(_hx_rect)

	# ── KO view: the tank being filled, with its own valve ──
	if is_ko_view() and _dest_placed:
		_draw_tank_valve(_dest_valve_rect, _dest_valve, _dest_valve_hovered, "Tank Valve")
		var saved_label: String = _vessel_label
		_vessel_label = _dest_label
		_draw_vessel(_dest_tank_rect, tank_level)
		_vessel_label = saved_label
		var filling: bool = _dest_reached() and (_dest_valve == null or _dest_valve.is_open) \
			and (_vessel_valve == null or _vessel_valve.is_open)
		draw_string(ThemeDB.fallback_font,
			Vector2(_dest_tank_rect.position.x - 20, _dest_tank_rect.end.y + 22),
			"FILLING" if filling else "not filling", HORIZONTAL_ALIGNMENT_CENTER,
			_dest_tank_rect.size.x + 40, LABEL_FONT_SIZE + 1, VALVE_OPEN if filling else TEXT_DIM)

	# ── Pipe segments + flow overlay + arrows ──
	for seg in _pipe_segments:
		var has_flow: bool = _pipe_has_flow(seg)

		if seg["vertical"]:
			_draw_pipe_vertical(seg["from"], seg["to"])
		else:
			_draw_pipe_segment(seg["from"].x, seg["to"].x, seg["from"].y)

		var overlay_color: Color = _get_flow_pipe_color() if has_flow else FLOW_PIPE_INACTIVE
		if has_flow and liquid_color.a > 0.0:
			overlay_color = Color(liquid_color.r, liquid_color.g, liquid_color.b, 0.85)   # what is really in the pipe
		if seg["vertical"]:
			draw_line(seg["from"], seg["to"], overlay_color, PIPE_THICK + 4.0)
		else:
			var y_pos: float = seg["from"].y
			draw_line(Vector2(seg["from"].x, y_pos), Vector2(seg["to"].x, y_pos), overlay_color, PIPE_THICK + 4.0)

		_draw_flow_arrows_on_segment(seg, has_flow)

	# ── Parts ──
	for li in range(_layout_nodes.size()):
		var node = _layout_nodes[li]
		var part = node["part"]
		if not is_instance_valid(part):
			continue
		var rect := Rect2(node["x"], node["y"] - PART_H / 2.0, PART_W, PART_H)
		var is_valve: bool = _valve_set.has(part.get_instance_id())
		var is_hovered: bool = (li == _hovered_index)

		_draw_part(part, rect, is_valve, is_hovered)
		_part_rects.append({"rect": rect.grow(6), "index": li})

	# ── Blocked indicators on closed valves where upstream flow is active ──
	for li in range(_layout_nodes.size()):
		var node = _layout_nodes[li]
		var part = node["part"]
		if not is_instance_valid(part):
			continue
		var pid: int = part.get_instance_id()
		if _flow_reaches.has(pid) and not _flow_passes.has(pid):
			var cx: float = node["x"] + PART_W / 2.0
			var cy: float = node["y"]
			var x_size: float = 7.0
			draw_line(Vector2(cx - x_size, cy - x_size), Vector2(cx + x_size, cy + x_size), FLOW_BLOCKED_COLOR, 3.0)
			draw_line(Vector2(cx + x_size, cy - x_size), Vector2(cx - x_size, cy + x_size), FLOW_BLOCKED_COLOR, 3.0)

	# ── KO: ring on what the D-pad picker has picked ──
	if picked != null and is_instance_valid(picked):
		var pr := Rect2()
		if picked == _vessel_valve:
			pr = _vessel_valve_rect
		elif picked == _dest_valve and _dest_placed:
			pr = _dest_valve_rect
		else:
			for node in _layout_nodes:
				if node["part"] == picked:
					pr = Rect2(node["x"], node["y"] - PART_H / 2.0, PART_W, PART_H)
		if pr.size != Vector2.ZERO:
			var a: float = 0.6 + 0.35 * sin(Time.get_ticks_msec() / 1000.0 * 7.0)
			draw_rect(pr.grow(7), Color(1.0, 0.88, 0.2, a), false, 3.0)
			queue_redraw()

	# ── Multi-path warning text ──
	if _multi_path_warning:
		var warn_y: float = custom_minimum_size.y - 18.0
		draw_string(ThemeDB.fallback_font,
			Vector2(MARGIN_LEFT, warn_y),
			"⚠ Warning: Beer flowing to multiple destinations!",
			HORIZONTAL_ALIGNMENT_LEFT, custom_minimum_size.x - MARGIN_LEFT * 2, 12, WARN_TEXT_COLOR)

# ─── Vessel Valve Drawing ────────────────────────────────────────────────

func _draw_vessel_valve() -> void:
	if _vessel_valve == null:
		return
	_draw_tank_valve(_vessel_valve_rect, _vessel_valve, _vessel_valve_hovered,
		"Kettle Valve" if is_ko_view() else "Vessel Valve")


## Wort pump: round housing + impeller (spins when on), % under it.
func _draw_pump(rect: Rect2) -> void:
	var c := rect.get_center()
	var r: float = minf(rect.size.x, rect.size.y) * 0.5
	var on: bool = pump_pct > 0.01
	draw_circle(c, r, Color(0.2, 0.2, 0.22))
	draw_arc(c, r, 0, TAU, 24, Color(0.9, 0.5, 0.15) if on else NEUTRAL_COLOR, 2.5)
	# impeller speed follows the pump % (it was a fixed slow turn)
	var now_ms: int = Time.get_ticks_msec()
	if _pump_last_ms > 0:
		_pump_ang += float(now_ms - _pump_last_ms) / 1000.0 * (26.0 * pump_pct)
	_pump_last_ms = now_ms
	var a0: float = _pump_ang
	for i in 4:
		var a: float = a0 + i * TAU / 4.0
		draw_line(c, c + Vector2.from_angle(a) * r * 0.75, Color(0.9, 0.5, 0.15) if on else NEUTRAL_COLOR, 2.5)
	draw_circle(c, r * 0.18, NEUTRAL_COLOR.lightened(0.2))
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 24, rect.end.y + 14),
		"Pump", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 48, LABEL_FONT_SIZE, TEXT_COLOR)
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 24, rect.end.y + 28),
		"%d%%" % int(round(pump_pct * 100.0)) if on else "OFF", HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x + 48, LABEL_FONT_SIZE - 1, Color(0.9, 0.5, 0.15) if on else VALVE_CLOSED)
	if on:
		queue_redraw()     # keep the impeller turning


## Heat exchanger: plate stack, water (blue) + glycol (teal) stripes, and
## the wort temperature coming out when a knockout is running.
func _draw_hx(rect: Rect2) -> void:
	draw_rect(rect, Color(0.78, 0.8, 0.83))
	draw_rect(rect, VESSEL_OUTLINE, false, 2.0)
	var n := 7
	for i in n:
		var x: float = rect.position.x + 4.0 + i * (rect.size.x - 8.0) / float(n - 1)
		draw_line(Vector2(x, rect.position.y + 3), Vector2(x, rect.end.y - 3), Color(0.55, 0.57, 0.6), 1.5)
	var hh: float = rect.size.y / 2.0
	draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(rect.size.x - 4, 4)), Color(0.3, 0.55, 0.9))
	draw_rect(Rect2(Vector2(rect.position.x + 2, rect.position.y + hh), Vector2(rect.size.x - 4, 4)), Color(0.15, 0.7, 0.7))
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 30, rect.end.y + 14),
		"Heat Exchanger", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 60, LABEL_FONT_SIZE, TEXT_COLOR)
	if hx_out_f >= 0.0:
		var col: Color = Color(1.0, 0.55, 0.2) if hx_out_f > 75.0 else (Color(0.45, 0.75, 1.0) if hx_out_f < 58.0 else Color(0.5, 1.0, 0.55))
		draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 30, rect.end.y + 28),
			"out %.0f°F" % hx_out_f, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 60, LABEL_FONT_SIZE, col)


## KO: the sight glass shows what's REALLY going through it — clear water,
## then the wort colour — with the word over it, so the player knows when to
## stop sending water to the drain and switch to the tank.
func _draw_sight_glass_liquid(part, center: Vector2, rect: Rect2) -> void:
	if liquid_color.a <= 0.0 or not _flow_passes.has(part.get_instance_id()):
		return
	var glass := Rect2(center.x - 9, center.y - 9, 18, 18)
	draw_rect(glass, Color(liquid_color.r, liquid_color.g, liquid_color.b, 1.0))
	draw_rect(glass, Color(0.85, 0.9, 0.95), false, 2.0)
	if liquid_state != "":
		var word: String = liquid_state.to_upper()
		var col: Color = Color(0.55, 0.78, 1.0) if liquid_state == "Water" else \
			(Color(1.0, 0.85, 0.35) if liquid_state != "Wort" else Color(0.95, 0.7, 0.3))
		draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 30, rect.position.y - 8),
			word, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 60, LABEL_FONT_SIZE + 3, col)


## Where can the player SEE what's in the line? A sight glass the flow passes
## through; else a drain hose / an open valve end it's pouring out of; else
## nowhere. {kind: "sight_glass"|"drain"|"open_end"|"none", flowing: bool}
func color_view() -> Dictionary:
	var glass = null
	var glass_any = null
	var drain = null
	var drain_any = null
	var open_end = null
	for p in _all_parts:
		if not is_instance_valid(p):
			continue
		var passes: bool = _flow_passes.has(p.get_instance_id())
		match str(p.part_key):
			"sight_glass_part":
				if glass_any == null:
					glass_any = p
				if passes and glass == null:
					glass = p
			"drain_hose":
				if drain_any == null:
					drain_any = p
				if passes and drain == null:
					drain = p
			"butterfly_valve":
				if passes and open_end == null and _open_end_port(p) >= 0:
					open_end = p
	if glass != null:
		return {"kind": "sight_glass", "flowing": true}
	if drain != null:
		return {"kind": "drain", "flowing": true}
	if open_end != null:
		return {"kind": "open_end", "flowing": true}
	if glass_any != null:
		return {"kind": "sight_glass", "flowing": false}
	if drain_any != null:
		return {"kind": "drain", "flowing": false}
	return {"kind": "none", "flowing": false}


## Is there a SHUT butterfly valve with nothing on its far end that the beer
## reaches? Cracking it open would show the colour (it pours on the floor).
func free_valve_shut() -> bool:
	for p in _all_parts:
		if is_instance_valid(p) and str(p.part_key) == "butterfly_valve" and not p.is_open \
				and _flow_reaches.has(p.get_instance_id()) and _open_end_port(p) >= 0:
			return true
	return false


## A port of `p` with nothing on it (not the kettle-hose end, not the tank) —
## an open valve there pours onto the floor. -1 = none.
func _open_end_port(p) -> int:
	for i in range(p.ports.size()):
		if p == _root_part and i == _root_entry_port:
			continue
		if p == _dest_part and i == _dest_port:
			continue
		if p.ports[i].get("connected_to_part") == null and not bool(p.ports[i].get("is_occupied", false)):
			return i
	return -1


## Liquid pouring out of a drain hose / open valve end, in its real colour.
func _draw_spill(part, at: Vector2) -> void:
	if spill_color.a <= 0.0 or not _flow_passes.has(part.get_instance_id()):
		return
	if _vessel_valve != null and not _vessel_valve.is_open:
		return
	var c := Color(spill_color.r, spill_color.g, spill_color.b, 0.95)
	var t: float = Time.get_ticks_msec() / 1000.0
	draw_line(at, at + Vector2(0, 16), c, 4.0)
	for i in 3:      # drops + a puddle
		var y: float = fmod(t * 40.0 + i * 6.0, 18.0)
		draw_circle(at + Vector2(sin(i * 2.1) * 2.0, 16 + y * 0.3), 1.6, c)
	draw_line(at + Vector2(-9, 22), at + Vector2(9, 22), c, 3.0)
	queue_redraw()


## Does beer reach the part that plugs into the tank (KO view)?
func _dest_reached() -> bool:
	return _dest_part != null and is_instance_valid(_dest_part) \
		and _flow_reaches.has(_dest_part.get_instance_id())


## The boil kettle / whirlpool the beer comes from: round kettle, dome lid,
## legs, its name and an IN arrow on the outlet side.
func _draw_kettle(rect: Rect2) -> void:
	var body := rect.grow(-2)
	var c := body.get_center()
	var r: float = minf(body.size.x, body.size.y) * 0.5
	var kc := Color(0.62, 0.64, 0.68)
	draw_circle(c + Vector2(0, r * 0.15), r, kc)
	draw_arc(c + Vector2(0, r * 0.15), r, 0, TAU, 32, VESSEL_OUTLINE, 2.0)
	draw_rect(Rect2(c.x - r * 0.75, c.y - r * 0.85, r * 1.5, r * 0.5), kc.lightened(0.1))
	draw_rect(Rect2(c.x - r * 0.75, c.y - r * 0.85, r * 1.5, r * 0.5), VESSEL_OUTLINE, false, 1.5)
	for sx in [-0.6, 0.6]:
		draw_line(c + Vector2(r * sx, r * 0.9), c + Vector2(r * sx * 1.2, r * 1.45), VESSEL_OUTLINE, 2.5)
	# wort inside — the level drops as the knockout pumps it out
	var lvl: float = kettle_level if kettle_level >= 0.0 else 0.75
	var kcen: Vector2 = c + Vector2(0, r * 0.15)
	var krad: float = r * 0.86
	var top_y: float = kcen.y + krad - 2.0 * krad * lvl
	var wc: Color = wort_color if kettle_level >= 0.0 else Color(0.86, 0.55, 0.16)
	var yy: float = maxf(top_y, kcen.y - krad)
	while yy <= kcen.y + krad:
		var hw: float = sqrt(maxf(krad * krad - (yy - kcen.y) * (yy - kcen.y), 0.0))
		draw_line(Vector2(kcen.x - hw, yy), Vector2(kcen.x + hw, yy), Color(wc.r, wc.g, wc.b, 0.9), 1.2)
		yy += 1.0
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 24, rect.end.y + 26),
		_vessel_label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 48, LABEL_FONT_SIZE + 2, TEXT_COLOR)
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x - 24, rect.position.y - 8),
		"BEER FROM", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 48, LABEL_FONT_SIZE, WARN_TEXT_COLOR)


func _draw_tank_valve(rect: Rect2, valve, hovered: bool, label: String) -> void:
	if valve == null or not is_instance_valid(valve):
		return
	var center := rect.get_center()
	var is_open: bool = valve.is_open

	# Hover glow
	if hovered:
		draw_rect(rect.grow(4), HOVER_GLOW, true)

	# Flow glow
	if is_open:
		draw_rect(rect.grow(3), Color(0.20, 0.65, 0.35, 0.15), true)
	else:
		draw_rect(rect.grow(3), Color(0.65, 0.20, 0.15, 0.15), true)

	# Draw butterfly valve shape (same as parts but slightly smaller)
	var col: Color = VALVE_OPEN if is_open else VALVE_CLOSED
	var outline: Color = col.darkened(0.3)

	var body_rect := Rect2(center.x - 12, center.y - 7, 24, 14)
	draw_rect(body_rect, NEUTRAL_COLOR.darkened(0.1), true)
	draw_rect(body_rect, NEUTRAL_COLOR.darkened(0.3), false, 1.5)

	var gap := 1.5
	var tri_s := 6.0
	var left_tri := PackedVector2Array([
		Vector2(center.x - gap - tri_s, center.y - tri_s / 2.0),
		Vector2(center.x - gap - tri_s, center.y + tri_s / 2.0),
		Vector2(center.x - gap, center.y),
	])
	draw_polygon(left_tri, PackedColorArray([col, col, col]))
	draw_line(left_tri[0], left_tri[1], outline, 1.0)
	draw_line(left_tri[1], left_tri[2], outline, 1.0)
	draw_line(left_tri[2], left_tri[0], outline, 1.0)

	var right_tri := PackedVector2Array([
		Vector2(center.x + gap + tri_s, center.y - tri_s / 2.0),
		Vector2(center.x + gap + tri_s, center.y + tri_s / 2.0),
		Vector2(center.x + gap, center.y),
	])
	draw_polygon(right_tri, PackedColorArray([col, col, col]))
	draw_line(right_tri[0], right_tri[1], outline, 1.0)
	draw_line(right_tri[1], right_tri[2], outline, 1.0)
	draw_line(right_tri[2], right_tri[0], outline, 1.0)

	# Handle
	var handle_base := Vector2(center.x, center.y - tri_s / 2.0 - 1)
	var handle_angle: float = 0.0 if is_open else 0.7
	var handle_dir := Vector2(sin(handle_angle), -cos(handle_angle))
	var handle_top := handle_base + handle_dir * 8.0
	draw_line(handle_base, handle_top, outline, 2.0)
	draw_circle(handle_top, 2.0, col)

	# Label below
	var label_y: float = rect.end.y + 12.0
	draw_string(ThemeDB.fallback_font,
		Vector2(rect.position.x - 24, label_y),
		label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 48, 10, TEXT_COLOR)

	# State label
	var state_text: String = "OPEN" if is_open else "CLOSED"
	var state_color: Color = VALVE_OPEN if is_open else VALVE_CLOSED
	draw_string(ThemeDB.fallback_font,
		Vector2(rect.position.x - 6, label_y + 12),
		state_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 12, 9, state_color)

	# Hover hint
	if hovered:
		draw_string(ThemeDB.fallback_font,
			Vector2(rect.position.x - 10, rect.position.y - 6),
			"Click to toggle", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 20, 9,
			Color(0.9, 0.85, 0.5, 0.8))

	# Blocked X if closed
	if not is_open:
		var cx := center.x
		var cy := center.y
		var xs := 6.0
		draw_line(Vector2(cx - xs, cy - xs), Vector2(cx + xs, cy + xs), FLOW_BLOCKED_COLOR, 2.5)
		draw_line(Vector2(cx + xs, cy - xs), Vector2(cx - xs, cy + xs), FLOW_BLOCKED_COLOR, 2.5)

# ─── Flow Pipe Check ─────────────────────────────────────────────────────

func _pipe_has_flow(seg: Dictionary) -> bool:
	var from_id: int = seg["from_part_id"]
	var to_id: int = seg["to_part_id"]

	# Vessel valve closed = nothing flows
	if _vessel_valve != null and not _vessel_valve.is_open:
		return false

	# KO view: pipe into the tank's valve, and valve → tank
	if to_id == -4:
		return _flow_passes.has(from_id)
	if from_id == -4:
		return _dest_reached() and (_dest_valve == null or _dest_valve.is_open)

	# Pipe from vessel body to vessel valve
	if from_id == -2:
		return true  # Always has flow from the tank body
	# KO view: kettle valve → pump → HX → hose (beer moves when the pump runs)
	if from_id in [-6, -7] or to_id in [-6, -7]:
		return pump_pct > 0.01 and (to_id in [-6, -7] or _flow_passes.has(to_id) or to_id == -1)
	# Pipe from vessel valve to first part
	if from_id == -3:
		if _vessel_valve != null and not _vessel_valve.is_open:
			return false
		# Vessel valve open — check downstream
		if to_id == -1:
			return true
		return _flow_passes.has(to_id)

	# Regular part-to-part pipe
	var upstream_ok: bool = _flow_passes.has(from_id)
	if not upstream_ok:
		return false

	if to_id == -1:
		return true
	return _flow_passes.has(to_id)

# ─── Flow Arrow Drawing ──────────────────────────────────────────────────

func _draw_flow_arrows_on_segment(seg: Dictionary, has_flow: bool) -> void:
	var from_pos: Vector2 = seg["from"]
	var to_pos: Vector2 = seg["to"]
	var direction: Vector2 = (to_pos - from_pos)
	var length: float = direction.length()

	if length < ARROW_SPACING * 0.5:
		return

	direction = direction.normalized()
	var arrow_color: Color
	if has_flow:
		arrow_color = _get_flow_color() if liquid_color.a <= 0.0 else Color(1, 1, 1, 0.85)
	else:
		arrow_color = FLOW_INACTIVE_COLOR

	var num_arrows: int = maxi(1, int(length / ARROW_SPACING))
	var step: float = length / (num_arrows + 1)

	for i in range(num_arrows):
		var t: float = step * (i + 1)
		var pos: Vector2 = from_pos + direction * t
		_draw_arrowhead(pos, direction, arrow_color)

func _draw_arrowhead(pos: Vector2, dir: Vector2, col: Color) -> void:
	var perp := Vector2(-dir.y, dir.x)
	var tip: Vector2 = pos + dir * ARROW_SIZE
	var left: Vector2 = pos - dir * ARROW_SIZE * 0.3 + perp * ARROW_SIZE * 0.5
	var right: Vector2 = pos - dir * ARROW_SIZE * 0.3 - perp * ARROW_SIZE * 0.5
	var pts := PackedVector2Array([tip, left, right])
	draw_polygon(pts, PackedColorArray([col, col, col]))

# ─── Vessel / Pipe / Part Drawing ────────────────────────────────────────

## Tank icon. level 0..1 (KO): the cone fills first, then the body, in the
## wort colour — no numbers, just the level going up. -1 = no level shown.
func _draw_vessel(rect: Rect2, level: float = -1.0) -> void:
	var body := rect.grow(-2)
	draw_rect(body, VESSEL_COLOR, true)

	var cone_pts := PackedVector2Array([
		Vector2(body.position.x + 6, body.end.y),
		Vector2(body.end.x - 6, body.end.y),
		Vector2(body.position.x + body.size.x / 2.0, body.end.y + 8),
	])
	draw_polygon(cone_pts, PackedColorArray([VESSEL_COLOR, VESSEL_COLOR, VESSEL_COLOR]))

	if level > 0.0:
		var wc := Color(wort_color.r, wort_color.g, wort_color.b, 0.95)
		var cone_h: float = 8.0
		var total_h: float = body.size.y + cone_h
		var fill_h: float = clampf(level, 0.0, 1.0) * total_h
		# cone part (bottom 8 px)
		var ch: float = minf(fill_h, cone_h)
		if ch > 0.5:
			var tip := Vector2(body.position.x + body.size.x / 2.0, body.end.y + cone_h)
			var half_top: float = (body.size.x / 2.0 - 6.0) * (ch / cone_h)
			draw_colored_polygon(PackedVector2Array([
				tip, tip + Vector2(half_top, -ch), tip + Vector2(-half_top, -ch)]), wc)
		# body part
		if fill_h > cone_h:
			var bh: float = minf(fill_h - cone_h, body.size.y)
			draw_rect(Rect2(body.position.x + 1, body.end.y - bh, body.size.x - 2, bh), wc)

	draw_rect(body, VESSEL_OUTLINE, false, 2.0)
	draw_line(cone_pts[0], cone_pts[2], VESSEL_OUTLINE, 1.5)
	draw_line(cone_pts[1], cone_pts[2], VESSEL_OUTLINE, 1.5)

	draw_string(ThemeDB.fallback_font,
		Vector2(rect.position.x - 14, rect.position.y + 14),
		_vessel_label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 28, 12, TEXT_COLOR)

func _draw_pipe_segment(x_start: float, x_end: float, y: float) -> void:
	draw_line(Vector2(x_start, y), Vector2(x_end, y), PIPE_COLOR, PIPE_THICK)
	draw_line(Vector2(x_start, y - 1), Vector2(x_end, y - 1), PIPE_LINE_COLOR, 1.0)

func _draw_pipe_vertical(from_pos: Vector2, to_pos: Vector2) -> void:
	draw_line(from_pos, to_pos, PIPE_COLOR, PIPE_THICK)
	draw_line(from_pos + Vector2(-1, 0), to_pos + Vector2(-1, 0), PIPE_LINE_COLOR, 1.0)

func _draw_part(part, rect: Rect2, is_valve: bool, is_hovered: bool) -> void:
	var pdef = PartsDatabase.get_part_by_key(part.part_key)
	var center := rect.get_center()
	var display_name: String = pdef.display_name.split("(")[0].strip_edges() if pdef else part.part_key

	if is_hovered and is_valve:
		draw_rect(rect.grow(4), HOVER_GLOW, true)

	var pid: int = part.get_instance_id()
	if _flow_passes.has(pid):
		draw_rect(rect.grow(3), Color(0.20, 0.65, 0.35, 0.15), true)
	elif _flow_reaches.has(pid) and not _flow_passes.has(pid):
		draw_rect(rect.grow(3), Color(0.65, 0.20, 0.15, 0.15), true)

	if pdef:
		match pdef.part_type:
			PartsDatabase.PartType.BUTTERFLY_VALVE:
				_draw_butterfly_valve(center, rect, part.is_open)
				if _open_end_port(part) >= 0:
					_draw_spill(part, center + Vector2(PART_W * 0.5 + 4, 2))
			PartsDatabase.PartType.T_FITTING:
				_draw_t_fitting(center, rect)
			PartsDatabase.PartType.CROSS_FITTING:
				_draw_cross_fitting(center, rect)
			PartsDatabase.PartType.SIGHT_GLASS:
				_draw_sight_glass(center, rect)
				_draw_sight_glass_liquid(part, center, rect)
			PartsDatabase.PartType.ELBOW_90:
				_draw_elbow(center, rect)
			PartsDatabase.PartType.KEG_COUPLER:
				_draw_keg_coupler(center, rect)
			PartsDatabase.PartType.DRAIN_HOSE:
				_draw_drain(center, rect, part.is_open if is_valve else true)
				_draw_spill(part, center + Vector2(0, 14))
			PartsDatabase.PartType.BREW_HOSE:
				_draw_brew_hose(center, rect)
			PartsDatabase.PartType.PIPE_3FT, PartsDatabase.PartType.PIPE_6FT, PartsDatabase.PartType.PIPE_9FT:
				_draw_pipe_part(center, rect)
			PartsDatabase.PartType.MANIFOLD_4:
				_draw_manifold(center, rect)
			_:
				_draw_generic_part(center, rect)
	else:
		_draw_generic_part(center, rect)

	var label_y: float = rect.end.y + 14.0
	var label_color = TEXT_COLOR if is_valve else TEXT_DIM
	draw_string(ThemeDB.fallback_font,
		Vector2(rect.position.x - 24, label_y),
		display_name, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 48, LABEL_FONT_SIZE, label_color)

	if is_valve:
		var state_text: String = "OPEN" if part.is_open else "CLOSED"
		var state_color: Color = VALVE_OPEN if part.is_open else VALVE_CLOSED
		draw_string(ThemeDB.fallback_font,
			Vector2(rect.position.x - 6, label_y + 14),
			state_text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 12, 10, state_color)

		if is_hovered:
			draw_string(ThemeDB.fallback_font,
				Vector2(rect.position.x - 10, rect.position.y - 6),
				"Click to toggle", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + 20, 9,
				Color(0.9, 0.85, 0.5, 0.8))

# ─── Part Shape Drawers ──────────────────────────────────────────────────

func _draw_butterfly_valve(center: Vector2, rect: Rect2, is_open: bool) -> void:
	var col: Color = VALVE_OPEN if is_open else VALVE_CLOSED
	var outline: Color = col.darkened(0.3)
	var body_rect := Rect2(center.x - 15, center.y - 8, 30, 16)
	draw_rect(body_rect, NEUTRAL_COLOR.darkened(0.1), true)
	draw_rect(body_rect, NEUTRAL_COLOR.darkened(0.3), false, 1.5)
	var gap := 2.0; var tri_s := 8.0
	var left_tri := PackedVector2Array([
		Vector2(center.x - gap - tri_s, center.y - tri_s / 2.0),
		Vector2(center.x - gap - tri_s, center.y + tri_s / 2.0),
		Vector2(center.x - gap, center.y)])
	draw_polygon(left_tri, PackedColorArray([col, col, col]))
	draw_line(left_tri[0], left_tri[1], outline, 1.5)
	draw_line(left_tri[1], left_tri[2], outline, 1.5)
	draw_line(left_tri[2], left_tri[0], outline, 1.5)
	var right_tri := PackedVector2Array([
		Vector2(center.x + gap + tri_s, center.y - tri_s / 2.0),
		Vector2(center.x + gap + tri_s, center.y + tri_s / 2.0),
		Vector2(center.x + gap, center.y)])
	draw_polygon(right_tri, PackedColorArray([col, col, col]))
	draw_line(right_tri[0], right_tri[1], outline, 1.5)
	draw_line(right_tri[1], right_tri[2], outline, 1.5)
	draw_line(right_tri[2], right_tri[0], outline, 1.5)
	var handle_base := Vector2(center.x, center.y - tri_s / 2.0 - 1)
	var handle_angle: float = 0.0 if is_open else 0.7
	var handle_dir := Vector2(sin(handle_angle), -cos(handle_angle))
	var handle_top := handle_base + handle_dir * 10.0
	draw_line(handle_base, handle_top, outline, 2.5)
	draw_circle(handle_top, 2.5, col)

func _draw_t_fitting(center: Vector2, rect: Rect2) -> void:
	draw_line(Vector2(center.x - 14, center.y), Vector2(center.x + 14, center.y), NEUTRAL_COLOR, 6.0)
	draw_line(Vector2(center.x, center.y), Vector2(center.x, center.y + 14), NEUTRAL_COLOR, 6.0)
	draw_line(Vector2(center.x - 14, center.y), Vector2(center.x + 14, center.y), NEUTRAL_COLOR.darkened(0.3), 1.5)
	draw_line(Vector2(center.x, center.y + 2), Vector2(center.x, center.y + 14), NEUTRAL_COLOR.darkened(0.3), 1.5)

func _draw_cross_fitting(center: Vector2, rect: Rect2) -> void:
	draw_line(Vector2(center.x - 14, center.y), Vector2(center.x + 14, center.y), NEUTRAL_COLOR, 6.0)
	draw_line(Vector2(center.x, center.y - 12), Vector2(center.x, center.y + 12), NEUTRAL_COLOR, 6.0)
	draw_circle(center, 4.0, NEUTRAL_COLOR.darkened(0.2))

func _draw_sight_glass(center: Vector2, rect: Rect2) -> void:
	var body := Rect2(center.x - 14, center.y - 7, 28, 14)
	draw_rect(body, NEUTRAL_COLOR, true)
	var glass := Rect2(center.x - 6, center.y - 7, 12, 14)
	draw_rect(glass, Color(0.4, 0.65, 0.8, 0.5), true)
	draw_rect(glass, Color(0.5, 0.7, 0.85, 0.7), false, 1.0)
	draw_rect(body, NEUTRAL_COLOR.darkened(0.3), false, 1.5)

func _draw_elbow(center: Vector2, rect: Rect2) -> void:
	draw_line(Vector2(center.x - 12, center.y), Vector2(center.x + 2, center.y), NEUTRAL_COLOR, 6.0)
	draw_line(Vector2(center.x + 2, center.y), Vector2(center.x + 2, center.y - 12), NEUTRAL_COLOR, 6.0)
	draw_arc(Vector2(center.x + 2, center.y), 4, deg_to_rad(180), deg_to_rad(270), 8, NEUTRAL_COLOR.darkened(0.3), 1.5)

func _draw_keg_coupler(center: Vector2, rect: Rect2) -> void:
	var body := Rect2(center.x - 8, center.y - 10, 16, 20)
	draw_rect(body, NEUTRAL_COLOR, true)
	draw_rect(body, NEUTRAL_COLOR.darkened(0.3), false, 1.5)
	draw_circle(Vector2(center.x, center.y + 5), 4.0, NEUTRAL_COLOR.darkened(0.2))
	draw_line(Vector2(center.x, center.y - 6), Vector2(center.x, center.y + 2), NEUTRAL_COLOR.lightened(0.2), 2.0)

func _draw_drain(center: Vector2, rect: Rect2, is_open: bool) -> void:
	var col: Color = VALVE_OPEN if is_open else VALVE_CLOSED
	draw_line(Vector2(center.x, center.y - 8), Vector2(center.x, center.y + 10), col, 4.0)
	var arrow_pts := PackedVector2Array([
		Vector2(center.x - 6, center.y + 4),
		Vector2(center.x + 6, center.y + 4),
		Vector2(center.x, center.y + 12)])
	draw_polygon(arrow_pts, PackedColorArray([col, col, col]))
	draw_line(Vector2(center.x - 10, center.y + 13), Vector2(center.x + 10, center.y + 13),
		NEUTRAL_COLOR.darkened(0.2), 2.0)

func _draw_brew_hose(center: Vector2, rect: Rect2) -> void:
	var points := PackedVector2Array()
	for ix in range(9):
		var t: float = ix / 8.0
		points.append(Vector2(center.x - 14 + t * 28, center.y + sin(t * TAU * 1.5) * 3.0))
	for ix in range(points.size() - 1):
		draw_line(points[ix], points[ix + 1], NEUTRAL_COLOR, 3.0)

func _draw_pipe_part(center: Vector2, rect: Rect2) -> void:
	draw_line(Vector2(center.x - 16, center.y), Vector2(center.x + 16, center.y), NEUTRAL_COLOR, 5.0)
	draw_line(Vector2(center.x - 16, center.y - 4), Vector2(center.x - 16, center.y + 4), NEUTRAL_COLOR.lightened(0.1), 2.0)
	draw_line(Vector2(center.x + 16, center.y - 4), Vector2(center.x + 16, center.y + 4), NEUTRAL_COLOR.lightened(0.1), 2.0)

func _draw_manifold(center: Vector2, rect: Rect2) -> void:
	draw_line(Vector2(center.x - 16, center.y), Vector2(center.x + 16, center.y), NEUTRAL_COLOR, 6.0)
	for ix in range(4):
		var bx: float = center.x - 12 + ix * 8
		draw_line(Vector2(bx, center.y), Vector2(bx, center.y + 8), NEUTRAL_COLOR, 3.0)
		draw_circle(Vector2(bx, center.y + 9), 2.0, NEUTRAL_COLOR.lightened(0.1))

func _draw_generic_part(center: Vector2, rect: Rect2) -> void:
	var body := Rect2(center.x - 12, center.y - 8, 24, 16)
	draw_rect(body, NEUTRAL_COLOR, true)
	draw_rect(body, NEUTRAL_COLOR.darkened(0.3), false, 1.5)

# ─── Mouse Interaction ───────────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		# Check vessel valve hover
		var old_vv_hover = _vessel_valve_hovered
		if _vessel_valve != null:
			_vessel_valve_hovered = _vessel_valve_rect.grow(6).has_point(event.position)
		else:
			_vessel_valve_hovered = false
		var old_dv_hover = _dest_valve_hovered
		_dest_valve_hovered = _dest_placed and _dest_valve != null \
			and _dest_valve_rect.grow(6).has_point(event.position)

		# Check part hover
		var old_hover = _hovered_index
		_hovered_index = _find_part_at(event.position)

		if _hovered_index != old_hover or _vessel_valve_hovered != old_vv_hover \
				or _dest_valve_hovered != old_dv_hover:
			if _vessel_valve_hovered or _dest_valve_hovered:
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			elif _hovered_index >= 0:
				var node = _layout_nodes[_hovered_index]
				if _valve_set.has(node["part"].get_instance_id()):
					mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				else:
					mouse_default_cursor_shape = Control.CURSOR_ARROW
			else:
				mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()

	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Check vessel valve click
		if _dest_placed and _dest_valve != null and _dest_valve_rect.grow(6).has_point(event.position):
			_toggle_tank_valve(_dest_valve)
			_compute_flow()
			queue_redraw()
			accept_event()
			return
		if _vessel_valve != null and _vessel_valve_rect.grow(6).has_point(event.position):
			_toggle_tank_valve(_vessel_valve)
			vessel_valve_changed.emit(_vessel_valve.is_open)
			_compute_flow()
			queue_redraw()
			print("[VisualValveManager] Vessel valve → %s" % ("OPEN" if _vessel_valve.is_open else "CLOSED"))
			accept_event()
			return

		# Check part click
		var clicked = _find_part_at(event.position)
		if clicked >= 0:
			var part = _layout_nodes[clicked]["part"]
			if _valve_set.has(part.get_instance_id()):
				part.is_open = not part.is_open
				part.valve_toggled.emit(part, part.is_open)
				part.queue_redraw()
				valve_changed.emit(part, part.is_open)
				_compute_flow()
				queue_redraw()
				print("[VisualValveManager] %s → %s" % [part.part_key, "OPEN" if part.is_open else "CLOSED"])
				accept_event()

## "Open All" / "Close All" buttons: every valve part on the path.
func open_all() -> void:
	_set_all(true)

func close_all() -> void:
	_set_all(false)

func _set_all(open: bool) -> void:
	for p in _all_parts:
		if is_instance_valid(p) and _valve_set.has(p.get_instance_id()) and p.is_open != open:
			p.is_open = open
			p.valve_toggled.emit(p, p.is_open)
			p.queue_redraw()
			valve_changed.emit(p, p.is_open)
	_compute_flow()
	queue_redraw()

## Flip a tank / kettle valve through its own method when it has one (keeps
## its art and hose state in step), else just the flag.
func _toggle_tank_valve(v) -> void:
	if v == null or not is_instance_valid(v):
		return
	if v.has_method("toggle_open"):
		v.toggle_open()
	else:
		v.is_open = not v.is_open

func _find_part_at(pos: Vector2) -> int:
	for entry in _part_rects:
		if entry["rect"].has_point(pos):
			return entry["index"]
	return -1

# ─── Public Query Methods ──────────────────────────────────────────────────

## Returns true if the vessel valve is open (or if there is no vessel valve).
func is_vessel_valve_open() -> bool:
	if _vessel_valve == null:
		return true
	return _vessel_valve.is_open

## Returns true if wort can actually leave the pipeline somewhere (drain, FV,
## keg, or an open stub). False = fully blocked = the pump is dead-heading.
func has_open_flow_path() -> bool:
	return _active_exits > 0

## Returns true if flow currently reaches the given part node.
func does_flow_reach(part) -> bool:
	if part == null or not is_instance_valid(part):
		return false
	return _flow_reaches.has(part.get_instance_id())

## Returns true if flow passes THROUGH the given part (reaches + allows flow).
func does_flow_pass(part) -> bool:
	if part == null or not is_instance_valid(part):
		return false
	return _flow_passes.has(part.get_instance_id())
