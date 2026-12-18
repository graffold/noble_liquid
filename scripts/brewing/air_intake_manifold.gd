# air_intake_manifold.gd — the Sour Warehouse's end of the cave air line.
#
# Lets the player pick which PIPED Wild Yeast Cavern flavor (see
# CaveState.piped_notes(), scripts/cave/cave_state.gd — a cavern only
# qualifies once a player-laid pipe chain reaches it from the cave entrance,
# not merely discovering it) is currently being blown into the room, via the
# shared CaveAirline autoload (scripts/brewing/cave_airline.gd). One shared
# room-wide line, no per-vessel hose routing — this is one of two doors onto
# the same airline, the other being cave_entrance_manifold.gd at the cave end.
extends Area2D

var _status: Label

func _ready() -> void:
	input_pickable = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	input_event.connect(_on_input_event)

	_status = Label.new()
	_status.position = Vector2(-80, -150)   # above the blower + diffuser art
	_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_status.add_theme_constant_override("outline_size", 4)
	_status.custom_minimum_size = Vector2(160, 0)
	_status.add_theme_font_size_override("font_size", 10)
	_status.add_theme_color_override("font_color", Color(0.75, 0.85, 0.9))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)

	var al = get_node_or_null("/root/CaveAirline")
	if al and not al.changed.is_connected(_refresh):
		al.changed.connect(_refresh)
	_refresh()

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, "Air Intake Manifold")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

func _on_input_event(_vp, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

func interact_from_manager() -> void:
	_open_menu()

func _refresh() -> void:
	if _status == null:
		return
	var al = get_node_or_null("/root/CaveAirline")
	if al == null:
		_status.text = "Air Intake Manifold"
		return
	if al.is_active():
		var display: String = String(al.active_note_key()).capitalize()
		if FlavorDatabase.has_note(al.active_note_key()):
			display = FlavorDatabase.get_note(al.active_note_key()).display
		var word := ""
		var sea = get_node_or_null("/root/CaveSeasons")
		var tm = get_node_or_null("/root/TimeManager")
		if sea and tm:
			word = " · " + String(sea.activity_word(float(sea.note_activity(al.active_note_key(), tm.total_day_count())[0])))
		_status.text = "Air Line: %s%s\n(%.1f days of battery left)" % [display, word, al.days_left()]
	else:
		_status.text = "Air Intake Manifold — OFF"

# ─── Menu ────────────────────────────────────────────────────────────────────
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("AirManifoldMenu", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "AirManifoldMenu"
	layer.layer = 90
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left = -190; panel.offset_right = 190
	panel.offset_top = -180;  panel.offset_bottom = 180
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Air Intake Manifold"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var al = get_node_or_null("/root/CaveAirline")
	var status := Label.new()
	status.text = _menu_status(al)
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(status)

	var cs = get_node_or_null("/root/CaveState")
	var discovered: Array = cs.piped_notes() if cs else []
	if discovered.is_empty():
		var note := Label.new()
		note.text = "No cavern is piped to the entrance yet — lay pipe from a Wild Yeast Cavern back to the cave entrance first."
		note.add_theme_font_size_override("font_size", 11)
		note.add_theme_color_override("font_color", Color(0.8, 0.7, 0.5))
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(note)
	else:
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size = Vector2(0, 140)
		vbox.add_child(scroll)
		var list_vbox := VBoxContainer.new()
		list_vbox.add_theme_constant_override("separation", 4)
		scroll.add_child(list_vbox)
		for entry in discovered:
			var note_key: String = String(entry.get("note_key", ""))
			var tier: int = int(entry.get("tier", 1))
			var display: String = note_key.capitalize()
			if FlavorDatabase.has_note(note_key):
				display = FlavorDatabase.get_note(note_key).display
			var is_current: bool = al != null and al.is_active() and al.active_note_key() == note_key
			_add_btn(list_vbox, "%s%s  (Tier %d)" % ["✓ " if is_current else "", display, tier], func():
				_close(layer)
				_activate(note_key, tier))

	if al and al.is_active():
		_add_btn(vbox, "Turn Off Air Line", func():
			_close(layer)
			al.deactivate()
			_refresh())

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): _close(layer))
	vbox.add_child(close_btn)

	scene.add_child(layer)

func _menu_status(al) -> String:
	if al == null:
		return ""
	if al.is_active():
		var display: String = String(al.active_note_key()).capitalize()
		if FlavorDatabase.has_note(al.active_note_key()):
			display = FlavorDatabase.get_note(al.active_note_key()).display
		return "Currently blowing: %s (%.1f days of battery left)" % [display, al.days_left()]
	return "Air line is off"

func _activate(note_key: String, tier: int) -> void:
	var al = get_node_or_null("/root/CaveAirline")
	var gm = get_node_or_null("/root/GameManager")
	if al == null:
		return
	if al.activate(note_key, tier):
		if gm:
			gm.show_toast("Air line switched on.", 2.0)
	else:
		if gm:
			gm.show_toast("Need a Battery to power the blower.", 2.5)
	_refresh()

func _add_btn(vbox: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(cb)
	vbox.add_child(b)

func _close(layer: CanvasLayer) -> void:
	layer.queue_free()
