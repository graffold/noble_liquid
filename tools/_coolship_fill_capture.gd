extends SceneTree
## Coolship fill minigame check (12-14).
##   godot --path . -s tools/_coolship_fill_capture.gd -- <out_dir>
## Logic: a steady fill loses nothing, a wide-open pump splashes, both finish.
## Shots (needs a window): ready, mid-fill (spreading), splashing, done.

func _init() -> void:
	call_deferred("_run")

func _mk() -> CoolshipFillMinigame:
	var mg := CoolshipFillMinigame.new()
	root.add_child(mg)
	mg.start({"recipe_name": "Test Lambic", "wort_srm": 5.0, "bbl": 5.0, "air_temp_f": 50.0})
	return mg

func _drive(mg: CoolshipFillMinigame, pump_v: float, secs: float) -> void:
	if mg.phase == CoolshipFillMinigame.Phase.READY:
		mg._on_start_pressed()
	mg._dial.value = pump_v
	mg.pump = pump_v
	var t := 0.0
	while t < secs and mg.phase == CoolshipFillMinigame.Phase.PUMPING:
		mg.step(0.05)
		t += 0.05

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else ""
	var ok := true

	# ── logic ──
	var a := _mk()
	_drive(a, 0.6, 200.0)
	print("[coolship] steady: phase=%d pan=%.1f gal lost=%.2f temp=%.1f secs=%.1f" % [a.phase, a.pan_gal, a.lost_gal, a.pan_temp_f, a._fill_sec])
	ok = ok and a.phase == CoolshipFillMinigame.Phase.DONE and a.lost_gal < 0.01 and a.pan_temp_f > 180.0
	var r: Dictionary = a.result()
	a._finish()
	var b := _mk()
	_drive(b, 1.0, 200.0)
	print("[coolship] wide open: pan=%.1f lost=%.2f temp=%.1f" % [b.pan_gal, b.lost_gal, b.pan_temp_f])
	ok = ok and b.phase == CoolshipFillMinigame.Phase.DONE and b.lost_gal > 1.0
	b._finish()
	var c := _mk()
	_drive(c, 0.2, 400.0)
	print("[coolship] trickle: temp=%.1f secs=%.1f" % [c.pan_temp_f, c._fill_sec])
	ok = ok and c.pan_temp_f < r["pan_temp_f"]
	c._finish()
	print("[coolship] LOGIC %s" % ("PASS" if ok else "FAIL"))
	await process_frame

	# ── shots ──
	if out != "" and DisplayServer.get_name() != "headless":
		var m := _mk()
		await _frames(20)
		_shot(out + "/coolship_0_ready.png")
		m._on_start_pressed()
		m._dial.value = 0.6
		m.pump = 0.6
		await _frames(150)   # ~2.5 s live: spreading from the inlet
		_shot(out + "/coolship_1_filling.png")
		await _frames(420)
		_shot(out + "/coolship_2_deep.png")
		m._dial.value = 1.0
		m.pump = 1.0
		await _frames(90)
		_shot(out + "/coolship_3_splash.png")
		while m.phase == CoolshipFillMinigame.Phase.PUMPING:
			await process_frame
		await _frames(60)
		_shot(out + "/coolship_4_done.png")
		m._finish()
	quit(0 if ok else 1)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(p: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(p)
	print("[coolship] shot ", p)
