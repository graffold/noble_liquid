# cave_entrance_manifold.gd — the cave's end of the shared air line.
#
# Same shared CaveAirline (scripts/brewing/cave_airline.gd) as
# air_intake_manifold.gd in the Sour Warehouse — activating/deactivating
# from either end changes the same global state, they're just two doors onto
# one airline. Lists CaveState.piped_notes() (scripts/cave/cave_state.gd) —
# only caverns a player has actually piped back to the entrance qualify,
# not merely discovered ones.
extends Area2D

var _status: Label

func _ready() -> void:
	input_pickable = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	input_event.connect(_on_input_event)

	_status = Label.new()
	_status.position = Vector2(-70, -46)
	_status.custom_minimum_size = Vector2(140, 0)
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
			vim.register(self, self, "Cave Entrance Manifold")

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
		_status.text = "Cave Entrance Manifold"
		return
	var lines: Array = []
	if al.is_active():
		var display: String = String(al.active_note_key()).capitalize()
		if FlavorDatabase.has_note(al.active_note_key()):
			display = FlavorDatabase.get_note(al.active_note_key()).display
		lines.append("Air Line: %s (%.1f days left)" % [display, al.days_left()])
	else:
		lines.append("Cave Entrance Manifold — Exhaust OFF")
	if al.intake_days_left() > 0.0:
		lines.append("Ventilation: ON (%.1f days left)" % al.intake_days_left())
	var cs = get_node_or_null("/root/CaveState")
	if cs and cs.is_network_shorted():
		lines.append("WARNING: network shorted")
	_status.text = "\n".join(lines)

# ─── Menu ────────────────────────────────────────────────────────────────────
func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("CaveManifoldMenu", true, false) != null:
		return

	var layer := CanvasLayer.new()
	layer.name = "CaveManifoldMenu"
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
	title.text = "Cave Entrance Manifold"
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
	var piped: Array = cs.piped_notes() if cs else []
	if piped.is_empty():
		var note := Label.new()
		note.text = "No cavern is piped through yet — lay pipe on boards from a Wild Yeast Cavern back to this entrance."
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
		for entry in piped:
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

	# ─── Ventilation (fresh-air Intake role — separate battery/network from
	# the Exhaust line above; see CaveState.intake_is_live()) ────────────────
	var vent_title := Label.new()
	vent_title.text = "Ventilation"
	vent_title.add_theme_font_size_override("font_size", 15)
	vent_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(vent_title)

	var vent_status := Label.new()
	vent_status.text = _ventilation_status(al, cs)
	vent_status.add_theme_font_size_override("font_size", 11)
	vent_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	vent_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vent_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(vent_status)

	if al and al.intake_days_left() > 0.0:
		_add_btn(vbox, "Turn Off Ventilation", func():
			_close(layer)
			al.deactivate_intake()
			_refresh())
	else:
		_add_btn(vbox, "Activate Ventilation (1 Battery)", func():
			_close(layer)
			_activate_intake())

	_add_btn(vbox, "Build Pipes (3D View)", func():
		_close(layer)
		_open_pipe_builder())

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

func _ventilation_status(al, cs) -> String:
	if al == null:
		return ""
	if al.intake_days_left() > 0.0:
		if cs and not cs.intake_is_live():
			return "Ventilation ON but not reaching the Intake anchor — check the pipe run, or it's shorted with the Exhaust line."
		return "Suppresses gas along the Intake network (%.1f days of battery left)." % al.intake_days_left()
	return "Off — lay a separate pipe run to the Intake anchor, then activate."

func _open_pipe_builder() -> void:
	var scene := get_tree().current_scene
	if scene and scene.has_method("open_pipe_builder"):
		scene.call("open_pipe_builder")

func _activate_intake() -> void:
	var al = get_node_or_null("/root/CaveAirline")
	var gm = get_node_or_null("/root/GameManager")
	if al == null:
		return
	if al.activate_intake():
		if gm:
			gm.show_toast("Ventilation switched on.", 2.0)
	else:
		if gm:
			gm.show_toast("Need a Battery to power the intake blower.", 2.5)
	_refresh()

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
