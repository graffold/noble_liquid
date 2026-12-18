# ui_manager.gd — Attach to a CanvasLayer node in the scene
extends CanvasLayer
class_name UIManager

var money_label: Label       = null
var date_label: Label        = null
var hour_label: Label        = null
var stamina_bar: ProgressBar = null
var hud: Control             = null

func _ready() -> void:
	hud         = get_node_or_null("HUD")
	money_label = get_node_or_null("HUD/MoneyLabel")
	date_label  = get_node_or_null("HUD/DateLabel")
	hour_label  = get_node_or_null("HUD/HourLabel")
	stamina_bar = get_node_or_null("HUD/StaminaBar")
	# Connect to autoloads safely
	var em = get_node_or_null("/root/EconomyManager")
	if em and em.has_signal("money_changed"):
		em.money_changed.connect(_on_money_changed)
	var tm = get_node_or_null("/root/TimeManager")
	if tm:
		if tm.has_signal("day_changed"):
			tm.day_changed.connect(_on_day_changed)
		if tm.has_signal("hour_changed"):
			tm.hour_changed.connect(_on_hour_changed)
	show_hud()

func show_hud() -> void:
	if hud:
		hud.visible = true

func hide_hud() -> void:
	if hud:
		hud.visible = false

func _on_money_changed(amount: float) -> void:
	if money_label:
		money_label.text = "$%.2f" % amount

func _on_day_changed(_day: int, _month: int, year: int) -> void:
	if date_label:
		var tm = get_node_or_null("/root/TimeManager")
		if tm and tm.has_method("formatted_date"):
			date_label.text = tm.formatted_date()

func _on_hour_changed(hour: int) -> void:
	if hour_label:
		var suffix = "AM" if hour < 12 else "PM"
		var display_hour = hour if hour <= 12 else hour - 12
		if display_hour == 0:
			display_hour = 12
		hour_label.text = "%d:00 %s" % [display_hour, suffix]

func update_stamina(percent: float) -> void:
	if stamina_bar:
		stamina_bar.value = percent * 100.0

func show_notification(text: String, duration: float = 3.0) -> void:
	var label = Label.new()
	label.text = text
	label.position = Vector2(get_viewport().get_visible_rect().size.x / 2.0 - 100, 80)
	add_child(label)
	await get_tree().create_timer(duration).timeout
	if is_instance_valid(label):
		label.queue_free()
