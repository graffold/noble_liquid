# brewers_desk_interaction.gd
# Attach to an Area2D for each seat at the Brewer's Desk.
# The desk has TWO seats:
#   - "computer"  — opens the Computer Menu (recipes, inventory, calendar, …)
#   - "radio"     — plays a quick toast for now (placeholder)
#
# Interact by clicking the area OR stepping into it and pressing E.
extends Area2D

@export_enum("computer", "radio") var seat_type: String = "computer"

var _player_inside: bool = false
var computer_scene: PackedScene = preload("res://scenes/computer_menu.tscn")

func _ready() -> void:
	input_event.connect(_on_input_event)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	# Only react to the player (CharacterBody2D), NOT the desk body or walls.
	if body is CharacterBody2D:
		_player_inside = true
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			var label = "Computer" if seat_type == "computer" else "Radio"
			vim.register(self, self, label)

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		_player_inside = false
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_activate()

# E-key handled by VesselInteractionManager

func interact_from_manager() -> void:
	var fm = get_node_or_null("/root/FixtureMover")
	if fm:
		var label := "Computer" if seat_type == "computer" else "Radio"
		fm.open_menu(self, label, Callable(self, "_activate"))
	else:
		_activate()

func _activate() -> void:
	match seat_type:
		"computer":
			_open_computer()
		"radio":
			_toggle_radio()

func _open_computer() -> void:
	if get_tree().current_scene.find_child("ComputerMenu", true, false) != null:
		return  # already open
	var menu = computer_scene.instantiate()
	get_tree().current_scene.add_child(menu)

func _toggle_radio() -> void:
	var toast := Label.new()
	toast.text = "🎵 Radio: currently playing 'Mashing In' theme (placeholder)"
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
	toast.position = Vector2(80, 80)
	get_tree().current_scene.add_child(toast)
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(toast): toast.queue_free()
