# wort_pump.gd
# ─────────────────────────────────────────────────────────────────────────────
# WORT PUMP — a real, persistent piece of equipment attached to the boil kettle.
#
# The pump moves wort during Knockout. If the player runs the pump while NO
# pathway is open (the wort has nowhere to go), the pump DEADHEADS: it churns
# against a closed discharge, heats up, and takes damage. Enough accumulated
# damage and the pump needs to be repaired (repair flow handled elsewhere).
#
# Damage is persisted via the "damageable_equipment" save group (same generic
# pattern intended for mash-tun rakes and other wear-prone parts).
#
# The player can left-click the pump on the brewery floor to read its condition.
# ─────────────────────────────────────────────────────────────────────────────
extends StaticBody2D
class_name WortPump

signal damage_changed(damage: float)

## Stable id for save/load. There is one wort pump for now, but the group-based
## save scheme supports more damageable equipment later (rakes, etc.).
@export var equipment_id: String = "wort_pump"

## Damage scale: 0 = pristine, 100 = failed (needs repair).
const MAX_DAMAGE: float = 100.0
## At/above this the pump is considered broken and must be repaired.
const REPAIR_THRESHOLD: float = 100.0

## Visual footprint: same width as the player (28), one quarter the height (14).
const PUMP_WIDTH: float = 28.0
const PUMP_HEIGHT: float = 14.0

var pump_damage: float = 0.0

var _visual: ColorRect
var _popup: PanelContainer
var _popup_label: Label
var _popup_hide_token: int = 0  # guards stale auto-hide timers

# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	add_to_group("damageable_equipment")
	add_to_group("pumps")
	add_to_group("pad_y_target")   # pad Y opens the service menu (mouse: click)
	_visual = get_node_or_null("Visual")
	_build_click_area()
	_build_popup()
	var ps = _ps()
	if ps:
		ps.changed.connect(func(_id: String): _sync_from_state())
	_sync_from_state()

# ─── Wear lives in PumpState (seal + gaskets) ────────────────────────────────

func _ps():
	return get_node_or_null("/root/PumpState")

## PumpState id for this pump.
func pump_id() -> String:
	return "wort_pump" if equipment_id == "" else equipment_id

## Overall damage mirrors PumpState (worse of seal / gaskets).
func _sync_from_state() -> void:
	var ps = _ps()
	if ps:
		pump_damage = float(ps.damage(pump_id()))
	_refresh_visual()

## In use for the WHOLE brew day — any stage, transfer malt through knockout,
## player or staff brew (user 11-17). Can't be serviced then.
func is_running() -> bool:
	var bm := get_tree().get_first_node_in_group("brewhouse_manager")
	if bm == null:
		return false
	return bool(bm.get("is_brewing")) or bool(bm.get("auto_brew_active")) or int(bm.get("current_step")) >= 0

func open_pump_service() -> void:
	PumpServiceMenu.open(pump_id(), Callable(self, "is_running"))

func pad_y_range() -> float:
	return 60.0

func pad_y_use() -> void:
	open_pump_service()

func _build_click_area() -> void:
	var area := Area2D.new()
	area.name = "ClickArea"
	area.input_pickable = true
	area.collision_layer = 0
	area.collision_mask = 0
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(PUMP_WIDTH, PUMP_HEIGHT)
	col.shape = shape
	area.add_child(col)
	add_child(area)
	area.input_event.connect(_on_click_input)

func _build_popup() -> void:
	# A small info card that pops above the pump when clicked.
	_popup = PanelContainer.new()
	_popup.name = "DamagePopup"
	_popup.visible = false
	_popup.position = Vector2(-70, -56)
	_popup.custom_minimum_size = Vector2(140, 0)
	_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup_label = Label.new()
	_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_popup_label.add_theme_font_size_override("font_size", 11)
	_popup.add_child(_popup_label)
	add_child(_popup)

# ─── Click → show condition ──────────────────────────────────────────────────

func _on_click_input(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		open_pump_service()
		get_viewport().set_input_as_handled()

func _show_damage_popup() -> void:
	var tier := _condition_tier()
	_popup_label.text = "WORT PUMP\n%s\nDamage: %d%%" % [tier, int(round(pump_damage))]
	_popup_label.add_theme_color_override("font_color", _condition_color())
	_popup.visible = true
	# Auto-hide after a few seconds, but cancel if re-clicked.
	_popup_hide_token += 1
	var token := _popup_hide_token
	var timer := get_tree().create_timer(3.5)
	timer.timeout.connect(func():
		if token == _popup_hide_token and is_instance_valid(_popup):
			_popup.visible = false
	)

# ─── Damage API (called by the Knockout minigame) ────────────────────────────

## Accrue deadhead damage. `amount` is already scaled by the caller (per-frame).
func add_deadhead_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	var ps = _ps()
	if ps:
		ps.add_deadhead(pump_id(), amount)   # mostly the seal (PumpState)
	else:
		pump_damage = clampf(pump_damage + amount, 0.0, MAX_DAMAGE)
	_sync_from_state()
	damage_changed.emit(pump_damage)

## Normal wear from one brew's pumping (knockout). Drips if the seal leaks.
func add_use_wear(uses: float = 1.0) -> void:
	var ps = _ps()
	if ps:
		ps.add_use_wear(pump_id(), uses, global_position)
	_sync_from_state()
	damage_changed.emit(pump_damage)

## Knockout flow multiplier (a failed pump still runs, at half speed).
func flow_mult() -> float:
	var ps = _ps()
	return float(ps.flow_mult(pump_id())) if ps else 1.0

## Full overhaul (tests / debug). Players replace the seal + gaskets instead.
func repair(_amount: float = MAX_DAMAGE) -> void:
	var ps = _ps()
	if ps:
		ps.set_wear(pump_id(), 0.0, 0.0)
	_sync_from_state()
	damage_changed.emit(pump_damage)

func needs_repair() -> bool:
	return pump_damage >= REPAIR_THRESHOLD

## 1.0 = pristine, 0.0 = destroyed.
func get_condition_pct() -> float:
	return 1.0 - pump_damage / MAX_DAMAGE

# ─── Presentation ────────────────────────────────────────────────────────────

func _condition_tier() -> String:
	if pump_damage >= REPAIR_THRESHOLD: return "NEEDS REPAIR"
	if pump_damage >= 70.0: return "Failing"
	if pump_damage >= 40.0: return "Damaged"
	if pump_damage >= 15.0: return "Worn"
	return "Good"

func _condition_color() -> Color:
	# Green (good) → yellow → orange → red (failed).
	var t := clampf(pump_damage / MAX_DAMAGE, 0.0, 1.0)
	if t < 0.5:
		return Color(0.3, 0.7, 0.4).lerp(Color(0.95, 0.85, 0.3), t / 0.5)
	return Color(0.95, 0.85, 0.3).lerp(Color(0.9, 0.25, 0.2), (t - 0.5) / 0.5)

func _refresh_visual() -> void:
	if _visual:
		_visual.color = _condition_color()

# ─── Save / Load (damageable_equipment group) ────────────────────────────────

func get_save_data() -> Dictionary:
	return {
		"equipment_id": equipment_id,
		"pump_damage": pump_damage,
	}

func load_save_data(data: Dictionary) -> void:
	pump_damage = float(data.get("pump_damage", 0.0))
	# Old saves (before seals + gaskets): the old damage becomes seal wear.
	var ps = _ps()
	if ps and not ps.has_pump(pump_id()) and pump_damage > 0.0:
		ps.set_wear(pump_id(), pump_damage, 0.0)
	_sync_from_state()
	_refresh_visual()
