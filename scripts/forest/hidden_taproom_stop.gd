# hidden_taproom_stop.gd — the fridge spot in the middle of a secret taproom clearing
# (child of HiddenTaproomSpot; the numbers live in TrailState.stops, so guests come and
# go while you're away). The first time you walk in it opens by itself: what a perfect
# spot for a beer, and what it still needs. After that, walk up + E: set it up, see what
# the guests drank, do the rounds.
class_name HiddenTaproomStop
extends ForestMenuNode

const TRASH_AT := Vector2(-52, -4)

var spot: String = ""
var _just_found := false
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
	_just_found = false

func _title() -> String:
	return "A perfect spot for a beer" if _just_found else Trails.spot_name(spot)

func _subtitle() -> String:
	var t := Trails.trail_name(str(Trails.spot_def(spot).trail))
	return ("%s · just off the %s" % [Trails.spot_name(spot), t]) if _just_found else "Secret taproom · just off the %s" % t

func _fill(body: VBoxContainer) -> void:
	var ts = _ts()
	if ts.stops.has(spot):
		_fill_open(body, ts)
	else:
		_fill_empty(body, ts)

const CREAM := Color(0.85, 0.8, 0.7)
const DIM := Color(0.75, 0.7, 0.6)

func _fill_empty(body: VBoxContainer, ts) -> void:
	if _just_found:
		body.add_child(_lbl("You push through the leaves and stop. Logs, stumps, a bit of sky. This would be the perfect spot for a beer.", 15, CREAM))
		body.add_child(_lbl("It's right near the trail, but nobody would ever know it's here.", 13, CREAM))
	var fridge := "a solar powered fridge (the OG was working on one)" if not ts.og_fridge_used else "a solar powered fridge"
	body.add_child(_lbl("It already has seats. All it needs is %s and a trash can. Then you just come by and restock it, and people get to taste your beer." % fridge, 13, CREAM))
	if _just_found:
		body.add_child(_lbl("\"Now this is my type of social media.\"", 15, Color(0.95, 0.8, 0.5)))
	var ogs: bool = ts.is_ogs(spot)
	_option(body, ts, true, "Finish the OG's fridge with your own solar panel + battery" if ogs else "Carry in the solar fridge you made")
	_option(body, ts, false, ("Buy the parts for the OG's fridge ($%d)" if ogs else "Buy a solar fridge ($%d)") % int(ts.fridge_price(spot)))
	body.add_child(_lbl("Make solar panels, batteries and whole solar fridges in the metal shop.", 11, DIM))

func _option(body: VBoxContainer, ts, made: bool, text: String) -> void:
	var why: String = ts.setup_block_reason(spot, made)
	body.add_child(_btn(text, func(): _set_up(ts, made), why != ""))
	if why != "":
		body.add_child(_lbl(why, 12, Color(0.9, 0.55, 0.45)))

func _set_up(ts, made: bool = false) -> void:
	var err: String = ts.setup_offgrid(spot, made)
	var pl = get_tree().get_first_node_in_group("player")
	if err == "" and pl is Node2D and (pl as Node2D).global_position.distance_to(global_position) < 50.0:
		(pl as Node2D).global_position = global_position + Vector2(0, 46)   # step back: the fridge goes where you stood
	_do(err, "The panel catches the sun and the fridge hums. Now a trash can, and some beer.")

func _fill_open(body: VBoxContainer, ts) -> void:
	var s: Dictionary = ts.stop(spot)
	var beers: int = ts.fridge_cans(spot)
	body.add_child(_lbl("Fridge: %d / %d beers%s" % [beers, Trails.fridge_cap(spot), "  (running warm: cloudy days)" if bool(s.warm) else ""], 16, CREAM))
	var inside: Array = []
	for b in s.fridge:
		inside.append("%s ×%d" % [b, int(s.fridge[b].cans)])
	if not inside.is_empty():
		body.add_child(_lbl(" · ".join(inside), 12, DIM))
	var since: Dictionary = s.get("since", {})
	var days := int(since.get("days", 0))
	if days > 0:
		var t := "Since you were last here (%d day%s): %d people had a beer" % [days, "" if days == 1 else "s", int(since.drank)]
		if int(since.missed) > 0:
			t += ", %d found it empty" % int(since.missed)
		body.add_child(_lbl(t + ".", 14, Color(0.95, 0.8, 0.5)))
	body.add_child(_lbl("Cash jar: about $%d · Empties: %d in the trash (holds %d), %d on the ground\nAll time: %d beers tasted here%s" % [
			int(round(float(s.cash))), int(s.trash), int(s.trash_cans) * Trails.TRASH_CAN_HOLDS, int(s.litter),
			int(s.served_total), _favourite(s)], 12, CREAM))
	if bool(s.ranger_known):
		body.add_child(_lbl("A ranger's note is tucked on the fridge: \"Keep it tidy.\" He checks in now and then.", 12, Color(0.95, 0.8, 0.5)))
	var carried: int = ts.carried_cans()
	body.add_child(_btn("Do the rounds (stock %d beers · empty the jar · bag the trash)" % mini(carried, Trails.fridge_cap(spot) - beers),
			func(): _do("", rounds_text(ts.do_rounds(spot)))))
	if int(s.trash_cans) < Trails.MAX_TRASH_CANS:
		body.add_child(_btn("Set out a%s trash can ($%d)" % ["" if int(s.trash_cans) == 0 else "nother", int(Trails.TRASH_CAN_PRICE)],
				func(): _do(ts.add_trash_can(spot), "Trash can set out.")))
	if carried <= 0:
		body.add_child(_lbl("You're not carrying any beer. Pack cans or bottles on the brewery computer (Trails tab).", 11, DIM))
	if ts.bagged > 0:
		body.add_child(_lbl("You're carrying %d empties. They get recycled when you walk into the brewery." % ts.bagged, 11, DIM))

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
	TaproomProps.draw(self, "fridge_empty" if n == 0 else ("fridge_full" if n > int(Trails.fridge_cap(spot) * 0.5) else "fridge_some"), Vector2.ZERO)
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
