# cellar_cone_field.gd — spawns a HEX-PACKED grid of CeilingCone nodes in the
# tank-farm cellar, packed tight to maximize tank volume in the footprint. One
# tunable place for density; later this is what maps 1:1 to the outdoor roof tanks.
extends Node2D

@export var cols: int = 6
@export var rows: int = 3
@export var spacing_x: float = 210.0
@export var spacing_y: float = 165.0
@export var origin: Vector2 = Vector2(260, 300)
@export var footprint_tiles: float = 4.0
@export var cone_len_ft: float = 7.0
@export var body_color: Color = Color(0.70, 0.73, 0.78)

func _ready() -> void:
	var id: int = 1
	for j in range(rows):
		var offset_row: bool = (j % 2) == 1
		var offx: float = spacing_x * 0.5 if offset_row else 0.0
		var n: int = cols - (1 if offset_row else 0)   # offset rows drop one to stay in bounds
		for i in range(n):
			var c := CeilingCone.new()
			c.name = "Cone%d" % id
			c.tank_id = id
			c.footprint_tiles = footprint_tiles
			c.cone_len_ft = cone_len_ft
			c.body_color = body_color
			var vis := ColorRect.new(); vis.name = "Visual"; vis.color = Color(0, 0, 0, 0); c.add_child(vis)
			var col := CollisionShape2D.new(); col.name = "Col"
			var rs := RectangleShape2D.new(); rs.size = Vector2(footprint_tiles * 50.0, 120.0); col.shape = rs
			c.add_child(col)
			c.position = origin + Vector2(offx + i * spacing_x, j * spacing_y)
			add_child(c)
			id += 1
