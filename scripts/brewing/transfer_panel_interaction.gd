# transfer_panel_interaction.gd
# Attach to an Area2D child of the Outside Transfer Panel. Lets the player
# press E to open the Use/Move/Close fixture menu. "Move" (via FixtureMover +
# VesselMoveManager wall_only) requires the panel to end up flush against an
# exterior wall — it punches through to the Sour Warehouse on the other side.
extends Area2D

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Outside Transfer Panel")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

## Called by VesselInteractionManager when this wins the E-key contest.
func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		fm.open_menu(self, "Outside Transfer Panel", Callable(self, "_show_info"))

func _show_info() -> void:
	var overlay := CanvasLayer.new()
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var toast := Label.new()
	toast.text = "Hose the boil kettle or whirlpool here to route the next\nknockout to the Sour Warehouse."
	toast.add_theme_font_size_override("font_size", 16)
	toast.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.anchor_left = 0.5
	toast.anchor_top = 0.4
	toast.offset_left = -220
	toast.offset_right = 220
	overlay.add_child(toast)
	get_tree().current_scene.add_child(overlay)
	await get_tree().create_timer(2.8).timeout
	if is_instance_valid(overlay):
		overlay.queue_free()
