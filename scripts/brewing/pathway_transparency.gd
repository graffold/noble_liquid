# pathway_transparency.gd — Makes elevated pathways transparent when approached
# Attach to the main scene as an autoload or child of the cellar scene.
#
# When a player uses two 90° elbows to create an "up and over" pathway,
# the elevated section (and everything connected to it) needs to turn
# transparent so the player, forklifts, and pallet jacks can see and
# move underneath without visual obstruction.
#
# How it works:
#   1. Every frame, check distance from player/forklift/pallet jack to
#      each elevated ConnectablePart
#   2. If close enough, mark that part AND all connected elevated parts
#      as transparent
#   3. ConnectablePart._process() handles the smooth alpha lerp
#
# "Elevated" parts are those with elevation > 0 (set when the player
# builds an up-and-over with elbows).
extends Node
class_name PathwayTransparency

## How close the player/vehicle needs to be before transparency kicks in
const TRANSPARENCY_DISTANCE: float = 120.0

## How close before full transparency (closest = most transparent)
const FULL_TRANSPARENCY_DISTANCE: float = 60.0

func _process(_delta: float) -> void:
	# Get all mobile entities that should trigger transparency
	var entities: Array = _get_transparency_triggers()
	if entities.is_empty():
		return

	# Get all elevated parts
	var elevated_parts: Array = _get_elevated_parts()
	if elevated_parts.is_empty():
		return

	# For each elevated part, check if any entity is close
	for part in elevated_parts:
		if not is_instance_valid(part):
			continue
		var should_be_transparent = false

		for entity in entities:
			if not is_instance_valid(entity):
				continue
			var dist = part.global_position.distance_to(entity.global_position)
			if dist < TRANSPARENCY_DISTANCE:
				should_be_transparent = true
				break

		part.is_transparent = should_be_transparent

		# If this part is transparent, also make all connected elevated parts transparent
		if should_be_transparent:
			_propagate_transparency(part)

## Find all entities that should trigger transparency (player, forklifts, pallet jacks)
func _get_transparency_triggers() -> Array:
	var result: Array = []

	# Player
	var scene = get_tree().current_scene
	if scene:
		var player = scene.find_child("Player", true, false)
		if player and player is Node2D:
			result.append(player)

	# Forklifts
	for node in get_tree().get_nodes_in_group("forklifts"):
		if is_instance_valid(node) and node is Node2D:
			result.append(node)

	# Pallet jacks
	for node in get_tree().get_nodes_in_group("pallet_jacks"):
		if is_instance_valid(node) and node is Node2D:
			result.append(node)

	return result

## Get all ConnectableParts that are elevated (elevation > 0)
func _get_elevated_parts() -> Array:
	var result: Array = []
	for node in get_tree().get_nodes_in_group("connectable_parts"):
		if is_instance_valid(node) and node is ConnectablePart:
			var cp: ConnectablePart = node as ConnectablePart
			if cp.elevation > 0:
				result.append(cp)
	return result

## Walk through connected parts and make them transparent too,
## as long as they're also elevated.
func _propagate_transparency(start_part: ConnectablePart) -> void:
	var visited: Dictionary = {}
	var queue: Array = [start_part]
	visited[start_part.get_instance_id()] = true

	while not queue.is_empty():
		var current: ConnectablePart = queue.pop_front()

		for port_data in current.ports:
			var connected = port_data.get("connected_to_part")
			if connected == null or not is_instance_valid(connected):
				continue
			if not (connected is ConnectablePart):
				continue

			var cp: ConnectablePart = connected as ConnectablePart
			if visited.has(cp.get_instance_id()):
				continue
			visited[cp.get_instance_id()] = true

			# Only propagate to other elevated parts
			if cp.elevation > 0:
				cp.is_transparent = true
				queue.append(cp)

			# Also handle ground hoses connected to elevated parts
			# (the hose itself should go transparent too)
			_check_connected_hoses(cp)

## Also make any ground hoses connected to elevated parts transparent
func _check_connected_hoses(part: ConnectablePart) -> void:
	for hose in get_tree().get_nodes_in_group("ground_hoses"):
		if not is_instance_valid(hose):
			continue
		# Check if the hose connects to this part's owner (through valve references)
		if hose.source_owner == part or hose.target_owner == part:
			hose.modulate.a = 0.25 if part.is_transparent else 1.0
