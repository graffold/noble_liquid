# rubber_tree_node.gd — Area2D for a rubber tree tap.
#
# Different verb from tree_node.gd on purpose (species-specific tools): tapping
# never fells the tree, it's a small trickle yield on a short cooldown instead
# of an HP-based felling. Feeds gaskets/insulation/epoxy-floor stock.
extends Area2D
class_name RubberTreeNode

@export var node_id: String = ""
@export var yield_var: String = "rubber_raw"
@export var yield_per_tap: int = 1
@export var tap_cooldown_sec: float = 8.0
## Rubber trees are tapped, never felled — the solid block stays on
## permanently (see tree_node.gd for the felling species, which disables
## theirs once reduced to a stump).
@export var block_size: Vector2 = Vector2(34, 50)

var _cooldown_left: float = 0.0

@onready var _label: Label = get_node_or_null("Label")

func _ready() -> void:
	if node_id == "":
		node_id = "rubber_%d" % get_instance_id()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_build_solid_block()

## A living tree physically blocks movement — see tree_node.gd's identical
## helper for the fuller rationale (this used to be Area2D-only, which never
## collides with a CharacterBody2D, so the player could walk straight through).
func _build_solid_block() -> void:
	var body := StaticBody2D.new()
	body.name = "SolidBlock"
	add_child(body)
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = block_size
	col.shape = shape
	body.add_child(col)

func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.register(self, self, "Rubber Tree (Tap)")

func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		var vim = get_node_or_null("/root/VesselInteractionManager")
		if vim:
			vim.unregister(self)

func interact_from_manager() -> void:
	if _cooldown_left > 0.0:
		return
	var inv = get_node_or_null("/root/CraftingInventory")
	if inv:
		inv.add(yield_var, yield_per_tap)
	_cooldown_left = tap_cooldown_sec
	_refresh_label()

func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(0.0, _cooldown_left - delta)
		_refresh_label()

func _refresh_label() -> void:
	if _label == null:
		return
	_label.text = ("Tapping… (%ds)" % int(ceil(_cooldown_left))) if _cooldown_left > 0.0 else "Rubber Tree"
