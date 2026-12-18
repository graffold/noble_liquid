extends SceneTree
# Headless check of the arcade AIR physics (DeliveryVan3D._air_control / _grade_landing):
#   godot --headless -s res://tools/test_air_tricks.gd
# Drops a moving car in from above (off a jump) and holds stick inputs in the air, then
# prints the graded landing + spins. Expected: hands-off = CLEAN; left released after
# ~1 turn = CLEAN 360 SPIN; a quarter turn = SKETCHY; half a turn (backwards) = CRASH.

var _van : DeliveryVan3D
var _got := false
func _on_land(_r, _t) -> void:
	_got = true

func _initialize() -> void:
	_run()

func _floor() -> void:
	var sb := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2000, 1, 2000)
	col.shape = box
	sb.add_child(col)
	sb.position = Vector3(0, -0.5, 0)
	get_root().add_child(sb)

func _release_all() -> void:
	for a in ["move_left", "move_right", "handbrake", "gas"]:
		Input.action_release(a)

func _jump(label: String, actions: Array, hold_until_turn: float, car: String = "Gale Force-AWD") -> void:
	if _van:
		_van.queue_free()
		await physics_frame
	_van = DeliveryVan3D.new()
	_van.vehicle = DeliveryVehicle.new(car)
	_van.position = Vector3(0, 0.6, 0)
	get_root().add_child(_van)
	for i in 30:
		await physics_frame
	_van.velocity = Vector3(0, 0, -30)   # facing -Z, 30 m/s (~67 mph)
	_van.global_position.y += 5.0     # off the edge of a jump: well clear of the ground rays
	_van.velocity.y = 9.0
	for a in actions:
		Input.action_press(a, 1.0)
	var t := 0.0
	var peak_air := 0.0
	_got = false
	_van.air_landing.connect(_on_land)
	while t < 4.0 and not _got:
		await physics_frame
		t += 1.0 / 60.0
		peak_air = maxf(peak_air, _van._air_time)
		var turned : float = absf(_van._air_spin_sum)
		if hold_until_turn > 0.0 and turned >= hold_until_turn:
			_release_all()
	_release_all()
	var spd : float = Vector3(_van.velocity.x, 0, _van.velocity.z).length()
	print("[AIR] %-28s air %.2fs | %-7s %s | speed after %.1f m/s | boost %.2f" % [
		label, peak_air, _van.last_air_result if _got else "(no landing)",
		str(_van.last_air_tricks), spd, _van.boost])

func _run() -> void:
	_floor()
	await physics_frame
	await _jump("hands off", [], 0.0)
	await _jump("360 spin (left)", ["move_left"], TAU * 0.95)
	await _jump("half spin -> backwards", ["move_left"], PI * 0.85)
	await _jump("sideways landing", ["move_left"], PI * 0.12)
	await _jump("loaded Sky-Wagon 360", ["move_left"], TAU * 0.95, "Sky-Wagon")
	print("[AIR] DONE")
	quit()
