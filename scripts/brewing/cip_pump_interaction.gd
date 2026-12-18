# cip_pump_interaction.gd — E-key on the portable CIP pump cart.
#   Free pump    → E grabs the handle and you WALK it around (cart rolls in front
#                  of you); E again parks it (see CipPumpCart push mode — the park
#                  press is caught by VesselInteractionManager first).
#   Hooked to a tank → E just tells you which tank it's on (can't be moved).
extends Area2D

func _ready() -> void:
	input_pickable = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, get_parent(), "CIP Pump")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var cart = get_parent()
		if cart and cart.has_method("is_pushed") and cart.is_pushed():
			return   # walking it — stay registered
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var cart = get_parent()
	if cart == null or not cart.has_method("start_push"):
		return
	if cart.is_pushed():
		cart.stop_push()
		_toast("Parked the CIP pump.")
		return
	if cart.bound_tank_id() >= 0:
		var msg: String = "CIP pump is hooked up to %s." % cart.bound_tank_name()
		if not cart.is_running():
			msg += " Waiting for you to rinse & start the sanitizer."
		_toast(msg)
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var why: String = cart.start_push(player)
	_toast(why if why != "" else "Walking the CIP pump — press E to park it.")

func _toast(msg: String) -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm and gm.has_method("show_toast"):
		gm.show_toast(msg, 2.5)
