# taproom_scene.gd
# Attach to the root node of taproom.tscn (a Node2D named "TaproomScene").
#
# On load this script:
#   1. Adds OrderManager to /root so tap handles + customers can find it
#   2. Tells GameManager the state is now TAPROOM
#   3. Hands seat/spawn/exit positions to CustomerSpawner
#   4. Calls spawner.on_taproom_opened() to start the customer flow
#   5. Boots the furniture manager for saved table/chair layouts
#
# HOW TO SET UP IN GODOT:
#   1. Open taproom.tscn. Select the root Node2D and attach this script.
#   2. Under "Seats" node, add Marker2D children in the "seat_marker" group
#      for each bar stool position.
#   3. Add a Marker2D named "SpawnPoint" (group: spawn_point) at the door.
#   4. Add a Marker2D named "ExitPoint" (group: exit_point) just outside door.
#   5. Add a CustomerSpawner node with customer_base.tscn assigned.
#   6. Add an OrderHUD CanvasLayer with taproom_hud.gd attached.

extends Node2D

# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	# ── 1. Add OrderManager to root (acts as a session-scoped singleton) ───────
	_boot_order_manager()

	# ── 2. Keep day/night cycle running ────────────────────────────────────────
	DayNightCycle.enabled = true

	# ── 3. Restore saved data (furniture, inventory, etc.) ────────────────────
	SaveSystem.load_scene_data()

	# ── 4. Set GameManager to TAPROOM state ────────────────────────────────────
	var gm := get_node_or_null("/root/GameManager")
	if gm:
		gm.current_state = gm.GameState.TAPROOM
		var tm := get_node_or_null("/root/TimeManager")
		if tm and tm.has_method("start_time"):
			tm.start_time()
		print("[TaproomScene] State → TAPROOM")

	# ── 4b. Auto-tap the beers declared in the player's tap-list social post ────
	# Runs before the spawner boots so the opening crowd sees the freshly tapped list.
	var ks := get_tree().get_first_node_in_group("keg_storage")
	if ks and ks.has_method("auto_tap_declared_list"):
		ks.auto_tap_declared_list()

	# ── 5. Register seats and start customer spawner ───────────────────────────
	_boot_customer_spawner()

	# ── 6. Boot furniture manager ──────────────────────────────────────────────
	var fm := get_node_or_null("TaproomFurnitureManager")
	if fm and fm.has_method("load_placed_furniture"):
		fm.load_placed_furniture()

func _exit_tree() -> void:
	# Clean up OrderManager when taproom scene unloads
	var om := get_node_or_null("/root/OrderManager")
	if om and om.has_method("clear_session"):
		om.clear_session()
	if om:
		om.queue_free()

	# Notify spawner that taproom is closing
	var spawner := get_node_or_null("CustomerSpawner")
	if spawner and spawner.has_method("on_taproom_closed"):
		spawner.on_taproom_closed()

# ── OrderManager boot ─────────────────────────────────────────────────────────

func _boot_order_manager() -> void:
	# Only add if not already present (prevents duplicates on scene reload)
	if get_node_or_null("/root/OrderManager") != null:
		return
	var om_script := load("res://scripts/taproom/order_manager.gd")
	if om_script == null:
		push_error("[TaproomScene] Could not load order_manager.gd!")
		return
	var om := Node.new()
	om.set_script(om_script)
	om.name = "OrderManager"
	get_tree().root.add_child(om)
	print("[TaproomScene] OrderManager added to /root")

# ── CustomerSpawner boot ──────────────────────────────────────────────────────

func _boot_customer_spawner() -> void:
	var spawner := get_node_or_null("CustomerSpawner")
	if spawner == null:
		push_warning("[TaproomScene] No CustomerSpawner node found.")
		return

	# Collect seat Marker2D nodes
	var seat_nodes := get_tree().get_nodes_in_group("seat_marker")
	if seat_nodes.is_empty():
		push_warning("[TaproomScene] No nodes in 'seat_marker' group — add Marker2D seats!")

	# Spawn and exit positions
	var spawn_nodes := get_tree().get_nodes_in_group("spawn_point")
	var exit_nodes  := get_tree().get_nodes_in_group("exit_point")
	var spawn_pos: Vector2 = Vector2(448, 505)
	if not spawn_nodes.is_empty():
		spawn_pos = spawn_nodes[0].global_position
	var exit_pos: Vector2 = Vector2(448, 560)
	if not exit_nodes.is_empty():
		exit_pos = exit_nodes[0].global_position

	if spawner.has_method("register_seats"):
		spawner.register_seats(seat_nodes, spawn_pos, exit_pos)

	if spawner.has_method("on_taproom_opened"):
		spawner.on_taproom_opened()
