# gouache_look.gd
# Swaps a subtree's materials to the storybook-gouache shader (and back).
# Characters: worksuit repainted two-tone, hair cards painted flat with an alpha
# cut-out, see-through parts (eye corneas) left alone. Equipment/room: every
# StandardMaterial3D becomes gouache, steel gets the extra highlight band.
class_name GouacheLook
extends RefCounted

const SHADER := preload("res://shaders/gouache.gdshader")
const OUTLINE := preload("res://shaders/gouache_outline.gdshader")

## Global toggle ([G] in the 3D brewery). New bodies read it when they load.
static var enabled := true

## Flat paint per MakeHuman hairstyle (matched against the mesh name).
const HAIR := {
	"short04": Color(0.09, 0.055, 0.035),
	"ponytail01": Color(0.36, 0.20, 0.08),
	"short02": Color(0.14, 0.08, 0.045),
	"bob02": Color(0.24, 0.09, 0.05),
	"short01": Color(0.03, 0.02, 0.015),
}

static func apply(root: Node, outline_width: float = 0.006) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		if mi.material_override != null:
			var g = _convert(mi, mi.material_override, outline_width)
			if g != null:
				if not mi.has_meta("gq_override"):
					mi.set_meta("gq_override", mi.material_override)
				mi.material_override = g
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.get_active_material(s)
			var g = _convert(mi, src, outline_width)
			if g == null:
				continue
			if not mi.has_meta("gq_s%d" % s):
				mi.set_meta("gq_s%d" % s, mi.get_surface_override_material(s))
			mi.set_surface_override_material(s, g)

## Put the original materials back.
static func revert(root: Node) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.has_meta("gq_override"):
			mi.material_override = mi.get_meta("gq_override")
			mi.remove_meta("gq_override")
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			if mi.has_meta("gq_s%d" % s):
				mi.set_surface_override_material(s, mi.get_meta("gq_s%d" % s))
				mi.remove_meta("gq_s%d" % s)

static func _convert(mi: MeshInstance3D, src: Material, outline_width: float) -> ShaderMaterial:
	if src is ShaderMaterial and (src as ShaderMaterial).shader == SHADER:
		return null
	var tex: Texture2D = null
	var col := Color.WHITE
	var is_metal := false
	var see_through := false
	if src is BaseMaterial3D:
		var b := src as BaseMaterial3D
		tex = b.albedo_texture
		col = b.albedo_color
		is_metal = b.metallic > 0.5
		see_through = b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		if b.emission_enabled and b.emission_energy_multiplier > 1.0:
			return null   # light strips / screens keep glowing
	var nm := String(mi.name).to_lower()
	var hair_col = null
	for k in HAIR:
		if nm.contains(k):
			hair_col = HAIR[k]
	var cut := hair_col != null or nm.contains("eyebrow") or nm.contains("eyelash")
	# The MPFB GLBs flag nearly every material as alpha-blended, so only the eyes
	# (glossy see-through cornea shell) keep their original material.
	if see_through and (nm.contains("high-poly") or nm.contains("eye") and not cut):
		return null
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("has_tex", tex != null)
	m.set_shader_parameter("albedo_col", hair_col if hair_col != null else col)
	m.set_shader_parameter("flat_color", hair_col != null)
	m.set_shader_parameter("alpha_cut", cut)
	m.set_shader_parameter("two_tone", nm.contains("worksuit"))
	m.set_shader_parameter("metal", is_metal)
	if not cut and outline_width > 0.0:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE
		o.set_shader_parameter("width", outline_width)
		m.next_pass = o
	return m
