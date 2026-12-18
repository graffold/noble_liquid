# NUMBERS options screenshot test (windowed):
#   Godot --path . -s res://tools/_gauge_menu_shot.gd -- <out_prefix>
extends SceneTree
var _s = null
var _f := 0
var _out := "user://gmenu"
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0: _out = a[0]
	var hop := LiveryDesign.new_shape("hop")
	hop["color"] = "f2b632ff"; hop["size_x"] = 0.55; hop["size_y"] = 0.55; hop["v"] = 0.42
	var txt := LiveryDesign.new_text("LIQUID BLISS", 34.0)
	txt["v"] = 0.82
	var gm = root.get_node("GameManager")
	gm.brewery_logo = {"transparent_bg": true, "elements": [hop, txt]}
	gm.gauge_style = {}
	_s = load("res://scenes/delivery_test_track_3d.tscn").instantiate()
	root.add_child(_s)
func _shot(tag: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("%s_%s.png" % [_out, tag])
func _process(_d: float) -> bool:
	_f += 1
	if _f == 5: _s._on_pack_cancelled()
	if _f == 40:
		_s._toggle_pause()
		var box = _s._resume_btn.get_parent()
		_s._open_gauge_style(box)
	if _f == 100: _shot("menu")
	if _f == 110:
		var gm = root.get_node("GameManager")
		gm.gauge_style = {"num_color": "b45cff", "num_font": "digital", "num_size": "large", "units": "kmh", "speedo_max": "300"}
	if _f == 150: _shot("menu_digital")
	if _f == 152: root.get_node("GameManager").gauge_style = {"num_color": "ff9a1f", "num_font": "sport", "num_size": "normal", "units": "mph", "speedo_max": "auto"}
	if _f == 158: _shot("menu_sport")
	if _f == 159: root.get_node("GameManager").gauge_style = {"num_color": "ffffff", "num_font": "racing", "num_size": "small", "units": "mph", "speedo_max": "200"}
	if _f == 160:
		var ev := InputEventAction.new()
		ev.action = "pause"
		ev.pressed = true
		Input.parse_input_event(ev)
	if _f == 166:
		pass
		print("[gmenu] panels left: %d  paused=%s" % [_s._pause_layer.get_children().filter(func(n): return n is GaugeStylePanel).size(), paused])
		_s._toggle_pause()
	if _f == 200:
		_shot("dash_racing")
		print("[gmenu] style saved: ", root.get_node("GameManager").gauge_style)
		return true
	return false
