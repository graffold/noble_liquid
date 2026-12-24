# blank_square_flash.gd — the slow pulse on building squares the player hasn't filled
# in yet: the floor flashes while it has no floor, the outer edges while they have no
# walls. Used outside (watershed_editor.gd) and inside (building_interior.gd).
extends Node2D

const PERIOD := 2.6        # seconds per slow flash
const WALL_W := 12.0

var building := ""
var cell_rect: Callable    # square (Vector2i) -> Rect2 in this scene

var _grid
var _t := 0.0

func _ready() -> void:
	_grid = get_node("/root/SiteGrid")
	_grid.changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	visible = not _grid.blank_squares(building).is_empty()
	set_process(visible)
	queue_redraw()

func _process(delta: float) -> void:
	_t = fmod(_t + delta, PERIOD)
	modulate.a = 0.5 - 0.5 * cos(TAU * _t / PERIOD)

func _draw() -> void:
	for cell in _grid.blank_squares(building):
		if _grid.is_floor_blank(building, cell):
			draw_rect(cell_rect.call(cell), Color(NLStyle.GOLD, 0.6))
	for edge in _grid.expansion_perimeter(building):
		if not _grid.is_wall_blank(building, edge.cell):
			continue
		var r: Rect2 = cell_rect.call(edge.cell)
		var d: Vector2i = edge.dir
		var bar := Rect2(r.position, Vector2(WALL_W, r.size.y) if d.x != 0 else Vector2(r.size.x, WALL_W))
		if d.x > 0:
			bar.position.x = r.end.x - WALL_W
		elif d.y > 0:
			bar.position.y = r.end.y - WALL_W
		draw_rect(bar, NLStyle.WORT)
