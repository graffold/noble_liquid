# hidden_taproom_stop.gd — the fridge spot in the middle of a secret taproom clearing
# (child of HiddenTaproomSpot; the numbers live in TrailState.stops, so guests come and
# go while you're away). The first time you walk in it opens by itself: what a perfect
# spot for a beer, and what it still needs. After that, walk up + E: set it up, see what
# the guests drank, do the rounds, ask the ranger for a permit, build it up (LegalTaproom).
class_name HiddenTaproomStop
extends ForestMenuNode

const TRASH_AT := Vector2(-52, -4)

var spot: String = ""
var _just_found := false
var _page := ""                # "" | "permit" | "build" | "staff"
var _stickers := false         # you just set down the OG's fridge
var _report: Dictionary = {}   # what the rounds you just did brought in
var _body_solid: StaticBody2D = null

func _ready() -> void:
	prompt = Trails.spot_name(spot)
	zone_size = Vector2(150, 110)
	super._ready()
	material = CanvasItemMaterial.new()   # its own, so the winter snow coat leaves the fridge easy to spot
	_body_solid = StaticBody2D.new()
	add_child(_body_solid)
	_solid("Fridge", Vector2(46, 12), Vector2(0, -4))
	_solid("Trash", Vector2(20, 10), TRASH_AT + Vector2(0, -3))
	var ts = _ts()
	if ts:
		ts.changed.connect(_sync)
	_sync()

func _solid(nm: String, size: Vector2, at: Vector2) -> void:
	var cs := CollisionShape2D.new()
	cs.name = nm
	var sh := RectangleShape2D.new()
	sh.size = size
	cs.shape = sh
	cs.position = at
	_body_solid.add_child(cs)

func _sync() -> void:
	var ts = _ts()
	var s: Dictionary = ts.stop(spot) if ts else {}
	(_body_solid.get_node("Fridge") as CollisionShape2D).set_deferred("disabled", s.is_empty())
	# with a tap bar in front, you can reach it from the guests' side too
	var tall := LegalTaproom.has(ts, spot, "taps") if ts else false
	for c in get_children():
		if c is CollisionShape2D:
			(c.shape as RectangleShape2D).set_deferred("size", Vector2(170, 260) if tall else zone_size)
	(_body_solid.get_node("Trash") as CollisionShape2D).set_deferred("disabled", int(s.get("trash_cans", 0)) == 0)
	queue_redraw()

## Tall things: drawn over the player when they walk round the back.
func _process(_delta: float) -> void:
	var pl = get_tree().get_first_node_in_group("player")
	if pl is Node2D:
		z_index = 1 if (pl as Node2D).global_position.y + 28.0 < global_position.y else 0

func show_discovery() -> void:
	_just_found = true
	open_menu()

func _close() -> void:
	super._close()
	_page = ""
	_just_found = false
	_stickers = false
	_report = {}

func _title() -> String:
	return "A perfect spot for a beer" if _just_found else Trails.spot_name(spot)

func _subtitle() -> String:
	var t := Trails.trail_name(str(Trails.spot_def(spot).trail))
	return ("%s · just off the %s" % [Trails.spot_name(spot), t]) if _just_found else ("Legal taproom · on the %s map" if LegalTaproom.is_legal(_ts(), spot) else "Secret taproom · just off the %s") % t

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	if _page != "" and ts.stops.has(spot):
		match _page:
			"permit": _fill_permit(body, ts)
			"build": _fill_build(body, ts)
			"staff": _fill_staff(body, ts)
		body.add_child(_btn("Back", func(): _go("")))
	elif ts.stops.has(spot):
		_fill_open(body, ts)
	else:
		_fill_empty(body, ts)

const GOLD := Color(0.95, 0.8, 0.5)
const CREAM := Color(0.85, 0.8, 0.7)
const DIM := Color(0.75, 0.7, 0.6)

func _fill_empty(body: VBoxContainer, ts) -> void:
	if _just_found:
		body.add_child(_lbl("You push through the leaves and stop. Logs, stumps, a bit of sky. This would be the perfect spot for a beer.", 15, CREAM))
		body.add_child(_lbl("It's right near the trail, but nobody would ever know it's here.", 13, CREAM))
	var ogs: bool = ts.is_ogs(spot)
	if ogs:
		body.add_child(_lbl("The OG had an old solar fridge for a spot like this. It's covered in bird stickers and it still runs, it just needs a little TLC.", 13, CREAM))
	var fridge := "that fridge" if ogs else "a solar powered fridge"
	body.add_child(_lbl("It already has seats. All it needs is %s and a trash can. Then you just come by and restock it, and people get to taste your beer." % fridge, 13, CREAM))
	if _just_found:
		body.add_child(_lbl("\"Now this is my type of social media.\"", 15, Color(0.95, 0.8, 0.5)))
	_option(body, ts, false, ("Fix up the OG's fridge ($%d)" if ogs else "Buy a solar fridge ($%d)") % int(ts.fridge_price(spot)))
	if not ogs or ts.setup_block_reason(spot, true) == "":
		_option(body, ts, true, "Carry in the solar fridge you made")
		body.add_child(_lbl("You can build a solar fridge in the metal shop.", 11, DIM))

func _option(body: VBoxContainer, ts, made: bool, text: String) -> void:
	var why: String = ts.setup_block_reason(spot, made)
	body.add_child(_btn(text, func(): _set_up(ts, made), why != ""))
	if why != "":
		body.add_child(_lbl(why, 12, Color(0.9, 0.55, 0.45)))

func _set_up(ts, made: bool = false) -> void:
	var ogs: bool = ts.is_ogs(spot) and not made
	var err: String = ts.setup_offgrid(spot, made)
	_stickers = ogs and err == ""
	var pl = get_tree().get_first_node_in_group("player")
	if err == "" and pl is Node2D and (pl as Node2D).global_position.distance_to(global_position) < 50.0:
		(pl as Node2D).global_position = global_position + Vector2(0, 46)   # step back: the fridge goes where you stood
	_do(err, "The panel catches the sun and the fridge hums. Now a trash can, and some beer.")

func _go(page: String) -> void:
	_page = page
	_do("", "")

## What the ranger wants to see before he'll make it legal.
func _fill_permit(body: VBoxContainer, ts) -> void:
	body.add_child(_lbl("\"I can't write a permit for a fridge I never saw. But run it right and I'll make it official.\"", 15, GOLD))
	for c in LegalTaproom.permit_checks(ts, spot):
		body.add_child(_lbl(("✓  %s" if bool(c.ok) else "•  %s") % c.text, 14, Color(0.6, 0.85, 0.55) if bool(c.ok) else CREAM))
	body.add_child(_lbl("Legal means kegs, taps, lights and bigger crowds. It also goes on the trail map, so nobody will say \"%s\" about it any more. You can't undo it. Your other spots stay secret." % SocialLines.CODE_WORD, 13, CREAM))
	var why := LegalTaproom.permit_block_reason(ts, spot)
	body.add_child(_btn("Get the permit ($%d)" % int(LegalTaproom.PERMIT_PRICE), func(): _permit(ts), why != ""))
	if why != "":
		body.add_child(_lbl(why, 12, Color(0.9, 0.55, 0.45)))

func _permit(ts) -> void:
	var err := LegalTaproom.get_permit(ts, spot)
	if err == "":
		_page = "build"
	_do(err, "It's official. The sign's up!")

func _fill_build(body: VBoxContainer, ts) -> void:
	for id in LegalTaproom.UPGRADES:
		var u: Dictionary = LegalTaproom.UPGRADES[id]
		if LegalTaproom.has(ts, spot, id):
			body.add_child(_btn("✓  %s" % u.name, func(): pass, true))
			body.add_child(_lbl(u.text, 11, DIM))
			continue
		var row := HBoxContainer.new()
		var make := _btn("Build: %s" % u.name, func(): _build(ts, id, true), LegalTaproom.build_block_reason(ts, spot, id, true) != "")
		make.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(make)
		row.add_child(_btn("or buy it ($%d)" % int(u.price), func(): _build(ts, id, false), LegalTaproom.build_block_reason(ts, spot, id) != ""))
		body.add_child(row)
		var parts: Array = LegalTaproom.parts_of(ts, id)
		var ready := parts.all(func(p): return p.have >= p.need)
		body.add_child(_lbl(" · ".join(parts.map(func(p): return "%s %d/%d" % [p.name, mini(p.have, p.need), p.need])), 12, Color(0.6, 0.85, 0.55) if ready else CREAM))
		var t := str(u.text)
		if u.has("needs") and not LegalTaproom.has(ts, spot, str(u.needs)):
			t += " " + LegalTaproom.build_block_reason(ts, spot, id)
		body.add_child(_lbl(t, 11, DIM))

func _build(ts, id: String, made: bool) -> void:
	var err := LegalTaproom.build(ts, spot, id, made)
	var pl = get_tree().get_first_node_in_group("player")
	if err == "" and pl is Node2D and (pl as Node2D).global_position.distance_to(global_position) < 130.0:
		# come round to the guests' side: the bar goes where you stood
		(pl as Node2D).global_position = global_position - HiddenTaproomSpot.FRIDGE_AT + LegalTaproomDecor.GUEST_SIDE
	_do(err, "%s: done." % LegalTaproom.UPGRADES[id].name)

func _fill_staff(body: VBoxContainer, ts) -> void:
	body.add_child(_lbl("Whoever runs it pours the taps, picks up the empties and sends the money home every night. They're on their normal wage.", 13, CREAM))
	var now := LegalTaproom.worker(ts, spot)
	if now:
		body.add_child(_lbl("%s is running it." % now.employee_name, 15, GOLD))
		body.add_child(_btn("Send %s back to the brewery" % now.employee_name, func(): _do(LegalTaproom.post_worker(ts, spot, ""), "Nobody's running it now.")))
	var free: Array = LegalTaproom.free_staff(ts)
	for e in free.slice(0, 5):
		body.add_child(_btn("%s ($%d a day)" % [e.employee_name, int(e.daily_wage)],
				func(): _do(LegalTaproom.post_worker(ts, spot, e.id), "%s is on their way." % e.employee_name)))
	if free.is_empty() and now == null:
		body.add_child(_lbl("Everyone's on a team at the brewery. Hire someone, or take somebody off their team.", 12, Color(0.9, 0.55, 0.45)))

func _fill_open(body: VBoxContainer, ts) -> void:
	var s: Dictionary = ts.stop(spot)
	var legal := LegalTaproom.is_legal(ts, spot)
	var staff := LegalTaproom.worker(ts, spot)
	var beers: int = ts.fridge_cans(spot)
	if _stickers:   # the first fridge, the first time
		body.add_child(_lbl("\"Bird stickers, huh? I guess that really works now.\"", 15, GOLD))
	body.add_child(_lbl("Fridge: %d / %d beers%s" % [beers, Trails.fridge_cap(spot), "  (running warm: cloudy days)" if bool(s.warm) else ""], 16, CREAM))
	var inside: Array = []
	for b in s.fridge:
		inside.append("%s ×%d" % [b, int(s.fridge[b].cans)])
	if not inside.is_empty():
		body.add_child(_lbl(" · ".join(inside), 12, DIM))
	if LegalTaproom.has(ts, spot, "taps"):
		var on: Array = (s.kegs as Array).map(func(k): return "%s (%d pints)" % [k.beer, int(k.pints)])
		var t2 := "On tap: %s" % (" · ".join(on) if not on.is_empty() else "nothing yet. Send a keg from the brewery computer (Trails tab)")
		if not (s.coming as Array).is_empty():
			t2 += " · %d on the way" % (s.coming as Array).size()
		body.add_child(_lbl(t2, 13, CREAM))
		if staff == null:
			body.add_child(_lbl("Nobody's here to pour. The taps are closed.", 12, Color(0.9, 0.55, 0.45)))
	var since: Dictionary = s.get("since", {})
	var days := int(since.get("days", 0))
	if not _report.is_empty():
		_fill_report(body)
	elif days > 0:
		var t := "Since you were last here (%d day%s): %d people had a beer" % [days, "" if days == 1 else "s", int(since.drank)]
		if int(since.missed) > 0:
			t += ", %d found it empty" % int(since.missed)
		body.add_child(_lbl(t + ".", 14, Color(0.95, 0.8, 0.5)))
	body.add_child(_lbl("Cash jar: about $%d · Empties: %d in the trash (holds %d), %d on the ground\nAll time: %d beers tasted here%s" % [
			int(round(float(s.cash))), int(s.trash), int(s.trash_cans) * Trails.TRASH_CAN_HOLDS, int(s.litter),
			int(s.served_total), _favourite(s)], 12, CREAM))
	if legal:
		body.add_child(_lbl("%s is running it: tidying up and sending the money home (about $%d last night)." % [staff.employee_name, int(round(float(s.get("banked", 0.0))))] if staff else "Nobody's running it, so the empties and the jar are yours to do.", 12, GOLD))
	elif bool(s.ranger_known):
		body.add_child(_lbl("A ranger's note is tucked on the fridge: \"Keep it tidy.\" He checks in now and then.", 12, Color(0.95, 0.8, 0.5)))
	var carried: int = ts.carried_cans()
	body.add_child(_btn("Do the rounds (stock %d beers · empty the jar · bag the trash)" % mini(carried, Trails.fridge_cap(spot) - beers),
			func(): _rounds(ts)))
	if legal:
		var row := HBoxContainer.new()
		for b in [_btn("Build it up", func(): _go("build")), _btn("Who runs it", func(): _go("staff"))]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(b)
		body.add_child(row)
	elif int(s.served_total) > 0:
		body.add_child(_btn("Ask the ranger about a permit", func(): _go("permit")))
	if staff == null and int(s.trash_cans) < Trails.MAX_TRASH_CANS:
		body.add_child(_btn("Set out a%s trash can ($%d)" % ["" if int(s.trash_cans) == 0 else "nother", int(Trails.TRASH_CAN_PRICE)],
				func(): _do(ts.add_trash_can(spot), "Trash can set out.")))
	if int(s.served_total) > 0 and not legal:
		body.add_child(_lbl(("The OG's bird stickers started it: " if bool(s.get("og", false)) else "") + "those in the know say \"%s\" on the feed. The feeder is your fridge." % SocialLines.CODE_WORD, 11, DIM))
	if carried <= 0:
		body.add_child(_lbl("You're not carrying any beer. Press E at a pallet of cases in the brewery, or use the computer there (Trails tab).", 11, DIM))
	if ts.bagged > 0:
		body.add_child(_lbl("You're carrying %d empties. They get recycled when you walk into the brewery." % ts.bagged, 11, DIM))

func _rounds(ts) -> void:
	_report = ts.do_rounds(spot)
	_do("", "Stocked %d beers, bagged %d empties to take home.%s" % [int(_report.stocked), int(_report.trash) + int(_report.litter),
			" %d wouldn't fit: come back for them." % int(_report.left) if int(_report.left) > 0 else ""])

## What this visit brought in: the money, and who wants to see the brewery now.
func _fill_report(body: VBoxContainer) -> void:
	var drank := int(_report.drank)
	if drank <= 0:
		body.add_child(_lbl("Nobody's been by since your last visit.", 14, GOLD))
		return
	var banked := float(_report.get("banked", 0.0))
	var from := "You took $%d from the jar" % int(round(float(_report.cash)))
	if banked > 0.0:
		from = "$%d came home while you were away" % int(round(banked)) + ("" if float(_report.cash) < 1.0 else ", and you took $%d from the jar" % int(round(float(_report.cash))))
	body.add_child(_lbl("%s: %d beers, about $%.2f each." % [from, drank, (float(_report.cash) + banked) / drank], 16, GOLD))
	var fans := int(_report.fans)
	var t := "%d of those %d people want to see the brewery now. Watch for new faces in your taproom." % [fans, drank]
	if fans * 3 < drank:
		t = "Only %d of those %d people got curious about the brewery. Better, colder beer wins them over." % [fans, drank]
	body.add_child(_lbl(t, 13, CREAM))
	if int(_report.missed) > 0:
		body.add_child(_lbl("%d more found the fridge empty." % int(_report.missed), 12, Color(0.9, 0.55, 0.45)))

func _favourite(s: Dictionary) -> String:
	var best := ""
	var n := 0
	var all: Dictionary = s.get("beers", {})
	for b in all:
		if int(all[b]) > n:
			n = int(all[b])
			best = str(b)
	return "" if best == "" else ". Favourite: %s" % best

static func rounds_text(r: Dictionary) -> String:
	var t := "Stocked %d beers, collected $%d, bagged %d empties to take home." % [int(r.stocked), int(round(float(r.cash))), int(r.trash) + int(r.litter)]
	if int(r.left) > 0:
		t += " %d wouldn't fit: come back for them." % int(r.left)
	return t

func _draw() -> void:
	var ts = _ts()
	var s: Dictionary = ts.stop(spot) if ts else {}
	if s.is_empty():
		return
	var n: int = ts.fridge_cans(spot)
	var fill := "empty" if n == 0 else ("full" if n > int(Trails.fridge_cap(spot) * 0.5) else "some")
	TaproomProps.draw(self, ("fridge_og_" if bool(s.get("og", false)) else "fridge_") + fill, Vector2.ZERO)
	for i in int(s.get("trash_cans", 0)):
		var room := int(s.trash) - i * Trails.TRASH_CAN_HOLDS
		TaproomProps.draw(self, "trash_can_full" if room >= int(Trails.TRASH_CAN_HOLDS * 0.8) else "trash_can", TRASH_AT + Vector2(-26 * i, 5 * i))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(spot)
	for i in mini(int(s.get("litter", 0)), 16):
		var a := rng.randf() * TAU
		TaproomProps.draw(self, "empty_bottle" if i % 4 == 3 and _has_bottles(s) else "empty_can", Vector2(cos(a) * rng.randf_range(50, 100), 50 + sin(a) * rng.randf_range(15, 60)))

static func _has_bottles(s: Dictionary) -> bool:
	for b in s.get("beers", {}):
		if str(b).ends_with("(bottles)"):
			return true
	return false
