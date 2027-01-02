# connectable_part.gd — Base class for all world-placed brewing parts
# Parts sit on the ground (or elevated via elbows) and connect to vessel valves,
# brew hoses, and each other. All connections are 1.5" tri-clamp.
#
# Each part has N ports. Ports register with HoseSystem so the path-tracing
# and flow logic work automatically.
#
# Subclasses override _get_port_positions() and _draw_part() for their shape.
extends Node2D
class_name ConnectablePart

signal part_clicked(part: ConnectablePart)
signal port_clicked(part: ConnectablePart, port_index: int)
signal valve_toggled(part: ConnectablePart, is_open: bool)

## Which part definition from PartsDatabase
@export var part_key: String = ""

## Unique ID for this placed part instance
var part_id: int = 0

## Monotonic allocator so every placed part gets a UNIQUE id. Without this, all
## builder-spawned parts shared id 0, so save/restore matched them all to the same
## node and every part except one vanished on brewery re-entry.
static var _id_counter: int = 0
static func _alloc_part_id() -> int:
	_id_counter += 1
	return _id_counter

## Port state tracking
## Each port: { "port_id": String, "connected_to_part": ConnectablePart or null,
##              "connected_to_port_index": int, "is_occupied": bool }
var ports: Array = []

## For valves: is the valve open (flow can pass)?
var is_open: bool = false

## Per-instance flow length in feet. -1 = use the PartDef's length_ft.
## An auto-routed trunk pipe sets this to the REAL floor distance it spans, so
## dead-leg beer loss reflects how far apart the tanks actually are. Persisted.
var length_ft_override: float = -1.0

## Laid for free by the auto header (HeaderRouter): never taken from the parts
## inventory, so taking it apart doesn't hand one back. Persisted.
var free_part: bool = false

## Hard pipe (HardPipe): welded in place, an automatic valve, beer has been through it since
## the last wash, and when a wash that's under way is done (CipSupplies.now_gm(), 0 = none).
var welded: bool = false
var auto: bool = false
var soil: bool = false
var clean_at: float = 0.0
## What stands in it, and the meters fitted on it (PipeMeters)
var holds: Dictionary = {}
var meters: Array = []
## The pump fitted in it, a kind of CipPump ("" = none; PipePump)
var pump: String = ""

## This part's internal liquid volume in gallons, honoring length_ft_override.
func flow_volume_gal() -> float:
	var pdef = PartsDatabase.get_part_by_key(part_key)
	if pdef == null:
		return 0.0
	if length_ft_override >= 0.0:
		var r: float = pdef.bore_inches * 0.5
		return (PI * r * r * (length_ft_override * 12.0)) / 231.0
	return pdef.volume_gal()

## For sight glasses: what's currently flowing (set by flow system)
var flow_contents: String = ""

## Elevation state (for elbows going up)
## 0 = ground level, 1 = elevated (above player/forklift height)
var elevation: int = 0

## Transparency state — set by PathwayTransparency when player is near
var is_transparent: bool = false
var _target_alpha: float = 1.0
var _current_alpha: float = 1.0

## Visual settings
const PORT_RADIUS: float = 3.0
const PORT_COLOR := Color(0.30, 0.28, 0.25)
const PORT_COLOR_HOVER := Color(0.85, 0.70, 0.30)
const PORT_COLOR_CONNECTED := Color(0.25, 0.65, 0.30)
const PART_COLOR := Color(0.50, 0.52, 0.56)
const VALVE_OPEN_COLOR := Color(0.30, 0.70, 0.35)
const VALVE_CLOSED_COLOR := Color(0.70, 0.30, 0.25)

## Flow path overlay colors (set by FlowVisualizer via metadata)
const FLOW_ACTIVE_OUTLINE := Color(0.25, 0.75, 0.40, 0.60)   # green outline on active path
const FLOW_ACTIVE_GLOW := Color(0.25, 0.75, 0.40, 0.15)      # soft green background glow
const FLOW_BLOCKED_OUTLINE := Color(0.70, 0.25, 0.20, 0.50)  # red outline when blocked
const FLOW_BLOCKED_GLOW := Color(0.70, 0.25, 0.20, 0.12)     # soft red background glow
const FLOW_PORT_ACTIVE := Color(0.30, 0.85, 0.45)             # bright green port when flowing

var _hovered_port: int = -1
var _click_area: Area2D = null

## Port proxies for hose drag compatibility (created on demand)
var _port_proxies: Array = []  # Array[PartPortProxy]

func _ready() -> void:
	z_index = 3   # plumbing always in FRONT of tanks (stacked tanks reach 2)
	add_to_group("connectable_parts")
	add_to_group("pad_y_target")   # pad Y opens the action menu (mouse: right-click)

	# Every placed part needs a unique id so save/restore can tell them apart.
	# (Restored parts overwrite this with their saved id in load_save_data.)
	if part_id == 0:
		part_id = _alloc_part_id()

	# Initialize ports from the part definition
	var part_def = PartsDatabase.get_part_by_key(part_key)
	if part_def:
		for i in range(part_def.port_count):
			ports.append({
				"port_id": "",
				"connected_to_part": null,
				"connected_to_port_index": -1,
				"is_occupied": false,
			})

		# If this is a valve, start closed
		if part_def.can_open_close:
			is_open = false

	# Create click area
	_create_click_area()

	# Register ports with HoseSystem
	call_deferred("_register_ports")

func _process(delta: float) -> void:
	# Smooth transparency transition
	if is_transparent:
		_target_alpha = 0.25
	else:
		_target_alpha = 1.0

	if abs(_current_alpha - _target_alpha) > 0.01:
		_current_alpha = lerp(_current_alpha, _target_alpha, delta * 8.0)
		modulate.a = _current_alpha
		queue_redraw()

func _create_click_area() -> void:
	_click_area = Area2D.new()
	_click_area.name = "PartClickArea"
	_click_area.input_pickable = true
	_click_area.collision_layer = 0
	_click_area.collision_mask = 0

	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(28, 28)
	col.shape = shape
	_click_area.add_child(col)
	add_child(_click_area)

	_click_area.input_event.connect(_on_click_area_input)
	_click_area.mouse_entered.connect(func(): queue_redraw())
	_click_area.mouse_exited.connect(func():
		_hovered_port = -1
		queue_redraw()
	)

func _on_click_area_input(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseMotion:
		var local_pos = to_local((event as InputEventMouseMotion).global_position)
		_update_hovered_port(local_pos)

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var local_pos = to_local((event as InputEventMouseButton).global_position)
		_update_hovered_port(local_pos)

		# Check if there's an active hose drag in progress
		var active_drag = _find_active_hose_drag()
		if active_drag != null:
			# During a hose drag, only allow toggling butterfly valves / drains.
			# Hose connections are handled by the Attach/Drop button on the HUD.
			var part_def = PartsDatabase.get_part_by_key(part_key)
			if part_def and part_def.can_open_close:
				_toggle_valve()
			get_viewport().set_input_as_handled()
			return

		if _hovered_port >= 0:
			port_clicked.emit(self, _hovered_port)
		else:
			# Clicked on the part body — toggle valve or drain if applicable
			var part_def = PartsDatabase.get_part_by_key(part_key)
			if part_def and part_def.can_open_close:
				_toggle_valve()
			else:
				part_clicked.emit(self)
		get_viewport().set_input_as_handled()

	# Right-click: open part action menu (attach hose, detach, etc.)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_open_part_action_menu()
		get_viewport().set_input_as_handled()

func _update_hovered_port(local_pos: Vector2) -> void:
	var old_hover = _hovered_port
	_hovered_port = -1
	var positions = _get_port_positions()
	for i in range(positions.size()):
		if local_pos.distance_to(positions[i]) < PORT_RADIUS + 3.0:
			_hovered_port = i
			break
	if _hovered_port != old_hover:
		queue_redraw()

func _toggle_valve() -> void:
	is_open = not is_open
	valve_toggled.emit(self, is_open)
	queue_redraw()
	var state_str = "OPEN" if is_open else "CLOSED"
	print("[ConnectablePart] Valve %s is now %s" % [part_key, state_str])

# ─── Port Positions (override in subclasses) ─────────────────────────────

## How long each part is in the brewery vs its original layout (user 2026-11-25:
## tees / crosses / sight glasses were too long). Everything — builder, hoses,
## KO, clicks, the toon art — reads ports through _get_port_positions().
const PORT_SCALE := {
	"cross_fitting": 0.5, "t_fitting": 0.55, "sight_glass_part": 0.62,
	"butterfly_valve": 0.8, "pipe_3ft": 0.6, "pipe_6ft": 0.6, "pipe_9ft": 0.6,
	"elbow_90": 0.65, "manifold_4": 0.7,
}

## Port positions (local coords), shortened by PORT_SCALE.
func _get_port_positions() -> Array:
	var raw: Array = _raw_port_positions()
	var k: float = float(PORT_SCALE.get(part_key, 1.0))
	if is_equal_approx(k, 1.0):
		return raw
	var out: Array = []
	for p in raw:
		out.append(p * k)
	return out

## The part's own full-size layout. Subclasses MUST override this.
func _raw_port_positions() -> Array:
	return [Vector2(-20, 0), Vector2(20, 0)]

# ─── Drawing (override in subclasses) ────────────────────────────────────

func _draw() -> void:
	# Check flow state (set by FlowVisualizer via metadata)
	var is_flow_active: bool = has_meta("flow_active") and get_meta("flow_active")
	var is_flow_blocked: bool = has_meta("flow_blocked") and get_meta("flow_blocked")

	# ── Flow path overlay: draw BEHIND the part body ──
	if is_flow_active or is_flow_blocked:
		_draw_flow_overlay(is_flow_active, is_flow_blocked)

	# Part body: keg-style toon 3D art (PartArtBaker) — the old flat art only
	# when it can't bake (headless tests) or for the frame before the first bake.
	var toon: bool = _draw_toon_body()
	if not toon:
		var rot: float = _flat_rotation()
		if rot != 0.0:
			draw_set_transform(Vector2.ZERO, rot)
		_draw_part()
		if rot != 0.0:
			draw_set_transform_matrix(Transform2D.IDENTITY)

	# Draw ports on top (toon: only the OPEN ends — where a hose / part can go)
	var positions = _get_port_positions()
	var caps: Array = get_meta("capped_ports", [])
	for i in range(0 if _ko_quiet() else positions.size()):   # KO: no port rings (less clutter)
		if caps.has(i) and i < ports.size() and not ports[i]["is_occupied"] and i != _hovered_port:
			continue   # capped header end — nothing plugs in here
		if toon and i < ports.size() and (ports[i]["is_occupied"] or ports[i].get("connected_to_part") != null) \
				and i != _hovered_port:
			continue
		var pos = positions[i]
		var col: Color
		if is_flow_active and i < ports.size() and ports[i]["is_occupied"]:
			# Bright green port when flow is actively passing through
			col = FLOW_PORT_ACTIVE
		elif i < ports.size() and ports[i]["is_occupied"]:
			col = PORT_COLOR_CONNECTED
		elif i == _hovered_port:
			col = PORT_COLOR_HOVER
		else:
			col = PORT_COLOR

		# Port circle
		draw_circle(pos, PORT_RADIUS, col)
		# Port border
		draw_arc(pos, PORT_RADIUS, 0, TAU, 16, col.lightened(0.3), 1.5)

		# Small cross inside (tri-clamp look)
		var inner = PORT_RADIUS * 0.4
		draw_line(pos + Vector2(-inner, 0), pos + Vector2(inner, 0), col.lightened(0.3), 1.0)
		draw_line(pos + Vector2(0, -inner), pos + Vector2(0, inner), col.lightened(0.3), 1.0)

	# Knockout pathway visuals (set by KoPathwayOverlay while a KO runs)
	if has_meta("ko_state"):
		_draw_ko_overlay(toon)
	elif toon:
		pass    # the toon valve shows its own red X / green bar
	elif _is_valve_part():
		# Same valve look everywhere (not only in a knockout): red X = shut,
		# green handle along the pipe + ▲ = open.
		var pp: Array = _get_port_positions()
		var d: Vector2 = (pp[1] - pp[0]) if pp.size() >= 2 else Vector2.RIGHT
		KoFx.valve_handle(self, Vector2.ZERO, d, is_open, 0.8, false)   # no ▲: direction unknown outside a KO


## Flat (non-toon) art is drawn for a horizontal part; upright variants turn it.
func _flat_rotation() -> float:
	return 0.0

## Can this part be opened / closed (butterfly valve, drain)?
func _is_valve_part() -> bool:
	var pdef = PartsDatabase.get_part_by_key(part_key)
	return pdef != null and pdef.can_open_close   # a drain hose has no open/close of its own

## True while an in-world knockout is showing this part: subclasses skip their
## small text labels ("OPEN", "3ft", "DRAINING"…) so the KO view stays readable —
## the X / handle badge and the pipe look carry the state instead.
func _ko_quiet() -> bool:
	return has_meta("ko_state")

## Knockout overlay drawn ON the real pipe (set by KoPathwayOverlay). See KoFx
## for the visual language — red only ever means a blocked path; temperature
## is shown by steam / frost here and a tag on the line, never by red.
## Valve look (user pick 2026-11-25, "G2"): red X = shut, a glowing green bar
## lifted off the pipe = open. See PartArtBaker._x_handle.
const TOON_VALVE_STYLE := "x_glow_up"
var _toon_last: Dictionary = {}

## Draw the baked toon sprite (world-aligned, so the light never rotates with
## the part). False = not available (headless) → caller draws the flat art.
func _draw_toon_body() -> bool:
	var c: Vector2 = global_position
	var pts: Array = []
	for lp in _get_port_positions():
		pts.append(to_global(lp) - c)
	var state := ""
	if part_key == "butterfly_valve":
		state = ("open" if is_open else "shut") + ":" + TOON_VALVE_STYLE
	elif part_key == "sight_glass_part":
		state = "wort" if str(get_meta("ko_state", "")) == "flowing" else ""
	var art: Dictionary = PartArtBaker.request(part_key, pts, state, _art_extra(), queue_redraw)
	if art.is_empty():
		art = _toon_last      # keep the old sprite while the new state bakes
	else:
		_toon_last = art
	if art.is_empty():
		return false
	var h: float = art["half"]
	draw_set_transform_matrix(get_global_transform().affine_inverse() * Transform2D(0.0, c))
	draw_texture_rect(art["tex"], Rect2(-Vector2(h, h), Vector2(h, h) * 2.0), false)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	return true


func _art_extra() -> Dictionary:
	return {"welded": welded, "auto": auto} if welded or auto else {}

func _draw_ko_overlay(toon: bool = false) -> void:
	var state: String = String(get_meta("ko_state", "idle"))
	if state == "idle" and not has_meta("ko_valve"):
		return
	var positions: Array = _get_port_positions()
	var t: float = float(get_meta("ko_time", 0.0))
	var fluid: Color = get_meta("ko_fluid", Color(0.77, 0.48, 0.17))
	var band: String = String(get_meta("ko_band", "ok"))
	var dir: Vector2 = get_meta("ko_dir", Vector2.RIGHT)

	for pos in positions:
		var a: Vector2 = pos
		var b: Vector2 = Vector2.ZERO
		if a.distance_to(b) < 1.0:
			continue
		match state:
			"flowing":
				if not toon:
					draw_line(a, b, KoFx.GLASS, 7.0)
				var seg: Vector2 = b - a
				var along_flow: bool = seg.dot(dir) >= 0.0
				var from: Vector2 = a if along_flow else b
				var to: Vector2 = b if along_flow else a
				var L: float = from.distance_to(to)
				var u: Vector2 = (to - from) / L
				var s: float = fmod(t * 40.0, 10.0) - 10.0
				while s < L:
					var s0: float = maxf(s, 0.0)
					var s1: float = minf(s + 6.0, L)
					if s1 > s0:
						draw_line(from + u * s0, from + u * s1, Color(fluid.r, fluid.g, fluid.b, 0.95), 3.0)
					s += 10.0
				KoFx.temp_effect(self, a, b, band, t)
			"dead_leg":
				draw_dashed_line(a, b, KoFx.DEAD_LEG, 7.0, 4.0)
				draw_line(a, b, Color(fluid.r, fluid.g, fluid.b, 0.55), 3.0)
			"blocked":
				# Empty pipe, dashed — no symbol (the closed valve upstream is the cause)
				draw_dashed_line(a, b, KoFx.BLOCKED, 3.0 if toon else 6.0, 4.0)
			"deadhead":
				var pulse: float = 0.35 + 0.45 * (0.5 + 0.5 * sin(t * 12.0))
				draw_line(a, b, Color(0.89, 0.29, 0.29, pulse), 7.0)
				draw_line(a, b, Color(fluid.r, fluid.g, fluid.b, 0.7), 3.0)

	# Valve handle: red ACROSS the pipe = closed; green ALONG it + ▲ = open
	if has_meta("ko_valve") and not toon:
		KoFx.valve_handle(self, Vector2.ZERO, dir, String(get_meta("ko_valve")) == "open", 0.8)

## Draw the flow path overlay — glow and outline behind the part body.
## Active path = green glow + outline. Blocked = red glow + outline.
func _draw_flow_overlay(is_active: bool, is_blocked: bool) -> void:
	# Build a bounding rect around all port positions + some padding
	var positions = _get_port_positions()
	if positions.is_empty():
		return

	var min_pos = positions[0]
	var max_pos = positions[0]
	for pos in positions:
		min_pos.x = min(min_pos.x, pos.x)
		min_pos.y = min(min_pos.y, pos.y)
		max_pos.x = max(max_pos.x, pos.x)
		max_pos.y = max(max_pos.y, pos.y)

	var padding = 4.0
	var glow_rect = Rect2(
		min_pos.x - padding, min_pos.y - padding,
		(max_pos.x - min_pos.x) + padding * 2,
		(max_pos.y - min_pos.y) + padding * 2
	)

	if is_active:
		# Green glow background
		draw_rect(glow_rect, FLOW_ACTIVE_GLOW, true)
		# Green outline
		draw_rect(glow_rect, FLOW_ACTIVE_OUTLINE, false, 1.5)
	elif is_blocked:
		# Red glow background
		draw_rect(glow_rect, FLOW_BLOCKED_GLOW, true)
		# Red outline
		draw_rect(glow_rect, FLOW_BLOCKED_OUTLINE, false, 1.5)

## Override in subclasses for custom part body drawing
func _draw_part() -> void:
	# Default: simple rectangle
	var rect = Rect2(-8, -5, 16, 10)
	# Sour-warehouse parts are orange instead of steel, to match that annex.
	var pc: Color = Color(0.95, 0.45, 0.10) if (get_tree().current_scene and get_tree().current_scene.name == "SourWarehouse") else PART_COLOR
	draw_rect(rect, pc, true)
	draw_rect(rect, pc.darkened(0.3), false, 1.5)

# ─── HoseSystem Registration ─────────────────────────────────────────────

func _register_ports() -> void:
	var hs = _get_hose_system()
	if hs == null:
		return

	var positions = _get_port_positions()
	for i in range(ports.size()):
		var world_pos = global_position + positions[min(i, positions.size() - 1)]
		var port_id = hs.register_port(
			self, "part_%s" % part_key,
			"port_%d" % i, world_pos
		)
		ports[i]["port_id"] = port_id

func _get_hose_system() -> Node:
	var nodes = get_tree().get_nodes_in_group("hose_system")
	if nodes.is_empty():
		# Fall back to autoload
		return get_node_or_null("/root/HoseSystem")
	return nodes[0]

# ─── Connection API ──────────────────────────────────────────────────────

## Connect a specific port on this part to another part's port.
func connect_port(port_index: int, other_part: ConnectablePart, other_port_index: int) -> bool:
	if port_index < 0 or port_index >= ports.size():
		return false
	if other_port_index < 0 or other_port_index >= other_part.ports.size():
		return false
	if ports[port_index]["is_occupied"]:
		return false

	var hs = _get_hose_system()
	if hs == null:
		return false

	var my_port_id = ports[port_index]["port_id"]
	var other_port_id = other_part.ports[other_port_index]["port_id"]

	if hs.connect_hose(my_port_id, other_port_id):
		ports[port_index]["is_occupied"] = true
		ports[port_index]["connected_to_part"] = other_part
		ports[port_index]["connected_to_port_index"] = other_port_index

		other_part.ports[other_port_index]["is_occupied"] = true
		other_part.ports[other_port_index]["connected_to_part"] = self
		other_part.ports[other_port_index]["connected_to_port_index"] = port_index

		queue_redraw()
		other_part.queue_redraw()
		return true
	return false

## Disconnect a specific port.
func disconnect_port(port_index: int) -> void:
	if port_index < 0 or port_index >= ports.size():
		return
	if not ports[port_index]["is_occupied"]:
		return

	var hs = _get_hose_system()
	if hs:
		hs.disconnect_port(ports[port_index]["port_id"])

	var other = ports[port_index]["connected_to_part"]
	var other_idx = ports[port_index]["connected_to_port_index"]

	ports[port_index]["is_occupied"] = false
	ports[port_index]["connected_to_part"] = null
	ports[port_index]["connected_to_port_index"] = -1

	if other and is_instance_valid(other) and other_idx >= 0:
		other.ports[other_idx]["is_occupied"] = false
		other.ports[other_idx]["connected_to_part"] = null
		other.ports[other_idx]["connected_to_port_index"] = -1
		other.queue_redraw()

	queue_redraw()

## Disconnect all ports and return the part to inventory.
func dismantle() -> void:
	# Detach any brewery hoses first
	detach_all_hoses()

	# Disconnect part-to-part connections
	for i in range(ports.size()):
		disconnect_port(i)

	# Clean up port proxies
	for proxy in _port_proxies:
		if is_instance_valid(proxy):
			proxy.queue_free()
	_port_proxies.clear()

	# Return from "on the floor" back to "ready to use"
	# (Free auto-laid header parts never came out of inventory.)
	HardPipe.put_away(self)

	queue_free()

## Check if flow can pass through this part (for path tracing).
## Valves block flow when closed.
func allows_flow() -> bool:
	var part_def = PartsDatabase.get_part_by_key(part_key)
	if part_def and part_def.can_open_close:
		return is_open
	return true

# ─── Hose Drag Integration ──────────────────────────────────────────────

## Find any active HoseDrag in the scene
func _find_active_hose_drag() -> HoseDrag:
	var scene = get_tree().current_scene
	if scene == null:
		return null
	for child in scene.get_children():
		if child is HoseDrag and child._is_dragging:
			return child
	return null

## Get or create a PartPortProxy for a specific port index.
## Proxies mimic TankValve so HoseDrag can work with them.
func get_port_proxy(p_index: int) -> PartPortProxy:
	# Check if we already have one
	for proxy in _port_proxies:
		if is_instance_valid(proxy) and proxy.port_index == p_index:
			proxy.port_connected = (p_index < ports.size() and ports[p_index]["is_occupied"])
			return proxy

	# Create new proxy
	var proxy = PartPortProxy.new()
	proxy.name = "PortProxy_%d" % p_index
	proxy.setup(self, p_index)
	add_child(proxy)
	_port_proxies.append(proxy)
	return proxy

## Connect an active hose drag to a port on this part.
## If port_index < 0, auto-picks the first open port.
func _connect_hose_to_port(hose_drag: HoseDrag, port_index: int = -1) -> void:
	# Find the first open port if no specific port was selected
	if port_index < 0:
		for i in range(ports.size()):
			if not ports[i]["is_occupied"]:
				port_index = i
				break

	if port_index < 0:
		print("[ConnectablePart] No open ports on %s" % part_key)
		return

	if port_index >= ports.size():
		return

	if ports[port_index]["is_occupied"]:
		print("[ConnectablePart] Port %d on %s is already occupied" % [port_index, part_key])
		return

	var proxy = get_port_proxy(port_index)
	hose_drag.complete_drag(proxy, self)
	print("[ConnectablePart] Hose connected to port %d on %s" % [port_index, part_key])

## Start a hose drag FROM one of this part's ports.
func start_hose_drag_from_port(port_index: int) -> void:
	if port_index < 0 or port_index >= ports.size():
		return
	if ports[port_index]["is_occupied"]:
		print("[ConnectablePart] Port %d already occupied on %s" % [port_index, part_key])
		return

	var proxy = get_port_proxy(port_index)
	if proxy.port_connected:
		print("[ConnectablePart] Port proxy %d already connected" % port_index)
		return

	var drag = HoseDrag.new()
	get_tree().current_scene.add_child(drag)
	drag.start_drag(proxy, self)
	print("[ConnectablePart] Started hose drag from port %d on %s" % [port_index, part_key])

## Check if any port has a hose attached
func has_any_hose() -> bool:
	for proxy in _port_proxies:
		if is_instance_valid(proxy) and proxy.port_connected:
			return true
	# Also check ground_hoses group
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == self or hose.target_owner == self:
			return true
	return false

## Detach all hoses from this part
func detach_all_hoses() -> void:
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		if hose.source_owner == self or hose.target_owner == self:
			hose.disconnect_hose()
			print("[ConnectablePart] Detached hose from %s" % part_key)

## Open a small popup menu with part actions
func _open_part_action_menu() -> void:
	# Check if any menu is already open
	var scene = get_tree().current_scene
	if scene == null:
		return
	var existing = scene.find_child("PartActionPopup", true, false)
	if existing and not existing.is_queued_for_deletion():
		existing.queue_free()

	var popup = PopupMenu.new()
	popup.name = "PartActionPopup"
	var part_def = PartsDatabase.get_part_by_key(part_key)

	# ── Toggle Valve (most common action — put first) ──
	if part_def and part_def.can_open_close:
		var state_text = "Close" if is_open else "Open"
		popup.add_item("%s %s" % [state_text, part_def.display_name], 300)
		popup.add_separator()

	# ── Add Part — extend assembly from an open port ──
	var open_ports: Array = []
	for i in range(ports.size()):
		if not ports[i]["is_occupied"]:
			open_ports.append(i)
	if open_ports.size() > 0:
		for i in open_ports:
			var label_text = "Add Part"
			if part_def and i < part_def.port_labels.size():
				label_text = "Add Part → %s" % part_def.port_labels[i]
			else:
				label_text = "Add Part → Port %d" % i
			popup.add_item(label_text, 500 + i)  # ID = 500 + port_index

	# ── Attach Hose — for hose connections ──
	# Butterfly valve rule: don't offer "Attach Hose" if the BV already
	# has another part connected. A BV with parts on the other side is
	# inline — hoses should connect at the chain's end, not the valve.
	# Only show "Attach Hose" on a BV if it's a dead-end (no parts beyond it).
	var _show_attach_hose: bool = true
	if part_key == "butterfly_valve":
		for p in range(ports.size()):
			var connected = ports[p].get("connected_to_part")
			if connected != null and is_instance_valid(connected) and connected is ConnectablePart:
				_show_attach_hose = false
				break

	if _show_attach_hose:
		for i in open_ports:
			var label_text = "Attach Hose"
			if part_def and i < part_def.port_labels.size():
				label_text = "Attach Hose → %s" % part_def.port_labels[i]
			else:
				label_text = "Attach Hose → Port %d" % i
			popup.add_item(label_text, 100 + i)  # ID = 100 + port_index

	# ── Detach Hose ──
	if has_any_hose():
		popup.add_separator()
		popup.add_item("Detach Hose", 200)

	# ── Remove / Dismantle ──
	popup.add_separator()
	popup.add_item("Cut It Out (it's welded, so it's lost)" if welded else "Remove Part", 400)

	popup.id_pressed.connect(func(id: int):
		if id >= 500 and id < 600:
			# Add a new part to this port — open mini parts picker
			_open_add_part_picker(id - 500)
		elif id >= 100 and id < 200:
			# Attach hose from port
			start_hose_drag_from_port(id - 100)
		elif id == 200:
			detach_all_hoses()
		elif id == 300:
			_toggle_valve()
		elif id == 400:
			dismantle()
		popup.queue_free()
	)

	scene.add_child(popup)
	# Use viewport mouse position (screen coords), not world coords
	var screen_pos: Vector2 = get_global_transform_with_canvas().origin if _menu_at_part else get_viewport().get_mouse_position()
	_menu_at_part = false
	popup.position = Vector2i(int(screen_pos.x), int(screen_pos.y))
	popup.popup()

## Open a small popup to pick which part to add to a specific port.
func _open_add_part_picker(port_index: int) -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return

	var pi = get_node_or_null("/root/PartsInventory")
	if pi == null:
		return

	var popup = PopupMenu.new()
	popup.name = "AddPartPicker"

	# Show all parts that have stock ("ready to use")
	var part_ids: Array = []
	var all_keys = ["t_fitting", "cross_fitting", "sight_glass_part", "elbow_90",
					"keg_coupler", "barrel_bulldog", "butterfly_valve", "brew_hose", "drain_hose",
					"pipe_3ft", "pipe_6ft", "pipe_9ft", "manifold_4"]
	var item_idx = 0
	for key in all_keys:
		var ready_count: int = pi.get_count(key)
		if ready_count <= 0:
			continue
		var pdef = PartsDatabase.get_part_by_key(key)
		if pdef == null:
			continue
		# Picture first (same toon art as in the brewery), then the short name
		var row: int = item_idx
		var k: String = key
		var tex: Texture2D = PartArtBaker.icon(k, func():
			if is_instance_valid(popup) and row < popup.item_count:
				popup.set_item_icon(row, PartArtBaker.icon(k)))
		popup.add_icon_item(tex, "%s  (%d)" % [pdef.display_name, ready_count], item_idx)
		popup.set_item_icon_max_width(row, 40)
		part_ids.append(key)
		item_idx += 1

	if part_ids.is_empty():
		popup.add_item("No parts available", -1)
		popup.set_item_disabled(0, true)

	popup.id_pressed.connect(func(id: int):
		if id >= 0 and id < part_ids.size():
			_add_part_to_port(port_index, part_ids[id])
		popup.queue_free()
	)

	scene.add_child(popup)
	var screen_pos: Vector2 = get_global_transform_with_canvas().origin if _menu_at_part else get_viewport().get_mouse_position()
	_menu_at_part = false
	popup.position = Vector2i(int(screen_pos.x) + 10, int(screen_pos.y))
	popup.popup()

## Spawn a new part and attach it to this part's port.
func _add_part_to_port(port_index: int, new_part_key: String) -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return

	var pi = get_node_or_null("/root/PartsInventory")
	if pi and pi.get_count(new_part_key) <= 0:
		print("[ConnectablePart] No %s available" % new_part_key)
		return

	var pdef = PartsDatabase.get_part_by_key(new_part_key)
	if pdef == null:
		return

	# Create the part node
	var new_node: ConnectablePart = _create_part_by_key(new_part_key)
	if new_node == null:
		return

	# Position it so its port 0 aligns with our target port
	scene.add_child(new_node)
	var my_ports = _get_port_positions()
	var new_ports = new_node._get_port_positions()
	if port_index < my_ports.size() and new_ports.size() > 0:
		var my_port_world = global_position + my_ports[port_index]
		new_node.global_position = my_port_world - new_ports[0]

	# Register connection (deferred so ports are initialized)
	var p_idx = port_index
	call_deferred("_finalize_added_part", new_node, p_idx, new_part_key)

func _finalize_added_part(new_node: ConnectablePart, port_index: int, key: String) -> void:
	if not is_instance_valid(new_node):
		return
	new_node.connect_port(0, self, port_index)

	# Move from inventory to floor
	var pi = get_node_or_null("/root/PartsInventory")
	if pi:
		pi.place_on_floor(key)
	print("[ConnectablePart] Added %s to port %d" % [key, port_index])

## Factory helper to create part by key (instance-side; delegates to the static).
func _create_part_by_key(key: String) -> ConnectablePart:
	return create_part(key)

## Static factory — build a fresh part node for a part key. Used by the in-world
## add/swap flow and by PipeAutoRouter when laying an auto-routed trunk.
static func create_part(key: String) -> ConnectablePart:
	match key:
		"t_fitting":
			var n = TFitting.new()
			n.name = "TFitting_%d" % randi()
			return n
		"sight_glass_part":
			var n = SightGlassPart.new()
			n.name = "SightGlass_%d" % randi()
			return n
		"elbow_90":
			var n = ElbowPart.new()
			n.name = "Elbow_%d" % randi()
			return n
		"keg_coupler":
			var n = KegCoupler.new()
			n.name = "KegCoupler_%d" % randi()
			return n
		"barrel_bulldog":
			var n = BarrelBulldog.new()
			n.name = "BarrelBulldog_%d" % randi()
			return n
		"butterfly_valve":
			var n = InlineValve.new()
			n.name = "InlineValve_%d" % randi()
			return n
		"brew_hose":
			var n = ConnectablePart.new()
			n.part_key = "brew_hose"
			n.name = "BrewHose_%d" % randi()
			return n
		"drain_hose":
			var n = DrainHosePart.new()
			n.name = "DrainHose_%d" % randi()
			return n
		"cross_fitting":
			var n = CrossFitting.new()
			n.name = "CrossFitting_%d" % randi()
			return n
		"pipe_3ft", "pipe_6ft", "pipe_9ft":
			var n = PipePart.new()
			n.part_key = key
			n.name = "Pipe_%s_%d" % [key, randi()]
			return n
		"manifold_4":
			var n = ManifoldPart.new()
			n.part_key = key
			n.name = "Manifold_%s_%d" % [key, randi()]
			return n
	return null

# ─── Save / Load ─────────────────────────────────────────────────────────

func get_save_data() -> Dictionary:
	# Build connection list — which part_id/port we're connected to at each port
	# (Links live in connected_to_part / connected_to_port_index — the old
	# "connected_part_id" key was never set, so every link saved as 0 and the
	# plumbing fell apart into loose parts on every load.)
	var connections: Array = []
	for i in range(ports.size()):
		var p = ports[i]
		var other = p.get("connected_to_part")
		var oid: int = 0
		var oport: int = -1
		if other != null and is_instance_valid(other) and other is ConnectablePart:
			oid = other.part_id
			oport = int(p.get("connected_to_port_index", -1))
		connections.append({
			"is_occupied": p.get("is_occupied", false),
			"connected_part_id": oid,
			"connected_port": oport,
		})
	return {
		"tank_links": _save_tank_links(),
		"port_layout": 2,          # 2 = the shorter parts (2026-11-25)
		"part_key": part_key,
		"part_id": part_id,
		"is_open": is_open,
		"position_x": global_position.x,
		"position_y": global_position.y,
		"elevation": elevation,
		"length_ft_override": length_ft_override,
		"connections": connections,
		# Shape + header state (elbows/Ts/pipes turned, exact-length runs, capped
		# header ends). Missing in older saves → defaults.
		"orientation": int(get("orientation")) if get("orientation") != null else 0,
		"span_px": float(get("span_px")) if get("span_px") != null else 0.0,
		"capped_ports": get_meta("capped_ports", []),
		"free_part": free_part,
		"welded": welded,
		"auto": auto,
		"soil": soil,
		"clean_at": clean_at,
		"holds": holds.duplicate(),
		"meters": meters.duplicate(true),
		"pump": pump,
	}

## Which of this part's ports are plugged into a tank / vessel (via HoseSystem),
## saved as the tank's scene path + valve so a load can plug them back in.
func _save_tank_links() -> Array:
	var out: Array = []
	var hs = _get_hose_system()
	var scene = get_tree().current_scene if is_inside_tree() else null
	if hs == null or scene == null:
		return out
	for port_info in hs.get_ports_for_owner(self):
		if not port_info.is_occupied or not hs.ports.has(port_info.connected_to):
			continue
		var other = hs.ports[port_info.connected_to]
		var owner = other.owner_node
		if owner == null or not is_instance_valid(owner) or owner is ConnectablePart:
			continue
		var tank = owner.get_parent() if owner is TankValve else owner
		var pidx: int = int(String(port_info.valve_id).trim_prefix("port_")) if String(port_info.valve_id).begins_with("port_") else 0
		out.append({
			"port": pidx,
			"tank_path": str(scene.get_path_to(tank)),
			"valve_id": String(other.valve_id),
			"owner_type": String(other.owner_type),
		})
	return out


func load_save_data(data: Dictionary) -> void:
	part_key  = data.get("part_key", "")
	part_id   = int(data.get("part_id", 0))
	# Heal pre-fix saves where every part was id 0 (which collapsed them on restore),
	# and keep the allocator ahead of restored ids so new parts never collide.
	if part_id == 0:
		part_id = _alloc_part_id()
	else:
		_id_counter = max(_id_counter, part_id)
	is_open   = data.get("is_open", false)
	elevation = int(data.get("elevation", 0))
	length_ft_override = float(data.get("length_ft_override", -1.0))
	free_part = bool(data.get("free_part", false))
	welded = bool(data.get("welded", false))
	auto = bool(data.get("auto", false))
	soil = bool(data.get("soil", false))
	clean_at = float(data.get("clean_at", 0.0))
	holds = data.get("holds", {})
	meters = PipeMeters.from_save(data.get("meters", []))
	PipeMeters.show_on(self)
	pump = data.get("pump", "")
	PipePump.show_on(self)
	if data.has("orientation") and get("orientation") != null:
		set("orientation", int(data["orientation"]))
	if data.has("span_px") and get("span_px") != null:
		set("span_px", float(data["span_px"]))
	# JSON hands numbers back as floats — port indices must be ints again.
	var caps: Array = (data.get("capped_ports", []) as Array).map(func(x): return int(x))
	if not caps.is_empty():
		set_meta("capped_ports", caps)
	global_position = Vector2(
		data.get("position_x", 0.0),
		data.get("position_y", 0.0)
	)
	# Ports start OPEN; SaveSystem._relink_parts() plugs the saved links back in
	# (part↔part by id, part↔tank by path) once every part exists.
	var saved_conns: Array = data.get("connections", [])
	# Saves from before links were stored (no "tank_links" key) only know a port
	# was "in use" — flag those so the load can repair them by position.
	var legacy: bool = not data.has("tank_links")
	for i in range(min(saved_conns.size(), ports.size())):

		ports[i]["is_occupied"] = false
		ports[i]["connected_part_id"] = int(saved_conns[i].get("connected_part_id", 0))
		ports[i]["connected_port"] = int(saved_conns[i].get("connected_port", -1))
		# Old saves didn't even mark every linked port as used (tank links never
		# were), so EVERY port of an old-save part may be repaired by position.
		ports[i]["relink_heal"] = legacy and int(ports[i]["connected_part_id"]) <= 0
	set_meta("saved_tank_links", data.get("tank_links", []))
	# Saved before parts got shorter → its positions match the FULL-size ports
	# (position repairs use those; the load then re-seats at the new size).
	if int(data.get("port_layout", 1)) < 2:
		set_meta("legacy_layout", true)

## Pad Y (PadUI._use_y_target): the right-click action menu (open/close valve,
## attach hose, add part…), shown at the part rather than the mouse.
var _menu_at_part := false

func pad_y_range() -> float:
	return 70.0

func pad_y_use() -> void:
	_menu_at_part = true
	_open_part_action_menu()


## Port positions to match SAVED positions against: a part saved before parts
## got shorter sits where its full-size ports were.
func heal_port_positions() -> Array:
	return _raw_port_positions() if has_meta("legacy_layout") else _get_port_positions()
