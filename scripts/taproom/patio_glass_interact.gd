extends "res://scripts/ui/glass_storage_interaction.gd"
## Patio glass storage (by the container bar): same Glass Storage menu as inside, but
## it's built into the patio, so E opens the menu straight away (no Move option).

func interact_from_manager() -> void:
	_open_menu()
