# farm_watering.gd — Autoload singleton ("FarmWatering").
#
# The garden-hose watering loop, modelled on MessManager's cleaning but
# AREA-OF-EFFECT: stand near the farm and HOLD [Q] and the spray soaks EVERY
# plot within reach at once (vs. the cleaning hose's one mess at a time). Sweep
# along the row by walking. Watering is binary per day (FarmState.water), so a
# soaked plot is marked watered for the day; rain does it for free.
extends Node

## Radius (px) around the player the hose spray covers.
const SPRAY_RANGE: float = 150.0

var _prompt_layer: CanvasLayer = null
var _prompt_label: Label = null

func _ready() -> void:
	_build_prompt()

func _process(_delta: float) -> void:
	var plots := get_tree().get_nodes_in_group("farm_plots")
	if plots.is_empty():
		_hide_prompt()
		return
	var player := _find_player()
	if player == null:
		_hide_prompt()
		return
	# Q is also the forklift dismount key — don't water while driving.
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.has_method("is_in_forklift") and mover.is_in_forklift():
		_hide_prompt()
		return
	var fs = get_node_or_null("/root/FarmState")
	if fs == null:
		_hide_prompt()
		return

	# Plots in spray range that still need water today.
	var thirsty: Array = []
	var any_in_range := false
	for n in plots:
		if not is_instance_valid(n):
			continue
		if player.global_position.distance_to((n as Node2D).global_position) > SPRAY_RANGE:
			continue
		any_in_range = true
		var p: Dictionary = fs.get_plot(n.plot_index)
		if p.is_empty():
			continue
		var growing: bool = p.state == FarmPlot.PlotState.PLANTED or p.state == FarmPlot.PlotState.GROWING
		if growing and not p.watered_today:
			thirsty.append(n)

	if not any_in_range or thirsty.is_empty():
		_hide_prompt()
		return

	_show_prompt(thirsty.size())
	if Input.is_action_pressed("alt_action"):
		for n in thirsty:
			fs.water(n.plot_index)

# ─── Prompt UI ───────────────────────────────────────────────────────────────
func _build_prompt() -> void:
	_prompt_layer = CanvasLayer.new()
	_prompt_layer.layer = 60
	add_child(_prompt_layer)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 1.0;  panel.anchor_bottom = 1.0
	panel.offset_left = -160; panel.offset_right = 160
	panel.offset_top = -70;   panel.offset_bottom = -38
	_prompt_layer.add_child(panel)
	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 14)
	_prompt_label.add_theme_color_override("font_color", Color(0.7, 0.9, 1.0))
	panel.add_child(_prompt_label)
	_prompt_layer.visible = false

func _show_prompt(count: int) -> void:
	if _prompt_label == null:
		return
	_prompt_label.text = "Hold [Q / X] to water — %d plot%s in range" % [count, "" if count == 1 else "s"]
	_prompt_layer.visible = true

func _hide_prompt() -> void:
	if _prompt_layer:
		_prompt_layer.visible = false

# ─── Helpers ─────────────────────────────────────────────────────────────────
func _find_player() -> Node2D:
	var mover = get_node_or_null("/root/PlayerMover")
	if mover and mover.get("player") != null and is_instance_valid(mover.player):
		return mover.player as Node2D
	var p = get_tree().get_first_node_in_group("player")
	return p as Node2D if p is Node2D else null
