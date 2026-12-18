# farm_plot_node.gd
# Visual + interactive representation of ONE farm plot. Place 4 of these in
# outside.tscn under World/Farm, each with a distinct plot_index (0–3). It is a
# pure VIEW over the FarmState autoload: it draws the plot's current state and
# forwards the player's E / click action to a FarmPlotMenu. It never simulates.
#
# Interact: step onto the plot and press E (via VesselInteractionManager) or
# click it. Watering is handled separately by the FarmWatering autoload.
extends Area2D
class_name FarmPlotNode

@export var plot_index: int = 0
@export var plot_size: Vector2 = Vector2(100, 150)

var _label: Label

# Per-crop tint for the growing visual.
const CROP_COLORS := {
	FarmPlot.CropType.BARLEY:        Color(0.85, 0.72, 0.30),
	FarmPlot.CropType.WHEAT:         Color(0.90, 0.82, 0.45),
	FarmPlot.CropType.RYE:           Color(0.70, 0.62, 0.38),
	FarmPlot.CropType.OATS:          Color(0.82, 0.78, 0.55),
	FarmPlot.CropType.CORN:          Color(0.90, 0.78, 0.20),
	FarmPlot.CropType.WINTER_BARLEY: Color(0.75, 0.78, 0.62),
	FarmPlot.CropType.HOPS:          Color(0.35, 0.62, 0.28),
	FarmPlot.CropType.SUGAR_BEET:    Color(0.62, 0.20, 0.38),
}

func _ready() -> void:
	add_to_group("farm_plots")
	input_pickable = true

	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = plot_size
	cs.shape = rect
	add_child(cs)

	_label = Label.new()
	_label.position = Vector2(-plot_size.x * 0.5, plot_size.y * 0.5 + 4)
	_label.custom_minimum_size = Vector2(plot_size.x + 60, 0)
	_label.add_theme_font_size_override("font_size", 10)
	_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.8))
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	input_event.connect(_on_input_event)

	var fs = get_node_or_null("/root/FarmState")
	if fs and not fs.plots_changed.is_connected(_refresh):
		fs.plots_changed.connect(_refresh)
	_refresh()


# ─── Interaction ─────────────────────────────────────────────────────────────
func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("register"):
			vim.register(self, self, "Plot %d" % (plot_index + 1))

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim and vim.has_method("unregister"):
			vim.unregister(self)

func _on_input_event(_vp, event: InputEvent, _shape_idx) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_menu()

## Called by VesselInteractionManager when the player presses E in range.
func interact_from_manager() -> void:
	_open_menu()

func _open_menu() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	if scene.find_child("FarmPlotMenu", true, false) != null:
		return  # one open at a time
	var menu := FarmPlotMenu.new()
	menu.plot_index = plot_index
	scene.add_child(menu)


# ─── Rendering ───────────────────────────────────────────────────────────────
func _refresh() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs:
		_label.text = fs.status_text(plot_index)
	queue_redraw()

func _draw() -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		return
	var p: Dictionary = fs.get_plot(plot_index)
	if p.is_empty():
		return

	var half := plot_size * 0.5
	var soil_rect := Rect2(-half, plot_size)

	# Soil tone — darker when watered, grey when fallow.
	var soil := Color(0.28, 0.20, 0.10)
	match int(p.state):
		FarmPlot.PlotState.FALLOW: soil = Color(0.22, 0.20, 0.17)
		_:
			if p.watered_today:
				soil = Color(0.20, 0.13, 0.06)   # damp
	draw_rect(soil_rect, soil)

	# Trellis structure (posts + cross wires).
	if p.has_trellis:
		var post := Color(0.45, 0.36, 0.24)
		draw_rect(Rect2(Vector2(-half.x + 8, -half.y), Vector2(5, plot_size.y)), post)
		draw_rect(Rect2(Vector2(half.x - 13, -half.y), Vector2(5, plot_size.y)), post)
		for k in range(1, 4):
			var wy := -half.y + plot_size.y * (k / 4.0)
			draw_line(Vector2(-half.x + 10, wy), Vector2(half.x - 10, wy), Color(0.5, 0.5, 0.5, 0.5), 1.0)

	# Growing crop.
	if p.state == FarmPlot.PlotState.PLANTED or p.state == FarmPlot.PlotState.GROWING or p.state == FarmPlot.PlotState.HARVESTABLE:
		var crop := int(p.crop_type)
		var color: Color = CROP_COLORS.get(crop, Color(0.5, 0.7, 0.3))
		var ready: bool = p.state == FarmPlot.PlotState.HARVESTABLE
		var days_total: int = fs.days_remaining(plot_index) + int(p.days_growing)
		var frac: float = 1.0 if ready else clampf(float(p.days_growing) / maxf(1.0, float(days_total)), 0.05, 1.0)

		if crop == FarmPlot.CropType.HOPS:
			# Bines climb the trellis — height scales with growth.
			var h := plot_size.y * frac
			for bx in [-half.x + 12, -2.0, half.x - 16]:
				draw_line(Vector2(bx, half.y), Vector2(bx, half.y - h), color, 3.0)
			if ready:
				for cone_i in range(5):
					var cy := half.y - h + cone_i * (h / 5.0)
					draw_circle(Vector2(-2.0, cy), 4.0, color)
		else:
			# Ground crop — rows of clumps that grow taller.
			var clump_h := (plot_size.y * 0.45) * frac
			var cols := 4
			for c in range(cols):
				var cx := -half.x + plot_size.x * ((c + 0.5) / cols)
				draw_rect(Rect2(Vector2(cx - 6, half.y - clump_h), Vector2(12, clump_h)), color)

		if ready:
			draw_rect(soil_rect, Color(1.0, 0.9, 0.3, 0.9), false, 3.0)
