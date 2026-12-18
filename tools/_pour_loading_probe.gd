extends Node
# Opens main.tscn through the loading screen and logs the pint level every 0.25 s,
# plus any frame that took > 150 ms (a visible freeze).
var _t := 0.0
var _next := 0.0
var _ld: Node = null
func _ready() -> void:
	var sampler := Node.new()
	sampler.set_script(load("res://tools/_pour_loading_sampler.gd"))
	get_tree().root.add_child.call_deferred(sampler)
	NLPourLoading.go_to.call_deferred(get_tree(), "res://scenes/main.tscn")
