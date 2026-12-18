# Renders the route planner (RouteOrderOverlay) with the test manifest to user://route_order_shot.png.
#   Godot --path . -s res://tools/_route_order_shot.gd     (not headless — it needs to draw)
extends SceneTree
var _f := 0
var _ro: RouteOrderOverlay = null
func _initialize() -> void:
	_go.call_deferred()
func _go() -> void:
	await process_frame
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck.clear()
	dr.post_test_manifest()
	_ro = RouteOrderOverlay.new()
	root.add_child(_ro)
	var stops: Array = dr.open_book_stops()
	if OS.get_cmdline_user_args().has("all"):     # -- all : every drivable shop, to check the whole map
		stops = DeliveryRoutes.HEIGHTS_MAP_POS.keys().map(func(n): return { "name": n })
	_ro.open(stops)
	_ro._toggle(2)
	_ro._toggle(0)
	_ro._set_hi(1)
func _process(_d: float) -> bool:
	_f += 1
	if _f == 30:
		root.get_texture().get_image().save_png("user://route_order_shot.png")
		print("SHOT ", ProjectSettings.globalize_path("user://route_order_shot.png"))
		return true
	return false
