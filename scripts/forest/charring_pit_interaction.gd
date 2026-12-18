# charring_pit_interaction.gd — Area2D over the forest charring pit.
#
# Press E: if idle, load whichever log type you have the most of; if ready,
# collect it. Keeps this a one-button interaction for the phase-1 sketch — a
# picker for which log species to char is a fast-follow.
extends Area2D

@onready var _label: Label = get_node_or_null("Label")

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Charring Pit")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	var cp = get_node_or_null("/root/CharringPitState")
	var gm = get_node_or_null("/root/GameManager")
	if cp == null:
		return
	if cp.is_ready():
		var msg: String = cp.collect()
		if gm and msg != "":
			gm.show_toast(msg, 3.0)
		return
	if cp.is_busy():
		if gm:
			gm.show_toast("Charring pit is busy — ready in %d day(s)." % cp.days_remaining(), 2.5)
		return
	var inv = get_node_or_null("/root/CraftingInventory")
	var best_var := ""
	var best_count := -1
	for v in cp.VALID_LOG_VARS:
		var c: int = inv.get_count(v) if inv else 0
		if c > best_count:
			best_count = c
			best_var = v
	var err: String = cp.start_batch(best_var)
	if gm:
		gm.show_toast(err if err != "" else "Charring pit loaded — ready tomorrow morning.", 3.0)

func _process(_delta: float) -> void:
	if _label == null:
		return
	var cp = get_node_or_null("/root/CharringPitState")
	if cp == null:
		return
	if cp.is_ready():
		_label.text = "Charring Pit — READY (E to collect)"
	elif cp.is_busy():
		_label.text = "Charring Pit — burning (%d day left)" % cp.days_remaining()
	else:
		_label.text = "Charring Pit — E to load logs"
