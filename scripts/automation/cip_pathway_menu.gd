# cip_pathway_menu.gd — a cleaning pathway's menu: what it's doing, which tanks are on it,
# and its bypass and meter.   CipPathwayMenu.open(gear_entry)
class_name CipPathwayMenu
extends HotWaterTankMenu

static func open(entry: Array) -> void:
	_show(CipPathwayMenu.new(), entry)

func _build_body(v: Control) -> void:
	for part: String in CipPathway.PARTS:
		_part_row(v, part)
	v.add_child(HSeparator.new())
	_rule = _label(v, "", 15, NLStyle.CHALK_SOFT)
	_hint = _label(v, "", 15, NLStyle.PEACH)

func _build_buttons(h: Control) -> void:
	_button(h, "Close", _close)

func _on_view_input(_e: InputEvent) -> void:
	pass

func _process(_delta: float) -> void:
	_refresh()

func _refresh() -> void:
	var works := get_node("/root/TankAutomation")
	var n: int = _s["pathway"]
	var job: String = works.job_on(n)
	_status.text = "Free" if job == "" else job.left(1).to_upper() + job.substr(1)
	_refresh_parts()
	var on: Array[String] = []
	for s: Dictionary in works.tanks_on(n):
		on.append(ChemTank.tank_name(s))
	_rule.text = "One job at a time: a clean, or one tank going round through the bypass.\nPiped to it: %s." % (", ".join(on) if not on.is_empty() else "no tanks yet. Pick this pathway in a tank's menu")
	var hint := CipPathway.hint(_s)
	_hint.text = hint if hint != "" else "It mixes, reads the strength, and sends caustic back to its tank after a clean."
	_hint.add_theme_color_override("font_color", NLStyle.PEACH if hint != "" else NLStyle.MINT)
	_tip.text = "Outlet on top, return below."
