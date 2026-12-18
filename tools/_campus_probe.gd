# Headless smoke test for the Bluffside College driving zone:
#   Godot --headless --path . -s res://tools/_campus_probe.gd
extends SceneTree

var _scene = null
var _frames : int = 0

func _initialize() -> void:
	var ps = load("res://scenes/heights_campus.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)

func _process(_dt: float) -> bool:
	_frames += 1
	var van = _scene._van
	if _frames == 2:
		var n_mesh := 0
		for c in _scene.get_children():
			if c is Node3D and c.get_child_count() > 0 and not (c is StaticBody3D):
				n_mesh += 1
		print("[probe] children=", _scene.get_child_count(), " road segs=", _scene._segs.size(), " pads=", _scene._pads.size(), " start=", _scene._start)
	if van and _frames in [5, 60, 120, 240]:
		print("[probe] f%d van pos=%s ground=%.2f on_grass=%s" % [_frames, van.position, _scene._hworld(van.position.x, van.position.z), van.on_grass])
	if _frames == 130 and van:
		Input.action_press("gas")                     # drive forward for a bit
	if _frames == 240:
		Input.action_release("gas")
		# rays down at each building centre: is the model there?
		var space = _scene.get_world_3d().direct_space_state
		for name in _scene._pads:
			var pad = _scene._pads[name]
			var c := Vector2.ZERO
			var k := 0
			for poly in pad["polys"]:
				for q in poly:
					c += q; k += 1
			c /= maxf(k, 1)
			var w = _scene._w(c.x, c.y)
			var q2 = PhysicsRayQueryParameters3D.create(Vector3(w.x, 200, w.y), Vector3(w.x, -100, w.y))
			var hit = space.intersect_ray(q2)
			print("[probe] %-22s pad h=%.1f  ray hit y=%s" % [name, pad["h"], (str(snappedf(hit.position.y, 0.1)) if hit else "NONE")])
		return true
	return false
