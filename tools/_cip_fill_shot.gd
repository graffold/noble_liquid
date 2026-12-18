# _cip_fill_shot.gd — renders the CIP popup FILL view for several tanks/levels.
# Run NOT headless: godot --path <project> --script tools/_cip_fill_shot.gd
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _stub(cap: float, form: String, orient: String) -> Node:
	var src := "extends Node2D\nvar capacity_bbl: float = %s\nvar tank_form: String = \"%s\"\nvar orientation: String = \"%s\"\nvar cip_sprayball: String = \"static\"\nvar cip_phase: String = \"idle\"\nvar last_cip_result = {}\nvar tank_id: int = 1\nfunc get_display_name() -> String: return \"FV 1\"\n" % [cap, form, orient]
	var s := GDScript.new()
	s.source_code = src
	s.reload()
	var n = s.new()
	var VF = load("res://scripts/brewing/vessel_factory.gd")
	var d: Dictionary = VF.horizontal_dims(int(cap)) if orient == "horizontal" else VF.fermentor_dims(int(cap), form)
	n.set_meta("d", d)
	return n

func _run() -> void:
	await process_frame
	var CS = load("res://scripts/brewing/cip_session.gd")
	var Pop = load("res://scripts/brewing/cip_popup.gd")
	# [name, bbl, form, orient, fill: "aim" | "prime" | "manway" | gallons]
	var cases := [["fv5_aim", 5.0, "normal", "vertical", "aim"], ["fv5_over", 5.0, "normal", "vertical", "cone"],
		["fv30_aim", 30.0, "normal", "vertical", "aim"], ["fv30_manway", 30.0, "normal", "vertical", "manway"],
		["fv50_stubby_aim", 50.0, "stubby", "vertical", "aim"], ["fvh30_aim", 30.0, "horizontal", "horizontal", "aim"]]
	for c in cases:
		var t = _stub(c[1], c[2], c[3])
		root.add_child(t)
		var p = Pop.new()
		root.add_child(p)
		p.open_for_tank(t)
		match String(c[4]):
			"aim": p._water_gal = p._fill_target
			"cone": p._water_gal = p._cone_full * 1.1
			"manway": p._water_gal = p._manway_max; p._overflowing = true
		p._show_stage()
		p._tank_view.queue_redraw()
		for i in 8:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png("res://bot_reports/cip_fill/%s.png" % c[0])
		print("saved ", c[0], "  water ", p._water_gal, " prime ", p._min_water, " aim ", p._fill_target, " cone ", p._cone_full, " manway ", p._manway_max)
		p.queue_free(); t.queue_free()
		await process_frame
	quit()
