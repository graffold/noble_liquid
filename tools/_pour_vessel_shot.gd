# _pour_vessel_shot.gd — renders the CIP caustic pour (cylinder + pitcher) to PNG.
# Run NOT headless: godot --path <project> --script tools/_pour_vessel_shot.gd
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var CS = load("res://scripts/brewing/cip_session.gd")
	var EP = load("res://scripts/brewing/enzyme_pour_minigame.gd")
	# [name, water gal, temp °F, aim %, poured fraction of target]
	var cases := [["cyl_5bbl_cold_2pct", 22.3, 70.0, 2.0, 0.7],
		["cyl_5bbl_cold_1pct", 22.3, 70.0, 1.0, 0.7],
		["pitcher_15bbl_hot_1p5", 67.0, 150.0, 1.5, 0.85],
		["pitcher_100bbl_cold_2pct", 446.0, 70.0, 2.0, 0.5]]
	for c in cases:
		var water: float = c[1]
		var std_pct: float = CS.standard_pct_for_temp(c[2])
		var tgt: float = CS.target_caustic_oz(water, c[3])
		var v: Dictionary = EP.pick_vessel(maxf(tgt, CS.target_caustic_oz(water, 3.0)))
		var mg = EP.new()
		mg.start({"target_oz": tgt, "available_oz": 99999.0, "title": "Measure the Caustic",
			"target_text": "Target: %.0f oz = %.2f%% of %.1f gal water" % [tgt, c[3], water],
			"accent": Color(0.95, 0.75, 0.35), "vessel": v["kind"], "capacity_oz": v["capacity_oz"],
			"ref_oz": CS.target_caustic_oz(water, std_pct), "ref_label": "std %.1f%%" % std_pct,
			"tolerance_scale": maxf(1.0, tgt / 20.0)})
		root.add_child(mg)
		mg._current_oz = tgt * float(c[4])
		mg._update_visual()
		for i in 6:
			await process_frame
		var img: Image = root.get_viewport().get_texture().get_image()
		img.save_png("res://bot_reports/pour_vessel/%s.png" % c[0])
		print("saved ", c[0])
		mg.queue_free()
		await process_frame
	quit()
