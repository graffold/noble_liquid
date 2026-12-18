# Windowed stills of New Heights + a frame-rate sample at the van:  Godot --path . -s res://tools/_nh_shot.gd
extends SceneTree
const OUT := "C:/Users/lsosb/AppData/Local/Temp/claude/4defce1c051d3681/45b38589-cb90-4669-86c0-787341fef3d9/scratchpad/nh_game/"
var s; var f := 0; var cam: Camera3D; var shots := []; var k := 0; var fps := []
func _initialize():
	DirAccess.make_dir_recursive_absolute(OUT)
	root.size = Vector2i(1600, 900)
	s = load("res://scenes/new_heights.tscn").instantiate(); root.add_child(s)
func _stop(name):
	for st in s.data["stops"]:
		if st["name"] == name: return st
	for st in s.data["taprooms"]:
		if st["name"] == name: return st
func _street(name, far := 16.0, up := 3.0, side := 8.0):
	var st = _stop(name); var p = Vector3(st["pos"][0], 0, st["pos"][1]); var o = Vector3(st["out"][0], 0, st["out"][1]); var t = Vector3(-o.z, 0, o.x)
	var gy = s._ground_y(p.x + o.x * far, p.z + o.z * far)
	return [name, p + o * far + t * side + Vector3(0, gy + up, 0), p + Vector3(0, gy + 4, 0)]
func _process(_d):
	f += 1
	if f == 30:
		shots = [["aerial", Vector3(60, 1100, 1300), Vector3(40, 0, -20)]]
		for n in ["The Steeple Tavern", "The Vault", "The Foundry", "Hill Park Farmers' Market", "Church Hill Taproom", "Scott's Taproom"]:
			shots.append(_street(n))
		shots.append(_street("Bluffside Stadium Concessions", 60.0, 20.0, 30.0))
		cam = Camera3D.new(); cam.near = 0.5; cam.far = 5000; cam.fov = 60; s.add_child(cam)
	if f == 40:   # van chase view + fps first
		pass
	if f >= 140 and f < 340:
		fps.append(Engine.get_frames_per_second())
		if f == 60: Input.action_press("gas")
	if f == 340:
		Input.action_release("gas")
		var img = root.get_texture().get_image(); img.save_jpg(OUT + "chase.jpg", 0.85)
		fps.sort(); print("[shot] van fps median ", fps[fps.size() / 2], " min ", fps[0])
		cam.current = true
	if f > 340 and (f - 340) % 25 == 0:
		if k > 0:
			var img = root.get_texture().get_image(); img.save_jpg(OUT + shots[k - 1][0].replace(" ", "_").replace("'", "") + ".jpg", 0.85)
		if k >= shots.size():
			print("[shot] done"); return true
		cam.global_position = shots[k][1]; cam.look_at(shots[k][2]); k += 1
	return false
