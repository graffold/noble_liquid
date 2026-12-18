# Stills of the delivery invoice book + overhead arrow + GPS phone in the Heights zone (needs a window):
#   Godot --path . -s res://tools/_invoice_shot.gd -- out=<dir>
# Fakes a Tuesday 10 AM with five loaded Heights stops (cases + kegs) so the book has pages.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f : int = 0
var _step : int = 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _setup() -> void:
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 1; tm.day = 2; tm.hour = 10
	tm.minute_of_day = 600.0
	tm._day_timer = (10.0 / 24.0) * tm.REAL_SECONDS_PER_DAY
	var gm = root.get_node("GameManager")
	gm.brewery_name = "Liquid Bliss"
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	var orders := [["The Tap List", "craft_bar", 2, 1.0], ["Stadium Beer Depot", "bottle_shop", 10, 0.0],
		["Campus Pub", "pub", 0, VenueAccounts.SIXTEL_BBL], ["The Foundry", "dive_bar", 3, 0.5], ["Mama Rosa's", "restaurant", 4, 0.0]]
	for o in orders:
		var s := { "venue_id": "the_heights:" + str(o[0]).to_lower().replace(" ", "_"), "name": o[0], "borough": "the_heights",
			"type": o[1], "day": 1, "beer": "Haze Craze" if o[1] != "bottle_shop" else "Bluff Line Pilsner",
			"cases": o[2], "bbl": o[3], "status": "loaded", "late": false }
		dr.stops.append(s)
		dr.ensure_invoice(s, int(o[2]) if o[1] != "bottle_shop" else 0)
	_scene = load("res://scenes/heights_campus.tscn").instantiate()
	root.add_child(_scene)

func _shot(name: String) -> void:
	root.get_texture().get_image().save_png(OUT + name + ".png")
	print("[shot] ", name)

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_setup()
		return false
	var rd = _scene.get_node_or_null("DeliveryRoute")
	match _f:
		36:
			var c := Camera3D.new()
			_scene.add_child(c)
			var a: Vector3 = rd._arrow.global_position
			c.position = a + Vector3(0, 14, 0.01)
			c.look_at(a, Vector3.UP)
			c.current = true
			set_meta("topcam", c)
		38:
			_shot("inv_0_arrow_top")
			get_meta("topcam").queue_free()
		40:
			print("[route] pages=", rd._book.pages.size() if rd else -1)
			_shot("inv_1_small")
		45:
			Input.action_press("invoice_raise")
		70:
			_shot("inv_2_raised")
		72:
			rd._book.flip(1)
		76:
			_shot("inv_3_flipping")
		100:
			_shot("inv_4_page2")
		102:
			rd._book.flip(2)
			Input.action_release("invoice_raise")
		130:
			_shot("inv_5_small_page4")
		132:
			rd._phone.open()
		140:
			_shot("inv_6_phone")
			rd._phone.close()
		150:
			return true
	return false
