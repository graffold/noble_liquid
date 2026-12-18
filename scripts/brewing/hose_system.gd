# hose_system.gd — Foundation for the hose & pipe connection system
# Manages hose connections between valves, pipes, T-fittings, sight glasses,
# and swing panels. Players build pathways for beer, water, and chemicals
# to flow between equipment.
#
# This is the data layer — it tracks what's connected to what.
# Visual rendering of hoses happens in hose_renderer.gd (future).
#
# Terminology:
#   Port      — any connection point (valve on a tank, end of a pipe, arm of a T)
#   Hose      — flexible connection between two ports
#   Pipe      — rigid connection (permanent install)
#   T-fitting — splits one path into two (3 ports)
#   Sight glass — inline transparent section (2 ports, lets you see flow)
#   Swing panel — multi-port panel for quick route changes (like a patch bay)
extends Node
# class_name HoseSystem  # Removed — autoload singleton already provides global access

signal connection_made(from_port: String, to_port: String)
signal connection_broken(from_port: String, to_port: String)
signal flow_started(path: Array)
signal flow_stopped(path: Array)

## All registered ports in the system. Key = port_id, Value = PortInfo
var ports: Dictionary = {}

## Active connections. Each entry: { "from": port_id, "to": port_id, "type": "hose"|"pipe" }
var connections: Array = []

## Equipment types that can be placed in the cellar
enum EquipmentType {
	HOSE,          # Flexible hose between two ports
	PIPE,          # Rigid permanent pipe
	T_FITTING,     # 3-way split
	SIGHT_GLASS,   # Inline transparent section
	SWING_PANEL,   # Multi-port switching panel
	ELBOW,         # 90-degree pipe bend
	REDUCER,       # Changes pipe diameter
	PUMP,          # Moves liquid through the system
	VALVE,         # Controls flow (butterfly, ball, etc.)
}

## Port info stored for each registered port
class PortInfo:
	var port_id: String = ""
	var owner_node: Node = null       # The tank/equipment this port belongs to
	var owner_type: String = ""       # "fermentor", "bright_tank", "vessel", "t_fitting", etc.
	var valve_id: String = ""         # Which valve on the equipment (bottom_cone, racking_arm, etc.)
	var world_position: Vector2 = Vector2.ZERO
	var is_occupied: bool = false     # True if a hose/pipe is connected here
	var connected_to: String = ""     # port_id of the other end

func _ready() -> void:
	add_to_group("hose_system")
	print("[HoseSystem] Ready")

# ─── Port Registration ──────────────────────────────────────────────────

## Register a port (valve) so the hose system knows about it.
## Returns the generated port_id.
func register_port(p_owner: Node, owner_type: String, valve_id: String, world_pos: Vector2) -> String:
	var port_id = "%s_%s_%d" % [owner_type, valve_id, p_owner.get_instance_id()]
	var info = PortInfo.new()
	info.port_id = port_id
	info.owner_node = p_owner
	info.owner_type = owner_type
	info.valve_id = valve_id
	info.world_position = world_pos
	ports[port_id] = info
	return port_id

## Remove a port (when equipment is moved or destroyed)
func unregister_port(port_id: String) -> void:
	if ports.has(port_id):
		# Break any connection on this port first
		disconnect_port(port_id)
		ports.erase(port_id)

## Update a port's world position (when equipment moves)
func update_port_position(port_id: String, new_pos: Vector2) -> void:
	if ports.has(port_id):
		ports[port_id].world_position = new_pos

# ─── Connections ─────────────────────────────────────────────────────────

## Connect two ports with a hose. Returns true if successful.
func connect_hose(from_port_id: String, to_port_id: String) -> bool:
	return _make_connection(from_port_id, to_port_id, "hose")

## Connect two ports with a pipe. Returns true if successful.
func connect_pipe(from_port_id: String, to_port_id: String) -> bool:
	return _make_connection(from_port_id, to_port_id, "pipe")

func _make_connection(from_id: String, to_id: String, conn_type: String) -> bool:
	if not ports.has(from_id) or not ports.has(to_id):
		print("[HoseSystem] Connection failed — port not found")
		return false
	if from_id == to_id:
		print("[HoseSystem] Connection failed — can't connect port to itself")
		return false
	if ports[from_id].is_occupied or ports[to_id].is_occupied:
		print("[HoseSystem] Connection failed — port already occupied")
		return false

	ports[from_id].is_occupied = true
	ports[from_id].connected_to = to_id
	ports[to_id].is_occupied = true
	ports[to_id].connected_to = from_id

	connections.append({
		"from": from_id,
		"to": to_id,
		"type": conn_type,
	})

	connection_made.emit(from_id, to_id)
	print("[HoseSystem] Connected %s -> %s (%s)" % [from_id, to_id, conn_type])
	return true

## Disconnect a port from whatever it's connected to.
func disconnect_port(port_id: String) -> void:
	if not ports.has(port_id):
		return
	var port = ports[port_id]
	if not port.is_occupied:
		return

	var other_id = port.connected_to

	# Remove the connection from the list
	for i in range(connections.size() - 1, -1, -1):
		var conn = connections[i]
		if conn["from"] == port_id or conn["to"] == port_id:
			connections.remove_at(i)

	# Clear both ports
	port.is_occupied = false
	port.connected_to = ""
	if ports.has(other_id):
		ports[other_id].is_occupied = false
		ports[other_id].connected_to = ""

	connection_broken.emit(port_id, other_id)
	print("[HoseSystem] Disconnected %s from %s" % [port_id, other_id])

# ─── Path Finding ────────────────────────────────────────────────────────

## Trace a path from a starting port through all connections.
## Returns an array of port_ids in order.
## Useful for checking if beer/CIP chemicals can flow from A to B.
func trace_path(start_port_id: String) -> Array:
	var path: Array = [start_port_id]
	var visited: Dictionary = { start_port_id: true }
	var current = start_port_id

	while ports.has(current) and ports[current].is_occupied:
		var next_id = ports[current].connected_to
		if visited.has(next_id):
			break  # avoid infinite loops
		visited[next_id] = true
		path.append(next_id)

		# Check if the next port's owner has another port that continues the path
		# (e.g., a T-fitting or sight glass has multiple ports)
		var _next_port = ports[next_id]
		var sibling_port_id = _find_sibling_port(next_id)
		if sibling_port_id != "" and not visited.has(sibling_port_id):
			visited[sibling_port_id] = true
			path.append(sibling_port_id)
			current = sibling_port_id
		else:
			break  # end of the line

	return path

## Find another port on the same equipment (for inline equipment like sight glasses).
## For SwingPanels, bridges across to the matching valve on the partner panel.
## Returns "" if there's no sibling or the sibling is already visited.
func _find_sibling_port(port_id: String) -> String:
	if not ports.has(port_id):
		return ""
	var port = ports[port_id]
	# ── Swing panel bridge: cross to the partner panel's matching valve ──
	if port.owner_node != null and port.owner_node.has_method("get_partner_hose_port_id"):
		var partner_port_id: String = port.owner_node.get_partner_hose_port_id(port.valve_id)
		if partner_port_id != "":
			return partner_port_id
		return ""  # swing panel with no registered partner — stop here
	# ── Standard: another port on the same equipment (sight glass, T-fitting) ──
	for other_id in ports:
		if other_id == port_id:
			continue
		var other = ports[other_id]
		if other.owner_node == port.owner_node and other.valve_id != port.valve_id:
			return other_id
	return ""

# ─── Queries ─────────────────────────────────────────────────────────────

## Check if two specific equipment pieces are connected (directly or through a path).
func are_connected(owner_a: Node, owner_b: Node) -> bool:
	# Find ports belonging to owner_a
	for port_id in ports:
		var port = ports[port_id]
		if port.owner_node == owner_a and port.is_occupied:
			var path = trace_path(port_id)
			for path_port_id in path:
				if ports.has(path_port_id) and ports[path_port_id].owner_node == owner_b:
					return true
	return false

## Get all ports belonging to a specific equipment node.
func get_ports_for_owner(p_owner: Node) -> Array:
	var result: Array = []
	for port_id in ports:
		if ports[port_id].owner_node == p_owner:
			result.append(ports[port_id])
	return result

## Get all unoccupied ports (available for connection).
func get_available_ports() -> Array:
	var result: Array = []
	for port_id in ports:
		if not ports[port_id].is_occupied:
			result.append(ports[port_id])
	return result

# ─── Flow-Aware Path Finding (Parts System) ─────────────────────────────

## Trace a flow-aware path that respects valve open/close state.
## Returns an array of port_ids where flow can actually reach.
## Stops at closed valves (ConnectablePart with allows_flow() == false).
func trace_flow_path(start_port_id: String) -> Array:
	var path: Array = [start_port_id]
	var visited: Dictionary = { start_port_id: true }
	var current = start_port_id

	while ports.has(current) and ports[current].is_occupied:
		var next_id = ports[current].connected_to
		if visited.has(next_id):
			break
		visited[next_id] = true

		# Check if the owner of the next port allows flow
		var next_port = ports[next_id]
		if next_port.owner_node and next_port.owner_node.has_method("allows_flow"):
			if not next_port.owner_node.allows_flow():
				path.append(next_id)
				break

		path.append(next_id)

		# For multi-port parts (T-fittings), find ALL sibling ports
		var siblings = _find_all_sibling_ports(next_id)
		for sibling_id in siblings:
			if not visited.has(sibling_id):
				visited[sibling_id] = true
				path.append(sibling_id)
				if ports.has(sibling_id) and ports[sibling_id].is_occupied:
					var sub_path = _trace_sub_path(sibling_id, visited)
					path.append_array(sub_path)

		# Continue from the next port's sibling (inline parts)
		var sibling = _find_sibling_port(next_id)
		if sibling != "" and not visited.has(sibling):
			visited[sibling] = true
			path.append(sibling)
			current = sibling
		else:
			break

	return path

## Find ALL other ports on the same equipment (for T-fittings with 3+ ports).
func _find_all_sibling_ports(port_id: String) -> Array:
	var result: Array = []
	if not ports.has(port_id):
		return result
	var port = ports[port_id]
	for other_id in ports:
		if other_id == port_id:
			continue
		var other = ports[other_id]
		if other.owner_node == port.owner_node:
			result.append(other_id)
	return result

## Internal: trace a sub-path from a port, using an existing visited set.
func _trace_sub_path(start_id: String, visited: Dictionary) -> Array:
	var path: Array = []
	var current = start_id

	while ports.has(current) and ports[current].is_occupied:
		var next_id = ports[current].connected_to
		if visited.has(next_id):
			break
		visited[next_id] = true

		var next_port = ports[next_id]
		if next_port.owner_node and next_port.owner_node.has_method("allows_flow"):
			if not next_port.owner_node.allows_flow():
				path.append(next_id)
				break

		path.append(next_id)

		var sibling = _find_sibling_port(next_id)
		if sibling != "" and not visited.has(sibling):
			visited[sibling] = true
			path.append(sibling)
			current = sibling
		else:
			break

	return path

## Check if flow can reach from owner_a to owner_b (respecting valve states).
func can_flow_between(owner_a: Node, owner_b: Node) -> bool:
	for port_id in ports:
		var port = ports[port_id]
		if port.owner_node == owner_a and port.is_occupied:
			var flow_path = trace_flow_path(port_id)
			for path_port_id in flow_path:
				if ports.has(path_port_id) and ports[path_port_id].owner_node == owner_b:
					return true
	return false
