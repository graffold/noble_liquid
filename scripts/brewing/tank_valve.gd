# tank_valve.gd — Visual valve marker + click target for fermentors & bright tanks
# The tank's own artwork shows where a hose goes on (user 12-28: no more boxes with a
# cross), so it only draws a glow under the pointer, and the handle once a hose is on.
# When clicked, emits valve_clicked so the parent interaction script can open menus.
extends Area2D
class_name TankValve

signal valve_clicked(valve)

## Which valve this is (for the CIP popup to know which port was clicked)
@export_enum("bottom_cone", "racking_arm", "blow_off", "cip_sprayball", "bottom_drain") var valve_id: String = "bottom_cone"

## Size of the valve square in pixels
@export var valve_size: float = 16.0

## Offset from the parent tank's origin (set by the parent when creating valves)
var valve_offset: Vector2 = Vector2.ZERO

## Visual color — stands out from the steel tank body
var color_normal: Color = Color(0.30, 0.28, 0.25, 1.0)      # dark, contrasts with tank steel
var color_hover: Color  = Color(0.85, 0.70, 0.30, 1.0)      # warm gold highlight on hover
var color_connected: Color = Color(0.25, 0.65, 0.30, 1.0)   # green when a hose is attached

## false = keep the click target but draw nothing (beer kegs: the keg art is the target)
var draw_marker: bool = true
## true = draw the box with a cross: machines that have no artwork showing the fitting.
var plain_box: bool = false
## Tanks standing in rows set 0, so a valve doesn't show through the tank in front.
var base_z: int = 1
var is_hovered: bool = false
var port_connected: bool = false
## Whether this valve is open (allows flow). Default true for vessels.
var is_open: bool = true
## Reference to a connected hose (future use)
var connected_hose = null

func _ready() -> void:
	# Position at the offset
	position = valve_offset
	# Draw on top of tank visual
	z_index = base_z

	# Create collision shape for clicking
	var col_shape = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(valve_size + 4, valve_size + 4)  # slightly larger than visual for easier clicking
	col_shape.shape = shape
	add_child(col_shape)

	input_pickable = true
	collision_layer = 0
	collision_mask = 0
	input_event.connect(_on_input_event)
	mouse_entered.connect(func(): is_hovered = true; queue_redraw())
	mouse_exited.connect(func(): is_hovered = false; queue_redraw())

	print("[TankValve] Ready: %s at offset %s" % [valve_id, str(valve_offset)])

func _draw() -> void:
	# During a knockout the valve IS the badge: X (shut) / handle + ▲ (open)
	# drawn right on the valve, replacing the plain fitting square.
	if has_meta("ko_valve"):
		_draw_ko_badge()
		return
	if not draw_marker:
		return
	# A hose is clamped on: show the same valve look as everywhere else
	# (red X = shut, green handle + ▲ = open) instead of the plain fitting.
	if port_connected:
		if is_hovered:
			draw_circle(Vector2.ZERO, 15.0, Color(0.95, 0.85, 0.45, 0.45))
		KoFx.valve_handle(self, Vector2.ZERO, Vector2.DOWN, is_open, 1.0, false)   # no ▲ outside a KO
		return
	if not plain_box:
		if is_hovered:
			draw_circle(Vector2.ZERO, 15.0, Color(0.95, 0.85, 0.45, 0.45))
		return
	var half = valve_size / 2.0
	var rect = Rect2(-half, -half, valve_size, valve_size)
	var fill_col: Color
	if port_connected:
		fill_col = color_connected
	elif is_hovered:
		fill_col = color_hover
	else:
		fill_col = color_normal

	# Filled square
	draw_rect(rect, fill_col, true)
	# Bright border so it pops against the steel tank
	var border_col = Color(0.6, 0.55, 0.45, 1.0) if not is_hovered else Color(0.95, 0.85, 0.45, 1.0)
	draw_rect(rect, border_col, false, 2.0)

	# Small inner cross/plus to make it look like a valve fitting
	var inner = half * 0.4
	draw_line(Vector2(-inner, 0), Vector2(inner, 0), border_col, 1.5)
	draw_line(Vector2(0, -inner), Vector2(0, inner), border_col, 1.5)

func _on_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# During an in-world knockout this valve sits on the KO hose: a click
		# opens / closes it on the fly instead of opening a menu.
		if has_meta("ko_valve"):
			toggle_open()
			get_viewport().set_input_as_handled()
			return
		valve_clicked.emit(self)
		get_viewport().set_input_as_handled()


## Open ↔ close (used by in-world knockout clicks and E on a KO valve).
func toggle_open() -> void:
	is_open = not is_open
	if has_meta("ko_valve"):
		set_meta("ko_valve", "open" if is_open else "closed")
	queue_redraw()


## Knockout badge: the valve HANDLE, like a real valve — red ACROSS the hose
## when shut, green ALONG it + ▲ (the way the wort goes) when open. Drawn bigger
## than the fitting so it reads from across the brewery, plus a red X when shut.
func _draw_ko_badge() -> void:
	var d: Vector2 = get_meta("ko_dir", Vector2.DOWN)
	var c := Vector2.ZERO          # ON the valve itself
	if is_hovered:
		draw_circle(c, 15.0, Color(0.95, 0.85, 0.45, 0.45))
	KoFx.valve_handle(self, c, d, is_open, 1.0)

## Connect a hose to this valve
func attach_hose(hose) -> void:
	connected_hose = hose
	port_connected = true
	queue_redraw()

## Disconnect any hose
func detach_hose() -> void:
	connected_hose = null
	port_connected = false
	queue_redraw()
