# cave_cell_indicator_3d.gd — a lightweight clickable 3D marker for one open
# PORT (Pipe Builder v2), used ONLY by the full-screen pipe builder
# (scripts/cave/cave_map_view.gd's builder mode). Written fresh rather than
# reusing/subclassing scripts/brewing/port_indicator_3d.gd — that class's
# whole state machine (AVAILABLE/OCCUPIED/HOVERED/SELECTED, connected-part
# tracking) is built for "one port on one specific brewery part instance" and
# doesn't map onto a bare cave coordinate. Only the shape/state-machine SHAPE
# is borrowed: a small glow-sphere mesh + Area3D/CollisionShape3D for click
# detection, and an OPEN/SELECTED state pair mirroring PortIndicator3D's own.
#
# Deliberately small — several of these can sit around one cell's boundary at
# once (a Cross-Junction exposes up to 4), so MARKER_RADIUS is about a
# quarter of the old whole-cell markers this replaces.
extends Node3D
class_name CaveCellIndicator3D

signal cell_clicked(indicator: CaveCellIndicator3D)

enum CellMarkerState { OPEN_END, SELECTED, VALVE_OPEN, VALVE_CLOSED, PLACED_EDITABLE }

## The true (col,row,depth) cell this marker is anchored to.
var cell: Vector3i = Vector3i.ZERO
## Which of CaveState.NEIGHBOR_OFFSETS this open end faces, relative to
## `cell` — Vector3i.ZERO for a whole-cell marker (VALVE toggle markers and
## PLACED_EDITABLE markers, which represent the cell itself rather than one
## specific direction).
var dir: Vector3i = Vector3i.ZERO
var state: int = CellMarkerState.OPEN_END

var _mesh_instance: MeshInstance3D = null
var _collision_area: Area3D = null

static var _mat_open_end: StandardMaterial3D = null
static var _mat_selected: StandardMaterial3D = null
static var _mat_valve_open: StandardMaterial3D = null
static var _mat_valve_closed: StandardMaterial3D = null
static var _mat_placed_editable: StandardMaterial3D = null

const MARKER_RADIUS := 0.006

func _ready() -> void:
	_ensure_materials()
	_build_visuals()
	_apply_state()

static func _ensure_materials() -> void:
	if _mat_open_end != null:
		return

	# Green, glowing — an available port a player can click to attach the
	# next part. Also used for the Cave Entrance Manifold's permanently-
	# available boundary ends (there's no separate "anchor" color anymore;
	# the manifold's ends are just open ends like any other).
	_mat_open_end = StandardMaterial3D.new()
	_mat_open_end.albedo_color = Color(0.2, 0.85, 0.35)
	_mat_open_end.emission_enabled = true
	_mat_open_end.emission = Color(0.1, 0.6, 0.2)
	_mat_open_end.emission_energy_multiplier = 1.5

	# Bright white — the one open end currently picked as the source for
	# the next attachment (matches PortIndicator3D's own SELECTED color).
	_mat_selected = StandardMaterial3D.new()
	_mat_selected.albedo_color = Color(0.95, 0.95, 0.95)
	_mat_selected.emission_enabled = true
	_mat_selected.emission = Color(0.9, 0.9, 0.9)
	_mat_selected.emission_energy_multiplier = 2.0

	# Matches the 2D view's own valve marker colors.
	_mat_valve_open = StandardMaterial3D.new()
	_mat_valve_open.albedo_color = Color(0.25, 0.75, 0.35)
	_mat_valve_open.emission_enabled = true
	_mat_valve_open.emission = Color(0.25, 0.75, 0.35)
	_mat_valve_open.emission_energy_multiplier = 1.5

	_mat_valve_closed = StandardMaterial3D.new()
	_mat_valve_closed.albedo_color = Color(0.8, 0.25, 0.2)
	_mat_valve_closed.emission_enabled = true
	_mat_valve_closed.emission = Color(0.8, 0.25, 0.2)
	_mat_valve_closed.emission_energy_multiplier = 1.5

	# Amber — an already-placed part (Straight/Elbow/T/Cross) that can be
	# clicked to swap in a different part at the same cell. Distinct from
	# every other state so it doesn't get confused with an open end to
	# attach TO vs. an existing part to edit.
	_mat_placed_editable = StandardMaterial3D.new()
	_mat_placed_editable.albedo_color = Color(0.9, 0.65, 0.15)
	_mat_placed_editable.emission_enabled = true
	_mat_placed_editable.emission = Color(0.9, 0.65, 0.15)
	_mat_placed_editable.emission_energy_multiplier = 1.2

func _build_visuals() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = MARKER_RADIUS
	sphere.height = MARKER_RADIUS * 2.0
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = sphere
	add_child(_mesh_instance)

	_collision_area = Area3D.new()
	_collision_area.input_ray_pickable = true
	var col_shape := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = MARKER_RADIUS * 2.5   # larger than the visual for easier clicking at this small size
	col_shape.shape = shape
	_collision_area.add_child(col_shape)
	add_child(_collision_area)
	_collision_area.input_event.connect(_on_input_event)

func set_state(new_state: int) -> void:
	state = new_state
	_apply_state()

func _apply_state() -> void:
	if _mesh_instance == null:
		return
	match state:
		CellMarkerState.OPEN_END:
			_mesh_instance.material_override = _mat_open_end
		CellMarkerState.SELECTED:
			_mesh_instance.material_override = _mat_selected
		CellMarkerState.VALVE_OPEN:
			_mesh_instance.material_override = _mat_valve_open
		CellMarkerState.VALVE_CLOSED:
			_mesh_instance.material_override = _mat_valve_closed
		CellMarkerState.PLACED_EDITABLE:
			_mesh_instance.material_override = _mat_placed_editable
	_mesh_instance.scale = Vector3.ONE * 1.8 if state == CellMarkerState.SELECTED else Vector3.ONE

func _on_input_event(_camera: Node, event: InputEvent, _pos: Vector3, _normal: Vector3, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		cell_clicked.emit(self)
