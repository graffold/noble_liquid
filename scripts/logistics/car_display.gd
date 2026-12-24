# car_display.gd — a delivery car to LOOK at, not drive.
#
# Builds the real DeliveryVan3D (same model, paint and pallet spots as the drive), then
# switches off everything that only matters on the road: physics, camera, dash gauges.
# Used by the car picker (CarSelectScreen) and the pallet packer (PalletStackView), so a
# car always looks the same in a menu as it does on the street.
#
#   var car = CarDisplay.make(parent, "Velvet Bubble")   # null if there's no such car
#   CarDisplay.make_see_through(car, 0.3)                 # ghost it
class_name CarDisplay

const VDB := preload("res://scripts/data/delivery_vehicle_database.gd")

# Draw order for a see-through car: after every other see-through thing (0), so the
# packer's drop outline and case logos still show through the bodywork.
const PRIORITY_DEPTH := 10
const PRIORITY_PAINT := 11

static func make(parent: Node, car_name: String) -> DeliveryVan3D:
	if VDB.find(car_name) == null:
		return null
	var van := DeliveryVan3D.new()
	van.vehicle = DeliveryVehicle.new(car_name)
	van.process_mode = Node.PROCESS_MODE_DISABLED
	van.collision_layer = 0
	van.collision_mask = 0
	parent.add_child(van)            # _ready builds the car
	van._camera.current = false      # the menu has its own camera
	van.gauge.get_parent().queue_free()
	for m in van._load_markers:      # the green "load goes here" box
		m.transparency = 1.0
		m.mesh = null
	return van

## Height of the pallet floor above the road, in the car's own space.
static func bed_y(van: DeliveryVan3D) -> float:
	return van._body.position.y + van._bed_y

## Turn the whole car into see-through glass. Only its nearest surface is drawn (a hidden
## pass fills the depth first), so you don't see seats and engine through each other.
## Call it before render_cargo(): cargo added later stays solid.
static func make_see_through(node: Node, alpha: float) -> void:
	if node.is_in_group(DeliveryVan3D.CarLights.GROUP):
		node.hide()                  # no lights on glass
		return
	if node is MeshInstance3D and node.mesh != null and not node is CPUParticles3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s) as BaseMaterial3D
			if src != null and src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and src.albedo_color.a <= 0.01:
				continue             # a part the game already hides (the model's own pallet)
			var paint: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
			if src == null:
				paint.albedo_color = Color(0.2, 0.2, 0.22)
			paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			paint.albedo_color.a = alpha
			paint.clearcoat_enabled = false
			paint.next_pass = null       # no shine on glass (DeliveryVan3D._shine)
			paint.render_priority = PRIORITY_PAINT
			var depth := StandardMaterial3D.new()
			depth.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			depth.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			depth.albedo_color = Color(0, 0, 0, 0)
			depth.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
			depth.cull_mode = paint.cull_mode
			depth.render_priority = PRIORITY_DEPTH
			depth.next_pass = paint
			mi.set_surface_override_material(s, depth)
	for c in node.get_children():
		make_see_through(c, alpha)
