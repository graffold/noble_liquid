# yard_season.gd — the brewery yard (outside.tscn, World/YardSeason) has the same seasons
# as the forest: the same light, snowfall / petals / fireflies / leaves (forest_season.gd),
# the same snow, and the same boot prints (WearLayer.draw_print).
# The grass is WatershedView, the roofs BreweryExterior; this does the rest.
extends Node2D

const VIEW_SCALE := 3.8          # the forest camera (1.6) over the yard's (0.42)
const PRINT_GAP := 28.0          # as in the forest
## Flat ground that snow settles on.
const PAVED: Array = ["Paved", "BusStopPad", "Parking/ParkLot", "Parking/Driveway", "Building/Sidewalk", "MaltHouse/Sidewalk",
		"Pelletizer/Sidewalk", "Distillery/Sidewalk", "SourWarehouse/Sidewalk", "Forest/Sidewalk", "Forest/Trail", "Cave/Sidewalk", "CaveClearing",
		"LeftStreetPave", "BottomStreetPave", "Bridge", "Nursery/GreenhouseArt"]

var _snowy := false
var _last := Vector2.INF
var _air: Node2D = null

func _ready() -> void:
	_apply.call_deferred()
	var wm = get_node_or_null("/root/WeatherManager")
	if wm:
		wm.weather_changed.connect(func(_c): _apply())

func _apply() -> void:
	_snowy = BreweryVenue.snow_today(self) > 0.0
	var world := get_parent() as Node2D
	if _air:
		_air.queue_free()
	_air = load("res://scripts/forest/forest_season.gd").new()
	world.add_child(_air)
	_air.setup(world, ForestGround._season(), _snowy, VIEW_SCALE)
	var mat: ShaderMaterial = null
	if _snowy:
		mat = ShaderMaterial.new()
		mat.shader = load("res://scripts/forest/snow_dust.gdshader")
		mat.set_shader_parameter("amount", _air.SNOW_ON_THINGS)
	for p in PAVED:
		var n := world.get_node_or_null(p) as CanvasItem
		if n:
			n.material = mat
	queue_redraw()

func _physics_process(_delta: float) -> void:
	if not _snowy:
		return
	var player := get_node_or_null("../Player") as Node2D
	var ts = get_node_or_null("/root/TrailState")
	if player == null or ts == null:
		return
	var pp := player.global_position
	if _last == Vector2.INF or pp.distance_to(_last) > PRINT_GAP * 6.0:   # just arrived / a door moved you
		_last = pp
	elif pp.distance_to(_last) > PRINT_GAP:
		ts.add_yard_print(pp, (pp - _last).normalized())
		_last = pp
		queue_redraw()

func _draw() -> void:
	var ts = get_node_or_null("/root/TrailState")
	if ts == null or not _snowy:
		return
	for sp in ts.yard_prints:
		WearLayer.draw_print(self, sp)
