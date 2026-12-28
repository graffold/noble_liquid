# equipment_ghost.gd
# Builds a full visual clone of a tank / fixture / brewhouse for placement
# preview. Copies sprites (FV legs, ports, art), polygons, labels, and child
# transforms — including rotation — and strips physics, colliders, and scripts
# so the ghost cannot collide or run gameplay while dragging.
class_name EquipmentGhost
extends RefCounted

const SKIP_NAMES := [
	"Col", "InteractArea", "FermentorInteractArea", "SiteInteract",
	"MoveInputCatcher", "VesselGhost", "WalkCore", "TankShadow",
]

## Clone every visible CanvasItem under `src` into `dst`. Returns how many
## visual nodes were copied. `dst` itself is a plain Node2D with no script.
static func clone_visuals(src: Node, dst: Node2D) -> int:
	if src == null or dst == null:
		return 0
	return _clone_children(src, dst)

static func _clone_children(src: Node, dst: Node2D) -> int:
	var copied := 0
	for child in src.get_children():
		if child == null or not is_instance_valid(child):
			continue
		if str(child.name) in SKIP_NAMES:
			continue
		if child is CollisionShape2D or child is CollisionPolygon2D:
			continue
		if child is Area2D:
			continue
		if child is Timer or child is CanvasLayer:
			continue
		if child is Sprite2D:
			var spr := _copy_sprite(child as Sprite2D)
			dst.add_child(spr)
			copied += 1
			copied += _clone_children(child, spr)
			continue
		if child is Polygon2D:
			var poly_src := child as Polygon2D
			if not poly_src.visible:
				continue
			var poly := Polygon2D.new()
			poly.name = poly_src.name
			poly.polygon = poly_src.polygon
			poly.uv = poly_src.uv
			poly.color = poly_src.color
			poly.texture = poly_src.texture
			poly.position = poly_src.position
			poly.rotation = poly_src.rotation
			poly.scale = poly_src.scale
			poly.z_index = poly_src.z_index
			dst.add_child(poly)
			copied += 1
			continue
		if child is Line2D:
			var line_src := child as Line2D
			if not line_src.visible:
				continue
			var line := Line2D.new()
			line.name = line_src.name
			line.points = line_src.points
			line.width = line_src.width
			line.default_color = line_src.default_color
			line.position = line_src.position
			line.rotation = line_src.rotation
			line.z_index = line_src.z_index
			dst.add_child(line)
			copied += 1
			continue
		if child is ColorRect:
			var cr := child as ColorRect
			if not cr.visible:
				continue
			if cr.color.a < 0.02 or cr.self_modulate.a < 0.02:
				continue
			var copy := ColorRect.new()
			copy.name = cr.name
			copy.position = cr.position
			copy.size = cr.size
			copy.color = cr.color
			copy.rotation = cr.rotation
			copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dst.add_child(copy)
			copied += 1
			continue
		if child is Label:
			var lb := child as Label
			if not lb.visible:
				continue
			var lab := Label.new()
			lab.name = lb.name
			lab.text = lb.text
			lab.position = lb.position
			lab.size = lb.size
			lab.horizontal_alignment = lb.horizontal_alignment
			lab.add_theme_font_size_override("font_size", lb.get_theme_font_size("font_size"))
			lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dst.add_child(lab)
			copied += 1
			continue
		if child is Node2D:
			var n2 := child as Node2D
			var wrap := Node2D.new()
			wrap.name = n2.name
			wrap.position = n2.position
			wrap.rotation = n2.rotation
			wrap.scale = n2.scale
			wrap.z_index = n2.z_index
			wrap.z_as_relative = n2.z_as_relative
			dst.add_child(wrap)
			copied += _clone_children(n2, wrap)
			continue
		# Non-spatial children (interaction scripts, etc.) are skipped so the
		# ghost never runs gameplay.
	return copied

static func _copy_sprite(src: Sprite2D) -> Sprite2D:
	var spr := Sprite2D.new()
	spr.name = src.name
	spr.texture = src.texture
	spr.centered = src.centered
	spr.offset = src.offset
	spr.position = src.position
	spr.rotation = src.rotation
	spr.scale = src.scale
	spr.flip_h = src.flip_h
	spr.flip_v = src.flip_v
	spr.z_index = src.z_index
	spr.texture_filter = src.texture_filter
	spr.visible = src.visible
	# Drop paint / hole shaders so the placement tint reads clearly.
	spr.material = null
	# …except on a tank seen from further overhead: its paint shader is what tips it.
	var mat := src.material as ShaderMaterial
	if mat != null and mat.shader == TankPaint.SHADER and TankView.lean < 1.0:
		spr.material = mat.duplicate()
		spr.material.set_shader_parameter("ghost", true)
		spr.material.set_shader_parameter("has_passes", false)     # plain steel, no paint
		for p in ["see", "hole_radius"]:
			spr.material.set_shader_parameter(p, 0.0)
	return spr

## Tint the whole ghost green (valid) or red (invalid), translucent.
static func tint(root: CanvasItem, valid: bool) -> void:
	if root == null:
		return
	root.modulate = Color(0.30, 0.85, 0.35, 0.55) if valid else Color(0.90, 0.25, 0.22, 0.55)

## Disable processing on the ghost tree so cloned nodes cannot tick gameplay.
static func disarm(root: Node) -> void:
	if root == null:
		return
	root.process_mode = Node.PROCESS_MODE_DISABLED
	root.set_script(null)
	for c in root.get_children():
		disarm(c)
