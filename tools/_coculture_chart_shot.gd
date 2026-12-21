# tools/_coculture_chart_shot.gd — screenshots of the fruit co-cultivation boost
# on the hop spider chart. Never saves.
#
#   xvfb-run godot --path . res://tools/_coculture_chart_shot.tscn -- <out_dir>
#
#   compare.png      one hop, four fruit plants: each tree / bush at its MOST and
#                    LEAST stage, the gold band showing what the fruit added
#   bench_cross.png  the real Breeding Bench, New Cross page: the preview spider
#                    with today's fruit boost (orange in full bloom, leafy blueberry)
#   bench_peak.png   the seedling crossed while both plants were at their peak
#   bench_low.png    the seedling crossed while both were at their weakest
#                    (orange sapling, ripe blueberry)
extends Node

const HOP := {"citrus": 6.2, "tropical": 4.5, "berry_stonefruit": 5.4, "floral": 3.8,
		"herbal_spicy": 3.0, "pine_resin": 4.1, "dank": 2.6}

var _out := "user://"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0] if args.size() > 0 else "user://"
	await get_tree().process_frame
	var tree := get_tree()
	var pm = get_node("/root/PlayerMover")
	var tm = get_node_or_null("/root/TimeManager")
	if tm and tm.has_method("spend_minutes"):
		tm.spend_minutes(11.0 * 60.0)
	var dummy := Node.new()
	tree.root.add_child(dummy)
	tree.current_scene = dummy

	await _compare_shot()

	var gs = get_node("/root/GreenhouseState")
	var ns = get_node("/root/NurseryState")
	var today: int = int(tm.total_day_count()) if tm else 0
	# ── at their peak: orange tree in full bloom, blueberry bush leafy (no fruit yet)
	_set_bed(gs, 0, "orange", 0.6, today)
	_set_bed(gs, 1, "blueberry", 0.35, today)
	gs.changed.emit()
	pm.go_to("res://scenes/hop_nursery.tscn", Vector2(390, 300), true)
	for i in 40:
		await tree.process_frame
	var bench := _find_bench(tree.root)
	var moms: Array = ns.available_mothers()
	var dads: Array = ns.available_fathers()
	# a mother + father with room to grow on citrus and berry (not already maxed)
	var mom_id: String = _balanced(moms)
	var dad_id: String = _balanced(dads)
	var opt_pick := mom_id

	bench._open_panel()
	bench._mode = "cross"
	bench._rebuild()
	await _settle()
	_pick_mother(opt_pick)
	await _settle()
	var chart := _last_chart()
	_scroll_to(chart)
	await _settle()
	await _shoot("bench_cross.png")

	ns.cross(mom_id, dad_id)
	bench._mode = "slots"
	bench._rebuild()
	await _settle()
	_scroll_to(_last_chart())
	await _settle()
	await _shoot("bench_peak.png")

	# ── at their weakest: orange sapling, blueberry ripe
	_set_bed(gs, 0, "orange", 0.05, today)
	_set_bed(gs, 1, "blueberry", 1.0, today)
	gs.changed.emit()
	ns.cross(mom_id, dad_id)
	bench._rebuild()
	await _settle()
	_scroll_to(_last_chart())
	await _settle()
	await _shoot("bench_low.png")
	tree.quit()


func _balanced(list: Array) -> String:
	var best := ""
	var best_score := -1.0
	for cv in list:
		var ax: Dictionary = HopFlavorProfile.from_cultivar(cv)["axes"]
		var c := float(ax.get("citrus", 0.0))
		var b := float(ax.get("berry_stonefruit", 0.0))
		var score := minf(c, b) if c <= 7.5 and b <= 7.5 else -0.5
		if score > best_score:
			best_score = score
			best = String(cv.id)
	return best


## Select the mother in the open New Cross page's dropdown (fires the preview).
func _pick_mother(id: String) -> void:
	var panel := get_tree().root.find_child("NurseryBenchPanel", true, false)
	if panel == null:
		return
	var opts := panel.find_children("*", "OptionButton", true, false)
	if opts.is_empty():
		return
	var opt: OptionButton = opts[0]
	for i in opt.item_count:
		if not opt.is_item_disabled(i) and str(opt.get_item_metadata(i)) == id:
			opt.select(i)
			opt.item_selected.emit(i)
			return


func _set_bed(gs, i: int, fruit: String, growth: float, today: int) -> void:
	var grow: int = FruitDB.gh_grow(fruit)
	gs.beds[i] = {"fruit": fruit, "planted": today - int(round(float(grow) * growth)), "last": -1, "waiting": 0.0}


func _find_bench(n: Node) -> Node:
	var s = n.get_script()
	if s and String(s.resource_path).ends_with("nursery_bench.gd"):
		return n
	for c in n.get_children():
		var f := _find_bench(c)
		if f:
			return f
	return null


func _last_chart() -> Control:
	var panel := get_tree().root.find_child("NurseryBenchPanel", true, false)
	var charts := panel.find_children("*", "HopSpiderChart", true, false) if panel else []
	return charts[charts.size() - 1] if not charts.is_empty() else null


func _scroll_to(c: Control) -> void:
	if c == null:
		return
	var p := c.get_parent()
	while p and not (p is ScrollContainer):
		p = p.get_parent()
	if p:
		(p as ScrollContainer).ensure_control_visible(c)


func _settle() -> void:
	for i in 8:
		await get_tree().process_frame


func _shoot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name))
	print("saved ", name)


## One hop, four plants, each at its MOST and LEAST stage.
func _compare_shot() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	get_tree().root.add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.08, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.position = Vector2(20, 8)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 0)
	layer.add_child(grid)
	for row in [["orange", "growing"], ["orange", "sprout"], ["blueberry", "young"], ["blueberry", "ripe"]]:
		var fruit: String = row[0]
		var stage: String = row[1]
		var strength := FruitCoculture.strength_for(fruit, stage)
		var res := FruitCoculture.apply_boosts(HOP, [{"fruit": fruit, "stage": stage, "strength": strength}])
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		var head := Label.new()
		var most := stage == FruitCoculture.peak_stage(fruit)
		head.text = "%s — %s:  +%.1f  %s" % [FruitCoculture.fruit_label(fruit), FruitCoculture.stage_word(fruit, stage),
				FruitCoculture.points_for(strength), "★ MOST" if most else "▼ LEAST"]
		head.add_theme_font_size_override("font_size", 15)
		head.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35) if most else Color(0.7, 0.75, 0.7))
		box.add_child(head)
		var chart := HopSpiderChart.new()
		chart.custom_minimum_size = Vector2(600, 305)
		box.add_child(chart)
		chart.set_profile({"axes": res["axes"], "boost_axes": res["boosts"], "aa_pct": 7.5,
				"x_flavor": HopFlavorProfile.x_flavor_from_axes(res["axes"]), "name": "Test hop"})
		grid.add_child(box)
	for i in 6:
		await get_tree().process_frame
	await _shoot("compare.png")
	layer.queue_free()
