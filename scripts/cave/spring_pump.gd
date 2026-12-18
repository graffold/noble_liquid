# spring_pump.gd — the pump station at the cave's limestone spring (user 11-26).
# Sits on CaveState.SPRING_CELL once the spring is found (cave_dig_controller
# places / shows it with the spring art). Everything that moves the still's
# water happens HERE, down at the water:
#   • the OG's old pitcher pump — leathers rotted; fix it with gaskets (Theo
#     brings two), then WORK THE HANDLE: a tankful up the old pipe to the
#     still's header tank (40 min). A mash takes one tankful, a run one more.
#   • or put in a BATTERY PUMP ($300) — it pumps for you, using battery per job
#     (solar's no good underground). Swap the battery when it's flat.
extends ForestMenuNode

func _ms():
	return get_node_or_null("/root/MoonshineState")

func _ready() -> void:
	prompt = "The spring pump"
	zone_size = Vector2(120, 120)
	super._ready()
	var ms = _ms()
	if ms:
		ms.changed.connect(queue_redraw)

func _title() -> String:
	return "The spring pump"

func _subtitle() -> String:
	return "Deepstone Dark, straight out of the limestone. The OG's old pipe runs from here up to the still."

func _fill(body: VBoxContainer) -> void:
	var ms = _ms()
	if ms == null:
		return
	var tank := "Still's tank: %d / %d tankfuls  (a mash takes 1, a run 1)" % [ms.still_water, Moonshine.TANK_FILLS]
	body.add_child(_lbl(tank, 13, Color(0.55, 0.85, 0.9)))
	# the hand pump
	body.add_child(_lbl("The OG's hand pump", 14, Color(0.9, 0.85, 0.7)))
	if not ms.hand_pump_fixed:
		body.add_child(_lbl("An old cast-iron pitcher pump bolted to the rock. The leathers inside are rotted to nothing.", 12, Color(0.8, 0.78, 0.7)))
		var why: String = ms.hand_pump_fix_reason()
		body.add_child(_btn("Fix it — new leathers  (%d gaskets · %d min)" % [Moonshine.HAND_PUMP_GASKETS, int(Moonshine.HAND_PUMP_FIX_MINUTES)],
				func(): _do(ms.fix_hand_pump(), "It wheezes, coughs… and water comes up. Works like the day he left it."), why != ""))
		if why != "":
			body.add_child(_lbl(why, 11, Color(0.85, 0.65, 0.45)))
	else:
		var why2: String = ms.hand_pump_reason()
		body.add_child(_btn("Work the handle — one tankful up to the still  (%d min)" % int(Moonshine.HAND_PUMP_MINUTES),
				func(): _do(ms.hand_pump(), "Your arms burn, but the still's got water."), why2 != ""))
		if why2 != "":
			body.add_child(_lbl(why2, 11, Color(0.85, 0.65, 0.45)))
	# the battery pump
	body.add_child(_lbl("Battery pump — saves your arms", 14, Color(0.9, 0.85, 0.7)))
	if not ms.cave_pump:
		body.add_child(_lbl("Pumps every mash and run for you, off a battery. Solar's no good down here: there's no sun to charge it.", 12, Color(0.8, 0.78, 0.7)))
		var pwhy: String = ms.cave_pump_block_reason()
		body.add_child(_btn("Put in a battery pump  ($%d · %d min)" % [int(ms.cave_pump_price()), int(Moonshine.CAVE_PUMP_MINUTES)],
				func(): _do(ms.install_cave_pump(), "Pump's in. Every mash and run uses some of its battery."), pwhy != ""))
		if pwhy != "":
			body.add_child(_lbl(pwhy, 11, Color(0.85, 0.65, 0.45)))
	else:
		var ch: int = int(round(ms.cave_pump_charge))
		body.add_child(_lbl("Battery: %d%%  (a mash uses %d%%, a run %d%%). When it's flat, the hand pump still works." % [
				ch, int(Moonshine.CAVE_PUMP_DRAIN_MASH), int(Moonshine.CAVE_PUMP_DRAIN_RUN)], 12,
				Color(1.0, 0.55, 0.4) if ch < int(Moonshine.CAVE_PUMP_DRAIN_MASH) else Color(0.75, 0.85, 0.75)))
		if ch < 100:
			body.add_child(_btn("Swap the battery  ($%d, or free off a solar bank)" % int(Trails.SWAP_PRICE),
					func(): _do("", ms.swap_cave_battery())))

func _draw() -> void:
	var ms = _ms()
	var fixed: bool = ms != null and ms.hand_pump_fixed
	# pitcher pump on a stone plinth, beside the pool
	var x := 34.0
	draw_rect(Rect2(x - 12, 8, 24, 14), Color(0.42, 0.4, 0.37))                          # plinth
	var iron := Color(0.24, 0.25, 0.26) if fixed else Color(0.42, 0.24, 0.14)            # rust until fixed
	draw_rect(Rect2(x - 6, -30, 12, 38), iron)                                            # barrel
	draw_rect(Rect2(x - 8, -34, 16, 6), iron.lightened(0.1))                              # cap
	draw_line(Vector2(x - 6, -14), Vector2(x - 20, -8), iron, 4.0)                        # spout
	var ang := -0.5 if fixed else 0.35                                                    # handle (hangs loose when broken)
	draw_line(Vector2(x + 6, -30), Vector2(x + 6, -30) + Vector2(cos(ang), sin(ang)) * 26.0, iron.lightened(0.15), 3.0)
	if fixed:
		draw_circle(Vector2(x - 21, -5), 2.5, Color(0.55, 0.85, 0.95, 0.9))                # a drip
	if ms != null and ms.cave_pump:
		# battery pump box + cable
		draw_rect(Rect2(-52, 0, 26, 20), Color(0.2, 0.32, 0.45))
		draw_rect(Rect2(-49, 3, 10, 6), Color(0.3, 0.9, 0.4) if ms.cave_pump_charge > 15.0 else Color(0.95, 0.35, 0.3))
		draw_line(Vector2(-26, 10), Vector2(-8, 14), Color(0.1, 0.1, 0.1), 2.0)
