# title_screen.gd — Attached to the TitleScreen scene root (Control node).
#
# The start page (Noble Liquid chalkboard look, 12-08):
#   • chalkboard in a wood frame with chalk bubbles drifting up
#   • a tap pouring a pint on loop (NLPourGlass) beside the title
#   • the menu as a row of beer taps — hover / focus a button and its tap pulls,
#     beer runs and its little glass fills (NLTapHandle)
#
# "Load Game" is only enabled when at least one save slot exists.
# Both buttons open the save-slot picker, just in different modes.
extends Control

# Chalkboard-look helpers, loaded by path so the page works even before the
# Godot editor has re-scanned the project.
const NLS = preload("res://scripts/ui/nl_style.gd")
const TapHandle = preload("res://scripts/ui/nl_tap_handle.gd")
const PourGlass = preload("res://scripts/ui/nl_pour_glass.gd")
const BubbleDivider = preload("res://scripts/ui/nl_bubble_divider.gd")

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
	preview_btn.text = "3D Brewery"
	preview_btn.custom_minimum_size = Vector2(320, 44)
	preview_btn.add_theme_font_size_override("font_size", 20)
	load_game_btn.add_sibling(preview_btn)
	preview_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/brewery_3d.tscn"))

	_dress_chalkboard([new_game_btn, load_game_btn, preview_btn])

	# Hide the slot picker until a button is pressed
	slot_picker.visible = false

	# Grab focus on New Game so keyboard/controller works right away
	new_game_btn.call_deferred("grab_focus")

func _on_new_game() -> void:
	slot_picker.open("new")

func _on_load_game() -> void:
	slot_picker.open("load")


# ─── Chalkboard look ─────────────────────────────────────────────────────────
## Handle colors for the taps, left to right.
const TAP_COLORS := [Color("F2CF7E"), Color("F5B5A8"), Color("A9D0E0")]

func _dress_chalkboard(menu_buttons: Array) -> void:
	var bg := get_node_or_null("Background") as ColorRect
	if bg:
		NLS.dress_backdrop(bg)

	var center := get_node_or_null("CenterContainer") as Control
	var vbox := get_node_or_null("CenterContainer/VBox") as VBoxContainer
	if center == null or vbox == null:
		return
	vbox.add_theme_constant_override("separation", 10)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var logo := vbox.get_node_or_null("Logo") as TextureRect
	if logo:
		logo.custom_minimum_size = Vector2(72, 72)

	var title := vbox.get_node_or_null("Title") as Label
	if title:
		title.text = "Noble Liquid"
		NLS.chalk_label(title, NLS.title_font(), 92)

	var sub := vbox.get_node_or_null("Subtitle") as Label
	if sub:
		sub.text = "a cozy brewing sandbox"
		NLS.chalk_label(sub, NLS.hand_font(), 34, NLS.PEACH)
		var divider = BubbleDivider.new()
		vbox.add_child(divider)
		vbox.move_child(divider, sub.get_index() + 1)

	var spacer := vbox.get_node_or_null("Spacer") as Control
	if spacer:
		spacer.custom_minimum_size = Vector2(0, 4)

	var ver := vbox.get_node_or_null("VersionLabel") as Label
	if ver:
		ver.text = "by Tipsy Waffles Games"
		NLS.chalk_label(ver, NLS.note_font(), 24, NLS.CHALK_SOFT)

	# The menu: one tap per button, in a row where New Game used to sit.
	var row := HBoxContainer.new()
	row.name = "TapRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	var row_index := new_game_btn.get_index()
	vbox.add_child(row)
	vbox.move_child(row, row_index)
	for i in menu_buttons.size():
		_add_tap(menu_buttons[i], row, TAP_COLORS[i % TAP_COLORS.size()])

	# The looping pour sits to the left of everything.
	var hbox := HBoxContainer.new()
	hbox.name = "PourRow"
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 56)
	center.add_child(hbox)
	vbox.reparent(hbox, false)
	var pour = PourGlass.new()
	hbox.add_child(pour)
	hbox.move_child(pour, 0)


func _add_tap(b: Button, row: HBoxContainer, col: Color) -> void:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 6)
	row.add_child(stack)
	var tap = TapHandle.new()
	tap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(tap)
	b.reparent(stack, false)
	b.custom_minimum_size = Vector2(170, 48)
	b.add_theme_font_override("font", NLS.hand_font())
	b.add_theme_font_size_override("font_size", 24)
	tap.setup(b, col)
