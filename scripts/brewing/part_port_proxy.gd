# part_port_proxy.gd — Lightweight TankValve-like proxy for ConnectablePart ports
# HoseDrag expects a TankValve-like object with:
#   - valve_id: String
#   - global_position: Vector2
#   - port_connected: bool
#   - attach_hose(hose)
#   - detach_hose()
#
# This class wraps a ConnectablePart + port_index to provide that interface,
# so players can drag hoses to/from part ports just like vessel valves.
extends Area2D
class_name PartPortProxy

## The part this proxy belongs to
var owner_part: ConnectablePart = null

## Which port index on the part
var port_index: int = 0

## Mimics TankValve interface
var valve_id: String = "port_0"
var valve_offset: Vector2 = Vector2.ZERO
var port_connected: bool = false
var connected_hose = null

func setup(part: ConnectablePart, p_index: int) -> void:
	owner_part = part
	port_index = p_index
	valve_id = "port_%d" % p_index

	# Position at the port's world location
	var port_positions = part._get_port_positions()
	if p_index < port_positions.size():
		valve_offset = port_positions[p_index]

	position = valve_offset

	# Check if this port is already occupied
	if p_index < part.ports.size():
		port_connected = part.ports[p_index]["is_occupied"]

func attach_hose(hose) -> void:
	connected_hose = hose
	port_connected = true
	# Mark the port as occupied on the ConnectablePart
	if owner_part and port_index < owner_part.ports.size():
		owner_part.ports[port_index]["is_occupied"] = true
	if owner_part:
		owner_part.queue_redraw()

func detach_hose() -> void:
	connected_hose = null
	port_connected = false
	if owner_part and port_index < owner_part.ports.size():
		owner_part.ports[port_index]["is_occupied"] = false
	if owner_part:
		owner_part.queue_redraw()
