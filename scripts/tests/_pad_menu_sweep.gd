extends SceneTree
# Controller sweep: loads the real brewery, opens every station's menu the way
# the player does (interact_from_manager = E / A), then opens the office screens
# directly. Each menu is driven with pad events ONLY and checked for:
#   focus  — something is highlighted once it opens
#   nav    — D-pad moves the highlight (when there's more than one control)
#   close  — B backs all the way out (menu depth back to 0)
# One line per menu, so a hang/crash still shows how far it got.
const OFFICE := [
	"res://scenes/computer_menu.tscn", "res://scenes/brewers_screen.tscn",
	"res://scenes/staff_screen.tscn", "res://scenes/hiring_screen.tscn",
	"res://scenes/planner_screen.tscn", "res://scenes/research_screen.tscn",
	"res://scenes/recipe_creation.tscn", "res://scenes/glass_storage_menu.tscn",
	"res://scenes/brewhouse_menu.tscn",
	"res://scripts/ui/bookkeeping_screen.gd", "res://scripts/ui/auctions_screen.gd",
	"res://scripts/ui/social_media_screen.gd", "res://scripts/ui/skill_tree_screen.gd",
	"res://scripts/ui/skill_tree_map_screen.gd", "res://scripts/ui/brew_town_screen.gd", "res://scripts/ui/town_map_screen.gd",
	"res://scripts/ui/day_report_screen.gd", "res://scripts/ui/livery/livery_editor.gd",
	"res://scripts/ui/brewery_naming_prompt.gd",
]
var ms; var pad
var fails := 0

func _hold(btn: int, down: bool) -> void:
	var e := InputEventJoypadButton.new(); e.button_index = btn; e.pressed = down
	Input.parse_input_event(e)
func _press(btn: int) -> void:
	_hold(btn, true); await _frames(2); _hold(btn, false); await _frames(2)
func _frames(n: int) -> void:
	for i in n: await process_frame

func _focus() -> Control:
	var f: Control = root.gui_get_focus_owner()
	if f != null:
		return f
	var top = pad._top_root()
	return top.get_viewport().gui_get_focus_owner() if top != null else null

func _focusables(top: Node) -> int:
	var n := 0
	if top == null:
		return 0
	for c in top.find_children("*", "Control", true, false):
		var ctl := c as Control
		if ctl.focus_mode == Control.FOCUS_ALL and ctl.is_visible_in_tree() \
				and not (ctl is BaseButton and ctl.disabled):
			n += 1
	return n

func _check(label: String, must_answer := false) -> void:
	await _frames(8)
	if ms._depth == 0 and pad._modal_root() == null:
		print("SKIP  %-38s (no menu opened)" % label)
		return
	var top = pad._top_root() if ms._depth > 0 else pad._modal_root()
	var f := _focus()
	var had_focus: bool = f != null
	var focus_desc: String = _desc(f) if had_focus else "nothing"
	var n := _focusables(top)
	var nav := "-"
	if n >= 2 and f != null:
		nav = "NO"
		for b in [JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_UP]:
			var before := _focus()
			await _press(b)
			if _focus() != before and _focus() != null:
				nav = "ok"
				break
	var presses := 0
	while (ms._depth > 0 or pad._modal_root() != null) and presses < 5:
		await _press(JOY_BUTTON_B)
		await _frames(2)
		presses += 1
	var closed: bool = ms._depth == 0 and pad._modal_root() == null
	var bad: bool = not had_focus or nav == "NO" or (not closed and not must_answer)
	if bad:
		fails += 1
	print("%s %-38s focus=%-4s controls=%-3d nav=%-3s B-close=%s%s" % [
		"FAIL" if bad else "ok  ", label, "yes" if had_focus else "NO", n, nav,
		("yes (%d)" % presses) if closed else "NO",
		"  focus on: " + focus_desc])
	if not closed:   # don't let a stuck menu poison the next one
		if top != null and is_instance_valid(top):
			top.queue_free()
		ms._depth = 0
		paused = false
		await _frames(3)

func _desc(c: Control) -> String:
	return ("%s '%s'" % [c.get_class(), c.text]) if c is Button else c.get_class()

func _init() -> void:
	await process_frame
	ms = root.get_node("/root/MenuStack")
	pad = root.get_node("/root/PadUI")
	root.get_node("/root/GameManager").is_new_game = false
	change_scene_to_file("res://scenes/main.tscn")
	await _frames(20)
	pad.using_pad = true
	print("=== brewery loaded: ", current_scene.name, "  depth=", ms._depth)
	if ms._depth > 0:
		await _check("(open at load)")

	print("=== brewery stations (interact = A)")
	await _sweep_stations()

	print("=== office screens")
	for path in OFFICE:
		var res = load(path)
		var m = res.instantiate() if res is PackedScene else res.new()
		current_scene.add_child(m)
		await _check(path.get_file(), path.ends_with("naming_prompt.gd"))
		if is_instance_valid(m):
			m.queue_free()
		await _frames(2)

	print("=== pause menu (Start)")
	await _press(JOY_BUTTON_START)
	await _check("pause menu")

	for scene in ["outside", "malt_house", "pelletizer", "qa_lab", "hop_nursery", "cave", "taproom"]:
		change_scene_to_file("res://scenes/%s.tscn" % scene)
		await _frames(20)
		print("=== %s stations (interact = A)" % scene)
		await _sweep_stations()
	print("=== done, %d fail(s)" % fails)
	quit()


## Open every interactable in the current scene the way A does (at most two
## of each script — rows of identical plots / kegs add nothing).
func _sweep_stations() -> void:
	var per_script := {}
	for n in current_scene.find_children("*", "", true, false):
		var m := ""
		if n.has_method("interact_from_manager"):
			m = "interact_from_manager"
		elif n.has_method("interact") and n.get_method_argument_count("interact") == 0:
			m = "interact"
		if m == "":
			continue
		var sp: String = n.get_script().resource_path if n.get_script() else ""
		if sp.contains("door") or sp.contains("exit") or int(per_script.get(sp, 0)) >= 2:
			continue
		per_script[sp] = int(per_script.get(sp, 0)) + 1
		if not is_instance_valid(n) or not n.is_inside_tree():
			continue
		n.call(m)
		await _check("%s (%s)" % [n.name, sp.get_file()])
