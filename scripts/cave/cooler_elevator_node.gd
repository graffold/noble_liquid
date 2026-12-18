# cooler_elevator_node.gd — the CAVE ELEVATOR in the brewery's cooler (user
# 12-02). Band 3 (the Flooded Galleries) is the only part of the cave under the
# farm, and it lies under all of it, so a shaft sunk anywhere in the cold box
# drops straight into it. Once you've dug into Band 3 from the cave and have the
# Manganese Steel, build it here; then drive the forklift onto it and press E
# to send the pallet on the forks down to a cold gallery, or bring one up — no
# drive over the bridge. The bridge + the Freight Lift still work (both routes).
# Placed by CaveFreight._build_elevator_node() in the cold box's NE corner.
extends Area2D

const SIZE := Vector2(150, 150)

func _cf():
	return get_node_or_null("/root/CaveFreight")

var _drawn_rot: float = 0.0

func _process(_d: float) -> void:
	if absf(-get_global_transform_with_canvas().get_rotation() - _drawn_rot) > 0.001:
		queue_redraw()

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 | 2 | 4
	z_index = 1
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = SIZE
	col.shape = sh
	add_child(col)
	body_entered.connect(_on_in)
	body_exited.connect(_on_out)
	var cf = _cf()
	if cf:
		cf.changed.connect(_reveal)
	_reveal()

## Hidden + inert until the player has found Band 3 (user 12-08: don't show the
## extra cold storage in the cooler before then — and don't tell them the secret).
func _reveal() -> void:
	var cf = _cf()
	var on: bool = cf != null and cf.has_method("elevator_revealed") and cf.elevator_revealed()
	visible = on
	set_deferred("monitoring", on)
	if not on and cf:
		cf.forklift_at_elevator = false
	queue_redraw()

func _on_in(b: Node) -> void:
	var cf = _cf()
	if cf == null or not visible:
		return
	if b == cf.get("_forklift"):
		cf.forklift_at_elevator = true
	elif b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Cave elevator" if cf.elevator_built else "Cave elevator site")

func _on_out(b: Node) -> void:
	var cf = _cf()
	if cf == null:
		return
	if b == cf.get("_forklift"):
		cf.forklift_at_elevator = false
	elif b is CharacterBody2D and b.is_in_group("player"):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var cf = _cf()
	if not visible:
		return
	if cf:
		cf.open_elevator_menu()

func _draw() -> void:
	# The square deck turns about its centre so the words read upright in the turned
	# taproom view (the walk-in stays turned while the taproom is open — user 12-08).
	_drawn_rot = -get_global_transform_with_canvas().get_rotation()
	if absf(_drawn_rot) > 0.001:
		draw_set_transform(Vector2.ZERO, _drawn_rot)
	var cf = _cf()
	var built: bool = cf != null and cf.elevator_built
	var r := Rect2(-SIZE / 2.0 + Vector2(4, 4), SIZE - Vector2(8, 8))
	var font := ThemeDB.fallback_font
	if built:
		draw_rect(r, Color(0.2, 0.21, 0.23))                                         # steel deck
		for i in range(1, 6):
			var y := r.position.y + r.size.y * i / 6.0
			draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(0.3, 0.32, 0.34), 2.0)
		draw_rect(r, Color(0.78, 0.45, 0.58), false, 5.0)                           # manganese-steel cage
		for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			draw_circle(c, 6.0, Color(0.6, 0.35, 0.45))
		draw_string(font, r.position + Vector2(4, -6), "CAVE ELEVATOR (E)", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.65))
		draw_string(font, r.position + Vector2(6, r.size.y - 8), "▼ Band 3", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.7, 0.8, 0.95))
	else:
		draw_rect(r, Color(0.9, 0.8, 0.4, 0.45), false, 2.0)                          # marked-out site
		draw_string(font, r.position + Vector2(4, -6), "Cave elevator site (E)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.9, 0.8, 0.5))
