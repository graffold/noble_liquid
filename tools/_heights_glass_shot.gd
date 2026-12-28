# Street stills of the Heights landmarks, to look over their window glass (needs a window):
#   Godot --path . -s res://tools/_heights_glass_shot.gd -- <out dir> [plain] [only=Vault,library]
# "plain" leaves the ordinary dark windows in, for a before picture.
extends SceneTree

var _out := "user://heights_glass"
var _only := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			_only = a.substr(5)
		elif a != "plain":
			_out = a
	_run()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = Vector2i(960, 600)
	await process_frame
	var s = load("res://scenes/heights2.tscn").instantiate()
	root.add_child(s)
	for i in 5:
		await physics_frame
	s._van.queue_free()
	s.get_node("NhRouteDriver").queue_free()
	for layer in root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	s._set_taprooms(true)
	var cam := Camera3D.new()
	cam.near = 0.5
	cam.far = 1500.0
	cam.fov = 62.0
	s.add_child(cam)
	cam.current = true
	for spot in s.data["stops"] + s.data["taprooms"] + s.data["models"]:
		if _only != "" and not Array(_only.split(",")).any(func(k): return str(spot["name"]).contains(k)):
			continue
		var at := Vector3(spot["pos"][0], 0, spot["pos"][1])
		var out := Vector3(0, 0, 1).rotated(Vector3.UP, float(spot.get("yaw", 0.0)))
		var far := 45.0
		if spot.has("out"):
			out = Vector3(spot["out"][0], 0, spot["out"][1])
			far = 10.0
		var side := out.cross(Vector3.UP)
		cam.position = at + out * far + side * far * 0.45 + Vector3(0, far * 0.3, 0)
		cam.look_at(at - out * 3.0 + Vector3(0, 4.0, 0))
		for i in 4:
			await process_frame
		root.get_texture().get_image().save_jpg(_out.path_join(str(spot["name"]).replace(" ", "_").replace("'", "") + ".jpg"), 0.9)
	quit()
