# slot_picker.gd — Attached to the SlotPicker panel inside TitleScreen.
#
# Shows the save slots (SaveSystem.MAX_SLOTS; the last is "KO-test"). Depending on the mode ("new" or "load"):
#   NEW  — empty slots start a fresh game; occupied slots ask to overwrite.
#   LOAD — occupied slots load; empty slots are disabled.
#
# Each slot shows a preview: brewery name, day/year, and money — or "Empty Slot".
extends Control

const NewGameSetupScript = preload("res://scripts/core/new_game_setup.gd")

# ─── Node references (set via unique names in the scene) ───────────────────
@onready var slot_buttons: Array[Button] = [%Slot0, %Slot1, %Slot2, %Slot3, %Slot4]
@onready var back_btn: Button = %BackButton
@onready var confirm_popup: Control = %ConfirmPopup
@onready var confirm_label: Label = %ConfirmLabel
@onready var confirm_yes: Button = %ConfirmYes
@onready var confirm_no: Button = %ConfirmNo

var _test_btn: Button              # "Test Release": a bottle release day, no slot used
var _mode: String = "new"        # "new" or "load"
var _setup_tier: String = "detailed"  # Fast fallback uses "fast"; Detailed uses "detailed"
var _pending_slot: int = -1      # slot waiting for overwrite confirmation
var _return_focus: Control = null   # title button to highlight again when we close

# ─── Public: called by title_screen.gd ──────────────────────────────────────
func open(mode: String, setup_tier: String = "detailed") -> void:
	_mode = mode
	_setup_tier = setup_tier
	# Remember the title button that opened us — the highlight goes back there.
	_return_focus = get_viewport().gui_get_focus_owner()
	_refresh_slots()
	_wire_focus_loop()
	confirm_popup.visible = false
	visible = true
	# Focus the first usable slot
	for btn in slot_buttons:
		if not btn.disabled:
			btn.call_deferred("grab_focus")
			break

## The scene ships 5 slot buttons; SaveSystem can have more (Slot 6 = "KO-test").
## Clone the last button for any missing slots, right after it in the list.
func _ensure_slot_buttons() -> void:
	while slot_buttons.size() < SaveSystem.MAX_SLOTS:
		var last: Button = slot_buttons[slot_buttons.size() - 1]
		var b := last.duplicate() as Button
		b.unique_name_in_owner = false
		b.name = "Slot%d" % slot_buttons.size()
		b.text = "Slot %d  —  Empty" % (slot_buttons.size() + 1)
		last.add_sibling(b)
		slot_buttons.append(b)

func _add_test_button() -> void:
	_test_btn = Button.new()
	_test_btn.name = "TestRelease"
	_test_btn.text = "Test Release  —  try a bottle release (not saved)"
	_test_btn.custom_minimum_size = slot_buttons[0].custom_minimum_size
	_test_btn.pressed.connect(func(): NewGameSetupScript.launch_test_release(get_tree()))
	slot_buttons[slot_buttons.size() - 1].add_sibling(_test_btn)

# ─── Slot display ───────────────────────────────────────────────────────────
func _refresh_slots() -> void:
	for i in SaveSystem.MAX_SLOTS:
		var btn = slot_buttons[i]
		var info = SaveSystem.get_slot_info(i)

		# Disconnect old signals to avoid stacking
		if btn.pressed.is_connected(_on_slot_pressed):
			btn.pressed.disconnect(_on_slot_pressed)

		if info == null:
			# Empty slot
			btn.text = "Slot %d  —  Empty" % (i + 1)
			btn.disabled = (_mode == "load")   # can't load an empty slot
		else:
			# Occupied slot — show preview
			var name_str: String = info["brewery_name"]
			if str(info.get("save_label", "")) != "":
				name_str = "%s — %s" % [info["save_label"], name_str]
			var day_str: String = "Day %d, Year %d" % [info["day"], info["year"]]
			var money_str: String = "$%s" % _format_money(info["money"])
			btn.text = "Slot %d  —  %s  |  %s  |  %s" % [i + 1, name_str, day_str, money_str]
			btn.disabled = false

		btn.pressed.connect(_on_slot_pressed.bind(i))

func _format_money(amount: float) -> String:
	# Simple comma formatting: 12345.0 → "12,345"
	var whole = int(amount)
	var s = str(whole)
	var result = ""
	var count = 0
	for j in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			result = "," + result
		result = s[j] + result
		count += 1
	return result

# ─── Slot pressed ───────────────────────────────────────────────────────────
func _on_slot_pressed(slot: int) -> void:
	if _mode == "load":
		_start_game(slot, false)
		return

	# Mode is "new"
	if SaveSystem.slot_exists(slot):
		# Slot is occupied — ask to overwrite
		_pending_slot = slot
		var info = SaveSystem.get_slot_info(slot)
		var name_str = info["brewery_name"] if info else "???"
		confirm_label.text = "Slot %d has a save for %s.\nOverwrite and start a new game?" % [slot + 1, name_str]
		confirm_popup.visible = true
		# Safe default: "No" — one stray A on a controller must not wipe a save.
		# The D-pad stays on Yes / No while the question is up.
		for pair in [[confirm_yes, confirm_no], [confirm_no, confirm_yes]]:
			var c: Control = pair[0]
			var o: Control = pair[1]
			for side in ["focus_neighbor_left", "focus_neighbor_right", "focus_neighbor_top",
					"focus_neighbor_bottom", "focus_next", "focus_previous"]:
				c.set(side, c.get_path_to(o))
		confirm_no.call_deferred("grab_focus")
	else:
		# Empty slot — start fresh
		_start_game(slot, true)

# ─── Confirm overwrite popup ────────────────────────────────────────────────
func _ready() -> void:
	_ensure_slot_buttons()
	_add_test_button()
	back_btn.pressed.connect(_on_back)
	confirm_yes.pressed.connect(_on_confirm_yes)
	confirm_no.pressed.connect(_on_confirm_no)
	confirm_popup.visible = false

func _on_confirm_yes() -> void:
	confirm_popup.visible = false
	if _pending_slot >= 0:
		SaveSystem.delete_save(_pending_slot)
		_start_game(_pending_slot, true)
	_pending_slot = -1

func _on_confirm_no() -> void:
	confirm_popup.visible = false
	_pending_slot = -1

func _on_back() -> void:
	visible = false
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null


## Controller / keyboard: B (Esc) backs out — the overwrite question first,
## then the slot page itself.
func _input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed("ui_cancel"):
		return
	if confirm_popup.visible:
		_on_confirm_no()
		# put the highlight back on the slot that was asked about
		for btn in slot_buttons:
			if btn.is_visible_in_tree() and not btn.disabled:
				btn.grab_focus()
				break
	else:
		_on_back()
	get_viewport().set_input_as_handled()


## Keep the D-pad inside the slot page: Slot 1 … Slot N, Test Release, Back, wrapping — so
## it never wanders onto the title buttons behind it.
func _wire_focus_loop() -> void:
	var chain: Array = []
	for btn in slot_buttons:
		chain.append(btn)
	chain.append(_test_btn)
	chain.append(back_btn)
	for i in range(chain.size()):
		var c: Control = chain[i]
		var up: Control = chain[posmod(i - 1, chain.size())]
		var down: Control = chain[posmod(i + 1, chain.size())]
		c.focus_neighbor_top = c.get_path_to(up)
		c.focus_neighbor_bottom = c.get_path_to(down)
		c.focus_neighbor_left = c.get_path_to(c)
		c.focus_neighbor_right = c.get_path_to(c)
		c.focus_previous = c.get_path_to(up)
		c.focus_next = c.get_path_to(down)

# ─── Launch the game ────────────────────────────────────────────────────────
func _start_game(slot: int, is_new: bool) -> void:
	if is_new:
		# Fast (all slots full) and Detailed both land here after a slot is chosen.
		NewGameSetupScript.launch_new_game(get_tree(), slot, _setup_tier)
		return

	SaveSystem.active_slot = slot
	# Load existing data into managers before switching scenes
	SaveSystem.load_game()

	# Tell GameManager whether this is a fresh start so it knows
	# whether to run the new-game setup or just resume.
	GameManager.is_new_game = false
	GameManager.skip_setup_overlays = false
	GameManager.lines_start_broken = false

	# Switch to the main gameplay scene behind the pour loading screen
	# (12-08 Noble Liquid look: a pint fills as main.tscn loads, with a Brewer's Tip).
	preload("res://scripts/ui/nl_pour_loading.gd").go_to(get_tree(), "res://scenes/main.tscn")
