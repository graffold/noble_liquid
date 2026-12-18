# metal_shop_state.gd — Autoload "MetalShopState".
# Turns raw ore/stone (CraftingInventory) into metal + advanced parts. See
# CraftingStationStateBase for the shared load-and-wait batch mechanics.
extends CraftingStationStateBase

func _ready() -> void:
	station = "metal"
	tree_key = "Metalworking"
