# livery_palette_smoke.gd — colour picking offers ROYGBIV plus the game's own colours.
# Run: Godot --headless --path . --script res://scripts/tests/livery_palette_smoke.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[PALETTE] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		push_error(msg)
		fail += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _has_hex(colors: Array, hex: String) -> bool:
	var want := hex.to_lower().trim_prefix("#")
	for c in colors:
		var got := str(c).to_lower().trim_prefix("#")
		if got.begins_with(want.substr(0, 6)):
			return true
	return false


func _run() -> void:
	await _frames(3)
	var Pal = load("res://scripts/ui/livery/livery_palette.gd")
	_check(Pal != null, "LiveryPalette loads")
	var presets: Array = Pal.preset_colors()
	_check(presets.size() >= 14, "preset swatches include a full starter set (%d)" % presets.size())
	for pair in [
		["red", "ff0000"], ["orange", "ff7f00"], ["yellow", "ffff00"],
		["green", "00ff00"], ["blue", "0000ff"], ["indigo", "4b0082"], ["violet", "8f00ff"],
		["white", "ffffff"], ["black", "000000"],
	]:
		_check(_has_hex(presets, pair[1]), "presets include %s" % pair[0])
	for pair in [
		["navy", "1b3342"], ["brass", "f2cf7e"], ["wood", "8b5a3c"],
		["cream", "fbf5f0"], ["peach", "f5b5a8"], ["gold", "d4a832"],
	]:
		_check(_has_hex(presets, pair[1]), "presets include game colour %s" % pair[0])

	var dialog = ColorDialog.open(root, Color(0.8, 0.3, 0.2), "Brand Colour")
	await _frames(4)
	var labels := ""
	for lab in dialog.find_children("*", "Label", true, false):
		labels += lab.text + "\n"
	_check("Standard colours" in labels, "colour dialog shows Standard colours")
	_check("Saved colours" in labels, "colour dialog still shows Saved colours")
	var swatches := 0
	for b in dialog.find_children("*", "Button", true, false):
		if b.tooltip_text.begins_with("#"):
			swatches += 1
	_check(swatches >= 14, "colour dialog shows the preset swatches (%d)" % swatches)
	var screen := root.get_visible_rect()
	for p in dialog.find_children("*", "PanelContainer", true, false):
		if p.is_visible_in_tree():
			_check(screen.encloses(p.get_global_rect()), "colour dialog still fits the screen %s" % p.get_global_rect())
	dialog.queue_free()

	print("[PALETTE] %s" % ("ALL OK" if fail == 0 else "%d FAILED" % fail))
	quit(1 if fail else 0)
