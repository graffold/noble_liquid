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

## While it's raining the ground looks at least this wet (0..1): damp grass and a few
## small puddles, never ponds. The water itself drains within the hour.
const RAINY_LOOK := 0.68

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
	season_look(_mat, ForestGround._season())
	var r := Rect2(grass.position, grass.size)
	_mat.set_shader_parameter("rect_origin", r.position)
	_mat.set_shader_parameter("rect_size", r.size)
	if _mgr:
		_mat.set_shader_parameter("grid_origin", _mgr.ORIGIN)
		_mat.set_shader_parameter("cell_px", float(_mgr.CELL_PX))
		_mat.set_shader_parameter("grid_size", Vector2(_mgr.COLS, _mgr.ROWS))
		_mat.set_shader_parameter("max_tier", float(_mgr.MAX_TIER))
	grass.material = _mat

## The forest's meadow, in the same season colours: walking from the yard into the woods
## the grass doesn't change.
static func season_look(mat: ShaderMaterial, season: int) -> void:
	mat.set_shader_parameter("meadow_tex", load("res://assets/forest/floors/floor_meadow.png"))
	mat.set_shader_parameter("meadow", 1.0)
	mat.set_shader_parameter("season_tint", ForestGround.FLOOR_TINT["meadow"][clampi(season, 0, 3)])
	mat.set_shader_parameter("frost", 1.0 if season == 0 else 0.0)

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
	var least: float = RAINY_LOOK if wm != null and int(wm.condition) == int(wm.Condition.RAINY) else 0.0
	var vis_max: float = float(_mgr.WATER_VIS_MAX)
	var tiers: float = float(_mgr.MAX_TIER)
	for r in rows:
		for c in cols:
			var e := float(_mgr.elevation_at(c, r)) / tiers
			var wv := 0.0 if dry else clampf(maxf(float(_mgr.water_at(c, r)) / vis_max, least), 0.0, 1.0)
			var tr := 1.0 if bool(_mgr.is_trench(c, r)) else 0.0
			_img.set_pixel(c, r, Color(e, wv, tr, 1.0))
	_mat.set_shader_parameter("snow", BreweryVenue.snow_today(self))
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
