# taproom_sign.gd
# Attach to an Area2D node placed near the brewery exit.
# The sign has two states:
#   CLOSED — "Taproom Closed — We Are Brewing"
#   OPEN   — "Taproom Open"
#
# When the player walks into range and presses the interact key (E / F),
# the sign flips state and triggers a scene transition via GameManager.
#
# HOW TO SET UP IN GODOT:
#   1. Add an Area2D node near the brewery exit door. Name it "TaproomSign".
#   2. Attach this script to it.
#   3. Add a CollisionShape2D child (small rectangle) for the interact zone.
#   4. Add a Sprite2D or Label child named "SignLabel" for the visual.
#   5. Export sign_open_texture and sign_closed_texture in the Inspector,
#      or leave them null to use the label text only.

extends Area2D

## Whether the taproom is currently open.
var is_open: bool = false

## Set true on the bar-side sign (inside taproom).
## Bar-side signs can only CLOSE the taproom — no opening warning shown.
@export var bar_side: bool = false

## Optional textures for the two sign states.
@export var sign_open_texture: Texture2D   = null
@export var sign_closed_texture: Texture2D = null

## The node used to display the sign text / sprite. Can be a Label or Sprite2D.
@onready var sign_label: Node = get_node_or_null("SignLabel")

## Prompt shown above the sign when the player is nearby.
@onready var prompt_label: Label = get_node_or_null("PromptLabel")

var _player_nearby: bool = false

# ─── Text constants ──────────────────────────────────────────────────────────
const TEXT_CLOSED: String = "Taproom Closed\nWe Are Brewing"
const TEXT_OPEN:   String = "Taproom Open"
const PROMPT_TEXT: String = "Press [E] to flip sign"

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# Sync sign state with GameManager so both signs agree on open/closed
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		is_open = (gm.current_state == gm.GameState.TAPROOM)
		# Keep every sign showing the live state, whichever one was flipped.
		if gm.has_signal("taproom_mode_changed"):
			gm.taproom_mode_changed.connect(_on_taproom_mode_changed)
	_refresh_sign()
	if prompt_label:
		prompt_label.visible = false

func _input(event: InputEvent) -> void:
	if not _player_nearby:
		return
	if event.is_action_pressed("interact"):
		# Not while a menu is up (that A belongs to the menu), and claim the press
		# so a station in reach (the woodworking bench) doesn't open with it too.
		var ms = get_node_or_null("/root/MenuStack")
		if (ms and ms.is_open()) or get_tree().root.find_child("TaproomOpenWarning", false, false) != null:
			return
		get_viewport().set_input_as_handled()
		_flip_sign()

# ─── Sign logic ──────────────────────────────────────────────────────────────

## Method (not a lambda) so Godot drops the connection when this sign is freed.
func _on_taproom_mode_changed(open: bool) -> void:
	is_open = open
	_refresh_sign()

func _flip_sign() -> void:
	# Read the real state — the other sign may have flipped it since.
	var gm_now = get_node_or_null("/root/GameManager")
	if gm_now:
		is_open = (gm_now.current_state == gm_now.GameState.TAPROOM)
	if is_open:
		# Already open — closing goes straight back to brewery (no warning needed)
		is_open = false
		_refresh_sign()
		var gm_close = get_node_or_null("/root/GameManager")
		if gm_close:
			gm_close.leave_taproom()
	else:
		# Today's plan may keep the taproom shut (Double Brew day, no bartender).
		var dp = get_node_or_null("/root/DayPlan")
		if dp and dp.has_method("can_open_taproom"):
			var why: String = dp.can_open_taproom()
			if why != "":
				var gm_t = get_node_or_null("/root/GameManager")
				if gm_t:
					gm_t.show_toast(why, 4.0)
				return
		# Closed → Open (front-door AND bar signs): confirm first
		_show_open_warning()

func _confirm_open() -> void:
	is_open = true
	_refresh_sign()
	# Play the 3-second sign-flip transition, then enter the taproom scene.
	var transition := TaproomTransition.new()
	get_tree().root.add_child(transition)
	transition.play(func():
		var gm = get_node_or_null("/root/GameManager")
		if gm == null:
			push_warning("[TaproomSign] GameManager not found.")
			return
		gm.enter_taproom()
	)

# ─── Open-taproom confirmation warning ───────────────────────────────────────
# Matches the same style as the "Go to Bed" warnings in end_day_hud.gd.

func _show_open_warning() -> void:
	var warning_layer := CanvasLayer.new()
	warning_layer.name = "TaproomOpenWarning"
	warning_layer.layer = 110
	warning_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	# Dim background — blocks all clicks behind it
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	warning_layer.add_child(bg)

	# Card panel
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 260)
	panel.anchor_left   = 0.5
	panel.anchor_top    = 0.5
	panel.anchor_right  = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left   = -350
	panel.offset_top    = -130
	panel.offset_right  = 350
	panel.offset_bottom = 130
	warning_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "Open the Taproom?"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1.0, 0.80, 0.25))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Main message
	var msg := Label.new()
	msg.text = "Once the taproom is open, you will no longer be able\nto brew, farm, or craft for today."
	msg.add_theme_font_size_override("font_size", 14)
	msg.add_theme_color_override("font_color", Color(0.9, 0.85, 0.7))
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(msg)

	# Sub note
	var sub := Label.new()
	sub.text = "You can return to the brewery tomorrow."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.65, 0.80, 0.65))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	# Buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	var no_btn := Button.new()
	no_btn.name = "NotYet"
	no_btn.text = "Not Yet"
	no_btn.custom_minimum_size = Vector2(160, 44)
	no_btn.pressed.connect(func():
		warning_layer.queue_free()
	)
	btn_row.add_child(no_btn)

	var crowd_note := Label.new()   # filled in below; step 2 rewrites it
	# TESTING (user 12-14): pick tonight's crowd so the pace can be compared.
	var crowd_btns: Array = [no_btn]
	for c in [["slow", "🐢 Open: Slow"], ["mid", "🍺 Open: Mid"], ["packed", "🔥 Open: Packed"]]:
		var b := Button.new()
		b.name = "Open_" + str(c[0])
		b.text = str(c[1])
		b.custom_minimum_size = Vector2(150, 44)
		var crowd: String = c[0]
		b.pressed.connect(func():
			var dp = get_node_or_null("/root/DayPlan")
			if dp and "crowd_choice" in dp:
				dp.crowd_choice = crowd
			_show_length_step(warning_layer, title, msg, sub, btn_row, crowd_note, crowd)
		)
		btn_row.add_child(b)
		crowd_btns.append(b)

	crowd_note.text = "Testing — pick the crowd, then the length.  Slow = fewer guests · Mid = in between · Packed = full rushes + door line"
	crowd_note.add_theme_font_size_override("font_size", 11)
	crowd_note.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	crowd_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(crowd_note)

	# A real menu: pauses the brewery (the pad's A no longer also interacts behind
	# it) and PadUI gives the buttons the highlight — D-pad / stick left-right
	# picks, A confirms, B = Not Yet. Starts on the safe choice.
	warning_layer.ready.connect(func():
		var ms = warning_layer.get_node_or_null("/root/MenuStack")
		if ms: ms.push()
		no_btn.grab_focus())
	warning_layer.tree_exiting.connect(func():
		var ms = warning_layer.get_node_or_null("/root/MenuStack")
		if ms: ms.pop())
	for i in crowd_btns.size():
		var cb: Button = crowd_btns[i]
		if i > 0:
			cb.focus_neighbor_left = NodePath("../" + crowd_btns[i - 1].name)
		if i < crowd_btns.size() - 1:
			cb.focus_neighbor_right = NodePath("../" + crowd_btns[i + 1].name)

	# Attach to the scene tree root (not this node) so it covers the full screen
	get_tree().root.add_child(warning_layer)

## TESTING (user 12-14) step 2 of the open card: how long tonight's shift runs.
## Short 4 min / Mid 8 min / Long 10-15 min (longer the bigger the crowd). The
## crowd's pace is kept, so a longer night brings more guests and more rushes.
const LONG_MIN_BY_CROWD := { "slow": 10.0, "mid": 12.5, "packed": 15.0 }

func _show_length_step(warning_layer: CanvasLayer, title: Label, msg: Label, sub: Label,
		btn_row: HBoxContainer, note: Label, crowd: String) -> void:
	for c in btn_row.get_children():
		btn_row.remove_child(c)
		c.queue_free()
	title.text = "How long is tonight's shift?"
	msg.text = "Crowd: %s.  A longer night keeps the same pace —\nmore guests and more rushes." % crowd.capitalize()
	sub.text = "The clock runs to 11 PM over the shift you pick."
	var long_min: float = float(LONG_MIN_BY_CROWD.get(crowd, 15.0))
	note.text = "Testing: Short = 4 min · Mid = 8 min · Long = 10–15 min (Slow 10 · Mid 12.5 · Packed 15)"
	var back := Button.new()
	back.name = "NotYet"   # B / cancel lands here, same as step 1
	back.text = "◀ Back"
	back.custom_minimum_size = Vector2(130, 44)
	back.pressed.connect(func():
		warning_layer.name = "TaproomOpenWarning_closing"   # free the name for the new card
		warning_layer.queue_free()
		_show_open_warning()
	)
	btn_row.add_child(back)
	var btns: Array = [back]
	for opt in [["short", "⏱ Short (4 min)"], ["mid", "⏱ Mid (8 min)"], ["long", "⏱ Long (%s min)" % (str(int(long_min)) if long_min == floorf(long_min) else str(long_min))]]:
		var b := Button.new()
		b.name = "Len_" + str(opt[0])
		b.text = str(opt[1])
		b.custom_minimum_size = Vector2(150, 44)
		var pick: String = opt[0]
		b.pressed.connect(func():
			var dp = get_node_or_null("/root/DayPlan")
			if dp and "shift_choice" in dp:
				dp.shift_choice = pick
			warning_layer.queue_free()
			_confirm_open()
		)
		btn_row.add_child(b)
		btns.append(b)
	for i in btns.size():
		var cb: Button = btns[i]
		if i > 0:
			cb.focus_neighbor_left = NodePath("../" + btns[i - 1].name)
		if i < btns.size() - 1:
			cb.focus_neighbor_right = NodePath("../" + btns[i + 1].name)
	(btns[1] as Button).grab_focus.call_deferred()

## The bar-side sign hangs in the narrow gap left of the 12-tap back wall (user
## 11-09), so it's a small board: dark panel, wood frame, OPEN (green) / CLOSED (red).
const BOARD := Rect2(-18.0, -16.0, 36.0, 24.0)

func _draw() -> void:
	if not bar_side:
		return
	draw_line(Vector2(-10, BOARD.position.y), Vector2(-4, BOARD.position.y - 8.0), Color(0.75, 0.75, 0.78), 1.0)   # hanging chain
	draw_line(Vector2(10, BOARD.position.y), Vector2(4, BOARD.position.y - 8.0), Color(0.75, 0.75, 0.78), 1.0)
	draw_rect(BOARD.grow(2.0), Color(0.32, 0.20, 0.11))                      # wood frame
	draw_rect(BOARD, Color(0.07, 0.07, 0.08))
	var glow := Color(0.35, 0.95, 0.45) if is_open else Color(0.95, 0.32, 0.25)
	draw_rect(BOARD.grow(-2.0), Color(glow, 0.12))
	draw_rect(BOARD.grow(-2.0), Color(glow, 0.8), false, 1.0)

func _refresh_sign() -> void:
	if sign_label == null:
		return
	if bar_side:
		queue_redraw()
	if sign_label is Label:
		if bar_side:
			sign_label.text = "OPEN" if is_open else "CLOSED"
			sign_label.add_theme_color_override("font_color",
					Color(0.45, 1.0, 0.55) if is_open else Color(1.0, 0.42, 0.35))
		else:
			sign_label.text = TEXT_OPEN if is_open else TEXT_CLOSED
	elif sign_label is Sprite2D:
		var tex = sign_open_texture if is_open else sign_closed_texture
		if tex:
			sign_label.texture = tex

# ─── Proximity detection ─────────────────────────────────────────────────────

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = true
		if prompt_label:
			prompt_label.text  = PROMPT_TEXT
			prompt_label.visible = true

func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		_player_nearby = false
		if prompt_label:
			prompt_label.visible = false
