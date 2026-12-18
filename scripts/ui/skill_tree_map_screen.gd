# skill_tree_map_screen.gd — root of the Skill Trees screen (a CanvasLayer).
# Launched from the Brewer's Desk computer's "Skill Trees" tab, same
# code-built pattern as skill_tree_screen.gd / staff_screen.gd /
# social_media_screen.gd.
#
# This is the VISUAL node-graph view of the 26 player trees + 11 employee job
# trees (Speed/Efficiency/Quality/Quantity branches, blueprints, capstones —
# the reference-art design) — a different screen from skill_tree_screen.gd,
# which is the live-data dashboard over the existing Knowledge/LearningSystem
# trackers. The two are intentionally separate for now; nothing here reads or
# writes FarmKnowledge, HopKnowledge, etc.
#
# One script serves BOTH the player page and the employee page — whichever
# launches it calls configure("player") or configure("employee_job") right
# after .new(), before add_child(). Player is the default if configure() is
# never called.
#
# Navigation is a map, not a dropdown: start at a hub of departments
# (Brewery, Farming, Crafting, Taproom, Office), click one to drill into its
# areas, click an area to open that tree's actual node canvas — panned and
# zoomed, not squeezed onto one screen. See skill_tree_nav_data.gd for the
# hierarchy and skill_tree_hub_view.gd / skill_tree_pan_zoom.gd for the two
# views this screen swaps between.
#
# Data comes from SkillTreeDatabase (res://data/skill_tree_data.json).
# Unlock state comes from SkillTreeProgress (autoload).
extends CanvasLayer

signal closed

# Loaded by path rather than by class_name — works even before the editor has
# re-scanned the filesystem for new global script classes (see
# skill_tree_canvas.gd's header).
const SkillTreeCanvasScript := preload("res://scripts/ui/skill_tree_canvas.gd")
const HubViewScript := preload("res://scripts/ui/skill_tree_hub_view.gd")
const PanZoomScript := preload("res://scripts/ui/skill_tree_pan_zoom.gd")
const NavData := preload("res://scripts/data/skill_tree_nav_data.gd")

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM     := Color(0.60, 0.58, 0.50)
const COL_GOOD    := Color(0.45, 0.85, 0.50)
const COL_PANEL   := Color(0.12, 0.11, 0.10, 0.96)

var _nav_root: Dictionary = NavData.PLAYER_NAV
var _page_title: String = "Player Skill Trees"
var _group_key: String = "player"   # matches SkillTreeDatabase.tree_groups() keys, for the overall total
var _subject_id: String = ""        # "" = the player; an employee id in "employee_job" mode

var _nav_stack: Array = []    # Array[Dictionary] — the map currently being browsed is the back()
var _crumbs: Array = []       # Array[String], parallel-ish to _nav_stack (index 0 is the page title)
var _mode: String = "hub"     # "hub" or "tree"
var _current_tree: String = ""

var _title_label: Label
var _back_btn: Button
var _reset_btn: Button
var _count_label: Label
var _hub   # SkillTreeHubView (Control) — untyped, see header comment
var _viewport  # SkillTreePanZoom (Control) — untyped, see header comment
var _canvas    # SkillTreeCanvas (Control) — untyped, see header comment
var _detail_panel: VBoxContainer
var _detail_frame: PanelContainer


## Call right after .new(), before add_child() — picks which of the two
## trees (player or employee job) this instance browses. In "employee_job"
## mode, `subject_id`/`subject_name` pick WHICH employee's own Job-tree
## progress is shown and unlocked — every employee tracks their own.
func configure(mode: String, subject_id: String = "", subject_name: String = "") -> void:
	if mode == "employee_job":
		_nav_root = NavData.JOB_NAV
		_group_key = "employee_job"
		_subject_id = subject_id
		_page_title = "%s's Skill Trees" % subject_name if subject_name != "" else "Employee Skill Trees"
	else:
		_nav_root = NavData.PLAYER_NAV
		_page_title = "Player Skill Trees"
		_group_key = "player"
		_subject_id = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 11
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_nav_stack = [_nav_root]
	_crumbs = [_page_title]
	_build_ui()
	SkillTreeProgress.node_unlocked.connect(func(_id, _subj): _on_progress_changed())
	SkillTreeProgress.tree_reset.connect(func(_key, _subj): _on_progress_changed())
	call_deferred("show_hub")


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var frame := PanelContainer.new()
	frame.anchor_right = 1.0
	frame.anchor_bottom = 1.0
	frame.offset_left = 40
	frame.offset_top = 30
	frame.offset_right = -40
	frame.offset_bottom = -30
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)

	# ── Header ──
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root.add_child(header)

	_title_label = Label.new()
	_title_label.text = "🌳  " + _page_title
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.clip_text = true
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_back_btn = Button.new()
	_back_btn.text = "←  Back"
	_back_btn.pressed.connect(_on_back_pressed)
	header.add_child(_back_btn)

	var zoom_out_btn := Button.new()
	zoom_out_btn.text = "−"
	zoom_out_btn.tooltip_text = "Zoom out"
	zoom_out_btn.custom_minimum_size = Vector2(36, 0)
	zoom_out_btn.pressed.connect(func(): _viewport.zoom_step(1.0 / 1.15))
	header.add_child(zoom_out_btn)

	var zoom_in_btn := Button.new()
	zoom_in_btn.text = "+"
	zoom_in_btn.tooltip_text = "Zoom in"
	zoom_in_btn.custom_minimum_size = Vector2(36, 0)
	zoom_in_btn.pressed.connect(func(): _viewport.zoom_step(1.15))
	header.add_child(zoom_in_btn)

	var fit_btn := Button.new()
	fit_btn.text = "⤢"
	fit_btn.tooltip_text = "Fit the tree back into view"
	fit_btn.custom_minimum_size = Vector2(36, 0)
	fit_btn.pressed.connect(func(): _viewport.fit())
	header.add_child(fit_btn)

	_reset_btn = Button.new()
	_reset_btn.text = "↺  Reset This Tree"
	_reset_btn.tooltip_text = "Clears unlocks for the tree you're viewing (testing helper)."
	_reset_btn.pressed.connect(_on_reset_pressed)
	header.add_child(_reset_btn)

	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.pressed.connect(_on_close)
	header.add_child(close_btn)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 12)
	_count_label.add_theme_color_override("font_color", COL_DIM)
	root.add_child(_count_label)

	# ── Main area: hub / tree view (left) + detail panel (right) ──
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 12)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)

	var content_holder := Control.new()
	content_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_holder.clip_contents = true
	main.add_child(content_holder)

	_hub = HubViewScript.new()
	_hub.anchor_right = 1.0
	_hub.anchor_bottom = 1.0
	_hub.spoke_activated.connect(_on_hub_spoke_activated)
	content_holder.add_child(_hub)

	_viewport = PanZoomScript.new()
	_viewport.anchor_right = 1.0
	_viewport.anchor_bottom = 1.0
	_viewport.visible = false
	content_holder.add_child(_viewport)

	_canvas = SkillTreeCanvasScript.new()
	_canvas.set_subject(_subject_id)
	_canvas.node_focused.connect(_on_node_focused)
	_viewport.set_content(_canvas)

	_detail_frame = PanelContainer.new()
	_detail_frame.custom_minimum_size = Vector2(300, 0)
	_detail_frame.visible = false
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = COL_PANEL
	dsb.set_corner_radius_all(6)
	dsb.set_content_margin_all(14)
	_detail_frame.add_theme_stylebox_override("panel", dsb)
	main.add_child(_detail_frame)

	_detail_panel = VBoxContainer.new()
	_detail_panel.add_theme_constant_override("separation", 6)
	_detail_frame.add_child(_detail_panel)
	_show_detail_placeholder()


## Shows whichever level of the department map _nav_stack is currently on.
func show_hub() -> void:
	_mode = "hub"
	_hub.visible = true
	_viewport.visible = false
	_detail_frame.visible = false
	_back_btn.disabled = _nav_stack.size() <= 1
	_reset_btn.disabled = true

	var current_map: Dictionary = _nav_stack.back()
	var keys: Array = current_map.keys()
	var base_color = null
	if _crumbs.size() > 1:
		base_color = NavData.DEPARTMENT_COLORS.get(_crumbs[1], Color(0.55, 0.5, 0.45))
	_hub.show_level(String(_crumbs.back()), keys, base_color)

	_title_label.text = "🌳  " + " › ".join(_crumbs)
	_count_label.text = "%s. Click a department, then an area, to open its skill tree." % _total_progress_text()


func _on_hub_spoke_activated(key: String) -> void:
	var current_map: Dictionary = _nav_stack.back()
	if not current_map.has(key):
		return
	var value = current_map[key]
	if value is Dictionary:
		_enter_group(value, key)
	else:
		_open_tree(String(value), key)


## Pushes a new group onto the nav stack — but skips straight through (or
## straight to a leaf tree) if that group only has one thing in it, so a
## single-choice menu never gets in the player's way.
func _enter_group(group: Dictionary, label: String) -> void:
	var m: Dictionary = group
	var lbl: String = label
	while m.size() == 1:
		var only_key: String = m.keys()[0]
		var only_val = m[only_key]
		if only_val is Dictionary:
			m = only_val
			lbl = only_key
		else:
			_open_tree(String(only_val), only_key)
			return
	_nav_stack.append(m)
	_crumbs.append(lbl)
	show_hub()


func _open_tree(tree_key: String, label: String) -> void:
	_mode = "tree"
	_current_tree = tree_key
	_hub.visible = false
	_viewport.visible = true
	_detail_frame.visible = true
	_back_btn.disabled = false
	_reset_btn.disabled = false

	_canvas.set_tree(tree_key)
	_viewport.refresh_and_fit()

	var crumbs_with_leaf: Array = _crumbs.duplicate()
	crumbs_with_leaf.append(label)
	_title_label.text = "🌳  " + " › ".join(crumbs_with_leaf)
	_show_detail_placeholder()
	_update_tree_count_label()


func _on_back_pressed() -> void:
	if _mode == "tree":
		show_hub()
	elif _nav_stack.size() > 1:
		_nav_stack.pop_back()
		_crumbs.pop_back()
		show_hub()


func _update_tree_count_label() -> void:
	if _current_tree == "":
		return
	var total := SkillTreeDatabase.tree_nodes(_current_tree).size()
	var got := SkillTreeProgress.unlocked_count(_current_tree, _subject_id)
	_count_label.text = "%s — %d / %d unlocked. Click a lit-up (gold-ringed) node to unlock it; greyed-out nodes still need a prerequisite." % \
		[SkillTreeDatabase.tree_title(_current_tree), got, total]


## Total unlocked / total nodes across every tree in this page's group
## (player or employee_job) — shown while browsing the hub.
func _total_progress_text() -> String:
	var total := 0
	var got := 0
	for key in SkillTreeDatabase.tree_groups().get(_group_key, []):
		total += SkillTreeDatabase.tree_nodes(key).size()
		got += SkillTreeProgress.unlocked_count(key, _subject_id)
	return "%d / %d skills unlocked overall" % [got, total]


func _on_node_focused(id: String) -> void:
	var n := SkillTreeDatabase.node(id)
	if n.is_empty():
		return
	for c in _detail_panel.get_children():
		c.queue_free()

	var name_text: String = String(n.get("name", ""))
	var head := Label.new()
	head.text = name_text if name_text != "" else "%s — Tier %d" % [String(n.get("branch", "")), int(n.get("tier", 0))]
	head.add_theme_font_size_override("font_size", 16)
	head.add_theme_color_override("font_color", COL_HEADER)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(head)

	var branch_line := Label.new()
	branch_line.text = "%s branch · tier %d" % [String(n.get("branch", "")), int(n.get("tier", 0))]
	branch_line.add_theme_font_size_override("font_size", 11)
	branch_line.add_theme_color_override("font_color", COL_DIM)
	_detail_panel.add_child(branch_line)

	var effect := Label.new()
	effect.text = String(n.get("effect_text", ""))
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effect.add_theme_font_size_override("font_size", 13)
	_detail_panel.add_child(effect)

	var prereqs: Array = n.get("prereq_ids", [])
	if not prereqs.is_empty():
		var pre_label := Label.new()
		var names: Array = []
		for pid in prereqs:
			var pn := SkillTreeDatabase.node(pid)
			names.append(String(pn.get("name", "")) if not String(pn.get("name", "")).is_empty() else "tier %d" % int(pn.get("tier", 0)))
		pre_label.text = "Needs: " + ", ".join(names)
		pre_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pre_label.add_theme_font_size_override("font_size", 11)
		pre_label.add_theme_color_override("font_color", COL_DIM)
		_detail_panel.add_child(pre_label)

	var status := Label.new()
	status.add_theme_font_size_override("font_size", 12)
	if SkillTreeProgress.is_unlocked(id, _subject_id):
		status.text = "✓ Unlocked"
		status.add_theme_color_override("font_color", COL_GOOD)
		_detail_panel.add_child(status)
	elif SkillTreeProgress.can_unlock(id, _subject_id):
		status.text = "Available — click the node to unlock it."
		status.add_theme_color_override("font_color", COL_HEADER)
		_detail_panel.add_child(status)
		var unlock_btn := Button.new()
		unlock_btn.text = "Unlock"
		unlock_btn.pressed.connect(func():
			if SkillTreeProgress.try_unlock(id, _subject_id):
				_canvas.refresh_states()
				_update_tree_count_label()
				_on_node_focused(id))
		_detail_panel.add_child(unlock_btn)
	else:
		status.text = _locked_reason(id)
		status.add_theme_color_override("font_color", COL_DIM)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_panel.add_child(status)


## Explains WHY a locked node is locked — prerequisites, XP, or both.
## SkillTreeDatabase.xp_skill_for() returns "" for every ungated tree, so
## this reads exactly like the old plain "unlock its prerequisite first"
## message for those. For an employee's own JobX tree, the XP check reads
## THAT employee's LearningSystem skill, not the player's.
func _locked_reason(id: String) -> String:
	var prereq_ok: bool = SkillTreeDatabase.can_unlock(id, _store_for_display())
	var skill_id: String = SkillTreeDatabase.xp_skill_for(id)
	if skill_id == "":
		return "Locked — unlock its prerequisite first."
	var owner_id: String = _subject_id if _subject_id != "" else LearningSystem.PLAYER
	var need: float = SkillTreeDatabase.xp_requirement(id)
	var have: float = LearningSystem.skill(skill_id, owner_id)
	var skill_name: String = LearningSystem.display_name(skill_id)
	var who: String = "they're" if _subject_id != "" else "you're"
	if not prereq_ok:
		return "Locked — unlock its prerequisite first, and reach %.0f %s (%s at %.0f)." % \
				[need, skill_name, who, have]
	return "Locked — needs %.0f %s to unlock (%s at %.0f). Practice on the job, or find a mentor." % \
			[need, skill_name, who, have]


## The read-only dict SkillTreeDatabase.can_unlock() should check prereqs
## against for whoever _subject_id currently points at.
func _store_for_display() -> Dictionary:
	if _subject_id == "":
		return SkillTreeProgress.unlocked
	return SkillTreeProgress.employee_unlocked.get(_subject_id, {})


func _show_detail_placeholder() -> void:
	for c in _detail_panel.get_children():
		c.queue_free()
	var hint := Label.new()
	hint.text = "Hover or click a node to see what it does."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", COL_DIM)
	_detail_panel.add_child(hint)


func _on_reset_pressed() -> void:
	if _current_tree != "":
		SkillTreeProgress.reset_tree(_current_tree, _subject_id)


func _on_progress_changed() -> void:
	if _mode == "tree":
		if is_instance_valid(_canvas):
			_canvas.refresh_states()
		_update_tree_count_label()
	else:
		_count_label.text = "%s. Click a department, then an area, to open its skill tree." % _total_progress_text()


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	closed.emit()
	queue_free()
