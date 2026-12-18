# silo_yard.gd
# Attach to an Area2D placed outside (where the silos stand). It draws one tank
# per silo in SiloManager — with a live fill level and a "<grain> — lbs/cap"
# label — and, on E, opens a menu to inspect silos and buy/build new ones.
#
# Silos are data-driven (SiloManager owns them), so the yard simply lays out a
# column per silo and rebuilds whenever the data changes. The fixed silo slots
# in outside.tscn are replaced by this single node.
extends Area2D

const PANEL_NAME := "SiloYardPanel"

const SPACING: float  = 120.0   # horizontal gap between silos
const SILO_W: float   = 70.0
const SILO_H: float   = 150.0

var _vis_root: Node2D

func _ready() -> void:
	# Proximity / interaction shape covering the silo row.
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(1000, 240)
	col.shape = shape
	col.position = Vector2(440, -40)
	add_child(col)

	_vis_root = Node2D.new()
	add_child(_vis_root)

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	input_event.connect(_on_input_event)

	var sm = get_node_or_null("/root/SiloManager")
	if sm and sm.has_signal("changed"):
		sm.changed.connect(_rebuild)
	_rebuild()

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Silo Yard")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func _on_input_event(_viewport, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

func interact_from_manager() -> void:
	_open_menu()

# ─── Visuals ─────────────────────────────────────────────────────────────────
func _rebuild() -> void:
	if _vis_root == null:
		return
	for c in _vis_root.get_children():
		c.queue_free()
	var sm = get_node_or_null("/root/SiloManager")
	if sm == null:
		return

	var i := 0
	for silo in sm.silos:
		var x := float(i) * SPACING
		var cap: float = sm.capacity_of(silo)
		var lbs := float(silo["lbs"])
		var gv := String(silo["grain_var"])
		var frac := 0.0
		if cap > 0.0:
			frac = clampf(lbs / cap, 0.0, 1.0)

		# Tank body
		var body := ColorRect.new()
		body.position = Vector2(x, -SILO_H)
		body.size = Vector2(SILO_W, SILO_H)
		body.color = Color(0.5, 0.5, 0.55)
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vis_root.add_child(body)

		# Fill level (golden grain when holding something, grey when empty)
		var fh := frac * (SILO_H - 10.0)
		var fill := ColorRect.new()
		fill.position = Vector2(x + 5.0, -fh - 5.0)
		fill.size = Vector2(SILO_W - 10.0, fh)
		fill.color = Color(0.72, 0.58, 0.3) if gv != "" else Color(0.3, 0.3, 0.32)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vis_root.add_child(fill)

		# Label under the silo
		var lbl := Label.new()
		lbl.position = Vector2(x - 18.0, 8.0)
		lbl.size = Vector2(SILO_W + 36.0, 60.0)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(0.85, 0.82, 0.7))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if gv == "":
			lbl.text = "%s\nEmpty\n0 / %d" % [sm.display_name_for(int(silo["id"])), int(cap)]
		else:
			lbl.text = "%s\n%s\n%d / %d lbs" % [
				sm.display_name_for(int(silo["id"])), SiloManager.grain_display(gv),
				int(round(lbs)), int(cap)]
		_vis_root.add_child(lbl)

		i += 1

	var hint := Label.new()
	hint.position = Vector2(-10.0, -SILO_H - 24.0)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.text = "[E] Silo Yard"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
	_vis_root.add_child(hint)

# ─── Menu ────────────────────────────────────────────────────────────────────
func _menu_open() -> bool:
	var ms = get_node_or_null("/root/MenuStack")
	if ms and ms.is_open():
		return true
	return get_tree().current_scene.find_child(PANEL_NAME, true, false) != null

func _open_menu() -> void:
	if _menu_open():
		return
	var sm = get_node_or_null("/root/SiloManager")
	if sm == null:
		return
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var overlay := CanvasLayer.new()
	overlay.name = PANEL_NAME
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.92)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	overlay.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.custom_minimum_size = Vector2(480, 0)
	panel.add_child(vbox)

	var close := func():
		overlay.queue_free()
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()

	var title := Label.new()
	title.text = "SILO YARD"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# ── Current silos ──
	var hdr := Label.new()
	hdr.text = "Your silos:"
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	vbox.add_child(hdr)

	if sm.silos.is_empty():
		var none := Label.new()
		none.text = "No silos yet — build one below."
		none.add_theme_color_override("font_color", Color(0.7, 0.6, 0.5))
		vbox.add_child(none)
	for silo in sm.silos:
		var gv := String(silo["grain_var"])
		var cap := int(sm.capacity_of(silo))
		var row := Label.new()
		if gv == "":
			row.text = "• %s — empty  (%d lbs capacity)" % [sm.display_name_for(int(silo["id"])), cap]
		else:
			row.text = "• %s — %s: %d / %d lbs" % [
				sm.display_name_for(int(silo["id"])), SiloManager.grain_display(gv),
				int(round(float(silo["lbs"]))), cap]
		row.add_theme_font_size_override("font_size", 13)
		vbox.add_child(row)

	vbox.add_child(HSeparator.new())

	# ── Build new silos ──
	var em = get_node_or_null("/root/EconomyManager")
	var bal := Label.new()
	bal.text = "Balance: $%.0f" % (em.money if em else 0.0)
	bal.add_theme_color_override("font_color", Color(0.5, 0.85, 0.5))
	vbox.add_child(bal)

	var build_hdr := Label.new()
	build_hdr.text = "Build a new silo:"
	build_hdr.add_theme_font_size_override("font_size", 13)
	build_hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.5))
	vbox.add_child(build_hdr)

	for size in SiloManager.SIZE_ORDER:
		var cap := int(SiloManager.CAPACITY[size])
		var cost := float(SiloManager.SIZE_COST[size])
		var btn := Button.new()
		btn.text = "%s — %s lbs  ($%.0f)" % [SiloManager.SIZE_NAME[size], _commas(cap), cost]
		btn.custom_minimum_size = Vector2(0, 38)
		btn.disabled = (em != null and not em.can_afford(cost))
		btn.pressed.connect(func():
			var id: int = sm.build_silo(size)
			if id > 0:
				GameManager.show_toast("Built a %s." % SiloManager.SIZE_NAME[size])
				close.call()
			else:
				GameManager.show_toast("Can't afford that silo.")
		)
		vbox.add_child(btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func(): close.call())
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(overlay)
	if ms:
		ms.focus_first_control(overlay)

## 50000 → "50,000"
static func _commas(n: int) -> String:
	var s := str(n)
	var out := ""
	var c := 0
	for j in range(s.length() - 1, -1, -1):
		if c > 0 and c % 3 == 0:
			out = "," + out
		out = s[j] + out
		c += 1
	return out
