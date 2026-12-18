# Stills of a pallet delivery run in the Heights zone (needs a window):
#   Godot --path . -s res://tools/_delivery_shot.gd -- out=<dir>
# Fakes a Tuesday 10 AM with five loaded stops + the truck, packs the pallet in the packer, drives up to
# The Tap List (shop glow + pads), drops off (re-pack prompt) and shows the pink ticket.
extends SceneTree

var OUT := "user://"
var _scene = null
var _f : int = 0
var _t : int = 0          # frame the current step started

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
	var dr = root.get_node("DeliveryRoutes")
	dr.stops.clear()
	dr.truck = {
		"Haze Craze": { "cases": 9, "can_cases": 9, "bottle_cases": 0, "bbl": 1.5 + VenueAccounts.SIXTEL_BBL,
			"keg_money_per_bbl": 380.0, "quality": 80.0, "style": "New England IPA" },
		"Bluff Line Pilsner": { "cases": 10, "can_cases": 0, "bottle_cases": 10, "bbl": 0.0,
			"keg_money_per_bbl": 380.0, "quality": 75.0, "style": "Pilsner" } }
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

## Pack it like a player would: a layer of bottle cases, kegs on that, can cases on the half kegs.
func _pack(view) -> void:
	var st = view.stack
	var put := func(cv: String, pos: Vector2, brand: String, rot: bool = false):
		st.add_dropped(cv, pos, "up", rot, brand)
		view.available[brand][cv] = int(view.available[brand][cv]) - 1
	for p in st.layer_pattern("bottle_case_full"):
		put.call("bottle_case_full", p["pos"], "Bluff Line Pilsner", p["rot"])
	for pos in [Vector2(9, 9), Vector2(9, 31), Vector2(27, 9)]:
		put.call("keg_half_full", pos, "Haze Craze")
	put.call("keg_sixth_full", Vector2(27, 31), "Haze Craze")
	for pos in [Vector2(9, 9), Vector2(9, 31), Vector2(27, 9)]:
		for k in 3:
			put.call("can_case_full", pos, "Haze Craze")
	view._render()
	print("[pack] valid=", st.all_valid(), " pieces=", st.unit_count(), " left=", view.available)

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 1:
		_setup()
		return false
	var rd = _scene.get_node_or_null("DeliveryRoute")
	match _f:
		40:
			_shot("dl_1_packer")
		42:
			_pack(rd._overlay._view)
		50:
			_shot("dl_2_packed")
			rd._overlay._view._confirm_truck()
		56:
			var c: Vector3 = rd._curbs["The Tap List"]
			var shop: Dictionary = rd._shop_box("The Tap List")
			var away: Vector3 = (c - shop["center"]) * Vector3(1, 0, 1)
			away = away.normalized()
			var side := Vector3(-away.z, 0, away.x)
			var start: Vector3 = c + away * 4.0 + side * 22.0
			var d: Vector3 = c - start
			_scene._spawn_van(start, atan2(-d.x, -d.z))
			print("[zones] Tap List pads=", rd._zones["The Tap List"].size(), "  all=",
				rd._zones.keys().map(func(k): return "%s:%d" % [k, rd._zones[k].size()]))
		95:
			_shot("dl_3_glow")
			_scene._spawn_van(rd._curbs["The Tap List"], _scene._van.rotation.y)
		110:
			_shot("dl_4_prompt")
			rd._close_choice()
			Input.action_press("invoice_raise")
			for i in rd._book.pages.size():
				if rd._book.pages[i]["name"] == "The Tap List":
					rd._book.flip_to(i)
		135:
			_shot("dl_5_pink")
			Input.action_release("invoice_raise")
		160:
			_shot("dl_6_after")
		165:
			return true
	return false
