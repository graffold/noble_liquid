# pack_cell_test.gd — a packing table built from small parts (PackCell): the example packs,
# leaving parts out goes wrong the way it should, and a cleverer table is faster.
#   Godot --headless --path . -s res://scripts/tests/pack_cell_test.gd
extends SceneTree

const GAP := 13.0 / 70.0
var fail := 0

func _check(ok: bool, msg: String) -> void:
	print("[CELL] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1

## Runs it with a full belt; returns how many went in.
func _go(t: PackCell, secs: float, hand := true) -> int:
	var n := {"in": 0}
	var offer := func() -> bool:
		n["in"] += 1
		return true
	for i in int(secs / LineSim.STEP):
		t.step(LineSim.STEP, offer, GAP, hand)
	return n["in"]

func _example() -> PackCell:
	var t := PackCell.new({})
	t.example()
	return t

## A divider with a row and a carrier on either side, so one side fills while the other's pushed.
static func two_sides() -> PackCell:
	var t := PackCell.new({})
	t.add("plate", Vector2i(0, 3))
	t.add("divider", Vector2i(1, 3), {"n": 3})
	for x in range(2, 5):
		t.add("plate", Vector2i(x, 2))
	for x in range(2, 8):
		t.add("plate", Vector2i(x, 4))
	t.add("carrier", Vector2i(2, 0))
	t.add("carrier", Vector2i(5, 5))
	var a := t.add("pusher", Vector2i(2, 3), {"d": 3})
	var b := t.add("pusher", Vector2i(5, 3), {"d": 1})
	var see_a := t.add("beam", Vector2i(4, 2))
	var see_b := t.add("beam", Vector2i(7, 4))
	t.add("box", Vector2i(8, 0))
	t.rule(see_a, "see", a, "push")
	t.rule(see_b, "see", b, "push")
	return t

func _init() -> void:
	var t := _example()
	var went := _go(t, 60.0)
	_check(int(t.live["sixes"]) > 15 and t.hint() == "", "the example packs: %d sixes a minute" % t.live["sixes"])
	_check(went == int(t.live["sixes"]) * 6 + t.live["items"].size(), "none lost: %d in" % went)
	_check(int(t.live["jams"]) == 0, "no jams with the stop rod")
	var lone := _example()
	lone.remove(int(lone.parts("rod")[0]["id"]))
	_go(lone, 30.0)
	_check(int(lone.live["jams"]) > 2 and "stop rod" in lone.hint(), "without it the next one gets in behind the pusher: %s" % lone.hint())
	_check(lone.best(GAP) < t.best(GAP) * 0.8, "...which costs time")
	_go(lone, 20.0, false)
	_check(lone.is_jammed(), "and with nobody there it stays jammed")
	var dumb := _example()
	dumb.remove(int(dumb.parts("box")[0]["id"]))
	_go(dumb, 20.0)
	_check(int(dumb.live["sixes"]) == 0 and "control box" in dumb.hint(), "no control box: %s" % dumb.hint())
	var stuck := _example()
	stuck.cell["rules"].pop_back()
	_go(stuck, 20.0)
	_check("still up" in stuck.hint(), "a rod that never goes down: %s" % stuck.hint())
	var two := two_sides()
	_go(two, 60.0)
	_check(two.best(GAP) > t.best(GAP) * 1.5 and int(two.live["jams"]) == 0, "a divider with two sides is much faster: %.1f a second, not %.1f" % [two.best(GAP), t.best(GAP)])
	# a counter instead of the beam
	var count := _example()
	var beam: int = count.parts("beam")[0]["id"]
	var c := count.add("counter", Vector2i(1, 3), {"n": 3})
	for r: Dictionary in count.cell["rules"]:
		if int(r["when"][0]) == beam:
			r["when"] = [c, "full"]
	_go(count, 40.0)
	_check(int(count.live["sixes"]) > 8, "a counter does the beam's job: %d sixes" % count.live["sixes"])
	_check(t.add("plate", Vector2i(1, 4)) == -1 and t.add("pusher", Vector2i(8, 6)) == -1, "no two parts in one square, or over the edge")
	_check(PackCell.price(t.cell) == 1350, "the example costs $%d" % PackCell.price(t.cell))
	# in a line
	var s := _line()
	s.step(120.0)
	_check(int(s.live["cases"]) > 100, "on a line: %d cases" % s.live["cases"])
	_check(s.hand_time("packer") < 0.15 and s.top_speed("packer") > 2.0, "hardly any work left for a packer")
	var again := LineSim.new(JSON.parse_string(JSON.stringify(s.own)), true)
	again.step(20.0)
	_check(int(again.live["cases"]) > int(s.live["cases"]), "saved and loaded, it carries on")
	var n := {"empties": 100, "cases": 0}
	var z := _line()
	z.take_empty = func() -> bool:
		n["empties"] -= 1 if n["empties"] > 0 else 0
		n["left"] = n.get("left", 101) - 1
		return n["left"] > 0
	z.give_case = func() -> bool:
		n["cases"] += 1
		return true
	z.step(120.0)
	_check(z.is_finished() and n["cases"] == 100, "100 in, 100 out: %d" % n["cases"])
	print("[CELL] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail > 0 else 0)

func _line() -> LineSim:
	var belts: Array = []
	for i in 3:
		belts.append(LineSim.new_belt([[0, 0], [[240, 200, 100][i], 0]], [3, 3, 1][i]))
		belts[i]["rail"] = 12.0
	var s := LineSim.new({"belts": belts, "levels": {"labeler": 1, "packer": LineSim.CELL}, "heads": {}}, true)
	s.cell.example()
	return s
