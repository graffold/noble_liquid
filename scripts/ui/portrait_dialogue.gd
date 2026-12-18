extends CanvasLayer
## PortraitDialogue — autoload. Register as "PortraitDialogue".
##
## A reusable, code-built dialogue bar with a faceted portrait bust on the left,
## the speaker's name, and one or more lines of body text advanced with [E] /
## Enter / Space. Cancel with Esc. Pauses the game via MenuStack while open, so
## the player can't walk around mid-conversation (same pattern as every menu).
##
## Usage from anywhere:
##     PortraitDialogue.say("taproom_ron", ["Welcome!", "Grab a pint."], "Taproom Ron")
##     PortraitDialogue.say_line("player", "Time to brew.", "", "beard")   # MC, bearded variant
##     await PortraitDialogue.finished                                     # optional
##
## Works with ZERO art: when res://art/portraits/<slug>.png is missing it draws a
## placeholder bust (accent-tinted panel + the speaker's initials). Drop the PNGs
## in later and portraits appear automatically — no code change.

signal line_shown(slug: String, index: int)
signal finished()
## Emitted when the player picks a branch on a choice dialogue (id of the choice).
signal choice_made(choice_id: String)

const PANEL_HEIGHT: int = 200
const PORTRAIT_SIZE: int = 168

var _root: Control
var _panel: PanelContainer
var _portrait_tex: TextureRect
var _portrait_ph: Panel          # placeholder bust shown when no texture
var _initials_lbl: Label
var _name_lbl: Label
var _body_lbl: RichTextLabel
var _hint_lbl: Label

var _lines: Array = []
var _index: int = 0
var _slug: String = ""
var _open: bool = false
## Optional branch buttons shown on the LAST line: [{text, id}]. Empty = plain.
var _choices: Array = []
var _choice_box: HBoxContainer
var _choice_made: bool = false
## Frame the box opened on — so the same [E] press that opened it can't also
## advance it in the same frame.
var _open_frame: int = -1


func _ready() -> void:
	# Keep processing input while MenuStack pauses the tree.
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	_build_ui()
	_root.visible = false


# ── Public API ───────────────────────────────────────────────────────────────

## Show one or more lines from a character. `character` is a slug (or a display
## name — it gets slugified). `display_name` overrides the shown name; if empty
## it's prettified from the slug. `variant` selects a portrait variant PNG.
func say(character: String, lines, display_name: String = "", variant: String = "", choices: Array = []) -> void:
	var slug: String = PortraitLibrary.slugify(character)
	_slug = slug
	_lines = _as_lines(lines)
	if _lines.is_empty():
		return
	_index = 0
	_choices = choices

	var shown_name: String = display_name if display_name != "" else PortraitLibrary.prettify(slug)
	_name_lbl.text = shown_name
	var accent: Color = PortraitLibrary.accent(slug)
	_name_lbl.add_theme_color_override("font_color", accent)
	_apply_portrait(slug, variant, accent, shown_name)

	if not _open:
		_open = true
		_root.visible = true
		_open_frame = Engine.get_process_frames()
		MenuStack.push()
	_render_current()


func say_line(character: String, line: String, display_name: String = "", variant: String = "") -> void:
	say(character, [line], display_name, variant)


## Like say(), but the final line presents branch buttons instead of "[E] Close".
## `choices` = [{"text": "...", "id": "..."}]. Emits choice_made(id) then closes.
## Not cancellable — the player must pick. Buttons are clickable and keys 1/2 work.
func say_with_choices(character: String, lines, display_name: String, choices: Array, variant: String = "") -> void:
	_choice_made = false
	say(character, lines, display_name, variant, choices)


func is_open() -> bool:
	return _open


# ── Input / advance ──────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	# Ignore the very frame we opened on (the opening [E] is not an advance).
	if Engine.get_process_frames() == _open_frame:
		return
	# On the final line of a choice dialogue, the player must pick a branch — [E]
	# and Esc are swallowed; number keys 1..N select.
	if _choices_active():
		if event is InputEventKey and event.pressed:
			var n: int = event.keycode - KEY_1
			if n >= 0 and n < _choices.size():
				_pick(n)
				get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		_advance()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


## True while branch buttons are on screen and awaiting a pick.
func _choices_active() -> bool:
	return _open and not _choice_made and not _choices.is_empty() \
		and _index >= _lines.size() - 1


func _advance() -> void:
	if _choices_active():
		return   # must pick a branch
	_index += 1
	if _index >= _lines.size():
		_close()
	else:
		_render_current()


func _render_current() -> void:
	_body_lbl.text = str(_lines[_index])
	var last: bool = _index >= _lines.size() - 1
	if last and not _choices.is_empty():
		_hint_lbl.visible = false
		_show_choices()
	else:
		_hint_lbl.visible = true
		_hint_lbl.text = "[E] Close" if last else "[E] Next"
		_clear_choices()
	line_shown.emit(_slug, _index)


func _show_choices() -> void:
	_clear_choices()
	for i in _choices.size():
		var c: Dictionary = _choices[i]
		var b := Button.new()
		b.text = "%d.  %s" % [i + 1, str(c.get("text", "…"))]
		b.add_theme_font_size_override("font_size", 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var idx: int = i
		b.pressed.connect(func(): _pick(idx))
		_choice_box.add_child(b)
	_choice_box.visible = true
	# On a pad, select the first choice so D-pad picks and A confirms (keyboard
	# players keep the 1/2 keys and E stays swallowed).
	var pad_ui = get_node_or_null("/root/PadUI")
	if pad_ui and pad_ui.using_pad and _choice_box.get_child_count() > 0:
		(_choice_box.get_child(0) as Button).call_deferred("grab_focus")


func _clear_choices() -> void:
	if _choice_box == null:
		return
	for ch in _choice_box.get_children():
		ch.queue_free()
	_choice_box.visible = false


func _pick(i: int) -> void:
	if _choice_made or i < 0 or i >= _choices.size():
		return
	_choice_made = true
	var id: String = str((_choices[i] as Dictionary).get("id", str(i)))
	_clear_choices()
	choice_made.emit(id)
	_close()


func _close() -> void:
	if not _open:
		return
	# A choice dialogue closed without a pick (shouldn't normally happen) still
	# resolves its awaiters so nothing hangs.
	if not _choices.is_empty() and not _choice_made:
		_choice_made = true
		choice_made.emit("")
	_open = false
	_choices = []
	_clear_choices()
	_root.visible = false
	MenuStack.pop()
	finished.emit()


# ── Portrait resolution ──────────────────────────────────────────────────────

func _apply_portrait(slug: String, variant: String, accent: Color, display_name: String) -> void:
	var tex: Texture2D = PortraitLibrary.get_texture(slug, variant)
	if tex != null:
		_portrait_tex.texture = tex
		_portrait_tex.visible = true
		_portrait_ph.visible = false
	else:
		# Placeholder bust: accent-tinted faceted panel + initials.
		_portrait_tex.visible = false
		_portrait_ph.visible = true
		var sb := _portrait_ph.get_theme_stylebox("panel") as StyleBoxFlat
		if sb:
			sb.bg_color = accent.darkened(0.35)
			sb.border_color = accent
		_initials_lbl.text = PortraitLibrary.initials(display_name)


# ── UI construction (all in code — no .tscn dependency) ──────────────────────

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.offset_top = -PANEL_HEIGHT - 24
	_panel.offset_bottom = -24
	_panel.offset_left = 32
	_panel.offset_right = -32
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.12, 0.09, 0.94)
	panel_sb.border_color = Color(0.42, 0.56, 0.24)   # brewer green
	panel_sb.set_border_width_all(3)
	panel_sb.set_corner_radius_all(10)
	panel_sb.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", panel_sb)
	_root.add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	_panel.add_child(row)

	# Portrait: real texture (hidden until art exists) stacked over a placeholder.
	var pframe := Control.new()
	pframe.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	row.add_child(pframe)

	_portrait_ph = Panel.new()
	_portrait_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	var ph_sb := StyleBoxFlat.new()
	ph_sb.bg_color = Color(0.30, 0.40, 0.20)
	ph_sb.border_color = Color(0.55, 0.70, 0.35)
	ph_sb.set_border_width_all(3)
	ph_sb.set_corner_radius_all(8)
	_portrait_ph.add_theme_stylebox_override("panel", ph_sb)
	pframe.add_child(_portrait_ph)

	_initials_lbl = Label.new()
	_initials_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_initials_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_initials_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_initials_lbl.add_theme_font_size_override("font_size", 56)
	_initials_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_portrait_ph.add_child(_initials_lbl)

	_portrait_tex = TextureRect.new()
	_portrait_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_tex.visible = false
	pframe.add_child(_portrait_tex)

	# Right column: name, body, advance hint.
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	row.add_child(col)

	_name_lbl = Label.new()
	_name_lbl.add_theme_font_size_override("font_size", 24)
	col.add_child(_name_lbl)

	_body_lbl = RichTextLabel.new()
	_body_lbl.fit_content = true
	_body_lbl.scroll_active = false
	_body_lbl.bbcode_enabled = true
	_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_lbl.add_theme_font_size_override("normal_font_size", 18)
	col.add_child(_body_lbl)

	_hint_lbl = Label.new()
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint_lbl.add_theme_font_size_override("font_size", 13)
	_hint_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_hint_lbl.text = "[E] Next"
	col.add_child(_hint_lbl)

	# Branch buttons for choice dialogues (hidden until a choice line is shown).
	_choice_box = HBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", 12)
	_choice_box.visible = false
	col.add_child(_choice_box)


# ── helpers ──────────────────────────────────────────────────────────────────

## Normalize the `lines` arg (String or Array) into an Array of non-empty Strings.
func _as_lines(lines) -> Array:
	var out: Array = []
	if lines is String:
		if (lines as String).strip_edges() != "":
			out.append(lines)
	elif lines is Array:
		for l in lines:
			if str(l).strip_edges() != "":
				out.append(str(l))
	return out
