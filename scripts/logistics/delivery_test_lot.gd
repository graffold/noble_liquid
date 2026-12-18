# delivery_test_lot.gd — a driving-feel playground.
# Builds a big paved lot with walls and a jump ramp, spawns a DeliveryVan, and
# lets you hot-swap the whole fleet / load / upgrades to tune the feel.
#
#   W/S throttle · A/D steer
#   1-7  swap vehicle           L  cycle load (empty / balanced / heavy-lopsided)
#   U    cycle upgrade level     R  reset to start
# ─────────────────────────────────────────────────────────────────────────────
extends Node2D

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

var _van : DeliveryVan = null
var _load_mode : int = 0          # 0 empty, 1 balanced, 2 heavy lopsided
var _upgrade   : int = 0
var _vehicle_index : int = 0
var _start := Vector2(600, 900)

var _hud : Label = null


func _ready() -> void:
	_build_lot()
	_build_hud()
	_spawn_van()


# ── World ────────────────────────────────────────────────────────────────────

func _build_lot() -> void:
	var ground = ColorRect.new()
	ground.color = Color(0.22, 0.22, 0.25)
	ground.size = Vector2(1600, 1200)
	ground.position = Vector2.ZERO
	add_child(ground)

	# boundary walls
	_wall(Vector2(800, 10),  Vector2(1600, 20))    # top
	_wall(Vector2(800, 1190),Vector2(1600, 20))    # bottom
	_wall(Vector2(10, 600),  Vector2(20, 1200))    # left
	_wall(Vector2(1590, 600),Vector2(20, 1200))    # right
	# a couple of obstacles to smack into
	_wall(Vector2(1050, 450), Vector2(240, 40))
	_wall(Vector2(500, 300),  Vector2(40, 300))

	# jump ramp (drive up it fast to catch air)
	var ramp = ColorRect.new()
	ramp.color = Color(0.5, 0.42, 0.2)
	ramp.size = Vector2(120, 90)
	ramp.position = Vector2(900 - 60, 780 - 45)
	add_child(ramp)
	var rl = Label.new()
	rl.text = "RAMP"
	rl.position = Vector2(900 - 20, 780 - 8)
	add_child(rl)
	var area = Area2D.new()
	area.add_to_group("ramp")
	area.collision_mask = 1
	var acol = CollisionShape2D.new()
	var ashape = RectangleShape2D.new()
	ashape.size = Vector2(120, 40)
	acol.shape = ashape
	area.add_child(acol)
	area.position = Vector2(900, 800)
	add_child(area)
	area.body_entered.connect(_on_ramp_entered)


func _wall(pos: Vector2, size: Vector2) -> void:
	var body = StaticBody2D.new()
	body.position = pos
	var vis = ColorRect.new()
	vis.color = Color(0.4, 0.4, 0.45)
	vis.size = size
	vis.position = -size / 2.0
	body.add_child(vis)
	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _on_ramp_entered(b: Node) -> void:
	if b is DeliveryVan:
		b.launch(1.0)


# ── Van spawning / config ────────────────────────────────────────────────────

func _spawn_van() -> void:
	if _van and is_instance_valid(_van):
		_van.queue_free()
	var vt = VDB.at(_vehicle_index)
	var dv = DeliveryVehicle.new(vt.display_name)
	dv.power_level = _upgrade
	dv.steer_level = _upgrade
	dv.brake_level = _upgrade
	_apply_load(dv)

	_van = DeliveryVan.new()
	_van.vehicle = dv
	_van.position = _start
	_van.add_to_group("player")     # so the ramp area (mask 1) sees it
	add_child(_van)


func _apply_load(dv: DeliveryVehicle) -> void:
	dv.pallets.clear()
	match _load_mode:
		1:  # balanced: kegs in the four corners
			var b = DeliveryLoad.new()
			b.place("keg_half_full", 0, 0, 0); b.place("keg_half_full", 6, 0, 0)
			b.place("keg_half_full", 0, 3, 0); b.place("keg_half_full", 6, 3, 0)
			dv.add_pallet(b)
		2:  # heavy + lopsided: all weight front-left, stacked
			var l = DeliveryLoad.new()
			for layer in [0, 5]:
				l.place("keg_half_full", 0, 0, layer)
				l.place("keg_half_full", 2, 0, layer)
			dv.add_pallet(l)
			if dv.slots() >= 2:
				var l2 = DeliveryLoad.new()
				for layer in [0, 5]:
					l2.place("keg_half_full", 0, 0, layer)
				dv.add_pallet(l2)
		_:
			pass   # empty


# ── Input ────────────────────────────────────────────────────────────────────

func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	match e.keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
			_vehicle_index = clampi(e.keycode - KEY_1, 0, VDB.all_types().size() - 1)
			_spawn_van()
		KEY_L:
			_load_mode = (_load_mode + 1) % 3
			_spawn_van()
		KEY_U:
			_upgrade = (_upgrade + 1) % (VDB.MAX_UPGRADE + 1)
			_spawn_van()
		KEY_R:
			if _van:
				_van.position = _start
				_van.velocity = Vector2.ZERO
				_van.rotation = 0.0


# ── HUD ──────────────────────────────────────────────────────────────────────

func _build_hud() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 15)
	layer.add_child(_hud)


func _process(_delta: float) -> void:
	if _van == null or not is_instance_valid(_van) or _van.vehicle == null:
		return
	var v = _van.vehicle.spec()
	var load_names = ["EMPTY", "BALANCED", "HEAVY LOPSIDED"]
	var spd = _van.velocity.length()
	_hud.text = "%s   [%s %s]\nLoad: %s   Upgrade: L%d\nSpeed: %.0f\n%s\n\n[1-7] vehicle   [L] load   [U] upgrade   [R] reset\nW/S throttle  A/D steer  (fast onto RAMP to jump)" % [
		v.display_name, v.drivetrain, v.pallet_mount,
		load_names[_load_mode], _upgrade, spd,
		_van.vehicle.handling_summary()]
