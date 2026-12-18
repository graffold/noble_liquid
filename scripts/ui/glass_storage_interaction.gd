# glass_storage_interaction.gd
# Attach to an Area2D next to the Glass Storage cabinet.
# Click or press E while inside to open the Glass Storage menu.
extends Area2D

var _player_inside: bool = false
var menu_scene: PackedScene = preload("res://scenes/glass_storage_menu.tscn")

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Glass Storage")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

# E-key handled by VesselInteractionManager

func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:   # Use / Move / Close — the storage can be moved + rotated (user 11-09)
		fm.open_menu(self, "Glass Storage", Callable(self, "_open_menu"))
	else:
		_open_menu()

func _open_menu() -> void:
	if get_tree().current_scene.find_child("GlassStorageMenu", true, false) != null:
		return
	var menu = menu_scene.instantiate()
	get_tree().current_scene.add_child(menu)
