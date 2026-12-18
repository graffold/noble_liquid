# freight_lift_node.gd — the Freight Lift at the cave mouth (Main Entrance
# Floor). A wide cage beside the mine lift: drive the forklift onto it and press
# E to send the pallet down to a Band 3 cold gallery or bring one up; on foot, E
# builds it / shows what's stored. See CaveFreight.
extends Area2D

func _cf():
	return get_node_or_null("/root/CaveFreight")

func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	z_index = 1
	body_entered.connect(_on_in)
	body_exited.connect(_on_out)
	var cf = _cf()
	if cf:
		cf.changed.connect(queue_redraw)

func _on_in(b: Node) -> void:
	var cf = _cf()
	if cf == null:
		return
	if b.name == "TravelForklift":
		cf.forklift_at_lift = true
	elif b is CharacterBody2D and b.is_in_group("player"):
		cf.player_at_lift = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Freight Lift" if cf.freight_lift_built else "Build the Freight Lift")

func _on_out(b: Node) -> void:
	var cf = _cf()
	if cf == null:
		return
	if b.name == "TravelForklift":
		cf.forklift_at_lift = false
	elif b is CharacterBody2D and b.is_in_group("player"):
		cf.player_at_lift = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var cf = _cf()
	if cf:
		cf.open_freight_menu()

func _draw() -> void:
	var cf = _cf()
	var built: bool = cf != null and cf.freight_lift_built
	var sz: Vector2 = Vector2(120, 120)
	var col: CollisionShape2D = get_child(0) if get_child_count() > 0 else null
	if col and col.shape is RectangleShape2D:
		sz = (col.shape as RectangleShape2D).size - Vector2(8, 8)
	var r := Rect2(-sz / 2.0, sz)
	if built:
		draw_rect(r, Color(0.22, 0.23, 0.25))                                     # steel deck
		for i in range(1, 6):
			var y := r.position.y + r.size.y * i / 6.0
			draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(0.3, 0.32, 0.34), 2.0)
		draw_rect(r, Color(0.78, 0.45, 0.58), false, 5.0)                           # manganese-steel cage
		for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			draw_circle(c, 6.0, Color(0.6, 0.35, 0.45))
		draw_string(ThemeDB.fallback_font, r.position + Vector2(6, -6), "FREIGHT LIFT (E)",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.65))
	else:
		draw_rect(r, Color(0.9, 0.8, 0.4, 0.5), false, 2.0)                          # marked-out site
		draw_string(ThemeDB.fallback_font, r.position + Vector2(6, -6), "Freight Lift site (E)",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.9, 0.8, 0.5))
