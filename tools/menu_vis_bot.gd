# MENU VISIBILITY BOT (2026-11-02: Apply/Cancel fell off the colour dialog, a warning sat on the pallet loader's
# buttons — "make a bot that catches this whole class of problem"):
#   Godot --headless --path . -s res://tools/menu_vis_bot.gd                 every menu, both sizes
#   Godot --headless --path . -s res://tools/menu_vis_bot.gd -- only=livery  menus whose name contains "livery"
#   Godot --headless --path . -s res://tools/menu_vis_bot.gd -- nopress      skip the press-every-button pass
#   Godot --headless --path . -s res://tools/menu_vis_bot.gd -- gateonly     skip the informational 1024x600 pass
#   Godot --path . -s res://tools/menu_vis_bot.gd -- shots=before            (needs a window) picture of every offender
#   Godot --path . -s res://tools/menu_vis_bot.gd -- shots=after             the same menus at the same steps, once fixed
# Loads the brewery, then opens every menu / dialog / overlay the player can reach (office screens, the computer, the
# stations' menus, the livery editor + ColorDialog, the pallet loader, pause menu, phone, tickets…). Inside each one
# it flips every tab, turns toggles on (the ColorPicker's Swatches / Recent Colors are toggles), drops every
# dropdown, unfolds FoldableContainers, and presses each harmless-looking button once (sub-dialogs it opens get the
# same treatment). After every step it checks the UI that menu put up:
#   OFF-SCREEN  a visible Button / slider / field / tab bar not fully inside the viewport (a control inside a
#               ScrollContainer is judged by its scroll box — you can scroll to it)
#               Text and menu panels count too: words or a frame running off the edge are just as broken.
#   COVERED     a visible Label / panel / texture / other button drawn ON TOP of a button in the same layer
#   NOT A MENU  buttons on screen while MenuStack says no menu is open — the world keeps running, so the pad's A
#               presses the button AND interacts with whatever station is in reach (the hop scale bug, 2026-11-04)
# Run at the game's layout size 1280x720 (project stretch = canvas_items + keep, so every window size lays out at
# 1280x720 — this pass GATES) and again at 1024x600 (tight-fit pass: informational, never fails the run).
# Then once more at 1280x720 in a BUSY brewery (every style learned, dozens of recipes and brews, a full crew): lists
# that fit on day one can push a menu off the screen later. This pass GATES too.
# Report -> bot_reports/menu_vis_latest.md (+ timestamped copy). Exit code = 1280x720 offenders (0 = clean).
# Saving can't happen: SaveSystem.active_slot stays -1 (save_game is a no-op) and save/delete/quit buttons are skipped.
extends SceneTree

const SIZES := [Vector2i(1280, 720), Vector2i(1024, 600)]   # [0] gates, the rest only warn
const BUSY_RECIPES := 40
const BUSY_BREWS := 30
const BREWERY := "res://scenes/main.tscn"
const PRESS_CAP := 40            # buttons pressed per menu
const MIN_OVERLAP := 4.0         # px each way before an overlap counts
# Buttons the bot never presses (lower-case substrings of the button text).
const NO_PRESS := ["save", "delete", "erase", "quit", "exit", "bed", "sleep", "close", "cancel", "back", "leave",
	"remove", "sell", "fire", "reset", "restart", "new game", "load", "continue", "overwrite", "drive", "start",
	"launch", "go to", "done", "apply", "confirm", "accept", "travel", "title", "✕", "×", "resume", "skip", "end day",
	"update", "check for updates"]
# Office screens / overlays opened straight from their scene or script (the computer's tabs open most of them too).
const OFFICE := [
	"res://scenes/computer_menu.tscn", "res://scenes/brewers_screen.tscn", "res://scenes/staff_screen.tscn",
	"res://scenes/hiring_screen.tscn", "res://scenes/planner_screen.tscn", "res://scenes/research_screen.tscn",
	"res://scenes/recipe_creation.tscn", "res://scenes/glass_storage_menu.tscn", "res://scenes/brewhouse_menu.tscn",
	"res://scripts/ui/bookkeeping_screen.gd", "res://scripts/ui/auctions_screen.gd",
	"res://scripts/ui/social_media_screen.gd", "res://scripts/ui/social_feed_screen.gd", "res://scripts/ui/skill_tree_screen.gd",
	"res://scripts/ui/skill_tree_map_screen.gd", "res://scripts/ui/brew_town_screen.gd", "res://scripts/ui/town_map_screen.gd",
	"res://scripts/ui/day_report_screen.gd", "res://scripts/ui/brewery_naming_prompt.gd",
	"res://scripts/ui/gauge_style_panel.gd",
	"res://scripts/ui/ticket_viewer.gd", "res://scripts/ui/invoice_book.gd",
	"res://scenes/character_creator.tscn",
]
const STATION_SCENES := ["main", "taproom", "outside", "malt_house", "pelletizer", "qa_lab"]
# Screens that only open inside another menu (so the game is already paused by it): file -> host
const HOSTED := {"gauge_style_panel.gd": "driving pause menu", "character_creator.tscn": "brewery naming prompt"}

var ms
var _only := ""
var _press := true
var _gate_only := false           # skip the informational sizes
var _shots := ""                  # "before" / "after": save pictures to bot_reports/menu_shots
var _shot_keys := {}              # "menu|step" -> picture number
var _busy := false                # the stocked-brewery pass
var _size := Vector2i(1280, 720)
var _target := ""                 # menu being checked
var _src := ""                    # its scene / script
var _seen := {}                   # dedupe key -> true
var _hits := []                   # one dict per offender
var _menus := []                  # [size, target, steps, offenders]
var _steps := 0
var _canary_ok := {}              # canary name -> the bot caught it


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="): _only = a.substr(5).to_lower()
		elif a == "nopress": _press = false
		elif a == "gateonly": _gate_only = true
		elif a.begins_with("shots="): _shots = a.substr(6)
	_shots_begin()
	await process_frame
	ms = root.get_node("/root/MenuStack")
	root.get_node("/root/GameManager").is_new_game = false
	root.get_node("/root/SaveSystem").active_slot = -1
	var t0 := Time.get_ticks_msec()
	for sz in SIZES:
		if _gate_only and sz != SIZES[0]:
			continue
		await _pass_at(sz)
	_busy = true
	_stock_brewery()
	await _pass_at(SIZES[0])
	_write_report((Time.get_ticks_msec() - t0) / 1000.0)
	var gate := _hits.filter(func(h): return h.size == SIZES[0]).size()
	var blind := _canary_ok.values().count(false)
	print("=== Menu Visibility Bot: %d offender(s) at %dx%d, %d at smaller sizes, %d canary miss(es) -> bot_reports/menu_vis_latest.md" % [
		gate, SIZES[0].x, SIZES[0].y, _hits.size() - gate, blind])
	quit(gate + blind)


func _pass_at(sz: Vector2i) -> void:
	_size = sz
	root.content_scale_size = sz
	print("=== %dx%d%s" % [sz.x, sz.y, " (busy brewery)" if _busy else ""])
	await _pass()


## Fill the autoloads the way a long save does. In memory only: active_slot stays -1, so nothing is written.
func _stock_brewery() -> void:
	var lib = root.get_node("/root/RecipeLibrary")
	var learned = root.get_node("/root/LearnedStyles")
	var brew_log = root.get_node("/root/BrewLog")
	var roster = root.get_node("/root/StaffRoster")
	root.get_node("/root/EconomyManager").money = 1234567.0
	var styles: Array = load("res://scripts/data/beer_style_database.gd").all_styles()
	var base: Dictionary = load("res://scripts/data/default_recipes.gd").pale_ale(5)
	for st in styles:
		learned.learn(st.style_name)
	for i in BUSY_RECIPES:
		var rec: Dictionary = base.duplicate(true)
		rec["name"] = "Grandma's %s No. %d" % [styles[i % styles.size()].style_name, i + 1]
		rec["style"] = styles[i % styles.size()].style_name
		lib.add_recipe(rec)
		if i < BUSY_BREWS:
			var batch: Dictionary = brew_log.register_brew(rec)
			if i % 2 == 0:
				brew_log.mark_packaged(batch["brew_id"], 5.0)
	for i in 40:
		if not roster.hire(roster.generate_candidate(-1, 1000 + i)):
			break
	print("busy brewery: %d styles, %d recipes, %d brews, %d staff" % [
		styles.size(), lib.recipes.size(), brew_log.all_brews.size(), roster.all_employees().size()])


# ── one full sweep at the current size ─────────────────────────────────────────
func _pass() -> void:
	await _load_scene(BREWERY)
	# the tips card for a first bottling line is part of the floor, not a menu: its one button can't
	# be reached with a pad, so it would only be there by chance while another menu opens
	root.get_node("LessonRunner").flags["line_tips"] = false
	# an inspector comes on a surprise day, and their banner would count as part of whatever is open
	root.get_node("InspectionState").set_process(false)
	if _size == SIZES[0] and not _busy:
		await _canaries()
	for path in OFFICE:
		await _run(path.get_file().get_basename(), path, func():
			if HOSTED.has(path.get_file()):
				ms.push()   # only ever opened inside its host menu, which already counts as one
			return _instance(path))
	await _run("color_dialog", "res://scripts/ui/color_dialog.gd", func():
		return ColorDialog.open(current_scene, Color(0.8, 0.3, 0.2), "Brand Colour"))
	await _run("livery_editor (logo)", "res://scripts/ui/livery/livery_editor.gd", func(): return _livery(0))
	await _run("livery_editor (label)", "res://scripts/ui/livery/livery_editor.gd", func(): return _livery(1))
	await _run("brew_add_popup (fruit)", "res://scripts/brewing/brew_add_popup.gd", func():
		return load("res://scripts/brewing/brew_add_popup.gd").open(root, "Add Fruit — FMT #12",
			"The yeast will eat this fruit's sugar. Add it after the yeast is cooled to keep it.\nFull flavor: 105 lb in this tank.",
			[{"label": "Wild Persimmons: 32 °P (120 lb on hand)\nVery sweet: aim for half", "max": 24, "start": 2}, {"label": "Lemons: 9 °P (5 lb on hand)", "max": 1, "start": 1}],
			func(_i, n): return "%d lb" % (n * 5),
			func(_i, _n): return "Final gravity 12.3 → 12.6 °P   ·   ABV 4.9% → 4.8%\nAim for 16.0 °P. 3.4 °P too dry",
			func(_i, _n): pass))
	var cellar = root.get_node("/root/CaveCellarState")
	cellar.reset()
	var rack = load("res://scripts/brewing/beer_rack.gd").buy(current_scene, Vector2(400, 70))
	for i in 4:      # both barrels full, and two different ones waiting
		cellar.beer_waiting.append({"batch": {"recipe_name": "Grandma's Barrel-Aged Stout No. %d" % (i + 1), "target_style": "Barrel-Aged Stout"},
			"gal": 53.0, "days": 40 * i, "felt": 30.0 * i, "damp": 0.0, "dry": 0.0, "musty": false})
	for s in 2:
		BeerBarrels.rack_it(cellar, rack.cell(s), 0)
	await _run("beer_rack", "res://scripts/brewing/beer_rack.gd", func():
		rack.open_menu("The stout: it's still young, it could take more wood, the barrel dried out and let in too much air.")
		return current_scene.get_node("BeerRackMenu"))
	rack.queue_free()
	cellar.reset()
	await _run("weigh_hops", "res://scripts/brewing/weigh_hops_minigame.gd", func():
		var m = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
		current_scene.add_child(m)
		m.start([{"hop": "East Kent Goldings", "oz": 480.0, "timing": "60 min boil"}], "", 0)
		m._start_weighing(0)
		m._close_source_dialog()
		m._pick_source({"kind": "home", "form": "whole_cone", "star": 4})      # the most lines it shows: several tubs, paused
		m._do_pour(1.0)
		m._stop_pour()
		return m)
	await _run("cave cellar: used barrels", "res://scripts/cave/cellar_menu.gd", func():
		for held in ["bourbon", "peach brandy", "blended fruit spirit", "stout"]:
			for size in [5, 15, 53]:
				cellar._keep_used(size, BarrelWood.after({}, held, "spirit", {}))
		for style in ["bourbon", "rye_whiskey", "peach_brandy"]:
			root.get_node("/root/MoonshineState").add_jars(style, 4, 60)
		var m = load("res://scripts/cave/cellar_menu.gd").new()
		m.cell = root.get_node("/root/CaveState").cellar_room_center()
		current_scene.add_child(m)
		return m)
	cellar.reset()
	await _run("barrel_fill", "res://scripts/brewing/barrel_fill_minigame.gd", func():
		var m = load("res://scripts/brewing/barrel_fill_minigame.gd").new()
		current_scene.add_child(m)
		m.start({"recipe_name": "Grandma's Barrel-Aged Stout No. 1", "tank_gal": 400.0, "barrels": 8})
		m.filled = [53.0]      # the most buttons it shows: a short barrel in the middle of the row
		m.phase = m.Phase.CLOSED
		m.gal = 40.0
		m._refresh()
		return m)
	await _run("room_finish_menu", "res://scripts/ui/room_finish_menu.gd", func():
		var sg = root.get_node("/root/SiteGrid")
		for c in [Vector2i(6, 4), Vector2i(7, 4)]:
			sg.claim_square("brewery", c, "blank", "blank")
		root.get_node("/root/SkillTreeProgress").unlocked["Construction_blueprints_cinderblock_structures"] = true   # the widest it gets
		var m = load("res://scripts/ui/room_finish_menu.gd").new()
		m.setup("brewery", Vector2i(6, 4))
		current_scene.add_child(m)
		return m)
	await _run("room_finish_footprint", "res://scripts/ui/room_finish_menu.gd", func():
		var m = load("res://scripts/ui/room_finish_menu.gd").new()
		m.setup("brewery")
		current_scene.add_child(m)
		return m)
	await _run("virtual_keyboard", "res://scripts/ui/virtual_keyboard.gd", func():
		return VirtualKeyboard.open(current_scene, "Hoppy Moon", "Beer name"))
	await _run("pallet_stack_view (loader)", "res://scripts/ui/pallet_stack_view.gd", _pallet_loader, func(o):
		var v = o._view   # the steering warning only shows once a pallet is >200 lb lopsided
		v._warn.text = "⚠ UNEVENLY PACKED — 320 lb LEFT\nThe truck will pull the steering left."
		v._warn.visible = true
		return "UNEVENLY PACKED warning shown")
	await _run("car_select_screen", "res://scripts/ui/car_select_screen.gd", func():
		var c = load("res://scripts/ui/car_select_screen.gd").new()
		current_scene.add_child(c)
		c.open(2, 2)
		return c, func(c):
		c._show_car(6)       # a one-pallet car with two packed: the longest card
		return "one-pallet car, two packed")
	await _run("car_select_screen (paint)", "res://scripts/ui/car_select_screen.gd", func():
		var c = load("res://scripts/ui/car_select_screen.gd").new()
		current_scene.add_child(c)
		c.open(0)
		c._open_paint()      # the Velvet Bubble has the most parts to paint
		return c)
	await _run("car_select_screen (lights)", "res://scripts/ui/car_select_screen.gd", func():
		var c = load("res://scripts/ui/car_select_screen.gd").new()
		current_scene.add_child(c)
		c.open(0)
		c._open_lights()
		return c)
	await _run("car_select_screen (windows)", "res://scripts/ui/car_select_screen.gd", func():
		var c = load("res://scripts/ui/car_select_screen.gd").new()
		current_scene.add_child(c)
		c.open(7)            # the longest car name
		c._open_windows()
		return c)
	await _run("car_select_screen (upgrades)", "res://scripts/ui/car_select_screen.gd", func():
		var c = load("res://scripts/ui/car_select_screen.gd").new()
		current_scene.add_child(c)
		c.open(7)            # the longest car name
		c._open_upgrades()
		return c)
	await _run("color_dialog (beside)", "res://scripts/ui/color_dialog.gd", func():
		return ColorDialog.open(current_scene, Color(0.8, 0.3, 0.2), "Wheels colour", false, true))
	await _run("car door: orders", "res://scripts/ui/ticket_viewer.gd", func():
		var t = load("res://scripts/ui/ticket_viewer.gd").new()
		t.nh = true
		t.next_text = "Next: plan the route"
		current_scene.add_child(t)
		return t)
	await _run("car door: route", "res://scripts/ui/route_order_overlay.gd", func():
		var r = load("res://scripts/ui/route_order_overlay.gd").new()
		current_scene.add_child(r)
		r.open(root.get_node("/root/DeliveryRoutes").plan_stops(true), true)
		return r)
	await _run("car door: menu", "res://scripts/logistics/car_door.gd", func():
		var d = load("res://scripts/logistics/car_door.gd").new()
		current_scene.add_child(d)
		d._open_menu()
		return d._layer, func(l):
		l.get_parent()._open_elsewhere(l.get_parent()._destinations())
		return "somewhere else")
	await _run("car door: one borough", "res://scripts/logistics/car_door.gd", func():
		var d = load("res://scripts/logistics/car_door.gd").new()
		current_scene.add_child(d)
		d._open_borough(d.BOROUGHS[0])
		return d._layer)
	await _run("deliveries done", "res://scripts/ui/deliveries_done_card.gd", func():
		var info := { "money": 1234.0, "stops": [], "not_loaded": 3, "signed": ["Bluffside Stadium Concessions", "Hill Park Farmers' Market"], "shops": [] }
		for i in 9:              # the longest card: more stops than it lists, new shops, three that need everything
			info["stops"].append({ "name": "Bluffside Stadium Concessions", "paid": 190.0 })
		for i in 3:
			info["shops"].append({ "name": "Bluffside Stadium Concessions", "done": 0.8, "closer": true,
				"needs": "12 more deliveries and brewery rep 38/50 and a beer rated ★4.5 (best: ★3.9)" })
		return load("res://scripts/ui/deliveries_done_card.gd").open(current_scene, info))
	await _run("delivery_phone", "res://scripts/ui/delivery_phone.gd", func():
		var p = load("res://scripts/ui/delivery_phone.gd").new()
		current_scene.add_child(p)
		p.open()
		return p)
	await _run("pause menu (on foot)", "res://scripts/ui/end_day_hud.gd", func():
		var hud = root.get_node("/root/EndDayHud")
		hud._open_pause_menu()
		return hud._pause_layer)
	await _run("settings menu", "res://scripts/ui/settings_menu.gd", func():
		var menu = load("res://scripts/ui/settings_menu.gd").new()
		current_scene.add_child(menu)
		return menu)
	await _run("echo fork dial", "res://scripts/cave/echo_fork_menu.gd", func():
		root.get_node("/root/CraftingInventory").add("echo_fork_fine", 1)
		var m = load("res://scripts/cave/echo_fork_menu.gd").new()
		current_scene.add_child(m)
		return m)
	await _run("flavor blending table", "res://scripts/ui/flavor_blend_menu.gd", func():
		var fs = root.get_node("/root/FlavorSupplyState")
		for k in fs.READY:       # every flavor there is, more than fit without scrolling
			fs.add_stock(k, 3.0, 32.0)
		var m = load("res://scripts/ui/flavor_blend_menu.gd").new()
		m.start = { "pineapple": 2, "lime": 1, "cherry": 1, "vanilla": 1 }
		current_scene.add_child(m)
		return m)
	await _run("blending vat", "res://scripts/cave/vat_menu.gd", func():
		var cc = root.get_node("/root/CaveCellarState")
		var cell: Vector3i = root.get_node("/root/CaveState").cellar_room_center()
		var today: int = root.get_node("/root/TimeManager").total_day_count()
		cc.racks[cc.key(cell)] = []
		for i in 6:              # more barrels than fit without scrolling
			cc.racks[cc.key(cell)].append({ "style": ["bourbon", "rye_whiskey"][i % 2], "star": 3 + i % 2, "jars": 60, "size_gal": 15, "start_day": today - 30 * i, "proof": 120.0 })
		cc.vat = { "parts": [] }
		cc.pour_in_vat({ cc.key(cell) + ":0": 20 })
		var m = load("res://scripts/cave/vat_menu.gd").new()
		current_scene.add_child(m)
		for i in 5:
			m._set_pct(cc.key(cell) + ":%d" % (i + 1), 20.0)
		return m)
	for kind in ["hot_water_tank", "hot_water_tank_auto", "cold_water_tank_auto"]:
		await _run("set up " + kind, "res://scripts/automation/hot_water_tank_menu.gd", func():
			var state: Dictionary = load("res://scripts/automation/level_control.gd").new_state(kind.ends_with("auto"), kind.begins_with("cold"))
			load("res://scripts/automation/hot_water_tank_menu.gd").open([kind, 0.0, 0.0, false, state])
			return current_scene.get_node("HotWaterTankMenu"))
	for page in [0, 1]:
		await _run("set up caustic tank, page %d" % page, "res://scripts/automation/chem_tank_menu.gd", func():
			var state: Dictionary = load("res://scripts/automation/chem_tank.gd").new_state("caustic", false)
			load("res://scripts/automation/chem_tank_menu.gd").open(["caustic_tank", 0.0, 0.0, false, state])
			var m = current_scene.get_node("HotWaterTankMenu")
			m._show_page(page)
			return m)
	await _run("cleaning pathway", "res://scripts/automation/cip_pathway_menu.gd", func():
		var state: Dictionary = load("res://scripts/automation/cip_pathway.gd").new_state(1, false)
		load("res://scripts/automation/cip_pathway_menu.gd").open(["cip_pathway", 0.0, 0.0, false, state])
		return current_scene.get_node("HotWaterTankMenu"))
	await _run("control panel", "res://scripts/automation/control_panel_menu.gd", func():
		load("res://scripts/automation/control_panel_menu.gd").open(["control_panel", 0.0, 0.0, false, load("res://scripts/automation/control_panel.gd").new_state()])
		return current_scene.get_node("ControlPanelMenu"))
	await _run("yeast prop tank", "res://scripts/brewing/prop_tank_menu.gd", func():
		var tank = load("res://scripts/brewing/cellar_gear.gd").put(self, "yeast_prop_tank", Vector2(560, 300), false)
		return load("res://scripts/brewing/prop_tank_menu.gd").open(tank))
	for kind in ["Bottler", "CanLine"]:
		await _run("a broken line: " + kind, "res://scripts/brewing/line_repair_menu.gd", func():
			for k in ["Bottler", "CanLine"]:
				var pl = current_scene.find_child(k, true, false)
				pl.set_broken(load("res://scripts/brewing/line_repair.gd").fresh(pl.line_type_export))
			var p = load("res://scripts/brewing/line_repair_menu.gd").open(current_scene.find_child(kind, true, false))
			p.look_at_machine("filler")
			return p)
	for k in ["Bottler", "CanLine"]: current_scene.find_child(k, true, false).set_broken({})
	await _run("supply rack", "res://scripts/brewing/supply_rack_menu.gd", func(): return load("res://scripts/brewing/supply_rack_menu.gd").open(self))
	await _run("connect a cleaning pathway", "res://scripts/automation/cip_connect_menu.gd", func():
		load("res://scripts/automation/cip_connect_menu.gd").open(["cip_pathway", 0.0, 0.0, false, {"pathway": 1}])
		return current_scene.get_node("CipConnectMenu"))
	for page in ["filler", "unload", "labeler", "packer", "belt0", "belt2", "ways down", "crew"]:
		await _run("set up your own bottling line: " + page, "res://scripts/brewing/own_line_menu.gd", func():
			var pl = current_scene.find_child("Bottler", true, false)
			pl.keep_own({"placed": true, "paid": 0, "levels": {}, "unload": [-260.0, -120.0, false], "labeler": [250.0, 0.0, false], "packer": [372.0, 0.0, false],
				"belts": [LineSim.new_belt([[-260.0, -120.0], [-160.0, -120.0], [-160.0, 0.0], [-37.5, 0.0]], 3), LineSim.new_belt([[37.5, 0.0], [225.0, 0.0]], 3), LineSim.new_belt([[275.0, 0.0], [347.0, 0.0]])]})
			var p = load("res://scripts/brewing/own_line_menu.gd").open(pl)
			p.pick("belt0" if page == "ways down" else page)
			if page == "ways down":
				p._show_ways(true)
			return p)
	for page in ["straight", "quicker", "down", "labeler"]:
		await _run("what next for your bottling line: " + page, "res://scripts/brewing/line_lesson_menu.gd", func():
			var pl = current_scene.find_child("Bottler", true, false)
			pl.keep_own({"placed": true, "paid": 0, "levels": {}, "unload": [-260.0, -120.0, false], "labeler": [250.0, 0.0, false], "packer": [372.0, 0.0, false],
				"belts": [LineSim.new_belt([[-260.0, -120.0], [-160.0, -120.0], [-160.0, 0.0], [-37.5, 0.0]], 3), LineSim.new_belt([[37.5, 0.0], [225.0, 0.0]], 3), LineSim.new_belt([[275.0, 0.0], [347.0, 0.0]])]})
			load("res://scripts/brewing/own_line_menu.gd").open(pl)._what_next()
			var p = current_scene.get_node("LineLessonMenu")
			p.show_page(page)
			return p)
	for part in ["lining up", "motors", "ring"]: await _run("inside the filler, " + part, "res://scripts/brewing/filler_close_up.gd", func():
		var pl = current_scene.find_child("Bottler", true, false)
		pl.keep_own({"placed": true, "paid": 0, "levels": {}, "unload": [-260.0, -120.0, false], "labeler": [250.0, 0.0, false], "packer": [372.0, 0.0, false],
			"belts": [LineSim.new_belt([[-260.0, -120.0], [-160.0, -120.0], [-160.0, 0.0], [-37.5, 0.0]], 3), LineSim.new_belt([[37.5, 0.0], [225.0, 0.0]], 3), LineSim.new_belt([[275.0, 0.0], [347.0, 0.0]])]})
		if part == "ring":
			pl.own["ring"] = RingFiller.fresh()
		var m = load("res://scripts/brewing/filler_close_up.gd").open(pl)
		if part == "motors":
			m._show_page("Motors")
		return m)
	for part in ["nothing picked", "a counter picked"]:
		await _run("build a packing table: " + part, "res://scripts/brewing/pack_cell_menu.gd", func():
			var pl = current_scene.find_child("Bottler", true, false)
			pl.keep_own({"placed": true, "paid": 0, "levels": {"packer": 3}, "unload": [-260.0, -120.0, false], "labeler": [250.0, 0.0, false], "packer": [372.0, 0.0, false],
				"belts": [LineSim.new_belt([[-260.0, -120.0], [-160.0, -120.0], [-160.0, 0.0], [-37.5, 0.0]], 3), LineSim.new_belt([[37.5, 0.0], [225.0, 0.0]], 3), LineSim.new_belt([[275.0, 0.0], [347.0, 0.0]])]})
			var p = load("res://scripts/brewing/pack_cell_menu.gd").open(pl)
			p._example()
			if part != "nothing picked":
				p.put("counter", Vector2i(2, 3))
			return p)
	for state in ["the pot is empty", "a wash and a test are ready"]:
		await _run("moonshine still: " + state, "res://scripts/forest/moonshine_still.gd", func():
			var sh = _stock_still(state != "the pot is empty")
			current_scene.add_child(sh)
			sh._bill = {"corn": 100.0, "rye": 50.0, "apple": 5.0}
			sh.interact_from_manager()
			return sh._menu)
	for page in ["lot", "bottles", "line", "line, running", "line, not bought", "places"]:
		await _run("distillery: " + page, "res://scripts/distillery/distillery_menu.gd", func():
			_stock_distillery()
			var ds = root.get_node("/root/DistilleryState")
			ds.line_owned = page != "line, not bought"
			if page == "line, running":
				ds.start_line("bourbon", 4, 5)
			var m = load("res://scripts/distillery/distillery_menu.gd").new()
			m.page = page.get_slice(",", 0)
			current_scene.add_child(m)
			return m)
	await _run("distillery: the still", "res://scripts/distillery/distillery_still.gd", func():
		_stock_distillery()
		var sh = load("res://scripts/distillery/distillery_still.gd").new()
		current_scene.add_child(sh)
		sh._bill = {"corn": 100.0, "rye": 50.0}
		sh.interact_from_manager()
		return sh._menu)
	await _run("moonshine still: the agent is coming", "res://scripts/forest/moonshine_still.gd", func():
		var sh = _stock_still(true)
		var st = root.get_node("/root/MoonshineState")
		st.add_jars("bourbon", 4, 40)
		st.strikes = 1
		st.add_suspicion(100.0, "smoke from the still")
		current_scene.add_child(sh)
		sh.interact_from_manager()
		return sh._menu)
	for what in ["buyer", "drop"]:
		await _run("moonshine %s" % what, "res://scripts/forest/moonshine_%s.gd" % what, func():
			_stock_still(false).free()
			var st = root.get_node("/root/MoonshineState")
			st.sold_total = 60
			for style in ["bourbon", "rye_whiskey", "gin", "vodka", "peach_brandy", "aged_bourbon"]:
				for star in [3, 4, 5]:
					st.add_jars(style, star, 10)
			while not st.buyer_here():
				root.get_node("/root/TimeManager").spend_minutes(1440.0)
			st._new_request()
			var n = load("res://scripts/forest/moonshine_%s.gd" % what).new()
			current_scene.add_child(n)
			n.interact_from_manager()
			return n._menu)
	await _run("still notebook", "res://scripts/forest/still_notebook.gd", func():
		_stock_still(false).free()
		var m = load("res://scripts/forest/still_notebook.gd").new()
		current_scene.add_child(m)
		return m)
	await _run("still shop", "res://scripts/forest/still_shop.gd", func():
		_stock_still(false).free()
		var m = load("res://scripts/forest/still_shop.gd").new()
		m._pick = "pot_200"
		current_scene.add_child(m)
		return m)
	# the taproom sign listens for E itself (no interact method), so the station sweep misses it
	await _run("taproom sign: Open the Taproom?", "res://scripts/taproom/taproom_sign.gd", func():
		for n in current_scene.find_children("*", "Area2D", true, false):
			if n.get_script() and n.get_script().resource_path.ends_with("taproom_sign.gd") and not n.bar_side:
				n._show_open_warning()
				break
		return null)
	for scene in STATION_SCENES:
		await _load_scene("res://scenes/%s.tscn" % scene)
		await _stations(scene)


## Rebuilt copies of the bugs this bot was built for. If it can't see these, it's blind — fail loudly.
func _canaries() -> void:
	var saved_only := _only
	_only = ""
	var expect := {"canary: old ColorDialog (no scroll)": "OFF-SCREEN", "canary: warning label over buttons": "COVERED",
		"canary: old hop scale picker (no MenuStack)": "NOT A MENU",
		"canary: text off the bottom (no buttons)": "OFF-SCREEN"}
	await _run("canary: text off the bottom (no buttons)", "(built in menu_vis_bot.gd)", func():
		var l := CanvasLayer.new()
		var w := Label.new()
		w.text = "Last orders\nLast orders\nLast orders"
		w.position = Vector2(40, 690)
		l.add_child(w)
		current_scene.add_child(l)
		return l)
	await _run("canary: old hop scale picker (no MenuStack)", "(built in menu_vis_bot.gd)", func():
		var l := CanvasLayer.new()      # what the hop scale's mode picker was: a layer + buttons, never pushed
		var vb := VBoxContainer.new()
		vb.set_anchors_preset(Control.PRESET_CENTER)
		l.add_child(vb)
		for t in ["Weigh Hops for Brew", "Weigh Dry Hops"]:
			var b := Button.new()
			b.text = t
			vb.add_child(b)
		current_scene.add_child(l)
		return l)
	await _run("canary: old ColorDialog (no scroll)", "(built in menu_vis_bot.gd)", func():
		var l := CanvasLayer.new()
		l.layer = 125
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		l.add_child(panel)
		var vb := VBoxContainer.new()
		panel.add_child(vb)
		var cp := ColorPicker.new()
		LiveryPalette.configure(cp)
		vb.add_child(cp)
		for t in ["Cancel", "Apply"]:
			var b := Button.new()
			b.text = t
			b.custom_minimum_size = Vector2(0, 38)
			vb.add_child(b)
		current_scene.add_child(l)
		return l)
	await _run("canary: warning label over buttons", "(built in menu_vis_bot.gd)", func():
		var l := CanvasLayer.new()
		var row := HBoxContainer.new()
		row.position = Vector2(24, 60)
		l.add_child(row)
		for t in ["Pale Ale", "Red Ale"]:
			var b := Button.new()
			b.text = t
			b.custom_minimum_size = Vector2(140, 40)
			row.add_child(b)
		var w := Label.new()
		w.text = "⚠ UNEVENLY PACKED — 320 lb LEFT\nThe truck will pull the steering left."
		w.position = Vector2(24, 56)
		w.add_theme_font_size_override("font_size", 18)
		l.add_child(w)
		current_scene.add_child(l)
		return l)
	for name in expect:
		var caught := _hits.filter(func(h): return h.menu == name and h.kind == expect[name])
		_canary_ok[name] = not caught.is_empty()
		print("canary %-40s %s" % [name, "caught" if not caught.is_empty() else "MISSED - bot is blind"])
	_hits = _hits.filter(func(h): return not expect.has(h.menu))
	_menus = _menus.filter(func(m): return not expect.has(m[1]))
	_only = saved_only


func _instance(path: String) -> Node:
	var res = load(path)
	var m = res.instantiate() if res is PackedScene else res.new()
	if m is Control:
		# the game always hosts these on a CanvasLayer; straight under the scene they'd move with the brewery's camera
		var host := CanvasLayer.new()
		host.add_child(m)
		current_scene.add_child(host)
		if m.has_method("show_report"):
			m.show_report({})
		return host
	current_scene.add_child(m)
	if m.has_method("show_report"):
		m.show_report({})
	return m


func _livery(mode: int) -> Node:
	var e = load("res://scripts/ui/livery/livery_editor.gd").new()
	e.setup(mode, {})
	current_scene.add_child(e)
	return e


func _pallet_loader() -> Node:
	var o := PalletPackOverlay.new()
	current_scene.add_child(o)
	o.open([], {}, "Velvet Bubble", 2, "LOAD TODAY'S DELIVERIES", "Load the car & drive ▶")
	return o


## Every interactable in the scene, opened the way E / A does (two per script at most).
func _stations(scene: String) -> void:
	var per_script := {}
	var nodes := current_scene.find_children("*", "", true, false)
	for n in nodes:
		if not is_instance_valid(n) or not n.is_inside_tree():
			continue
		var m := ""
		if n.has_method("interact_from_manager"): m = "interact_from_manager"
		elif n.has_method("interact") and n.get_method_argument_count("interact") == 0: m = "interact"
		if m == "":
			continue
		var sp: String = n.get_script().resource_path if n.get_script() else ""
		if sp.contains("door") or sp.contains("exit") or sp.contains("bed") or int(per_script.get(sp, 0)) >= 2:
			continue
		per_script[sp] = int(per_script.get(sp, 0)) + 1
		var np := current_scene.get_path_to(n)
		await _run("%s: %s" % [scene, n.name], sp, func():
			var node = current_scene.get_node_or_null(np)
			if node == null: return null
			node.call(m)
			return null)


## A working still with plenty to mash and a dozen recipes in the notebook.
func _stock_still(ready: bool) -> Node:
	var st = root.get_node("/root/MoonshineState")
	st.reset()
	for f in ["still_found", "still_fixed", "cave_water_piped", "cave_pump"]:
		st.set(f, true)
	st.cave_pump_charge = 100.0
	for g in ["corn", "rye", "wheat", "barley", "malt"]:
		st.add_off_books(g, 200.0)
	for item in ["apples", "charred_wood", "mason_jar"]:
		root.get_node("/root/CraftingInventory").add(item, 30)
	for i in 12:
		st._write_note({"corn": 100.0, "rye": 5.0 + 10.0 * i, "wheat": 20.0}, "mixed", 40.0, 0.27, 1 + i % 5)
	if ready:
		st.start_mash({"corn": 100.0, "rye": 50.0}, 0.8)
		st.start_test({"corn": 50.0, "wheat": 50.0})
		st.wash["day_started"] = -9
		st.test_wash["day_started"] = -9
	return load("res://scripts/forest/moonshine_still.gd").new()


## The legal distillery, open, with something of everything and beer already dropped off all over town.
func _stock_distillery() -> void:
	var ds = root.get_node("/root/DistilleryState")
	ds.reset()
	ds.still_fixed = true
	ds.still_id = "pot_100"
	ds.line_owned = true
	root.get_node("/root/CraftingInventory").add("liquor_bottle", 400)
	for style in ["bourbon", "rye_whiskey", "applejack", "vodka", "gin", "moonshine", "wheat_whiskey"]:
		ds.add_jars(style, 4, 40)
		ds.bottle(style, 4, 3)
	ds.stock_bar("vodka|4", 3)
	var dr = root.get_node("/root/DeliveryRoutes")
	for nm in dr.NH_ACCOUNTS:
		dr._nh_account(nm)["delivered"] = 4


func _load_scene(path: String) -> void:
	_reset_menus()
	change_scene_to_file(path)
	await _frames(20)
	_reset_menus()
	# anything that popped up on arrival (naming prompt, lessons…) isn't part of the scene
	for c in _ui_roots():
		if c is CanvasLayer and c.get_parent() == root and not c.get_script() == null \
				and String(c.get_script().resource_path).ends_with("brewery_naming_prompt.gd"):
			c.queue_free()
	await _frames(2)
	_reset_menus()


func _reset_menus() -> void:
	ms._depth = 0
	paused = false


# ── one menu: open it, explore it, check after every step ──────────────────────
func _run(name: String, src: String, opener: Callable, extra: Callable = Callable()) -> void:
	if _only != "" and not name.to_lower().contains(_only) and not src.to_lower().contains(_only):
		return
	_target = name
	_src = src
	var hits0 := _hits.size()
	var steps0 := _steps
	var base := _visible_roots()
	var scene0 := current_scene
	var opened = opener.call()
	await _frames(6)
	var fresh := _fresh(base)
	if fresh.is_empty():
		if opened != null and is_instance_valid(opened): opened.queue_free()
		await _frames(2)
		_reset_menus()
		return                      # nothing opened (station not ready, etc.)
	await _check(fresh, "open")
	await _expand(fresh, base, "")
	if extra.is_valid():                               # menu-specific states a generic poke can't reach
		var what: String = extra.call(opened)
		await _frames(3)
		await _check(_fresh(base), what)
	if _press:
		await _press_all(base, opener, scene0)
	_menus.append([_size, name + (" (busy brewery)" if _busy else ""), _steps - steps0, _hits.size() - hits0])
	print("%-4s %-48s steps=%-3d offenders=%d" % ["ok" if _hits.size() == hits0 else "HIT", name, _steps - steps0, _hits.size() - hits0])
	await _close(_fresh(base))
	if current_scene != scene0 or not is_instance_valid(scene0):
		await _load_scene(scene0.scene_file_path if is_instance_valid(scene0) else BREWERY)


## keep_depth >= 0: a sub-dialog closing over a menu that stays open — put the menu
## count back to what it was before the press (freeing a dialog doesn't always pop
## it), instead of zeroing it under the open menu.
func _close(nodes: Array, keep_depth: int = -1) -> void:
	for n in nodes:
		if is_instance_valid(n):
			if n is CanvasLayer and n.get_parent() != null and n.get_parent().has_method("_close_pause_menu") and n == n.get_parent().get("_pause_layer"):
				n.get_parent()._close_pause_menu()
			elif n is CanvasLayer or n is Control or n is Window:
				n.queue_free()
	await _frames(3)
	if keep_depth >= 0:
		ms._depth = keep_depth
		paused = keep_depth > 0
	else:
		_reset_menus()


## Tabs, toggles, dropdowns, foldables — everything that reveals more UI without leaving the menu.
func _expand(nodes: Array, base: Dictionary, via: String) -> void:
	var done_tabs := {}
	for _r3 in 3:                                       # tabs inside tabs
		var tcs := []
		for n in nodes:
			if is_instance_valid(n):
				tcs.append_array(_walk(n).filter(func(c): return (c is TabContainer or (c is TabBar and not c.get_parent() is TabContainer)) and c.is_visible_in_tree()))
		var any := false
		for tc in tcs:
			if done_tabs.has(tc.get_instance_id()) or not is_instance_valid(tc):
				continue
			done_tabs[tc.get_instance_id()] = true
			any = true
			var count: int = tc.get_tab_count()
			for i in count:
				if not is_instance_valid(tc) or tc.is_tab_hidden(i) or tc.is_tab_disabled(i):
					continue
				tc.current_tab = i
				await _frames(3)
				var step := "%stab '%s'" % [via, tc.get_tab_title(i)]
				await _check(_fresh(base), step)
				var page = tc.get_current_tab_control() if tc is TabContainer else tc.get_parent()
				if page != null:
					await _toggles(page, base, step + " > ")
		if not any:
			break
	for n in nodes:
		if is_instance_valid(n):
			await _toggles(n, base, via)


func _toggles(n: Node, base: Dictionary, via: String) -> void:
	if not is_instance_valid(n):
		return
	var flipped := []
	for c in _walk(n):
		if not is_instance_valid(c) or not (c is Control) or not c.is_visible_in_tree():
			continue
		if c is FoldableContainer and c.folded:
			c.folded = false
			flipped.append("unfold '%s'" % c.title)
		elif c is BaseButton and c.toggle_mode and not c.button_pressed and not c.disabled and not c is OptionButton \
				and _pressable(c) and c.button_group == null:
			c.button_pressed = true
			flipped.append("toggle '%s'" % _text(c))
	if not flipped.is_empty():
		await _frames(3)
		await _check(_fresh(base), via + ", ".join(flipped.slice(0, 6)) + ("…(+%d)" % (flipped.size() - 6) if flipped.size() > 6 else ""))
	# radio groups: each choice can swap what's shown
	var groups := {}
	for c in _walk(n):
		if is_instance_valid(c) and c is BaseButton and c.button_group != null and c.is_visible_in_tree() and not c.disabled:
			groups.get_or_add(c.button_group.get_instance_id(), []).append(c)
	for g in groups.values():
		for b in g.slice(0, 8):
			if is_instance_valid(b) and not b.button_pressed:
				b.button_pressed = true
				await _frames(3)
				await _check(_fresh(base), via + "pick '%s'" % _text(b))
	# dropdowns
	for c in _walk(n):
		if not is_instance_valid(c) or not (c is OptionButton or c is MenuButton) or not c.is_visible_in_tree() or c.disabled:
			continue
		if c is OptionButton and c.item_count == 0:
			continue
		c.show_popup()
		await _frames(3)
		await _check(_fresh(base), via + "open dropdown '%s'" % _text(c))
		if is_instance_valid(c): c.get_popup().hide()
		await _frames(1)


## Press every harmless-looking button once; anything it opens gets expanded + checked, then closed.
func _press_all(base: Dictionary, opener: Callable, scene0: Node) -> void:
	var buttons := _press_list(base)
	var total := mini(buttons.size(), PRESS_CAP)
	for i in total:
		if i >= buttons.size():
			break
		var b = buttons[i]
		if not is_instance_valid(b) or not b.is_visible_in_tree() or b.disabled:
			continue
		var label := _text(b)
		var before := _visible_roots()
		var depth_before: int = ms._depth
		root.get_node("/root/SaveSystem").active_slot = -1
		b.pressed.emit()
		await _frames(4)
		if current_scene != scene0 or not is_instance_valid(scene0):
			await _load_scene(scene0.scene_file_path if is_instance_valid(scene0) else BREWERY)
			scene0 = current_scene
			buttons = await _reopen(base, opener)
			continue
		var opened := _fresh(before)
		var step := "press '%s'" % label
		await _check(_fresh(base), step)
		if not opened.is_empty():
			await _expand(opened, base, step + " > ")
			var menu_still_up := _fresh(base).any(func(r): return not opened.has(r))
			await _close(opened, depth_before if menu_still_up else -1)
		if _fresh(base).is_empty():                     # the press closed the menu: open it again for the rest
			buttons = await _reopen(base, opener)


func _reopen(base: Dictionary, opener: Callable) -> Array:
	_reset_menus()
	opener.call()
	await _frames(6)
	return _press_list(base)


func _press_list(base: Dictionary) -> Array:
	var out := []
	for n in _fresh(base):
		for c in _walk(n):
			if c is Button and not c.toggle_mode and not c is OptionButton and not c is MenuButton \
					and not c is ColorPickerButton and c.is_visible_in_tree() and not c.disabled and _pressable(c) \
					and not _in_color_picker(c):
				out.append(c)
	return out


func _pressable(b: Control) -> bool:
	var t := _text(b).to_lower().strip_edges()
	if t == "x" or t.begins_with("x ") or t == "":
		return t == "" and b is ColorSwatchButton    # icon-only buttons: only the colour swatches (they open ColorDialog)
	for w in NO_PRESS:
		if t.contains(w):
			return false
	return true


func _in_color_picker(c: Node) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ColorPicker: return true
		p = p.get_parent()
	return false


# ── what's on screen ───────────────────────────────────────────────────────────
## UI roots: every CanvasLayer, Window, and Control whose parent isn't a Control.
func _ui_roots() -> Array:
	var out := []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(true):
			if c is CanvasLayer or c is Window or (c is Control and not (n is Control)):
				out.append(c)
				if c is Control or c is Window:
					continue            # its children belong to it
			stack.append(c)
	return out


func _visible_roots() -> Dictionary:
	var d := {}
	for c in _ui_roots():
		if _shown(c): d[c.get_instance_id()] = true
	return d


func _fresh(base: Dictionary) -> Array:
	return _ui_roots().filter(func(c): return _shown(c) and not base.has(c.get_instance_id()))


func _shown(n: Node) -> bool:
	if n is CanvasLayer: return n.visible and _layer_shown(n)
	if n is Window: return n.visible
	if n is Control: return n.is_visible_in_tree()
	return false


func _layer_shown(l: CanvasLayer) -> bool:
	var p := l.get_parent()
	while p != null:
		if p is CanvasItem and not p.visible: return false
		if p is CanvasLayer and not p.visible: return false
		p = p.get_parent()
	return true


func _walk(n: Node) -> Array:
	var out := []
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var kids := cur.get_children(true)
		for i in range(kids.size() - 1, -1, -1):
			stack.append(kids[i])
		out.append(cur)
	return out


# ── the checks ─────────────────────────────────────────────────────────────────
func _check(nodes: Array, step: String) -> void:
	_steps += 1
	var hits0 := _hits.size()
	var screen := Rect2(Vector2.ZERO, Vector2(_size))
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var order := 0
		var drawn := []         # [control, screen rect, layer key, z, order] of things that paint
		var inter := []         # interactive controls (same shape)
		for c in _walk(n):
			order += 1
			if not (c is Control) or not c.is_visible_in_tree() or c.size.x < 1.0 or c.size.y < 1.0 or _faded(c):
				continue
			var r := _screen_rect(c, Rect2(Vector2.ZERO, c.size))
			if r.size == Vector2.ZERO:
				continue
			var row := [c, r, _layer_key(c), _z(c), order]
			if _interactive(c):
				inter.append(row)
				_offscreen(c, r, screen, step)
			if _paints(c):
				drawn.append(row)
				if not _interactive(c):
					_edge_off(c, r, screen, step)
		_covered(inter, drawn, screen, step)
		_not_a_menu(n, inter, step)
	await _shoot(step, _hits.size() > hits0)


const SHOT_DIR := "res://bot_reports/menu_shots"

func _shots_begin() -> void:
	if _shots == "":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	if _shots == "after" and FileAccess.file_exists(SHOT_DIR + "/shots.json"):
		_shot_keys = JSON.parse_string(FileAccess.get_file_as_string(SHOT_DIR + "/shots.json"))


## "before" pictures each step that found something; "after" pictures those same steps again.
func _shoot(step: String, found: bool) -> void:
	if _shots == "" or _target.begins_with("canary") or DisplayServer.get_name() == "headless":
		return
	var key := "%s%s|%s" % [_target, " (busy brewery)" if _busy else "", step]
	if _shots == "before":
		if not found:
			return
		_shot_keys[key] = _shot_keys.size() + 1
		var f := FileAccess.open(SHOT_DIR + "/shots.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(_shot_keys, "  "))
		f.close()
	elif not _shot_keys.has(key):
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%02d_%s_%s.png" % [SHOT_DIR, int(_shot_keys[key]), _target.validate_filename().replace(" ", "_"), _shots])


## Buttons up while MenuStack says no menu is open: the brewery keeps running behind
## them, so the pad's A (= interact AND ui_accept) also fires the nearest station —
## the hop scale's "What are you weighing?" opened a vessel menu on top of itself.
func _not_a_menu(n: Node, inter: Array, step: String) -> void:
	if ms._depth > 0:
		return
	for row in inter:
		var c: Control = row[0]
		if c is BaseButton:
			_hit("NOT A MENU", c, row[1], "%s opened buttons without MenuStack.push() — the game keeps running " % _desc_node(n) \
				+ "behind it and the pad's A also interacts with the nearest station", step)
			return


func _desc_node(n: Node) -> String:
	return "%s '%s'" % [n.get_class(), n.name]


func _interactive(c: Control) -> bool:
	if c is ScrollBar or c is ProgressBar or c is TextureProgressBar or c.get_parent() is SpinBox:
		return false
	if c is BaseButton or c is LineEdit or c is TextEdit or c is Range or c is ItemList or c is Tree or c is TabBar:
		return c.mouse_filter != Control.MOUSE_FILTER_IGNORE or c.focus_mode != Control.FOCUS_NONE
	return c is ScrollContainer


func _paints(c: Control) -> bool:
	if c is Label: return c.text.strip_edges() != ""
	if c is RichTextLabel: return c.get_parsed_text().strip_edges() != ""
	if c is TextureRect: return c.texture != null
	if c is ColorRect: return c.color.a > 0.05
	if c is NinePatchRect: return c.texture != null
	if c is Panel or c is PanelContainer: return true
	return c is BaseButton or c is LineEdit or c is TextEdit or c is Slider or c is ItemList


func _offscreen(c: Control, r: Rect2, screen: Rect2, step: String) -> void:
	# inside a ScrollContainer you can scroll to it — the scroll box itself is what must be on screen
	var p := c.get_parent()
	while p != null and not (p is CanvasLayer) and not (p is Viewport):
		if p is ScrollContainer and p is Control:
			return
		p = p.get_parent()
	if screen.grow(1.0).encloses(r):
		return
	var over := []
	if r.position.x < -1.0: over.append("%.0f px off the left" % -r.position.x)
	if r.position.y < -1.0: over.append("%.0f px off the top" % -r.position.y)
	if r.end.x > screen.end.x + 1.0: over.append("%.0f px off the right" % (r.end.x - screen.end.x))
	if r.end.y > screen.end.y + 1.0: over.append("%.0f px off the bottom" % (r.end.y - screen.end.y))
	_hit("OFF-SCREEN", c, r, ", ".join(over), step)


## Text and panels past the edge. Backdrops are meant to fill or overshoot the screen, and anything inside a
## scroll box or a clipping parent is that parent's business.
func _edge_off(c: Control, r: Rect2, screen: Rect2, step: String) -> void:
	if not (c is Label or c is RichTextLabel or c is Panel or c is PanelContainer):
		return
	if r.grow(1.0).encloses(screen):
		return
	var p := c.get_parent()
	while p != null and not (p is CanvasLayer) and not (p is Viewport):
		if p is Control and (p is ScrollContainer or p.clip_contents or _interactive(p)):
			return
		p = p.get_parent()
	_offscreen(c, _ink_rect(c, r), screen, step)


func _covered(inter: Array, drawn: Array, screen: Rect2, step: String) -> void:
	var big := screen.get_area() * 0.5
	for b in inter:
		var bc: Control = b[0]
		if bc is ScrollContainer:
			continue
		var br := _visible_part(bc, b[1])
		if br.size.x < 2.0 or br.size.y < 2.0:
			continue
		for d in drawn:
			var dc: Control = d[0]
			if dc == bc or d[2] != b[2] or dc.is_ancestor_of(bc) or bc.is_ancestor_of(dc):
				continue
			if d[3] < b[3] or (d[3] == b[3] and d[4] < b[4]):
				continue                                        # drawn underneath the button
			var dr := _ink_rect(dc, d[1])
			if dr.get_area() > big:
				continue                                        # a backdrop / whole page, i.e. a modal on top
			var cut := dr.intersection(br)
			if cut.size.x < MIN_OVERLAP or cut.size.y < MIN_OVERLAP:
				continue
			# a caption / highlight laid over its own button on purpose: inside it and click-through
			if dc.mouse_filter == Control.MOUSE_FILTER_IGNORE and br.grow(1.0).encloses(dr) and not _interactive(dc):
				continue
			if _in_color_picker(bc) and _in_color_picker(dc):
				continue                                        # engine widget internals
			_hit("COVERED", bc, b[1], "%s %s on top (%.0fx%.0f px overlap, its rect %s)" % [
				dc.get_class(), _desc(dc), cut.size.x, cut.size.y, _r(dr)], step, dc)


## The part of a control not clipped away by a ScrollContainer / clip_contents parent.
func _visible_part(c: Control, r: Rect2) -> Rect2:
	var p := c.get_parent()
	while p != null and p is Control:
		if p is ScrollContainer or p.clip_contents:
			r = r.intersection(_screen_rect(p, Rect2(Vector2.ZERO, p.size)))
		p = p.get_parent()
	return r


## Where a Label actually puts ink (its rect is often much wider than its text).
func _ink_rect(c: Control, r: Rect2) -> Rect2:
	if not (c is Label):
		return _visible_part(c, r)
	var l: Label = c
	var font := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	var w := 0.0
	for line in l.text.split("\n"):
		w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	w = minf(w, l.size.x) if l.autowrap_mode == TextServer.AUTOWRAP_OFF else l.size.x
	var h := minf(l.size.y, l.get_line_count() * float(l.get_line_height()) + maxi(0, l.get_line_count() - 1) * l.get_theme_constant("line_spacing"))
	var x := 0.0
	match l.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_CENTER: x = (l.size.x - w) * 0.5
		HORIZONTAL_ALIGNMENT_RIGHT: x = l.size.x - w
	var y := 0.0
	match l.vertical_alignment:
		VERTICAL_ALIGNMENT_CENTER: y = (l.size.y - h) * 0.5
		VERTICAL_ALIGNMENT_BOTTOM: y = l.size.y - h
	return _visible_part(c, _screen_rect(c, Rect2(x, y, w, h)))


## A rect in the control's own space -> root-viewport (screen) space, through SubViewports and sub-windows.
func _screen_rect(c: Control, local: Rect2) -> Rect2:
	var r: Rect2 = c.get_global_transform_with_canvas() * local
	var vp := c.get_viewport()
	while vp != null and vp != root:
		if vp is SubViewport:
			var box := vp.get_parent()
			if not (box is SubViewportContainer):
				return Rect2()                      # renders to a texture somewhere: not screen UI
			var k: Vector2 = box.size / Vector2(maxi(1, vp.size.x), maxi(1, vp.size.y)) if box.stretch else Vector2.ONE
			r = box.get_global_transform_with_canvas() * Rect2(r.position * k, r.size * k)
			vp = box.get_viewport()
		elif vp is Window:
			r.position += Vector2(vp.position)
			vp = vp.get_parent().get_viewport() if vp.get_parent() != null else null
		else:
			return Rect2()
	return r


func _layer_key(c: Control) -> String:
	var p := c.get_parent()
	while p != null:
		if p is CanvasLayer or p is Viewport:
			return str(p.get_instance_id())
		p = p.get_parent()
	return ""


func _z(c: CanvasItem) -> int:
	var z := 0
	var n: Node = c
	while n is CanvasItem:
		z += n.z_index
		if not n.z_as_relative: break
		n = n.get_parent()
	return z


func _faded(c: CanvasItem) -> bool:
	var a := c.self_modulate.a
	var n: Node = c
	while n is CanvasItem:
		a *= n.modulate.a
		n = n.get_parent()
	return a < 0.05


# ── reporting ──────────────────────────────────────────────────────────────────
func _hit(kind: String, c: Control, r: Rect2, why: String, step: String, other: Control = null) -> void:
	var path := _path(c)
	var key := "%s|%s|%s|%s" % [_size, kind, _stable(path), _desc(c)]   # same node reached from two menus = one hit
	if other != null: key += "|" + _desc(other)
	if _seen.has(key):
		return
	_seen[key] = true
	_hits.append({"size": _size, "kind": kind, "menu": _target + (" (busy brewery)" if _busy else ""), "src": _src, "script": _script_of(c),
		"path": path, "what": "%s %s" % [c.get_class(), _desc(c)], "rect": _r(r), "why": why, "step": step})


func _path(c: Node) -> String:
	var s := str(c.get_path())
	return s.replace("/root/", "")


## Auto-names (@Button@123) change every run — strip the numbers for dedupe.
func _stable(p: String) -> String:
	var re := RegEx.create_from_string("@(\\w+)@\\d+")
	return re.sub(p, "@$1", true)


func _script_of(c: Node) -> String:
	var n := c
	while n != null:
		if n.get_script() != null:
			return String(n.get_script().resource_path).get_file()
		n = n.get_parent()
	return "?"


func _text(c: Control) -> String:
	var t := ""
	if "text" in c: t = str(c.text)
	if t == "" and "tooltip_text" in c: t = str(c.tooltip_text)
	return t.replace("\n", " ").strip_edges().left(40)


func _desc(c: Control) -> String:
	var t := _text(c)
	return ("'%s'" % t) if t != "" else "(%s)" % c.name


func _r(r: Rect2) -> String:
	return "(%d,%d %dx%d)" % [roundi(r.position.x), roundi(r.position.y), roundi(r.size.x), roundi(r.size.y)]


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _write_report(secs: float) -> void:
	var gate := SIZES[0]
	var g := _hits.filter(func(h): return h.size == gate)
	var blind: Array = _canary_ok.keys().filter(func(k): return not _canary_ok[k])
	var verdict := "CLEAN" if g.is_empty() else "%d OFFENDER(S)" % g.size()
	if not blind.is_empty(): verdict = "BLIND (missed %s) - " % ", ".join(blind) + verdict
	var lines := ["# Menu Visibility Bot - %s" % verdict, "",
		"Self-test: %s" % ", ".join(_canary_ok.keys().map(func(k): return "%s %s" % [k.trim_prefix("canary: "), "caught" if _canary_ok[k] else "**MISSED**"])), "",
		"%s - %.0f s - layout %dx%d gates, smaller sizes are tight-fit warnings" % [
			Time.get_datetime_string_from_system().replace("T", " ").left(16), secs, gate.x, gate.y], "",
		"Rerun: ``Godot_v4.6.2-stable_win64_console.exe --headless --path . -s res://tools/menu_vis_bot.gd [-- only=<name>] [-- nopress]``", ""]
	for sz in SIZES:
		if _gate_only and sz != gate:
			continue
		var hs := _hits.filter(func(h): return h.size == sz)
		var ms_rows := _menus.filter(func(m): return m[0] == sz)
		lines.append("## %dx%d%s - %d offender(s), %d menus, %d checks" % [sz.x, sz.y,
			"" if sz == gate else " (tight fit, informational)", hs.size(), ms_rows.size(),
			ms_rows.reduce(func(a, m): return a + m[2], 0)])
		lines.append("")
		if hs.is_empty():
			lines.append("Clean.")
			lines.append("")
		var by_menu := {}
		for h in hs:
			by_menu.get_or_add(h.menu, []).append(h)
		for menu in by_menu:
			var list: Array = by_menu[menu]
			lines.append("### %s  (`%s`)" % [menu, list[0].src])
			lines.append("")
			for h in list:
				lines.append("- **%s** %s - %s" % [h.kind, h.what, h.why])
				lines.append("  - node: `%s`  (script `%s`)" % [h.path, h.script])
				lines.append("  - rect %s vs viewport (0,0 %dx%d) - after: %s" % [h.rect, sz.x, sz.y, h.step])
			lines.append("")
		lines.append("<details><summary>menus checked</summary>")
		lines.append("")
		for m in ms_rows:
			lines.append("- %s %s - %d step(s)" % ["ok" if m[3] == 0 else "**%d**" % m[3], m[1], m[2]])
		lines.append("")
		lines.append("</details>")
		lines.append("")
	var text := "\n".join(lines)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://bot_reports"))
	for p in ["res://bot_reports/menu_vis_latest.md",
			"res://bot_reports/menu_vis_%s.md" % Time.get_datetime_string_from_system().replace(":", "-")]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f:
			f.store_string(text)
			f.close()
