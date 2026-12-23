# room_floor.gd — lays a Blender-rendered floor tile (assets/floors/) over a room's
# flat Floor rect, the way the sour warehouse does: one 400 px tile = 12 ft, drawn at
# half scale and repeated. An optional inlay (a round mosaic, say) sits on top of it.
# Floors are quiet on purpose, so the machines in the room stand out.
#   RoomFloor.lay($World, "lab_octagon_dot")
#   RoomFloor.lay($World, "pel_terrazzo", "hop_medallion", Vector2(640, 835))
class_name RoomFloor
extends RefCounted

const DIR := "res://assets/floors/"

## Puts the tile under everything in `world`, over its "Floor" ColorRect (same rect).
## Returns the tile node, or null if the art or the Floor rect is missing.
static func lay(world: Node, floor_name: String, inlay := "", inlay_at := Vector2.ZERO) -> TextureRect:
	if world == null:
		return null
	var base := world.get_node_or_null("Floor") as ColorRect
	var path := DIR + floor_name + ".png"
	if base == null or not ResourceLoader.exists(path):
		return null
	var tile := TextureRect.new()
	tile.name = "FloorTile"
	tile.texture = load(path)
	tile.stretch_mode = TextureRect.STRETCH_TILE
	tile.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.position = base.position
	tile.size = base.size * 2.0            # rendered at 2x: draw at half scale
	tile.scale = Vector2(0.5, 0.5)
	tile.z_index = base.z_index
	var art: Sprite2D = null
	if inlay != "" and ResourceLoader.exists(DIR + inlay + ".png"):
		art = Sprite2D.new()
		art.name = "FloorInlay"
		art.texture = load(DIR + inlay + ".png")
		art.position = inlay_at
		art.scale = Vector2(0.5, 0.5)
		art.z_index = base.z_index
	# A room may still be adding its children when it calls this: attach after that.
	_attach.bind(world, base, tile, art).call_deferred()
	return tile

static func _attach(world: Node, base: CanvasItem, tile: TextureRect, art: Sprite2D) -> void:
	if not is_instance_valid(world) or not is_instance_valid(base):
		return
	world.add_child(tile)
	world.move_child(tile, base.get_index() + 1)
	if art:
		world.add_child(art)
		world.move_child(art, tile.get_index() + 1)
