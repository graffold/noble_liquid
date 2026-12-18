extends SceneTree
# Headless: WRX (Scoobaru STu) real windows — glass surfaces must be alpha-transparent, paint must stay TOON.
var _van = null
var _f := 0
func _initialize() -> void:
	_van = DeliveryVan3D.new()
	_van.vehicle = DeliveryVehicle.new("Scoobaru STu")
	get_root().add_child(_van)
func _walk(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m = mi.get_active_material(s)
			if m is StandardMaterial3D:
				var rn := String(m.resource_name).to_lower()
				if rn.contains("glass") or rn.contains("paint"):
					print("[GLASS] ", mi.name, " / ", m.resource_name, " transp=", m.transparency, " alpha=", snappedf(m.albedo_color.a, 0.01), " diffuse=", m.diffuse_mode)
	for c in n.get_children(): _walk(c)
func _process(_d: float) -> bool:
	_f += 1
	if _f == 4:
		print("[GLASS] finish=", _van.vehicle.spec().paint_finish)
		_walk(_van)
		quit()
	return false
