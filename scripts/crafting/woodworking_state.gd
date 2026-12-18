# woodworking_state.gd — Autoload "WoodworkingState".
# Turns raw wood/rubber (CraftingInventory) into wood + rubber parts. See
# CraftingStationStateBase for the shared load-and-wait batch mechanics.
extends CraftingStationStateBase

func _ready() -> void:
	station = "wood"
	tree_key = "Main"   # the Woodworking skill tree's data key
