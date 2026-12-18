# gold_pan_spot.gd — Area2D at the cave's underground pool.
#
# Small random chance of Gold Dust per attempt, on a cooldown. Never depletes
# (panning, not mining) — the pool is also where Clay/Limestone get wet-processed
# in a later pass.
extends Area2D

@export var yield_var: String = "gold_dust"
@export var chance: float = 0.15
@export var cooldown_sec: float = 6.0

var _cooldown_left: float = 0.0

@onready var _label: Label = get_node_or_null("Label")

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Pan for Gold")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	if _cooldown_left > 0.0:
		return
	_cooldown_left = cooldown_sec
	var gm = get_node_or_null("/root/GameManager")
	if randf() <= chance:
		var inv = get_node_or_null("/root/CraftingInventory")
		if inv:
			inv.add(yield_var, 1)
		if gm:
			gm.show_toast("You spot a fleck of gold!", 2.0)
	else:
		if gm:
			gm.show_toast("Nothing this time...", 1.5)

func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if _label:
		_label.text = ("Panning… (%ds)" % int(ceil(_cooldown_left))) if _cooldown_left > 0.0 else "Underground Pool — E to pan for gold"
