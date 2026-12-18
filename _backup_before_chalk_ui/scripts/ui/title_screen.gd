# title_screen.gd — Attached to the TitleScreen scene root (Control node).
#
# Shows the game title with two buttons: "New Game" and "Load Game".
# "Load Game" is only enabled when at least one save slot exists.
# Both buttons open the save-slot picker, just in different modes.
extends Control

@onready var new_game_btn: Button = %NewGameButton
@onready var load_game_btn: Button = %LoadGameButton
@onready var slot_picker: Control = %SlotPicker

func _ready() -> void:
	# Turn off the day/night tint so the title screen stays bright
	DayNightCycle.enabled = false

	# Migrate any old single-file save into the new slot system
	SaveSystem.migrate_legacy_save()

	new_game_btn.pressed.connect(_on_new_game)
	load_game_btn.pressed.connect(_on_load_game)

	# Disable "Load Game" if no saves exist
	var has_saves = false
	for i in SaveSystem.MAX_SLOTS:
		if SaveSystem.slot_exists(i):
			has_saves = true
			break
	load_game_btn.disabled = not has_saves

	# Art test: jump straight into the 3D brewery prototype (gouache look, real 3D brewers).
	var preview_btn := Button.new()
	preview_btn.name = "Brewery3DButton"
	preview_btn.text = "3D Brewery (preview)"
	preview_btn.custom_minimum_size = Vector2(320, 44)
	preview_btn.add_theme_font_size_override("font_size", 20)
	load_game_btn.add_sibling(preview_btn)
	preview_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/brewery_3d.tscn"))

	# Hide the slot picker until a button is pressed
	slot_picker.visible = false

	# Grab focus on New Game so keyboard/controller works right away
	new_game_btn.call_deferred("grab_focus")

func _on_new_game() -> void:
	slot_picker.open("new")

func _on_load_game() -> void:
	slot_picker.open("load")
