# computer_menu.gd
# ─────────────────────────────────────────────────────────────────────────────
# The Brewer's Desk computer. Shown as a CanvasLayer overlay with 7 tabs:
#
#   1. Learning              — placeholder (left blank per request)
#   2. Recipes               — list of all recipes the player has saved
#   3. Create New Recipe     — launches the same RecipeCreation page
#   4. Inventory On Hand     — lists every ingredient the player owns
#   5. Farming Inventory     — currently growing crops + malt allocation plan
#   6. Calendar              — brew days, harvests, CUPs, FESTs, bottle release
#   7. Email                 — NPC directory + "send collab invite" button
#
# Attach this script to the root of computer_menu.tscn (a CanvasLayer).
# The UI is built in code for readability.
# ─────────────────────────────────────────────────────────────────────────────
extends CanvasLayer

signal closed

var close_button: Button
var tabs: TabContainer

var recipe_list: ItemList
var house_label_row: HFlowContainer
var farming_crops_list: VBoxContainer
var malt_alloc_container: VBoxContainer
var weather_forecast_list: HBoxContainer
var weather_today_label: Label
var malt_alloc_total_label: Label
var calendar_events_list: VBoxContainer
var calendar_date_inputs: Dictionary = {}   # small holder for new-event fields
var npc_list: ItemList
var npc_detail_label: Label

var recipe_scene: PackedScene = preload("res://scenes/recipe_creation.tscn")
var staff_scene: PackedScene = preload("res://scenes/staff_screen.tscn")
var research_scene: PackedScene = preload("res://scenes/research_screen.tscn")
var planner_scene: PackedScene = preload("res://scenes/planner_screen.tscn")
var brewers_scene: PackedScene = preload("res://scenes/brewers_screen.tscn")
var social_media_script: Script = preload("res://scripts/ui/social_media_screen.gd")
var bookkeeping_script: Script = preload("res://scripts/ui/bookkeeping_screen.gd")
var auctions_script: Script = preload("res://scripts/ui/auctions_screen.gd")
var brewtown_script: Script = preload("res://scripts/ui/brew_town_screen.gd")
var town_map_script: Script = preload("res://scripts/ui/town_map_screen.gd")
var skill_tree_script: Script = preload("res://scripts/ui/skill_tree_screen.gd")
var skill_tree_map_script: Script = preload("res://scripts/ui/skill_tree_map_screen.gd")
# Set true when the open recipe page reports a save, so closing it shuts the
# whole computer instead of returning to the menu.
var _recipe_page_saved: bool = false

# Monthly grid refs (Calendar tab)
var calendar_grid_container: GridContainer = null
var calendar_month_label: Label = null
var calendar_month_nav_month: int = -1
var calendar_month_nav_year: int = -1

# Weigh Out Malt tab refs
var weigh_recipe_list: ItemList
var weigh_detail_label: Label
var weigh_launch_btn: Button
var _weigh_has_silo: bool = false

# Weigh Out Hops tab refs
var hop_weigh_recipe_list: ItemList
var hop_weigh_detail_label: Label
var hop_weigh_launch_btn: Button
var hop_weigh_dry_btn: Button = null

# Brew Log tab refs
var brew_log_list_container: VBoxContainer
var brew_log_total_label: Label
var brew_log_revenue_label: Label

# Running list of allocation-row UI refs so we can read them back to FarmingPlan.
var _alloc_rows: Array = []


func _ready() -> void:
	# Keep processing while the tree is paused so WASD nav works.
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.push()
	_build_ui()
	_refresh_recipes()
	_refresh_weigh_recipes()
	_refresh_hop_weigh_recipes()
	_refresh_farming()
	# Start on the tab strip so a controller can pick a tab right away.
	tabs.get_tab_bar().call_deferred("grab_focus")
	_refresh_calendar()
	_refresh_brew_log()
	_refresh_npcs()

	# The first misconception the player ever picks up teaches the RULE.
	var rs = get_node_or_null("/root/ResearchState")
	if rs and rs.has_signal("first_trap_taught"):
		rs.first_trap_taught.connect(_on_first_trap_taught)

	# Keep tabs in sync with the backing data
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib:
		lib.recipe_added.connect(func(_r): _refresh_recipes(); _refresh_weigh_recipes(); _refresh_hop_weigh_recipes())
		lib.recipe_removed.connect(func(_i): _refresh_recipes(); _refresh_weigh_recipes(); _refresh_hop_weigh_recipes())
	# (Inventory panel embeds its own refresh wiring.)
	var fp = get_node_or_null("/root/FarmingPlan")
	if fp:
		fp.plan_changed.connect(_refresh_farming)
		fp.crops_changed.connect(_refresh_farming)
	var cal = get_node_or_null("/root/CalendarEvents")
	if cal:
		cal.event_added.connect(func(_e): _refresh_calendar())
		cal.event_removed.connect(func(_i): _refresh_calendar())
	var bl = get_node_or_null("/root/BrewLog")
	if bl:
		bl.brew_registered.connect(func(_b): _refresh_brew_log())
		bl.brew_updated.connect(func(_b): _refresh_brew_log())
		bl.brew_completed.connect(func(_b): _refresh_brew_log())


# =============================================================================
#  BUILD UI
# =============================================================================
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
	# Push frame below the Brew Day HUD (72px) if a brew is running
	var hud_present := get_tree().current_scene.find_child("HudBG", true, false) != null
	frame.offset_top = 80 if hud_present else 30
	frame.offset_right = -40
	frame.offset_bottom = -30
	add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	frame.add_child(vbox)

	# --- Title bar ---
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := Label.new()
	title.text = "🖥  BREWER'S DESK — Computer"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	close_button = Button.new()
	close_button.text = "X  Close"
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	# --- Tabs ---
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(tabs)

	_build_learning_tab()
	_build_supplies_tab()   # (12-11) up front: order malt, hops, seeds + farm feed
	_build_skill_tree_tab()
	_build_skill_tree_map_tab()
	_build_recipes_tab()
	_build_create_recipe_tab()
	_build_weigh_malt_tab()
	_build_weigh_hops_tab()
	_build_brewing_habits_tab()
	_build_resource_priority_tab()
	_build_malting_priority_tab()
	_build_flaking_priority_tab()
	_build_pelletizing_priority_tab()
	_build_extract_priority_tab()
	_build_inventory_tab()
	_build_equipment_tab()
	_build_farming_tab()
	_build_calendar_tab()
	_build_planner_tab()
	_build_brew_log_tab()
	_build_research_tab()
	_build_brewers_tab()
	_build_town_map_tab()
	_build_brewtown_tab()
	_build_staff_tab()
	_build_marketing_tab()
	_build_brand_tab()
	_build_taproom_style_tab()
	_build_desk_style_tab()
	tabs.add_child(FlavorLabPage.new())   # mix and make hard seltzer flavors
	tabs.add_child(PaintShopPage.new())   # (12-02) tank + pipe colours from cave minerals
	_build_bookkeeping_tab()
	_build_accounts_tab()
	_build_lineup_tab()
	_build_auctions_tab()
	_build_trails_tab()
	_build_email_tab()


# --- Tab: Skill Tree -----------------------------------------------------------
# Thin launcher for the code-built XP screen (the live Knowledge/LearningSystem
# dashboard — not the node-graph Skill Trees below). Same pattern as Brew Town
# USA / Marketing — a plain Script, not a .tscn, instantiated on demand.
func _build_skill_tree_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "XP"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "XP"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var hk = get_node_or_null("/root/HopKnowledge")
	if hk == null:
		sub.text = "(XP tracking not loaded)"
	else:
		sub.text = "Hop mastery %d/100 · nursery %d/100 — brewing, farming, glass, wood, yeast, flavor, and business all track here too." % \
			[int(hk.overall), int(hk.nursery_xp)]

	var open_btn := Button.new()
	open_btn.text = "Open XP"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_skill_tree_screen)
	page.add_child(open_btn)


func _open_skill_tree_screen() -> void:
	var page = skill_tree_script.new()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Skill Trees (map) ---------------------------------------------------
# Thin launcher for the node-graph Skill Tree screen — the visual
# Speed/Efficiency/Quality/Quantity tree layouts, separate from the live-data
# dashboard above. Same instantiate-on-demand pattern.
func _build_skill_tree_map_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Skill Trees"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Skill Trees"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "The visual tree map — pick a department, then an area, to open its skill tree. Player and employee trees are separate maps."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var open_btn := Button.new()
	open_btn.text = "Open Player Skill Trees"
	open_btn.custom_minimum_size = Vector2(260, 44)
	open_btn.pressed.connect(_open_skill_tree_map_screen)
	page.add_child(open_btn)

	var jobs_label := Label.new()
	jobs_label.text = "Employee Job trees — each employee tracks their own unlocks, " + \
			"gated by their own on-the-job skill."
	jobs_label.add_theme_font_size_override("font_size", 12)
	jobs_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	jobs_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(jobs_label)

	var roster = get_node_or_null("/root/StaffRoster")
	var any_employees: bool = roster != null and not roster.employees.is_empty()
	if any_employees:
		for e in roster.employees.values():
			var emp: Employee = e
			var emp_btn := Button.new()
			emp_btn.text = "Open %s's Skill Tree" % emp.employee_name
			emp_btn.custom_minimum_size = Vector2(260, 40)
			emp_btn.pressed.connect(_open_employee_skill_tree_screen.bind(emp.id, emp.employee_name))
			page.add_child(emp_btn)
	else:
		var none_label := Label.new()
		none_label.text = "(No employees hired yet.)"
		none_label.add_theme_font_size_override("font_size", 12)
		none_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(none_label)


func _open_skill_tree_map_screen() -> void:
	var page = skill_tree_map_script.new()
	page.configure("player")
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


func _open_employee_skill_tree_screen(employee_id: String, employee_name: String) -> void:
	var page = skill_tree_map_script.new()
	page.configure("employee_job", employee_id, employee_name)
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Planner ------------------------------------------------------------
# Thin launcher for scenes/planner_screen.tscn.
func _build_planner_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Planner"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "The Week Ahead"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var wp = get_node_or_null("/root/WeeklyPlan")
	if wp == null:
		sub.text = "(Planner not loaded)"
		return

	var obligs: Array = wp.obligations_for_week()
	sub.text = "%d thing%s landing this week." % [obligs.size(),
		"" if obligs.size() == 1 else "s"]

	var open_btn := Button.new()
	open_btn.text = "Open the Planner"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_planner_screen)
	page.add_child(open_btn)


func _open_planner_screen() -> void:
	var page = planner_scene.instantiate()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Brewers ------------------------------------------------------------
# Thin launcher for scenes/brewers_screen.tscn.
func _build_brewers_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Brewers"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Brewers"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var br = get_node_or_null("/root/BrewerRelations")
	if br == null:
		sub.text = "(Brewer relations not loaded)"
		return

	var favors: int = br.all_favors().size()
	var friends := 0
	for npc in NpcSpecialty.collab_brewers():
		if br.is_friend(npc):
			friends += 1
	sub.text = "%d brewer%s you can collab with." % [friends, "" if friends == 1 else "s"]
	if favors > 0:
		var warn := Label.new()
		warn.text = "⚠ %d brewer%s could use a hand" % [favors, "" if favors == 1 else "s"]
		warn.add_theme_color_override("font_color", Color(0.95, 0.70, 0.25))
		page.add_child(warn)

	var open_btn := Button.new()
	open_btn.text = "Open Brewers"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_brewers_screen)
	page.add_child(open_btn)


func _open_brewers_screen() -> void:
	var page = brewers_scene.instantiate()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Town Map ------------------------------------------------------------
# Thin launcher for the Town Map screen (each borough's streets and landmarks).
func _build_town_map_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Town Map"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Town Map"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "The five boroughs: streets, breweries, bars, shops and landmarks."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var open_btn := Button.new()
	open_btn.text = "Open Town Map"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_town_map_screen)
	page.add_child(open_btn)


func _open_town_map_screen() -> void:
	var page = town_map_script.new()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Brew Town USA ------------------------------------------------------
# Thin launcher for the code-built Brew Town USA screen (scout year-round, run
# the selection summit in season).
func _build_brewtown_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Brew Town USA"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Brew Town USA"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var bt = get_node_or_null("/root/BrewTownUSA")
	if bt == null:
		sub.text = "(Brew Town USA not loaded)"
		return

	var announced: bool = not bt.pending.is_empty()
	sub.text = "Competition #%d — %s phase." % [bt.comp_number, bt.campaign_phase(bt.comp_number)]

	var q: Dictionary = bt.qualification_status()
	var seat := Label.new()
	seat.add_theme_font_size_override("font_size", 12)
	if bool(q.get("qualified", false)):
		seat.text = "★ You hold a council seat."
		seat.add_theme_color_override("font_color", Color(0.45, 0.85, 0.50))
	else:
		seat.text = "Not invited yet — %s" % str(q.get("needed", ""))
		seat.add_theme_color_override("font_color", Color(0.95, 0.70, 0.25))
	page.add_child(seat)

	if announced:
		var warn := Label.new()
		warn.text = "★ The slate is announced — the Selection Summit is open"
		warn.add_theme_color_override("font_color", Color(0.95, 0.70, 0.25))
		page.add_child(warn)
	else:
		var hint := Label.new()
		hint.text = "Scout the local field now; the slate is announced in Summer."
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(hint)

	var open_btn := Button.new()
	open_btn.text = "Open Brew Town USA"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_brewtown_screen)
	page.add_child(open_btn)


func _open_brewtown_screen() -> void:
	var page = brewtown_script.new()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Research -----------------------------------------------------------
# Thin launcher for scenes/research_screen.tscn, same as the recipe page.
func _build_research_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Research"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Research"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var rs = get_node_or_null("/root/ResearchState")
	if rs == null:
		sub.text = "(Research system not loaded)"
		return

	var total: int = ResearchDatabase.all_topics().size()
	var done: int = rs.studied.size()
	sub.text = "%d of %d topics studied." % [done, total]

	# Open questions are a standing to-do — surface them on the tab itself.
	if not rs.contested.is_empty():
		var warn := Label.new()
		warn.text = "⚠ %d open question%s in your notebook" % \
			[rs.contested.size(), "" if rs.contested.size() == 1 else "s"]
		warn.add_theme_color_override("font_color", Color(0.95, 0.70, 0.25))
		page.add_child(warn)

	var open_btn := Button.new()
	open_btn.text = "Open Research"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_research_screen)
	page.add_child(open_btn)


func _open_research_screen() -> void:
	var page = research_scene.instantiate()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			_refresh_research_tab()
	)
	get_tree().current_scene.add_child(page)


func _refresh_research_tab() -> void:
	# Cheap rebuild — the tab is three labels and a button.
	for child in tabs.get_children():
		if child.name == "Research":
			child.queue_free()
	_build_research_tab()


## Shown ONCE, the first time the player picks up any misconception. Names the
## RULE, never the fact — otherwise it would spoil the specific trap.
func _on_first_trap_taught() -> void:
	var nb = get_node_or_null("/root/BrewersNotebook")
	if nb and nb.has_method("is_tutorial_dismissed") \
			and nb.is_tutorial_dismissed("research_unverified"):
		return
	var dlg := AcceptDialog.new()
	dlg.title = "A note on sources"
	dlg.dialog_text = ResearchScreen.first_trap_message()
	dlg.confirmed.connect(func():
		if nb and nb.has_method("dismiss_tutorial"):
			nb.dismiss_tutorial("research_unverified")
	)
	add_child(dlg)
	dlg.popup_centered(Vector2i(520, 240))


# --- Tab: Staff --------------------------------------------------------------
# Deliberately a THIN tab that launches scenes/staff_screen.tscn, same as the
# recipe page. The staff screen is a big procedural UI and does not belong
# inline in this file.
func _build_staff_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Staff"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Staff"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var roster = get_node_or_null("/root/StaffRoster")
	if roster == null:
		sub.text = "(Staff system not loaded)"
		return

	var count: int = roster.all_employees().size()
	sub.text = "%d on staff · payroll $%d/day · capacity %d" % \
		[count, int(roster.total_daily_wages()), roster.max_staff()]

	# Badge the tab when someone needs attention — but only once the player
	# knows moods exist at all.
	var lens = get_node_or_null("/root/StaffLens")
	if lens and count > 0:
		var needy := 0
		for e in roster.all_employees():
			var rd = lens.read("mood_word", e.id)
			if rd.visible and str(rd.value) in ["asking", "slipping", "GIVING NOTICE"]:
				needy += 1
		if needy > 0:
			var warn := Label.new()
			warn.text = "⚠ %d need attention" % needy
			warn.add_theme_color_override("font_color", Color(0.9, 0.35, 0.35))
			page.add_child(warn)

	var open_btn := Button.new()
	open_btn.text = "Open Staff Board"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_staff_screen)
	page.add_child(open_btn)


func _open_staff_screen() -> void:
	var page = staff_scene.instantiate()
	# Hide the computer while the board is up — CanvasLayers stack numerically
	# and the computer would otherwise cover it.
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab: Marketing ----------------------------------------------------------
# Thin launcher for the code-built Social Media screen. Same pattern as Staff.
func _build_marketing_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Marketing"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Marketing"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var sm = get_node_or_null("/root/SocialMediaState")
	if sm == null:
		sub.text = "(Social media system not loaded)"
		return

	# Quick standing: total followers + any promises you still owe.
	var total_followers: int = 0
	for b in sm.BOROUGHS:
		total_followers += int(sm.followers.get(b, 0.0))
	sub.text = "%d followers across the boroughs." % total_followers

	var owed: int = sm.pending_promises.size()
	if owed > 0:
		var warn := Label.new()
		warn.text = "⚠ %d promise%s to deliver on" % [owed, "" if owed == 1 else "s"]
		warn.add_theme_color_override("font_color", Color(0.95, 0.70, 0.25))
		page.add_child(warn)

	var open_btn := Button.new()
	open_btn.text = "Open Lauter"   # the in-game photo app (12-17)
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_social_media_screen)
	page.add_child(open_btn)


func _open_social_media_screen() -> void:
	var page = social_media_script.new()
	# Hide the computer while the screen is up (CanvasLayers stack numerically).
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			_refresh_marketing_tab()
	)
	get_tree().current_scene.add_child(page)


func _refresh_marketing_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Marketing":
			child.queue_free()
	_build_marketing_tab()


# --- Tab: Brand (rename, logo, brewer look) -----------------------------------
# Fast / Medium new games skip the setup overlays, so the same three
# customizations stay reachable here after Day 1.
func _build_brand_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Brand"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Brewery Brand"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var gm = get_node_or_null("/root/GameManager")
	var sub := Label.new()
	sub.text = "Now pouring as %s. Rename the brewery, edit the logo, or restyle your brewer any time." % [
		str(gm.brewery_name) if gm else "your brewery"]
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	page.add_child(name_row)
	var name_edit := LineEdit.new()
	name_edit.text = str(gm.brewery_name) if gm else "Liquid Bliss"
	name_edit.placeholder_text = "Brewery name"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.custom_minimum_size = Vector2(0, 40)
	name_row.add_child(name_edit)
	var rename_btn := Button.new()
	rename_btn.text = "Rename brewery"
	rename_btn.custom_minimum_size = Vector2(180, 40)
	rename_btn.pressed.connect(func():
		var g = get_node_or_null("/root/GameManager")
		if g == null:
			return
		var next := name_edit.text.strip_edges()
		g.brewery_name = next if next != "" else g.brewery_name
		_save_brand()
		_refresh_brand_tab())
	name_row.add_child(rename_btn)

	var logo_btn := Button.new()
	logo_btn.text = "Edit logo / livery"
	logo_btn.custom_minimum_size = Vector2(240, 44)
	logo_btn.pressed.connect(_open_brand_logo_editor)
	page.add_child(logo_btn)

	var look_btn := Button.new()
	look_btn.text = "Restyle your brewer"
	look_btn.custom_minimum_size = Vector2(240, 44)
	look_btn.pressed.connect(_open_brand_character_creator)
	page.add_child(look_btn)

	# Your FEST: tents, banners, gate sign, stage curtain (once you've won one to host).
	var fest_lbl := Label.new()
	fest_lbl.text = "Your FEST — design what everyone sees" if FestLook.unlocked() else "Your FEST — win a FEST to host the next one, then design your tents and banners here"
	fest_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(fest_lbl)
	if FestLook.unlocked():
		var fest_row := HBoxContainer.new()
		fest_row.add_theme_constant_override("separation", 8)
		page.add_child(fest_row)
		for piece in FestLook.PIECES:
			var b := Button.new()
			b.text = str(FestLook.PIECES[piece]["title"])
			b.custom_minimum_size = Vector2(140, 44)
			b.pressed.connect(_open_fest_look_editor.bind(piece))
			fest_row.add_child(b)

func _open_fest_look_editor(piece: String) -> void:
	var host := get_tree().current_scene
	if host == null:
		return
	visible = false
	FestLook.open_editor(piece, host, func(saved: bool):
		if saved:
			_save_brand()
		if is_instance_valid(self):
			visible = true)


func _refresh_brand_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Brand":
			child.queue_free()
	_build_brand_tab()


func _save_brand() -> void:
	var ss = get_node_or_null("/root/SaveSystem")
	if ss and ss.has_method("save_game"):
		ss.save_game()


func _open_brand_logo_editor() -> void:
	var editor_script: Script = load("res://scripts/ui/livery/livery_editor.gd")
	if editor_script == null:
		return
	var gm = get_node_or_null("/root/GameManager")
	var editor: CanvasLayer = CanvasLayer.new()
	editor.set_script(editor_script)
	editor.setup(0, gm.brewery_logo if gm else {})   # 0 = Mode.LOGO
	editor.design_saved.connect(func(d: Dictionary):
		if gm:
			gm.brewery_logo = d
		_save_brand()
		if is_instance_valid(self):
			self.visible = true
			_refresh_brand_tab())
	editor.canceled.connect(func():
		if is_instance_valid(self):
			self.visible = true)
	self.visible = false
	var host := get_tree().current_scene
	if host:
		host.add_child(editor)
	else:
		self.visible = true


func _open_brand_character_creator() -> void:
	var scene: PackedScene = load("res://scenes/character_creator.tscn")
	if scene == null:
		return
	var overlay := CanvasLayer.new()
	overlay.layer = 95
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	var creator := scene.instantiate()
	CharacterCreator.as_overlay = true
	CharacterCreator.back_scene = ""
	CharacterCreator.overlay_host = overlay
	CharacterCreator.on_done = func():
		_save_brand()
		if is_instance_valid(self):
			self.visible = true
	overlay.add_child(creator)
	self.visible = false
	var host := get_tree().current_scene
	if host:
		host.add_child(overlay)
	else:
		self.visible = true



# --- Tab: Taproom (style) -----------------------------------------------------
# Shows the taproom furniture style picked at the start of the game and lets the
# player swap it (TaproomStylePicker → GameManager.bar_style, live re-skin).
const TAPROOM_TAB := "Taproom"

func _build_taproom_style_tab() -> void:
	# The tab scrolls: with the patio section it is taller than the screen, and it pushed the whole computer off the bottom.
	var scroll := ScrollContainer.new()
	scroll.name = TAPROOM_TAB
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	tabs.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	scroll.add_child(page)
	var title := Label.new()
	title.text = "Taproom Style"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)
	var gm = get_node_or_null("/root/GameManager")
	var cur: String = str(gm.bar_style) if gm else "rustic"
	var sub := Label.new()
	sub.text = "Current look: %s  (bar, stools, tables and chairs)" % str(TaproomBarArt.STYLE_NAMES.get(cur, cur))
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)
	var btn := Button.new()
	btn.text = "Change Taproom Style"
	btn.custom_minimum_size = Vector2(240, 44)
	btn.pressed.connect(_open_taproom_style_picker)
	page.add_child(btn)
	# Serving station: wider = more pints poured ahead, fewer bar seats
	page.add_child(HSeparator.new())
	var gm2 = get_node_or_null("/root/GameManager")
	if gm2 and gm2.get("serving_slots") != null:
		var n_slots: int = int(gm2.serving_slots)
		var st_lbl := Label.new()
		var seats_left: int = 0
		for x in [1392.0, 1452.0, 1512.0, 1572.0, 1632.0, 1692.0, 1752.0, 1812.0]:
			if ServingStation.seat_open(x):
				seats_left += 1
		st_lbl.text = "Serving station: %d slot%s  •  up to %d pints poured ahead  •  %d bar seats" % [
				n_slots, "" if n_slots == 1 else "s", int(gm2.bar_pint_capacity), seats_left]
		st_lbl.add_theme_font_size_override("font_size", 13)
		page.add_child(st_lbl)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		page.add_child(row)
		var wider := Button.new()
		wider.text = "Widen (+5 pints, −1 bar seat)"
		wider.custom_minimum_size = Vector2(220, 40)
		wider.disabled = n_slots >= 4   # GameManager.MAX_SERVING_SLOTS
		wider.pressed.connect(func():
			gm2.serving_slots = n_slots + 1
			_refresh_taproom_tab())
		row.add_child(wider)
		var narrower := Button.new()
		narrower.text = "Narrow (−5 pints, +1 bar seat)"
		narrower.custom_minimum_size = Vector2(220, 40)
		narrower.disabled = n_slots <= 1
		narrower.pressed.connect(func():
			gm2.serving_slots = n_slots - 1
			_refresh_taproom_tab())
		row.add_child(narrower)
		var open_now: bool = gm2.current_state == gm2.GameState.TAPROOM
		if open_now:   # seats are handed out when the taproom opens — change it while closed
			wider.disabled = true
			narrower.disabled = true
			var hint := Label.new()
			hint.text = "Change the serving station while the taproom is closed."
			hint.add_theme_font_size_override("font_size", 12)
			page.add_child(hint)
	# Back wall decor — label posters, logo sign, chalkboard tap list (WallDecorEditor)
	page.add_child(HSeparator.new())
	var decor_btn := Button.new()
	var n_decor: int = (gm.get("taproom_wall_decor") as Array).size() if gm else 0
	decor_btn.text = "Decorate the Back Wall  (%d piece%s)" % [n_decor, "" if n_decor == 1 else "s"]
	decor_btn.custom_minimum_size = Vector2(240, 44)
	decor_btn.tooltip_text = "Hang label posters, your logo sign and a chalkboard of what's on tap"
	decor_btn.pressed.connect(func():
		self.visible = false
		var ed := WallDecorEditor.open(get_tree().current_scene)
		ed.closed.connect(func():
			if is_instance_valid(self):
				self.visible = true
				_refresh_taproom_tab()))
	page.add_child(decor_btn)
	# Cave stone & copper taproom decorations (slate / marble / quartz / copper)
	var cave_decor_btn := Button.new()
	var n_cave: int = (gm.get("taproom_cave_decor") as Array).size() if gm else 0
	cave_decor_btn.text = "Cave Stone Decor  (%d piece%s)" % [n_cave, "" if n_cave == 1 else "s"]
	cave_decor_btn.custom_minimum_size = Vector2(240, 44)
	cave_decor_btn.tooltip_text = "Craft hammered copper, slate, marble, mosaic, and quartz taproom pieces from cave stone"
	cave_decor_btn.pressed.connect(func():
		self.visible = false
		var cat := CaveDecorCatalog.open(get_tree().current_scene)
		cat.closed.connect(func():
			if is_instance_valid(self):
				self.visible = true
				_refresh_taproom_tab()))
	page.add_child(cave_decor_btn)
	# Add a tap (back wall or a side wall) — TapLayout placement mode
	page.add_child(HSeparator.new())
	var taps_lbl := Label.new()
	var n_taps: int = get_tree().get_nodes_in_group("tap_handles").size()
	var fi = get_node_or_null("/root/FloorInventory")
	var handles: int = int(fi.in_storage("tap_handle")) if fi else 0
	taps_lbl.text = "Taps: %d   •   Tap Handles in storage: %d" % [n_taps, handles]
	taps_lbl.add_theme_font_size_override("font_size", 13)
	page.add_child(taps_lbl)
	var add_btn := Button.new()
	add_btn.text = "Add a Tap  ($%d + 1 Tap Handle)" % int(TapLayout.TAP_COST)
	add_btn.custom_minimum_size = Vector2(240, 44)
	var why := TapLayout.cant_add_reason(get_tree().current_scene)
	add_btn.disabled = why != ""
	add_btn.tooltip_text = why if why != "" else "Place it on the back wall"
	add_btn.pressed.connect(func():
		var scene := get_tree().current_scene
		_on_close_pressed()
		TapLayout.open_add_tap(scene))
	page.add_child(add_btn)
	if why != "":
		var why_lbl := Label.new()
		why_lbl.text = why
		why_lbl.add_theme_font_size_override("font_size", 12)
		why_lbl.add_theme_color_override("font_color", Color(0.9, 0.55, 0.45))
		page.add_child(why_lbl)
	_build_patio_section(page)


# --- Patio (outdoor taproom, user 12-04) ---------------------------------------
# Floor + fence look, picnic tables (a crafted Outdoor Picnic Table from storage, or
# buy one), umbrellas for shade, heaters for cold days. PatioState holds it all.
func _build_patio_section(page: VBoxContainer) -> void:
	var ps = get_node_or_null("/root/PatioState")
	if ps == null:
		return
	page.add_child(HSeparator.new())
	var t := Label.new()
	t.text = "Patio (outside — through the door in the tap wall)"
	t.add_theme_font_size_override("font_size", 16)
	page.add_child(t)
	var st := Label.new()
	st.text = "%s\nPicnic tables: %d / %d  •  in use today: %d  •  umbrellas: %d  •  heaters: %d" % [
			ps.weather_line(), ps.table_count(), ps.TABLE_SLOTS.size(), ps.usable_table_count(),
			ps.umbrellas.count(true), ps.heaters.count(true)]
	st.add_theme_font_size_override("font_size", 12)
	st.add_theme_color_override("font_color", Color(0.7, 0.68, 0.6))
	page.add_child(st)
	var eco = get_node_or_null("/root/EconomyManager")
	var gm = get_node_or_null("/root/GameManager")
	var toast := func(msg: String) -> void:
		if gm and gm.has_method("show_toast"):
			gm.show_toast(msg, 3.0)
	var pay := func(cost: float) -> bool:
		if eco == null:
			return true
		if not eco.can_afford(cost):
			toast.call("That costs $%d." % int(cost))
			return false
		eco.spend_money(cost)
		return true
	# floor + fence pickers
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var fl_lbl := Label.new()
	fl_lbl.text = "Floor:"
	row.add_child(fl_lbl)
	var fl := OptionButton.new()
	for k in ps.FLOOR_ORDER:
		fl.add_item("%s  ($%d)" % [ps.FLOORS[k], int(ps.FLOOR_COST[k])])
	fl.selected = ps.FLOOR_ORDER.find(ps.floor_kind)
	fl.item_selected.connect(func(i: int):
		var k: String = ps.FLOOR_ORDER[i]
		if k != ps.floor_kind and pay.call(float(ps.FLOOR_COST[k])):
			ps.set_floor(k)
		_refresh_taproom_tab())
	row.add_child(fl)
	var fe_lbl := Label.new()
	fe_lbl.text = "   Fence:"
	row.add_child(fe_lbl)
	var fe := OptionButton.new()
	for k in ps.FENCE_ORDER:
		fe.add_item("%s  ($%d)" % [ps.FENCES[k], int(ps.FENCE_COST)])
	fe.selected = ps.FENCE_ORDER.find(ps.fence_style())
	fe.item_selected.connect(func(i: int):
		var k: String = ps.FENCE_ORDER[i]
		if k != ps.fence_style() and pay.call(float(ps.FENCE_COST)):
			ps.set_fence(k)
		_refresh_taproom_tab())
	row.add_child(fe)
	# furniture
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	page.add_child(row2)
	var fi = get_node_or_null("/root/FloorInventory")
	var crafted: int = int(fi.in_storage("outdoor_picnic_table")) if fi else 0
	var add_t := Button.new()
	add_t.text = ("Add Picnic Table (1 in storage)" if crafted > 0 else "Add Picnic Table ($%d)" % int(ps.TABLE_COST))
	add_t.tooltip_text = "Seats 6, in your taproom style. Craft an Outdoor Picnic Table at the wood bench to place one free."
	add_t.custom_minimum_size = Vector2(220, 40)
	add_t.disabled = ps.free_table_slot() < 0
	add_t.pressed.connect(func():
		var slot: int = ps.free_table_slot()
		if slot < 0:
			return
		if crafted > 0:
			fi.place_one("outdoor_picnic_table")
		elif not pay.call(float(ps.TABLE_COST)):
			return
		ps.add_table(slot)
		toast.call("Picnic table set out on the patio.")
		_refresh_taproom_tab())
	row2.add_child(add_t)
	var add_u := Button.new()
	add_u.text = "Add Umbrella ($%d)" % int(ps.UMBRELLA_COST)
	add_u.tooltip_text = "Shade for one picnic table — on hot sunny days only shaded tables get used."
	add_u.custom_minimum_size = Vector2(170, 40)
	var u_slot := -1
	for i in ps.tables.size():
		if ps.tables[i] and not ps.umbrellas[i]:
			u_slot = i
			break
	add_u.disabled = u_slot < 0
	add_u.pressed.connect(func():
		if pay.call(float(ps.UMBRELLA_COST)):
			ps.set_umbrella(u_slot, true)
		_refresh_taproom_tab())
	row2.add_child(add_u)
	var add_h := Button.new()
	add_h.text = "Add Heater ($%d)" % int(ps.HEATER_COST)
	add_h.tooltip_text = "A patio heater warms the tables around it — on cold days only heated tables get used."
	add_h.custom_minimum_size = Vector2(160, 40)
	var h_spot: int = ps.heaters.find(false)
	add_h.disabled = h_spot < 0
	add_h.pressed.connect(func():
		if pay.call(float(ps.HEATER_COST)):
			ps.set_heater(h_spot, true)
		_refresh_taproom_tab())
	row2.add_child(add_h)
	var note := Label.new()
	note.text = "Guests drink only on the patio floor inside the fence; the lawn and the staff strip behind the container bar are off limits.\nThe container bar's taps work like the ones inside — add more with Add a Tap. Kegs left in its open end stay cold.\nNew tables are seated from the next time you open."
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.6, 0.58, 0.52))
	page.add_child(note)

## Rebuild the Taproom tab in place (after the serving station changes).
func _refresh_taproom_tab() -> void:
	for child in tabs.get_children():
		if child.name == TAPROOM_TAB:
			var idx: int = child.get_index()
			child.free()
			_build_taproom_style_tab()
			tabs.move_child(tabs.get_child(tabs.get_child_count() - 1), idx)
			tabs.current_tab = idx
			break

func _open_taproom_style_picker() -> void:
	self.visible = false
	var p := TaproomStylePicker.open(get_tree().current_scene, false)
	p.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			for child in tabs.get_children():
				if child.name == TAPROOM_TAB:
					var idx: int = child.get_index()
					child.free()
					_build_taproom_style_tab()
					tabs.move_child(tabs.get_child(tabs.get_child_count() - 1), idx)
					tabs.current_tab = idx
					break
	)


# --- Tab: Desk (style) --------------------------------------------------------
# The Brewer's Desk look: desk, computer and radio, picked separately
# (DeskStylePicker → GameManager.desk_style / computer_style / radio_style, live re-skin).
const DESK_TAB := "Desk"

func _build_desk_style_tab() -> void:
	var page := VBoxContainer.new()
	page.name = DESK_TAB
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)
	var title := Label.new()
	title.text = "Brewer's Desk"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)
	var gm = get_node_or_null("/root/GameManager")
	var d: String = str(gm.desk_style) if gm else "steel"
	var c: String = str(gm.computer_style) if gm else "retro"
	var r: String = str(gm.radio_style) if gm else "tape"
	var sub := Label.new()
	sub.text = "Desk: %s\nComputer: %s\nRadio: %s" % [
		str(BrewersDeskArt.DESK_NAMES.get(d, d)), str(BrewersDeskArt.COMPUTER_NAMES.get(c, c)),
		str(BrewersDeskArt.RADIO_NAMES.get(r, r))]
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)
	var btn := Button.new()
	btn.text = "Change Desk Setup"
	btn.custom_minimum_size = Vector2(240, 44)
	btn.pressed.connect(_open_desk_style_picker)
	page.add_child(btn)

func _open_desk_style_picker() -> void:
	self.visible = false
	var p := DeskStylePicker.open(get_tree().current_scene)
	p.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			for child in tabs.get_children():
				if child.name == DESK_TAB:
					var idx: int = child.get_index()
					child.free()
					_build_desk_style_tab()
					tabs.move_child(tabs.get_child(tabs.get_child_count() - 1), idx)
					tabs.current_tab = idx
					break
	)


# --- Tab: Books ---------------------------------------------------------------
# Thin launcher for the code-built Books screen. Same pattern as Marketing.
func _build_bookkeeping_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Books"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Books"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var bk = get_node_or_null("/root/BookkeepingState")
	if bk == null:
		sub.text = "(Bookkeeping not loaded)"
		return

	sub.text = bk.status_summary()

	if bk.is_bill_overdue():
		var warn := Label.new()
		warn.text = "⚠ Overdue — pay it down before interest piles up further"
		warn.add_theme_color_override("font_color", Color(0.9, 0.35, 0.35))
		page.add_child(warn)

	var open_btn := Button.new()
	open_btn.text = "Open the Books"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_bookkeeping_screen)
	page.add_child(open_btn)


func _open_bookkeeping_screen() -> void:
	var page = bookkeeping_script.new()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			_refresh_bookkeeping_tab()
	)
	get_tree().current_scene.add_child(page)


func _refresh_bookkeeping_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Books":
			child.queue_free()
	_build_bookkeeping_tab()


# --- Tab: Supplies -------------------------------------------------------------
# BusinessPurchasing: order cleaning chemicals (caustic/acid/sani) from a
# distributor — same delivery-speed-tiers shape as the CO2 tank's own order
# menu (which now gets the same EFFICIENCY/SPEED bonuses under the hood).
func _build_supplies_tab() -> void:
	# Chemicals + malt + hops make a long page — scroll it.
	var scroll := ScrollContainer.new()
	scroll.name = "Supplies"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	tabs.set_tab_title(scroll.get_index(), SUPPLIES_TAB_TITLE)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	scroll.add_child(page)

	var title := Label.new()
	title.text = "Order Supplies — delivered to the brewery"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)
	var sub := Label.new()
	sub.text = "Malt, hops, brewing salts and flavorings · seeds, hop rhizomes and fertilizer for the farm · cleaning chemicals."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.7, 0.75, 0.7))
	page.add_child(sub)

	_build_malt_suppliers_section(page)
	page.add_child(HSeparator.new())
	_build_hop_suppliers_section(page)
	page.add_child(HSeparator.new())
	_build_brew_salts_section(page)
	page.add_child(HSeparator.new())
	_build_flavor_suppliers_section(page)
	page.add_child(HSeparator.new())
	_build_farm_supply_section(page)
	page.add_child(HSeparator.new())
	_build_chem_supplies_section(page)
	page.add_child(HSeparator.new())
	_build_feed_coop_section(page)
	page.add_child(HSeparator.new())
	_build_general_store_section(page)


## Brewing salts (BrewSalts): a bag at a time. You can dig them in the cave too.
func _build_brew_salts_section(page: VBoxContainer) -> void:
	var ci = get_node_or_null("/root/CraftingInventory")
	if ci == null:
		return
	var hdr := Label.new()
	hdr.text = "Brewing Salts — change your water to suit the beer. You're asked about them when you start a brew. Also found in the cave."
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hdr)
	var gm = get_node_or_null("/root/GameManager")
	var em = get_node_or_null("/root/EconomyManager")
	for s in BrewSalts.ORDER:
		var key: String = str(s)
		var d: Dictionary = BrewSalts.SALTS[key]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var b := Button.new()
		b.name = "Buy_" + key
		b.custom_minimum_size = Vector2(280, 34)
		b.text = "%s, %d lb ($%d)" % [d["name"], int(d["bag_lbs"]), int(d["price"])]
		b.pressed.connect(func():
			if em and not em.spend_money(float(d["price"])):
				if gm: gm.show_toast("Not enough money.", 2.0)
				return
			ci.add(key, int(d["bag_lbs"]))
			if gm:
				gm.show_toast("%d lb of %s delivered." % [int(d["bag_lbs"]), str(d["name"]).to_lower()], 2.5)
			_refresh_supplies_tab())
		row.add_child(b)
		var info := Label.new()
		info.text = "%d lb on hand. %s" % [int(ci.get_count(key)), d["blurb"]]
		info.add_theme_font_size_override("font_size", 12)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		page.add_child(row)


## Cleaning chemicals (CipSupplies): stock, a pending delivery, or the order quotes.
func _build_chem_supplies_section(page: VBoxContainer) -> void:
	var cs = get_node_or_null("/root/CipSupplies")
	if cs == null:
		var sub := Label.new()
		sub.text = "(Supplies not loaded)"
		sub.add_theme_font_size_override("font_size", 12)
		sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(sub)
		return

	var stock_lbl := Label.new()
	stock_lbl.text = "On hand — Caustic %.0f oz (%.1f gal)  ·  Acid %.0f oz  ·  Sani %.0f oz  ·  Line cleaner %.0f oz (%d cleans)" % \
			[cs.caustic_oz, cs.caustic_oz / 128.0, cs.acid_oz, cs.sani_oz, cs.line_oz, cs.line_cleaner_fills()]
	stock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stock_lbl.add_theme_font_size_override("font_size", 12)
	stock_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(stock_lbl)

	var pending: Dictionary = cs.get_pending_chem_order()
	if not pending.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		var days_left: int = maxi(0, int(pending.get("arrival_day", 0)) - today)
		var pend_lbl := Label.new()
		pend_lbl.text = "Chemical delivery on the way — arriving in %d day(s)." % days_left
		pend_lbl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
		pend_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		page.add_child(pend_lbl)
		return

	var hdr := Label.new()
	hdr.text = "Order Cleaning Chemicals — 5 gal pails, or buy in bulk (55 gal drum / 275 gal tote) for less per oz"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hdr)

	# One row per chemical: a button per container (adds one to the cart).
	for chem in cs.CHEM_ORDER:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		page.add_child(row)
		var name_lbl := Label.new()
		name_lbl.text = String(cs.CHEM_NAMES[chem])
		name_lbl.custom_minimum_size = Vector2(110, 0)
		name_lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(name_lbl)
		for u in cs.chem_units(chem):
			var ub := Button.new()
			ub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ub.custom_minimum_size = Vector2(0, 44)
			ub.text = "+ %s  $%s\n$%.2f/oz" % [u["label"], _fmt_money(float(u["price"])), cs.price_per_oz(chem, String(u["key"]))]
			var c: String = chem
			var k: String = String(u["key"])
			ub.pressed.connect(func():
				cs.cart_add(c, k, 1)
				_refresh_supplies_tab()
			)
			row.add_child(ub)

	var lines: Array = cs.cart_lines()
	if lines.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Cart is empty — pick some pails, drums or totes above."
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(empty_lbl)
		return
	var cart_lbl := Label.new()
	var parts: Array = []
	for L in lines:
		parts.append(String(L["label"]))
	cart_lbl.text = "Cart: " + ", ".join(parts)
	cart_lbl.add_theme_font_size_override("font_size", 12)
	cart_lbl.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	cart_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(cart_lbl)
	var clear_btn := Button.new()
	clear_btn.text = "Clear cart"
	clear_btn.custom_minimum_size = Vector2(0, 30)
	clear_btn.pressed.connect(func():
		cs.cart_clear()
		_refresh_supplies_tab()
	)
	page.add_child(clear_btn)

	var quotes: Array = cs.get_chem_order_quotes()
	var em = get_node_or_null("/root/EconomyManager")
	for quote in quotes:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 38)
		if float(quote["total_oz"]) <= 0.5:
			btn.text = "Cart is empty"
			btn.disabled = true
		else:
			btn.text = "Order %s — %.0f gal for $%s" % [quote["label"], float(quote["total_oz"]) / 128.0, _fmt_money(float(quote["cost"]))]
			var can_afford: bool = em == null or em.can_afford(quote["cost"])
			btn.disabled = not can_afford
			btn.tooltip_text = "" if can_afford else "Not enough money"
			var key: String = quote["key"]
			btn.pressed.connect(func():
				cs.place_chem_order(key)
				_refresh_supplies_tab()
			)
		page.add_child(btn)


# Malt suppliers (MaltSupplyState): pick a supplier + malt + sacks, order. The
# picks survive the page rebuild after each order.
var _malt_supplier_sel: String = "riverbend"
var _malt_grain_sel: String = "two_row_lbs"
var _malt_sacks_sel: int = 4
var _malt_silo_sel: int = -1            # deliver to this silo, or -1 = as bags

func _build_malt_suppliers_section(page: VBoxContainer) -> void:
	var mss = get_node_or_null("/root/MaltSupplyState")
	var inv = get_node_or_null("/root/IngredientInventory")
	if mss == null or inv == null:
		return
	var em = get_node_or_null("/root/EconomyManager")

	var hdr := Label.new()
	hdr.text = "Order Malt — 50 lb sacks  ·  5★ malt can't be bought: grow and malt your own"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(hdr)

	# Supplier picker — one toggle per supplier, with grade, prices and delivery.
	var group := ButtonGroup.new()
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 6)
	page.add_child(srow)
	for sid in MaltSupplyState.SUPPLIER_ORDER:
		var info: Dictionary = MaltSupplyState.SUPPLIERS[sid]
		var days: int = mss.delivery_days(sid)
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = sid == _malt_supplier_sel
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 58)
		b.text = "%s  %s
base $%.2f/lb · specialty $%.2f/lb
%s" % [
			info["name"], MaltQuality.stars(MaltQuality.quality_for_star(int(info["star"]))),
			float(info["base_price"]), float(info["specialty_price"]),
			"same-day delivery" if days <= 0 else "arrives in %d day(s)" % days]
		b.tooltip_text = str(info["blurb"])
		b.pressed.connect(func():
			_malt_supplier_sel = sid
			_refresh_supplies_tab()
		)
		srow.add_child(b)

	# Malt + sack count + quote + order.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var grain_opt := OptionButton.new()
	grain_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grains: Array = mss.buyable_grains()
	for i in grains.size():
		var g: Dictionary = grains[i]
		grain_opt.add_item("%s — $%.2f/lb" % [g["display"], mss.price_per_lb(_malt_supplier_sel, str(g["var"]))], i)
		if str(g["var"]) == _malt_grain_sel:
			grain_opt.select(i)
	row.add_child(grain_opt)
	var sacks := SpinBox.new()
	sacks.min_value = 1
	sacks.max_value = MaltSupplyState.MAX_SACKS_PER_ORDER
	sacks.value = _malt_sacks_sel
	sacks.suffix = "sacks"
	row.add_child(sacks)
	# Bags to the storage, or loose into a silo that takes this malt.
	var to_opt := OptionButton.new()
	row.add_child(to_opt)
	var fill_to := func():
		var sm = get_node_or_null("/root/SiloManager")
		to_opt.clear()
		to_opt.add_item("Deliver as bags", 0)
		for s in (sm.silos_accepting(_malt_grain_sel) if sm else []):
			to_opt.add_item("Into %s" % sm.display_name_for(int(s["id"])), int(s["id"]))
		var at := to_opt.get_item_index(_malt_silo_sel) if _malt_silo_sel > 0 else 0
		if at < 0:
			at = 0
			_malt_silo_sel = -1
		to_opt.select(at)
	fill_to.call()

	var quote_lbl := Label.new()
	quote_lbl.add_theme_font_size_override("font_size", 13)
	page.add_child(quote_lbl)
	var stock_lbl := Label.new()
	stock_lbl.add_theme_font_size_override("font_size", 12)
	stock_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	stock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(stock_lbl)
	var order_btn := Button.new()
	order_btn.custom_minimum_size = Vector2(0, 38)
	page.add_child(order_btn)
	var msg_lbl := Label.new()
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_lbl.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	page.add_child(msg_lbl)

	var refresh_quote := func():
		var cost: float = mss.quote(_malt_supplier_sel, _malt_grain_sel, _malt_sacks_sel)
		quote_lbl.text = "%d sacks × 50 lb = %d lb from %s — $%.0f" % [_malt_sacks_sel,
			_malt_sacks_sel * int(MaltSupplyState.SACK_LBS), mss.supplier_name(_malt_supplier_sel), cost]
		var parts: Array = ["Riverbend 3★ %d lb" % int(float(inv.get(_malt_grain_sel)))]
		var bands: Dictionary = inv.bought_malt_band(_malt_grain_sel)
		for sk in bands:
			if float(bands[sk]) > 0.5:
				parts.append("%s %s %d lb" % [mss.supplier_name(mss.supplier_for_star(int(sk))),
					MaltQuality.stars(MaltQuality.quality_for_star(int(sk))), int(float(bands[sk]))])
		stock_lbl.text = "On hand: " + "  ·  ".join(parts)
		var can_afford: bool = em == null or em.can_afford(cost)
		var full: String = mss.room_problem(_malt_grain_sel, _malt_sacks_sel * MaltSupplyState.SACK_LBS, _malt_silo_sel)
		msg_lbl.text = full
		order_btn.text = "Order for $%.0f" % cost
		order_btn.disabled = not can_afford or full != ""
		order_btn.tooltip_text = "" if can_afford else "Not enough money"
	to_opt.item_selected.connect(func(i: int):
		_malt_silo_sel = to_opt.get_item_id(i) if i > 0 else -1
		refresh_quote.call()
	)
	grain_opt.item_selected.connect(func(idx: int):
		_malt_grain_sel = str(grains[idx]["var"])
		fill_to.call()
		refresh_quote.call()
	)
	sacks.value_changed.connect(func(v: float):
		_malt_sacks_sel = int(v)
		refresh_quote.call()
	)
	order_btn.pressed.connect(func():
		var err: String = mss.place_order(_malt_supplier_sel, _malt_grain_sel, _malt_sacks_sel, _malt_silo_sel)
		if err != "":
			msg_lbl.text = err
		else:
			_refresh_supplies_tab()
	)
	refresh_quote.call()

	# Deliveries still on the way.
	if not mss.pending_orders.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		for o in mss.pending_orders:
			var pl := Label.new()
			pl.text = "On the way: %d lb %s from %s — arriving in %d day(s)" % [int(o["lbs"]),
				mss.grain_display(str(o["var"])), mss.supplier_name(str(o["supplier"])),
				maxi(0, int(o.get("arrival_day", today)) - today)]
			pl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
			page.add_child(pl)


# Flavor companies (FlavorSupplyState): company + flavor + bottles. Same shape as the malt section.
var _flavor_supplier_sel: String = "orchard"
var _flavor_sel: String = "lime"
var _flavor_count_sel: int = 2

func _build_flavor_suppliers_section(page: VBoxContainer) -> void:
	var fs = get_node_or_null("/root/FlavorSupplyState")
	if fs == null:
		return
	var em = get_node_or_null("/root/EconomyManager")

	var hdr := Label.new()
	hdr.text = "Order Flavorings for hard seltzer — 1 quart (32 oz) bottles  ·  5★ can't be bought: make your own in the Flavors tab"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(hdr)

	var group := ButtonGroup.new()
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 6)
	page.add_child(srow)
	for sid in FlavorSupplyState.SUPPLIER_ORDER:
		var info: Dictionary = FlavorSupplyState.SUPPLIERS[sid]
		var days: int = fs.delivery_days(sid)
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = sid == _flavor_supplier_sel
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 58)
		b.text = "%s  %s\n$%.0f a bottle · yours for $%.0f\n%s" % [
			info["name"], MaltQuality.stars(MaltQuality.quality_for_star(int(info["star"]))),
			fs.price_per_bottle(sid, "lime"), fs.price_per_bottle(sid, ""),
			"same-day delivery" if days <= 0 else "arrives in %d day(s)" % days]
		b.tooltip_text = str(info["blurb"])
		b.pressed.connect(func():
			_flavor_supplier_sel = sid
			_refresh_supplies_tab()
		)
		srow.add_child(b)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var items: Array = fs.catalog(_flavor_supplier_sel)
	if not items.any(func(it): return it["key"] == _flavor_sel):
		_flavor_sel = "lime"
	for i in items.size():
		opt.add_item("%s — $%.0f a bottle" % [items[i]["name"], fs.price_per_bottle(_flavor_supplier_sel, items[i]["key"])], i)
		if items[i]["key"] == _flavor_sel:
			opt.select(i)
	row.add_child(opt)
	var bottles := SpinBox.new()
	bottles.min_value = 1
	bottles.max_value = FlavorSupplyState.MAX_BOTTLES
	bottles.value = _flavor_count_sel
	bottles.suffix = "bottles"
	row.add_child(bottles)

	var quote_lbl := Label.new()
	quote_lbl.add_theme_font_size_override("font_size", 13)
	page.add_child(quote_lbl)
	var order_btn := Button.new()
	order_btn.custom_minimum_size = Vector2(0, 38)
	page.add_child(order_btn)
	var msg_lbl := Label.new()
	msg_lbl.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	page.add_child(msg_lbl)

	var refresh_quote := func():
		var cost: float = fs.quote(_flavor_supplier_sel, _flavor_sel, _flavor_count_sel)
		var days: int = fs.delivery_days(_flavor_supplier_sel, _flavor_sel)
		quote_lbl.text = "%d oz of %s, %s. Enough for about %d barrels. On hand: %.0f oz." % [_flavor_count_sel * int(FlavorSupplyState.BOTTLE_OZ),
			fs.item_name(_flavor_sel), "delivered today" if days <= 0 else "here in %d day(s)" % days,
			int(_flavor_count_sel * FlavorSupplyState.BOTTLE_OZ / Seltzer.FULL_OZ * Seltzer.strength(float(FlavorSupplyState.SUPPLIERS[_flavor_supplier_sel]["star"]))),
			fs.total_oz(_flavor_sel)]
		var can_afford: bool = em == null or em.can_afford(cost)
		order_btn.text = "Order for $%.0f" % cost
		order_btn.disabled = not can_afford
		order_btn.tooltip_text = "" if can_afford else "Not enough money"
	opt.item_selected.connect(func(idx: int):
		_flavor_sel = str(items[idx]["key"])
		refresh_quote.call()
	)
	bottles.value_changed.connect(func(v: float):
		_flavor_count_sel = int(v)
		refresh_quote.call()
	)
	order_btn.pressed.connect(func():
		var err: String = fs.place_order(_flavor_supplier_sel, _flavor_sel, _flavor_count_sel)
		if err != "":
			msg_lbl.text = err
		else:
			_refresh_supplies_tab()
	)
	refresh_quote.call()

	for o in fs.pending_orders:
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		var pl := Label.new()
		pl.text = "On the way: %d bottle(s) of %s from %s — arriving in %d day(s)" % [int(o["bottles"]), fs.item_name(str(o["key"])),
			fs.supplier_name(str(o["supplier"])), maxi(0, int(o["arrival_day"]) - today)]
		pl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
		page.add_child(pl)


# Hop suppliers (HopSupplyState): supplier + hop + pack (1 lb bag / 11 lb box) +
# count. Picks survive the page rebuild after each order.
var _hop_supplier_sel: String = "greenbine"
var _hop_var_sel: String = "citra_oz"
var _hop_pack_sel: String = "bag"
var _hop_count_sel: int = 2

func _build_hop_suppliers_section(page: VBoxContainer) -> void:
	var hss = get_node_or_null("/root/HopSupplyState")
	var inv = get_node_or_null("/root/IngredientInventory")
	if hss == null or inv == null:
		return
	var em = get_node_or_null("/root/EconomyManager")

	var hdr := Label.new()
	hdr.text = "Order Hops — T90 pellets  ·  5★ hops can't be bought: grow your own"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(hdr)

	# Supplier picker — grade, prices by variety class, crop age, delivery.
	var group := ButtonGroup.new()
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 6)
	page.add_child(srow)
	for sid in HopSupplyState.SUPPLIER_ORDER:
		var info: Dictionary = HopSupplyState.SUPPLIERS[sid]
		var days: int = hss.delivery_days(sid)
		var m: float = float(info["price_mult"])
		var cls: Array = info["classes"]
		var top_line: String = "no hyped or import hops"
		if "hyped" in cls:
			top_line = "hyped $%.2f · import $%.2f /lb" % [
				float(HopSupplyState.CLASS_PRICE["hyped"]) * m, float(HopSupplyState.CLASS_PRICE["import"]) * m]
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = sid == _hop_supplier_sel
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 74)
		b.text = "%s  %s\nclassic $%.2f · aroma $%.2f /lb\n%s\ncrop ~%d month(s) old · %s" % [
			info["name"], MaltQuality.stars(MaltQuality.quality_for_star(int(info["star"]))),
			float(HopSupplyState.CLASS_PRICE["classic"]) * m, float(HopSupplyState.CLASS_PRICE["aroma"]) * m,
			top_line, int(info["crop_age_months"]),
			"same day" if days <= 0 else "arrives in %d day(s)" % days]
		b.tooltip_text = str(info["blurb"])
		b.pressed.connect(func():
			_hop_supplier_sel = sid
			_refresh_supplies_tab()
		)
		srow.add_child(b)

	# Hop + pack + count + quote + order.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var hop_opt := OptionButton.new()
	hop_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hops: Array = hss.catalog(_hop_supplier_sel)
	var carried := false
	for h in hops:
		if str(h["var"]) == _hop_var_sel:
			carried = true
	if not carried and not hops.is_empty():
		_hop_var_sel = str(hops[0]["var"])   # e.g. Back-Shelf doesn't carry Citra
	# family headings, A–Z; item id = index into `hops`
	var hop_objs: Array = hops.map(func(h): return HopDatabase.get_hop_by_display(str(h["display"])))
	HopDatabase.fill_dropdown(hop_opt, hop_objs, func(ho):
		var h: Dictionary = hops[hop_objs.find(ho)]
		return "%s (%s) — $%.2f/lb" % [h["display"], HopSupplyState.CLASS_LABEL[h["class"]],
			hss.price_per_lb(_hop_supplier_sel, str(h["var"]))])
	for i in hop_opt.item_count:
		var id := hop_opt.get_item_id(i)
		if not hop_opt.is_item_separator(i) and id >= 0 and str(hops[id]["var"]) == _hop_var_sel:
			hop_opt.select(i)
	row.add_child(hop_opt)
	var pack_opt := OptionButton.new()
	var pack_keys: Array = HopSupplyState.PACKS.keys()
	for i in pack_keys.size():
		var pk: Dictionary = HopSupplyState.PACKS[pack_keys[i]]
		var disc: float = float(pk["discount"])
		pack_opt.add_item(str(pk["label"]) + ((" (-%d%%)" % int(round(disc * 100.0))) if disc > 0.0 else ""), i)
		if pack_keys[i] == _hop_pack_sel:
			pack_opt.select(i)
	row.add_child(pack_opt)
	var count := SpinBox.new()
	count.min_value = 1
	count.max_value = HopSupplyState.MAX_PACKS_PER_ORDER
	count.value = _hop_count_sel
	row.add_child(count)

	var quote_lbl := Label.new()
	quote_lbl.add_theme_font_size_override("font_size", 13)
	page.add_child(quote_lbl)
	var stock_lbl := Label.new()
	stock_lbl.add_theme_font_size_override("font_size", 12)
	stock_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	stock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(stock_lbl)
	var order_btn := Button.new()
	order_btn.custom_minimum_size = Vector2(0, 38)
	page.add_child(order_btn)
	var msg_lbl := Label.new()
	msg_lbl.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	page.add_child(msg_lbl)

	var refresh_quote := func():
		var cost: float = hss.quote(_hop_supplier_sel, _hop_var_sel, _hop_pack_sel, _hop_count_sel)
		var lbs: float = float(HopSupplyState.PACKS[_hop_pack_sel]["lbs"]) * _hop_count_sel
		quote_lbl.text = "%d × %s = %.0f lb of %s from %s — $%.0f" % [_hop_count_sel,
			HopSupplyState.PACKS[_hop_pack_sel]["label"], lbs, hss.hop_display(_hop_var_sel),
			hss.supplier_name(_hop_supplier_sel), cost]
		var parts: Array = ["Greenbine 3★ %.1f lb" % (float(inv.get(_hop_var_sel)) / HopSupplyState.OZ_PER_LB)]
		var bands: Dictionary = inv.bought_hop_band(_hop_var_sel)
		for sk in bands:
			if float(bands[sk]) > 0.5:
				parts.append("%s %s %.1f lb" % [hss.supplier_name(hss.supplier_for_star(int(sk))),
					MaltQuality.stars(MaltQuality.quality_for_star(int(sk))), float(bands[sk]) / HopSupplyState.OZ_PER_LB])
		stock_lbl.text = "On hand: " + "  ·  ".join(parts)
		var can_afford: bool = em == null or em.can_afford(cost)
		order_btn.text = "Order for $%.0f" % cost
		order_btn.disabled = hops.is_empty() or not can_afford
		order_btn.tooltip_text = "" if can_afford else "Not enough money"
	hop_opt.item_selected.connect(func(idx: int):
		_hop_var_sel = str(hops[hop_opt.get_item_id(idx)]["var"])
		refresh_quote.call()
	)
	pack_opt.item_selected.connect(func(idx: int):
		_hop_pack_sel = str(pack_keys[idx])
		refresh_quote.call()
	)
	count.value_changed.connect(func(v: float):
		_hop_count_sel = int(v)
		refresh_quote.call()
	)
	order_btn.pressed.connect(func():
		var err: String = hss.place_order(_hop_supplier_sel, _hop_var_sel, _hop_pack_sel, _hop_count_sel)
		if err != "":
			msg_lbl.text = err
		else:
			_refresh_supplies_tab()
	)
	refresh_quote.call()

	# Deliveries still on the way.
	if not hss.pending_orders.is_empty():
		var tm = get_node_or_null("/root/TimeManager")
		var today: int = tm.total_day_count() if tm else 0
		for o in hss.pending_orders:
			var pl := Label.new()
			pl.text = "On the way: %.0f lb %s from %s — arriving in %d day(s)" % [
				float(o["oz"]) / HopSupplyState.OZ_PER_LB, hss.hop_display(str(o["var"])),
				hss.supplier_name(str(o["supplier"])), maxi(0, int(o.get("arrival_day", today)) - today)]
			pl.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
			page.add_child(pl)


func _refresh_supplies_tab() -> void:
	# Rebuild in place: same tab slot, still selected (a plain re-add would land
	# at the end of the tab bar and flip the player to another tab).
	var old := tabs.get_node_or_null("Supplies")
	var idx: int = old.get_index() if old else tabs.get_child_count()
	var was_current: bool = old != null and tabs.current_tab == idx
	if old:
		tabs.remove_child(old)
		old.queue_free()
	_build_supplies_tab()
	var page := tabs.get_node("Supplies")
	tabs.move_child(page, idx)
	tabs.set_tab_title(idx, SUPPLIES_TAB_TITLE)
	if was_current:
		tabs.current_tab = idx


# --- Tab: Accounts (self-distribution) -------------------------------------------
# Bars, restaurants and shops that buy your beer (VenueAccounts). Pick a borough,
# pitch a venue with a beer (case trial → tap line / shelf), swap beers, drop the
# price, or drop the account. Orders resolve Sunday night from real stock.
var _acct_borough_sel: String = ""
var _delivery_note: String = ""          # last delivery-panel result, shown again after the tab rebuilds

func _build_accounts_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Accounts"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 6)
	scroll.add_child(page)

	var title := Label.new()
	title.text = "Accounts — selling to bars, restaurants & shops"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var va = get_node_or_null("/root/VenueAccounts")
	if va == null:
		return
	if _acct_borough_sel == "":
		_acct_borough_sel = va._starting_borough()
	var rep: float = va._rep()

	var sub := Label.new()
	sub.text = "Reputation %d · %d venues per borough will meet you · route %d / %d stops · orders go out Sunday night from your kegs and case pallets" % [
		int(rep), VenueAccounts.venues_willing(rep), va.active_count(), va.max_stops()]
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(sub)

	# Last week's news: warnings first — they're what the player can still fix.
	var lw: Dictionary = va.last_week_report
	for key in ["warnings", "losses", "wins"]:
		for line in lw.get(key, []):
			var l := Label.new()
			l.text = ("⚠ " if key == "warnings" else ("✖ " if key == "losses" else "✔ ")) + str(line)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.add_theme_font_size_override("font_size", 12)
			l.add_theme_color_override("font_color", {"warnings": Color(1.0, 0.8, 0.4),
				"losses": Color(1.0, 0.5, 0.45), "wins": Color(0.55, 0.9, 0.6)}[key])
			page.add_child(l)

	# 🚚 Deliveries: today's run (and what's coming), the truck, load / run buttons.
	var dr = get_node_or_null("/root/DeliveryRoutes")
	if dr:
		_build_deliveries_panel(page, dr)

	# What you can send right now.
	var stock: Dictionary = va.stock_by_beer()
	var stock_lbl := Label.new()
	var parts: Array = []
	for brand in stock:
		var e: Dictionary = stock[brand]
		parts.append("%s: %d cases, %.1f bbl in kegs" % [brand, int(e["cases"]), float(e["kegs_bbl"])])
	stock_lbl.text = "In stock: " + ("  ·  ".join(parts) if not parts.is_empty() else "nothing packaged yet — fill kegs or run the packaging line")
	stock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stock_lbl.add_theme_font_size_override("font_size", 12)
	page.add_child(stock_lbl)

	# Beers to choose from: what's in stock, then every recipe you have.
	var beers: Array = stock.keys()
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib:
		for n in lib.get_names():
			if not beers.has(str(n)):
				beers.append(str(n))

	var brow := HBoxContainer.new()
	page.add_child(brow)
	var bl := Label.new()
	bl.text = "Borough:"
	brow.add_child(bl)
	var bopt := OptionButton.new()
	for i in VenueAccounts.BOROUGHS.size():
		var bid: String = VenueAccounts.BOROUGHS[i]
		bopt.add_item(bid.capitalize(), i)
		if bid == _acct_borough_sel:
			bopt.select(i)
	bopt.item_selected.connect(func(i: int):
		_acct_borough_sel = VenueAccounts.BOROUGHS[i]
		_refresh_accounts_tab()
	)
	brow.add_child(bopt)
	page.add_child(HSeparator.new())

	for v in va.venues_in(_acct_borough_sel):
		_build_account_row(page, va, v, beers)


## Heights 2.0: the route's 📱 messages (newest first — why each new account opened)
## and "Who's next": every account still locked, with how close you are.
func _build_nh_messages_and_prospects(page: VBoxContainer, dr) -> void:
	var msgs: Array = dr.nh_messages
	if not msgs.is_empty():
		var mh := Label.new()
		var unread: int = dr.nh_unread()
		mh.text = "📱 Messages" + (" (%d new)" % unread if unread > 0 else "")
		mh.add_theme_font_size_override("font_size", 13)
		mh.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45) if unread > 0 else Color(0.8, 0.8, 0.85))
		page.add_child(mh)
		for i in range(msgs.size() - 1, maxi(-1, msgs.size() - 6), -1):
			var m: Dictionary = msgs[i]
			var ml := Label.new()
			ml.text = "   " + ("● " if not bool(m.get("read", false)) else "") + str(m["text"])
			ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ml.add_theme_font_size_override("font_size", 11)
			ml.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7) if not bool(m.get("read", false)) else Color(0.72, 0.72, 0.75))
			page.add_child(ml)
		dr.nh_mark_read()          # shown here = read
	var pros: Array = dr.nh_prospects()
	if pros.is_empty():
		return
	var ph := Label.new()
	ph.text = "Who's next — accounts you can win (brewery rep %d · brand score ★%.1f):" % [int(dr.nh_rep()), float(dr.nh_brand_score()[0])]
	ph.add_theme_font_size_override("font_size", 12)
	ph.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	page.add_child(ph)
	for p in pros:
		var a: Dictionary = dr.NH_ACCOUNTS[p["name"]]
		var parts: Array = []
		for r in p["reqs"]:
			parts.append(("✔ " if bool(r["ok"]) else "") + str(r["text"]))
		var pl := Label.new()
		pl.text = "   🔒 %s — wants %s, %s · needs %s" % [p["name"], DeliveryRoutes.nh_pkg_text(a), DeliveryRoutes.nh_days_text(p["name"]), ", ".join(parts)]
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pl.add_theme_font_size_override("font_size", 11)
		pl.add_theme_color_override("font_color", Color(0.68, 0.68, 0.72))
		page.add_child(pl)
## The delivery manifest (DeliveryRoutes): Tuesday + Thursday runs, Friday overflow.
## Load the truck here (beer leaves brewery stock), then drive it (van outside →
## Deliveries) or run it without driving.
func _build_deliveries_panel(page: VBoxContainer, dr) -> void:
	page.add_child(HSeparator.new())
	var h := Label.new()
	h.text = "🚚  Deliveries — daily routes (The Heights Mon–Sat, Maple Meadows Tue & Fri) + account runs Tue & Thu"
	h.add_theme_font_size_override("font_size", 16)
	h.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	page.add_child(h)
	if dr.has_method("ensure_nh_today"):
		dr.ensure_nh_today()
	var today: int = dr._today()
	var drivable: Array = dr.drivable_names("the_heights")
	var sched := Label.new()
	var srows: Array = []
	for wd in 6:
		srows.append("%s: %s" % [DeliveryRoutes.DAY_NAMES[wd].substr(0, 3), (", ".join(dr.nh_names_on(wd)) if not dr.nh_names_on(wd).is_empty() else "—")])
	sched.text = "Daily standing orders (%d accounts — best customers twice a week · %d Heights and %d Maple Meadows deliveries made):\n   " % [dr.NH_ACCOUNTS.keys().filter(func(n): return dr.nh_is_open(n)).size(), dr.nh_total_delivered(), dr.nh_total_delivered("mm")] + "\n   ".join(srows)
	sched.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sched.add_theme_font_size_override("font_size", 11)
	sched.add_theme_color_override("font_color", Color(0.7, 0.78, 0.9))
	page.add_child(sched)
	_build_nh_messages_and_prospects(page, dr)
	var any := false
	for d in [today, today + 1, today + 2, today + 3]:
		var day_stops: Array = dr.stops.filter(func(s): return int(s["day"]) == d % 7 and s["status"] != "missed")
		if day_stops.is_empty():
			continue
		any = true
		var dl := Label.new()
		dl.text = ("Today — " if d == today else "") + DeliveryRoutes.DAY_NAMES[d % 7]
		dl.add_theme_font_size_override("font_size", 14)
		page.add_child(dl)
		for s in day_stops:
			var sl := Label.new()
			var items: Array = []
			if int(s["cases"]) > 0:
				items.append("%d cases" % int(s["cases"]))
			if float(s["bbl"]) > 0.0:
				items.append("%.1f bbl kegs" % float(s["bbl"]))
			var status: String = {"pending": "to load", "loaded": "on the truck", "delivered": "delivered",
				"missed": "missed"}.get(str(s["status"]), str(s["status"]))
			if s["status"] == "delivered" and bool(s.get("late", false)):
				status += " (late)"
			sl.text = "   %s %s — %s of %s · window %s · %s%s" % [
				"✔" if s["status"] == "delivered" else "•", s["name"], " + ".join(items), s["beer"],
				dr.window_text(str(s["type"])), status,
				("  🗺 drive: %s" % DeliveryRoutes.DAILY_MAPS[s["map"]]["name"] if DeliveryRoutes.is_nh(s) else "  🗺 drivable") if (DeliveryRoutes.is_nh(s) or drivable.has(s["name"])) and s["status"] != "delivered" else ""]
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sl.add_theme_font_size_override("font_size", 12)
			sl.add_theme_color_override("font_color", Color(0.55, 0.9, 0.6) if s["status"] == "delivered" else Color(0.85, 0.85, 0.9))
			page.add_child(sl)
	if not any:
		var none := Label.new()
		none.text = "   No deliveries scheduled. Monday night posts Tuesday's run; Wednesday night posts Thursday's."
		none.add_theme_font_size_override("font_size", 12)
		none.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
		page.add_child(none)
	var tl := Label.new()
	tl.text = "Truck: " + dr.truck_summary()
	tl.add_theme_font_size_override("font_size", 12)
	page.add_child(tl)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var msg := Label.new()
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.add_theme_font_size_override("font_size", 12)
	msg.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	var open: Array = dr.open_stops_today()
	var pending: Array = open.filter(func(s): return s["status"] == "pending")
	var load_btn := Button.new()
	load_btn.text = "Load the truck (%d stop%s)" % [pending.size(), "" if pending.size() == 1 else "s"]
	load_btn.disabled = pending.is_empty()
	load_btn.tooltip_text = "Today's kegs and cases leave the brewery and ride in the truck."
	load_btn.pressed.connect(func():
		msg.text = dr.load_truck()
		_refresh_accounts_tab()
	)
	row.add_child(load_btn)
	var run_btn := Button.new()
	run_btn.text = "Run today's route without driving (~%.1f h)" % (open.size() * DeliveryRoutes.STOP_MINUTES / 60.0)
	run_btn.disabled = open.is_empty()
	run_btn.tooltip_text = "Loads anything not loaded yet, then drops off every stop — costs game time per stop."
	run_btn.pressed.connect(func():
		var r: Dictionary = dr.run_route_without_driving()
		msg.text = "Delivered %d stop(s) for $%.0f. %s" % [int(r["stops"]), float(r["money"]), str(r.get("load", ""))]
		_refresh_accounts_tab()
	)
	row.add_child(run_btn)
	# TEST: deliveries normally only run Tue/Thu (Fri overflow) — this makes today a delivery day
	var test_btn := Button.new()
	test_btn.text = "🧪 Test: delivery run today"
	test_btn.tooltip_text = "Debug: posts a manifest for TODAY (any weekday), opens a few Heights test accounts if you have none,
loads the truck and tops it up with test beer — then drive it from the loading dock (Deliveries · The Heights)."
	test_btn.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4))
	test_btn.pressed.connect(func():
		_delivery_note = dr.post_test_manifest()
		_refresh_accounts_tab()
	)
	row.add_child(test_btn)
	page.add_child(msg)
	if _delivery_note != "":
		msg.text = _delivery_note
		_delivery_note = ""
	var hint := Label.new()
	hint.text = "Or drive it: load the truck, then get in the car at the loading dock → \"🚚 The Heights 2.0 · daily deliveries\" — follow the arrow, pull up and stop in each gold beacon. (Account runs: van → \"🚚 Deliveries · The Heights\".)"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(hint)
	for line in dr.log_lines.slice(maxi(0, dr.log_lines.size() - 6)):
		var ll := Label.new()
		ll.text = "   " + str(line)
		ll.add_theme_font_size_override("font_size", 11)
		ll.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
		page.add_child(ll)
	page.add_child(HSeparator.new())


func _build_account_row(page: VBoxContainer, va, v: Dictionary, beers: Array) -> void:
	var t: Dictionary = VenueAccounts.TYPES[v["type"]]
	var pat: Dictionary = VenueAccounts.PATIENCE[v["patience"]]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	page.add_child(box)

	var head := Label.new()
	var slot: String = (" · %s only" % StyleSimilarity.FAMILY_DISPLAY.get(v["style_slot"], v["style_slot"])) if str(v["style_slot"]) != "" else ""
	head.text = "%s — %s · wants: %s · %s%s · relationship %d%s" % [v["name"], t["label"],
		VenueAccounts.ASK_LABEL[v["ask"]], pat["label"], slot, int(v["relationship"]),
		"  ★ friendly — straight to draft" if va.is_friendly(v) and v["status"] == "prospect" else ""]
	head.add_theme_font_size_override("font_size", 14)
	box.add_child(head)

	var status_txt := ""
	match str(v["status"]):
		"prospect": status_txt = "Not an account yet"
		"trial": status_txt = "Case trial — week %d" % int(v["weeks"])
		"listed": status_txt = "On the shelf"
		"on_tap": status_txt = "On draft — %d tap line(s)" % int(v["lines"])
		"cooldown": status_txt = "Dropped you — won't meet for %d more week(s)" % maxi(0, int(v["cooldown_until"]) - int(va.weeks_closed))
	if int(v["strikes"]) > 0:
		status_txt += "  ·  ⚠ %d strike(s)" % int(v["strikes"])
	var last: Dictionary = v.get("last", {})
	if not last.is_empty():
		status_txt += "  ·  last week: %s, %d cases + %.1f bbl, $%d (selling at %d%% pace)%s" % [
			v["beer"], int(last.get("cases", 0)), float(last.get("kegs_bbl", 0.0)),
			int(float(last.get("money", 0.0))), int(float(last.get("pace", 0.0)) * 100.0),
			" — ran short!" if bool(last.get("short", false)) else ""]
	var st := Label.new()
	st.text = status_txt
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.add_theme_font_size_override("font_size", 12)
	st.add_theme_color_override("font_color", Color(1.0, 0.75, 0.4) if int(v["strikes"]) > 0 else Color(0.7, 0.85, 0.75))
	box.add_child(st)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var bopt := OptionButton.new()
	bopt.custom_minimum_size = Vector2(220, 0)
	for i in beers.size():
		bopt.add_item(str(beers[i]), i)
		if str(beers[i]) == str(v["beer"]):
			bopt.select(i)
	row.add_child(bopt)
	var id: String = v["id"]
	if va.is_active(v):
		bopt.item_selected.connect(func(i: int):
			va.set_beer(id, str(beers[i]))
			_refresh_accounts_tab()
		)
		var disc := CheckBox.new()
		disc.text = "Drop the price 10%"
		disc.button_pressed = bool(v["discount"])
		disc.tooltip_text = "Sells ~15% faster here, earns 10% less."
		disc.toggled.connect(func(on: bool): va.set_discount(id, on))
		row.add_child(disc)
		var drop := Button.new()
		drop.text = "Drop account"
		drop.pressed.connect(func():
			va.drop(id)
			_refresh_accounts_tab()
		)
		row.add_child(drop)
	else:
		var why: String = va.pitch_block_reason(v)
		var pitch := Button.new()
		pitch.text = "Pitch ($%d slotting fee)" % int(VenueAccounts.GROCERY_SLOTTING_FEE) if v["type"] == "chain_grocery" else "Pitch"
		pitch.disabled = why != "" or beers.is_empty()
		pitch.tooltip_text = why
		var msg := Label.new()
		msg.add_theme_font_size_override("font_size", 12)
		msg.add_theme_color_override("font_color", Color(1.0, 0.6, 0.45))
		if why != "":
			msg.text = why
		pitch.pressed.connect(func():
			var pick: String = str(beers[bopt.selected]) if bopt.selected >= 0 and not beers.is_empty() else ""
			var err: String = va.pitch(id, pick)
			if err != "":
				msg.text = err
			else:
				_refresh_accounts_tab()
		)
		row.add_child(pitch)
		row.add_child(msg)
	box.add_child(HSeparator.new())


func _refresh_accounts_tab() -> void:
	var old := tabs.get_node_or_null("Accounts")
	var idx: int = old.get_index() if old else tabs.get_child_count()
	var was_current: bool = old != null and tabs.current_tab == idx
	if old:
		tabs.remove_child(old)
		old.queue_free()
	_build_accounts_tab()
	var page := tabs.get_node("Accounts")
	tabs.move_child(page, idx)
	if was_current:
		tabs.current_tab = idx

# --- Tab: Beer Line Up (SKU slots — which beers you can can / bottle) -------------------
# SkuLineup: slot 1 = flagship (or your main beer until one is earned), the rest
# free. Swapping a beer out retires it from packaging + stores; its leftover
# cans / bottles go to the taproom & to-go only, or get dumped.
var _lineup_disposal: String = "taproom"
var _lineup_note: String = ""
const LINEUP_TAB := "Beer Line Up"

func _build_lineup_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = LINEUP_TAB
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 6)
	scroll.add_child(page)
	var title := Label.new()
	title.text = "Beer Line Up — the beers you can & bottle"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)
	var sku = get_node_or_null("/root/SkuLineup")
	if sku == null:
		return
	var sub := Label.new()
	sub.text = "Kegs: any beer, anywhere. Cans & bottles: only the beers in these slots — and only they go to shops in cases.\nSeason now: %s.  Shops want: market %d · bottle shop %d · chain grocery %d beers in your line up (more beers = bigger case orders)." % [
		str(sku.season_now()).capitalize(), sku.min_lineup("market"), sku.min_lineup("bottle_shop"), sku.min_lineup("chain_grocery")]
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	page.add_child(sub)

	# score + how to earn the next slot
	var st := Label.new()
	var score_txt: String = "no packaged sales scored yet" if float(sku.last_score) < 0.0 else "last week %d/100" % int(round(float(sku.last_score)))
	var nxt: String = "max slots reached" if int(sku.slot_count) >= sku.MAX_SLOTS else \
		"next slot: %d good weeks in a row (score %d+) and reputation %d — %d of %d so far" % [
			sku.GOOD_WEEKS_TO_EARN, int(sku.GOOD_SCORE), int(sku.next_slot_rep()), int(sku.good_streak), sku.GOOD_WEEKS_TO_EARN]
	st.text = "Slots %d of %d max  ·  Line up score: %s  ·  %s" % [int(sku.slot_count), sku.MAX_SLOTS, score_txt, nxt]
	if int(sku.bad_streak) >= sku.BAD_WEEKS_TO_WARN:
		st.text += "\n⚠ %d rough week(s) — at %d you lose a slot. Keep shops stocked and your stock fresh." % [int(sku.bad_streak), sku.BAD_WEEKS_TO_LOSE]
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.add_theme_font_size_override("font_size", 13)
	st.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	page.add_child(st)
	var how := Label.new()
	how.text = "Score = orders filled without running out (50%) · fresh stock, nothing stale or dumped (30%) · reputation (20%)."
	how.add_theme_font_size_override("font_size", 11)
	how.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	page.add_child(how)

	# what happens to the old beer's cans/bottles when you swap
	var drow := HBoxContainer.new()
	page.add_child(drow)
	var dl := Label.new()
	dl.text = "When a beer leaves the line up, its leftover cans & bottles:"
	dl.add_theme_font_size_override("font_size", 12)
	drow.add_child(dl)
	var dopt := OptionButton.new()
	dopt.add_item("go to the taproom & to-go only", 0)
	dopt.add_item("get dumped", 1)
	dopt.select(1 if _lineup_disposal == "dump" else 0)
	dopt.item_selected.connect(func(i: int): _lineup_disposal = "dump" if i == 1 else "taproom")
	drow.add_child(dopt)

	var recipes := {}
	var beers: Array = []
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib:
		for r in lib.get_all_recipes():
			recipes[str(r.get("name", ""))] = r
			beers.append(str(r.get("name", "")))
	var va = get_node_or_null("/root/VenueAccounts")
	var stock: Dictionary = va.stock_by_beer() if va else {}
	var earned: String = sku.earned_flagship()
	for i in int(sku.slot_count):
		var beer: String = str(sku.slots[i])
		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.13, 0.12, 0.11) if i > 0 else Color(0.17, 0.14, 0.09)
		cs.set_corner_radius_all(8)
		cs.set_content_margin_all(10)
		cs.border_color = Color(0.85, 0.65, 0.25, 0.7) if i == 0 else Color(0.3, 0.3, 0.33)
		cs.set_border_width_all(1)
		card.add_theme_stylebox_override("panel", cs)
		page.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		card.add_child(row)
		row.add_child(_lineup_label_art(beer, recipes.get(beer, {})))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		var tag: String = sku.tag(i)
		var head := Label.new()
		head.add_theme_font_size_override("font_size", 16)
		head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4) if i == 0 else Color(0.95, 0.95, 1.0))
		info.add_child(head)
		if beer == "":
			head.text = "%d.  (empty slot)" % (i + 1)
			_lineup_line(info, "The next beer you can or bottle goes here — or pick one.", Color(0.65, 0.65, 0.7))
		else:
			var style: String = sku.style_of(beer)
			var season: String = sku.style_season(style)
			head.text = "%d.  %s   [%s]" % [i + 1, beer, tag]
			_lineup_line(info, "%s%s · %d wk in the line up" % [style if style != "" else "?",
				("  ·  %s seasonal, x%.2f now" % [season, sku.season_mult(style)]) if season != "" else "", sku.weeks_in(beer)],
				Color(0.75, 0.78, 0.85))
			for ln in _lineup_stats(beer, stock):
				_lineup_line(info, str(ln[0]), ln[1])
		# swap controls
		var ctl := VBoxContainer.new()
		ctl.add_theme_constant_override("separation", 4)
		row.add_child(ctl)
		if i == 0 and earned != "":
			var fl := Label.new()
			fl.text = "🏅 earned flagship\n— locked"
			fl.add_theme_font_size_override("font_size", 12)
			ctl.add_child(fl)
			continue
		var pick := OptionButton.new()
		pick.add_item("— pick a beer —", 0)
		for b in beers:
			if b == beer or sku.is_sku(b):
				continue
			pick.add_item(b, pick.item_count)
		ctl.add_child(pick)
		var btn := Button.new()
		var wait: int = sku.swap_wait(i)
		btn.text = ("Set main beer" if i == 0 else "Add") if beer == "" else ("Swap in" if wait == 0 else "Swap in %d day(s)" % wait)
		btn.disabled = wait > 0 or pick.item_count <= 1
		btn.tooltip_text = "Once per slot per week. The beer swapped out can't be canned, bottled or sold to shops any more."
		btn.pressed.connect(func():
			if pick.selected <= 0:
				return
			var nb: String = pick.get_item_text(pick.selected)
			var err: String = sku.set_main_beer(nb, _lineup_disposal) if i == 0 else sku.swap(i, nb, _lineup_disposal)
			_lineup_note = err if err != "" else ("%s is in slot %d.%s" % [nb, i + 1,
				("  %s left the line up (%s)." % [beer, "dumped" if _lineup_disposal == "dump" else "taproom & to-go only"]) if beer != "" else ""])
			_refresh_lineup_tab()
		)
		ctl.add_child(btn)

	# house beers: the day-1 stock (not your recipes — they use no slot; user 12-17)
	var house: Array = sku.get("house_beers") if sku.get("house_beers") != null else []
	if not house.is_empty():
		page.add_child(HSeparator.new())
		var hh := Label.new()
		hh.text = "House beers — the brewery's day-1 stock. Not your recipes: they don't use a slot, and leave the shelves once sold out."
		hh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hh.add_theme_font_size_override("font_size", 13)
		hh.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
		page.add_child(hh)
		for b in house:
			var hl := Label.new()
			hl.text = "   %s — %d cases left" % [b, int(stock.get(b, {}).get("cases", 0))]
			hl.add_theme_font_size_override("font_size", 12)
			page.add_child(hl)

	# retired beers: leftovers you still hold
	var left: Array = []
	for b in sku.retired:
		if int(stock.get(b, {}).get("cases", 0)) > 0:
			left.append(b)
	if not left.is_empty():
		page.add_child(HSeparator.new())
		var rh := Label.new()
		rh.text = "Out of the line up — leftovers sell at the taproom & to-go only"
		rh.add_theme_font_size_override("font_size", 14)
		page.add_child(rh)
		for b in left:
			var rr := HBoxContainer.new()
			page.add_child(rr)
			var rl := Label.new()
			rl.text = "   %s — %d cases" % [b, int(stock[b]["cases"])]
			rl.custom_minimum_size = Vector2(320, 0)
			rr.add_child(rl)
			var db := Button.new()
			db.text = "Dump them"
			db.pressed.connect(func():
				_lineup_note = "Dumped %d cases of %s." % [sku.dump(b), b]
				_refresh_lineup_tab()
			)
			rr.add_child(db)
	if _lineup_note != "":
		var nl := Label.new()
		nl.text = _lineup_note
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
		page.add_child(nl)
		_lineup_note = ""

func _lineup_line(box: Control, text: String, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", col)
	box.add_child(l)

static func _stars_txt(r: Array) -> String:
	return "—" if int(r[1]) == 0 else "★%.1f (%d)" % [float(r[0]), int(r[1])]

## Inventory, ratings, awards and sales lines for one beer: [[text, colour], ...]
func _lineup_stats(beer: String, stock: Dictionary) -> Array:
	var out: Array = []
	var s: Dictionary = stock.get(beer, {})
	var inv_txt: String = "📦 In the brewery: %d cases · %.1f bbl in kegs" % [int(s.get("cases", 0)), float(s.get("kegs_bbl", 0.0))]
	var drt = get_node_or_null("/root/DeliveryRoutes")
	if drt:
		var t: Dictionary = drt.truck.get(beer, {})
		if int(t.get("cases", 0)) > 0 or float(t.get("bbl", 0.0)) > 0.01:
			inv_txt += "   ·   🚚 on the truck: %d cases · %.1f bbl" % [int(t.get("cases", 0)), float(t.get("bbl", 0.0))]
	out.append([inv_txt, Color(0.85, 0.85, 0.9)])
	var bs = get_node_or_null("/root/BeerStats")
	if bs == null:
		return out
	out.append(["⭐ Taproom %s  ·  Online (BeerApp) %s" % [_stars_txt(bs.taproom_rating(beer)), _stars_txt(bs.online_rating(beer))],
		Color(1.0, 0.85, 0.45)])
	var aw: Array = bs.awards(beer)
	if not aw.is_empty():
		var parts: Array = []
		for a in aw.slice(maxi(0, aw.size() - 4)):
			var medal: String = str(a.get("medal", ""))
			parts.append("%s %s Yr %d%s" % [{"Gold": "🥇", "Silver": "🥈", "Bronze": "🥉", "Won": "🏆"}.get(medal, "•"),
				str(a.get("event", "")), int(a.get("year", 1)),
				(" (%d)" % int(a.get("score", 0))) if float(a.get("score", -1.0)) >= 0.0 else ""])
		out.append(["🏆 " + "  ·  ".join(parts), Color(0.95, 0.75, 0.4)])
	else:
		out.append(["🏆 No FEST or CUP results yet", Color(0.55, 0.55, 0.6)])
	var bpw: float = bs.bbl_per_week(beer)
	var sku = get_node_or_null("/root/SkuLineup")
	var pace: float = sku.beer_pace(beer) if sku else -1.0
	var place: Array = bs.best_place(beer)
	var boro: Array = bs.best_borough(beer)
	var sd = get_node_or_null("/root/SalesDemand")
	var boro_name: String = ""
	if str(boro[0]) != "":
		boro_name = sd.borough_display(str(boro[0])) if sd and sd.has_method("borough_display") else str(boro[0]).capitalize()
	if bs.lifetime_bbl(beer) <= 0.0:
		out.append(["📈 Not sold yet", Color(0.55, 0.55, 0.6)])
	else:
		out.append(["📈 Selling %.2f bbl/week (last %d wk)%s  ·  Best store: %s (%.1f bbl)  ·  Best borough: %s" % [
			bpw, bs.SPEED_WEEKS, ("  ·  shops' pace x%.2f" % pace) if pace >= 0.0 else "",
			str(place[0]), float(place[1]), boro_name], Color(0.55, 0.9, 0.6)])
	return out

## The beer's can label (its livery design, rasterized once and cached), else a colour swatch.
static var _label_cache: Dictionary = {}

func _lineup_label_art(beer: String, recipe: Dictionary) -> Control:
	var holder := PanelContainer.new()
	holder.custom_minimum_size = Vector2(96, 124)
	var col := Color(0.25, 0.25, 0.28)
	var hex: String = str(recipe.get("label_color", ""))
	if Color.html_is_valid(hex):
		col = Color.html(hex)
	var hs := StyleBoxFlat.new()
	hs.bg_color = col if beer != "" else Color(0.18, 0.18, 0.2)
	hs.set_corner_radius_all(10)
	hs.border_color = Color(0.9, 0.9, 0.95, 0.5)
	hs.set_border_width_all(2)
	holder.add_theme_stylebox_override("panel", hs)
	var name_l := Label.new()
	name_l.text = beer if beer != "" else "—"
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.add_theme_font_size_override("font_size", 13)
	name_l.add_theme_color_override("font_color", Color.BLACK if col.get_luminance() > 0.6 else Color.WHITE)
	holder.add_child(name_l)
	var design = recipe.get("livery", {})
	if beer != "" and design is Dictionary and not (design as Dictionary).is_empty():
		var tr := TextureRect.new()
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		holder.add_child(tr)
		if _label_cache.has(beer):
			tr.texture = _label_cache[beer]
			name_l.visible = false
		else:
			_fill_label_art.call_deferred(beer, design, tr, name_l)
	return holder

func _fill_label_art(beer: String, design: Dictionary, tr: TextureRect, name_l: Label) -> void:
	var LLL = load("res://scripts/ui/livery/livery_logo_library.gd")
	if LLL == null:
		return
	var tex = await LLL.rasterize(design)
	if tex == null:
		return
	_label_cache[beer] = tex
	if is_instance_valid(tr):
		tr.texture = tex
	if is_instance_valid(name_l):
		name_l.visible = false

func _refresh_lineup_tab() -> void:
	var old := tabs.get_node_or_null(LINEUP_TAB)
	var idx: int = old.get_index() if old else tabs.get_child_count()
	var was_current: bool = old != null and tabs.current_tab == idx
	if old:
		tabs.remove_child(old)
		old.queue_free()
	_build_lineup_tab()
	var page := tabs.get_node(LINEUP_TAB)
	tabs.move_child(page, idx)
	if was_current:
		tabs.current_tab = idx

# --- Tab: Auctions -------------------------------------------------------------
# Thin launcher for the code-built Auctions screen. Same pattern as Marketing
# / Books. BusinessPurchasing's REGIONS branch is what widens this tab's pool
# over time — see auctions_state.gd.
func _build_auctions_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Auctions"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Auctions"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(sub)

	var auctions = get_node_or_null("/root/AuctionsState")
	if auctions == null:
		sub.text = "(Auctions not loaded)"
		return

	var count: int = auctions.listings.size()
	sub.text = "%d listing%s up right now." % [count, "" if count == 1 else "s"]

	var pending_count: int = auctions.get_pending_deliveries().size()
	if pending_count > 0:
		var note := Label.new()
		note.text = "%d on the way" % pending_count
		note.add_theme_color_override("font_color", Color(0.45, 0.85, 0.5))
		page.add_child(note)

	var open_btn := Button.new()
	open_btn.text = "Open Auctions"
	open_btn.custom_minimum_size = Vector2(240, 44)
	open_btn.pressed.connect(_open_auctions_screen)
	page.add_child(open_btn)


func _open_auctions_screen() -> void:
	var page = auctions_script.new()
	self.visible = false
	page.closed.connect(func():
		if is_instance_valid(self):
			self.visible = true
			_refresh_auctions_tab()
	)
	get_tree().current_scene.add_child(page)


func _refresh_auctions_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Auctions":
			child.queue_free()
	_build_auctions_tab()


# --- Tab 1: Brewer's Notebook -----------------------------------------------
func _build_learning_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Notebook"
	page.add_theme_constant_override("separation", 6)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Brewer's Notebook"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var subtitle := Label.new()
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(subtitle)

	var notebook = get_node_or_null("/root/BrewersNotebook")
	if notebook == null:
		subtitle.text = "(Brewer's Notebook not loaded)"
		return

	var by_category: Dictionary = notebook.get_unlocked_by_category()
	if by_category.is_empty():
		subtitle.text = "No entries yet — keep brewing to discover new topics!"
		return

	var unread: int = notebook.unread_count()
	subtitle.text = "%d entries unlocked" % _count_unlocked(notebook)
	if unread > 0:
		subtitle.text += " (%d new)" % unread

	# Scrollable list of entries grouped by category
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var entries_vbox := VBoxContainer.new()
	entries_vbox.add_theme_constant_override("separation", 8)
	entries_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(entries_vbox)

	for category_name in by_category:
		# Category header
		var cat_label := Label.new()
		cat_label.text = "— %s —" % category_name
		cat_label.add_theme_font_size_override("font_size", 15)
		cat_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
		cat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		entries_vbox.add_child(cat_label)

		for entry in by_category[category_name]:
			var entry_btn := Button.new()
			var badge: String = " (NEW)" if not entry.is_read else ""
			entry_btn.text = entry.title + badge
			entry_btn.custom_minimum_size = Vector2(0, 34)
			entry_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var entry_key: String = entry.key
			entry_btn.pressed.connect(func():
				_open_notebook_entry(entry_key)
			)
			entries_vbox.add_child(entry_btn)


func _count_unlocked(notebook) -> int:
	var count: int = 0
	for key in notebook.entries:
		if notebook.entries[key].is_unlocked:
			count += 1
	return count


func _open_notebook_entry(entry_key: String) -> void:
	var notebook = get_node_or_null("/root/BrewersNotebook")
	if notebook == null:
		return
	var entry = notebook.get_entry(entry_key)
	if entry == null:
		return

	notebook.mark_read(entry_key)

	var layer := CanvasLayer.new()
	layer.name = "NotebookEntry"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.04, 0.06, 0.9)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 400)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -260; panel.offset_right = 260
	panel.offset_top = -200; panel.offset_bottom = 200
	layer.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	var entry_title := Label.new()
	entry_title.text = entry.title
	entry_title.add_theme_font_size_override("font_size", 18)
	entry_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(entry_title)

	var cat := Label.new()
	cat.text = entry.category
	cat.add_theme_font_size_override("font_size", 12)
	cat.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	cat.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(cat)

	vbox.add_child(HSeparator.new())

	var body := Label.new()
	body.text = entry.body
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 14)
	body.add_theme_color_override("font_color", Color(0.9, 0.88, 0.82))
	vbox.add_child(body)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 34)
	close_btn.pressed.connect(func():
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2: ms2.pop()
		layer.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(layer)


# --- Tab 2: Recipes ---------------------------------------------------------
func _build_recipes_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Recipes"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Your Recipes"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	recipe_list = ItemList.new()
	recipe_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(recipe_list)

	var btn_row := HBoxContainer.new()
	page.add_child(btn_row)

	var view_btn := Button.new()
	view_btn.text = "View / Re-Open"
	view_btn.pressed.connect(_on_reopen_recipe)
	btn_row.add_child(view_btn)

	var label_btn := Button.new()
	label_btn.text = "Edit Label"
	label_btn.tooltip_text = "Change the selected beer's label, or add an award it won"
	label_btn.pressed.connect(_on_edit_recipe_label)
	btn_row.add_child(label_btn)

	var del_btn := Button.new()
	del_btn.text = "Delete"
	del_btn.pressed.connect(_on_delete_recipe)
	btn_row.add_child(del_btn)

	house_label_row = HFlowContainer.new()
	page.add_child(house_label_row)

## House beers aren't in the recipe book, but one that wins an award can wear it too.
func _refresh_house_labels(lib: Node) -> void:
	if house_label_row == null:
		return
	for c in house_label_row.get_children():
		c.queue_free()
	for r in lib.house_recipes:
		var nm := str(r.get("name", ""))
		if AwardArt.won(nm).is_empty():
			continue
		var b := Button.new()
		b.text = "🏆 Edit Label: " + nm
		b.pressed.connect(_open_recipe_label.bind(r))
		house_label_row.add_child(b)

func _on_edit_recipe_label() -> void:
	var sel = recipe_list.get_selected_items()
	if sel.is_empty(): return
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null: return
	_open_recipe_label(lib.get_recipe(sel[0]))

## Reopen a saved beer's label (it used to open only when the recipe was first saved).
func _open_recipe_label(recipe: Dictionary) -> void:
	var host := get_tree().current_scene
	if recipe.is_empty() or host == null:
		return
	var seed_design: Dictionary = (recipe.get("livery", {}) as Dictionary).duplicate(true)
	if seed_design.is_empty():
		seed_design = { "base_color": str(recipe.get("label_color", "d4a832ff")) }
	var srm_txt := str(recipe.get("est_srm", "")).strip_edges()
	if srm_txt.is_valid_float():
		seed_design["beer_srm"] = srm_txt.to_float()
	var editor: CanvasLayer = load("res://scripts/ui/livery/livery_editor.gd").new()
	editor.setup(1, seed_design, str(recipe.get("name", "")))   # 1 = Mode.LABEL
	editor.design_saved.connect(func(d: Dictionary):
		recipe["livery"] = d
		_save_brand()
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_signal("wall_decor_changed"):
			gm.wall_decor_changed.emit()      # its posters are reprinted
		if is_instance_valid(self):
			self.visible = true)
	editor.canceled.connect(func():
		if is_instance_valid(self):
			self.visible = true)
	self.visible = false
	host.add_child(editor)

func _refresh_recipes() -> void:
	if recipe_list == null: return
	recipe_list.clear()
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null: return
	_refresh_house_labels(lib)
	for r in lib.recipes:
		var line = "%s — %s | ABV %s | SRM %s" % [
			r.get("name", "Unnamed"),
			r.get("style", "?"),
			r.get("est_abv", "?"),
			r.get("est_srm", "?"),
		]
		var said: int = get_node("/root/FestDay").notes_on(str(r.get("name", ""))).size()
		if said > 0:
			line += "   💬 %d FEST notes: open it to see them" % said
		recipe_list.add_item(line)

func _on_reopen_recipe() -> void:
	var sel = recipe_list.get_selected_items()
	if sel.is_empty(): return
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null: return
	var r: Dictionary = lib.get_recipe(sel[0])
	_open_recipe_creation(r)

func _on_delete_recipe() -> void:
	var sel = recipe_list.get_selected_items()
	if sel.is_empty(): return
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib: lib.remove_recipe(sel[0])


# --- Tab 3: Create New Recipe -----------------------------------------------
func _build_create_recipe_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Create New Recipe"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Create a New Recipe"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var desc := Label.new()
	desc.text = "\nOpens the same Recipe Creation page available at the brewhouse.\nYou can design any style, any malt bill, any hop schedule.\n"
	page.add_child(desc)

	var launch_btn := Button.new()
	launch_btn.text = "▶  Open Recipe Creation"
	launch_btn.custom_minimum_size = Vector2(240, 44)
	launch_btn.pressed.connect(_open_recipe_creation)
	page.add_child(launch_btn)

func _open_recipe_creation(recipe_data: Dictionary = {}) -> void:
	var page = recipe_scene.instantiate()
	if recipe_data.is_empty():
		# New recipe — default to the 5 BBL starter brewhouse
		page.set_brewhouse(5, "2-roller")
	else:
		# Editing a saved recipe — load its data (skips the mode picker)
		page.load_recipe(recipe_data)
	# Hide the computer menu while the recipe page is up so the player can
	# see it (CanvasLayers use numeric layers; the computer sits on top of
	# everything else and would otherwise cover the recipe page).
	self.visible = false
	_recipe_page_saved = false
	page.recipe_saved.connect(func(_r): _recipe_page_saved = true)
	page.closed.connect(func():
		if not is_instance_valid(self):
			return
		if _recipe_page_saved:
			# A save closes the computer entirely rather than returning to it.
			_on_close_pressed()
		else:
			self.visible = true
	)
	get_tree().current_scene.add_child(page)


# --- Tab 3b: Weigh Out Malt ------------------------------------------------
func _build_weigh_malt_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Weigh Out Malt"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Weigh Out Malt"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var desc := Label.new()
	desc.text = "\nSelect a saved recipe below to see its grain bill, then hit Start Weighing.\nBase malt comes in 50 lb bags. Specialty malt gets weighed into a 30 lb bucket.\n"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(desc)

	# Requirements check
	var fi = get_node_or_null("/root/FloorInventory")
	var has_scale = fi != null and fi.placed("grain_scale") > 0
	var has_staging = fi != null and fi.placed("malt_staging_area") > 0
	var has_silo = fi != null and fi.total("malt_silo") > 0
	_weigh_has_silo = has_silo

	var status_label := Label.new()
	var status_parts: Array = []
	status_parts.append("[Scale] %s" % ("Placed" if has_scale else "NOT PLACED — need Grain Scale on floor"))
	status_parts.append("[Staging Area] %s" % ("Placed" if has_staging else ("Silo installed" if has_silo else "NOT PLACED — need Malt Staging Area")))
	if has_silo:
		status_parts.append("[Malt Silo] Installed — base malt auto-dispenses!")
	status_label.text = "\n".join(status_parts)
	status_label.add_theme_color_override("font_color",
		Color(0.5, 1.0, 0.5) if has_scale else Color(1.0, 0.6, 0.4))
	page.add_child(status_label)

	# ── Left/right split: recipe list on left, grain bill detail on right ──
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 16)
	page.add_child(split)

	# Left side — recipe list
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(360, 0)
	split.add_child(left)

	var recipe_label := Label.new()
	recipe_label.text = "Your Recipes:"
	recipe_label.add_theme_font_size_override("font_size", 16)
	left.add_child(recipe_label)

	weigh_recipe_list = ItemList.new()
	weigh_recipe_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	weigh_recipe_list.item_selected.connect(_on_weigh_recipe_selected)
	left.add_child(weigh_recipe_list)

	# Right side — grain bill detail for the selected recipe
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)

	var detail_title := Label.new()
	detail_title.text = "Grain Bill:"
	detail_title.add_theme_font_size_override("font_size", 16)
	right.add_child(detail_title)

	weigh_detail_label = Label.new()
	weigh_detail_label.text = "(select a recipe to see its grain bill)"
	weigh_detail_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	weigh_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	weigh_detail_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	weigh_detail_label.custom_minimum_size = Vector2(300, 0)
	right.add_child(weigh_detail_label)

	# ── Start button ──
	weigh_launch_btn = Button.new()
	weigh_launch_btn.text = "Start Weighing"
	weigh_launch_btn.custom_minimum_size = Vector2(220, 48)
	weigh_launch_btn.disabled = true   # disabled until a recipe is selected
	if not has_scale:
		weigh_launch_btn.tooltip_text = "Place a Grain Scale on the brewery floor first"
		weigh_launch_btn.disabled = true
	weigh_launch_btn.pressed.connect(_on_weigh_launch_pressed)
	page.add_child(weigh_launch_btn)
	_pad_list_exit(weigh_recipe_list, [weigh_launch_btn])


## Called when the player clicks a recipe in the weigh malt list.
func _on_weigh_recipe_selected(index: int) -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or index < 0 or index >= lib.recipes.size():
		return

	var r: Dictionary = lib.recipes[index]

	# Reconstruct the grain bill from the saved recipe format.
	# Recipes store: grain_total_lbs, base_malt, base_malt_pct, specialty_malts
	var grain_entries: Array = _build_grain_bill_from_recipe(r)

	if grain_entries.is_empty():
		weigh_detail_label.text = "A hard seltzer has no malt to weigh." if Seltzer.is_seltzer(r) else "Could not read grain bill for this recipe."
		weigh_detail_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		weigh_launch_btn.disabled = true
		return

	var lines: Array = []
	var total_lbs: float = 0.0

	for g in grain_entries:
		var gname: String = g.get("grain_name", "Unknown")
		var lbs: float = _to_num(g.get("weight_lbs", 0.0))
		var is_base: bool = g.get("is_base", false)

		var bags = int(floor(lbs / 50.0))
		var remainder = fmod(lbs, 50.0)
		var type_tag = "BASE" if is_base else "SPEC"

		var detail = "[%s] %s — %.1f lbs" % [type_tag, gname, lbs]
		if bags > 0 and remainder > 0.1:
			detail += "  (%d bags + %.1f lbs to weigh)" % [bags, remainder]
		elif bags > 0:
			detail += "  (%d bags, no remainder)" % bags
		else:
			detail += "  (weigh %.1f lbs)" % lbs

		lines.append(detail)
		total_lbs += lbs

	lines.append("")
	lines.append("Total grain: %.1f lbs" % total_lbs)

	if _weigh_has_silo:
		lines.append("Malt Silo: base malt auto-dispenses (no bags to move)")

	weigh_detail_label.text = "\n".join(lines)
	weigh_detail_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))

	# Enable the launch button (only if scale is placed)
	var fi = get_node_or_null("/root/FloorInventory")
	var has_scale = fi == null or fi.placed("grain_scale") > 0
	weigh_launch_btn.disabled = not has_scale


## Called when the player clicks "Start Weighing".
func _on_weigh_launch_pressed() -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		return
	var sel = weigh_recipe_list.get_selected_items()
	if sel.is_empty():
		return
	var recipe_data = lib.recipes[sel[0]]
	var grain_bill = _build_grain_bill_from_recipe(recipe_data)
	_launch_weigh_from_computer_with_bill(grain_bill, _weigh_has_silo, recipe_data.get("name", ""))


## Refreshes the recipe list on the Weigh Out Malt tab.
func _refresh_weigh_recipes() -> void:
	if weigh_recipe_list == null:
		return
	weigh_recipe_list.clear()
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null:
		return
	for r in lib.recipes:
		var grain_lbs = r.get("grain_total_lbs", 0.0)
		var line = "%s — %s | %.1f lbs grain" % [
			r.get("name", "Unnamed"),
			r.get("style", "?"),
			float(grain_lbs) if grain_lbs is float or grain_lbs is int else 0.0,
		]
		weigh_recipe_list.add_item(line)
	# Reset detail panel since selection was cleared
	if weigh_detail_label:
		weigh_detail_label.text = "(select a recipe to see its grain bill)"
		weigh_detail_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	if weigh_launch_btn:
		weigh_launch_btn.disabled = true


## Builds an Array of grain-bill dicts from the saved recipe format.
## Recipes store: grain_total_lbs, base_malt, base_malt_pct, specialty_malts[]
## We reconstruct: [{ grain_name, weight_lbs, is_base }, ...]
static func _build_grain_bill_from_recipe(r: Dictionary) -> Array:
	var entries: Array = []
	var total_lbs: float = _to_num(r.get("grain_total_lbs", 0.0))
	if total_lbs <= 0.0:
		return entries

	# Base malt
	var base_name: String = r.get("base_malt", "American 2-Row")
	var base_pct: float = _to_num(r.get("base_malt_pct", 100.0)) / 100.0
	var base_lbs: float = total_lbs * base_pct
	if base_lbs > 0.0:
		entries.append({
			"grain_name": base_name,
			"weight_lbs": base_lbs,
			"is_base": true,
		})

	# Specialty malts
	var specialties: Array = r.get("specialty_malts", [])
	for s in specialties:
		var spec_name: String = ""
		var spec_pct: float = 0.0
		if s is Dictionary:
			spec_name = s.get("name", "Unknown Specialty")
			spec_pct = _to_num(s.get("pct", 0.0)) / 100.0
		if spec_pct > 0.0:
			var spec_lbs = total_lbs * spec_pct
			entries.append({
				"grain_name": spec_name,
				"weight_lbs": spec_lbs,
				"is_base": false,
			})

	return entries


func _launch_weigh_from_computer_with_bill(grain_bill: Array, has_silo: bool, recipe_name: String = "") -> void:
	var minigame := WeighGrainMinigame.new()
	minigame.name = "WeighGrainMinigame"

	get_tree().current_scene.add_child(minigame)
	minigame.start(grain_bill, has_silo, recipe_name)

	minigame.all_grain_weighed.connect(func(avg_accuracy: float):
		var gm = get_node_or_null("/root/GameManager")
		if gm and gm.has_method("set_last_grain_accuracy"):
			gm.set_last_grain_accuracy(avg_accuracy)
	)

	# Close the computer menu — player can reopen it later.
	# Keeping it hidden would block input after the minigame unpauses.
	_on_close_pressed()


# --- Tab 3c: Weigh Out Hops ------------------------------------------------
func _build_weigh_hops_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Weigh Out Hops"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Weigh Out Hops"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var desc := Label.new()
	desc.text = "\nSelect a saved recipe below to see its hop bill, then hit Start Weighing.\nUp to 20 lb of a hop is weighed on the table scale in Cold Storage. More than that goes on a floor scale.\n"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(desc)

	# Requirements check
	var fi = get_node_or_null("/root/FloorInventory")
	var has_hop_scale = fi != null and fi.placed("hop_scale") > 0
	var has_hop_staging = fi != null and fi.placed("hop_staging_area") > 0

	var status_label := Label.new()
	var status_parts: Array = []
	status_parts.append("[Hop Scale] %s" % ("Placed" if has_hop_scale else "NOT PLACED — need Hop Scale in Cold Storage"))
	status_parts.append("[Hop Staging] %s" % ("Placed" if has_hop_staging else "NOT PLACED — need Hop Staging Area in Cold Storage"))
	status_label.text = "\n".join(status_parts)
	status_label.add_theme_color_override("font_color",
		Color(0.5, 1.0, 0.5) if has_hop_scale else Color(1.0, 0.6, 0.4))
	page.add_child(status_label)

	# ── Left/right split: recipe list on left, hop bill detail on right ──
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 16)
	page.add_child(split)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(360, 0)
	split.add_child(left)

	var recipe_label := Label.new()
	recipe_label.text = "Your Recipes:"
	recipe_label.add_theme_font_size_override("font_size", 16)
	left.add_child(recipe_label)

	hop_weigh_recipe_list = ItemList.new()
	hop_weigh_recipe_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hop_weigh_recipe_list.item_selected.connect(_on_hop_weigh_recipe_selected)
	left.add_child(hop_weigh_recipe_list)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)

	var detail_title := Label.new()
	detail_title.text = "Hop Bill:"
	detail_title.add_theme_font_size_override("font_size", 16)
	right.add_child(detail_title)

	hop_weigh_detail_label = Label.new()
	hop_weigh_detail_label.text = "(select a recipe to see its hop bill)"
	hop_weigh_detail_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	hop_weigh_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hop_weigh_detail_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hop_weigh_detail_label.custom_minimum_size = Vector2(300, 0)
	right.add_child(hop_weigh_detail_label)

	# ── Start buttons — Brew Hops vs Dry Hops ──
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	page.add_child(btn_row)

	hop_weigh_launch_btn = Button.new()
	hop_weigh_launch_btn.text = "Weigh Hops for Brew"
	hop_weigh_launch_btn.custom_minimum_size = Vector2(220, 48)
	hop_weigh_launch_btn.tooltip_text = "Weigh boil & whirlpool hops (used on brew day)"
	hop_weigh_launch_btn.disabled = true
	if not has_hop_scale:
		hop_weigh_launch_btn.tooltip_text = "Place a Hop Scale in Cold Storage first"
	hop_weigh_launch_btn.pressed.connect(func(): _on_hop_weigh_launch_pressed_mode(WeighHopsMinigame.WeighMode.BREW))
	btn_row.add_child(hop_weigh_launch_btn)

	hop_weigh_dry_btn = Button.new()
	hop_weigh_dry_btn.text = "Weigh Dry Hops"
	hop_weigh_dry_btn.custom_minimum_size = Vector2(220, 48)
	hop_weigh_dry_btn.tooltip_text = "Weigh dry hops (added during fermentation)"
	hop_weigh_dry_btn.disabled = true
	if not has_hop_scale:
		hop_weigh_dry_btn.tooltip_text = "Place a Hop Scale in Cold Storage first"
	hop_weigh_dry_btn.pressed.connect(func(): _on_hop_weigh_launch_pressed_mode(WeighHopsMinigame.WeighMode.DRY_HOP))
	btn_row.add_child(hop_weigh_dry_btn)
	_pad_list_exit(hop_weigh_recipe_list, [hop_weigh_launch_btn, hop_weigh_dry_btn])


## Pad: an ItemList keeps the D-pad, so down off its last row never reached the
## Start button(s) below — hop to the first enabled one. A on a row selects it too.
func _pad_list_exit(list: ItemList, buttons: Array) -> void:
	list.gui_input.connect(func(e: InputEvent):
		var sel := list.get_selected_items()
		if e.is_action_pressed("ui_down") and (sel.is_empty() or sel[0] >= list.item_count - 1):
			for b in buttons:
				if not b.disabled:
					b.grab_focus()
					list.accept_event()
					return)
	list.item_activated.connect(func(i: int):
		list.item_selected.emit(i)
		for b in buttons:
			if not b.disabled:
				b.grab_focus()
				return)


func _on_hop_weigh_recipe_selected(index: int) -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or index < 0 or index >= lib.recipes.size():
		return

	var r: Dictionary = lib.recipes[index]
	var hop_bill: Array = WeighHopsMinigame.build_hop_bill_from_recipe(r)

	if hop_bill.is_empty():
		hop_weigh_detail_label.text = "No hops in this recipe."
		hop_weigh_detail_label.add_theme_color_override("font_color", Color(0.7, 0.5, 0.4))
		hop_weigh_launch_btn.disabled = true
		return

	var lines: Array = []
	var total_oz: float = 0.0
	for h in hop_bill:
		var hop_name: String = h.get("hop", "?")
		var oz: float = _to_num(h.get("oz", 0.0))
		var timing: String = h.get("timing", "")
		lines.append("%s — %.2f oz  (%s)" % [hop_name, oz, timing])
		total_oz += oz

	lines.append("")
	lines.append("Total hops: %.2f oz" % total_oz)
	hop_weigh_detail_label.text = "\n".join(lines)
	hop_weigh_detail_label.add_theme_color_override("font_color", Color(0.8, 0.9, 0.8))

	var fi = get_node_or_null("/root/FloorInventory")
	var has_hop_scale = fi == null or fi.placed("hop_scale") > 0
	hop_weigh_launch_btn.disabled = not has_hop_scale
	if hop_weigh_dry_btn:
		hop_weigh_dry_btn.disabled = not has_hop_scale


func _on_hop_weigh_launch_pressed_mode(mode: int) -> void:
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null or lib.recipes.is_empty():
		return
	var sel = hop_weigh_recipe_list.get_selected_items()
	if sel.is_empty():
		return
	var recipe_data = lib.recipes[sel[0]]
	var hop_bill: Array
	if mode == WeighHopsMinigame.WeighMode.DRY_HOP:
		hop_bill = WeighHopsMinigame.build_dry_hop_bill(recipe_data)
	else:
		hop_bill = WeighHopsMinigame.build_brew_hop_bill(recipe_data)
	if hop_bill.is_empty():
		print("[ComputerMenu] No hops for this mode in recipe.")
		return
	_launch_hop_weigh_from_computer(hop_bill, recipe_data.get("name", ""), mode)


func _on_hop_weigh_launch_pressed() -> void:
	_on_hop_weigh_launch_pressed_mode(WeighHopsMinigame.WeighMode.BREW)


func _refresh_hop_weigh_recipes() -> void:
	if hop_weigh_recipe_list == null:
		return
	hop_weigh_recipe_list.clear()
	var lib = get_node_or_null("/root/RecipeLibrary")
	if lib == null:
		return
	for r in lib.recipes:
		var hop_bill = WeighHopsMinigame.build_hop_bill_from_recipe(r)
		var hop_count = hop_bill.size()
		var line = "%s — %s | %d hop addition%s" % [
			r.get("name", "Unnamed"),
			r.get("style", "?"),
			hop_count,
			"s" if hop_count != 1 else "",
		]
		hop_weigh_recipe_list.add_item(line)
	if hop_weigh_detail_label:
		hop_weigh_detail_label.text = "(select a recipe to see its hop bill)"
		hop_weigh_detail_label.add_theme_color_override("font_color", Color(0.6, 0.75, 0.6))
	if hop_weigh_launch_btn:
		hop_weigh_launch_btn.disabled = true
	if hop_weigh_dry_btn:
		hop_weigh_dry_btn.disabled = true


func _launch_hop_weigh_from_computer(hop_bill: Array, recipe_name: String = "", mode: int = WeighHopsMinigame.WeighMode.BREW) -> void:
	var minigame := WeighHopsMinigame.new()
	minigame.name = "WeighHopsMinigame"

	get_tree().current_scene.add_child(minigame)
	minigame.start(hop_bill, recipe_name, mode)

	minigame.all_hops_weighed.connect(func(avg_accuracy: float):
		# Only set GameManager hop accuracy for brew hops, not dry hops
		if mode == WeighHopsMinigame.WeighMode.BREW:
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("set_last_hop_accuracy"):
				gm.set_last_hop_accuracy(avg_accuracy)
	)

	# Close the computer menu — player can reopen it later.
	_on_close_pressed()


# --- Tab: Brewing Habits -------------------------------------------------------
# Read-only look at what BrewingHabits has picked up on how you actually weigh
# grain and hops out on the scale — e.g. "usually pours C-60 a little light."
# An auto-brewing employee (WeeklyPlan "brewing" focus) leans toward these
# same numbers instead of the exact recipe target. Only lists ingredients with
# enough brews behind them to call it a real habit, not a one-off fluke.
func _build_brewing_habits_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Habits"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Your Brewing Habits"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Learned from how you actually weigh things out on the scale. An auto-brewing employee leans toward these same tendencies instead of the exact recipe number."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var hb = get_node_or_null("/root/BrewingHabits")
	if hb == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var grain_habits: Array = hb.learned_grain_habits()
	var hop_habits: Array = hb.learned_hop_habits()
	if grain_habits.is_empty() and hop_habits.is_empty():
		var empty_label := Label.new()
		empty_label.text = "Weigh out a few more brews' worth of grain and hops on the scale — habits show up here once there's a pattern."
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		page.add_child(empty_label)
		return

	if not grain_habits.is_empty():
		var grain_header := Label.new()
		grain_header.text = "Malt"
		grain_header.add_theme_font_size_override("font_size", 15)
		page.add_child(grain_header)
		for h in grain_habits:
			page.add_child(_habit_row_label(h, "lb"))

	if not hop_habits.is_empty():
		var hop_header := Label.new()
		hop_header.text = "Hops"
		hop_header.add_theme_font_size_override("font_size", 15)
		page.add_child(hop_header)
		for h in hop_habits:
			page.add_child(_habit_row_label(h, "oz"))


## One "C-60  —  usually 0.80 lb light  (14 brews)" row for the Habits tab.
func _habit_row_label(h: Dictionary, unit: String) -> Label:
	var dev: float = float(h.get("avg_deviation", 0.0))
	var lbl := Label.new()
	if absf(dev) < 0.01:
		lbl.text = "%s  —  usually right on target  (%d brews)" % \
				[h.get("display_name", "?"), int(h.get("samples", 0))]
	else:
		var direction: String = "light" if dev < 0.0 else "heavy"
		lbl.text = "%s  —  usually %.2f %s %s  (%d brews)" % \
				[h.get("display_name", "?"), absf(dev), unit, direction, int(h.get("samples", 0))]
	lbl.add_theme_font_size_override("font_size", 13)
	return lbl


# --- Tab: Resource Priorities --------------------------------------------------
# Lets the player tell an auto-gathering employee which wood species or ore to
# favor (ResourcePriority) — used by ForestState's off-screen chopping and
# CaveState's off-screen mining. Click a row to cycle its priority level.
func _build_resource_priority_tab() -> void:
	# Every wood + ore row plus the charring pit runs past the bottom — scroll it.
	var scroll := ScrollContainer.new()
	scroll.name = "Priorities"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	scroll.add_child(page)

	var title := Label.new()
	title.text = "Gathering Priorities"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Click a resource to cycle its priority. A worker chopping wood or " + \
			"mining ore off-screen leans toward whatever you've marked here."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var rp = get_node_or_null("/root/ResourcePriority")
	if rp == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var forest = get_node_or_null("/root/ForestState")
	if forest:
		var wood_header := Label.new()
		wood_header.text = "Wood"
		wood_header.add_theme_font_size_override("font_size", 15)
		page.add_child(wood_header)
		for species in forest.AUTO_TREE_SPECIES:
			page.add_child(_priority_row_button(rp, String(species.get("yield_var", ""))))

	var cave = get_node_or_null("/root/CaveState")
	if cave:
		var ore_header := Label.new()
		ore_header.text = "Ore & Minerals"
		ore_header.add_theme_font_size_override("font_size", 15)
		page.add_child(ore_header)
		var ore_vars: Array = []
		for pool in [cave.ENTRANCE_ORES, cave.MID_ORES, cave.DEEP_ORES]:
			for ore in pool:
				ore_vars.append(String(ore.get("var", "")))
		for ore_var in ore_vars:
			page.add_child(_priority_row_button(rp, ore_var))

	var ca = get_node_or_null("/root/CharringAutomation")
	var pit = get_node_or_null("/root/CharringPitState")
	if ca and pit:
		var char_header := Label.new()
		char_header.text = "Charring Pit"
		char_header.add_theme_font_size_override("font_size", 15)
		page.add_child(char_header)

		var char_sub := Label.new()
		char_sub.text = "Keep at least this much charred wood on hand (0 = off). A trades " + \
				"worker burns whichever log species there's the most spare of."
		char_sub.add_theme_font_size_override("font_size", 11)
		char_sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		char_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		page.add_child(char_sub)

		var char_row := HBoxContainer.new()
		char_row.add_theme_constant_override("separation", 6)
		page.add_child(char_row)

		var have_lbl := Label.new()
		var inv = get_node_or_null("/root/CraftingInventory")
		var have: int = inv.get_count("charred_wood") if inv else 0
		have_lbl.text = "have %d" % have
		have_lbl.add_theme_font_size_override("font_size", 12)
		have_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		char_row.add_child(have_lbl)

		var char_box := SpinBox.new()
		char_box.min_value = 0
		char_box.max_value = 2000
		char_box.step = 8
		char_box.value = ca.min_charred_wood
		char_box.custom_minimum_size = Vector2(110, 0)
		char_box.value_changed.connect(func(v: float):
			ca.set_min_charred_wood(v)
		)
		char_row.add_child(char_box)


## One "Cork Wood  —  High  ▸" row that cycles its own priority on click.
func _priority_row_button(rp: Node, inventory_var: String) -> Button:
	var level: int = rp.level_of(inventory_var)
	var btn := Button.new()
	btn.text = "%s  —  %s" % [inventory_var.replace("_", " ").capitalize(),
			String(rp.LEVEL_LABEL.get(level, "Normal"))]
	btn.custom_minimum_size = Vector2(0, 36)
	btn.pressed.connect(func():
		rp.cycle_level(inventory_var)
		_refresh_resource_priority_tab()
	)
	return btn


func _refresh_resource_priority_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Priorities":
			child.queue_free()
	_build_resource_priority_tab()


# --- Tab: Malting Priorities ----------------------------------------------------
# The maltster's standing orders (MaltingPriority): keep at least N lbs of a
# malt on hand, in priority order. A farm-focused employee reads this list
# every morning and tops up whichever entry is short, using whatever raw
# grain is on hand — see MaltingAutomation._try_auto_malt(). Set once, then
# left alone; no picking a malt every single day.
func _build_malting_priority_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Malting"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Malt Priorities"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Set a minimum stock for each malt, in priority order. A farm-focused " + \
			"employee tops up whichever one's short each morning, from whatever raw grain is on hand."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var mp = get_node_or_null("/root/MaltingPriority")
	var mh = get_node_or_null("/root/MaltHouseState")
	if mp == null or mh == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var targets: Array = mp.targets()
	if targets.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No malt targets set yet — add one below."
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(empty_label)
	else:
		for i in targets.size():
			page.add_child(_malting_priority_row(mp, targets, i))

	page.add_child(HSeparator.new())
	page.add_child(_malting_priority_add_row(mp, mh, targets))


## One "#1  C-60   have 140 lbs  [min lbs]  [▲][▼][✕]" row.
func _malting_priority_row(mp: Node, targets: Array, index: int) -> Control:
	var t: Dictionary = targets[index]
	var malt_var: String = String(t.get("malt_var", ""))
	var min_lbs: float = float(t.get("min_lbs", 0.0))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = "#%d  %s" % [index + 1, _malt_display(malt_var)]
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.custom_minimum_size = Vector2(170, 0)
	row.add_child(lbl)

	var have_lbl := Label.new()
	have_lbl.text = "have %d lbs" % int(round(_malt_on_hand(malt_var)))
	have_lbl.add_theme_font_size_override("font_size", 12)
	have_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	have_lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(have_lbl)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 20000
	min_box.step = 50
	min_box.value = min_lbs
	min_box.custom_minimum_size = Vector2(110, 0)
	min_box.value_changed.connect(func(v: float):
		mp.set_target(malt_var, v)
	)
	row.add_child(min_box)

	var up_btn := Button.new()
	up_btn.text = "▲"
	up_btn.disabled = index == 0
	up_btn.pressed.connect(func():
		mp.move_up(malt_var)
		_refresh_malting_priority_tab()
	)
	row.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "▼"
	down_btn.disabled = index == targets.size() - 1
	down_btn.pressed.connect(func():
		mp.move_down(malt_var)
		_refresh_malting_priority_tab()
	)
	row.add_child(down_btn)

	var remove_btn := Button.new()
	remove_btn.text = "✕"
	remove_btn.pressed.connect(func():
		mp.remove_target(malt_var)
		_refresh_malting_priority_tab()
	)
	row.add_child(remove_btn)

	return row


## "Add a malt" row: picks from every malt the malt house can produce that
## isn't already on the priority list.
func _malting_priority_add_row(mp: Node, mh: Node, targets: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var already: Array = []
	for t in targets:
		already.append(String((t as Dictionary).get("malt_var", "")))

	var all_malts: Array = mh.producible_malts("barley").duplicate()
	for key in MaltHouseState.NON_BARLEY_MALTS.keys():
		all_malts.append_array(mh.producible_malts(key))
	var choices: Array = []
	for g in all_malts:
		if not already.has(g.inventory_var):
			choices.append(g)

	if choices.is_empty():
		var done_lbl := Label.new()
		done_lbl.text = "Every maltable grain already has a target."
		done_lbl.add_theme_font_size_override("font_size", 12)
		done_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		row.add_child(done_lbl)
		return row

	var pick := OptionButton.new()
	for g in choices:
		pick.add_item(g.display_name)
	pick.custom_minimum_size = Vector2(180, 0)
	row.add_child(pick)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 20000
	min_box.step = 50
	min_box.value = 200
	min_box.custom_minimum_size = Vector2(110, 0)
	row.add_child(min_box)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func():
		var idx: int = pick.selected
		if idx >= 0 and idx < choices.size():
			mp.set_target(choices[idx].inventory_var, min_box.value)
			_refresh_malting_priority_tab()
	)
	row.add_child(add_btn)

	return row


func _malt_display(malt_var: String) -> String:
	for g in GrainDatabase.all_grains():
		if g.inventory_var == malt_var:
			return g.display_name
	return malt_var.replace("_lbs", "").replace("_", " ").capitalize()


## Farm malt + purchased stock + anything already banked in a silo — the same
## "everything brewable" total MaltingAutomation checks against a target.
func _malt_on_hand(malt_var: String) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var purchased = inv.get(malt_var)
	var total: float = inv.farm_malt(malt_var) + (float(purchased) if purchased != null else 0.0)
	var sm = get_node_or_null("/root/SiloManager")
	if sm:
		total += sm.total_lbs_of(malt_var)
	return total


func _refresh_malting_priority_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Malting":
			child.queue_free()
	_build_malting_priority_tab()


# --- Tab: Flaking Priorities ----------------------------------------------------
# The flaking line's standing orders (FlakingPriority): keep at least N lbs
# of a flaked adjunct on hand, in priority order. A farm-focused employee
# reads this list every morning and tops up whichever entry is short, from
# whatever raw wheat/oats/corn is on hand — see
# FlakingAutomation._try_auto_flake(). Set once, then left alone.
func _build_flaking_priority_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Flaking"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Flaking Priorities"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Set a minimum stock for each flaked adjunct, in priority order. A farm-focused " + \
			"employee tops up whichever one's short each morning, from whatever raw grain is on hand."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var fp = get_node_or_null("/root/FlakingPriority")
	var fl = get_node_or_null("/root/FlakingState")
	if fp == null or fl == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var targets: Array = fp.targets()
	if targets.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No flaking targets set yet — add one below."
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(empty_label)
	else:
		for i in targets.size():
			page.add_child(_flaking_priority_row(fp, targets, i))

	page.add_child(HSeparator.new())
	page.add_child(_flaking_priority_add_row(fp, targets))


## One "#1  Flaked Oats   have 140 lbs  [min lbs]  [▲][▼][✕]" row.
func _flaking_priority_row(fp: Node, targets: Array, index: int) -> Control:
	var t: Dictionary = targets[index]
	var flake_var: String = String(t.get("flake_var", ""))
	var min_lbs: float = float(t.get("min_lbs", 0.0))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = "#%d  %s" % [index + 1, _malt_display(flake_var)]
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.custom_minimum_size = Vector2(170, 0)
	row.add_child(lbl)

	var have_lbl := Label.new()
	have_lbl.text = "have %d lbs" % int(round(_malt_on_hand(flake_var)))
	have_lbl.add_theme_font_size_override("font_size", 12)
	have_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	have_lbl.custom_minimum_size = Vector2(90, 0)
	row.add_child(have_lbl)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 20000
	min_box.step = 50
	min_box.value = min_lbs
	min_box.custom_minimum_size = Vector2(110, 0)
	min_box.value_changed.connect(func(v: float):
		fp.set_target(flake_var, v)
	)
	row.add_child(min_box)

	var up_btn := Button.new()
	up_btn.text = "▲"
	up_btn.disabled = index == 0
	up_btn.pressed.connect(func():
		fp.move_up(flake_var)
		_refresh_flaking_priority_tab()
	)
	row.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "▼"
	down_btn.disabled = index == targets.size() - 1
	down_btn.pressed.connect(func():
		fp.move_down(flake_var)
		_refresh_flaking_priority_tab()
	)
	row.add_child(down_btn)

	var remove_btn := Button.new()
	remove_btn.text = "✕"
	remove_btn.pressed.connect(func():
		fp.remove_target(flake_var)
		_refresh_flaking_priority_tab()
	)
	row.add_child(remove_btn)

	return row


## "Add a flake" row: picks from every flaked adjunct not already on the list.
func _flaking_priority_add_row(fp: Node, targets: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var already: Array = []
	for t in targets:
		already.append(String((t as Dictionary).get("flake_var", "")))

	var choices: Array = []
	for flake_var in FlakingState.FLAKE_MAP.values():
		if not already.has(String(flake_var)):
			choices.append(String(flake_var))

	if choices.is_empty():
		var done_lbl := Label.new()
		done_lbl.text = "Every flaked adjunct already has a target."
		done_lbl.add_theme_font_size_override("font_size", 12)
		done_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		row.add_child(done_lbl)
		return row

	var pick := OptionButton.new()
	for flake_var in choices:
		pick.add_item(_malt_display(flake_var))
	pick.custom_minimum_size = Vector2(180, 0)
	row.add_child(pick)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 20000
	min_box.step = 50
	min_box.value = 200
	min_box.custom_minimum_size = Vector2(110, 0)
	row.add_child(min_box)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func():
		var idx: int = pick.selected
		if idx >= 0 and idx < choices.size():
			fp.set_target(choices[idx], min_box.value)
			_refresh_flaking_priority_tab()
	)
	row.add_child(add_btn)

	return row


func _refresh_flaking_priority_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Flaking":
			child.queue_free()
	_build_flaking_priority_tab()


# --- Tab: Pelletizing Priorities -------------------------------------------------
# The kiln's standing orders (HopPelletizingPriority): keep at least N oz of
# a hop's pellets on hand, in priority order. A farm-focused employee reads
# this list every morning and kilns whichever one's short, straight from wet
# cones — often ones picked that same morning. See
# PelletizingAutomation._try_auto_pelletize().
func _build_pelletizing_priority_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Pelletizing"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Hop Pellet Priorities"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Set a minimum stock of pellets for each hop, in priority order. A farm-focused " + \
			"employee kilns whichever one's short each morning, straight from wet cones."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var pp = get_node_or_null("/root/HopPelletizingPriority")
	if pp == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var targets: Array = pp.targets()
	if targets.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No hop targets set yet — add one below."
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(empty_label)
	else:
		for i in targets.size():
			page.add_child(_pelletizing_priority_row(pp, targets, i))

	page.add_child(HSeparator.new())
	page.add_child(_pelletizing_priority_add_row(pp, targets))


## One "#1  Citra   have 8 oz  [min oz]  [▲][▼][✕]" row.
func _pelletizing_priority_row(pp: Node, targets: Array, index: int) -> Control:
	var t: Dictionary = targets[index]
	var hop_var: String = String(t.get("hop_var", ""))
	var min_oz: float = float(t.get("min_oz", 0.0))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = "#%d  %s" % [index + 1, PelletizerState.hop_display(hop_var)]
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.custom_minimum_size = Vector2(170, 0)
	row.add_child(lbl)

	var have_lbl := Label.new()
	have_lbl.text = "have %d oz" % int(round(_hop_pellets_on_hand(hop_var)))
	have_lbl.add_theme_font_size_override("font_size", 12)
	have_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	have_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(have_lbl)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 4000
	min_box.step = 8
	min_box.value = min_oz
	min_box.custom_minimum_size = Vector2(100, 0)
	min_box.value_changed.connect(func(v: float):
		pp.set_target(hop_var, v)
	)
	row.add_child(min_box)

	var up_btn := Button.new()
	up_btn.text = "▲"
	up_btn.disabled = index == 0
	up_btn.pressed.connect(func():
		pp.move_up(hop_var)
		_refresh_pelletizing_priority_tab()
	)
	row.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "▼"
	down_btn.disabled = index == targets.size() - 1
	down_btn.pressed.connect(func():
		pp.move_down(hop_var)
		_refresh_pelletizing_priority_tab()
	)
	row.add_child(down_btn)

	var remove_btn := Button.new()
	remove_btn.text = "✕"
	remove_btn.pressed.connect(func():
		pp.remove_target(hop_var)
		_refresh_pelletizing_priority_tab()
	)
	row.add_child(remove_btn)

	return row


## "Add a hop" row: picks from every hop variety not already on the list.
func _pelletizing_priority_add_row(pp: Node, targets: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var already: Array = []
	for t in targets:
		already.append(String((t as Dictionary).get("hop_var", "")))

	var choices: Array = []
	for h in HopDatabase.all_hops():
		if not already.has(h.inventory_var):
			choices.append(h)

	if choices.is_empty():
		var done_lbl := Label.new()
		done_lbl.text = "Every hop variety already has a target."
		done_lbl.add_theme_font_size_override("font_size", 12)
		done_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		row.add_child(done_lbl)
		return row

	var pick := OptionButton.new()
	HopDatabase.fill_dropdown(pick, choices)   # family headings, A–Z; id = index in choices
	pick.custom_minimum_size = Vector2(180, 0)
	row.add_child(pick)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 4000
	min_box.step = 8
	min_box.value = 32
	min_box.custom_minimum_size = Vector2(100, 0)
	row.add_child(min_box)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func():
		var idx: int = pick.get_item_id(pick.selected) if pick.selected >= 0 else -1
		if idx >= 0 and idx < choices.size():
			pp.set_target(choices[idx].inventory_var, min_box.value)
			_refresh_pelletizing_priority_tab()
	)
	row.add_child(add_btn)

	return row


## Home-processed pellets (all star grades) plus purchased T90 pellet stock —
## the same "everything brewable" total PelletizingAutomation checks against
## a target.
func _hop_pellets_on_hand(hop_var: String) -> float:
	var inv = get_node_or_null("/root/IngredientInventory")
	if inv == null:
		return 0.0
	var purchased = inv.get(hop_var)
	var total: float = (float(purchased) if purchased != null else 0.0)
	for star in [1, 2, 3, 4, 5]:
		total += inv.home_hops_oz(hop_var, "pellet", star)
	return total


func _refresh_pelletizing_priority_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Pelletizing":
			child.queue_free()
	_build_pelletizing_priority_tab()


# --- Tab: Extract Priorities -----------------------------------------------------
# The CO2 tank's standing orders (HopExtractPriority): keep at least N oz of
# a hop's extract on hand, in priority order. A farm-focused employee tops
# off the tank's CO2 and runs whichever one's short each morning, straight
# from that SAME variety's pellets. See
# HopExtractAutomation._try_auto_extract().
func _build_extract_priority_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Extract"
	page.add_theme_constant_override("separation", 8)
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Hop Extract Priorities"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	var sub := Label.new()
	sub.text = "Set a minimum stock of extract for each hop, in priority order. A farm-focused " + \
			"employee tops off the CO2 tank and runs whichever one's short, from that variety's own pellets."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(sub)

	var ep = get_node_or_null("/root/HopExtractPriority")
	var he = get_node_or_null("/root/HopExtractState")
	if ep == null or he == null:
		var missing_label := Label.new()
		missing_label.text = "(Not tracked yet.)"
		missing_label.add_theme_font_size_override("font_size", 12)
		missing_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(missing_label)
		return

	var co2_lbl := Label.new()
	co2_lbl.text = "CO2 tank: %d%% full" % int(round(he.co2_frac() * 100.0))
	co2_lbl.add_theme_font_size_override("font_size", 12)
	co2_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	page.add_child(co2_lbl)

	var targets: Array = ep.targets()
	if targets.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No extract targets set yet — add one below."
		empty_label.add_theme_font_size_override("font_size", 12)
		empty_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		page.add_child(empty_label)
	else:
		for i in targets.size():
			page.add_child(_extract_priority_row(ep, targets, i))

	page.add_child(HSeparator.new())
	page.add_child(_extract_priority_add_row(ep, targets))


## One "#1  Citra   have 3 oz  [min oz]  [▲][▼][✕]" row.
func _extract_priority_row(ep: Node, targets: Array, index: int) -> Control:
	var t: Dictionary = targets[index]
	var hop_var: String = String(t.get("hop_var", ""))
	var min_oz: float = float(t.get("min_oz", 0.0))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = "#%d  %s" % [index + 1, PelletizerState.hop_display(hop_var)]
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.custom_minimum_size = Vector2(170, 0)
	row.add_child(lbl)

	var have_lbl := Label.new()
	var inv = get_node_or_null("/root/IngredientInventory")
	var have: float = inv.extract_total_oz(hop_var) if inv else 0.0
	have_lbl.text = "have %.1f oz" % have
	have_lbl.add_theme_font_size_override("font_size", 12)
	have_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	have_lbl.custom_minimum_size = Vector2(80, 0)
	row.add_child(have_lbl)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 500
	min_box.step = 1
	min_box.value = min_oz
	min_box.custom_minimum_size = Vector2(90, 0)
	min_box.value_changed.connect(func(v: float):
		ep.set_target(hop_var, v)
	)
	row.add_child(min_box)

	var up_btn := Button.new()
	up_btn.text = "▲"
	up_btn.disabled = index == 0
	up_btn.pressed.connect(func():
		ep.move_up(hop_var)
		_refresh_extract_priority_tab()
	)
	row.add_child(up_btn)

	var down_btn := Button.new()
	down_btn.text = "▼"
	down_btn.disabled = index == targets.size() - 1
	down_btn.pressed.connect(func():
		ep.move_down(hop_var)
		_refresh_extract_priority_tab()
	)
	row.add_child(down_btn)

	var remove_btn := Button.new()
	remove_btn.text = "✕"
	remove_btn.pressed.connect(func():
		ep.remove_target(hop_var)
		_refresh_extract_priority_tab()
	)
	row.add_child(remove_btn)

	return row


## "Add a hop" row: picks from every hop variety not already on the list.
func _extract_priority_add_row(ep: Node, targets: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var already: Array = []
	for t in targets:
		already.append(String((t as Dictionary).get("hop_var", "")))

	var choices: Array = []
	for h in HopDatabase.all_hops():
		if not already.has(h.inventory_var):
			choices.append(h)

	if choices.is_empty():
		var done_lbl := Label.new()
		done_lbl.text = "Every hop variety already has a target."
		done_lbl.add_theme_font_size_override("font_size", 12)
		done_lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
		row.add_child(done_lbl)
		return row

	var pick := OptionButton.new()
	HopDatabase.fill_dropdown(pick, choices)   # family headings, A–Z; id = index in choices
	pick.custom_minimum_size = Vector2(180, 0)
	row.add_child(pick)

	var min_box := SpinBox.new()
	min_box.min_value = 0
	min_box.max_value = 500
	min_box.step = 1
	min_box.value = 4
	min_box.custom_minimum_size = Vector2(90, 0)
	row.add_child(min_box)

	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func():
		var idx: int = pick.get_item_id(pick.selected) if pick.selected >= 0 else -1
		if idx >= 0 and idx < choices.size():
			ep.set_target(choices[idx].inventory_var, min_box.value)
			_refresh_extract_priority_tab()
	)
	row.add_child(add_btn)

	return row


func _refresh_extract_priority_tab() -> void:
	for child in tabs.get_children():
		if child.name == "Extract":
			child.queue_free()
	_build_extract_priority_tab()


# --- Tab 4: Inventory On Hand (5-sub-tab panel) ----------------------------
# The full inventory panel (ingredients / packaged beer / crafting / brewhouse /
# floor items) is built in inventory_panel.gd so the Pause Menu can reuse it.
func _build_inventory_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Inventory On Hand"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Inventory On Hand"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	# Embed the reusable inventory panel.
	var panel_script: Script = load("res://scripts/ui/inventory_panel.gd")
	var panel = Control.new()
	panel.set_script(panel_script)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(panel)

func _refresh_inventory() -> void:
	# The embedded InventoryPanel connects to inventory signals on its own.
	pass


# --- Tab: Buy Equipment ─────────────────────────────────────────────────────
var equipment_list_container: VBoxContainer
var equipment_balance_label: Label

func _build_equipment_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Equipment"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Buy Equipment"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	# Balance display
	equipment_balance_label = Label.new()
	equipment_balance_label.add_theme_font_size_override("font_size", 14)
	equipment_balance_label.add_theme_color_override("font_color", Color(0.5, 0.85, 0.5))
	page.add_child(equipment_balance_label)
	_refresh_equipment_balance()

	# Current equipment summary
	var current_label := Label.new()
	var fmt_count = get_tree().get_nodes_in_group("fermentor_tanks").size()
	var bbt_count = get_tree().get_nodes_in_group("bright_tanks").size()
	var bl = get_node_or_null("/root/BrewhouseLoadout")
	var bh_bbl = bl.size_bbl if bl else 5
	current_label.text = "You have: %d Fermentors, %d Bright Tanks  |  Brewhouse: %d BBL  |  Max vessel size: %d BBL" % [
		fmt_count, bbt_count, bh_bbl, bh_bbl * 4
	]
	current_label.add_theme_font_size_override("font_size", 12)
	current_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	current_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(current_label)

	# Scroll container for the catalog — VERTICAL only, so the whole catalog fits the
	# panel width (no left/right scrolling); long descriptions wrap instead.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)

	equipment_list_container = VBoxContainer.new()
	equipment_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipment_list_container.add_theme_constant_override("separation", 6)
	scroll.add_child(equipment_list_container)

	_refresh_equipment_catalog()

func _refresh_equipment_balance() -> void:
	var em = get_node_or_null("/root/EconomyManager")
	if em and equipment_balance_label:
		equipment_balance_label.text = "Balance: $%.0f" % em.money

func _refresh_equipment_catalog() -> void:
	if equipment_list_container == null:
		return
	# Clear existing entries
	for child in equipment_list_container.get_children():
		child.queue_free()

	# Vessel size cap = 4× the LARGEST brewhouse the player owns. With additive
	# multi-brewhouse, BrewhouseLoadout.size_bbl is no longer the source of truth
	# (it stays at the 5 BBL starter), so scan the owned brewhouse sites instead.
	var bh_bbl := 5
	for _site in get_tree().get_nodes_in_group("brewhouse_site"):
		bh_bbl = maxi(bh_bbl, int(_site.get("size_bbl")))
	var em = get_node_or_null("/root/EconomyManager")

	# Section: Brewhouse (upgrade the whole brewhouse — adds vessels + capacity)
	var bh_header := Label.new()
	bh_header.text = "── Brewhouse ──"
	bh_header.add_theme_font_size_override("font_size", 16)
	bh_header.add_theme_color_override("font_color", Color(0.85, 0.72, 0.45))
	equipment_list_container.add_child(bh_header)
	for item in BrewhouseLayout.get_brewhouse_catalog(bh_bbl):
		_add_equipment_row(item, em)

	# Section: Packaging lines (bottling + canning upgrades, gated by brewhouse size)
	var pkg_header := Label.new()
	pkg_header.text = "── Packaging Lines ──"
	pkg_header.add_theme_font_size_override("font_size", 16)
	pkg_header.add_theme_color_override("font_color", Color(0.85, 0.72, 0.45))
	equipment_list_container.add_child(pkg_header)
	for item in PackagingLineSpec.get_upgrade_catalog(PackagingLine.owned_tiers(get_tree()), bh_bbl):
		_add_equipment_row(item, em)
	# Auto forklift (AGV): needs a line with an auto pallet cell (50 BBL tier +)
	var any_auto := false
	for pl in get_tree().get_nodes_in_group("packaging_lines"):
		if pl is PackagingLine and pl.is_automated():
			any_auto = true
	var fm_agv = get_node_or_null("/root/FixtureMover")
	var n_agv: int = fm_agv.agvs.size() if fm_agv and "agvs" in fm_agv else 0
	_add_equipment_row({
		"type": "agv", "label": "Auto Forklift (AGV) — owned %d / %d" % [n_agv, AutoForklift.MAX_FLEET],
		"price": AutoForklift.PRICE,
		"available": any_auto and n_agv < AutoForklift.MAX_FLEET,
		"owned": n_agv >= AutoForklift.MAX_FLEET,
		"description": "Robot pallet mover: takes full case pallets off your auto lines' outfeed conveyors into the cooler (stacked 2 high) and brings pallets of empty cans / bottles from storage to the infeed conveyors. More robots = faster lines." \
			if any_auto else "Needs a packaging line with an auto pallet cell (50 BBL tier).",
	}, em)

	# Section: Sour Warehouse — bigger coolships + foeders (user 12-21)
	var sour_header := Label.new()
	sour_header.text = "── Sour Warehouse ──"
	sour_header.add_theme_font_size_override("font_size", 16)
	sour_header.add_theme_color_override("font_color", Color(0.85, 0.72, 0.45))
	equipment_list_container.add_child(sour_header)
	for item in SourVesselSpec.get_catalog(get_tree()):
		_add_equipment_row(item, em)

	# Section: Fermentors
	var fv_header := Label.new()
	fv_header.text = "── Fermentors ──"
	fv_header.add_theme_font_size_override("font_size", 16)
	fv_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(fv_header)

	var fv_catalog = VesselFactory.get_fermentor_catalog(bh_bbl)
	for item in fv_catalog:
		_add_equipment_row(item, em)

	# Section: Stubby Fermentors (shorter + wider, fit low ceilings, clearer beer)
	var stub_header := Label.new()
	stub_header.text = "── Stubby Fermentors ──"
	stub_header.add_theme_font_size_override("font_size", 16)
	stub_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(stub_header)
	for item in VesselFactory.get_stubby_fermentor_catalog(bh_bbl):
		_add_equipment_row(item, em)

	# Section: Horizontal Lager Tanks (lying cylinders, clearest beer)
	var horiz_header := Label.new()
	horiz_header.text = "── Horizontal Lager Tanks ──"
	horiz_header.add_theme_font_size_override("font_size", 16)
	horiz_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(horiz_header)
	for item in VesselFactory.get_horizontal_catalog(bh_bbl):
		_add_equipment_row(item, em)

	# Section: Bright Tanks
	var bbt_header := Label.new()
	bbt_header.text = "── Bright Tanks ──"
	bbt_header.add_theme_font_size_override("font_size", 16)
	bbt_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(bbt_header)

	var bbt_catalog = VesselFactory.get_bright_tank_catalog(bh_bbl)
	for item in bbt_catalog:
		_add_equipment_row(item, em)

	# Section: CO2 Supply
	var co2_header := Label.new()
	co2_header.text = "── CO2 Supply ──"
	co2_header.add_theme_font_size_override("font_size", 16)
	co2_header.add_theme_color_override("font_color", Color(0.6, 0.75, 0.85))
	equipment_list_container.add_child(co2_header)

	var co2_supply = get_node_or_null("/root/Co2Supply")
	for item in VesselFactory.get_co2_tank_catalog():
		item["owned"] = co2_supply != null and co2_supply.tank_placed
		_add_equipment_row(item, em)

	# Section: Barrel racks (stout)
	var rack_header := Label.new()
	rack_header.text = "── Barrel Aging ──"
	rack_header.add_theme_font_size_override("font_size", 16)
	rack_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(rack_header)
	for item in BeerRack.catalog():
		_add_equipment_row(item, em)

	# Section: Swing Panels
	var sp_header := Label.new()
	sp_header.text = "── Swing Panels ──"
	sp_header.add_theme_font_size_override("font_size", 16)
	sp_header.add_theme_color_override("font_color", Color(0.8, 0.75, 0.65))
	equipment_list_container.add_child(sp_header)

	var sp_note := Label.new()
	sp_note.text = "Overhead pipe transfer panels. Buy two to make a pair — one End A, one End B.\nConnect hoses to matching valve numbers on both ends to open a pathway."
	sp_note.add_theme_font_size_override("font_size", 10)
	sp_note.add_theme_color_override("font_color", Color(0.55, 0.52, 0.44))
	sp_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	equipment_list_container.add_child(sp_note)

	for item in _get_swing_panel_catalog():
		_add_equipment_row(item, em)

	# Section: Brewing Additives (consumable enzymes — dosed at the fermentor)
	var add_header := Label.new()
	add_header.text = "── Brewing Additives ──"
	add_header.add_theme_font_size_override("font_size", 16)
	add_header.add_theme_color_override("font_color", Color(0.6, 0.8, 0.55))
	equipment_list_container.add_child(add_header)

	var add_note := Label.new()
	add_note.text = "Enzymes (liquid, oz) and kettle finings (tablets). Flag a recipe to call for one, then dose it at its brewing stage."
	add_note.add_theme_font_size_override("font_size", 10)
	add_note.add_theme_color_override("font_color", Color(0.55, 0.6, 0.5))
	add_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	equipment_list_container.add_child(add_note)

	for item in _get_additive_catalog():
		_add_equipment_row(item, em)


func _get_additive_catalog() -> Array:
	var ii = get_node_or_null("/root/IngredientInventory")
	var out: Array = []
	for e in EnzymeDatabase.all_enzymes():
		var on_hand: float = float(ii.get(e["inv_var"])) if ii else 0.0
		out.append({
			"type": "additive",
			"additive_var": e["inv_var"],
			"amount": float(e["pack_amount"]),
			"label": "%s (%s) — %s" % [e["brand"], e["real_name"], e["pack_label"]],
			"price": float(e["price"]),
			"description": "%s  [on hand: %.0f %s]" % [e["blurb"], on_hand, e["unit"]],
			"available": true,
		})
	for s in SourBeer.SUPPLIES + Seltzer.SUPPLIES:   # lactic acid, lactose, seltzer sugar
		out.append({
			"type": "additive", "additive_var": s["var"], "amount": s["amount"], "unit": s["unit"],
			"label": s["label"], "price": s["price"],
			"description": "%s  [on hand: %.0f %s]" % [s["blurb"], float(ii.get(s["var"])) if ii else 0.0, s["unit"]],
			"available": true,
		})
	return out


static func _get_swing_panel_catalog() -> Array:
	return [
		{
			"type": "swing_panel", "pathway_count": 2,
			"label": "Swing Panel — 2 Pathway",
			"price": 3500.0,
			"description": "2 overhead transfer pathways. Needs a matching End B.",
			"available": true,
		},
		{
			"type": "swing_panel", "pathway_count": 4,
			"label": "Swing Panel — 4 Pathway",
			"price": 6000.0,
			"description": "4 overhead transfer pathways. Needs a matching End B.",
			"available": true,
		},
		{
			"type": "swing_panel", "pathway_count": 8,
			"label": "Swing Panel — 8 Pathway",
			"price": 10000.0,
			"description": "8 overhead transfer pathways. Max flexibility.",
			"available": true,
		},
	]


func _add_equipment_row(item: Dictionary, em) -> void:
	var is_available: bool = item.get("available", true)
	var is_owned: bool = item.get("owned", false)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	equipment_list_container.add_child(row)

	# Name + description stack in a left column that fills the width; the Buy button
	# stays on the right. The description wraps, so nothing pushes the row off-screen.
	var textcol := VBoxContainer.new()
	textcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	textcol.add_theme_constant_override("separation", 1)
	row.add_child(textcol)

	var info := Label.new()
	if is_owned:
		info.text = "%s — current" % item["label"]
	else:
		info.text = "%s — $%.0f" % [item["label"], item["price"]]
	info.add_theme_font_size_override("font_size", 13)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not is_available:
		info.add_theme_color_override("font_color", Color(0.4, 0.38, 0.35))
	textcol.add_child(info)

	var desc := Label.new()
	if is_owned:
		desc.text = item.get("description", "")
		desc.add_theme_color_override("font_color", Color(0.5, 0.72, 0.5))
	elif is_available:
		desc.text = item["description"]
		desc.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	else:
		desc.text = String(item.get("lock_tooltip", "Needs a %d BBL brewhouse" % int(item["required_bbl"]) if item.has("required_bbl") else "Requires larger brewhouse"))
		desc.add_theme_color_override("font_color", Color(0.5, 0.35, 0.3))
	desc.add_theme_font_size_override("font_size", 11)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	textcol.add_child(desc)

	var buy_btn := Button.new()
	buy_btn.text = "Buy"
	buy_btn.custom_minimum_size = Vector2(80, 32)
	if is_owned:
		buy_btn.text = "Owned"
		buy_btn.disabled = true
	elif not is_available:
		buy_btn.disabled = true
		buy_btn.tooltip_text = String(item.get("lock_tooltip", "Needs a %d BBL brewhouse" % int(item["required_bbl"]) if item.has("required_bbl") else "Too large for your brewhouse"))
	else:
		var can_buy = em != null and em.can_afford(item["price"])
		buy_btn.disabled = not can_buy
		if not can_buy:
			buy_btn.tooltip_text = "Not enough money"
		var captured_item = item
		buy_btn.pressed.connect(func():
			_buy_equipment(captured_item)
		)
	row.add_child(buy_btn)

func _buy_equipment(item: Dictionary) -> void:
	var em = get_node_or_null("/root/EconomyManager")
	if em == null or not em.can_afford(item["price"]):
		_equip_toast("Not enough money!")
		return
	if item.has("capacity_bbl") and TankFarm.is_outdoor_or_roof_tank(int(item["capacity_bbl"])):
		if not TankFarm.tank_unlocked(self, int(item["capacity_bbl"])):
			_equip_toast(TankFarm.tank_lock_reason(self, int(item["capacity_bbl"])))
			return

	# ── Buy a consumable additive (enzyme) — adds oz to IngredientInventory ──
	if item.get("type") == "additive":
		em.spend_money(item["price"])
		var ii = get_node_or_null("/root/IngredientInventory")
		var add_var: String = item.get("additive_var", "")
		var amount: float = float(item.get("amount", 0.0))
		if ii and add_var != "":
			ii.set(add_var, float(ii.get(add_var)) + amount)
			if ii.has_signal("inventory_changed"):
				ii.inventory_changed.emit()
		_refresh_equipment_balance()
		_refresh_equipment_catalog()
		_equip_toast("Bought %.0f %s — %s." % [amount, item.get("unit", "oz"), item["label"]])
		return

	# ── Buy an auto forklift (AGV) — docks beside the first automated line ──
	if item.get("type") == "agv":
		var why_agv := AutoForklift.buy(get_tree())
		if why_agv != "":
			_equip_toast(why_agv)
			return
		em.spend_money(item["price"])
		_refresh_equipment_balance()
		_refresh_equipment_catalog()
		_equip_toast("Auto forklift online — it'll run full pallets to the cooler and fetch empties.")
		return

	# ── Upgrade a bottling / canning line — swaps the machine in place, then the
	#    player re-places it (the new footprint is bigger) ──
	if item.get("type") == "packaging_line":
		var lt := int(item["line_type"])
		var new_tier := int(item["tier"])
		var line: PackagingLine = null
		for pl in get_tree().get_nodes_in_group("packaging_lines"):
			if pl is PackagingLine and pl.is_tiered() and pl.line_type_export == lt:
				line = pl
				break
		if line == null:
			_equip_toast("Go to the brewery to upgrade the %s line." % ("canning" if lt == PackagingLineSpec.CAN else "bottling"))
			return
		var why := line.upgrade_block_reason(new_tier)
		if why != "":
			_equip_toast(why)
			return
		em.spend_money(item["price"])
		line.apply_upgrade(new_tier)
		_on_close_pressed()
		var vmm_pl = get_node_or_null("/root/VesselMoveManager")
		if vmm_pl and vmm_pl.has_method("start_move"):
			get_tree().create_timer(0.1).timeout.connect(func() -> void:
				if is_instance_valid(line):
					vmm_pl.start_move(line))
		_equip_toast("Place your new %s." % PackagingLineSpec.get_tier(lt, new_tier)["name"])
		return

	# ── Build a bigger coolship / foeder for the Sour Warehouse ──
	if item.get("type") == "sour_vessel":
		var why := SourVesselSpec.block_reason(get_tree(), String(item["kind"]), int(item["size_bbl"]))
		if why != "":
			_equip_toast(why)
			return
		em.spend_money(item["price"])
		SourVesselSpec.build(get_tree(), String(item["kind"]), int(item["size_bbl"]))
		_refresh_equipment_balance()
		_refresh_equipment_catalog()
		_equip_toast("Your %d BBL %s is built in the Sour Warehouse." % [int(item["size_bbl"]), String(item["kind"]).replace("blend_tank", "blending tank")])
		return

	# ── Buy a NEW brewhouse — ADDITIVE (you keep the ones you already own) ──
	if item.get("type") == "brewhouse":
		em.spend_money(item["price"])
		var new_size := int(item["size_bbl"])
		var brewery = get_tree().current_scene.get_node_or_null("World/Brewery")
		if brewery == null:
			brewery = get_tree().current_scene
		var owned := get_tree().get_nodes_in_group("brewhouse_site").size()
		var site := Node2D.new()
		site.set_script(load("res://scripts/brewing/brewhouse_site.gd"))
		site.name = "BrewhouseSite%d" % (owned + 1)
		site.set("size_bbl", new_size)
		site.set("is_primary", false)
		site.set_meta("is_dynamic", true)
		site.position = Vector2(500.0, 650.0)     # temporary — player places it via move mode
		brewery.add_child(site)
		site.rebuild(new_size)                     # build now so its footprint exists for the ghost
		_on_close_pressed()                        # close the computer, then place it
		var vmm = get_node_or_null("/root/VesselMoveManager")
		if vmm and vmm.has_method("start_move"):
			get_tree().create_timer(0.1).timeout.connect(func() -> void:
				if is_instance_valid(site):
					var b = vmm.brewery_bounds() if vmm.has_method("brewery_bounds") else Rect2()
					vmm.start_move(site, b))
		_equip_toast("Place your new %d BBL brewhouse (%d-vessel)." % [new_size, BrewhouseLayout.count_for_size(new_size)])
		return

	# ── Buy the CO2 Tank — a one-off utility fixture, not a sized vessel ──
	if item.get("type") == "co2_tank":
		var co2_supply = get_node_or_null("/root/Co2Supply")
		if co2_supply != null and co2_supply.tank_placed:
			_equip_toast("You already have a CO2 Tank.")
			return
		em.spend_money(item["price"])
		var scene_root2 = get_tree().current_scene
		var brewery2 = scene_root2.get_node_or_null("World/Brewery")
		if brewery2 == null:
			brewery2 = scene_root2
		var default_pos := Vector2(60.0, 700.0)   # a default yard-ish spot; player repositions it
		var new_tank := VesselFactory.create_co2_tank(default_pos)
		brewery2.add_child(new_tank)
		if co2_supply != null:
			co2_supply.tank_placed = true
			co2_supply.tank_position = default_pos
		_on_close_pressed()
		var vmm2 = get_node_or_null("/root/VesselMoveManager")
		if vmm2 and vmm2.has_method("start_move"):
			get_tree().create_timer(0.1).timeout.connect(func() -> void:
				if is_instance_valid(new_tank):
					vmm2.start_move(new_tank))
		_equip_toast("CO2 Tank placed — pick a spot for it outside.")
		return

	if item.get("type") == "beer_rack":
		em.spend_money(item["price"])
		var floor_node = get_tree().current_scene.get_node_or_null("World/Brewery")
		var rack := BeerRack.buy(floor_node if floor_node else get_tree().current_scene, Vector2(500.0, 650.0))
		_on_close_pressed()
		get_tree().create_timer(0.1).timeout.connect(func() -> void:
			if is_instance_valid(rack):
				get_node("/root/VesselMoveManager").start_move(rack))
		_equip_toast("Pick a spot for your barrel rack.")
		return

	# Deduct cost
	em.spend_money(item["price"])

	# Spawn the vessel
	var scene_root = get_tree().current_scene
	var brewery = scene_root.get_node_or_null("World/Brewery")
	if brewery == null:
		brewery = scene_root  # fallback

	var new_vessel: StaticBody2D
	var default_name: String

	if item["type"] == "swing_panel":
		# Swing panels use the two-step placement flow via SwingPanelPlacer.
		# Close the computer menu first, then kick off placement.
		var pathways: int = item.get("pathway_count", 2)
		_on_close_pressed()
		var placer = get_node_or_null("/root/SwingPanelPlacer")
		if placer:
			placer.begin_placement(pathways, true)  # from_shop=true: skip inventory check
		else:
			# Fallback: spawn directly at a default position if placer isn't autoloaded yet.
			var packed := load("res://scenes/brewing/swing_panel.tscn") as PackedScene
			if packed:
				var sp := packed.instantiate() as StaticBody2D
				sp.set("pathway_count", pathways)
				sp.set("panel_name", "Swing Panel")
				sp.global_position = Vector2(200, 700)
				brewery.add_child(sp)
				_equip_toast("Swing Panel placed!\nAdd SwingPanelPlacer as an Autoload for the full placement flow.")
		return

	if item["type"] == "fermentor":
		var new_id = VesselFactory.next_fermentor_id(get_tree())
		var default_pos = Vector2(105 + (new_id - 1) * 100, 380)
		new_vessel = VesselFactory.create_fermentor(new_id, item["capacity_bbl"], default_pos, item.get("dims", {}))
		default_name = "FV %d" % new_id
	else:
		var new_id = VesselFactory.next_bright_tank_id(get_tree())
		var default_pos = Vector2(110 + (new_id - 1) * 120, 550)
		new_vessel = VesselFactory.create_bright_tank(new_id, item["capacity_bbl"], default_pos, item.get("dims", {}))
		default_name = "BBT %d" % new_id

	brewery.add_child(new_vessel)

	# Show naming popup before starting move mode
	_open_vessel_name_popup(new_vessel, default_name, item["label"], item["type"] == "bright_tank")

func _open_vessel_name_popup(vessel: StaticBody2D, default_name: String,
		item_label: String, is_bbt: bool = false) -> void:

	var layer := CanvasLayer.new()
	layer.name = "VesselNamePopup"
	layer.layer = 92
	layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.04, 0.03, 0.85)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)

	var panel_h: float = 200.0
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, panel_h)
	panel.anchor_left = 0.5; panel.anchor_right = 0.5
	panel.anchor_top = 0.5; panel.anchor_bottom = 0.5
	panel.offset_left = -220; panel.offset_right = 220
	panel.offset_top = -panel_h / 2.0; panel.offset_bottom = panel_h / 2.0
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "New %s" % item_label
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var name_hint := Label.new()
	name_hint.text = "Leave blank to use the default name"
	name_hint.add_theme_font_size_override("font_size", 11)
	name_hint.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
	name_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(name_hint)

	if is_bbt:
		var keg_note := Label.new()
		keg_note.text = "Keg Loading Zone included (placed south)"
		keg_note.add_theme_font_size_override("font_size", 11)
		keg_note.add_theme_color_override("font_color", Color(0.4, 0.85, 0.5))
		keg_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(keg_note)

	var line_edit := LineEdit.new()
	line_edit.placeholder_text = default_name
	line_edit.max_length = 24
	line_edit.custom_minimum_size = Vector2(0, 36)
	vbox.add_child(line_edit)

	# ── Confirm / Skip ───────────────────────────────────────────────────────
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var captured_vessel := vessel

	var _start_move_fn := func() -> void:
		var vmm := get_node_or_null("/root/VesselMoveManager")
		if vmm == null:
			return
		# BBTs always get a kegging zone spawned south when placed.
		if is_bbt:
			var c_vessel := captured_vessel
			vmm.vessel_moved.connect(
				func(moved: Node2D) -> void:
					if is_instance_valid(moved) and moved == c_vessel:
						_spawn_kegging_zone(moved, "south"),
				CONNECT_ONE_SHOT
			)
		get_tree().create_timer(0.1).timeout.connect(func() -> void:
			if is_instance_valid(captured_vessel):
				vmm.start_move(captured_vessel)
		)
	var confirm_btn := Button.new()
	confirm_btn.text = "Confirm"
	confirm_btn.custom_minimum_size = Vector2(120, 34)
	confirm_btn.pressed.connect(func() -> void:
		var custom := line_edit.text.strip_edges()
		if custom != "":
			captured_vessel.set("custom_name", custom)
			var lbl := captured_vessel.get_node_or_null("Label")
			if lbl:
				lbl.text = custom
		layer.queue_free()
		_on_close_pressed()
		_start_move_fn.call()
	)
	btn_row.add_child(confirm_btn)

	var skip_btn := Button.new()
	skip_btn.text = "Skip"
	skip_btn.custom_minimum_size = Vector2(120, 34)
	skip_btn.pressed.connect(func() -> void:
		layer.queue_free()
		_on_close_pressed()
		_start_move_fn.call()
	)
	btn_row.add_child(skip_btn)

	get_tree().current_scene.add_child(layer)
	line_edit.grab_focus()


## Ensure a freshly-bought BBT owns its single front-welded keg loading zone.
## Idempotent: KegPalletStation.ensure_for adopts an existing zone or spawns one,
## so calling this after the tank's own _ready never creates a duplicate. `dir` is
## unused now — the zone always welds to the tank's front (default south).
func _spawn_kegging_zone(bbt: Node2D, _dir: String = "south") -> void:
	if bbt == null or not is_instance_valid(bbt):
		return
	KegPalletStation.ensure_for(bbt)

func _equip_toast(msg: String) -> void:
	var toast := Label.new()
	toast.text = msg
	toast.add_theme_font_size_override("font_size", 20)
	toast.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	toast.position = Vector2(get_viewport().get_visible_rect().size.x / 2.0 - 160, 80)
	add_child(toast)
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(toast): toast.queue_free()
	)

# --- Tab 5: Farming Inventory ----------------------------------------------
func _build_farming_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Farming Inventory"
	tabs.add_child(page)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	# (12-11) Where the seeds come from — the player couldn't find it.
	var shop_btn := Button.new()
	shop_btn.text = "🛒 Buy seeds, hop rhizomes & fertilizer → Order tab"
	shop_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	shop_btn.pressed.connect(func():
		var sp = tabs.get_node_or_null("Supplies")
		if sp:
			tabs.current_tab = sp.get_index())
	col.add_child(shop_btn)

	# ── Weather & 5-day forecast ──
	var weather_title := Label.new()
	weather_title.text = "Weather"
	weather_title.add_theme_font_size_override("font_size", 18)
	col.add_child(weather_title)

	weather_today_label = Label.new()
	weather_today_label.add_theme_font_size_override("font_size", 14)
	col.add_child(weather_today_label)

	var forecast_caption := Label.new()
	forecast_caption.text = "5-Day Forecast"
	forecast_caption.add_theme_color_override("font_color", Color(0.7, 0.75, 0.7))
	col.add_child(forecast_caption)

	weather_forecast_list = HBoxContainer.new()
	weather_forecast_list.add_theme_constant_override("separation", 10)
	col.add_child(weather_forecast_list)

	# ── Currently growing ──
	var crops_title := Label.new()
	crops_title.text = "Currently Growing"
	crops_title.add_theme_font_size_override("font_size", 18)
	col.add_child(crops_title)

	farming_crops_list = VBoxContainer.new()
	col.add_child(farming_crops_list)

	# ── Malt allocation plan ──
	var alloc_title := Label.new()
	alloc_title.text = "Barley Malt Allocation Plan"
	alloc_title.add_theme_font_size_override("font_size", 18)
	col.add_child(alloc_title)

	var alloc_note := Label.new()
	alloc_note.text = "Wheat and Rye come from separate crops. Split your barley yield across any base/crystal/roasted/specialty malt below."
	alloc_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	alloc_note.custom_minimum_size = Vector2(600, 0)
	col.add_child(alloc_note)

	malt_alloc_container = VBoxContainer.new()
	col.add_child(malt_alloc_container)

	var row_btn := HBoxContainer.new()
	col.add_child(row_btn)

	var add_btn := Button.new()
	add_btn.text = "+ Add Malt Type"
	add_btn.pressed.connect(_add_malt_alloc_row_prompt)
	row_btn.add_child(add_btn)

	malt_alloc_total_label = Label.new()
	malt_alloc_total_label.add_theme_font_size_override("font_size", 14)
	row_btn.add_child(malt_alloc_total_label)


func _refresh_forecast() -> void:
	if weather_today_label == null or weather_forecast_list == null:
		return
	var wm = get_node_or_null("/root/WeatherManager")
	if wm == null:
		weather_today_label.text = "Weather data unavailable."
		return

	weather_today_label.text = "Today: %s %s   •   Air %.0f°F   •   Ground water %.0f°F" % [
		wm.condition_icon(), wm.condition_name(),
		wm.current_air_temp_f(), wm.ground_water_temp_f(),
	]

	for c in weather_forecast_list.get_children():
		c.queue_free()
	for entry in wm.forecast:
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 2)
		card.custom_minimum_size = Vector2(96, 0)
		weather_forecast_list.add_child(card)

		var day_lbl := Label.new()
		day_lbl.text = "+%dd" % int(entry.get("days_ahead", 0))
		day_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
		day_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(day_lbl)

		var cond := int(entry.get("condition", 1))
		var icon_lbl := Label.new()
		icon_lbl.text = "%s %s" % [wm.condition_icon(cond), wm.condition_name(cond)]
		icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(icon_lbl)

		var air_lbl := Label.new()
		air_lbl.text = "Air %.0f°F" % float(entry.get("air_temp_f", 0.0))
		air_lbl.add_theme_font_size_override("font_size", 11)
		air_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(air_lbl)

		var gw_lbl := Label.new()
		gw_lbl.text = "Water %.0f°F" % float(entry.get("ground_water_f", 0.0))
		gw_lbl.add_theme_font_size_override("font_size", 11)
		gw_lbl.add_theme_color_override("font_color", Color(0.55, 0.7, 0.9))
		gw_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(gw_lbl)


func _refresh_farming() -> void:
	_refresh_forecast()
	if farming_crops_list == null: return

	# ── Clear & rebuild crops list ──
	for c in farming_crops_list.get_children():
		c.queue_free()
	var fp = get_node_or_null("/root/FarmingPlan")
	if fp == null: return

	for i in range(fp.growing_crops.size()):
		var crop = fp.growing_crops[i]
		var row := HBoxContainer.new()
		farming_crops_list.add_child(row)

		var label := Label.new()
		label.text = "%s ×%d → est. %.1f lbs  (harvest M%d / D%d)" % [
			crop.get("crop_name", "?"),
			crop.get("plant_count", 0),
			crop.get("estimated_yield_lbs", 0.0),
			crop.get("harvest_month", 0),
			crop.get("harvest_day", 0),
		]
		label.custom_minimum_size = Vector2(500, 0)
		row.add_child(label)

		# If this is a barley crop, show the estimated malt breakdown
		if String(crop.get("crop_name", "")).to_lower().find("barley") >= 0:
			var breakdown: Dictionary = fp.estimated_malt_breakdown(crop.get("estimated_yield_lbs", 0.0))
			var summary_parts = []
			for key in breakdown.keys():
				summary_parts.append("%s %.0f lb" % [key, breakdown[key]])
			var bd_label := Label.new()
			bd_label.text = "  ↳ " + ", ".join(summary_parts)
			bd_label.add_theme_color_override("font_color", Color(0.75, 0.9, 0.75))
			farming_crops_list.add_child(bd_label)

		# If this is a hop crop, show its best growing season.
		var cn := String(crop.get("crop_name", ""))
		if cn.to_lower().find("hop") >= 0:
			var variety := cn.replace(" hops", "").replace(" Hops", "").strip_edges()
			var season_txt := HopDatabase.best_season_text(variety)
			if season_txt != "—":
				var s_label := Label.new()
				s_label.text = "  ↳ Best season: %s" % season_txt
				s_label.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
				farming_crops_list.add_child(s_label)

		# "Add harvest day to calendar" button
		var cal_btn := Button.new()
		cal_btn.text = "+ Calendar"
		var idx_capture = i
		cal_btn.pressed.connect(func():
			var cal = get_node_or_null("/root/CalendarEvents")
			if cal:
				cal.add_event(CalendarEvents.EventType.HARVEST,
					"Harvest: %s" % crop.get("crop_name", ""),
					int(crop.get("harvest_month", 0)),
					int(crop.get("harvest_day", 0)),
					-1,
					"Est. %.1f lbs" % crop.get("estimated_yield_lbs", 0.0))
		)
		row.add_child(cal_btn)

		var rm_btn := Button.new()
		rm_btn.text = "Remove"
		var j = i
		rm_btn.pressed.connect(func(): fp.remove_crop(j))
		row.add_child(rm_btn)

	# ── Rebuild allocation rows ──
	if malt_alloc_container == null: return
	for c in malt_alloc_container.get_children():
		c.queue_free()
	_alloc_rows.clear()

	for key in fp.malt_allocation.keys():
		_add_malt_alloc_row_ui(key, fp.malt_allocation[key])
	_update_alloc_total()


func _add_malt_alloc_row_ui(grain_name: String, pct: float) -> void:
	var row := HBoxContainer.new()
	malt_alloc_container.add_child(row)

	var lbl := Label.new()
	lbl.text = grain_name
	lbl.custom_minimum_size = Vector2(220, 0)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = pct
	slider.custom_minimum_size = Vector2(300, 0)
	row.add_child(slider)

	var pct_label := Label.new()
	pct_label.text = "%d %%" % int(pct)
	pct_label.custom_minimum_size = Vector2(60, 0)
	row.add_child(pct_label)

	var rm := Button.new()
	rm.text = "Remove"
	row.add_child(rm)

	slider.value_changed.connect(func(v):
		pct_label.text = "%d %%" % int(v)
		var fp = get_node_or_null("/root/FarmingPlan")
		if fp: fp.malt_allocation[grain_name] = v
		_update_alloc_total()
	)
	rm.pressed.connect(func():
		var fp = get_node_or_null("/root/FarmingPlan")
		if fp: fp.remove_allocation(grain_name)
	)
	_alloc_rows.append({"row": row, "slider": slider, "label": pct_label, "name": grain_name})


func _add_malt_alloc_row_prompt() -> void:
	# Popup a little dropdown to pick which malt to add.
	var popup := AcceptDialog.new()
	popup.title = "Add Malt Allocation"
	var v := VBoxContainer.new()
	var dd := OptionButton.new()
	for t in FarmingPlan.allowed_malt_targets():
		dd.add_item(t)
	v.add_child(dd)
	popup.add_child(v)
	popup.confirmed.connect(func():
		var alloc_name = dd.get_item_text(dd.selected)
		var fp = get_node_or_null("/root/FarmingPlan")
		if fp and not fp.malt_allocation.has(alloc_name):
			fp.set_allocation(alloc_name, 5.0)
	)
	add_child(popup)
	popup.popup_centered(Vector2(360, 140))


func _update_alloc_total() -> void:
	if malt_alloc_total_label == null: return
	var fp = get_node_or_null("/root/FarmingPlan")
	if fp == null: return
	var tot = fp.total_allocation_pct()
	var color = Color(0.6, 1.0, 0.6) if abs(tot - 100.0) < 0.5 else Color(1.0, 0.6, 0.4)
	malt_alloc_total_label.text = "Total: %d %%" % int(tot)
	malt_alloc_total_label.add_theme_color_override("font_color", color)


# --- Tab 6: Calendar -------------------------------------------------------
func _build_calendar_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Calendar"
	tabs.add_child(page)

	# ── Scrollable wrapper so everything fits ──
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)

	var title := Label.new()
	title.text = "Calendar"
	title.add_theme_font_size_override("font_size", 20)
	col.add_child(title)

	var note := Label.new()
	note.text = "13 months x 28 days (Sol between June & July). Last day = big party."
	note.add_theme_color_override("font_color", Color(0.75, 0.7, 0.55))
	col.add_child(note)

	NextFestStrip.add_to(col)

	# ══════════════════════════════════════════════════════════════════════
	#  MONTHLY GRID — 7 columns (Mon-Sun) x 4 rows = 28 days
	# ══════════════════════════════════════════════════════════════════════
	var grid_section := VBoxContainer.new()
	grid_section.add_theme_constant_override("separation", 4)
	col.add_child(grid_section)

	# Nav row: < Month Name, Year >
	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 12)
	grid_section.add_child(nav_row)

	var prev_btn := Button.new()
	prev_btn.text = "<"
	prev_btn.custom_minimum_size = Vector2(36, 32)
	prev_btn.pressed.connect(_calendar_grid_prev_month)
	nav_row.add_child(prev_btn)

	calendar_month_label = Label.new()
	calendar_month_label.add_theme_font_size_override("font_size", 18)
	calendar_month_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.65))
	calendar_month_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	calendar_month_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav_row.add_child(calendar_month_label)

	var next_btn := Button.new()
	next_btn.text = ">"
	next_btn.custom_minimum_size = Vector2(36, 32)
	next_btn.pressed.connect(_calendar_grid_next_month)
	nav_row.add_child(next_btn)

	var today_btn := Button.new()
	today_btn.text = "Today"
	today_btn.custom_minimum_size = Vector2(64, 32)
	today_btn.pressed.connect(_calendar_grid_go_today)
	nav_row.add_child(today_btn)


	# Day-of-week headers
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 4)
	grid_section.add_child(header_row)
	for day_name in ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]:
		var lbl := Label.new()
		lbl.text = day_name
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		lbl.custom_minimum_size = Vector2(100, 20)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header_row.add_child(lbl)

	# The 7x4 grid of day cells
	calendar_grid_container = GridContainer.new()
	calendar_grid_container.columns = 7
	calendar_grid_container.add_theme_constant_override("h_separation", 4)
	calendar_grid_container.add_theme_constant_override("v_separation", 4)
	grid_section.add_child(calendar_grid_container)

	# Initialize to the current month
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		calendar_month_nav_month = tm.month
		calendar_month_nav_year = tm.year
	else:
		calendar_month_nav_month = 1
		calendar_month_nav_year = 1
	_refresh_calendar_grid()

	# ══════════════════════════════════════════════════════════════════════
	#  CUPS & FESTS
	# ══════════════════════════════════════════════════════════════════════
	var fest_title := Label.new()
	fest_title.text = "\nCUPs & FESTs"
	fest_title.add_theme_font_size_override("font_size", 16)
	col.add_child(fest_title)

	var fest_list := ItemList.new()
	fest_list.custom_minimum_size = Vector2(0, 120)
	col.add_child(fest_list)
	for e in CupsFestsDatabase.all_events():
		var kind = "CUP" if e.kind == CupsFestsDatabase.Kind.CUP else "FEST"
		fest_list.add_item("[%s] %s — %s  (M%d / D%d)" % [kind, e.season, e.event_name, e.month, e.day])

	var add_fest_btn := Button.new()
	add_fest_btn.text = "+ Add Selected to My Calendar"
	add_fest_btn.pressed.connect(func():
		var sel = fest_list.get_selected_items()
		if sel.is_empty(): return
		var ev = CupsFestsDatabase.all_events()[sel[0]]
		var cal = get_node_or_null("/root/CalendarEvents")
		if cal:
			var t = CalendarEvents.EventType.FEST if ev.kind == CupsFestsDatabase.Kind.FEST else CalendarEvents.EventType.CUP
			cal.add_event(t, ev.event_name, ev.month, ev.day, -1, ev.season)
	)
	col.add_child(add_fest_btn)

	# ══════════════════════════════════════════════════════════════════════
	#  SCHEDULE AN EVENT
	# ══════════════════════════════════════════════════════════════════════
	var custom_title := Label.new()
	custom_title.text = "\nSchedule an Event"
	custom_title.add_theme_font_size_override("font_size", 16)
	col.add_child(custom_title)

	var input_row := HBoxContainer.new()
	col.add_child(input_row)

	var kind_dd := OptionButton.new()
	for k in ["Brew Day", "Harvest", "Dry Hop", "Filter", "Bottle Release", "Water Crop", "Yeast Harvest", "Custom"]:
		kind_dd.add_item(k)
	input_row.add_child(kind_dd)

	var title_edit := LineEdit.new()
	title_edit.placeholder_text = "Title"
	title_edit.custom_minimum_size = Vector2(200, 0)
	input_row.add_child(title_edit)

	var month_spin := SpinBox.new()
	month_spin.min_value = 1; month_spin.max_value = 13; month_spin.value = 1
	month_spin.prefix = "M"
	input_row.add_child(month_spin)

	var day_spin := SpinBox.new()
	day_spin.min_value = 1; day_spin.max_value = 28; day_spin.value = 1
	day_spin.prefix = "D"
	input_row.add_child(day_spin)

	var add_btn := Button.new()
	add_btn.text = "+ Add to Calendar"
	input_row.add_child(add_btn)

	add_btn.pressed.connect(func():
		var cal = get_node_or_null("/root/CalendarEvents")
		if cal == null: return
		var type_map = [
			CalendarEvents.EventType.BREW_DAY,
			CalendarEvents.EventType.HARVEST,
			CalendarEvents.EventType.DRY_HOP,
			CalendarEvents.EventType.FILTER,
			CalendarEvents.EventType.BOTTLE_RELEASE,
			CalendarEvents.EventType.WATER_CROP,
			CalendarEvents.EventType.YEAST_HARVEST,
			CalendarEvents.EventType.CUSTOM,
		]
		var t = type_map[kind_dd.selected]
		var titletxt = title_edit.text if title_edit.text != "" else kind_dd.get_item_text(kind_dd.selected)
		cal.add_event(t, titletxt, int(month_spin.value), int(day_spin.value))
	)

	# ══════════════════════════════════════════════════════════════════════
	#  MY EVENTS LIST
	# ══════════════════════════════════════════════════════════════════════
	var events_title := Label.new()
	events_title.text = "\nMy Events"
	events_title.add_theme_font_size_override("font_size", 16)
	col.add_child(events_title)

	calendar_events_list = VBoxContainer.new()
	col.add_child(calendar_events_list)


# ── Monthly Grid helpers ──────────────────────────────────────────────────
func _calendar_grid_prev_month() -> void:
	calendar_month_nav_month -= 1
	if calendar_month_nav_month < 1:
		calendar_month_nav_month = TimeManager.MONTHS_PER_YEAR
		calendar_month_nav_year -= 1
		if calendar_month_nav_year < 1:
			calendar_month_nav_year = 1
			calendar_month_nav_month = 1
	_refresh_calendar_grid()

func _calendar_grid_next_month() -> void:
	calendar_month_nav_month += 1
	if calendar_month_nav_month > TimeManager.MONTHS_PER_YEAR:
		calendar_month_nav_month = 1
		calendar_month_nav_year += 1
	_refresh_calendar_grid()

func _calendar_grid_go_today() -> void:
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		calendar_month_nav_month = tm.month
		calendar_month_nav_year = tm.year
	_refresh_calendar_grid()


## Rebuilds the 7x4 day grid for the currently navigated month.
func _refresh_calendar_grid() -> void:
	if calendar_grid_container == null:
		return

	# Clear old cells
	for c in calendar_grid_container.get_children():
		c.queue_free()

	# Update month title
	var m = calendar_month_nav_month
	var y = calendar_month_nav_year
	if calendar_month_label:
		var mname = TimeManager.MONTH_NAMES[m - 1] if m >= 1 and m <= TimeManager.MONTH_NAMES.size() else "?"
		calendar_month_label.text = "%s, Year %d" % [mname, y]

	# Get today's info
	var tm = get_node_or_null("/root/TimeManager")
	var today_day: int = tm.day if tm else -1
	var today_month: int = tm.month if tm else -1
	var today_year: int = tm.year if tm else -1

	# Gather events for this month
	var cal = get_node_or_null("/root/CalendarEvents")
	var events_by_day: Dictionary = {}   # day_number -> Array of event titles
	if cal:
		for ev in cal.events:
			var ev_month = ev.get("month", 0)
			var ev_year = ev.get("year", 0)
			if ev_month == m and (ev_year == y or ev_year <= 0):
				var d = ev.get("day", 0)
				if not events_by_day.has(d):
					events_by_day[d] = []
				events_by_day[d].append(ev.get("title", "Event"))

	# Inject the monthly FEST competitions (CupsFestsDatabase) + a "you host!" tag
	# on any FEST the player won last year and hosts this year.
	var fest_days: Dictionary = {}
	var ft = get_node_or_null("/root/FlagshipTracker")
	var hosting: Array = ft.hosting_this_year() if ft and ft.has_method("hosting_this_year") else []
	for fest in CupsFestsDatabase.all_fests():
		if fest.month == m:
			fest_days[fest.day] = true
			if not events_by_day.has(fest.day):
				events_by_day[fest.day] = []
			var fest_label: String = "🍺 " + fest.event_name
			var fh = get_node_or_null("/root/FestHosts")
			if fest.event_name in hosting or (fh and fh.player_hosts(fest.event_name)):
				fest_label += " (you host!)"
			elif fh:
				fest_label += " @ " + str(fh.host_label(fest.event_name))
			events_by_day[fest.day].append(fest_label)

	# Inject prestige CUPs (award shows) from CupsFestsDatabase.
	var cup_days: Dictionary = {}
	for cup in CupsFestsDatabase.all_cups():
		if cup.month == m:
			cup_days[cup.day] = true
			if not events_by_day.has(cup.day):
				events_by_day[cup.day] = []
			events_by_day[cup.day].append("🏆 " + cup.event_name)

	# Build 28 day cells (4 rows x 7 columns)
	for d in range(1, TimeManager.DAYS_PER_MONTH + 1):
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(100, 64)

		# Determine colours
		var is_today = (d == today_day and m == today_month and y == today_year)
		var is_weekend = ((d - 1) % 7 >= 5)
		var has_events = events_by_day.has(d)

		# Style the cell background using a StyleBoxFlat
		var style := StyleBoxFlat.new()
		if is_today:
			style.bg_color = Color(0.35, 0.55, 0.35, 0.9)   # green highlight for today
		elif fest_days.has(d):
			style.bg_color = Color(0.45, 0.38, 0.12, 0.85)  # gold for FEST competition days
		elif cup_days.has(d):
			style.bg_color = Color(0.32, 0.22, 0.42, 0.8)   # purple for prestige CUP days
		elif has_events:
			style.bg_color = Color(0.30, 0.30, 0.45, 0.7)   # blue-ish for days with events
		elif is_weekend:
			style.bg_color = Color(0.18, 0.15, 0.12, 0.6)   # dimmer weekend
		else:
			style.bg_color = Color(0.14, 0.13, 0.11, 0.5)   # normal day
		style.set_corner_radius_all(4)
		cell.add_theme_stylebox_override("panel", style)

		var inner := VBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		cell.add_child(inner)

		# Day number
		var day_lbl := Label.new()
		day_lbl.text = str(d)
		day_lbl.add_theme_font_size_override("font_size", 14 if is_today else 12)
		if is_today:
			day_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 0.8))
		elif is_weekend:
			day_lbl.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		else:
			day_lbl.add_theme_color_override("font_color", Color(0.85, 0.82, 0.72))
		inner.add_child(day_lbl)

		# Event markers (show up to 2 event names, then "..." if more)
		if has_events:
			var ev_list: Array = events_by_day[d]
			var show_count = mini(ev_list.size(), 2)
			for i in range(show_count):
				var ev_lbl := Label.new()
				var ev_text: String = ev_list[i]
				# Truncate long names
				if ev_text.length() > 12:
					ev_text = ev_text.substr(0, 11) + ".."
				ev_lbl.text = ev_text
				ev_lbl.add_theme_font_size_override("font_size", 9)
				ev_lbl.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
				ev_lbl.clip_text = true
				ev_lbl.custom_minimum_size = Vector2(90, 0)
				inner.add_child(ev_lbl)
			if ev_list.size() > 2:
				var more := Label.new()
				more.text = "+%d more" % (ev_list.size() - 2)
				more.add_theme_font_size_override("font_size", 8)
				more.add_theme_color_override("font_color", Color(0.55, 0.65, 0.8))
				inner.add_child(more)

		calendar_grid_container.add_child(cell)


func _refresh_calendar() -> void:
	_refresh_calendar_grid()   # also refresh the monthly grid when events change
	if calendar_events_list == null: return
	for c in calendar_events_list.get_children():
		c.queue_free()
	var cal = get_node_or_null("/root/CalendarEvents")
	if cal == null: return
	for i in range(cal.events.size()):
		var ev = cal.events[i]
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = "[%s] %s — %s" % [CalendarEvents.type_name(ev.get("type", -1)),
			ev.get("title", ""), CalendarEvents.format_date(ev)]
		lbl.custom_minimum_size = Vector2(600, 0)
		row.add_child(lbl)
		var rm := Button.new()
		rm.text = "X"
		var idx_capture = i
		rm.pressed.connect(func(): cal.remove_event(idx_capture))
		row.add_child(rm)
		calendar_events_list.add_child(row)


# --- Tab 8: Brew Log -------------------------------------------------------
func _build_brew_log_tab() -> void:
	var page := VBoxContainer.new()
	page.name = "Brew Log"
	tabs.add_child(page)

	var title := Label.new()
	title.text = "Brew Log"
	title.add_theme_font_size_override("font_size", 20)
	page.add_child(title)

	# ── Summary stats row ──
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 24)
	page.add_child(stats_row)

	brew_log_total_label = Label.new()
	brew_log_total_label.text = "Total Brews: 0"
	brew_log_total_label.add_theme_font_size_override("font_size", 14)
	brew_log_total_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	stats_row.add_child(brew_log_total_label)

	brew_log_revenue_label = Label.new()
	brew_log_revenue_label.text = "Total Revenue: $0"
	brew_log_revenue_label.add_theme_font_size_override("font_size", 14)
	brew_log_revenue_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	stats_row.add_child(brew_log_revenue_label)

	# ── Column headers ──
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 4)
	page.add_child(header_row)

	var headers: Array = [
		{"text": "Date",    "width": 120},
		{"text": "ID",      "width": 40},
		{"text": "Beer",    "width": 150},
		{"text": "Status",  "width": 90},
		{"text": "TTB",     "width": 50},
		{"text": "ABV",     "width": 60},
		{"text": "IBU",     "width": 50},
		{"text": "BBL",     "width": 60},
		{"text": "Revenue", "width": 80},
		{"text": "Reads",   "width": 60},
		{"text": "Salt ppm", "width": 70},
		{"text": "Score",   "width": 50},
	]
	for h in headers:
		var lbl := Label.new()
		lbl.text = h["text"]
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.55, 0.52, 0.45))
		lbl.custom_minimum_size = Vector2(h["width"], 0)
		header_row.add_child(lbl)

	var header_sep := HSeparator.new()
	page.add_child(header_sep)

	# ── Scrollable brew list ──
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	brew_log_list_container = VBoxContainer.new()
	brew_log_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brew_log_list_container.add_theme_constant_override("separation", 2)
	scroll.add_child(brew_log_list_container)


## Safe numeric coercion for dictionary/save values that may come back as a
## float, int, bool, or String. Avoids "Nonexistent 'float' constructor" crashes
## when a numeric field was stored as text. Returns `default` if unparseable.
static func _to_num(v, default: float = 0.0) -> float:
	if v is float or v is int:
		return float(v)
	if v is bool:
		return 1.0 if v else 0.0
	if v is String and v.is_valid_float():
		return v.to_float()
	return default


func _refresh_brew_log() -> void:
	if brew_log_list_container == null:
		return

	# Clear existing rows
	for c in brew_log_list_container.get_children():
		c.queue_free()

	var bl = get_node_or_null("/root/BrewLog")
	if bl == null:
		var empty := Label.new()
		empty.text = "\nNo Brew Log available.\nAdd BrewLog to Project > Autoload."
		empty.add_theme_color_override("font_color", Color(0.7, 0.5, 0.4))
		brew_log_list_container.add_child(empty)
		return

	# Update summary stats
	if brew_log_total_label:
		brew_log_total_label.text = "Total Brews: %d" % bl.all_brews.size()
	if brew_log_revenue_label:
		brew_log_revenue_label.text = "Total Revenue: $%.0f" % bl.get_total_revenue()

	if bl.all_brews.is_empty():
		var empty := Label.new()
		empty.text = "\nNo brews yet. Start a brew at the brewhouse!"
		empty.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		brew_log_list_container.add_child(empty)
		return

	# Build rows — newest first
	var brews_sorted: Array = bl.all_brews.duplicate()
	brews_sorted.reverse()

	for batch in brews_sorted:
		# Wrap row in a Button so the player can click to view batch details
		var row_btn := Button.new()
		row_btn.flat = true
		row_btn.custom_minimum_size = Vector2(0, 28)
		row_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		brew_log_list_container.add_child(row_btn)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_btn.add_child(row)

		# Date
		_add_brew_log_cell(row, batch.get("brew_date", "???"), 120, Color(0.75, 0.72, 0.65))

		# Brew ID
		_add_brew_log_cell(row, "#%d" % batch.get("brew_id", 0), 40, Color(0.9, 0.85, 0.7))

		# Beer Name
		_add_brew_log_cell(row, batch.get("beer_name", "Unknown"), 150, Color(0.9, 0.88, 0.8))

		# Status — colour-coded
		var status: String = batch.get("status", "?")
		var status_color: Color = Color(0.7, 0.65, 0.55)
		match status:
			"Fermenting":
				status_color = Color(0.95, 0.7, 0.2)
			"D-Rest":
				status_color = Color(0.95, 0.7, 0.2)
			"Conditioning", "In Barrels":
				status_color = Color(0.4, 0.7, 1.0)
			"Ready":
				status_color = Color(0.4, 0.85, 0.4)
			"Packaged":
				status_color = Color(0.3, 0.85, 0.3)
			"On Tap":
				status_color = Color(0.9, 0.4, 0.9)
			"Sold Out":
				status_color = Color(0.5, 0.5, 0.5)
		_add_brew_log_cell(row, status, 90, status_color)

		# True to Brand
		var ttb: float = _to_num(batch.get("true_to_brand", 0.0))
		_add_brew_log_cell(row, "%.0f" % ttb if ttb > 0.0 else "--", 50, Color(0.8, 0.78, 0.7))

		# ABV
		var abv: float = _to_num(batch.get("current_abv", 0.0))
		_add_brew_log_cell(row, "%.1f%%" % abv if abv > 0.0 else "--", 60, Color(0.8, 0.78, 0.7))

		# IBUs
		var ibus: float = _to_num(batch.get("ibus", 0.0))
		_add_brew_log_cell(row, "%.0f" % ibus if ibus > 0.0 else "--", 50, Color(0.8, 0.78, 0.7))

		# BBL Packaged
		var pkg_bbl: float = _to_num(batch.get("packaged_bbl", 0.0))
		_add_brew_log_cell(row, "%.2f" % pkg_bbl if pkg_bbl > 0.0 else "--", 60, Color(0.8, 0.78, 0.7))

		# Revenue
		var rev: float = _to_num(batch.get("total_revenue", 0.0))
		_add_brew_log_cell(row, "$%.0f" % rev if rev > 0.0 else "--", 80, Color(0.7, 0.85, 0.7) if rev > 0.0 else Color(0.6, 0.55, 0.45))

		# Tank reads count indicator
		var reads: Array = batch.get("tank_reads", [])
		var reads_text: String = "%d reads" % reads.size() if reads.size() > 0 else ""
		_add_brew_log_cell(row, reads_text, 60, Color(0.5, 0.7, 0.85))

		# What was in the water, and how the beer turned out
		_add_brew_log_cell(row, BrewSalts.log_ppm(batch) if not SourFinish.applies(str(batch.get("style", ""))) else BrewSalts.log_amount(batch), 70, Color(0.75, 0.88, 1.0))
		var taste: Dictionary = batch.get("first_taste", {})
		_add_brew_log_cell(row, "%.1f" % _to_num(taste["score"]) if taste.has("score") else "--", 50, Color(0.9, 0.85, 0.7))

		# Connect click to open batch detail with fermentation curve
		var batch_ref = batch
		row_btn.pressed.connect(func(): _open_brew_log_detail(batch_ref))

		# Thin separator between rows
		var row_sep := HSeparator.new()
		brew_log_list_container.add_child(row_sep)


## Helper: add a single cell to a brew log row
func _add_brew_log_cell(row: HBoxContainer, text: String, width: float, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", color)
	lbl.custom_minimum_size = Vector2(width, 0)
	lbl.clip_text = true
	row.add_child(lbl)


# --- Tab 9: Email ----------------------------------------------------------
func _build_email_tab() -> void:
	var page := HBoxContainer.new()
	page.name = "Email"
	tabs.add_child(page)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(340, 0)
	page.add_child(left)
	var mail := Button.new()
	mail.text = "📧  Today's delivery orders"
	mail.custom_minimum_size = Vector2(0, 40)
	mail.pressed.connect(DeliveryMail.open.bind(self))
	left.add_child(mail)
	var left_title := Label.new()
	left_title.text = "Contacts"
	left_title.add_theme_font_size_override("font_size", 18)
	left.add_child(left_title)

	npc_list = ItemList.new()
	npc_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(npc_list)
	npc_list.item_selected.connect(_on_npc_selected)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(right)

	npc_detail_label = Label.new()
	npc_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	npc_detail_label.custom_minimum_size = Vector2(400, 80)
	right.add_child(npc_detail_label)

	var send_btn := Button.new()
	send_btn.text = "✉  Send Collaboration Invite"
	send_btn.custom_minimum_size = Vector2(260, 40)
	send_btn.pressed.connect(_on_send_invite)
	right.add_child(send_btn)


func _refresh_npcs() -> void:
	if npc_list == null: return
	npc_list.clear()
	for n in NpcDirectory.all_npcs():
		npc_list.add_item("%s — %s" % [n.npc_name, n.borough if n.borough != "" else n.role])


func _on_npc_selected(index: int) -> void:
	var n: NpcDirectory.Npc = NpcDirectory.all_npcs()[index]
	npc_detail_label.text = "%s\n%s — %s\nBest beers: %s\n\n%s" % [
		n.npc_name, n.role, n.borough, n.best_beers, n.bio,
	]


func _on_send_invite() -> void:
	var sel = npc_list.get_selected_items()
	if sel.is_empty(): return
	var n: NpcDirectory.Npc = NpcDirectory.all_npcs()[sel[0]]
	var toast := Label.new()
	toast.text = "Collab invite sent to %s!" % n.name
	toast.add_theme_font_size_override("font_size", 20)
	toast.add_theme_color_override("font_color", Color(0.4, 1.0, 0.4))
	toast.position = Vector2(get_viewport().get_visible_rect().size.x / 2.0 - 160, 80)
	add_child(toast)
	await get_tree().create_timer(2.0).timeout
	if is_instance_valid(toast): toast.queue_free()


# =============================================================================
#  BREW LOG DETAIL — click a batch row to see its fermentation curve
# =============================================================================

## Opens a detail popup for a specific batch showing fermentation data and
## the curve graph built from the player's collected tank reads.
func _open_brew_log_detail(batch: Dictionary) -> void:
	var detail_layer := CanvasLayer.new()
	detail_layer.name = "BrewLogDetail"
	detail_layer.layer = 92
	detail_layer.process_mode = Node.PROCESS_MODE_WHEN_PAUSED

	var ms_node = get_node_or_null("/root/MenuStack")
	if ms_node:
		ms_node.push()

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	detail_layer.add_child(bg)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(920, 540)
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -460
	panel.offset_top = -270
	panel.offset_right = 460
	panel.offset_bottom = 270
	detail_layer.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# ── Title ──
	var title := Label.new()
	title.text = "Brew #%d — %s" % [batch.get("brew_id", 0), batch.get("beer_name", "Unknown")]
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var style_label := Label.new()
	style_label.text = "%s | Brewed: %s" % [batch.get("style", "?"), batch.get("brew_date", "?")]
	style_label.add_theme_font_size_override("font_size", 12)
	style_label.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	style_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(style_label)

	vbox.add_child(HSeparator.new())

	# ── Stats summary ──
	var stats_grid := GridContainer.new()
	stats_grid.columns = 4
	stats_grid.add_theme_constant_override("h_separation", 16)
	stats_grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(stats_grid)

	_add_detail_stat(stats_grid, "Status", batch.get("status", "?"))
	_add_detail_stat(stats_grid, "ABV", "%.2f%%" % batch.get("current_abv", 0.0))
	_add_detail_stat(stats_grid, "IBU", "%.0f" % batch.get("ibus", 0.0))
	if Seltzer.is_seltzer(batch):
		_add_detail_stat(stats_grid, "Calories", "%d / 12 oz" % Seltzer.calories_of(batch, _to_num(batch.get("og_plato", 0.0)), _to_num(batch.get("fg_plato", 0.0))))
	else:
		_add_detail_stat(stats_grid, "SRM", "%.1f" % batch.get("srm", 0.0))
	_add_detail_stat(stats_grid, "Target ABV", "%.2f%%" % batch.get("target_abv", 0.0))
	_add_detail_stat(stats_grid, "BBL", "%.2f" % batch.get("current_bbl", 0.0))
	_add_detail_stat(stats_grid, "Packaged", "%.2f" % batch.get("packaged_bbl", 0.0))
	_add_detail_stat(stats_grid, "Revenue", "$%.0f" % batch.get("total_revenue", 0.0))

	vbox.add_child(HSeparator.new())

	# ── Water + salts, next to the other brews of this beer ──
	var is_seltzer := Seltzer.is_seltzer(batch)
	var w_lines: Array = Seltzer.log_lines(batch) if is_seltzer else BrewSalts.log_lines(batch)
	var w_log = get_node_or_null("/root/BrewLog")
	var others: Array = w_log.tasted_brews(str(batch.get("beer_name", ""))) if w_log else []
	if not w_lines.is_empty() and others.size() >= 2:
		w_lines.append("Your brews of this beer:")
		for o in others.slice(0, 10):
			var ot: Dictionary = o["first_taste"]
			if is_seltzer:
				w_lines.append("   #%d  %s, scored %.1f. %s" % [int(o["brew_id"]), str(ot.get("dose", "")), _to_num(ot["score"]), BrewSalts.clue(ot)])
				continue
			w_lines.append(("   #%d  SRM %.0f, %s, scored %.1f. %s" % [int(o["brew_id"]), _to_num(ot.get("srm", 0.0)),
				BrewSalts.log_amount(o), _to_num(ot["score"]), BrewSalts.clue(ot)]).strip_edges(false, true))
	for w_line in w_lines:
		var w_row := Label.new()
		w_row.text = w_line
		w_row.add_theme_font_size_override("font_size", 12)
		w_row.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
		vbox.add_child(w_row)
	if not w_lines.is_empty():
		vbox.add_child(HSeparator.new())

	# ── Yeast Knowledge for this batch ──
	var yk = get_node_or_null("/root/YeastKnowledge")
	var yeast_name: String = batch.get("yeast_name", "")
	if yk and yeast_name != "":
		var know_row := HBoxContainer.new()
		know_row.add_theme_constant_override("separation", 12)
		vbox.add_child(know_row)

		var y_lbl := Label.new()
		y_lbl.text = "Yeast: %s" % yeast_name
		y_lbl.add_theme_font_size_override("font_size", 13)
		know_row.add_child(y_lbl)

		var k_lbl := Label.new()
		var k_level: float = yk.get_brand_level(yeast_name)
		k_lbl.text = "Knowledge: %s (%.0f/100)" % [yk.get_knowledge_label(yeast_name), k_level]
		k_lbl.add_theme_font_size_override("font_size", 13)
		k_lbl.add_theme_color_override("font_color",
			Color(0.4, 0.85, 0.95) if k_level >= 50.0 else Color(0.7, 0.65, 0.55))
		know_row.add_child(k_lbl)

		vbox.add_child(HSeparator.new())

	# ── Honey additions (user 12-03) ──
	for h_add in batch.get("honey_additions", []):
		var h_row := Label.new()
		h_row.text = "• Honey (%s) — %.0f lb  (+%.2f °P → OG %.1f, %.1f%% ABV)%s" % [str(h_add.get("stage", "fermenter")).capitalize(), _to_num(h_add.get("lbs", 0.0)),
			_to_num(h_add.get("plato_added", 0.0)), _to_num(h_add.get("og_after", 0.0)), _to_num(h_add.get("abv_after", 0.0)),
			("  [Day %d]" % int(h_add.get("day", 0))) if int(h_add.get("day", 0)) > 0 else ""]
		h_row.add_theme_font_size_override("font_size", 12)
		h_row.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35))
		vbox.add_child(h_row)

	# ── Souring + fruit (SourBeer) ──
	var sour_lines: Array = []
	if SourBeer.is_soured(batch):
		sour_lines.append("• Soured to pH %.1f (%s)" % [_to_num(batch.get("beer_ph", 0.0)), SourBeer.method_text(batch)])
	if batch.has("lactose_added_lbs"):
		sour_lines.append("• Lactose — %.0f lb" % _to_num(batch["lactose_added_lbs"]))
	for f_add in batch.get("fruit_additions", []):
		sour_lines.append("• %s — %.0f lb  (FG %.1f °P)  [Day %d]" % [str(FruitDB.def(str(f_add.get("fruit", ""))).get("label", "Fruit")),
			_to_num(f_add.get("lbs", 0.0)), _to_num(f_add.get("fg_after", 0.0)), int(f_add.get("day", 0))])
	for s_line in sour_lines:
		var s_row := Label.new()
		s_row.text = s_line
		s_row.add_theme_font_size_override("font_size", 12)
		s_row.add_theme_color_override("font_color", Color(0.95, 0.6, 0.65))
		vbox.add_child(s_row)

	# ── Dry Hop Additions (biotrans / post-harvest / standard) ──
	var dry_hops: Array = batch.get("dry_hop_additions", [])
	if dry_hops.size() > 0:
		var dh_title := Label.new()
		dh_title.text = "Dry Hop Additions"
		dh_title.add_theme_font_size_override("font_size", 14)
		dh_title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
		vbox.add_child(dh_title)

		for addition in dry_hops:
			var dh_type: String = str(addition.get("type", "standard")).capitalize()
			var oz: float = _to_num(addition.get("oz", 0.0))
			var lbs: float = oz / 16.0
			var hops_arr: Array = addition.get("hops", [])
			var hops_str: String = ", ".join(PackedStringArray(hops_arr)) if hops_arr.size() > 0 else "mixed"
			var day: int = int(addition.get("day", 0))

			var dh_row := Label.new()
			dh_row.text = "• %s — %.1f lbs (%.1f oz) %s%s" % [
				dh_type, lbs, oz, hops_str,
				("  [Day %d]" % day) if day > 0 else ""]
			dh_row.add_theme_font_size_override("font_size", 12)
			dh_row.add_theme_color_override("font_color", Color(0.85, 0.82, 0.72))
			dh_row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(dh_row)

		vbox.add_child(HSeparator.new())

	# ── Fermentation Curve + Diacetyl Trend (side by side) ──
	var reads: Array = batch.get("tank_reads", [])

	if reads.size() >= 2:
		# Side-by-side container for both graphs
		var graphs_hbox := HBoxContainer.new()
		graphs_hbox.add_theme_constant_override("separation", 12)
		vbox.add_child(graphs_hbox)

		# Left: Fermentation Curve
		var ferm_vbox := VBoxContainer.new()
		ferm_vbox.add_theme_constant_override("separation", 4)
		ferm_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		graphs_hbox.add_child(ferm_vbox)

		var curve_title := Label.new()
		curve_title.text = "Fermentation Curve (%d reads)" % reads.size()
		curve_title.add_theme_font_size_override("font_size", 13)
		curve_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ferm_vbox.add_child(curve_title)

		var ferm_graph := _BrewLogFermGraph.new()
		ferm_graph.custom_minimum_size = Vector2(400, 220)
		ferm_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ferm_graph.reads = reads
		ferm_graph.target_abv = batch.get("target_abv", 0.0)
		ferm_graph.og_plato = batch.get("og_plato", 12.0)
		ferm_graph.fg_plato = batch.get("fg_plato", 2.5)
		ferm_vbox.add_child(ferm_graph)

		# Right: Diacetyl Trend
		var dia_vbox := VBoxContainer.new()
		dia_vbox.add_theme_constant_override("separation", 4)
		dia_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		graphs_hbox.add_child(dia_vbox)

		var dia_title := Label.new()
		dia_title.text = "Diacetyl Trend (%d reads)" % reads.size()
		dia_title.add_theme_font_size_override("font_size", 13)
		dia_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dia_vbox.add_child(dia_title)

		var dia_graph := _BrewLogDiacetylGraph.new()
		dia_graph.custom_minimum_size = Vector2(400, 220)
		dia_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dia_graph.reads = reads
		dia_vbox.add_child(dia_graph)
	elif reads.size() == 1:
		var hint := Label.new()
		hint.text = "Only 1 read collected — take more reads during fermentation\nto build curves for this batch."
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(hint)
	else:
		var hint := Label.new()
		hint.text = "No tank reads were collected for this batch.\nTake reads during fermentation to see the curves!"
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(hint)

	# ── Close button ──
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 36)
	close_btn.pressed.connect(func():
		var ms2 = get_node_or_null("/root/MenuStack")
		if ms2:
			ms2.pop()
		detail_layer.queue_free()
	)
	vbox.add_child(close_btn)

	get_tree().current_scene.add_child(detail_layer)


func _on_close_pressed() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms: ms.pop()
	closed.emit()
	queue_free()


func _add_detail_stat(grid: GridContainer, label_text: String, value_text: String) -> void:
	var lbl := Label.new()
	lbl.text = label_text + ":"
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.58, 0.5))
	grid.add_child(lbl)

	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 12)
	val.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	grid.add_child(val)


# ─── Inner class: Fermentation Graph for Brew Log Detail ─────────────────────
# Identical drawing logic to the one in FermentorInteraction, but packaged as a
# standalone inner class so the Computer Menu can use it without depending on
# FermentorInteraction at all.

class _BrewLogFermGraph extends Control:
	var reads: Array = []
	var target_abv: float = 0.0
	var og_plato: float = 12.0
	var fg_plato: float = 2.5

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var ml: float = 60.0   # margin left
		var mr: float = 20.0   # margin right
		var mt: float = 15.0   # margin top
		var mb: float = 35.0   # margin bottom
		var gw: float = w - ml - mr
		var gh: float = h - mt - mb

		# Background
		draw_rect(Rect2(ml, mt, gw, gh), Color(0.08, 0.07, 0.06, 0.9), true)
		draw_rect(Rect2(ml, mt, gw, gh), Color(0.25, 0.23, 0.20), false, 1.0)

		if reads.is_empty():
			draw_string(ThemeDB.fallback_font,
				Vector2(w / 2.0 - 50, h / 2.0),
				"No data", HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0.5, 0.45, 0.4))
			return

		# Data ranges
		var min_hr: int = reads[0].get("fermentation_hour", 0)
		var max_hr: int = reads[reads.size() - 1].get("fermentation_hour", 1)
		if max_hr <= min_hr:
			max_hr = min_hr + 1
		var hr_range: float = float(max_hr - min_hr)

		# Primary axis: Gravity in Plato
		var max_p: float = og_plato + 1.0
		var min_p: float = maxf(fg_plato - 1.0, 0.0)
		for r in reads:
			max_p = maxf(max_p, r.get("plato", og_plato))
			min_p = minf(min_p, r.get("plato", fg_plato))
		var p_range: float = max_p - min_p
		if p_range < 1.0:
			p_range = 1.0

		# Plato grid lines
		var step: float = 2.0
		if p_range < 6.0:
			step = 1.0
		var pv: float = floorf(min_p)
		while pv <= max_p:
			var yp: float = mt + ((max_p - pv) / p_range) * gh
			draw_line(Vector2(ml, yp), Vector2(ml + gw, yp), Color(0.2, 0.19, 0.17), 1.0)
			draw_string(ThemeDB.fallback_font, Vector2(4, yp + 4),
				"%.0f°P" % pv, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.5, 0.48, 0.4))
			pv += step

		# Day grid lines
		var hv: int = min_hr
		while hv <= max_hr:
			var xp: float = ml + (float(hv - min_hr) / hr_range) * gw
			draw_line(Vector2(xp, mt), Vector2(xp, mt + gh), Color(0.2, 0.19, 0.17), 1.0)
			draw_string(ThemeDB.fallback_font, Vector2(xp - 6, mt + gh + 14),
				"D%d" % (hv / 24), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.5, 0.48, 0.4))
			hv += 24

		# FG dashed line
		if fg_plato > 0.0:
			var fy: float = mt + ((max_p - fg_plato) / p_range) * gh
			var dx: float = ml
			while dx < ml + gw:
				var de: float = minf(dx + 5.0, ml + gw)
				draw_line(Vector2(dx, fy), Vector2(de, fy), Color(0.3, 0.6, 0.3, 0.5), 1.0)
				dx += 10.0

		# Gravity (Plato) line -- PRIMARY
		var pts: PackedVector2Array = PackedVector2Array()
		for r in reads:
			var rx: float = ml + (float(r.get("fermentation_hour", 0) - min_hr) / hr_range) * gw
			var rp: float = r.get("plato", (r.get("gravity", 1.050) - 1.0) * 259.0)
			var ry: float = mt + ((max_p - rp) / p_range) * gh
			pts.append(Vector2(rx, ry))

		if pts.size() >= 2:
			for i in range(pts.size() - 1):
				draw_line(pts[i], pts[i + 1], Color(0.3, 0.7, 0.95), 2.5)

		for pt in pts:
			draw_circle(pt, 3.5, Color(0.3, 0.75, 1.0))
			draw_circle(pt, 1.5, Color(0.6, 0.9, 1.0))

		# ABV line (secondary)
		var max_abv_val: float = target_abv if target_abv > 0.0 else 1.0
		for r in reads:
			max_abv_val = maxf(max_abv_val, r.get("abv", 0.0))
		max_abv_val = maxf(max_abv_val * 1.1, 0.5)

		var apts: PackedVector2Array = PackedVector2Array()
		for r in reads:
			var rx: float = ml + (float(r.get("fermentation_hour", 0) - min_hr) / hr_range) * gw
			var ry: float = mt + gh - (r.get("abv", 0.0) / max_abv_val) * gh
			apts.append(Vector2(rx, ry))

		if apts.size() >= 2:
			for i in range(apts.size() - 1):
				draw_line(apts[i], apts[i + 1], Color(0.95, 0.7, 0.15, 0.5), 1.5)

		for pt in apts:
			draw_circle(pt, 2.5, Color(0.95, 0.75, 0.2, 0.6))

		# Legend
		draw_circle(Vector2(ml + 8, mt + gh + 28), 3.0, Color(0.3, 0.75, 1.0))
		draw_string(ThemeDB.fallback_font, Vector2(ml + 14, mt + gh + 31),
			"Gravity (°P)", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.5, 0.7, 0.85))
		draw_circle(Vector2(ml + 95, mt + gh + 28), 2.5, Color(0.95, 0.75, 0.2, 0.7))
		draw_string(ThemeDB.fallback_font, Vector2(ml + 101, mt + gh + 31),
			"ABV", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.7, 0.65, 0.55))


# ─── Inner class: Diacetyl Trend Graph for Brew Log Detail ──────────────────
# Plots diacetyl + acetaldehyde from tank reads with threshold zone bands.

class _BrewLogDiacetylGraph extends Control:
	var reads: Array = []

	var _dia_color := Color(0.95, 0.7, 0.2)
	var _acet_color := Color(0.5, 0.85, 0.4)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var ml: float = 48.0
		var mr: float = 12.0
		var mt: float = 15.0
		var mb: float = 35.0
		var gw: float = w - ml - mr
		var gh: float = h - mt - mb

		# Background
		draw_rect(Rect2(ml, mt, gw, gh), Color(0.08, 0.07, 0.06, 0.9), true)
		draw_rect(Rect2(ml, mt, gw, gh), Color(0.25, 0.23, 0.20), false, 1.0)

		if reads.is_empty():
			draw_string(ThemeDB.fallback_font,
				Vector2(w / 2.0 - 30, h / 2.0),
				"No data", HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0.5, 0.45, 0.4))
			return

		# Data ranges (time)
		var min_hr: int = reads[0].get("fermentation_hour", 0)
		var max_hr: int = reads[reads.size() - 1].get("fermentation_hour", 1)
		if max_hr <= min_hr:
			max_hr = min_hr + 1
		var hr_range: float = float(max_hr - min_hr)

		# Y-axis: off-flavor 0.0 to max
		var y_max: float = 0.4
		for r in reads:
			y_max = maxf(y_max, r.get("diacetyl", 0.0))
			y_max = maxf(y_max, r.get("acetaldehyde", 0.0))
		y_max = ceilf(y_max * 10.0) / 10.0 + 0.05
		y_max = maxf(y_max, 0.4)

		var val_to_y = func(v: float) -> float:
			return mt + gh * (1.0 - v / y_max)

		# ── Threshold zone bands ──
		var clean_th: float = FermentorTank.OFF_FLAVOR_CLEAN
		var trace_th: float = FermentorTank.OFF_FLAVOR_TRACE
		var notice_th: float = FermentorTank.OFF_FLAVOR_NOTICEABLE

		# Clean zone
		var clean_top_y = val_to_y.call(minf(clean_th, y_max))
		var bot_y = val_to_y.call(0.0)
		draw_rect(Rect2(ml, clean_top_y, gw, bot_y - clean_top_y), Color(0.3, 0.7, 0.3, 0.2))

		# Trace zone
		var trace_top_y = val_to_y.call(minf(trace_th, y_max))
		draw_rect(Rect2(ml, trace_top_y, gw, clean_top_y - trace_top_y), Color(0.85, 0.85, 0.3, 0.12))

		# Noticeable zone
		if y_max > trace_th:
			var notice_top_y = val_to_y.call(minf(notice_th, y_max))
			draw_rect(Rect2(ml, notice_top_y, gw, trace_top_y - notice_top_y), Color(0.95, 0.65, 0.2, 0.10))
			if y_max > notice_th:
				var strong_top_y = val_to_y.call(y_max)
				draw_rect(Rect2(ml, strong_top_y, gw, notice_top_y - strong_top_y), Color(0.95, 0.35, 0.25, 0.08))

		# ── Threshold dashed lines ──
		var thresholds = [
			[clean_th, "Clean", Color(0.3, 0.7, 0.3, 0.6)],
			[trace_th, "Trace", Color(0.85, 0.85, 0.3, 0.6)],
			[notice_th, "Noticeable", Color(0.95, 0.5, 0.2, 0.6)],
		]
		for th in thresholds:
			if th[0] < y_max:
				var ty = val_to_y.call(th[0])
				var dx: float = ml
				while dx < ml + gw:
					var de: float = minf(dx + 5.0, ml + gw)
					draw_line(Vector2(dx, ty), Vector2(de, ty), th[2], 1.0)
					dx += 10.0
				draw_string(ThemeDB.fallback_font, Vector2(ml + 3, ty - 3),
					th[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, th[2])


## Feed Co-op: raw corn by the 50 lb sack (MoonshineState.buy_corn) — for the
## still's mash or the flaking line. Delivered same day.
const SUPPLIES_TAB_TITLE := "🛒 Order: Malt · Hops · Seeds"

## Farm Supply (user 12-11: "where do I buy seeds?") — seed bags, hop rhizomes
## and fertilizer, kept in the barn (FarmState.seed_stock / fert_stock). The
## field menu plants/feeds from these bags first.
func _build_farm_supply_section(page: VBoxContainer) -> void:
	var fs = get_node_or_null("/root/FarmState")
	if fs == null or not fs.has_method("buy_seed"):
		return
	var gm = get_node_or_null("/root/GameManager")
	var hdr := Label.new()
	hdr.text = "Farm Supply — seeds, hop rhizomes and fertilizer (kept in the barn; the field menu plants from these bags)"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hdr)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	page.add_child(grid)
	var crops: Array = [FarmPlot.CropType.BARLEY, FarmPlot.CropType.WHEAT, FarmPlot.CropType.RYE,
		FarmPlot.CropType.OATS, FarmPlot.CropType.CORN, FarmPlot.CropType.WINTER_BARLEY,
		FarmPlot.CropType.SUGAR_BEET, FarmPlot.CropType.HOPS]
	for c in crops:
		var crop: int = c
		var nm: String = "Hop rhizomes (any variety)" if crop == FarmPlot.CropType.HOPS else "%s seed" % FarmPlot.crop_display_name(crop)
		var lbl := Label.new()
		lbl.text = "%s — %d in the barn" % [nm, int(fs.seeds_on_hand(crop))]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(lbl)
		var price: int = int(FarmPlot.seed_cost_for(crop))
		var spacer := Label.new()
		spacer.text = "$%d / bag" % price
		grid.add_child(spacer)
		for n in [1, 5]:
			var b := Button.new()
			b.text = "Buy %d ($%d)" % [n, price * n]
			b.custom_minimum_size = Vector2(110, 30)
			var cnt: int = n
			b.pressed.connect(func():
				var err: String = fs.buy_seed(crop, cnt)
				if gm and gm.has_method("show_toast"):
					gm.show_toast(err if err != "" else "%d × %s delivered to the barn." % [cnt, nm], 2.5)
				_refresh_supplies_tab())
			grid.add_child(b)
	for f in [FarmPlot.Fertilizer.BULK_BLOOM, FarmPlot.Fertilizer.PREMIUM_FEED, FarmPlot.Fertilizer.QUICK_GROW]:
		var fert: int = f
		var fnm: String = FarmPlot.fertilizer_name(fert)
		var lbl2 := Label.new()
		lbl2.text = "%s — %d in the barn" % [fnm, int(fs.fert_on_hand(fert))]
		lbl2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(lbl2)
		var fprice: int = int(FarmPlot.FERT_COST.get(fert, 0.0))
		var pl := Label.new()
		pl.text = "$%d / bag" % fprice
		grid.add_child(pl)
		for n in [1, 5]:
			var b2 := Button.new()
			b2.text = "Buy %d ($%d)" % [n, fprice * n]
			b2.custom_minimum_size = Vector2(110, 30)
			var cnt2: int = n
			b2.pressed.connect(func():
				var err2: String = fs.buy_fert(fert, cnt2)
				if gm and gm.has_method("show_toast"):
					gm.show_toast(err2 if err2 != "" else "%d × %s delivered to the barn." % [cnt2, fnm], 2.5)
				_refresh_supplies_tab())
			grid.add_child(b2)
	var note := Label.new()
	note.text = "Free amendments: spent-yeast buckets (fermentor waste-out) and bat guano (cave) — used straight from your inventory."
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.6, 0.65, 0.6))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(note)

func _build_feed_coop_section(page: VBoxContainer) -> void:
	var ms = get_node_or_null("/root/MoonshineState")
	if ms == null:
		return
	var hdr := Label.new()
	hdr.text = "Feed Co-op — raw corn, $%d per %d lb sack  (on hand: %.0f lb)" % [int(ms.CORN_SACK_PRICE), int(ms.CORN_SACK_LBS), ms.corn_on_hand()]
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	page.add_child(hdr)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for n in [1, 4, 10]:
		var b := Button.new()
		b.text = "Buy %d sack%s ($%d)" % [n, "" if n == 1 else "s", int(ms.CORN_SACK_PRICE * n)]
		b.custom_minimum_size = Vector2(0, 34)
		var sacks: int = n
		b.pressed.connect(func():
			var err: String = ms.buy_corn(sacks)
			var gm = get_node_or_null("/root/GameManager")
			if gm and gm.has_method("show_toast"):
				gm.show_toast(err if err != "" else "%d lb of corn delivered." % int(sacks * ms.CORN_SACK_LBS), 2.5)
			_refresh_supplies_tab())
		row.add_child(b)
	page.add_child(row)



## General store (user 11-26): a backpack (100 lb carrier), bananas (they ripen
## green fruit — and spoil ripe fruit near them), and quart jars for the still.
const STORE_BANANA_LBS := 10
const STORE_BANANA_PRICE := 8.0
const STORE_JARS := 12
const STORE_JAR_PRICE := 18.0
const STORE_JUGS := 4
const STORE_JUG_PRICE := 16.0

func _build_general_store_section(page: VBoxContainer) -> void:
	var carry = get_node_or_null("/root/CarryState")
	var ci = get_node_or_null("/root/CraftingInventory")
	if carry == null or ci == null:
		return
	var hdr := Label.new()
	hdr.text = "General Store — delivered to the brewery  (jars on hand: %d · bananas in cold storage: %d lb)" % [
			int(ci.get_count("mason_jar")), int(ci.get_count("bananas"))]
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(hdr)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	var gm = get_node_or_null("/root/GameManager")
	var em = get_node_or_null("/root/EconomyManager")
	var bp := Button.new()
	bp.custom_minimum_size = Vector2(0, 34)
	if carry.owns("backpack"):
		bp.text = "Backpack (owned)"
		bp.disabled = true
	else:
		bp.text = "Backpack — carries 100 lb ($%d)" % int(Carry.BACKPACK_PRICE)
		bp.pressed.connect(func():
			var err: String = carry.buy_backpack()
			if gm:
				gm.show_toast(err if err != "" else "Backpack bought. Swap to it at the brewery door, the still's hatch or the pantry.", 3.0)
			_refresh_supplies_tab())
	row.add_child(bp)
	var bn := Button.new()
	bn.custom_minimum_size = Vector2(0, 34)
	bn.text = "Bananas, %d lb ($%d)" % [STORE_BANANA_LBS, int(STORE_BANANA_PRICE)]
	bn.pressed.connect(func():
		if em and not em.spend_money(STORE_BANANA_PRICE):
			if gm: gm.show_toast("Not enough money.", 2.0)
			return
		ci.add("bananas", STORE_BANANA_LBS)
		if gm:
			gm.show_toast("%d lb of bananas in cold storage. They ripen green fruit — and spoil ripe fruit near them." % STORE_BANANA_LBS, 3.5)
		_refresh_supplies_tab())
	row.add_child(bn)
	var jr := Button.new()
	jr.custom_minimum_size = Vector2(0, 34)
	jr.text = "Quart jars ×%d ($%d)" % [STORE_JARS, int(STORE_JAR_PRICE)]
	jr.pressed.connect(func():
		if em and not em.spend_money(STORE_JAR_PRICE):
			if gm: gm.show_toast("Not enough money.", 2.0)
			return
		ci.add("mason_jar", STORE_JARS)
		if gm:
			gm.show_toast("%d empty jars delivered." % STORE_JARS, 2.5)
		_refresh_supplies_tab())
	row.add_child(jr)
	var jg := Button.new()
	jg.custom_minimum_size = Vector2(0, 34)
	jg.text = "Gallon jugs ×%d ($%d)" % [STORE_JUGS, int(STORE_JUG_PRICE)]
	jg.pressed.connect(func():
		if em and not em.spend_money(STORE_JUG_PRICE):
			if gm: gm.show_toast("Not enough money.", 2.0)
			return
		ci.add(Moonshine.JUG_ITEM, STORE_JUGS)
		if gm:
			gm.show_toast("%d empty gallon jugs delivered." % STORE_JUGS, 2.5)
		_refresh_supplies_tab())
	row.add_child(jg)
	var ds = get_node_or_null("/root/DistilleryState")
	if ds and ds.still_fixed:
		var lb := Button.new()
		lb.custom_minimum_size = Vector2(0, 34)
		lb.text = "Liquor bottles ×%d ($%d)" % [Distillery.GLASS_CASE, int(Distillery.GLASS_CASE_PRICE)]
		lb.pressed.connect(func():
			var err: String = ds.buy_glass(false)
			if gm:
				gm.show_toast(err if err != "" else "%d empty liquor bottles delivered." % Distillery.GLASS_CASE, 2.5)
			_refresh_supplies_tab())
		row.add_child(lb)
	page.add_child(row)

# --- Tab: Trails ---------------------------------------------------------------
# Pack cases of cans / bottles to carry out to your hidden trail fridges + secret taprooms (off the books —
# never on the delivery truck), and check on the trails + spots (TrailState).
var _trails_body: VBoxContainer = null
var _trails_msg: Label = null

func _build_trails_tab() -> void:
	var page := ScrollContainer.new()
	page.name = "Trails"
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(page)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	page.add_child(v)
	var title := Label.new()
	title.text = "Trails"
	title.add_theme_font_size_override("font_size", 20)
	v.add_child(title)
	_trails_msg = Label.new()
	_trails_msg.add_theme_color_override("font_color", Color(1.0, 0.7, 0.45))
	v.add_child(_trails_msg)
	_trails_body = VBoxContainer.new()
	_trails_body.add_theme_constant_override("separation", 6)
	v.add_child(_trails_body)
	_refresh_trails_tab()

func _trail_lbl(t: String, size: int = 13, col: Color = Color(0.85, 0.8, 0.7)) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## Kegs for the taps at a legal taproom (LegalTaproom): out today, on tap tomorrow.
func _trail_kegs(ts) -> void:
	for s in ts.stops:
		var spot := str(s)
		if not LegalTaproom.has(ts, spot, "taps"):
			continue
		_trails_body.add_child(_trail_lbl("Kegs for %s" % Trails.spot_name(spot), 16, Color(0.9, 0.75, 0.45)))
		var coming: int = (ts.stops[spot].coming as Array).size()
		_trails_body.add_child(_trail_lbl("%d pints on tap%s. A keg sent today is on tap tomorrow." % [LegalTaproom.pints_left(ts, spot),
				", %d keg(s) on the way" % coming if coming > 0 else ""], 12, Color(0.65, 0.62, 0.55)))
		if LegalTaproom.worker(ts, spot) == null:
			_trails_body.add_child(_trail_lbl("Nobody's there to pour. Pick someone at the taproom.", 12, Color(1.0, 0.7, 0.45)))
		var kegs: Array = LegalTaproom.kegs_ready(get_tree())
		if kegs.is_empty():
			_trails_body.add_child(_trail_lbl("No full kegs free at the brewery.", 12, Color(0.75, 0.7, 0.6)))
		var why := LegalTaproom.keg_block_reason(ts, spot)
		for keg in kegs:
			var row := HBoxContainer.new()
			var beer := str(keg.batch_data.get("recipe_name", "Beer"))
			var what := _trail_lbl("%s — %d pints" % [beer, int(keg.pints_in_keg)])
			what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(what)
			var b := Button.new()
			b.text = "Send this keg"
			b.disabled = why != ""
			b.tooltip_text = why
			b.pressed.connect(func():
				var err := LegalTaproom.send_keg(ts, spot, keg)
				_trails_msg.text = err if err != "" else "The %s is on its way. The empty keg needs washing." % beer
				_refresh_trails_tab())
			row.add_child(b)
			_trails_body.add_child(row)

func _refresh_trails_tab() -> void:
	if _trails_body == null or not is_instance_valid(_trails_body):
		return
	for c in _trails_body.get_children():
		c.queue_free()
	var ts = get_node_or_null("/root/TrailState")
	if ts == null:
		_trails_body.add_child(_trail_lbl("(Trails not loaded)"))
		return
	# ── carrying ──
	_trails_body.add_child(_trail_lbl("Pack beer for the trail", 16, Color(0.9, 0.75, 0.45)))
	_trails_body.add_child(_trail_lbl("Carrying %d beers (on foot: %d cases of cans, or %d of bottles). Bottles are for secret taprooms only. Off the books, so it never rides the delivery truck." % [
			ts.carried_cans(), Trails.CARRY_MAX_CASES, int(float(Trails.CARRY_MAX_CASES) / Trails.BOTTLE_SLOTS)], 12, Color(0.65, 0.62, 0.55)))
	var va = get_node_or_null("/root/VenueAccounts")
	var detail: Dictionary = va.stock_detail() if va else {}
	var any := false
	for beer in detail:
		for pkg in ["can", "bottle"]:
			var cases: int = int(detail[beer].get("%s_cases" % pkg, 0))
			if cases <= 0:
				continue
			any = true
			var row := HBoxContainer.new()
			var what := _trail_lbl("%s — %d case(s) of %ss" % [beer, cases, pkg])
			what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(what)
			var b := Button.new()
			b.text = "Pack 1 case"
			b.disabled = ts.carry_room_cases(pkg) <= 0
			var bn: String = str(beer)
			var pk: String = pkg
			b.pressed.connect(func():
				var err: String = ts.pack_from_pallets(bn, 1, pk)
				_trails_msg.text = err if err != "" else "Packed a case of %s." % Trails.stock_key(bn, pk)
				_refresh_trails_tab())
			row.add_child(b)
			_trails_body.add_child(row)
	if not any:
		_trails_body.add_child(_trail_lbl("No cases on the pallets right now.", 12, Color(0.75, 0.7, 0.6)))
	_trail_kegs(ts)
	# ── trails ──
	_trails_body.add_child(_trail_lbl("Trails", 16, Color(0.9, 0.75, 0.45)))
	for t in Trails.TRAIL_ORDER:
		var td: Dictionary = Trails.TRAILS[t]
		_trails_body.add_child(_trail_lbl("%s (%s) — about %d hikers today · %s" % [td.name, td.crowd, ts.hikers_today(t),
				"path built" if ts.is_connected_trail(t) else "no path yet (press T anywhere in the forest to build one)"]))
	for s in ts.stops:
		var st: Dictionary = ts.stop(str(s))
		_trails_body.add_child(_trail_lbl("  • %s: %d/%d beers, %d drunk yesterday, jar ~$%d, %d empties on the ground%s" % [Trails.spot_name(str(s)),
				ts.fridge_cans(str(s)), Trails.fridge_cap(str(s)), int(st.last_served), int(round(float(st.cash))), int(st.litter),
				" · legal%s" % (", $%d sent home last night" % int(round(float(st.get("banked", 0.0)))) if float(st.get("banked", 0.0)) > 0.0 else "") if bool(st.get("permit", false)) else (" · ranger knows it" if bool(st.ranger_known) else "")], 12))
	for w in Trails.SPRINGS:
		if bool(ts.piped.get(w, false)):
			_trails_body.add_child(_trail_lbl("  • %s piped to the Water Station" % Trails.SPRINGS[w].name, 12))
	# ── pumps (spring water → brewery) ──
	var any_pipe := false
	for w in Trails.SPRINGS:
		if bool(ts.piped.get(w, false)):
			any_pipe = true
	if any_pipe:
		_trails_body.add_child(_trail_lbl("Spring pumps", 16, Color(0.9, 0.75, 0.45)))
		_trails_body.add_child(_trail_lbl("A spring's pump has to be running when the Water Station fills from it. Battery pumps drain while on.", 12, Color(0.65, 0.62, 0.55)))
		if not ts.has_timer:
			var tb := Button.new()
			tb.text = "Buy the Pump Timer upgrade ($%d) — switch battery pumps on/off on a daily schedule" % int(Trails.TIMER_PRICE)
			tb.pressed.connect(func():
				var e: String = ts.buy_timer()
				_trails_msg.text = e if e != "" else "Pump Timer installed."
				_refresh_trails_tab())
			_trails_body.add_child(tb)
		for w in Trails.SPRINGS:
			if not bool(ts.piped.get(w, false)):
				continue
			var key: String = str(w)
			_trails_body.add_child(_trail_lbl("  • %s (%s): %s" % [Trails.SPRINGS[key].name, Waters.water_name(key), ts.pump_status_text(key)], 13))
			var pm: Dictionary = ts.pump(key)
			if ts.has_timer and not pm.is_empty() and str(pm.kind) == "battery":
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 6)
				var chk := CheckBox.new()
				chk.text = "Timer"
				chk.button_pressed = bool(pm.scheduled)
				var on_box := SpinBox.new()
				on_box.min_value = 0; on_box.max_value = 23
				on_box.value = int(pm.schedule.on)
				on_box.prefix = "on"
				on_box.suffix = ":00"
				var off_box := SpinBox.new()
				off_box.min_value = 1; off_box.max_value = 24
				off_box.value = int(pm.schedule.off)
				off_box.prefix = "off"
				off_box.suffix = ":00"
				var apply := func():
					var e2: String = ts.set_schedule(key, int(on_box.value), int(off_box.value), chk.button_pressed)
					_trails_msg.text = e2 if e2 != "" else "%s timer: %s" % [Trails.SPRINGS[key].name, "%02d:00–%02d:00" % [int(on_box.value), int(off_box.value)] if chk.button_pressed else "off"]
				chk.toggled.connect(func(_on: bool): apply.call())
				on_box.value_changed.connect(func(_v: float): apply.call())
				off_box.value_changed.connect(func(_v: float): apply.call())
				row.add_child(_trail_lbl("    "))
				row.add_child(chk)
				row.add_child(on_box)
				row.add_child(off_box)
				_trails_body.add_child(row)
	# ── news ──
	if not ts.news.is_empty():
		_trails_body.add_child(_trail_lbl("Trail news", 16, Color(0.9, 0.75, 0.45)))
		for n in ts.news.slice(0, 6):
			_trails_body.add_child(_trail_lbl("• " + str(n), 12))

## "$3,300" — whole dollars with thousands separators.
static func _fmt_money(v: float) -> String:
	var s: String = str(int(roundf(v)))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
