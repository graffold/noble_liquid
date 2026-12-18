# fest_brewers_ui_test.gd — drives the Brewers screen's FEST RACE + sell rows.
# Run: godot --headless --path <project> --script scripts/tests/fest_brewers_ui_test.gd
extends SceneTree

var _fails := 0

func _check(cond: bool, msg: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond:
		_fails += 1

func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)

func _texts(n: Node, out: Array) -> void:
	if n is Label: out.append((n as Label).text)
	if n is Button: out.append("[btn]" + (n as Button).text)
	for c in n.get_children():
		_texts(c, out)

func _find_btn(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text and not (n as Button).disabled:
		return n
	for c in n.get_children():
		var b := _find_btn(c, text)
		if b: return b
	return null

func _run() -> void:
	var fh = root.get_node("FestHosts")
	var inv = root.get_node("IngredientInventory")
	var tm = root.get_node("TimeManager")
	tm.year = 1; tm.month = 2; tm.day = 25
	fh.reset()
	inv.farm_malt_bands = { "two_row_lbs": { "5": 200.0 } }
	inv.farm_malt_lbs = { "two_row_lbs": 200.0 }
	inv.home_hops = { "citra_oz": { "pellet|4": 48.0 } }

	var scr = load("res://scenes/brewers_screen.tscn").instantiate()
	root.add_child(scr)
	await process_frame
	await process_frame
	var t: Array = []
	_texts(scr, t)
	var joined := "\n".join(t)
	_check(joined.find("FEST RACE — Irish FEST") >= 0, "list shows the next fest (Irish FEST)")
	_check(joined.find("at Multiple of Sins") >= 0, "…held at Multiple of Sins")
	_check(joined.find("Favourite — Multiple of Sins") >= 0, "Ron's place is the favourite")

	scr._npc = "Taproom Liz"
	scr._view = scr.View.PARTNER
	scr._refresh()
	await process_frame
	t = []
	_texts(scr, t)
	joined = "\n".join(t)
	print(joined.substr(0, 1400))
	_check(joined.find("Hosting this year: Czech FEST") >= 0, "Liz hosts Czech FEST")
	_check(joined.find("SELL THEM MALT & HOPS") >= 0, "sell section present")
	_check(joined.find("2-Row") >= 0 and joined.find("Citra") >= 0, "malt + hop rows listed")
	var b := _find_btn(scr, "50 lb")
	_check(b != null, "50 lb button")
	if b:
		b.pressed.emit()
		await process_frame
		await process_frame
	_check(is_equal_approx(inv.farm_malt_band_lbs("two_row_lbs", 5), 150.0), "pressing it sold 50 lb")
	_check(is_equal_approx(float(fh.holding("Science Beyond Its Limit Brewery")["malt_lbs"]), 50.0), "Liz holds 50 lb from you")

	print("\nRESULT: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)
