# cip_pump_push_test.gd — headless: walking the CIP pump cart.
# Grab → cart rolls along in front of the player and slows them; park → stays put,
# speed restored; a hooked-up pump can't be grabbed.
# Run: godot --headless --path <project> --script scripts/tests/cip_pump_push_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

class FakePlayer extends Node2D:
	var speed_modifier: float = 1.0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var cs = root.get_node("CipSupplies")
	cs.active_cips.clear()
	var pm = root.get_node("PlayerMover")
	var player := FakePlayer.new()
	player.add_to_group("player")
	root.add_child(player)
	player.global_position = Vector2(100, 100)
	var cart = load("res://scripts/brewing/cip_pump_cart.gd").new()
	cart.name = "CipPump"
	root.add_child(cart)
	cart.global_position = Vector2(100, 130)
	await process_frame

	_check(cart.start_push(player) == "", "free pump can be grabbed")
	_check(cart.is_pushed(), "cart is being pushed")
	_check(is_equal_approx(player.speed_modifier, cart.PUSH_SPEED), "player slowed while pushing (%.2f)" % player.speed_modifier)

	# Walk right for a while.
	pm.last_facing = Vector2.RIGHT
	for i in range(60):
		player.global_position += Vector2(3, 0)
		await physics_frame
	var ahead: Vector2 = cart.global_position - player.global_position
	_check(ahead.x > 15.0, "cart rolls along IN FRONT of the player (dx %.1f)" % ahead.x)
	_check(cart.facing() > 0.0, "pump end leads the way (facing right)")
	_check(cart._roll > 1.0, "wheels turned (roll %.1f)" % cart._roll)

	var parked: Vector2 = cart.global_position
	cart.stop_push()
	_check(not cart.is_pushed(), "parked")
	_check(is_equal_approx(player.speed_modifier, 1.0), "player speed restored")
	for i in range(10):
		player.global_position += Vector2(3, 0)
		await physics_frame
	_check(cart.global_position.distance_to(parked) < 0.01, "parked cart stays put")
	var fm = root.get_node("FixtureMover")
	_check(fm._positions.has("CipPump"), "parked spot is saved")

	# Hooked to a tank → can't grab.
	cs.set_cip_status(3, "FV 3", "caustic_running", 0.0, 99999.0)
	_check(cart.start_push(player) != "", "hooked-up pump can't be grabbed")
	cs.active_cips.clear()
	fm._positions.erase("CipPump")

	print("RESULT: %s (%d fails)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)
