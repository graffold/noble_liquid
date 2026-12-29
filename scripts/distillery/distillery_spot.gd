# distillery_spot.gd — somewhere to walk up to and press E at the distillery (Area2D): it opens one page
# of DistilleryMenu. The bench and the order board inside, and the lot outside (distillery_lot.gd).
extends Area2D

@export var page: String = "bottles"
@export var prompt: String = "Bottling bench"
@export var reach: Vector2 = Vector2(180, 150)

func _ready() -> void:
	var col := CollisionShape2D.new()
	var sh := RectangleShape2D.new()
	sh.size = reach
	col.shape = sh
	add_child(col)
	body_entered.connect(func(b: Node2D):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if b is CharacterBody2D and vim:
			vim.register(self, self, prompt))
	body_exited.connect(func(b: Node2D):
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if b is CharacterBody2D and vim:
			vim.unregister(self))

func interact_from_manager() -> void:
	var m := DistilleryMenu.new()
	m.page = page
	get_tree().current_scene.add_child(m)
