# drain_hose_part.gd — Drain Hose (end-of-line, connects to trench drain)
# 1 port (inlet). NO open/close of its own (user 12-08): whatever comes
# through the valve in front of it goes down the drain.
# When placed, auto-finds the nearest TrenchDrain node within 20 feet (187px).
# Draws a skinny rubber hose from the inlet to the trench drain location.
#
# If no trench drain is within range, shows a red warning.
#
# Scale: player is 6ft = 56px → 1 foot ≈ 9.33px → 20ft ≈ 187px.
extends ConnectablePart
class_name DrainHosePart

const MAX_DRAIN_DISTANCE_PX: float = 187.0  # 20 feet in pixels
const HOSE_WIDTH: float = 2.0               # Skinny rubber hose

## Where the trench drain is (local coords, calculated on ready)
var _drain_target_local: Vector2 = Vector2.ZERO
var _drain_found: bool = false
var _drain_distance_ft: float = 0.0

func _ready() -> void:
	part_key = "drain_hose"
	super._ready()
	# Always open — the valve in front of it decides (user 12-08)
	is_open = true
	call_deferred("_find_nearest_drain")

func _raw_port_positions() -> Array:
	return [
		Vector2(0, -12),  # Inlet at top (comes from above / the assembly)
	]

func _find_nearest_drain() -> void:
	var scene = get_tree().current_scene
	if scene == null:
		return

	# Look for TrenchDrain nodes
	var drain_node = scene.find_child("TrenchDrain", true, false)
	if drain_node == null:
		_drain_found = false
		print("[DrainHose] No TrenchDrain node found in scene!")
		return

	# TrenchDrain is a ColorRect (child of Node2D "Brewery").
	# For a Control under a Node2D, global_position uses the control's offset.
	# We need the actual screen/world rect.
	var drain_rect: Rect2
	if drain_node is Control:
		var ctrl = drain_node as Control
		# get_global_rect() returns the rect in screen/canvas coordinates
		drain_rect = ctrl.get_global_rect()
	else:
		drain_rect = Rect2(drain_node.global_position, Vector2(100, 8))

	# Closest point on the drain rect to us
	var my_pos = global_position
	var closest = Vector2(
		clampf(my_pos.x, drain_rect.position.x, drain_rect.end.x),
		clampf(my_pos.y, drain_rect.position.y, drain_rect.end.y)
	)

	var dist = my_pos.distance_to(closest)
	_drain_distance_ft = dist / 9.33

	if dist <= MAX_DRAIN_DISTANCE_PX:
		_drain_found = true
		_drain_target_local = to_local(closest)
		print("[DrainHose] Found trench drain %.1f ft away — connected!" % _drain_distance_ft)
	else:
		_drain_found = false
		_drain_target_local = to_local(closest)
		print("[DrainHose] Nearest trench drain is %.1f ft away — too far! (max 20 ft)" % _drain_distance_ft)
	queue_redraw()

func _draw_part() -> void:
	# Draw the skinny rubber hose body
	var inlet = _get_port_positions()[0]
	var col: Color
	var status_text: String

	if is_open:
		col = VALVE_OPEN_COLOR
		status_text = "DRAINING"
	else:
		col = VALVE_CLOSED_COLOR
		status_text = "CLOSED"

	# Hose inlet fitting (small stainless collar)
	var collar_rect = Rect2(inlet.x - 6, inlet.y - 2, 12, 6)
	draw_rect(collar_rect, PART_COLOR, true)
	draw_rect(collar_rect, PART_COLOR.darkened(0.3), false, 1.0)

	# Draw the hose going down to the drain
	if _drain_found:
		# Skinny rubber hose line from inlet down to drain
		var hose_start = inlet + Vector2(0, 4)
		var hose_end = _drain_target_local

		# Draw with a slight curve (bezier approximation using midpoints)
		var mid = (hose_start + hose_end) * 0.5
		mid.x += 8.0  # Slight rightward curve for visual interest

		# Simple segmented line for the hose
		var segments = 8
		var prev_pt = hose_start
		for i in range(1, segments + 1):
			var t = float(i) / float(segments)
			var a = hose_start.lerp(mid, t)
			var b = mid.lerp(hose_end, t)
			var pt = a.lerp(b, t)
			draw_line(prev_pt, pt, col.darkened(0.15), HOSE_WIDTH)
			prev_pt = pt

		# Rubber color outline
		draw_line(prev_pt, hose_end, col.darkened(0.15), HOSE_WIDTH)

		# Drain end flare (small fan shape)
		draw_circle(hose_end, 5.0, col.darkened(0.2))
		draw_arc(hose_end, 5.0, 0, TAU, 12, col.darkened(0.4), 1.0)

		# Grate lines on drain end
		for g in range(-3, 4):
			draw_line(
				hose_end + Vector2(g * 2, -3),
				hose_end + Vector2(g * 2, 3),
				col.darkened(0.5), 0.5
			)

	else:
		# No drain in range — draw a short dangling hose
		var dangle_end = inlet + Vector2(0, 20)
		draw_line(inlet + Vector2(0, 4), dangle_end, col.darkened(0.15), HOSE_WIDTH)
		draw_circle(dangle_end, 3.0, col.darkened(0.3))

	# Status text
	if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
		inlet + Vector2(-18, -14), status_text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
		col.lightened(0.2) * Color(1, 1, 1, _current_alpha))

	# Warning if no drain in range
	if not _drain_found:
		var warn_text = "NO DRAIN (%.0f ft)" % _drain_distance_ft
		if not _ko_quiet(): draw_string(ThemeDB.fallback_font,
			inlet + Vector2(-28, 36), warn_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8,
			Color(1.0, 0.3, 0.2) * Color(1, 1, 1, _current_alpha))

func _create_click_area() -> void:
	# Smaller click area since drain hose is skinny
	_click_area = Area2D.new()
	_click_area.name = "PartClickArea"
	_click_area.input_pickable = true
	_click_area.collision_layer = 0
	_click_area.collision_mask = 0

	var col = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(30, 40)
	col.shape = shape
	_click_area.add_child(col)
	add_child(_click_area)

	_click_area.input_event.connect(_on_click_area_input)
	_click_area.mouse_entered.connect(func(): queue_redraw())
	_click_area.mouse_exited.connect(func():
		_hovered_port = -1
		queue_redraw()
	)


## A drain hose has no open / close of its own — the valve in front of it
## decides. (Old saves may have it "closed": it opens again on load.)
func _toggle_valve() -> void:
	is_open = true

func load_save_data(data: Dictionary) -> void:
	super.load_save_data(data)
	is_open = true
