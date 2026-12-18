# part_3d_model.gd — Procedural 3D mesh builder for brewing parts
# Generates stainless-steel-looking 3D models for:
#   T-Fitting, Cross Fitting, Sight Glass, 90° Elbow, Butterfly Valve,
#   Keg Coupler, Brew Hose, Drain Hose, Pipes (3/6/9ft), Manifolds (4/6/8/12)
#
# All parts are 1.5" tri-clamp. The visual pipe radius is ~0.15 units (scaled
# so the assembly fits nicely in the builder viewport). Tri-clamp flanges
# are wider rings at each port end.
#
# Each model exposes port_positions (Vector3) and port_directions (Vector3)
# so the builder knows where to put PortIndicator3D nodes and how to orient
# the next attached part.
extends Node3D
class_name Part3DModel

## Which part this model represents
var part_key: String = ""

## Port positions in LOCAL 3D coords — one per port
var port_positions: Array = []   # Array[Vector3]

## Port forward directions (unit vector pointing OUT of the port)
var port_directions: Array = []  # Array[Vector3]

## Materials (shared across all parts for consistent look)
static var _mat_stainless: StandardMaterial3D = null
static var _mat_stainless_dark: StandardMaterial3D = null
static var _mat_glass: StandardMaterial3D = null
static var _mat_rubber: StandardMaterial3D = null
static var _mat_triclamp: StandardMaterial3D = null
static var _mat_handle: StandardMaterial3D = null

## Pipe dimensions (1.5" tri-clamp, scaled for nice viewport look)
const PIPE_RADIUS: float = 0.075
const PIPE_INNER_RADIUS: float = 0.065
const TRICLAMP_RADIUS: float = 0.10
const TRICLAMP_WIDTH: float = 0.025

# ─── Material Setup ────────────────────────────────────────────────────

static func _ensure_materials() -> void:
	if _mat_stainless != null:
		return

	# Brushed stainless steel
	_mat_stainless = StandardMaterial3D.new()
	_mat_stainless.albedo_color = Color(0.72, 0.73, 0.75)
	_mat_stainless.metallic = 0.85
	_mat_stainless.roughness = 0.35
	_mat_stainless.metallic_specular = 0.6

	# Darker stainless (shadows, recesses)
	_mat_stainless_dark = StandardMaterial3D.new()
	_mat_stainless_dark.albedo_color = Color(0.55, 0.56, 0.58)
	_mat_stainless_dark.metallic = 0.80
	_mat_stainless_dark.roughness = 0.45

	# Glass (sight glass tube)
	_mat_glass = StandardMaterial3D.new()
	_mat_glass.albedo_color = Color(0.85, 0.92, 0.95, 0.4)
	_mat_glass.metallic = 0.1
	_mat_glass.roughness = 0.05
	_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_glass.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Rubber (hose, gaskets)
	_mat_rubber = StandardMaterial3D.new()
	_mat_rubber.albedo_color = Color(0.15, 0.15, 0.18)
	_mat_rubber.metallic = 0.0
	_mat_rubber.roughness = 0.85

	# Tri-clamp flange (brighter ring)
	_mat_triclamp = StandardMaterial3D.new()
	_mat_triclamp.albedo_color = Color(0.80, 0.81, 0.83)
	_mat_triclamp.metallic = 0.90
	_mat_triclamp.roughness = 0.20
	_mat_triclamp.metallic_specular = 0.8

	# Valve handle (red/blue)
	_mat_handle = StandardMaterial3D.new()
	_mat_handle.albedo_color = Color(0.75, 0.20, 0.15)
	_mat_handle.metallic = 0.3
	_mat_handle.roughness = 0.6

# ─── Factory ───────────────────────────────────────────────────────────

## Build the 3D model for a given part key. Returns the Part3DModel node
## with all meshes as children, plus port_positions/port_directions filled in.
static func create_model(key: String) -> Part3DModel:
	_ensure_materials()
	var model = Part3DModel.new()
	model.part_key = key
	model.name = "Part3D_%s" % key

	match key:
		"t_fitting":
			_build_t_fitting(model)
		"cross_fitting":
			_build_cross_fitting(model)
		"sight_glass_part":
			_build_sight_glass(model)
		"elbow_90":
			_build_elbow_90(model)
		"butterfly_valve":
			_build_butterfly_valve(model)
		"keg_coupler":
			_build_keg_coupler(model)
		"barrel_bulldog":
			_build_barrel_bulldog(model)
		"brew_hose":
			_build_brew_hose(model)
		"drain_hose":
			_build_drain_hose(model)
		"pipe_3ft":
			_build_pipe(model, 3)
		"pipe_6ft":
			_build_pipe(model, 6)
		"pipe_9ft":
			_build_pipe(model, 9)
		"manifold_4":
			_build_manifold(model, 4)
		"_fermentor_vessel":
			_build_fermentor_vessel(model)
		"_bright_tank_vessel":
			_build_bright_tank_vessel(model)
		"_foeder_vessel":
			_build_foeder_vessel(model)
		_:
			_build_generic_pipe(model)

	return model

# ─── Swing Panel board (visual only, for the 3D plumbing view) ─────────
# A stainless board with `n_ports` tri-clamp ports on its front face (up to 4
# per row, two rows), plus legs. NOT a part — it visually represents the real
# SwingPanel fixture so the player can run pipes to its pathway ports.
static func create_swing_panel(n_ports: int) -> Part3DModel:
	_ensure_materials()
	var model := Part3DModel.new()
	model.part_key = "_swing_panel"
	model.name = "SwingPanel3D"

	var n: int = clampi(n_ports, 1, 8)
	var top_count: int = mini(n, 4)
	var bot_count: int = n - top_count
	var per_row: int = maxi(top_count, bot_count)
	var spacing: float = 0.20
	var board_w: float = maxf(per_row * spacing + 0.12, 0.30)
	var board_h: float = 0.46 if bot_count > 0 else 0.28
	var board_d: float = 0.03
	var stub_len: float = 0.06

	var board_mesh := BoxMesh.new()
	board_mesh.size = Vector3(board_w, board_h, board_d)
	var board := MeshInstance3D.new()
	board.mesh = board_mesh
	board.material_override = _mat_stainless
	board.name = "Board"
	model.add_child(board)

	for sx in [-1.0, 1.0]:
		var leg := _make_cylinder(0.018, 0.55, _mat_stainless_dark)
		leg.position = Vector3(sx * (board_w * 0.5 - 0.03), -board_h * 0.5 - 0.27, 0.0)
		leg.name = "Leg"
		model.add_child(leg)

	var positions: Array = []
	var directions: Array = []
	var front_z: float = board_d * 0.5
	var rows: Array = [[top_count, board_h * 0.22]]
	if bot_count > 0:
		rows.append([bot_count, -board_h * 0.22])
	for row in rows:
		var count: int = row[0]
		var y: float = row[1]
		var row_w: float = (count - 1) * spacing
		for i in range(count):
			var x: float = -row_w * 0.5 + i * spacing
			var stub := _make_cylinder(PIPE_RADIUS, stub_len, _mat_triclamp)
			stub.rotation.x = PI / 2.0
			stub.position = Vector3(x, y, front_z + stub_len * 0.5)
			model.add_child(stub)
			positions.append(Vector3(x, y, front_z + stub_len))
			directions.append(Vector3(0, 0, 1))

	model.port_positions = positions
	model.port_directions = directions
	return model

# ─── T-Fitting ─────────────────────────────────────────────────────────
# Three cylinders meeting at a junction. Looks like a T from above.
# Port A: -X direction (left)
# Port B: +X direction (right)
# Port C: +Z direction (branch, perpendicular)

static func _build_t_fitting(model: Part3DModel) -> void:
	var pipe_length: float = 0.25

	# Main horizontal pipe (Port A to Port B)
	var main_pipe = _make_cylinder(PIPE_RADIUS, pipe_length * 2.0)
	main_pipe.rotation.z = PI / 2.0  # Lay along X axis
	model.add_child(main_pipe)

	# Branch pipe (Port C, going +Z)
	var branch = _make_cylinder(PIPE_RADIUS, pipe_length)
	branch.position = Vector3(0, 0, pipe_length * 0.5)
	branch.rotation.x = PI / 2.0  # Point along Z
	model.add_child(branch)

	# Junction ball (smooth blend where pipes meet)
	var junction = _make_sphere(PIPE_RADIUS * 1.15)
	model.add_child(junction)

	# Tri-clamp flanges at each port
	_add_triclamp_flange(model, Vector3(-pipe_length, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(pipe_length, 0, 0), Vector3(1, 0, 0))
	_add_triclamp_flange(model, Vector3(0, 0, pipe_length), Vector3(0, 0, 1))

	# Port data
	model.port_positions = [
		Vector3(-pipe_length, 0, 0),
		Vector3(pipe_length, 0, 0),
		Vector3(0, 0, pipe_length),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
		Vector3(0, 0, 1),
	]

# ─── Sight Glass ───────────────────────────────────────────────────────
# Short stainless pipe — glass tube in the middle — short stainless pipe.
# Inline part, 2 ports along X axis.

static func _build_sight_glass(model: Part3DModel) -> void:
	var total_length: float = 0.40
	var glass_length: float = 0.16
	var pipe_length: float = (total_length - glass_length) / 2.0

	# Left stainless pipe
	var left_pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	left_pipe.rotation.z = PI / 2.0
	left_pipe.position.x = -(total_length / 2.0 - pipe_length / 2.0)
	model.add_child(left_pipe)

	# Glass tube (middle)
	var glass_tube = _make_cylinder(PIPE_RADIUS * 1.1, glass_length, _mat_glass)
	glass_tube.rotation.z = PI / 2.0
	model.add_child(glass_tube)

	# Right stainless pipe
	var right_pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	right_pipe.rotation.z = PI / 2.0
	right_pipe.position.x = total_length / 2.0 - pipe_length / 2.0
	model.add_child(right_pipe)

	# Tri-clamp flanges + gasket rings at glass boundaries
	_add_triclamp_flange(model, Vector3(-total_length / 2.0, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(total_length / 2.0, 0, 0), Vector3(1, 0, 0))
	_add_triclamp_ring(model, Vector3(-glass_length / 2.0, 0, 0))
	_add_triclamp_ring(model, Vector3(glass_length / 2.0, 0, 0))

	model.port_positions = [
		Vector3(-total_length / 2.0, 0, 0),
		Vector3(total_length / 2.0, 0, 0),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
	]

# ─── 90° Elbow ─────────────────────────────────────────────────────────
# Quarter-torus arc. Port A faces -X, Port B faces +Z (turned 90°).

static func _build_elbow_90(model: Part3DModel) -> void:
	var bend_radius: float = 0.12
	var segments: int = 12

	# Build a quarter-torus by sweeping a circle along a 90° arc
	# We'll use a series of short cylinders angled to approximate the curve
	for i in range(segments):
		var angle_start = float(i) / segments * (PI / 2.0)
		var angle_end = float(i + 1) / segments * (PI / 2.0)
		var angle_mid = (angle_start + angle_end) / 2.0

		var seg_length = bend_radius * (PI / 2.0) / segments * 1.05

		var pos_x = -bend_radius * cos(angle_mid) + bend_radius
		var pos_z = bend_radius * sin(angle_mid)

		var seg = _make_cylinder(PIPE_RADIUS, seg_length)
		seg.position = Vector3(pos_x, 0, pos_z)

		# Orient the segment tangent to the arc
		var tangent_angle = angle_mid
		seg.rotation.z = PI / 2.0
		seg.rotation.y = -tangent_angle
		model.add_child(seg)

	# Tri-clamp flanges at each end
	_add_triclamp_flange(model, Vector3(0, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(bend_radius, 0, bend_radius), Vector3(0, 0, 1))

	# Straight stub at Port A
	var stub_a = _make_cylinder(PIPE_RADIUS, 0.06)
	stub_a.rotation.z = PI / 2.0
	stub_a.position = Vector3(-0.03, 0, 0)
	model.add_child(stub_a)

	# Straight stub at Port B
	var stub_b = _make_cylinder(PIPE_RADIUS, 0.06)
	stub_b.rotation.x = PI / 2.0
	stub_b.position = Vector3(bend_radius, 0, bend_radius + 0.03)
	model.add_child(stub_b)

	model.port_positions = [
		Vector3(-0.03, 0, 0),
		Vector3(bend_radius, 0, bend_radius + 0.03),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(0, 0, 1),
	]

# ─── Butterfly Valve ──────────────────────────────────────────────────
# Two short pipe stubs with a wider valve body in the middle + a handle on top.

static func _build_butterfly_valve(model: Part3DModel) -> void:
	var total_length: float = 0.30
	var body_length: float = 0.08
	var pipe_length: float = (total_length - body_length) / 2.0

	# Left pipe
	var left_pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	left_pipe.rotation.z = PI / 2.0
	left_pipe.position.x = -(total_length / 2.0 - pipe_length / 2.0)
	model.add_child(left_pipe)

	# Valve body (wider cylinder)
	var body = _make_cylinder(PIPE_RADIUS * 1.4, body_length, _mat_stainless_dark)
	body.rotation.z = PI / 2.0
	model.add_child(body)

	# Right pipe
	var right_pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	right_pipe.rotation.z = PI / 2.0
	right_pipe.position.x = total_length / 2.0 - pipe_length / 2.0
	model.add_child(right_pipe)

	# Handle (flat rectangle sticking up from the body)
	var handle_mesh = BoxMesh.new()
	handle_mesh.size = Vector3(0.015, 0.12, 0.03)
	var handle = MeshInstance3D.new()
	handle.mesh = handle_mesh
	handle.material_override = _mat_handle
	handle.position = Vector3(0, 0.075, 0)
	handle.name = "Handle"
	model.add_child(handle)

	# Handle grip (small cylinder on top)
	var grip = _make_cylinder(0.018, 0.04, _mat_handle)
	grip.position = Vector3(0, 0.14, 0)
	model.add_child(grip)

	# Tri-clamp flanges
	_add_triclamp_flange(model, Vector3(-total_length / 2.0, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(total_length / 2.0, 0, 0), Vector3(1, 0, 0))

	model.port_positions = [
		Vector3(-total_length / 2.0, 0, 0),
		Vector3(total_length / 2.0, 0, 0),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
	]

# ─── Keg Coupler ──────────────────────────────────────────────────────
# Short pipe into a wider cylindrical coupler head. 1 port only (line in).

static func _build_keg_coupler(model: Part3DModel) -> void:
	var pipe_length: float = 0.12
	var head_length: float = 0.10
	var head_radius: float = 0.11

	# Inlet pipe
	var pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	pipe.rotation.z = PI / 2.0
	pipe.position.x = -(pipe_length / 2.0 + head_length / 2.0)
	model.add_child(pipe)

	# Coupler head (wider cylinder)
	var head = _make_cylinder(head_radius, head_length, _mat_stainless_dark)
	head.rotation.z = PI / 2.0
	model.add_child(head)

	# Probe (thin cylinder inside head, sticking down)
	var probe = _make_cylinder(0.02, 0.14)
	probe.position = Vector3(0, -0.07, 0)
	model.add_child(probe)

	# Handle lever on top
	var lever_mesh = BoxMesh.new()
	lever_mesh.size = Vector3(0.08, 0.015, 0.025)
	var lever = MeshInstance3D.new()
	lever.mesh = lever_mesh
	lever.material_override = _mat_stainless
	lever.position = Vector3(0, head_radius + 0.01, 0)
	lever.name = "Lever"
	model.add_child(lever)

	# Tri-clamp flange at inlet
	var flange_pos = Vector3(-(pipe_length + head_length / 2.0), 0, 0)
	_add_triclamp_flange(model, flange_pos, Vector3(-1, 0, 0))

	model.port_positions = [flange_pos]
	model.port_directions = [Vector3(-1, 0, 0)]

# ─── Barrel Transfer Bulldog ──────────────────────────────────────────
# Like a keg coupler but with a long tapered bung shaft that seats into a
# barrel head. One inlet/outlet port (fills AND empties).
static func _build_barrel_bulldog(model: Part3DModel) -> void:
	var pipe_length: float = 0.12
	var head_length: float = 0.09
	var head_radius: float = 0.075

	# Inlet/outlet pipe
	var pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	pipe.rotation.z = PI / 2.0
	pipe.position.x = -(pipe_length / 2.0 + head_length / 2.0)
	model.add_child(pipe)

	# Fitting head
	var head = _make_cylinder(head_radius, head_length, _mat_stainless_dark)
	head.rotation.z = PI / 2.0
	model.add_child(head)

	# Long tapered bung shaft going DOWN into the barrel (draws from the bottom).
	var shaft = _make_cylinder(0.03, 0.24)
	shaft.position = Vector3(0, -0.12, 0)
	model.add_child(shaft)
	var tip = _make_cylinder(0.018, 0.05, _mat_stainless_dark)
	tip.position = Vector3(0, -0.26, 0)
	model.add_child(tip)

	# Tri-clamp flange at the inlet/outlet
	var flange_pos = Vector3(-(pipe_length + head_length / 2.0), 0, 0)
	_add_triclamp_flange(model, flange_pos, Vector3(-1, 0, 0))

	model.port_positions = [flange_pos]
	model.port_directions = [Vector3(-1, 0, 0)]

# ─── Brew Hose ────────────────────────────────────────────────────────
# Flexible rubber tube with tri-clamp ferrules on each end.

static func _build_brew_hose(model: Part3DModel) -> void:
	var total_length: float = 0.50
	var ferrule_length: float = 0.04

	# Rubber hose body
	var hose = _make_cylinder(PIPE_RADIUS * 0.9, total_length - ferrule_length * 2.0, _mat_rubber)
	hose.rotation.z = PI / 2.0
	model.add_child(hose)

	# Left ferrule (stainless end cap)
	var left_f = _make_cylinder(PIPE_RADIUS, ferrule_length)
	left_f.rotation.z = PI / 2.0
	left_f.position.x = -(total_length / 2.0 - ferrule_length / 2.0)
	model.add_child(left_f)

	# Right ferrule
	var right_f = _make_cylinder(PIPE_RADIUS, ferrule_length)
	right_f.rotation.z = PI / 2.0
	right_f.position.x = total_length / 2.0 - ferrule_length / 2.0
	model.add_child(right_f)

	# Tri-clamp flanges
	_add_triclamp_flange(model, Vector3(-total_length / 2.0, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(total_length / 2.0, 0, 0), Vector3(1, 0, 0))

	model.port_positions = [
		Vector3(-total_length / 2.0, 0, 0),
		Vector3(total_length / 2.0, 0, 0),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
	]

# ─── Drain Hose ───────────────────────────────────────────────────────
# Short rubber hose with a tri-clamp ferrule on one end (connects to parts)
# and an open drain end on the other (goes to floor drain).
# Only 1 port (the tri-clamp end). The drain end is fixed.

static func _build_drain_hose(model: Part3DModel) -> void:
	var hose_length: float = 0.35
	var ferrule_length: float = 0.04

	# Rubber hose body — skinnier than brew hose (floor drain, not pressurized)
	var hose = _make_cylinder(PIPE_RADIUS * 0.55, hose_length - ferrule_length, _mat_rubber)
	hose.rotation.z = PI / 2.0
	hose.position.x = ferrule_length / 2.0
	model.add_child(hose)

	# Tri-clamp ferrule at the inlet end
	var ferrule = _make_cylinder(PIPE_RADIUS, ferrule_length)
	ferrule.rotation.z = PI / 2.0
	ferrule.position.x = -(hose_length / 2.0 - ferrule_length / 2.0)
	model.add_child(ferrule)

	# Drain end — slightly flared opening (skinny)
	var drain_end = _make_cylinder(PIPE_RADIUS * 0.7, 0.025, _mat_stainless_dark)
	drain_end.rotation.z = PI / 2.0
	drain_end.position.x = hose_length / 2.0
	model.add_child(drain_end)

	# Small "floor drain" grate visual at the drain end
	var grate_mesh = CylinderMesh.new()
	grate_mesh.top_radius = 0.05
	grate_mesh.bottom_radius = 0.05
	grate_mesh.height = 0.01
	var grate = MeshInstance3D.new()
	grate.mesh = grate_mesh
	grate.material_override = _mat_stainless_dark
	grate.position = Vector3(hose_length / 2.0 + 0.02, -PIPE_RADIUS, 0)
	grate.name = "DrainGrate"
	model.add_child(grate)

	# Tri-clamp flange at inlet
	var inlet_pos = Vector3(-hose_length / 2.0, 0, 0)
	_add_triclamp_flange(model, inlet_pos, Vector3(-1, 0, 0))

	model.port_positions = [inlet_pos]
	model.port_directions = [Vector3(-1, 0, 0)]

# ─── Cross Fitting ────────────────────────────────────────────────────
# Four pipes meeting at a central junction — like two pipes crossing.
# Port A: -X (west), Port B: +X (east), Port C: -Z (north), Port D: +Z (south)

static func _build_cross_fitting(model: Part3DModel) -> void:
	var arm_length: float = 0.20

	# Horizontal pipe (Port A west to Port B east) — along X axis
	var h_pipe = _make_cylinder(PIPE_RADIUS, arm_length * 2.0)
	h_pipe.rotation.z = PI / 2.0  # Lay along X
	model.add_child(h_pipe)

	# Perpendicular pipe (Port C north to Port D south) — along Z axis
	var z_pipe = _make_cylinder(PIPE_RADIUS, arm_length * 2.0)
	z_pipe.rotation.x = PI / 2.0  # Lay along Z
	model.add_child(z_pipe)

	# Junction ball where the two pipes cross
	var junction = _make_sphere(PIPE_RADIUS * 1.2)
	model.add_child(junction)

	# Tri-clamp flanges at all 4 ends
	_add_triclamp_flange(model, Vector3(-arm_length, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(arm_length, 0, 0), Vector3(1, 0, 0))
	_add_triclamp_flange(model, Vector3(0, 0, -arm_length), Vector3(0, 0, -1))
	_add_triclamp_flange(model, Vector3(0, 0, arm_length), Vector3(0, 0, 1))

	# 4 ports: north, east, south, west
	model.port_positions = [
		Vector3(0, 0, -arm_length),    # Port A (north)
		Vector3(arm_length, 0, 0),     # Port B (east)
		Vector3(0, 0, arm_length),     # Port C (south)
		Vector3(-arm_length, 0, 0),    # Port D (west)
	]
	model.port_directions = [
		Vector3(0, 0, -1),   # north
		Vector3(1, 0, 0),    # east
		Vector3(0, 0, 1),    # south
		Vector3(-1, 0, 0),   # west
	]

# ─── Pipe (3ft, 6ft, 9ft) ────────────────────────────────────────────
# Straight stainless pipe with tri-clamp ferrules on both ends.
# Length scales with feet: 3ft = 0.30, 6ft = 0.60, 9ft = 0.90 units.
# 1.5" diameter, rigid (not flexible like hoses).

static func _build_pipe(model: Part3DModel, length_ft: int) -> void:
	# Scale: 0.10 units per foot gives a nice visual proportion
	var pipe_length: float = length_ft * 0.10
	var half_len: float = pipe_length / 2.0

	# Main pipe body
	var pipe = _make_cylinder(PIPE_RADIUS, pipe_length)
	pipe.rotation.z = PI / 2.0  # Lay along X axis
	model.add_child(pipe)

	# Tri-clamp flanges at each end
	_add_triclamp_flange(model, Vector3(-half_len, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(half_len, 0, 0), Vector3(1, 0, 0))

	# Weld seam line (subtle detail along the pipe)
	# Use a very thin dark cylinder along the top
	var seam = _make_cylinder(PIPE_RADIUS * 0.05, pipe_length * 0.9, _mat_stainless_dark)
	seam.rotation.z = PI / 2.0
	seam.position.y = PIPE_RADIUS - 0.002
	model.add_child(seam)

	# Ports: End A (left), End B (right)
	model.port_positions = [
		Vector3(-half_len, 0, 0),
		Vector3(half_len, 0, 0),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
	]

# ─── Manifold (4, 6, 8, 12 outlets) ──────────────────────────────────
# Horizontal header pipe with branch stubs coming off the side (+Z direction).
# Port 0 = inlet (left, -X), Port 1 = pass-through (right, +X)
# Ports 2..N+1 = branch outlets (each going +Z, evenly spaced along header)
# Reference: real brewery manifold — horizontal pipe, side-mounted branches,
# tri-clamp ferrules everywhere.

static func _build_manifold(model: Part3DModel, outlet_count: int) -> void:
	# Header length scales slightly with outlet count for readability
	var header_length: float = 0.12 * max(outlet_count, 4)
	var half_header: float = header_length / 2.0
	var branch_length: float = 0.14

	# ── Main header pipe (along X axis) ──
	var header = _make_cylinder(PIPE_RADIUS, header_length)
	header.rotation.z = PI / 2.0
	model.add_child(header)

	# Tri-clamp flanges at header ends
	_add_triclamp_flange(model, Vector3(-half_header, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(half_header, 0, 0), Vector3(1, 0, 0))

	# ── Branch stubs coming off the side (+Z) ──
	var usable = header_length * 0.85
	var start_x = -usable / 2.0
	var spacing = usable / max(outlet_count - 1, 1)
	if outlet_count == 1:
		spacing = 0.0

	for i in range(outlet_count):
		var x_pos = start_x + spacing * i

		# Branch pipe stub going +Z
		var branch = _make_cylinder(PIPE_RADIUS * 0.9, branch_length)
		branch.rotation.x = PI / 2.0  # Lay along Z
		branch.position = Vector3(x_pos, 0, branch_length / 2.0)
		model.add_child(branch)

		# Junction sphere where branch meets header
		var junc = _make_sphere(PIPE_RADIUS * 0.95)
		junc.position = Vector3(x_pos, 0, 0)
		model.add_child(junc)

		# Tri-clamp flange at branch end
		_add_triclamp_flange(model, Vector3(x_pos, 0, branch_length), Vector3(0, 0, 1))

	# ── Port definitions ──
	# Port 0: inlet (left end of header)
	# Port 1: pass-through (right end of header)
	# Ports 2..N+1: branch outlets
	model.port_positions = [
		Vector3(-half_header, 0, 0),   # Inlet
		Vector3(half_header, 0, 0),    # Pass-through
	]
	model.port_directions = [
		Vector3(-1, 0, 0),   # Inlet faces left
		Vector3(1, 0, 0),    # Pass-through faces right
	]

	for i in range(outlet_count):
		var x_pos = start_x + spacing * i
		model.port_positions.append(Vector3(x_pos, 0, branch_length))
		model.port_directions.append(Vector3(0, 0, 1))

# ─── Fermentor Tank (vessel visual for 3D builder) ────────────────────
# Tall cylindrical body with a conical bottom and a dished top.
# A single valve port at the bottom of the cone connects to the parts chain.
# The tank is positioned so the valve port sits at the origin (0,0,0)
# and the tank body rises above it.

## Foeder — a squat, wide WOODEN barrel with steel hoops (not a steel cylinder).
static func _build_foeder_vessel(model: Part3DModel) -> void:
	var body_radius: float = 0.30
	var body_height: float = 0.40
	var valve_stub_len: float = 0.06

	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.46, 0.30, 0.16)
	var hoop_mat := StandardMaterial3D.new()
	hoop_mat.albedo_color = Color(0.24, 0.24, 0.27)
	hoop_mat.metallic = 0.6

	# Valve stub at bottom — this is the port parts/hoses connect to.
	var stub = _make_cylinder(PIPE_RADIUS, valve_stub_len)
	stub.position = Vector3(0, valve_stub_len / 2.0, 0)
	model.add_child(stub)
	_add_triclamp_flange(model, Vector3.ZERO, Vector3(0, -1, 0))

	# Domed-ish wooden bottom.
	var bottom = _make_cylinder(body_radius * 0.85, 0.05, wood)
	bottom.position = Vector3(0, valve_stub_len + 0.025, 0)
	model.add_child(bottom)

	# Main barrel body (wood).
	var body = _make_cylinder(body_radius, body_height, wood)
	body.name = "Body"
	body.position = Vector3(0, valve_stub_len + 0.05 + body_height / 2.0, 0)
	model.add_child(body)

	# Steel hoops at 1/4 and 3/4 height.
	for frac in [0.28, 0.72]:
		var hoop = _make_cylinder(body_radius + 0.015, 0.04, hoop_mat)
		hoop.position = Vector3(0, valve_stub_len + 0.05 + body_height * frac, 0)
		hoop.name = "Hoop"
		model.add_child(hoop)

	# Wooden top (slightly narrower).
	var top = _make_cylinder(body_radius * 0.9, 0.05, wood)
	top.position = Vector3(0, valve_stub_len + 0.05 + body_height + 0.025, 0)
	top.name = "Top"
	model.add_child(top)

	# Racking arm nub on the side.
	var racking = _make_cylinder(PIPE_RADIUS * 0.7, 0.06, _mat_stainless_dark)
	racking.rotation.z = PI / 2.0
	racking.position = Vector3(body_radius + 0.03, valve_stub_len + 0.05 + body_height * 0.3, 0)
	racking.name = "RackingArm"
	model.add_child(racking)

	# Single port at the bottom (parts/hoses connect below).
	model.port_positions = [Vector3(0, 0, 0)]
	model.port_directions = [Vector3(0, -1, 0)]

static func _build_fermentor_vessel(model: Part3DModel) -> void:
	var body_radius: float = 0.22
	var body_height: float = 0.45
	var cone_height: float = 0.18
	var dish_height: float = 0.06
	var valve_stub_len: float = 0.06

	# Valve port stub at bottom (origin point) — this is where parts connect
	var stub = _make_cylinder(PIPE_RADIUS, valve_stub_len)
	stub.position = Vector3(0, valve_stub_len / 2.0, 0)
	model.add_child(stub)
	_add_triclamp_flange(model, Vector3.ZERO, Vector3(0, -1, 0))

	# Conical bottom (tapers from body_radius down to pipe size)
	var cone_mesh = CylinderMesh.new()
	cone_mesh.top_radius = body_radius
	cone_mesh.bottom_radius = PIPE_RADIUS * 1.2
	cone_mesh.height = cone_height
	cone_mesh.radial_segments = 24
	cone_mesh.rings = 1
	var cone = MeshInstance3D.new()
	cone.mesh = cone_mesh
	cone.material_override = _mat_stainless
	cone.name = "Cone"
	cone.position = Vector3(0, valve_stub_len + cone_height / 2.0, 0)
	model.add_child(cone)

	# Main cylindrical body
	var body = _make_cylinder(body_radius, body_height)
	body.name = "Body"
	body.position = Vector3(0, valve_stub_len + cone_height + body_height / 2.0, 0)
	model.add_child(body)

	# Dished top (slightly wider → narrower dome)
	var dish_mesh = CylinderMesh.new()
	dish_mesh.top_radius = body_radius * 0.3
	dish_mesh.bottom_radius = body_radius
	dish_mesh.height = dish_height
	dish_mesh.radial_segments = 24
	dish_mesh.rings = 1
	var dish = MeshInstance3D.new()
	dish.mesh = dish_mesh
	dish.material_override = _mat_stainless
	dish.name = "Dish"
	dish.position = Vector3(0, valve_stub_len + cone_height + body_height + dish_height / 2.0, 0)
	model.add_child(dish)

	# Blow-off arm nub (small cylinder poking out the top right)
	var blowoff = _make_cylinder(PIPE_RADIUS * 0.7, 0.06, _mat_stainless_dark)
	blowoff.rotation.z = PI / 2.0
	blowoff.position = Vector3(body_radius + 0.03, valve_stub_len + cone_height + body_height * 0.85, 0)
	blowoff.name = "BlowOff"
	model.add_child(blowoff)

	# Racking arm nub (small cylinder poking out the side, lower on body)
	var racking = _make_cylinder(PIPE_RADIUS * 0.7, 0.06, _mat_stainless_dark)
	racking.rotation.z = PI / 2.0
	racking.position = Vector3(body_radius + 0.03, valve_stub_len + cone_height + body_height * 0.3, 0)
	racking.name = "RackingArm"
	model.add_child(racking)

	# CIP sprayball nub (top left)
	var cip = _make_cylinder(PIPE_RADIUS * 0.5, 0.04, _mat_stainless_dark)
	cip.rotation.z = PI / 2.0
	cip.position = Vector3(-(body_radius + 0.02), valve_stub_len + cone_height + body_height * 0.9, 0)
	cip.name = "CIPSprayball"
	model.add_child(cip)

	# Manway hatch (circle on front of body)
	var manway_mesh = CylinderMesh.new()
	manway_mesh.top_radius = 0.07
	manway_mesh.bottom_radius = 0.07
	manway_mesh.height = 0.015
	manway_mesh.radial_segments = 16
	var manway = MeshInstance3D.new()
	manway.mesh = manway_mesh
	manway.material_override = _mat_triclamp
	manway.name = "Manway"
	manway.rotation.x = PI / 2.0
	manway.position = Vector3(0, valve_stub_len + cone_height + body_height * 0.55, body_radius + 0.008)
	model.add_child(manway)

	# Legs (4 simple cylinders at the base)
	var leg_offset = body_radius * 0.7
	var leg_height = 0.10
	var leg_positions: Array = [
		Vector3(leg_offset, -leg_height / 2.0, leg_offset),
		Vector3(-leg_offset, -leg_height / 2.0, leg_offset),
		Vector3(leg_offset, -leg_height / 2.0, -leg_offset),
		Vector3(-leg_offset, -leg_height / 2.0, -leg_offset),
	]
	for leg_pos in leg_positions:
		var leg = _make_cylinder(0.02, leg_height, _mat_stainless_dark)
		leg.position = leg_pos
		leg.name = "Leg"
		model.add_child(leg)

	# Single port: valve at the bottom (where parts chain connects)
	# Direction points DOWN since parts connect below the tank
	model.port_positions = [Vector3(0, 0, 0)]
	model.port_directions = [Vector3(0, -1, 0)]

# ─── Bright Tank (vessel visual for 3D builder) ──────────────────────
# Similar to fermentor but with a flat bottom and side port.

static func _build_bright_tank_vessel(model: Part3DModel) -> void:
	var body_radius: float = 0.22
	var body_height: float = 0.40
	var dish_height: float = 0.05
	var bottom_height: float = 0.04
	var valve_stub_len: float = 0.06

	# Valve port stub at bottom
	var stub = _make_cylinder(PIPE_RADIUS, valve_stub_len)
	stub.position = Vector3(0, valve_stub_len / 2.0, 0)
	model.add_child(stub)
	_add_triclamp_flange(model, Vector3.ZERO, Vector3(0, -1, 0))

	# Slightly dished bottom
	var bottom_mesh = CylinderMesh.new()
	bottom_mesh.top_radius = body_radius
	bottom_mesh.bottom_radius = body_radius * 0.5
	bottom_mesh.height = bottom_height
	bottom_mesh.radial_segments = 24
	var bottom = MeshInstance3D.new()
	bottom.mesh = bottom_mesh
	bottom.material_override = _mat_stainless
	bottom.name = "Bottom"
	bottom.position = Vector3(0, valve_stub_len + bottom_height / 2.0, 0)
	model.add_child(bottom)

	# Main cylindrical body
	var body = _make_cylinder(body_radius, body_height)
	body.name = "Body"
	body.position = Vector3(0, valve_stub_len + bottom_height + body_height / 2.0, 0)
	model.add_child(body)

	# Dished top
	var dish_mesh = CylinderMesh.new()
	dish_mesh.top_radius = body_radius * 0.25
	dish_mesh.bottom_radius = body_radius
	dish_mesh.height = dish_height
	dish_mesh.radial_segments = 24
	var dish = MeshInstance3D.new()
	dish.mesh = dish_mesh
	dish.material_override = _mat_stainless
	dish.name = "Dish"
	dish.position = Vector3(0, valve_stub_len + bottom_height + body_height + dish_height / 2.0, 0)
	model.add_child(dish)

	# Carbonation stone nub
	var carb = _make_cylinder(PIPE_RADIUS * 0.5, 0.04, _mat_stainless_dark)
	carb.rotation.z = PI / 2.0
	carb.position = Vector3(body_radius + 0.02, valve_stub_len + bottom_height + body_height * 0.2, 0)
	carb.name = "CarbStone"
	model.add_child(carb)

	# Legs
	var leg_offset = body_radius * 0.7
	var leg_height = 0.10
	var bt_leg_positions: Array = [
		Vector3(leg_offset, -leg_height / 2.0, leg_offset),
		Vector3(-leg_offset, -leg_height / 2.0, leg_offset),
		Vector3(leg_offset, -leg_height / 2.0, -leg_offset),
		Vector3(-leg_offset, -leg_height / 2.0, -leg_offset),
	]
	for leg_pos in bt_leg_positions:
		var leg = _make_cylinder(0.02, leg_height, _mat_stainless_dark)
		leg.position = leg_pos
		leg.name = "Leg"
		model.add_child(leg)

	model.port_positions = [Vector3(0, 0, 0)]
	model.port_directions = [Vector3(0, -1, 0)]

# ─── Generic Pipe (fallback) ──────────────────────────────────────────

static func _build_generic_pipe(model: Part3DModel) -> void:
	var length: float = 0.30
	var pipe = _make_cylinder(PIPE_RADIUS, length)
	pipe.rotation.z = PI / 2.0
	model.add_child(pipe)

	_add_triclamp_flange(model, Vector3(-length / 2.0, 0, 0), Vector3(-1, 0, 0))
	_add_triclamp_flange(model, Vector3(length / 2.0, 0, 0), Vector3(1, 0, 0))

	model.port_positions = [
		Vector3(-length / 2.0, 0, 0),
		Vector3(length / 2.0, 0, 0),
	]
	model.port_directions = [
		Vector3(-1, 0, 0),
		Vector3(1, 0, 0),
	]

# ─── Mesh Helpers ──────────────────────────────────────────────────────

static func _make_cylinder(radius: float, height: float,
		mat: StandardMaterial3D = null) -> MeshInstance3D:
	var mesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mesh.rings = 1

	var inst = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat if mat else _mat_stainless
	inst.name = "Cyl"
	return inst

static func _make_sphere(radius: float,
		mat: StandardMaterial3D = null) -> MeshInstance3D:
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8

	var inst = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat if mat else _mat_stainless
	inst.name = "Sphere"
	return inst

## Add a tri-clamp flange ring at a port position.
## The ring is a short, wider cylinder perpendicular to the pipe.
static func _add_triclamp_flange(model: Node3D, pos: Vector3, direction: Vector3) -> void:
	var flange = _make_cylinder(TRICLAMP_RADIUS, TRICLAMP_WIDTH, _mat_triclamp)

	# Orient the flange so its flat face is perpendicular to the port direction
	if abs(direction.x) > 0.5:
		flange.rotation.z = PI / 2.0
	elif abs(direction.z) > 0.5:
		flange.rotation.x = PI / 2.0
	# Y direction: default orientation is fine

	flange.position = pos
	flange.name = "TriClamp"
	model.add_child(flange)

## Add a smaller ring (gasket ring at glass boundaries, etc.)
static func _add_triclamp_ring(model: Node3D, pos: Vector3) -> void:
	var ring = _make_cylinder(PIPE_RADIUS * 1.2, 0.012, _mat_triclamp)
	ring.rotation.z = PI / 2.0
	ring.position = pos
	ring.name = "GasketRing"
	model.add_child(ring)
