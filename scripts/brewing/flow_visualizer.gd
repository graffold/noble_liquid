# flow_visualizer.gd — Shows players WHERE liquid is flowing
# ─────────────────────────────────────────────────────────────────────────────
# Attach as a child of the main cellar/brewhouse scene (or autoload).
#
# This is the "visual guideline" system. When a transfer or flow is active,
# it traces the path from source to destination through all connected hoses,
# valves, and parts. Everything along the path lights up green. Everything
# PAST a closed valve shows as red/blocked.
#
# HOW IT WORKS:
#   1. Any script can call start_flow(source_owner, fluid_type) to begin
#   2. FlowVisualizer uses HoseSystem.trace_flow_path() to find the route
#   3. It tags every HoseGround and ConnectablePart on the path as "flowing"
#   4. Those nodes read their flow state in _draw() / _process() and glow
#   5. When a valve toggles, we re-trace the path automatically
#   6. Call stop_flow() when the transfer is done
#
# FLOW RULES (one-way pathway):
#   - Flow always goes from SOURCE → through hoses/parts → to DESTINATION
#   - Butterfly valves act as gates: open = flow passes, closed = flow stops
#   - Only ONE active flow per source at a time
#   - T-fittings split flow (both branches light up if valves allow)
#
# VISUAL FEEDBACK:
#   - Active path: green glow on hoses, green outline on parts
#   - Blocked: red dashed line + X icon at the closed valve
#   - Flow direction: animated moving dots/dashes on hoses
#   - Inactive (no flow): normal grey appearance
# ─────────────────────────────────────────────────────────────────────────────
extends Node
# class_name FlowVisualizer  # Removed — autoload singleton already provides global access

signal flow_path_changed(active_port_ids: Array, blocked_port_ids: Array)

## Currently active flows. Key = source owner instance ID, Value = FlowState
var active_flows: Dictionary = {}

## How often to re-trace paths (seconds). Keeps things responsive without
## burning CPU every frame.
const RETRACE_INTERVAL: float = 0.25
var _retrace_timer: float = 0.0

## Flow state for one active transfer
class FlowState:
	var source_owner: Node = null
	var fluid_type: String = ""          # "beer", "water", "cip_caustic", "cip_acid", "cip_rinse"
	var active_port_ids: Array = []      # port_ids where flow is reaching
	var blocked_port_ids: Array = []     # port_ids just past a closed valve
	var active_hoses: Array = []         # HoseGround nodes on the active path
	var blocked_hoses: Array = []        # HoseGround nodes past the block point
	var active_parts: Array = []         # ConnectablePart nodes on the active path
	var blocked_parts: Array = []        # ConnectablePart nodes past the block
	var flow_direction: Dictionary = {}  # port_id -> next_port_id (for arrow direction)

func _ready() -> void:
	add_to_group("flow_visualizer")

	# Listen for valve toggles to re-trace immediately
	get_tree().node_added.connect(_on_node_added)

	# Connect to existing valves
	_connect_existing_valves()

func _process(delta: float) -> void:
	if active_flows.is_empty():
		return

	_retrace_timer += delta
	if _retrace_timer >= RETRACE_INTERVAL:
		_retrace_timer = 0.0
		_retrace_all_flows()

# ─── Public API ──────────────────────────────────────────────────────────────

## Start visualizing flow from a source. Call this when a transfer begins
## (knockout, CIP, tank-to-tank transfer, etc.)
func start_flow(source_owner: Node, fluid_type: String = "beer") -> void:
	var key = source_owner.get_instance_id()
	var state = FlowState.new()
	state.source_owner = source_owner
	state.fluid_type = fluid_type
	active_flows[key] = state

	# Immediately trace and light up the path
	_trace_flow(state)
	print("[FlowVisualizer] Flow started from %s (%s)" % [source_owner.name, fluid_type])

## Stop flow from a source. Clears all visual highlights.
func stop_flow(source_owner: Node) -> void:
	var key = source_owner.get_instance_id()
	if not active_flows.has(key):
		return

	var state = active_flows[key]
	_clear_flow_visuals(state)
	active_flows.erase(key)
	print("[FlowVisualizer] Flow stopped from %s" % source_owner.name)

## Stop ALL active flows (e.g. when leaving the cellar scene).
func stop_all_flows() -> void:
	for key in active_flows.keys():
		_clear_flow_visuals(active_flows[key])
	active_flows.clear()

## Check if any flow is currently active.
func has_active_flow() -> bool:
	return not active_flows.is_empty()

## Check if a specific node is on an active flow path.
func is_on_active_path(node: Node) -> bool:
	for key in active_flows:
		var state = active_flows[key]
		if node in state.active_parts or node in state.active_hoses:
			return true
		if node == state.source_owner:
			return true
	return false

## Check if a specific node is past a block point.
func is_blocked(node: Node) -> bool:
	for key in active_flows:
		var state = active_flows[key]
		if node in state.blocked_parts or node in state.blocked_hoses:
			return true
	return false

## Get the fluid type currently flowing through a node (or "" if none).
func get_fluid_type(node: Node) -> String:
	for key in active_flows:
		var state = active_flows[key]
		if node in state.active_parts or node in state.active_hoses:
			return state.fluid_type
		if node == state.source_owner:
			return state.fluid_type
	return ""

# ─── Internal: Trace Flow Path ──────────────────────────────────────────────

func _trace_flow(state: FlowState) -> void:
	var hs = _get_hose_system()
	if hs == null:
		return

	# Clear previous visuals before retracing
	_clear_flow_visuals(state)

	# Find all ports belonging to the source owner
	var source_ports = hs.get_ports_for_owner(state.source_owner)
	if source_ports.is_empty():
		return

	var all_active_ports: Array = []
	var all_blocked_ports: Array = []

	# Trace from each occupied source port
	for port_info in source_ports:
		if not port_info.is_occupied:
			continue

		# Use the flow-aware trace (respects valve open/close)
		var flow_path = hs.trace_flow_path(port_info.port_id)
		all_active_ports.append_array(flow_path)

		# Also trace the FULL path (ignoring valves) to find blocked sections
		var full_path = hs.trace_path(port_info.port_id)
		for pid in full_path:
			if pid not in all_active_ports and pid not in all_blocked_ports:
				all_blocked_ports.append(pid)

	state.active_port_ids = all_active_ports
	state.blocked_port_ids = all_blocked_ports

	# Now find the actual scene nodes (hoses and parts) for these ports
	_resolve_visual_nodes(state, hs)

	# Apply visual state to all nodes
	_apply_flow_visuals(state)

	flow_path_changed.emit(all_active_ports, all_blocked_ports)

func _resolve_visual_nodes(state: FlowState, hs: Node) -> void:
	state.active_hoses.clear()
	state.blocked_hoses.clear()
	state.active_parts.clear()
	state.blocked_parts.clear()

	# Collect all owners from active ports
	var active_owners: Array = []
	for pid in state.active_port_ids:
		if hs.ports.has(pid):
			var port_owner = hs.ports[pid].owner_node
			if port_owner and is_instance_valid(port_owner) and port_owner not in active_owners:
				active_owners.append(port_owner)

	# Collect all owners from blocked ports
	var blocked_owners: Array = []
	for pid in state.blocked_port_ids:
		if hs.ports.has(pid):
			var port_owner = hs.ports[pid].owner_node
			if port_owner and is_instance_valid(port_owner) and port_owner not in blocked_owners:
				if port_owner not in active_owners:  # don't double-tag
					blocked_owners.append(port_owner)

	# Sort into hoses vs parts
	for port_owner in active_owners:
		if port_owner is ConnectablePart:
			state.active_parts.append(port_owner)

	for port_owner in blocked_owners:
		if port_owner is ConnectablePart:
			state.blocked_parts.append(port_owner)

	# Find HoseGround nodes that connect active owners
	var ground_hoses = get_tree().get_nodes_in_group("ground_hoses")
	for hose in ground_hoses:
		if not is_instance_valid(hose):
			continue
		var src = hose.source_owner
		var tgt = hose.target_owner
		if not src or not tgt:
			continue

		var src_active = src in active_owners or src == state.source_owner
		var tgt_active = tgt in active_owners or tgt == state.source_owner

		if src_active and tgt_active:
			state.active_hoses.append(hose)
		elif src_active or tgt_active:
			# One end is active, other might be blocked
			var src_blocked = src in blocked_owners
			var tgt_blocked = tgt in blocked_owners
			if src_blocked or tgt_blocked:
				state.blocked_hoses.append(hose)
			elif src_active or tgt_active:
				# Hose connects active to something — still part of active path
				state.active_hoses.append(hose)

# ─── Internal: Apply/Clear Visual State ──────────────────────────────────────

func _apply_flow_visuals(state: FlowState) -> void:
	# Tag active hoses
	for hose in state.active_hoses:
		if is_instance_valid(hose):
			hose.set_meta("flow_active", true)
			hose.set_meta("flow_blocked", false)
			hose.set_meta("fluid_type", state.fluid_type)
			hose.queue_redraw()

	# Tag blocked hoses
	for hose in state.blocked_hoses:
		if is_instance_valid(hose):
			hose.set_meta("flow_active", false)
			hose.set_meta("flow_blocked", true)
			hose.set_meta("fluid_type", "")
			hose.queue_redraw()

	# Tag active parts
	for part in state.active_parts:
		if is_instance_valid(part):
			part.set_meta("flow_active", true)
			part.set_meta("flow_blocked", false)
			part.set_meta("fluid_type", state.fluid_type)
			part.queue_redraw()

	# Tag blocked parts
	for part in state.blocked_parts:
		if is_instance_valid(part):
			part.set_meta("flow_active", false)
			part.set_meta("flow_blocked", true)
			part.set_meta("fluid_type", "")
			part.queue_redraw()

func _clear_flow_visuals(state: FlowState) -> void:
	# Clear hoses
	for hose in state.active_hoses + state.blocked_hoses:
		if is_instance_valid(hose):
			hose.remove_meta("flow_active")
			hose.remove_meta("flow_blocked")
			hose.remove_meta("fluid_type")
			hose.queue_redraw()

	# Clear parts
	for part in state.active_parts + state.blocked_parts:
		if is_instance_valid(part):
			part.remove_meta("flow_active")
			part.remove_meta("flow_blocked")
			part.remove_meta("fluid_type")
			part.queue_redraw()

# ─── Internal: Retrace on valve changes ──────────────────────────────────────

func _retrace_all_flows() -> void:
	for key in active_flows:
		_trace_flow(active_flows[key])

## When a valve is toggled, retrace immediately (don't wait for timer)
func _on_valve_toggled(_part: ConnectablePart, _is_open: bool) -> void:
	_retrace_timer = RETRACE_INTERVAL  # Force retrace next frame

## Listen for new ConnectablePart nodes entering the tree
func _on_node_added(node: Node) -> void:
	if node is ConnectablePart:
		if not node.valve_toggled.is_connected(_on_valve_toggled):
			node.valve_toggled.connect(_on_valve_toggled)

## Connect to valve_toggled signals on all existing parts
func _connect_existing_valves() -> void:
	await get_tree().process_frame  # wait for scene to be ready
	for node in get_tree().get_nodes_in_group("connectable_parts"):
		if node is ConnectablePart:
			if not node.valve_toggled.is_connected(_on_valve_toggled):
				node.valve_toggled.connect(_on_valve_toggled)

# ─── Helpers ─────────────────────────────────────────────────────────────────

func _get_hose_system() -> Node:
	var nodes = get_tree().get_nodes_in_group("hose_system")
	if nodes.is_empty():
		return get_node_or_null("/root/HoseSystem")
	return nodes[0]
