# watershed_view.gd — renders the WatershedManager grid on the outside map.
#
# The ground itself is a shader on World/Grass (shaders/outside_ground.gdshader):
# this node packs the coarse grid into a tiny data texture (R = elevation,
# G = water, B = trench) and hands it to the shader, which smooths it into rolling
# hills with hillshade + contours, wet mud, puddles and muddy trench channels.
# While the player is out here it nudges the sim a few times a second, so puddles
# visibly creep downhill and drain into the creek — only the 20×7 texture changes.
# The flat placeholder farm/hill rects are hidden: the real terrain shows instead.
# (Topographic View / Landscaping overlays still come from watershed_editor.gd.)
extends Node2D

const GROUND_SHADER := preload("res://shaders/outside_ground.gdshader")

## Paint the ground white on snow days. Off in the yard, so the grass always shows;
## the FEST held on your land turns it on.
var show_snow := false

var _mgr
var _t: float = 0.0
var _img: Image
var _tex: ImageTexture
var _mat: ShaderMaterial

func _ready() -> void:
	_mgr = get_node_or_null("/root/WatershedManager")
	if _mgr and _mgr.has_signal("changed"):
		_mgr.changed.connect(_push_data)
	_setup_ground()
	_hide_placeholders()
	_push_data()

func _setup_ground() -> void:
	var grass := get_node_or_null("../Grass") as ColorRect
	if grass == null:
		return
	_mat = ShaderMaterial.new()
	_mat.shader = GROUND_SHADER
	var r := Rect2(grass.position, grass.size)
	_mat.set_shader_parameter("rect_origin", r.position)
	_mat.set_shader_parameter("rect_size", r.size)
	if _mgr:
		_mat.set_shader_parameter("grid_origin", _mgr.ORIGIN)
		_mat.set_shader_parameter("cell_px", float(_mgr.CELL_PX))
		_mat.set_shader_parameter("grid_size", Vector2(_mgr.COLS, _mgr.ROWS))
		_mat.set_shader_parameter("max_tier", float(_mgr.MAX_TIER))
	grass.material = _mat

func _hide_placeholders() -> void:
	for p in ["../Farm/FarmFloor", "../Farm/HillArea", "../Farm/HillLbl"]:
		var n = get_node_or_null(p)
		if n is CanvasItem:
			(n as CanvasItem).visible = false

## Pack the grid into the data texture the ground shader reads.
func _push_data() -> void:
	if _mgr == null or _mat == null:
		return
	var cols: int = _mgr.COLS
	var rows: int = _mgr.ROWS
	if _img == null or _img.get_width() != cols or _img.get_height() != rows:
		_img = Image.create(cols, rows, false, Image.FORMAT_RGBA8)
	var wm := get_node_or_null("/root/WeatherManager")
	var dry: bool = wm != null and wm.fest_today()      # nobody holds a FEST in puddles (the farm keeps its water)
	var vis_max: float = float(_mgr.WATER_VIS_MAX)
	var tiers: float = float(_mgr.MAX_TIER)
	for r in rows:
		for c in cols:
			var e := float(_mgr.elevation_at(c, r)) / tiers
			var wv := 0.0 if dry else clampf(float(_mgr.water_at(c, r)) / vis_max, 0.0, 1.0)
			var tr := 1.0 if bool(_mgr.is_trench(c, r)) else 0.0
			_img.set_pixel(c, r, Color(e, wv, tr, 1.0))
	_mat.set_shader_parameter("snow", BreweryVenue.snow_today(self) if show_snow else 0.0)
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
		_mat.set_shader_parameter("data_tex", _tex)
	else:
		_tex.update(_img)

func _process(delta: float) -> void:
	if _mgr == null:
		return
	_t += delta
	if _t >= 0.35:
		_t = 0.0
		_mgr.step()   # emits `changed` → _push_data
