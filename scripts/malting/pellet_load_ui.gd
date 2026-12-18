# pellet_load_ui.gd — shared "mill whole cones → pellets" loader.
#
# Both the MILL station and the De-leaf/INTAKE use this to START a PelletPressState
# batch (dried whole cones → T90 pellets). The finished pellets are collected at the
# PELLET PRESS. Whole cone → pellet is one-way; pellets never go back to cone.
#
# Static so any station can drop the same controls into its own panel without
# duplicating the wiring. After start_batch, PelletPressState.batch_changed fires and
# each station's ready-banner refreshes on its own.
class_name PelletLoadUI
extends RefCounted

## Fill `vbox` with the loader. `ps` is the PelletPressState autoload; `close` and
## `toast` are Callables supplied by the host station (toast takes one String arg).
static func build(vbox: VBoxContainer, ps, close: Callable, toast: Callable) -> void:
	var sources: Array = ps.available_sources()
	if sources.is_empty():
		var none := Label.new()
		none.text = "No dried whole cones on hand.\nDry cones at the Kiln first, then mill them into pellets."
		none.add_theme_color_override("font_color", Color(0.85, 0.6, 0.45))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(none)
		return

	var st := { "hop_var": sources[0]["hop_var"], "star": int(sources[0]["star"]), "amount": 0.0 }

	vbox.add_child(_section("Whole cones to mill"))
	var var_opt := OptionButton.new()
	for i in sources.size():
		var s: Dictionary = sources[i]
		var_opt.add_item("%s  (%d oz)" % [s["display"], int(s["oz"])], i)
	vbox.add_child(var_opt)

	vbox.add_child(_section("Amount to load (oz)"))
	var amount := SpinBox.new()
	amount.step = 4.0
	amount.min_value = PelletPressState.MIN_BATCH_OZ
	vbox.add_child(amount)

	var cap_lbl := Label.new()
	cap_lbl.add_theme_font_size_override("font_size", 11)
	cap_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	vbox.add_child(cap_lbl)

	var estimate := Label.new()
	estimate.add_theme_font_size_override("font_size", 15)
	estimate.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	estimate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(estimate)

	var start_btn := Button.new()
	start_btn.text = "Start Milling"
	start_btn.custom_minimum_size = Vector2(0, 42)
	vbox.add_child(start_btn)

	var refresh := func():
		var maxb: float = ps.max_batch_for(String(st["hop_var"]), int(st["star"]))
		amount.max_value = max(PelletPressState.MIN_BATCH_OZ, maxb)
		var out_oz: float = PelletPressState.estimate_output(float(st["amount"]))
		estimate.text = "≈ %d oz pellets  ·  collect at the Pellet Press tomorrow" % int(round(out_oz))
		cap_lbl.text = "%d oz cones → ~%d oz pellets. You have %d oz whole cones of this grade." % [
			int(float(st["amount"])), int(round(out_oz)), int(maxb)]
		start_btn.disabled = float(st["amount"]) < PelletPressState.MIN_BATCH_OZ or float(st["amount"]) > maxb

	var reset_amount := func():
		var maxb: float = ps.max_batch_for(String(st["hop_var"]), int(st["star"]))
		amount.max_value = max(PelletPressState.MIN_BATCH_OZ, maxb)
		amount.value = clamp(maxb, PelletPressState.MIN_BATCH_OZ, maxb)
		st["amount"] = amount.value
		refresh.call()

	var_opt.item_selected.connect(func(idx: int):
		st["hop_var"] = sources[idx]["hop_var"]
		st["star"] = int(sources[idx]["star"])
		reset_amount.call()
	)
	amount.value_changed.connect(func(v: float):
		st["amount"] = v
		refresh.call()
	)
	start_btn.pressed.connect(func():
		var err: String = ps.start_batch(String(st["hop_var"]), int(st["star"]), float(st["amount"]))
		if err == "":
			toast.call("Milling started — collect the pellets at the Pellet Press tomorrow.")
			close.call()
		else:
			toast.call(err)
	)

	reset_amount.call()

static func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.6, 0.75, 0.55))
	return l
