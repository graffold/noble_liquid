# yeast_vents_menu.gd — the "Yeast Vents" section both manifolds share
# (cave_entrance_manifold.gd in the cave, air_intake_manifold.gd in the Sour
# Warehouse). User 12-21: the vents no longer pick ONE cavern; every piped
# cavern blows at once and the cave's percent valves set the blend. So this is
# just On / Off plus a readout of what the valves are mixing right now.
class_name YeastVentsMenu
extends RefCounted

## Adds the section to `vbox`. `on_done` runs after On/Off (close + refresh).
static func add_section(vbox: VBoxContainer, on_done: Callable) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var al = tree.root.get_node_or_null("CaveAirline") if tree else null
	var cs = tree.root.get_node_or_null("CaveState") if tree else null

	var status := _label(status_text(al), 13, Color(0.7, 0.7, 0.8))
	vbox.add_child(status)

	var flows: Array = cs.piped_cavern_flows() if cs and cs.has_method("piped_cavern_flows") else []
	if flows.is_empty():
		vbox.add_child(_label("No cavern air reaches the yeast vents yet. Walk into a Wild Yeast Cavern to lay pipe back to the cave entrance (or build it by hand in the pipe builder).",
			11, Color(0.8, 0.7, 0.5)))
	else:
		var blend: Dictionary = cs.current_blend()
		var mix: Dictionary = blend.get("mix", {})
		vbox.add_child(_label("The valves are blending: %s" % YeastBlend.blend_text(mix), 12, Color(0.85, 0.9, 0.75)))
		if float(blend.get("strength", 1.0)) < 0.995:
			vbox.add_child(_label("Line strength: %d%% (a valve on the main line is turned down)" % int(round(float(blend.get("strength", 1.0)) * 100.0)),
				11, Color(0.7, 0.75, 0.8)))
		if not mix.is_empty():
			vbox.add_child(_label("Air temperature: %d°F (deeper caverns blow colder)" % roundi(float(blend.get("air_f", 56.0))), 11, Color(0.7, 0.85, 1.0)))
		vbox.add_child(_label("Change the mix with the valves in the cave (click a pipe in the cave).", 10, Color(0.6, 0.65, 0.7)))

	if al == null:
		return
	if al.is_active():
		_add_btn(vbox, "Turn Off Yeast Vents", func():
			al.deactivate()
			on_done.call())
	elif not flows.is_empty():
		_add_btn(vbox, "Turn On Yeast Vents (1 Battery)", func():
			var gm = tree.root.get_node_or_null("GameManager")
			if al.turn_on():
				if gm:
					gm.show_toast("Yeast vents on: %s." % al.active_blend_text(), 2.5)
			elif gm:
				gm.show_toast("Need a Battery to power the blower.", 2.5)
			on_done.call())

static func status_text(al) -> String:
	if al == null:
		return ""
	if al.is_active():
		return "Yeast vents blowing: %s\n(%.1f days of battery left)" % [al.active_blend_text(), al.days_left()]
	return "Yeast vents are off"

static func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func _add_btn(vbox: VBoxContainer, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(cb)
	vbox.add_child(b)
