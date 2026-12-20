# cellar_slot.gd — an EMPTY tank-farm slot. Walk up + E to buy an FV or a BBT into
# it; that spawns a real (ceiling-mounted) tank and fixes the slot's type. Registers
# with VesselInteractionManager for the E-key like every other interactable.
extends Area2D
class_name CellarSlotBuy

var slot_module: Vector2i = Vector2i.ZERO
var slot_index: int = 0
var _cellar: Node = null

func setup(m: Vector2i, i: int, cellar: Node) -> void:
	slot_module = m
	slot_index = i
	_cellar = cellar

func _ready() -> void:
	var col := CollisionShape2D.new()
	var cs := CircleShape2D.new()
	cs.radius = 74.0
	col.shape = cs
	add_child(col)
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)

func _on_enter(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim := get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Empty tank slot — buy FV / BBT")

func _on_exit(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim := get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

## Called by VesselInteractionManager when this wins the E-key contest.
func interact_from_manager() -> void:
	var layer := CanvasLayer.new()
	layer.name = "SlotBuyMenu"
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.offset_left = -170.0
	panel.offset_top = -150.0
	panel.offset_right = 170.0
	panel.offset_bottom = 150.0
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Empty Tank Slot — buy a tank"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	vb.add_child(title)
	for spec in [["fv", "Fermentor (FV)"], ["bbt", "Bright Tank (BBT)"]]:
		var hdr := Label.new()
		hdr.text = String(spec[1])
		hdr.add_theme_font_size_override("font_size", 12)
		hdr.add_theme_color_override("font_color", Color(0.75, 0.8, 0.86))
		vb.add_child(hdr)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		for size in CellarSlots.SIZES:
			var b := Button.new()
			b.text = "%d BBL" % int(size)
			var tank_bbl := int(size)
			if not TankFarm.available(self) or (TankFarm.is_outdoor_or_roof_tank(tank_bbl) and not TankFarm.tank_unlocked(self, tank_bbl)):
				b.disabled = true
				var why := TankFarm.tank_lock_reason(self, tank_bbl)
				if why == "":
					why = TankFarm.lock_reason(self)
				b.tooltip_text = why
			else:
				b.pressed.connect(_buy.bind(String(spec[0]), tank_bbl, layer))
			row.add_child(b)
		vb.add_child(row)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(layer.queue_free)
	vb.add_child(cancel)
	layer.add_child(panel)
	get_tree().current_scene.add_child(layer)

func _buy(t: String, size: int, layer: CanvasLayer) -> void:
	if not TankFarm.available(self) or (TankFarm.is_outdoor_or_roof_tank(size) and not TankFarm.tank_unlocked(self, size)):
		return
	CellarSlots.buy(slot_module, slot_index, t, size)
	if is_instance_valid(layer):
		layer.queue_free()
	var vim := get_node_or_null("/root/VesselInteractionManager")
	if vim:
		vim.unregister(self)
	if _cellar != null and _cellar.has_method("rebuild"):
		_cellar.rebuild()
