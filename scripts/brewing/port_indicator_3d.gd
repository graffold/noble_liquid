# port_indicator_3d.gd — Clickable 3D port indicator for the Parts Builder
# Renders a glowing ring at a port position. The player clicks these to
# attach new parts or pick vessel connections.
#
# States:
#   AVAILABLE  — green glow, pulsing (ready to connect)
#   OCCUPIED   — dim gray (already has a part connected)
#   HOVERED    — bright gold (mouse is over this port)
#   SELECTED   — bright white pulse (player just clicked, picking a part)
extends Node3D
class_name PortIndicator3D

signal port_clicked(indicator: PortIndicator3D)
signal port_hovered(indicator: PortIndicator3D)
signal port_unhovered(indicator: PortIndicator3D)

enum PortState { AVAILABLE, OCCUPIED, HOVERED, SELECTED }

## Which port index on the parent Part3DModel this indicator represents
var port_index: int = 0

## Which direction the port faces (unit vector pointing outward)
var port_direction: Vector3 = Vector3.RIGHT

## Current state
var state: int = PortState.AVAILABLE

## What's connected to this port (null = nothing)
var connected_part_key: String = ""
var connected_model: Part3DModel = null

## Visual nodes
var _ring_mesh: MeshInstance3D = null
var _glow_mesh: MeshInstance3D = null
var _collision_area: Area3D = null

## Animation
var _pulse_time: float = 0.0

## Materials for each state
static var _mat_available: StandardMaterial3D = null
static var _mat_occupied: StandardMaterial3D = null
static var _mat_hovered: StandardMaterial3D = null
static var _mat_selected: StandardMaterial3D = null
static var _mat_glow: StandardMaterial3D = null

func _ready() -> void:
	_ensure_materials()
	_build_visuals()

static func _ensure_materials() -> void:
	if _mat_available != null:
		return

	# Available — green
	_mat_available = StandardMaterial3D.new()
	_mat_available.albedo_color = Color(0.2, 0.85, 0.35)
	_mat_available.emission_enabled = true
	_mat_available.emission = Color(0.1, 0.6, 0.2)
	_mat_available.emission_energy_multiplier = 1.5
	_mat_available.metallic = 0.3
	_mat_available.roughness = 0.4

	# Occupied — dim gray
	_mat_occupied = StandardMaterial3D.new()
	_mat_occupied.albedo_color = Color(0.35, 0.36, 0.38)
	_mat_occupied.metallic = 0.5
	_mat_occupied.roughness = 0.6

	# Hovered — bright gold
	_mat_hovered = StandardMaterial3D.new()
	_mat_hovered.albedo_color = Color(1.0, 0.85, 0.2)
	_mat_hovered.emission_enabled = true
	_mat_hovered.emission = Color(0.9, 0.7, 0.1)
	_mat_hovered.emission_energy_multiplier = 2.5
	_mat_hovered.metallic = 0.4
	_mat_hovered.roughness = 0.25

	# Selected — white pulse
	_mat_selected = StandardMaterial3D.new()
	_mat_selected.albedo_color = Color(1.0, 1.0, 1.0)
	_mat_selected.emission_enabled = true
	_mat_selected.emission = Color(0.9, 0.95, 1.0)
	_mat_selected.emission_energy_multiplier = 3.0
	_mat_selected.metallic = 0.3
	_mat_selected.roughness = 0.2

	# Glow sphere (soft halo around the port)
	_mat_glow = StandardMaterial3D.new()
	_mat_glow.albedo_color = Color(0.2, 0.8, 0.3, 0.15)
	_mat_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_glow.emission_enabled = true
	_mat_glow.emission = Color(0.1, 0.5, 0.2)
	_mat_glow.emission_energy_multiplier = 0.8
	_mat_glow.no_depth_test = true
	_mat_glow.cull_mode = BaseMaterial3D.CULL_DISABLED

func _build_visuals() -> void:
	# Ring mesh (torus shape — approximated with a thin cylinder ring)
	var ring = TorusMesh.new()
	ring.inner_radius = Part3DModel.TRICLAMP_RADIUS * 0.7
	ring.outer_radius = Part3DModel.TRICLAMP_RADIUS * 1.1
	ring.rings = 16
	ring.ring_segments = 12

	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.mesh = ring
	_ring_mesh.name = "PortRing"
	add_child(_ring_mesh)

	# Glow sphere (soft halo)
	var glow_sphere = SphereMesh.new()
	glow_sphere.radius = Part3DModel.TRICLAMP_RADIUS * 1.8
	glow_sphere.height = Part3DModel.TRICLAMP_RADIUS * 3.6
	glow_sphere.radial_segments = 12
	glow_sphere.rings = 6

	_glow_mesh = MeshInstance3D.new()
	_glow_mesh.mesh = glow_sphere
	_glow_mesh.material_override = _mat_glow
	_glow_mesh.name = "PortGlow"
	add_child(_glow_mesh)

	# Collision area for click/hover detection
	_collision_area = Area3D.new()
	_collision_area.name = "PortClickArea"
	_collision_area.input_ray_pickable = true
	var col_shape = CollisionShape3D.new()
	var sphere_shape = SphereShape3D.new()
	sphere_shape.radius = Part3DModel.TRICLAMP_RADIUS * 1.5
	col_shape.shape = sphere_shape
	_collision_area.add_child(col_shape)
	add_child(_collision_area)

	_collision_area.input_event.connect(_on_input_event)
	_collision_area.mouse_entered.connect(_on_mouse_entered)
	_collision_area.mouse_exited.connect(_on_mouse_exited)

	# Orient the ring so it faces the port direction
	_orient_to_direction()

	# Apply initial state
	_apply_state()

func _orient_to_direction() -> void:
	# Orient so the ring face is perpendicular to the port direction
	if port_direction.length() < 0.01:
		return
	# look_at doesn't work well for self-orientation, so use basis
	var dir = port_direction.normalized()
	if abs(dir.dot(Vector3.UP)) > 0.99:
		# Port pointing up or down — use a different up vector
		look_at(global_position + dir, Vector3.FORWARD)
	else:
		look_at(global_position + dir, Vector3.UP)

func _process(delta: float) -> void:
	_pulse_time += delta

	if state == PortState.AVAILABLE:
		# Gentle pulse
		var pulse = 0.7 + 0.3 * sin(_pulse_time * 3.0)
		_glow_mesh.scale = Vector3.ONE * pulse
		_glow_mesh.visible = true
	elif state == PortState.SELECTED:
		# Fast bright pulse
		var pulse = 0.8 + 0.2 * sin(_pulse_time * 6.0)
		_glow_mesh.scale = Vector3.ONE * pulse
		_glow_mesh.visible = true
	elif state == PortState.HOVERED:
		_glow_mesh.scale = Vector3.ONE * 1.2
		_glow_mesh.visible = true
	else:
		_glow_mesh.visible = false

func set_state(new_state: int) -> void:
	state = new_state
	_apply_state()

func _apply_state() -> void:
	if _ring_mesh == null:
		return
	match state:
		PortState.AVAILABLE:
			_ring_mesh.material_override = _mat_available
		PortState.OCCUPIED:
			_ring_mesh.material_override = _mat_occupied
		PortState.HOVERED:
			_ring_mesh.material_override = _mat_hovered
		PortState.SELECTED:
			_ring_mesh.material_override = _mat_selected

func _on_input_event(_camera: Node, event: InputEvent, _pos: Vector3,
		_normal: Vector3, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		port_clicked.emit(self)

func _on_mouse_entered() -> void:
	if state == PortState.AVAILABLE or state == PortState.OCCUPIED:
		port_hovered.emit(self)

func _on_mouse_exited() -> void:
	port_unhovered.emit(self)
