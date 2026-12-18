# Gauge screenshot test: drive on the drag strip, print the sim each second, save PNGs.
#   Godot --path . -s res://tools/_gauge_shot.gd -- <vehicle_index> <out_prefix>
extends SceneTree
var _s = null
var _f := 0
var _idx := 0
var _out := "user://gauge"
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0: _idx = int(a[0])
	if a.size() > 1: _out = a[1]
	if "logo" in a:      # fake a player-made brewery logo to test the speedo face
		var hop := LiveryDesign.new_shape("hop")
		hop["color"] = "f2b632ff"; hop["size_x"] = 0.55; hop["size_y"] = 0.55; hop["v"] = 0.42
		var txt := LiveryDesign.new_text("LIQUID BLISS", 34.0)
		txt["v"] = 0.82
		root.get_node("GameManager").brewery_logo = {"transparent_bg": true, "elements": [hop, txt]}
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
func _physics_process(_d: float) -> bool:
	_f += 1
	if _f == 5:
		_s._on_pack_cancelled()
	if _f == 8:
		_s._vehicle_index = _idx
		_s._toggle_drag()
		_s._spawn_van()
	if _f == 60: Input.action_press("gas")
	var v = _s.get("_van")
	if v and v.gauge and _f % 30 == 0 and _f > 50:
		var g = v.gauge
		print("[gauge] t=%.1f mph=%.0f gear=%d rpm=%.0f psi=%.1f" % [(_f - 60) / 60.0, v.velocity.length() * 2.23694, g.gear, g.rpm, g.boost_psi])
	for shot in [130, 330, 600]:
		if _f == shot:
			var img := root.get_viewport().get_texture().get_image()
			img.save_png("%s_%d.png" % [_out, shot])
	if _f == 640:
		Input.action_release("gas")
	if _f == 700:
		var img2 := root.get_viewport().get_texture().get_image()
		img2.save_png("%s_lift.png" % _out)
		return true
	return false
