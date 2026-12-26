# livery_palette_test.gd — headless: saved livery colours include a ROYGBIV set
# and the game's house colours; old palettes keep custom swatches; the colour
# dialog's swatches fit 1280x720 and do not overlap the "Saved colours" label.
# Run: godot --headless --path . --script res://scripts/tests/livery_palette_test.gd
extends SceneTree

const RAINBOW := ["ff0000ff", "ff7f00ff", "ffff00ff", "00aa00ff", "0055ffff", "4b0082ff", "8b00ffff"]
const ORIGINAL := ["ffffffff", "000000ff", "d4a832ff", "8b1e1eff", "1e5f8bff", "2e7d32ff"]
const HOUSE := ["ffa914ff", "f2cf7eff", "fbf5f0ff", "2f5f78ff", "1b3342ff", "335757ff", "8c1a1fff", "b5652cff", "8b5a3cff", "ccccd1ff"]
const CUSTOM := "aabbccff"

var _fails := 0


func _check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		_fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _norm(hexs: String) -> String:
	return hexs.strip_edges().trim_prefix("#").to_lower()


func _has_hex(pal: Array, hexs: String) -> bool:
	var want := _norm(hexs)
	for c in pal:
		if _norm(str(c)) == want:
			return true
	return false


func _run() -> void:
	await process_frame
	DisplayServer.window_set_size(Vector2i(1280, 720))
	root.size = Vector2i(1280, 720)

	var pal_script: GDScript = load("res://scripts/ui/livery/livery_palette.gd")
	_check(pal_script != null, "LiveryPalette loads")
	var starters: Array = pal_script.STARTER_COLORS
	_check(starters.size() >= 20, "starter palette has rainbow + house colours (%d)" % starters.size())
	for hx in RAINBOW:
		_check(_has_hex(starters, hx), "starter has rainbow %s" % hx)
	for hx in ORIGINAL:
		_check(_has_hex(starters, hx), "starter keeps original %s" % hx)
	for hx in HOUSE:
		_check(_has_hex(starters, hx), "starter has house colour %s" % hx)

	var gm = root.get_node("GameManager")
	for hx in RAINBOW:
		_check(_has_hex(gm.livery_palette, hx), "new-game palette has rainbow %s" % hx)
	for hx in ORIGINAL:
		_check(_has_hex(gm.livery_palette, hx), "new-game palette keeps original %s" % hx)

	# An old save: original six plus a custom colour the player mixed.
	var old: Array = ORIGINAL.duplicate()
	old.append(CUSTOM)
	var merged: Array = pal_script.merge_starters(old)
	_check(_has_hex(merged, CUSTOM), "merge keeps the player's custom colour")
	for hx in ORIGINAL:
		_check(_has_hex(merged, hx), "merge keeps original %s" % hx)
	for hx in RAINBOW:
		_check(_has_hex(merged, hx), "merge adds missing rainbow %s" % hx)
	_check(merged.find(CUSTOM) < merged.find(RAINBOW[0]) or _has_hex(ORIGINAL, RAINBOW[0]),
		"custom colour stays ahead of newly appended starters")

	gm.livery_palette = merged.duplicate()
	var dlg_script: GDScript = load("res://scripts/ui/color_dialog.gd")
	var dlg = dlg_script.open(root, Color(0.8, 0.3, 0.2), "Brand Colour")
	await _frames(8)
	_check(dlg != null and is_instance_valid(dlg), "colour dialog opens")

	var screen := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var label: Label = null
	var swatches: Array = []
	if dlg:
		for n in dlg.find_children("*", "Label", true, false):
			if str(n.text).begins_with("Saved colours"):
				label = n
				break
		for n in dlg.find_children("*", "Button", true, false):
			if n.custom_minimum_size == Vector2(26, 26):
				swatches.append(n)
	_check(label != null, "saved-colours label is present")
	_check(swatches.size() >= starters.size(), "dialog shows starter swatches (%d)" % swatches.size())
	_check(swatches.size() >= merged.size(), "dialog shows merged palette including custom (%d vs %d)" % [swatches.size(), merged.size()])

	if label:
		var lr: Rect2 = label.get_global_rect()
		_check(screen.encloses(lr), "saved-colours label fits the screen %s" % lr)
		for b in swatches:
			var br: Rect2 = b.get_global_rect()
			_check(screen.encloses(br), "swatch fits the screen %s" % br)
			_check(not lr.intersects(br), "swatch does not overlap the saved-colours label")

	for i in swatches.size():
		var a: Rect2 = swatches[i].get_global_rect()
		for j in range(i + 1, swatches.size()):
			var b: Rect2 = swatches[j].get_global_rect()
			_check(not a.intersects(b), "swatches %d and %d do not overlap" % [i, j])

	var apply: Button = null
	var cancel: Button = null
	if dlg:
		for n in dlg.find_children("*", "Button", true, false):
			if str(n.text) == "Apply":
				apply = n
			elif str(n.text) == "Cancel":
				cancel = n
	_check(apply != null and screen.encloses(apply.get_global_rect()), "Apply stays on screen")
	_check(cancel != null and screen.encloses(cancel.get_global_rect()), "Cancel stays on screen")

	if dlg:
		dlg.queue_free()
	await _frames(2)

	if _fails > 0:
		print("livery_palette_test: %d FAIL" % _fails)
		quit(1)
	else:
		print("livery_palette_test: all ok")
		quit(0)
