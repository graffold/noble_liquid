class_name UpdateSettings
extends RefCounted
## Persisted player preference for opt-in auto-update. Lives next to saves in
## user:// and is never touched by the install helper.

const DEFAULT_PATH := "user://noble_liquid_settings.cfg"
const SECTION := "updates"
const KEY_AUTO := "auto_update"

var path: String = DEFAULT_PATH
var auto_update: bool = false


func load_from_disk() -> void:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		auto_update = false
		return
	auto_update = bool(cf.get_value(SECTION, KEY_AUTO, false))


func save_to_disk() -> void:
	var cf := ConfigFile.new()
	cf.load(path)
	cf.set_value(SECTION, KEY_AUTO, auto_update)
	cf.save(path)


func set_auto_update(enabled: bool) -> void:
	auto_update = enabled
	save_to_disk()
