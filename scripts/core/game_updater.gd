# game_updater.gd — Autoload "GameUpdater".
# Opt-in GitHub release checks, downloads, and a detached helper that replaces
# the install after this process exits. Never touches user:// saves.
extends Node

signal status_changed

const RELEASES_URL := "https://api.github.com/repos/graffold/noble_liquid/releases/latest"
const RELEASES_PAGE := "https://github.com/graffold/noble_liquid/releases/latest"
const USER_AGENT := "NobleLiquid-Updater"
const ASSET_MAC := "NobleLiquid-macOS.zip"
const ASSET_LINUX := "NobleLiquid-linux.tar.gz"
const ASSET_WINDOWS := "NobleLiquid-windows.zip"
const WORK_DIR := "user://updater"

enum State { IDLE, CHECKING, UP_TO_DATE, UPDATE_AVAILABLE, DOWNLOADING, READY, RESTARTING, ERROR }

var settings: UpdateSettings = UpdateSettings.new()
var auto_update: bool = false
var state: int = State.IDLE
var status_text: String = ""
var latest_version: String = ""
var latest_asset_url: String = ""
var latest_asset_name: String = ""
var latest_digest: String = ""
var release_html_url: String = RELEASES_PAGE
var download_path: String = ""
var last_error: String = ""
var self_update_block_reason: String = ""

var _http: HTTPRequest
var _download: HTTPRequest
var _manual_check: bool = false
var _busy: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings.load_from_disk()
	auto_update = settings.auto_update
	_http = HTTPRequest.new()
	_http.timeout = 20.0
	_http.use_threads = true
	add_child(_http)
	_http.request_completed.connect(_on_release_response)
	_download = HTTPRequest.new()
	_download.timeout = 0.0
	_download.use_threads = true
	add_child(_download)
	_download.request_completed.connect(_on_download_response)
	_refresh_block_reason()
	_set_state(State.IDLE, _idle_status())
	if _should_auto_check_on_launch():
		check_for_updates(false)


func state_name() -> String:
	match state:
		State.CHECKING:
			return "checking"
		State.UP_TO_DATE:
			return "up_to_date"
		State.UPDATE_AVAILABLE:
			return "update_available"
		State.DOWNLOADING:
			return "downloading"
		State.READY:
			return "ready"
		State.RESTARTING:
			return "restarting"
		State.ERROR:
			return "error"
		_:
			return "idle"


func set_auto_update(enabled: bool) -> void:
	auto_update = enabled
	settings.set_auto_update(enabled)
	status_changed.emit()
	if enabled and state == State.IDLE:
		check_for_updates(false)


func check_for_updates(manual: bool = true) -> void:
	if _busy:
		return
	_manual_check = manual
	_busy = true
	last_error = ""
	_set_state(State.CHECKING, "Checking for updates…")
	var headers := PackedStringArray([
		"Accept: application/vnd.github+json",
		"User-Agent: %s" % USER_AGENT,
	])
	var err := _http.request(RELEASES_URL, headers)
	if err != OK:
		_fail_check("Could not start the update check.", manual)


func install_available_update() -> void:
	if state != State.UPDATE_AVAILABLE and state != State.READY:
		return
	if state == State.READY:
		_apply_downloaded_update()
		return
	_start_download()


func can_self_update() -> bool:
	_refresh_block_reason()
	return self_update_block_reason == ""


func parse_release_payload(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	var tag := str(data.get("tag_name", data.get("name", "")))
	var html := str(data.get("html_url", RELEASES_PAGE))
	var want := asset_name_for_os(OS.get_name())
	var url := ""
	var digest := ""
	var assets: Variant = data.get("assets", [])
	if typeof(assets) == TYPE_ARRAY:
		for item in assets:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var asset: Dictionary = item
			if str(asset.get("name", "")) == want:
				url = str(asset.get("browser_download_url", ""))
				digest = str(asset.get("digest", ""))
				break
	return {
		"version": GameVersion.normalize(tag),
		"html_url": html,
		"asset_name": want,
		"asset_url": url,
		"digest": digest,
	}


func apply_release_info(info: Dictionary, manual: bool = true) -> void:
	## Testable state transition after a successful GitHub lookup.
	_manual_check = manual
	latest_version = str(info.get("version", ""))
	latest_asset_url = str(info.get("asset_url", ""))
	latest_asset_name = str(info.get("asset_name", ""))
	latest_digest = str(info.get("digest", ""))
	release_html_url = str(info.get("html_url", RELEASES_PAGE))
	if latest_version == "" or GameVersion.parse(latest_version).is_empty():
		_fail_check("The latest release did not include a version.", manual)
		return
	if not GameVersion.is_newer(latest_version, GameVersion.installed()):
		_busy = false
		_set_state(State.UP_TO_DATE, "Up to date")
		return
	if latest_asset_url == "":
		_fail_check("The latest release has no build for this computer.", manual)
		return
	_busy = false
	_set_state(State.UPDATE_AVAILABLE, "Update available: %s" % latest_version)
	if auto_update and not manual:
		_start_download()
	elif auto_update and manual:
		_start_download()


func asset_name_for_os(os_name: String) -> String:
	match os_name:
		"macOS":
			return ASSET_MAC
		"Windows":
			return ASSET_WINDOWS
		_:
			return ASSET_LINUX


func verify_download(path: String, digest: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var size := f.get_length()
	if size < 64:
		return false
	var magic := f.get_buffer(4)
	f.close()
	if path.ends_with(".zip") or latest_asset_name.ends_with(".zip"):
		if magic.size() < 2 or magic[0] != 0x50 or magic[1] != 0x4B:
			return false
	elif path.ends_with(".gz") or latest_asset_name.ends_with(".tar.gz"):
		if magic.size() < 2 or magic[0] != 0x1F or magic[1] != 0x8B:
			return false
	var expect := _sha256_from_digest(digest)
	if expect != "":
		return _file_sha256(path) == expect
	return true


func helper_script_unix() -> String:
	return """#!/bin/bash
set -euo pipefail
PID="$1"
PKG="$2"
TARGET="$3"
KIND="$4"
for _ in $(seq 1 200); do
  if ! kill -0 "$PID" 2>/dev/null; then
    break
  fi
  sleep 0.2
done
sleep 0.4
WORKDIR="$(mktemp -d)"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT
case "$KIND" in
  macos)
    unzip -q "$PKG" -d "$WORKDIR"
    APP="$(find "$WORKDIR" -name '*.app' -maxdepth 3 | head -n 1)"
    if [ -z "$APP" ]; then
      echo "update package had no app" >&2
      exit 1
    fi
    BACKUP="${TARGET}.nl-old"
    rm -rf "$BACKUP"
    if [ -d "$TARGET" ]; then
      mv "$TARGET" "$BACKUP"
    fi
    ditto "$APP" "$TARGET"
    xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
    rm -rf "$BACKUP"
    open "$TARGET"
    ;;
  linux)
    tar -xzf "$PKG" -C "$WORKDIR"
    BIN="$(find "$WORKDIR" -type f -name 'NobleLiquid*' | head -n 1)"
    if [ -z "$BIN" ]; then
      echo "update package had no Linux binary" >&2
      exit 1
    fi
    BACKUP="${TARGET}.nl-old"
    rm -f "$BACKUP"
    if [ -f "$TARGET" ]; then
      mv "$TARGET" "$BACKUP"
    fi
    cp "$BIN" "$TARGET"
    chmod +x "$TARGET"
    rm -f "$BACKUP"
    "$TARGET" >/dev/null 2>&1 &
    ;;
  *)
    echo "unknown update kind $KIND" >&2
    exit 1
    ;;
esac
rm -f "$PKG"
"""


func helper_script_windows() -> String:
	return """param(
  [Parameter(Mandatory=$true)][int]$ProcessId,
  [Parameter(Mandatory=$true)][string]$Package,
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$ExePath
)
$ErrorActionPreference = 'Stop'
try { Wait-Process -Id $ProcessId -Timeout 60 } catch {}
Start-Sleep -Milliseconds 400
$work = Join-Path $env:TEMP ('nl-update-' + [guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $work | Out-Null
try {
  Expand-Archive -LiteralPath $Package -DestinationPath $work -Force
  Get-ChildItem -LiteralPath $work -Force | ForEach-Object {
    $dest = Join-Path $InstallDir $_.Name
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force
  }
  Start-Process -FilePath $ExePath
} finally {
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $Package -Force -ErrorAction SilentlyContinue
}
"""


func _should_auto_check_on_launch() -> bool:
	if not auto_update:
		return false
	if DisplayServer.get_name() == "headless":
		return false
	for arg in OS.get_cmdline_args():
		if arg == "--script" or str(arg).ends_with(".gd"):
			return false
	return true


func _on_release_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code == 403 or code == 429 or code < 200 or code >= 300:
		_fail_check("Could not reach GitHub.", _manual_check)
		return
	var info := parse_release_payload(body.get_string_from_utf8())
	if info.is_empty():
		_fail_check("GitHub sent an unreadable release.", _manual_check)
		return
	apply_release_info(info, _manual_check)


func _start_download() -> void:
	if latest_asset_url == "":
		_fail_check("No download URL for this platform.", true)
		return
	_ensure_work_dir()
	download_path = ProjectSettings.globalize_path(WORK_DIR.path_join(latest_asset_name))
	_download.download_file = download_path
	_busy = true
	_set_state(State.DOWNLOADING, "Downloading %s…" % latest_version)
	var headers := PackedStringArray(["User-Agent: %s" % USER_AGENT])
	var err := _download.request(latest_asset_url, headers)
	if err != OK:
		_busy = false
		_set_state(State.ERROR, "Could not start the download.")


func _on_download_response(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		_set_state(State.ERROR, "Download failed.")
		return
	if not verify_download(download_path, latest_digest):
		_set_state(State.ERROR, "The download did not look like a Noble Liquid build.")
		return
	_set_state(State.READY, "Update ready")
	if auto_update and _on_title_screen():
		_apply_downloaded_update()
	elif auto_update:
		status_text = "Update ready — restart from Settings"
		status_changed.emit()


func _apply_downloaded_update() -> void:
	if not can_self_update():
		_set_state(State.UPDATE_AVAILABLE, self_update_block_reason)
		return
	if download_path == "" or not FileAccess.file_exists(download_path):
		_set_state(State.ERROR, "The downloaded update is missing.")
		return
	var helper := _write_helper()
	if helper == "":
		_set_state(State.ERROR, "Could not write the updater helper.")
		return
	var args := _helper_args(helper)
	if args.is_empty():
		_set_state(State.ERROR, "Could not find this install to replace.")
		return
	_set_state(State.RESTARTING, "Restarting to finish the update…")
	var exe := str(args[0])
	var rest: PackedStringArray = args[1]
	var pid := OS.create_process(exe, rest)
	if pid <= 0:
		_set_state(State.ERROR, "Could not start the updater helper.")
		return
	get_tree().quit()


func _write_helper() -> String:
	_ensure_work_dir()
	if OS.get_name() == "Windows":
		var path := ProjectSettings.globalize_path(WORK_DIR.path_join("apply_update.ps1"))
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return ""
		f.store_string(helper_script_windows())
		f.close()
		return path
	var unix_path := ProjectSettings.globalize_path(WORK_DIR.path_join("apply_update.sh"))
	var uf := FileAccess.open(unix_path, FileAccess.WRITE)
	if uf == null:
		return ""
	uf.store_string(helper_script_unix())
	uf.close()
	OS.execute("chmod", ["+x", unix_path])
	return unix_path


func _helper_args(helper: String) -> Array:
	var pid := str(OS.get_process_id())
	var pkg := download_path
	match OS.get_name():
		"macOS":
			var app := macos_bundle_path()
			if app == "":
				return []
			return ["/bin/bash", PackedStringArray([helper, pid, pkg, app, "macos"])]
		"Windows":
			var exe := OS.get_executable_path()
			var install_dir := exe.get_base_dir()
			return ["powershell.exe", PackedStringArray([
				"-NoProfile", "-ExecutionPolicy", "Bypass", "-File", helper,
				pid, pkg, install_dir, exe,
			])]
		_:
			var bin := linux_binary_path()
			if bin == "":
				return []
			return ["/bin/bash", PackedStringArray([helper, pid, pkg, bin, "linux"])]


func macos_bundle_path() -> String:
	var p := OS.get_executable_path()
	while p != "" and p != "/":
		if p.ends_with(".app"):
			return p
		var parent := p.get_base_dir()
		if parent == p:
			break
		p = parent
	return ""


func linux_binary_path() -> String:
	var p := OS.get_executable_path()
	if p == "":
		return ""
	return p


func install_target_path() -> String:
	match OS.get_name():
		"macOS":
			return macos_bundle_path()
		"Windows":
			return OS.get_executable_path().get_base_dir()
		_:
			return linux_binary_path()


func _refresh_block_reason() -> void:
	self_update_block_reason = ""
	if OS.has_feature("editor"):
		self_update_block_reason = "Running from the Godot editor. Download the latest build from GitHub."
		return
	var exe_name := OS.get_executable_path().get_file().to_lower()
	if exe_name.begins_with("godot"):
		self_update_block_reason = "Running from the Godot editor. Download the latest build from GitHub."
		return
	if OS.has_feature("web"):
		self_update_block_reason = "This web build cannot replace itself. Open the GitHub release."
		return
	var target := install_target_path()
	if target == "":
		self_update_block_reason = "Could not find the installed app. Download the latest build from GitHub."
		return
	if not _path_is_writable(target):
		self_update_block_reason = "This install folder is not writable. Download the latest build from GitHub."
		return


func _path_is_writable(target: String) -> bool:
	var dir := target
	if FileAccess.file_exists(target) or not target.ends_with(".app"):
		if not DirAccess.dir_exists_absolute(target):
			dir = target.get_base_dir()
	var probe := dir.path_join(".nl-write-test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("ok")
	f.close()
	DirAccess.remove_absolute(probe)
	return true


func _fail_check(message: String, manual: bool) -> void:
	_busy = false
	last_error = message
	if manual:
		_set_state(State.ERROR, message)
	else:
		_set_state(State.IDLE, _idle_status())


func _idle_status() -> String:
	return "Version %s" % GameVersion.installed()


func _set_state(next: int, text: String) -> void:
	state = next
	status_text = text
	status_changed.emit()


func _ensure_work_dir() -> void:
	var abs_dir := ProjectSettings.globalize_path(WORK_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)


func _on_title_screen() -> bool:
	var scene := get_tree().current_scene
	return scene != null and str(scene.scene_file_path).ends_with("title_screen.tscn")


func _sha256_from_digest(digest: String) -> String:
	var d := digest.strip_edges().to_lower()
	if d.begins_with("sha256:"):
		return d.substr(7)
	if d.length() == 64 and d.is_valid_hex_number():
		return d
	return ""


func _file_sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		var chunk := f.get_buffer(1024 * 1024)
		if chunk.is_empty():
			break
		ctx.update(chunk)
	f.close()
	return ctx.finish().hex_encode()
