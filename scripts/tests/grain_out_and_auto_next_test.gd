extends SceneTree
# Hand grain-out (5 BBL): no button takes the pad highlight (A rakes, it must
# never also press Cancel), winded = no pulling + flashing stamina until 70%,
# the window stays open, and a closed grain-out keeps the grain already raked.
# Weigh hops / malt: first item highlighted on open; the next one in line starts
# by itself after the last is weighed.
var fails := 0

func _frames(n: int) -> void:
	for i in n: await process_frame
func _ok(what: String, cond: bool) -> void:
	print("%s  %s" % ["ok  " if cond else "FAIL", what])
	if not cond: fails += 1

func _init() -> void:
	await process_frame
	root.get_node("/root/PadUI").using_pad = true
	var s := Node.new(); root.add_child(s); current_scene = s

	print("=== hand grain-out")
	var g = load("res://scripts/brewing/manual_grain_out_minigame.gd").new()
	s.add_child(g)
	g.start(400.0, "tote_275gal", 5, 0)
	await _frames(8)
	_ok("nothing highlighted on open (A only rakes)", root.gui_get_focus_owner() == null)
	g._on_open_manway()
	await _frames(8)
	_ok("still nothing highlighted once raking (was: Cancel)", root.gui_get_focus_owner() == null)
	Input.action_press("interact")
	var flashed := false
	var t := 0
	while not g._winded and t < 600:
		await process_frame; t += 1
	_ok("holding A until empty arms = winded", g._winded)
	var removed_at_winded: float = g._grain_removed_lbs
	var stam0: float = g._stamina
	for i in 40:
		await process_frame
		if g._stamina_bar.modulate != Color.WHITE: flashed = true
	_ok("winded: holding A pulls nothing (%.1f -> %.1f lbs)" % [removed_at_winded, g._grain_removed_lbs], is_equal_approx(removed_at_winded, g._grain_removed_lbs))
	_ok("winded: stamina refills even while A is held (%.0f -> %.0f)" % [stam0, g._stamina], g._stamina > stam0)
	_ok("winded: stamina bar flashes", flashed)
	_ok("window stays open while winded", is_instance_valid(g) and not g.is_queued_for_deletion())
	while g._winded and t < 3000:
		await process_frame; t += 1
	_ok("can pull again at 70%% stamina (now %.0f%%)" % g._stamina, not g._winded and g._stamina >= 69.0)
	await _frames(20)
	Input.action_release("interact")
	_ok("pulling again after the rest (%.1f lbs out)" % g._grain_removed_lbs, g._grain_removed_lbs > removed_at_winded)
	var paused_with := [-1.0]
	g.grain_out_paused.connect(func(r, _sp): paused_with[0] = r)
	var out_so_far: float = g._grain_removed_lbs
	g._on_close(); await _frames(3)
	_ok("closing early reports the grain raked (%.1f lbs)" % paused_with[0], is_equal_approx(paused_with[0], out_so_far))
	var g2 = load("res://scripts/brewing/manual_grain_out_minigame.gd").new()
	s.add_child(g2)
	g2.start(400.0, "tote_275gal", 5, 0, out_so_far)
	await _frames(2)
	_ok("reopening starts from what's left (%s)" % g2._grain_label.text.replace("\n", " "), is_equal_approx(g2._grain_removed_lbs, out_so_far) and g2._get_fill_ratio() < 1.0)
	g2._on_close(); await _frames(3)
	_ok("menu count back to 0 after closing", root.get_node("/root/MenuStack")._depth == 0)

	print("=== weigh hops: auto first + auto next")
	var wh = load("res://scripts/brewing/weigh_hops_minigame.gd").new()
	s.add_child(wh)
	await _frames(2)
	wh.start([{"hop": "Cascade", "oz": 8.0, "timing": "60 min"}, {"hop": "Citra", "oz": 4.0, "timing": "Whirlpool"}], "Test", 0)
	await _frames(4)
	_ok("first hop highlighted on open", wh._hop_list.get_selected_items() == PackedInt32Array([0]))
	_ok("list has the highlight (A starts it)", root.gui_get_focus_owner() == wh._hop_list)
	wh._hop_list.item_activated.emit(0); await _frames(2)
	_ok("A on it starts weighing Cascade", wh._active_index == 0 and wh._phase != wh.Phase.IDLE)
	wh._complete_current_hop(0.93); await _frames(2)
	_ok("next hop highlighted right away", wh._hop_list.get_selected_items() == PackedInt32Array([1]))
	await create_timer(wh.AUTO_NEXT_DELAY + 0.3, true).timeout
	_ok("…and Citra starts by itself", wh._active_index == 1 and wh._phase != wh.Phase.IDLE)
	wh.queue_free(); await _frames(3)

	print("=== weigh malt: auto next")
	var wg = load("res://scripts/brewing/weigh_grain_minigame.gd").new()
	s.add_child(wg)
	await _frames(2)
	wg.start([{"grain_name": "Crystal 40L", "weight_lbs": 12.0, "is_base": false, "inventory_var": ""},
		{"grain_name": "Munich", "weight_lbs": 20.0, "is_base": false, "inventory_var": ""}], false, "Test")
	await _frames(4)
	_ok("first grain highlighted on open", wg._grain_list.get_selected_items() == PackedInt32Array([0]))
	wg._grain_list.item_activated.emit(0); await _frames(2)
	wg._complete_current_grain(0.9); await _frames(2)
	await create_timer(wg.AUTO_NEXT_DELAY + 0.3, true).timeout
	_ok("Munich starts by itself after Crystal", wg._active_index == 1 and wg._phase != wg.Phase.IDLE)
	wg.queue_free(); await _frames(3)
	print("=== grain-out + auto next: %d fail(s)" % fails)
	quit(fails)
