# skill_tree_screen.gd — root of the Skill Tree screen (a CanvasLayer).
# Launched from the Brewer's Desk computer's Skill Tree tab, same code-built
# pattern as staff_screen.gd / social_media_screen.gd / brew_town_screen.gd.
#
# This screen holds no skill data of its own — every branch reads straight from
# the real autoload that already tracks it (HopKnowledge, FarmKnowledge,
# YeastKnowledge, FlavorKnowledge, GlassblowingSkill, ChoppingSkill, and the
# player's own entries in LearningSystem). It exists to make all of those
# scattered "Knowledge" trackers legible as ONE tree, with real numbers and
# real unlocks — nothing on this screen is decorative or made up.
extends CanvasLayer

signal closed

const COL_HEADER := Color(0.95, 0.75, 0.30)
const COL_DIM    := Color(0.60, 0.58, 0.50)
const COL_GOOD   := Color(0.45, 0.85, 0.50)
const COL_WARN   := Color(0.95, 0.70, 0.25)
const COL_BAD    := Color(0.90, 0.35, 0.35)
const COL_PANEL  := Color(0.12, 0.11, 0.10, 0.96)
const COL_LOCKED := Color(0.42, 0.40, 0.36)

## FlavorKnowledge.Tier.MASTER, mirrored here rather than reached through an
## instance (see flavor_knowledge.gd) — this is the top of its 0..5 tier scale.
const FLAVOR_MASTER_TIER := 5.0

var _body: VBoxContainer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	layer = 11
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.push()
	_build_ui()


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
	root.add_child(header)
	var title := Label.new()
	title.text = "🌳  SKILL TREE — Every branch you're growing"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var refresh_btn := Button.new()
	refresh_btn.text = "🔄  Refresh"
	refresh_btn.pressed.connect(_refresh)
	header.add_child(refresh_btn)
	var close_btn := Button.new()
	close_btn.text = "X  Close"
	close_btn.pressed.connect(_on_close)
	header.add_child(close_btn)

	var sub := Label.new()
	sub.text = "Every number below is live game state, not flavor text — it moves because you did the actual work."
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", COL_DIM)
	root.add_child(sub)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 12)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)

	_refresh()


func _refresh() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		c.queue_free()

	_body.add_child(_brewing_branch())
	_body.add_child(_cellar_branch())
	_body.add_child(_filter_branch())
	_body.add_child(_packaging_branch())
	_body.add_child(_farming_branch())
	_body.add_child(_hop_growing_branch())
	_body.add_child(_hop_nursery_branch())
	_body.add_child(_yeast_branch())
	_body.add_child(_flavor_branch())
	_body.add_child(_glass_branch())
	_body.add_child(_chop_branch())
	_body.add_child(_business_branch())


func _on_close() -> void:
	var ms = get_node_or_null("/root/MenuStack")
	if ms:
		ms.pop()
	closed.emit()
	queue_free()


# ── Shared card builder ───────────────────────────────────────────────────────
## icon + title + subtitle, a 0..100 progress bar with a tier readout, then a
## list of perk lines. Each perk is {text: String, unlocked: bool}. `extra` is
## optional freeform lines under the perks (e.g. top varieties learned).
func _branch_card(icon: String, title: String, subtitle: String, value: float,
		tier: String, perks: Array, extra: Array = []) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_PANEL
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	var head_label := Label.new()
	head_label.text = "%s  %s" % [icon, title]
	head_label.add_theme_font_size_override("font_size", 17)
	head_label.add_theme_color_override("font_color", COL_HEADER)
	head.add_child(head_label)
	var hspacer := Control.new()
	hspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hspacer)
	var tier_readout := Label.new()
	tier_readout.text = "%d/100 — %s" % [int(round(value)), tier]
	tier_readout.add_theme_font_size_override("font_size", 13)
	tier_readout.add_theme_color_override("font_color", COL_GOOD if value >= 60.0 else COL_DIM)
	head.add_child(tier_readout)

	var sub := Label.new()
	sub.text = subtitle
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", COL_DIM)
	col.add_child(sub)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = clampf(value, 0.0, 100.0)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 10)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.06, 0.06, 0.06)
	bar_bg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bar_bg)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = COL_HEADER
	bar_fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", bar_fill)
	col.add_child(bar)

	if not perks.is_empty():
		var perk_col := VBoxContainer.new()
		perk_col.add_theme_constant_override("separation", 1)
		col.add_child(perk_col)
		for p in perks:
			var pd: Dictionary = p
			var unlocked: bool = bool(pd.get("unlocked", false))
			var line := Label.new()
			line.text = "  %s  %s" % ["✓" if unlocked else "○", String(pd.get("text", ""))]
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.add_theme_font_size_override("font_size", 12)
			line.add_theme_color_override("font_color", COL_GOOD if unlocked else COL_LOCKED)
			perk_col.add_child(line)

	for line_text in extra:
		var el := Label.new()
		el.text = "  " + String(line_text)
		el.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		el.add_theme_font_size_override("font_size", 12)
		el.add_theme_color_override("font_color", COL_DIM)
		col.add_child(el)

	return panel


static func _tier_name(pct: float) -> String:
	if pct >= 95.0:
		return "Master"
	if pct >= 80.0:
		return "Expert"
	if pct >= 60.0:
		return "Journeyman"
	if pct >= 40.0:
		return "Skilled"
	if pct >= 20.0:
		return "Apprentice"
	return "Novice"


## Top N entries of a {key: 0..100} dict as "Key XX" strings, highest first.
func _top_entries(xp: Dictionary, n: int = 3) -> Array:
	var pairs: Array = []
	for k in xp:
		pairs.append([str(k), float(xp[k])])
	pairs.sort_custom(func(a, b): return a[1] > b[1])
	var out: Array = []
	for i in range(mini(n, pairs.size())):
		out.append("%s %d" % [String(pairs[i][0]).capitalize(), int(round(pairs[i][1]))])
	return out


# ── Branches ───────────────────────────────────────────────────────────────────

func _farming_branch() -> Control:
	var fk = get_node_or_null("/root/FarmKnowledge")
	if fk == null:
		return _branch_card("🌾", "Farming", "Not loaded.", 0.0, "—", [])
	var maxed := 0
	for crop in fk.crop_xp:
		if fk.is_crop_maxed(str(crop)):
			maxed += 1
	var floor_bonus: float = (fk.overall / fk.MAX) * 0.3 * 20.0
	var perks := [
		{"text": "Floor bonus on every crop from overall skill: +%.1f quality now, up to +6 at mastery." % floor_bonus, "unlocked": fk.overall > 0.0},
		{"text": "%d crop%s maxed — unlocks 5★ plants of that crop." % [maxed, "" if maxed == 1 else "s"], "unlocked": maxed > 0},
	]
	var extra: Array = []
	var top: Array = _top_entries(fk.crop_xp, 3)
	if not top.is_empty():
		extra.append("Strongest crops: " + ", ".join(top))
	return _branch_card("🌾", "Farming", "General field work — planting, watering, harvesting. Raises the GROW quality of everything you plant.",
		fk.overall, _tier_name(fk.overall), perks, extra)


func _hop_growing_branch() -> Control:
	var hk = get_node_or_null("/root/HopKnowledge")
	if hk == null:
		return _branch_card("🍺", "Hop Growing", "Not loaded.", 0.0, "—", [])
	var perks := [
		{"text": "Whole-cone brewing waste: %.0f%% (falls from 15%% to 5%% at mastery)." % (hk.whole_cone_penalty() * 100.0), "unlocked": hk.overall > 0.0},
		{"text": "Off-season grow relief: %.0f%% toward growing any hop, any season, at full potential." % (hk.off_season_relief() * 100.0), "unlocked": hk.overall > 0.0},
	]
	var extra: Array = []
	var top: Array = _top_entries(hk.variety_xp, 3)
	if not top.is_empty():
		extra.append("Strongest varieties: " + ", ".join(top))
	return _branch_card("🍺", "Hop Growing", "Field time with hops — harvesting builds this. Feeds the same overall hop-mastery score as the Nursery below.",
		hk.overall, _tier_name(hk.overall), perks, extra)


func _hop_nursery_branch() -> Control:
	var hk = get_node_or_null("/root/HopKnowledge")
	if hk == null:
		return _branch_card("🌱", "Hop Nursery", "Not loaded.", 0.0, "—", [])
	var ns = get_node_or_null("/root/NurseryState")
	var slots: int = ns.slot_count() if ns else 4
	var base_slots: int = ns.BASE_SLOT_COUNT if ns else 4
	var mdays: int = ns.mature_days() if ns else 3
	var bdays: int = ns.BASE_MATURE_DAYS if ns else 3
	var perks := [
		{"text": "Breeding bench slots: %d (base %d + %d earned)." % [slots, base_slots, slots - base_slots], "unlocked": slots > base_slots},
		{"text": "Seedling maturity: %d day%s (down from a base of %d)." % [mdays, "" if mdays == 1 else "s", bdays], "unlocked": mdays < bdays},
		{"text": "Tighter crosses & better rare-note odds — shared with Hop Growing's overall score.", "unlocked": hk.overall > 0.0},
	]
	var extra: Array = []
	var ls = get_node_or_null("/root/LearningSystem")
	if ls:
		var unlocked: bool = ls.is_unlocked("plant_breeding")
		if not unlocked:
			extra.append("Staff skill \"Plant Breeding\" — locked. Release your first cultivar to unlock it for teaching.")
		else:
			var taught: float = ls.skill("plant_breeding")
			extra.append("Staff skill \"Plant Breeding\": %d/100 (%s) — %s." % [
				int(taught), ls.tier_label("plant_breeding"),
				("ready to teach a Hop Nursery hire" if taught >= 50.0 else "needs 50+ before you can teach it")])
	return _branch_card("🌱", "Hop Nursery", "Breeding at the bench — crossing, culling, and (mostly) RELEASING a working cultivar to production.",
		hk.nursery_xp, _tier_name(hk.nursery_xp), perks, extra)


func _yeast_branch() -> Control:
	var yk = get_node_or_null("/root/YeastKnowledge")
	if yk == null:
		return _branch_card("🍾", "Yeast Reading", "Not loaded.", 0.0, "—", [])
	var overall: float = 0.0
	if not yk.brand_knowledge.is_empty():
		var total := 0.0
		for brand in yk.brand_knowledge:
			total += yk.get_brand_level(str(brand))
		overall = total / float(yk.brand_knowledge.size())
	var perks := [
		{"text": "Off-flavor / yield insight (unlocks once any brand hits 25): %s." % ("yes" if yk.has_yield_knowledge() else "not yet"), "unlocked": yk.has_yield_knowledge()},
		{"text": "Brands at Expert (75+) show a flavor-note readout and +2 quality; Master (100) gives +5.", "unlocked": overall >= 75.0},
	]
	var extra: Array = []
	var pairs: Array = []
	for brand in yk.brand_knowledge:
		pairs.append([str(brand), yk.get_brand_level(str(brand))])
	pairs.sort_custom(func(a, b): return a[1] > b[1])
	for i in range(mini(3, pairs.size())):
		extra.append("%s — %s (%d)" % [pairs[i][0], yk.get_knowledge_label(str(pairs[i][0])), int(round(pairs[i][1]))])
	return _branch_card("🍾", "Yeast Reading", "Tank Reads during fermentation. Knowledge is per-brand — this is the average across every brand you've read.",
		overall, _tier_name(overall), perks, extra)


func _flavor_branch() -> Control:
	var fk = get_node_or_null("/root/FlavorKnowledge")
	if fk == null:
		return _branch_card("👃", "Flavor & Sensory", "Not loaded.", 0.0, "—", [])
	var total_tier := 0.0
	var count := 0
	for note in fk.note_xp:
		total_tier += float(fk.tier_of(str(note)))
		count += 1
	var overall: float = 0.0
	if count > 0:
		overall = (total_tier / float(count)) / FLAVOR_MASTER_TIER * 100.0
	var harmonies: int = fk.known_harmonies.size()
	var bridges: int = fk.mastery_bridges.size()
	var perks := [
		{"text": "%d flavor note%s tracked; %d harmony pair%s learned." % [count, "" if count == 1 else "s", harmonies, "" if harmonies == 1 else "s"], "unlocked": count > 0},
		{"text": "%d mastery bridge%s unlocked — clashing notes you can now make read as coherent." % [bridges, "" if bridges == 1 else "s"], "unlocked": bridges > 0},
	]
	return _branch_card("👃", "Flavor & Sensory", "Grows by brewing coherent beers with a note perceptible. A bridge unlocks once both notes hit Expert and you've brewed the pair 5 times.",
		overall, _tier_name(overall), perks)


func _glass_branch() -> Control:
	var gs = get_node_or_null("/root/GlassblowingSkill")
	if gs == null:
		return _branch_card("🔥", "Glassblowing", "Not loaded.", 0.0, "—", [])
	var shapes: int = gs.best_score.size()
	var perks := [
		{"text": "Scoring tolerance: ±%.0f%% (widens from ±12%% to ±32%% at mastery)." % (gs.success_tolerance() * 100.0), "unlocked": gs.overall > 0.0},
		{"text": "%d glass type%s hand-blown at least once." % [shapes, "" if shapes == 1 else "s"], "unlocked": shapes > 0},
	]
	var extra: Array = []
	var top: Array = _top_entries(gs.type_xp, 3)
	if not top.is_empty():
		extra.append("Strongest shapes: " + ", ".join(top))
	return _branch_card("🔥", "Glassblowing", "Practice at the furnace. Widens the timing/shaping window so harder shapes stop feeling like a coin flip.",
		gs.overall, _tier_name(gs.overall), perks, extra)


func _chop_branch() -> Control:
	var cs = get_node_or_null("/root/ChoppingSkill")
	if cs == null:
		return _branch_card("🪓", "Woodcutting", "Not loaded.", 0.0, "—", [])
	var perks := [
		{"text": "Sweet-zone bonus: +%.0f%% on top of every species' own window (caps at +8%%)." % (cs.sweet_zone_bonus() * 100.0), "unlocked": cs.overall > 0.0},
	]
	var extra: Array = []
	var top: Array = _top_entries(cs.species_xp, 3)
	if not top.is_empty():
		extra.append("Most-felled species: " + ", ".join(top))
	return _branch_card("🪓", "Woodcutting", "Swings at the Chop Swing minigame. Every species keeps its own difficulty — this just makes you steadier.",
		cs.overall, _tier_name(cs.overall), perks, extra)


func _business_branch() -> Control:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return _branch_card("📊", "Business & Management", "Not loaded.", 0.0, "—", [])
	var mgmt: float = ls.skill("management")
	var biz: float = ls.skill("business")
	var overall: float = (mgmt + biz) / 2.0
	var perks := [
		{"text": "Management %d/100 (%s) — sets your staff headcount cap and how many team leads you can hold." % [int(mgmt), ls.tier_label("management")], "unlocked": mgmt > 0.0},
		{"text": "Business %d/100 (%s) — bulk buying, marketing, and running the numbers." % [int(biz), ls.tier_label("business")], "unlocked": biz > 0.0},
		{"text": "Ceiling from practice alone tops out at 60; research raises it to 80; a mentor is the only way to 100.", "unlocked": true},
	]
	return _branch_card("📊", "Business & Management", "Your own entry in the same skill model your employees use — see LearningSystem.",
		overall, _tier_name(overall), perks)


## One perk-line for a single LearningSystem skill_id: the live 0..100 value
## and tier once it's readable, or a "locked" line for a mentor_only skill
## (filtration, yeast handling, wild fermentation) nobody's taught you yet.
func _skill_line(ls, skill_id: String) -> Dictionary:
	var info: Dictionary = ls.SKILLS.get(skill_id, {})
	var display: String = String(info.get("display", skill_id))
	if bool(info.get("mentor_only", false)) and not ls.is_unlocked(skill_id):
		return {"text": "%s — locked, needs an experienced mentor to teach you this one." % display, "unlocked": false}
	var v: float = ls.skill(skill_id)
	return {"text": "%s: %d/100 (%s)" % [display, int(round(v)), ls.tier_label(skill_id)], "unlocked": v > 0.0}


## "Level N — Name (X bbl, Y to next)" for a bbl-earning track (brewing/
## cellar/filter), from LearningSystem.level_info(). Shown as an extra line
## under the branch's perks — the flavor milestone ladder, separate from
## (and not quality-weighted like) the real skill score above it.
func _bbl_level_text(ls, track: String) -> String:
	var info: Dictionary = ls.level_info(track)
	var name: String = String(info.get("name", ""))
	var lvl: int = int(info.get("level", 1))
	var total: float = float(info.get("bbl", 0.0))
	if float(info.get("next_bbl", -1.0)) < 0.0:
		return "🏆  Level %d — %s  (%s bbl brewed — maxed out)" % [lvl, name, _fmt_bbl(total)]
	var to_next: float = float(info.get("bbl_to_next", 0.0))
	return "🏆  Level %d — %s  (%s bbl, %s to next)" % [lvl, name, _fmt_bbl(total), _fmt_bbl(to_next)]


## 1,234-style thousands separator for a bbl figure.
func _fmt_bbl(v: float) -> String:
	var n: int = int(round(v))
	var s: String = str(n)
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out


func _brewing_branch() -> Control:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return _branch_card("🔥", "Brewing", "Not loaded.", 0.0, "—", [])
	var ids := ["mash_chemistry", "lautering", "hop_utilization", "heat_exchange", "sanitation"]
	var total := 0.0
	for sid in ids:
		total += ls.skill(sid)
	var overall: float = total / float(ids.size())
	var perks: Array = []
	for sid in ids:
		perks.append(_skill_line(ls, sid))
	perks.append({"text": "Ceiling from practice alone tops out at 60; research raises it to 80; a mentor is the only way to 100.", "unlocked": true})
	return _branch_card("🔥", "Brewing", "Mash, boil, and knockout craft on the brewhouse floor — grows from running actual brew days.",
		overall, _tier_name(overall), perks, [_bbl_level_text(ls, "brewing")])


func _cellar_branch() -> Control:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return _branch_card("🛢️", "Cellar", "Not loaded.", 0.0, "—", [])
	var ids := ["fermentation", "yeast_handling", "wild_fermentation"]
	var total := 0.0
	for sid in ids:
		total += ls.skill(sid)
	var overall: float = total / float(ids.size())
	var perks: Array = []
	for sid in ids:
		perks.append(_skill_line(ls, sid))
	return _branch_card("🛢️", "Cellar", "Fermentation management and tank reads — grows from cellar work between brew day and packaging.",
		overall, _tier_name(overall), perks, [_bbl_level_text(ls, "cellar")])


func _filter_branch() -> Control:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return _branch_card("💧", "Filtration", "Not loaded.", 0.0, "—", [])
	var v: float = ls.skill("filtration")
	var perks := [_skill_line(ls, "filtration")]
	return _branch_card("💧", "Filtration", "Clarity work at the filter — a mentor-only craft, locked until someone teaches it to you.",
		v, _tier_name(v), perks, [_bbl_level_text(ls, "filter")])


func _packaging_branch() -> Control:
	var ls = get_node_or_null("/root/LearningSystem")
	if ls == null:
		return _branch_card("📦", "Packaging", "Not loaded.", 0.0, "—", [])
	var ids := ["packaging_do", "kegging"]
	var total := 0.0
	for sid in ids:
		total += ls.skill(sid)
	var overall: float = total / float(ids.size())
	var perks: Array = []
	for sid in ids:
		perks.append(_skill_line(ls, sid))
	perks.append({"text": "Ceiling from practice alone tops out at 60; research raises it to 80; a mentor is the only way to 100.", "unlocked": true})
	return _branch_card("📦", "Packaging", "Bottling, canning, and kegging on the packaging lines — also gates which Packaging skill-tree nodes you can unlock.",
		overall, _tier_name(overall), perks, [_bbl_level_text(ls, "packaging")])
