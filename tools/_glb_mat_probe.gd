# Prints the materials inside a GLB (name, class, albedo, roughness, metallic):
#   Godot --headless --path . -s res://tools/_glb_mat_probe.gd -- res://assets/heights_campus/new/stadium.glb
extends SceneTree
func _initialize() -> void:
	var path : String = OS.get_cmdline_user_args()[0]
	var n : Node = (load(path) as PackedScene).instantiate()
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m : Mesh = (mi as MeshInstance3D).mesh
		for i in m.get_surface_count():
			var mat = m.surface_get_material(i)
			if mat is BaseMaterial3D:
				print("%s[%d] %s %s albedo=%s rough=%.2f metal=%.2f tex=%s" % [mi.name, i, mat.resource_name, mat.get_class(), mat.albedo_color, mat.roughness, mat.metallic, mat.albedo_texture != null])
	n.free()
	quit()
