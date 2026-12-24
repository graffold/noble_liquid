# pad_ui.gd  (autoload: PadUI)
# ─────────────────────────────────────────────────────────────────────────────
# Makes every menu usable with ONLY a controller, without touching each menu:
#
#   • Auto-focus   — when a menu opens (MenuStack.push) and doesn't grab focus
#                    itself, the first button/list in it gets focus so the
#                    D-pad / left stick works straight away.
#   • Tabs         — LB / RB flip the tabs of whatever TabContainer holds the
#                    focus. The tab strip is a focus stop: left/right picks a
#                    tab, down enters the page, up from a page's top returns.
#   • B = back     — if a menu doesn't handle ui_cancel itself, B presses its
#                    "X" / "Close" / "Back" / "Cancel" button.
#   • Text fields  — A on a LineEdit / TextEdit opens the on-screen keyboard
#                    (VirtualKeyboard) and writes the result back.
#   • Prompts      — on a pad, key hints in any Label / Button swap to the pad
#                    button ("Hold [E]" → "Hold [A]", Q → X, Esc → B, W/S →
#                    stick ▲/▼) and swap back on keyboard/mouse. A screen with
#                    its own keys sets meta "pad_prompts" {"[R]": "[X]", …} on
#                    its root. Text that already says "pad:" is left alone.
#   • Pad cursor   — the right stick moves the mouse pointer, as a fallback for
#                    drag / click-only widgets (livery shapes, placement, maps).
#                    Moving it enters CURSOR MODE: the highlight is put away and
#                    A (or R3) is the left mouse button — hold A + stick to drag.
#                    Left stick / D-pad leaves it and the highlight comes back
#                    where it was. Off in 3D scenes with no menu open (right
#                    stick = camera).
#
# `using_pad` flips to true on any controller input and back to false on mouse
# clicks / real mouse movement / keyboard, so mouse+keyboard players never see
# focus jumping around.
# ─────────────────────────────────────────────────────────────────────────────
extends Node

const STICK_DEADZONE := 0.2
const CURSOR_SPEED := 1100.0      # px/s at full right-stick tilt
const CLOSE_WORDS := ["close", "back", "cancel", "leave", "exit"]

var using_pad: bool = false

# Root nodes (CanvasLayers / top-level Controls) in the order they appeared;
# the newest visible one with buttons is "the menu on top".
var _roots: Array = []
var _focus_depth: int = 0         # MenuStack depth when focus last changed
var _settle_frames: int = 0
var _warp_quiet: float = 0.0      # ignore mouse motion caused by our own warps
var _r3_down: bool = false
var _cursor_mode: bool = false    # right stick took over: A clicks at the pointer
var _cursor_prev_focus: WeakRef = null   # highlight to restore when the left stick / D-pad comes back
var _pointer: Vector2 = Vector2.INF  # last pointer position the GUI saw (canvas space)
var _prompt_nodes: Array = []        # WeakRefs to every Label / Button / RichTextLabel
var _prompt_plain: Array = []        # [from, to] literal swaps, in order
var _prompt_regex: Array = []        # [RegEx, replacement]
const DIAL_NOTCHES_PER_SEC := 20.0   # valve notches/s at full tilt
var _dial_acc: Dictionary = {}       # dial instance id → partial notch
var _dials_frame: int = -100


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	get_viewport().gui_focus_changed.connect(func(_c): _focus_depth = _menu_depth())
	get_viewport().gui_focus_changed.connect(_pointer_follows_highlight)
	_build_prompt_rules()
	# after every node's _process (minigames rewrite their hints each frame) and before
	# the frame is drawn — so a swapped prompt never flashes the keyboard text
	RenderingServer.frame_pre_draw.connect(_prompt_pass)


func _on_node_added(n: Node) -> void:
	if n is Label or n is Button or n is RichTextLabel:
		_prompt_nodes.append(weakref(n))
	if n is TabContainer:
		(n as TabContainer).get_tab_bar().focus_mode = Control.FOCUS_ALL
	elif n is ScrollContainer:
		(n as ScrollContainer).follow_focus = true
	if n is CanvasLayer or (n is Control and not (n.get_parent() is Control)):
		_roots.append(weakref(n))
		if _roots.size() > 256:
			_prune_roots()


# =============================================================================
#  INPUT
# =============================================================================
func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer = event.position
	_track_device(event)
	if not using_pad:
		return
	var vp := get_viewport()
	var focus: Control = vp.gui_get_focus_owner()

	# Valve minigame running: the sticks (and LB/RB) turn valves, not menus.
	if _dials_active():
		if event is InputEventJoypadMotion and event.axis <= JOY_AXIS_RIGHT_Y:
			vp.set_input_as_handled(); return
		if event is InputEventJoypadButton and event.button_index in \
				[JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			vp.set_input_as_handled(); return

	# R3 = left mouse button at the pad cursor
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_STICK:
		# …unless the place you're walking in uses R3 itself (the forest: the ground menu)
		if _menu_depth() == 0 and _modal_root() == null and not _r3_down and get_tree().get_first_node_in_group("pad_r3_on_foot") != null:
			return
		if _cursor_enabled():
			_click(event.pressed)
			vp.set_input_as_handled()
		return

	# Cursor mode: A is the mouse button too; left stick / D-pad hands back to the highlight
	if _cursor_mode:
		if not _cursor_enabled() or _menu_depth() == 0:
			_leave_cursor_mode(false)
		elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A:
			if event.pressed or _r3_down:
				_click(event.pressed)
			vp.set_input_as_handled()
			if not event.pressed:
				# clicked into a text box → same keyboard A would open on it
				var f: Control = vp.gui_get_focus_owner()
				if _is_text_field(f):
					_open_keyboard(f)
			return
		elif _leaves_cursor(event):
			_leave_cursor_mode(true)
			if event is InputEventJoypadMotion:
				vp.set_input_as_handled()   # a stick nudge only brings the highlight back
			# A D-pad press brings the highlight back AND moves it (not swallowed) —
			# one press, like the player expects. (The pointer follows the highlight.)
			return

	# A on a text field → on-screen keyboard
	if event is InputEventJoypadButton and event.pressed and event.is_action_pressed("ui_accept"):
		if _is_text_field(focus):
			_open_keyboard(focus)
			vp.set_input_as_handled()
			return

	# Nothing focused while a menu (or a blocking pop-up) is open → the first
	# nav press lands in it
	if focus == null and _is_nav(event):
		var root: Node = _top_root() if _menu_depth() > 0 else _modal_root()
		if root == null or _focus_in(root) != null or root.has_meta("pad_ui_no_autofocus"):
			return   # no menu, it has focus in its SubViewport, or it drives its own
		var t := _focus_target(root)
		if t != null:
			t.grab_focus()
			vp.set_input_as_handled()
		return

	if focus != null:
		_tab_input(event, focus)


func _unhandled_input(event: InputEvent) -> void:
	# On foot, Y uses the nearest click-only thing in reach (see _use_y_target).
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y:
		if _use_y_target():
			get_viewport().set_input_as_handled()
		return
	# B / Esc fallback: the menu on top didn't use ui_cancel → press its close button.
	if not event.is_action_pressed("ui_cancel"):
		return
	var root: Node = _top_root() if _menu_depth() > 0 else _modal_root()
	if root == null:
		return
	var btn := _close_button(root)
	if btn != null:
		get_viewport().set_input_as_handled()
		btn.pressed.emit()


## Things the mouse clicks but nothing else reaches (taproom customers, the
## service sign, the glass rack, floor parts) join group "pad_y_target" and
## implement pad_y_range() -> float (0 = not usable right now) and pad_y_use().
## Y on foot uses the nearest one within its range of the player.
func _use_y_target() -> bool:
	if _menu_depth() > 0:
		return false
	var pm = get_node_or_null("/root/PlayerMover")
	if pm and int(pm.get("mode")) != 0:   # on the forklift / pallet jack
		return false
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null:
		return false
	var best: Node = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("pad_y_target"):
		if not (n is Node2D) or not n.is_visible_in_tree() or not n.has_method("pad_y_use"):
			continue
		var r: float = n.pad_y_range()
		var d: float = (n as Node2D).global_position.distance_to(player.global_position)
		if r > 0.0 and d <= r and d < best_d:
			best_d = d
			best = n
	if best == null:
		return false
	best.pad_y_use()
	return true


func _track_device(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		using_pad = true
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) > 0.5:
			using_pad = true
	elif event is InputEventKey or (event is InputEventMouseButton and _warp_quiet <= 0.0):
		if event.is_pressed() and not event.is_echo():
			using_pad = false
	elif event is InputEventMouseMotion:
		if _warp_quiet <= 0.0 and event.relative.length() > 4.0:
			using_pad = false


func _is_nav(event: InputEvent) -> bool:
	if not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return false
	for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept"]:
		if event.is_action_pressed(a):
			return true
	return false


# =============================================================================
#  TABS
# =============================================================================
func _tab_input(event: InputEvent, focus: Control) -> void:
	var tc := _tab_container_of(focus)
	if tc == null:
		return
	var vp := get_viewport()
	var bar: TabBar = tc.get_tab_bar()

	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			_step_tab(tc, -1); vp.set_input_as_handled(); return
		if event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			_step_tab(tc, 1); vp.set_input_as_handled(); return

	if event.is_echo():
		return

	if focus == bar:
		if event.is_action_pressed("ui_left"):
			_step_tab(tc, -1); vp.set_input_as_handled()
		elif event.is_action_pressed("ui_right"):
			_step_tab(tc, 1); vp.set_input_as_handled()
		elif event.is_action_pressed("ui_down"):
			var t := _focus_target(tc.get_current_tab_control())
			if t != null:
				t.grab_focus()
			vp.set_input_as_handled()
		return

	if event.is_action_pressed("ui_up"):
		var page: Control = tc.get_current_tab_control()
		if page == null or not page.is_ancestor_of(focus):
			return
		# Lists / text boxes use up themselves until they're at the top.
		if focus is TextEdit or focus is Tree:
			return
		var il := focus as ItemList
		if il != null:
			var sel: PackedInt32Array = il.get_selected_items()
			if not sel.is_empty() and sel[0] >= maxi(1, il.max_columns):
				return
		var up = focus.find_valid_focus_neighbor(SIDE_TOP)
		if up == null or not page.is_ancestor_of(up):
			bar.grab_focus()
			vp.set_input_as_handled()


# Nearest TabContainer whose tab strip or current page holds `c`.
func _tab_container_of(c: Control) -> TabContainer:
	var n: Node = c
	while n != null:
		if n is TabContainer:
			return n
		n = n.get_parent()
	return null


func _step_tab(tc: TabContainer, dir: int) -> void:
	var count: int = tc.get_tab_count()
	if count == 0:
		return
	var idx: int = tc.current_tab
	for _i in count:
		idx = wrapi(idx + dir, 0, count)
		if not tc.is_tab_hidden(idx) and not tc.is_tab_disabled(idx):
			break
	tc.current_tab = idx
	var bar := tc.get_tab_bar()
	bar.ensure_tab_visible(idx)
	bar.grab_focus()


# =============================================================================
#  AUTO-FOCUS + PAD CURSOR
# =============================================================================
func _process(delta: float) -> void:
	_warp_quiet = maxf(0.0, _warp_quiet - delta)
	_prompt_pass()   # frame_pre_draw does the final pass; headless never draws
	if not using_pad:
		_cursor_mode = false
		return
	_move_cursor(delta)
	if _cursor_mode and (_menu_depth() == 0 or not _cursor_enabled()):
		_leave_cursor_mode(false)   # the menu closed under the pointer
	if _cursor_mode:
		return   # the pointer is in charge — don't push the highlight back in

	var depth := _menu_depth()
	var focus := get_viewport().gui_get_focus_owner()
	if depth == 0:
		_focus_depth = 0
		# A blocking pop-up that isn't a MenuStack menu (sleep warnings, reports…)
		if focus == null and Engine.get_process_frames() % 3 == 0:
			var modal := _modal_root()
			if modal != null and _focus_in(modal) == null:
				var mt := _focus_target(modal)
				if mt != null:
					mt.grab_focus()
		return
	# A menu opened since focus last moved (or focus was lost when one closed):
	# give the menu a couple of frames to focus itself, then do it for it.
	if focus == null or depth > _focus_depth:
		_settle_frames += 1
		if _settle_frames < 3:
			return
		_settle_frames = 0
		var root := _top_root()
		var t := _focus_target(root)
		# a menu inside a SubViewport keeps its own focus — leave it alone
		var sub_focused: bool = root != null and (root.has_meta("pad_ui_no_autofocus") \
				or (root.get_viewport() != get_viewport() and _focus_in(root) != null))
		if t != null and t != focus and not sub_focused:
			t.grab_focus()
		_focus_depth = depth
	else:
		_settle_frames = 0


# =============================================================================
#  BUTTON PROMPTS — keyboard hints → pad buttons while using_pad
# =============================================================================
# Bindings (input_setup.gd): interact E = A · alt_action Q = X · ui_cancel Esc = B ·
# ui_accept Enter = A · flow / speed W/S = either stick up / down.
func _build_prompt_rules() -> void:
	_prompt_plain = [
		["[A]/[D]", "[stick ◀/▶]"], ["[W]/[S]", "[stick ▲/▼]"], ["W ▲ / S ▼", "stick ▲ / ▼"],
		["Esc / B", "B"], ["Esc/B", "B"], ["E / A", "A"], ["E/A", "A"],
		["[E]", "[A]"], ["[Q]", "[X]"], ["[Esc]", "[B]"], ["[ESC]", "[B]"], ["[Enter]", "[A]"],
		["[W]", "[stick ▲]"], ["[S]", "[stick ▼]"],
	]
	_prompt_regex = []
	for r in [
		["\\b(Press|press|PRESS|Hold|hold|HOLD|or|Tap|tap)\\s+E\\b", "$1 A"],
		["\\b(Press|press|PRESS|Hold|hold|HOLD|or|Tap|tap)\\s+Q\\b", "$1 X"],
		["(^|[\\s(•·—,])E to\\b", "$1A to"],
		["(^|[\\s(•·—,])Q to\\b", "$1X to"],
		["(^|[\\s(•·—,])W to\\b", "$1stick ▲ to"],
		["(^|[\\s(•·—,])S to\\b", "$1stick ▼ to"],
		["\\bor W\\b", "or stick ▲"], ["\\bor S\\b", "or stick ▼"],
		["\\b(or|Press|press) Esc\\b", "$1 B"], ["(^|[\\s(•·—,])Esc to\\b", "$1B to"],
	]:
		var re := RegEx.new()
		re.compile(r[0])
		_prompt_regex.append([re, r[1]])


## Keyboard prompt → pad prompt. `extra` = the screen's own {key token: pad token}.
func pad_prompt(s: String, extra: Dictionary = {}) -> String:
	if s.contains("pad:"):
		return s   # already spells out the pad controls
	for k in extra:
		s = s.replace(k, extra[k])
	for p in _prompt_plain:
		s = s.replace(p[0], p[1])
	for r in _prompt_regex:
		s = (r[0] as RegEx).sub(s, r[1], true)
	return s


func _prompt_extra(c: Node) -> Dictionary:
	var n := c
	while n != null:
		if n.has_meta("pad_prompts"):
			return n.get_meta("pad_prompts")
		n = n.get_parent()
	return {}


## Each frame: on a pad, rewrite hints that changed since last time (keeping the
## keyboard text in meta); off the pad, put the keyboard text back.
func _prompt_pass() -> void:
	var keep: Array = []
	for w in _prompt_nodes:
		var c = w.get_ref()
		if c == null:
			continue
		keep.append(w)
		if not c.visible or not c.is_inside_tree():
			continue
		var cur: String = c.text
		var conv = c.get_meta("_pad_text") if c.has_meta("_pad_text") else null   # (a null default still errors)
		if using_pad:
			if conv != null and cur == conv:
				continue   # already swapped, and the game hasn't rewritten it
			var out := pad_prompt(cur, _prompt_extra(c))
			if out == cur:
				if conv != null:
					c.remove_meta("_pad_text"); c.remove_meta("_kb_text")
				continue
			c.set_meta("_kb_text", cur)
			c.set_meta("_pad_text", out)
			c.text = out
		elif conv != null:
			if cur == conv:
				c.text = c.get_meta("_kb_text")
			c.remove_meta("_pad_text"); c.remove_meta("_kb_text")
	_prompt_nodes = keep


## Raw stick of whichever pad is pushed hardest, deadzone removed and
## rescaled so the length runs 0..1. For minigames that read sticks directly.
func stick(right: bool) -> Vector2:
	var ax_x := JOY_AXIS_RIGHT_X if right else JOY_AXIS_LEFT_X
	var ax_y := JOY_AXIS_RIGHT_Y if right else JOY_AXIS_LEFT_Y
	var v := Vector2.ZERO
	for d in _pads():
		var s := Vector2(Input.get_joy_axis(d, ax_x), Input.get_joy_axis(d, ax_y))
		if s.length() > v.length():
			v = s
	if v.length() < STICK_DEADZONE:
		return Vector2.ZERO
	return v.normalized() * minf(1.0, (v.length() - STICK_DEADZONE) / (1.0 - STICK_DEADZONE))


## Valve minigames: call every frame from _process with the minigame's dials.
## dials[0] ← left stick, dials[1] ← right stick (push up = open, further =
## faster), dials[2] ← LB close / RB open. Each dial needs nudge(dir: int).
## While dials are being driven the sticks don't move menu focus or the cursor.
## One up/down control on EITHER stick (whichever is pushed further), -1 down … +1 up.
## Calling it each frame claims both sticks for that minigame, so they don't also
## move the menu highlight or the pad cursor. Only while a menu is open.
func pour_stick() -> float:
	if _menu_depth() == 0:
		return 0.0
	_dials_frame = Engine.get_process_frames()
	var l := stick(false).y
	var r := stick(true).y
	return -(l if absf(l) >= absf(r) else r)


func drive_dials(dials: Array, delta: float) -> void:
	# Only while the minigame is a modal menu — never steal the walk stick.
	if dials.is_empty() or _menu_depth() == 0:
		return
	_dials_frame = Engine.get_process_frames()
	for i in mini(dials.size(), 3):
		var d = dials[i]
		if not is_instance_valid(d) or not d.has_method("nudge"):
			continue
		var push: float
		if i < 2:
			push = -stick(i == 1).y
		else:
			push = (1.0 if Input.is_joy_button_pressed(_pad(), JOY_BUTTON_RIGHT_SHOULDER) else 0.0) \
					- (1.0 if Input.is_joy_button_pressed(_pad(), JOY_BUTTON_LEFT_SHOULDER) else 0.0)
		var id: int = d.get_instance_id()
		var acc: float = 0.0
		if push != 0.0:
			acc = _dial_acc.get(id, 0.0) + push * DIAL_NOTCHES_PER_SEC * delta
		while acc >= 1.0:
			d.nudge(1); acc -= 1.0
		while acc <= -1.0:
			d.nudge(-1); acc += 1.0
		_dial_acc[id] = acc


## Drawn valve diagrams (hose / CIP valve pickers): D-pad / stick hops to the
## nearest valve that way, A clicks the highlighted one. `diagram` keeps
## `_valve_rects` (id → Rect2) and `_hovered_valve`, and takes clicks in its
## _gui_input. Returns true when it used the event; a direction with no valve
## that way is left alone so focus can move on to the popup's buttons.
func valve_nav(diagram: Control, event: InputEvent) -> bool:
	var rects: Dictionary = diagram.get("_valve_rects")
	if rects == null or rects.is_empty():
		return false
	var cur: String = diagram.get("_hovered_valve")
	if not rects.has(cur):
		cur = ""
	if event.is_action_pressed("ui_accept"):
		if cur == "":
			_hover_valve(diagram, _first_valve(rects))
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			click.position = (rects[cur] as Rect2).get_center()
			diagram.accept_event()
			diagram._gui_input(click)
		diagram.accept_event()
		return true
	var dir := Vector2.ZERO
	for pair in [["ui_left", Vector2.LEFT], ["ui_right", Vector2.RIGHT], ["ui_up", Vector2.UP], ["ui_down", Vector2.DOWN]]:
		if event.is_action_pressed(pair[0]):
			dir = pair[1]
	if dir == Vector2.ZERO:
		return false
	if cur == "":
		_hover_valve(diagram, _first_valve(rects))
		diagram.accept_event()
		return true
	var from: Vector2 = (rects[cur] as Rect2).get_center()
	var best := ""
	var best_score := INF
	for id in rects:
		if id == cur:
			continue
		var d: Vector2 = (rects[id] as Rect2).get_center() - from
		var along := d.dot(dir)
		if along <= 4.0:
			continue
		var score := along + absf(d.cross(dir)) * 2.0
		if score < best_score:
			best_score = score
			best = id
	if best == "":
		return false
	_hover_valve(diagram, best)
	diagram.accept_event()
	return true


func _first_valve(rects: Dictionary) -> String:
	var best := ""
	for id in rects:
		var p: Vector2 = (rects[id] as Rect2).position
		if best == "" or p.y < (rects[best] as Rect2).position.y - 4.0 \
				or (absf(p.y - (rects[best] as Rect2).position.y) <= 4.0 and p.x < (rects[best] as Rect2).position.x):
			best = id
	return best


func _hover_valve(diagram: Control, id: String) -> void:
	diagram.set("_hovered_valve", id)
	diagram.queue_redraw()


func _dials_active() -> bool:
	return Engine.get_process_frames() - _dials_frame <= 2


func _pad() -> int:
	var pads := Input.get_connected_joypads()
	return pads[0] if not pads.is_empty() else 0


func _cursor_enabled() -> bool:
	if _dials_active():
		return false
	# A menu with its own crosshair (the pallet packer) keeps the stick
	if _menu_depth() > 0:
		var top := _top_root()
		if top != null and top.has_meta("pad_ui_own_cursor"):
			return false
	if _menu_depth() > 0:
		return true
	# A 2D scene that uses the right stick itself (the cave: it turns the cube map)
	if get_tree().get_first_node_in_group("pad_right_stick_camera") != null:
		return false
	# In 3D scenes the right stick is the camera unless a menu is open.
	return get_viewport().get_camera_3d() == null


func _move_cursor(delta: float) -> void:
	var v := stick(true)
	if v == Vector2.ZERO or not _cursor_enabled():
		return
	# ease in so small tilts give fine control
	v = v.normalized() * v.length() * v.length()
	var vp := get_viewport()
	if not _cursor_mode and _menu_depth() > 0:   # on foot, A stays "interact"
		_enter_cursor_mode()
	var rect := vp.get_visible_rect()
	# Move in the game's canvas space (1280×720 under canvas_items stretch), but
	# warp + report in WINDOW pixels — any other window size would otherwise
	# drag the cursor toward the top-left corner every frame.
	var pos := (_pointer_pos() + v * CURSOR_SPEED * delta).clamp(rect.position, rect.end - Vector2.ONE)
	var win_pos: Vector2 = vp.get_final_transform() * pos
	_warp_quiet = 0.2
	Input.warp_mouse(win_pos)
	var m := InputEventMouseMotion.new()
	m.position = win_pos
	m.global_position = win_pos
	m.relative = vp.get_final_transform().basis_xform(v * CURSOR_SPEED * delta)
	if _r3_down:
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(m)


## On a controller the mouse pointer rides along with the highlight: when the
## D-pad / stick moves focus, the pointer jumps onto that control. So anything
## that turns A into a mouse click (pointer mode, Steam Input's "A = left click")
## clicks the box you're looking at — not empty space where the mouse was left.
func _pointer_follows_highlight(c: Control) -> void:
	if not using_pad or _cursor_mode or c == null or not is_instance_valid(c):
		return
	if not c.is_visible_in_tree() or c.get_viewport() != get_viewport():
		return   # inside a SubViewport (its own coordinates) — leave the pointer
	# Screens that drive the right stick themselves (pallet packer's crosshair…)
	# keep their own pointer — never move it under them.
	var top := _top_root() if _menu_depth() > 0 else null
	if top != null and top.has_meta("pad_ui_own_cursor"):
		return
	var n: Node = c
	while n != null:
		if n.has_meta("pad_ui_own_cursor"):
			return
		n = n.get_parent()
	var vp := get_viewport()
	var pos: Vector2 = c.get_global_rect().get_center()
	_pointer = pos
	_warp_quiet = 0.3          # our own warp must not flip the game back to "mouse"
	Input.warp_mouse(vp.get_final_transform() * pos)


## Where the pointer is, in canvas space. Tracked from the mouse events the GUI
## got (a warp can land a frame late, and headless never moves the OS mouse).
func _pointer_pos() -> Vector2:
	return _pointer if _pointer != Vector2.INF else get_viewport().get_mouse_position()


func _enter_cursor_mode() -> void:
	_cursor_mode = true
	var f := get_viewport().gui_get_focus_owner()
	_cursor_prev_focus = weakref(f) if f != null else null
	if f != null:
		f.release_focus()   # no highlight = it's clear A clicks at the pointer, not the button


## restore = put the highlight back (where it was, else the menu's first control)
func _leave_cursor_mode(restore: bool) -> void:
	if _r3_down:
		_click(false)   # never leave a drag stuck down
	_cursor_mode = false
	var prev: Control = _cursor_prev_focus.get_ref() if _cursor_prev_focus != null else null
	_cursor_prev_focus = null
	if not restore or get_viewport().gui_get_focus_owner() != null:
		return
	if prev != null and is_instance_valid(prev) and prev.is_visible_in_tree():
		prev.grab_focus()
		return
	var root: Node = _top_root() if _menu_depth() > 0 else _modal_root()
	var t := _focus_target(root) if root != null else null
	if t != null:
		t.grab_focus()


## Left stick pushed or a D-pad press: the player wants the highlight back.
func _leaves_cursor(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return event.axis <= JOY_AXIS_LEFT_Y and absf(event.axis_value) > 0.5
	return event is InputEventJoypadButton and event.pressed and event.button_index in \
			[JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]


func _click(down: bool) -> void:
	if down == _r3_down:
		return
	_r3_down = down
	var vp := get_viewport()
	var pos: Vector2 = vp.get_final_transform() * _pointer_pos()   # window pixels
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = pos
	e.global_position = pos
	if down:
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	_warp_quiet = 0.2
	Input.parse_input_event(e)


# =============================================================================
#  ON-SCREEN KEYBOARD
# =============================================================================
func _is_text_field(c: Control) -> bool:
	return (c is LineEdit and c.editable) or (c is TextEdit and c.editable)


func _open_keyboard(field: Control) -> void:
	var title := "Enter Text"
	if field is LineEdit and field.placeholder_text != "":
		title = field.placeholder_text
	elif field is TextEdit and field.placeholder_text != "":
		title = field.placeholder_text
	var vk = VirtualKeyboard.open(get_tree().root, field.text, title)
	if field is LineEdit and field.max_length > 0:
		vk.max_len = field.max_length
	vk.confirmed.connect(func(t: String):
		if not is_instance_valid(field):
			return
		field.text = t
		if field is LineEdit:
			field.caret_column = t.length()
			field.text_changed.emit(t)
			# SpinBox's inner LineEdit: commit the typed number
			var sb = field.get_parent()
			if sb is SpinBox:
				sb.apply()
		else:
			field.text_changed.emit()
		field.grab_focus())
	vk.cancelled.connect(func():
		if is_instance_valid(field):
			field.grab_focus())


# =============================================================================
#  MENU LOOKUP
# =============================================================================
func _menu_depth() -> int:
	var ms = get_node_or_null("/root/MenuStack")
	return ms._depth if ms else 0


func _prune_roots() -> void:
	var keep: Array = []
	for w in _roots:
		var n = w.get_ref()
		if n != null and is_instance_valid(n) and n.is_inside_tree():
			keep.append(w)
	_roots = keep


# Newest visible, live root that has at least one usable button / control.
func _top_root() -> Node:
	for i in range(_roots.size() - 1, -1, -1):
		var n = _roots[i].get_ref()
		if n == null or not is_instance_valid(n) or not n.is_inside_tree():
			continue
		if not _live_and_visible(n):
			continue
		if _focus_target(n) != null or _close_button(n) != null:
			return n
	return null


## The control holding focus in `root`'s own viewport (a SubViewport menu has
## its own focus, separate from the main window's).
func _focus_in(root: Node) -> Control:
	var vp := root.get_viewport()
	return vp.gui_get_focus_owner() if vp else null


## Newest pop-up that blocks the screen without being a MenuStack menu: a root
## with a full-screen, mouse-stopping backdrop and something to focus.
func _modal_root() -> Node:
	for i in range(_roots.size() - 1, -1, -1):
		var n = _roots[i].get_ref()
		if n == null or not is_instance_valid(n) or not n.is_inside_tree():
			continue
		if not _live_and_visible(n) or not _has_backdrop(n):
			continue
		if _focus_target(n) != null:
			return n
	return null


func _has_backdrop(root: Node) -> bool:
	var nodes: Array = [root]
	if not (root is Control):
		nodes = root.get_children()
	for c in nodes:
		var ctl := c as Control
		if ctl == null or not ctl.visible or ctl.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		# a drawn dimmer, not a bare layout Control (HUDs leave those at STOP)
		# (meta pad_modal = a see-through backdrop that still blocks, e.g. the
		# world-pick menus that leave the picked things visible.)
		if not (ctl is Panel or ctl is PanelContainer or (ctl is ColorRect and ctl.color.a >= 0.3) \
				or ctl.has_meta("pad_modal")):
			continue
		if ctl.anchor_left <= 0.0 and ctl.anchor_top <= 0.0 and ctl.anchor_right >= 1.0 and ctl.anchor_bottom >= 1.0:
			return true
	return false


func _live_and_visible(n: Node) -> bool:
	var cur: Node = n
	while cur != null:
		if cur.is_queued_for_deletion():
			return false
		if (cur is CanvasItem or cur is CanvasLayer) and not cur.visible:
			return false
		cur = cur.get_parent()
	return true


func _focus_target(root: Node) -> Control:
	if root == null:
		return null
	var ms = get_node_or_null("/root/MenuStack")
	return ms._find_focus_target(root) if ms else null


# "X", "X  Close", "Close", "Close Menu", "Back", "← Back", "Cancel", "Leave"…
# but never "Cancel Order" — a two-word label only counts if it starts with
# X or Close.
func _close_button(root: Node) -> BaseButton:
	var best: BaseButton = null
	var best_rank: int = 99
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_front()
		for c in cur.get_children():
			if (c is CanvasItem or c is CanvasLayer) and not c.visible:
				continue
			stack.append(c)
			if not (c is Button) or c.disabled:
				continue
			var words: PackedStringArray = _words(c.text)
			if words.is_empty():
				continue
			var rank: int = 99
			# "X", "X  Close", "Close", "Close Menu" — but not an action that
			# happens to start with Close ("Close the Books (15 min)")
			if words[0] == "x" or (words[0] == "close" and words.size() <= 2):
				rank = 0
			elif words.size() == 2 and ((words[0] == "go" and words[1] == "back") \
					or (words[0] == "not" and words[1] == "yet")):   # "Not Yet" = decline (Open the Taproom?)
				rank = 1
			elif words.size() == 1 and words[0] in CLOSE_WORDS:
				rank = 1 + CLOSE_WORDS.find(words[0])
			if rank < best_rank:
				best_rank = rank
				best = c
	return best


func _words(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z"):
			cur += ch
		elif cur != "":
			out.append(cur); cur = ""
	if cur != "":
		out.append(cur)
	return out


# Connected pads, or device 0 when none report in (Input still tracks it).
func _pads() -> Array:
	var pads := Input.get_connected_joypads()
	return pads if not pads.is_empty() else [0]
