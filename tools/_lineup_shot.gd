# Still of the computer's Lineup tab (SKU slots) with a sample lineup (needs a window):
#   Godot --path . -s res://tools/_lineup_shot.gd -- out=<dir>
extends SceneTree

var OUT := "user://"
var _menu = null
var _f := 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			OUT = a.substr(4)
	root.size = Vector2i(1280, 720)

func _process(_dt: float) -> bool:
	_f += 1
	if _f == 2:
		var tm = root.get_node("TimeManager")
		tm.year = 1; tm.month = 10; tm.day = 12
		var sku = root.get_node("SkuLineup")
		sku.slot_count = 4
		sku.slots = ["", "", "", ""]
		sku.last_swap_day = [-999, -999, -999, -999]
		var rl = root.get_node("RecipeLibrary")
		for r in [["Haze Craze", "New England IPA"], ["Bluff Line Pilsner", "German Pilsner"], ["Harvest Märzen", "Oktoberfest / Märzen"],
				["Snowcap Stout", "Dry Irish Stout"]]:
			rl.add_recipe({ "name": r[0], "style": r[1], "label_color": "d4a832ff" })
		for b in ["Haze Craze", "Bluff Line Pilsner", "Harvest Märzen"]:
			sku.claim_for_packaging(b)
		var bs = root.get_node("BeerStats")
		for k in 30:
			bs.note_serve("Haze Craze", 70.0 + (k % 5) * 6.0, k % 4 == 0)
		for k in 12:
			bs.note_serve("Bluff Line Pilsner", 62.0 + (k % 3) * 5.0, k % 3 == 0)
		bs.note_sale("Haze Craze", "Taproom", "maple_meadows", 1.2)
		bs.note_sale("Haze Craze", "The Tap List", "the_heights", 2.5)
		bs.note_sale("Haze Craze", "Campus Pub", "the_heights", 1.0)
		bs.note_sale("Bluff Line Pilsner", "Stadium Beer Depot", "the_heights", 0.8)
		bs.note_award("Haze Craze", "Stars & Steins Cup", 91.0, "Gold")
		bs.note_award("Haze Craze", "Sol Hazy FEST", -1.0, "Won")
		sku.last_score = 78.0
		sku.good_streak = 2
		var host := Node.new()
		root.add_child(host)
		current_scene = host
		_menu = load("res://scenes/computer_menu.tscn").instantiate()
		host.add_child(_menu)
	if _f == 6:
		var tabs: TabContainer = _menu.tabs
		tabs.current_tab = tabs.get_node(_menu.LINEUP_TAB).get_index()
	if _f == 14:
		root.get_texture().get_image().save_png(OUT + "lineup_tab.png")
		print("[shot] lineup_tab")
		return true
	return false
