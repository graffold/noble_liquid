# trailhead.gd — the sign where a trail meets the forest (TrailState.TRAILS[trail].trailhead).
# Walk up + E: who hikes it, hikers today, and build the connector path from the
# brewery's forest exit.
extends ForestMenuNode

var trail: String = "farm"

func _ready() -> void:
	prompt = "%s trailhead" % Trails.trail_name(trail)
	zone_size = Vector2(110, 90)
	super._ready()

func _title() -> String:
	return Trails.trail_name(trail)

func _subtitle() -> String:
	var td: Dictionary = Trails.TRAILS[trail]
	return "%s · %s" % [str(td.surface).capitalize(), str(td.crowd)]

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	body.add_child(_lbl("About %d hikers today." % ts.hikers_today(trail), 14, Color(0.85, 0.8, 0.7)))
	if ts.is_connected_trail(trail):
		body.add_child(_lbl("✓ Your path from the brewery reaches this trail.", 13, Color(0.6, 0.9, 0.6)))
		var spots: Array = []
		for s in Trails.SPOTS:
			if str(Trails.SPOTS[s].trail) == trail:
				spots.append("%s%s" % [Trails.spot_name(str(s)), " (your fridge)" if ts.stops.has(s) else ""])
		body.add_child(_lbl("Quiet spots for a hidden fridge: " + ", ".join(spots), 12, Color(0.75, 0.72, 0.62)))
	else:
		body.add_child(_lbl("Build a path from the brewery to reach this trail — then you can set up spots along it.", 13, Color(0.85, 0.8, 0.7)))
		var why: String = ts.connect_block_reason(trail)
		var mins: int = int(Trails.TRAILS[trail].connect_minutes)
		body.add_child(_btn("Build the path (%s · %d h)" % [ts.connect_cost_text(trail), int(mins / 60.0)],
				func(): _do(ts.connect_trail(trail), "Path built."), why != ""))
		if why != "":
			body.add_child(_lbl(why, 11, Color(0.9, 0.55, 0.45)))

func _draw() -> void:
	draw_rect(Rect2(-3, -46, 6, 46), Color(0.36, 0.25, 0.14))              # post
	draw_rect(Rect2(-34, -62, 68, 24), Color(0.5, 0.36, 0.2))              # board
	draw_rect(Rect2(-34, -62, 68, 24), Color(0.25, 0.17, 0.09), false, 2.0)
	var col: Color = Trails.TRAILS[trail].color
	draw_rect(Rect2(-26, -54, 52, 8), col.lightened(0.3))
