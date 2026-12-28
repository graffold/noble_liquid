# game_updater_test.gd — version compare, settings persistence, updater states.
# Run: godot --headless --path . --script res://scripts/tests/game_updater_test.gd
extends SceneTree

var fail := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	print("[UPDATER] %s %s" % ["ok  " if ok else "FAIL", msg])
	if not ok:
		fail += 1


func _run() -> void:
	await process_frame
	var GV = load("res://scripts/core/game_version.gd")
	var US = load("res://scripts/core/update_settings.gd")
	var GU = load("res://scripts/core/game_updater.gd")

	_check(GV.parse("v0.1.7") == [0, 1, 7], "parses a leading v")
	_check(GV.parse("0.1.8") == [0, 1, 8], "parses a bare version")
	_check(GV.parse("1.2") == [1, 2, 0], "missing patch counts as 0")
	_check(GV.parse("dev").is_empty(), "dev is not a release version")
	_check(GV.compare("v0.1.7", "0.1.8") < 0, "v0.1.7 is older than 0.1.8")
	_check(GV.compare("0.1.8", "v0.1.8") == 0, "v prefix does not change equality")
	_check(GV.is_newer("0.2.0", "0.1.9"), "0.2.0 is newer than 0.1.9")
	_check(not GV.is_newer("0.1.6", "0.1.6"), "same version is not newer")
	_check(GV.is_newer("0.1.7", "dev"), "a release is newer than a dev build")
	_check(GV.installed() != "", "installed version is never empty")

	var cfg_path := "user://updater_test_settings.cfg"
	if FileAccess.file_exists(cfg_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	var settings = US.new()
	settings.path = cfg_path
	settings.load_from_disk()
	_check(settings.auto_update == false, "auto-update defaults to off")
	settings.set_auto_update(true)
	var again = US.new()
	again.path = cfg_path
	again.load_from_disk()
	_check(again.auto_update == true, "auto-update stays on after reload")
	again.set_auto_update(false)
	settings.load_from_disk()
	_check(settings.auto_update == false, "auto-update can be turned back off")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))

	var updater = root.get_node_or_null("/root/GameUpdater")
	_check(updater != null, "GameUpdater autoload is present")
	if updater == null:
		print("[UPDATER] FAIL missing autoload")
		quit(1)
		return

	_check(updater.asset_name_for_os("macOS") == "NobleLiquid-macOS.zip", "macOS asset name")
	_check(updater.asset_name_for_os("Linux") == "NobleLiquid-linux.tar.gz", "Linux asset name")
	_check(updater.asset_name_for_os("Windows") == "NobleLiquid-windows.zip", "Windows asset name")

	var payload := JSON.stringify({
		"tag_name": "v9.9.9",
		"html_url": "https://github.com/graffold/noble_liquid/releases/tag/v9.9.9",
		"assets": [
			{"name": updater.asset_name_for_os(OS.get_name()), "browser_download_url": "https://example.test/build", "digest": "sha256:abcd"},
		],
	})
	var info: Dictionary = updater.parse_release_payload(payload)
	_check(str(info.get("version", "")) == "9.9.9", "release payload strips the v prefix")
	_check(str(info.get("asset_url", "")) == "https://example.test/build", "release payload picks the platform asset")

	updater.apply_release_info({
		"version": GameVersion.installed() if not GameVersion.is_dev(GameVersion.installed()) else "0.0.1",
		"html_url": "https://example.test",
		"asset_name": updater.asset_name_for_os(OS.get_name()),
		"asset_url": "https://example.test/build",
		"digest": "",
	}, true)
	if GameVersion.is_dev(GameVersion.installed()):
		_check(updater.state_name() == "update_available", "dev build sees a numbered release as an update")
	else:
		_check(updater.state_name() == "up_to_date", "same installed version reports up to date")

	updater.apply_release_info({
		"version": "99.0.0",
		"html_url": "https://example.test",
		"asset_name": updater.asset_name_for_os(OS.get_name()),
		"asset_url": "https://example.test/build",
		"digest": "",
	}, true)
	_check(updater.state_name() == "update_available", "a newer release reports update available")
	_check("99.0.0" in updater.status_text, "status names the new version")

	updater.apply_release_info({"version": "", "asset_url": ""}, true)
	_check(updater.state_name() == "error", "a blank release is an error on a manual check")

	updater._fail_check("offline", false)
	_check(updater.state_name() == "idle", "an automatic check fails silently")

	_check(updater.helper_script_unix().contains("com.apple.quarantine"), "mac helper strips quarantine")
	_check(updater.helper_script_unix().contains("chmod +x"), "linux helper marks the binary executable")
	_check(updater.helper_script_windows().contains("Expand-Archive"), "windows helper unpacks the zip")
	_check(updater.can_self_update() == false, "headless editor/test runs skip self-replacement")
	_check(str(updater.self_update_block_reason) != "", "blocked self-update explains why")

	var zip_path := ProjectSettings.globalize_path("user://updater_test.zip")
	var filler := FileAccess.open(zip_path, FileAccess.WRITE)
	var bytes := PackedByteArray()
	bytes.append_array(PackedByteArray([0x50, 0x4B, 0x03, 0x04]))
	for i in 80:
		bytes.append(0)
	filler.store_buffer(bytes)
	filler.close()
	updater.latest_asset_name = "NobleLiquid-macOS.zip"
	_check(updater.verify_download(zip_path, ""), "zip magic is accepted")
	_check(not updater.verify_download(zip_path, "sha256:" + "00".repeat(32)), "a wrong digest is rejected")
	DirAccess.remove_absolute(zip_path)

	print("[UPDATER] ", "PASS" if fail == 0 else "%d FAILED" % fail)
	quit(1 if fail else 0)
