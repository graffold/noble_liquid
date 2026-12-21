# health_check.ps1 - the Health Bot. Looks for errors in the game's code and
# runs every headless test, then writes one report you (or Claude's /fix-bot)
# can work through.
#
#   1. lint   cheap text checks for corruption that has crashed the game before
#             (stray character before a line's tabs, := on global max()/min())
#   2. scan   full `--headless --editor` project scan - the parse/import authority
#   3. tests  every *_smoke.gd / *_test.gd in scripts/tests + tools/test_*.gd,
#             each with a timeout. A test FAILS on a non-zero exit, a timeout, OR
#             any SCRIPT ERROR / Parse Error in its log (a broken class can
#             silently resolve to bare GDScript while the test still prints OK).
#   4. bot    (-Bot) the Brewery Bot's full grain-to-glass playthrough
#   5. menus  (-Menus) the Menu Visibility Bot (tools\menu_vis_bot.gd): opens every menu,
#             flips tabs / toggles / dropdowns, and fails on any button off-screen,
#             covered, or up without MenuStack.push() at 1280x720 (1024x600 tight-fit
#             hits are listed, not counted)
#
# Run from the project folder:
#   powershell -ExecutionPolicy Bypass -File tools\health_check.ps1
#   ... -Quick            lint + scan only (seconds, not minutes)
#   ... -Bot              also run the Brewery Bot
#   ... -Menus            also run the Menu Visibility Bot (works with -Quick too)
#   ... -Only sku,staff   only tests whose file name contains one of these
#   ... -Timeout 300      per-test timeout in seconds (default 180)
#
# Output: bot_reports\health_latest.md (+ a timestamped copy)
# Exit code: number of problems found (0 = healthy)
param(
	[switch]$Quick,
	[switch]$Bot,
	[switch]$Menus,
	[string[]]$Only = @(),
	[int]$Timeout = 180,
	[string]$Godot = "C:\Users\lsosb\godot_bin\Godot_v4.6.2-stable_win64_console.exe"
)

$ErrorActionPreference = "Continue"
$Project = Split-Path -Parent $PSScriptRoot
$Reports = Join-Path $Project "bot_reports"
$Logs = Join-Path $Reports "health_logs"
New-Item -ItemType Directory -Force $Logs | Out-Null
Get-ChildItem $Logs -Filter *.log -ErrorAction SilentlyContinue | Remove-Item -Force

# Not real tests: screenshot/preview tools that need a GPU window.
# The _packer_pad_* tools also load the "Test: driving" save (slot 2) and crash
# headless; run them by hand in a window: --path . --script <test> (no --headless).
$Skip = @("gpu3d_capture_test", "lesson_screenshots", "_computer_pad_test",
	"_packer_pad_cursor_test", "_packer_pad_flow_test")
# Lines in a log that mean something actually broke.
$ErrorPattern = "SCRIPT ERROR|Parse Error|Failed to load script|Compile Error|Could not resolve|Invalid call|Nonexistent function|Trying to assign value|Cannot infer the type|ERROR: .*\.gd"

$report = New-Object System.Collections.Generic.List[string]
$problems = 0
$started = Get-Date

function Add-Line([string]$s) { $report.Add($s) }

function Invoke-Godot([string[]]$GodotArgs, [string]$LogName, [int]$Secs) {
	$out = Join-Path $Logs "$LogName.log"
	$err = Join-Path $Logs "$LogName.err.log"
	$p = Start-Process -FilePath $Godot -ArgumentList $GodotArgs -WorkingDirectory $Project `
		-RedirectStandardOutput $out -RedirectStandardError $err -NoNewWindow -PassThru
	$null = $p.Handle  # PS 5.1: without touching Handle, ExitCode comes back empty
	$timedOut = -not $p.WaitForExit($Secs * 1000)
	if ($timedOut) { try { $p.Kill() } catch {} ; Start-Sleep -Milliseconds 300 }
	$text = ""
	if (Test-Path $out) { $text += [IO.File]::ReadAllText($out) }
	if (Test-Path $err) { $text += "`n" + [IO.File]::ReadAllText($err); Remove-Item $err -Force }
	[IO.File]::WriteAllText($out, $text)
	$code = if ($timedOut) { -1 } else { $p.ExitCode }
	$errs = @($text -split "`r?`n" | Where-Object { $_ -match $ErrorPattern } | Select-Object -Unique)
	return @{ Code = $code; TimedOut = $timedOut; Errors = $errs; Log = $out }
}

# -- 1. lint ----------------------------------------------------------------
Write-Host "[1/4] lint..."
Add-Line "## 1. Lint"
$lintHits = New-Object System.Collections.Generic.List[string]
$gdFiles = Get-ChildItem -Path (Join-Path $Project "scripts"), (Join-Path $Project "tools"), (Join-Path $Project "scenes") `
	-Recurse -Filter *.gd -ErrorAction SilentlyContinue |
	Where-Object { $_.FullName -notmatch "OLD DO NOT USE" }
foreach ($f in $gdFiles) {
	$rel = $f.FullName.Substring($Project.Length + 1)
	$n = 0
	foreach ($line in [IO.File]::ReadAllLines($f.FullName)) {
		$n++
		# A stray character glued in front of a line's indentation (the 2026-07 cave crash).
		if ($line -match "^[^\t #`"'/\s]\t") { $lintHits.Add("- ``${rel}:$n`` stray character before indentation: ``$($line.Trim())``") }
		# := can't infer through the global Variant max()/min() - fatal in base classes.
		# (Only the bare global call: Vector2.clamp() and float(max(..)) are typed and fine.)
		if ($line -match ":=\s*([^#]*[\s*/+\-])?(max|min|clamp)\(" -and $line -notmatch "^\s*#") {
			$lintHits.Add("- ``${rel}:$n`` ``:=`` on Variant ``max/min/clamp`` (use maxf/minf/clampf or an explicit type): ``$($line.Trim())``")
		}
	}
}
if ($lintHits.Count -eq 0) { Add-Line "Clean ($($gdFiles.Count) .gd files)." }
else {
	# Lint hits are warnings (many := max() leaves compile fine); they don't count as problems
	# unless the scan or a test also breaks.
	Add-Line "$($lintHits.Count) warning(s) - only fix these if the scan/tests point at the same file:"
	$lintHits | Select-Object -First 60 | ForEach-Object { Add-Line $_ }
	if ($lintHits.Count -gt 60) { Add-Line "- ...and $($lintHits.Count - 60) more" }
}

# -- 2. full editor scan ----------------------------------------------------
Write-Host "[2/4] full editor scan..."
Add-Line ""
Add-Line "## 2. Editor scan"
$scan = Invoke-Godot @("--headless", "--path", "`"$Project`"", "--editor", "--quit-after", "200") "scan" 600
if ($scan.TimedOut) { $problems++; Add-Line "**TIMED OUT** after 600s." }
if ($scan.Errors.Count -eq 0) { Add-Line "Clean." }
else {
	$problems += $scan.Errors.Count
	Add-Line "**$($scan.Errors.Count) error line(s):**"
	Add-Line '```'
	$scan.Errors | Select-Object -First 80 | ForEach-Object { Add-Line $_ }
	Add-Line '```'
}

# -- 3. headless tests ------------------------------------------------------
$results = @()
if (-not $Quick) {
	$tests = @()
	$tests += Get-ChildItem (Join-Path $Project "scripts\tests") -Filter *.gd |
		Where-Object { $_.BaseName -match "(_smoke|_test)$" }
	$tests += Get-ChildItem (Join-Path $Project "tools") -Filter "test_*.gd"
	$tests = $tests | Where-Object { $Skip -notcontains $_.BaseName }
	if ($Only.Count -gt 0) {
		$tests = $tests | Where-Object { $name = $_.BaseName; @($Only | Where-Object { $name -like "*$_*" }).Count -gt 0 }
	}
	$i = 0
	foreach ($t in $tests) {
		$i++
		$res = "res://" + $t.FullName.Substring($Project.Length + 1).Replace("\", "/")
		Write-Host ("[3/4] test {0}/{1}  {2}" -f $i, $tests.Count, $t.BaseName)
		$t0 = Get-Date
		$r = Invoke-Godot @("--headless", "--path", "`"$Project`"", "--script", $res) $t.BaseName $Timeout
		$ok = (-not $r.TimedOut) -and $r.Code -eq 0 -and $r.Errors.Count -eq 0
		if (-not $ok) { $problems++ }
		$results += [pscustomobject]@{ Name = $t.BaseName; Res = $res; Ok = $ok; Code = $r.Code
			TimedOut = $r.TimedOut; Errors = $r.Errors; Secs = [int]((Get-Date) - $t0).TotalSeconds; Log = $r.Log }
	}
}
Add-Line ""
Add-Line "## 3. Tests"
if ($Quick) { Add-Line "Skipped (-Quick)." }
else {
	$pass = @($results | Where-Object Ok).Count
	Add-Line "$pass / $($results.Count) passed."
	Add-Line ""
	Add-Line "| | test | exit | secs |"
	Add-Line "|---|---|---|---|"
	foreach ($r in $results) {
		$mark = if ($r.Ok) { "ok" } elseif ($r.TimedOut) { "**TIMEOUT**" } else { "**FAIL**" }
		Add-Line "| $mark | $($r.Name) | $($r.Code) | $($r.Secs) |"
	}
	foreach ($r in ($results | Where-Object { -not $_.Ok })) {
		Add-Line ""
		Add-Line "### FAIL: $($r.Name)"
		Add-Line "Rerun: ``Godot_v4.6.2-stable_win64_console.exe --headless --path . --script $($r.Res)``"
		Add-Line "Log: ``$($r.Log.Substring($Project.Length + 1))``"
		Add-Line '```'
		if ($r.TimedOut) { Add-Line "timed out after ${Timeout}s" }
		if ($r.Errors.Count -gt 0) { $r.Errors | Select-Object -First 30 | ForEach-Object { Add-Line $_ } }
		else {
			# No error line - show the tail so the failed assertion is visible.
			Get-Content $r.Log -Tail 25 | ForEach-Object { Add-Line $_ }
		}
		Add-Line '```'
	}
}

# -- 4. brewery bot ---------------------------------------------------------
Add-Line ""
Add-Line "## 4. Brewery Bot"
if ($Bot -and -not $Quick) {
	Write-Host "[4/4] brewery bot (several minutes)..."
	$b = Invoke-Godot @("--headless", "--path", "`"$Project`"", "-s", "res://scripts/tests/brewery_bot.gd") "brewery_bot" 1800
	if ($b.TimedOut) { $problems++; Add-Line "**TIMED OUT** after 30 min." }
	elseif ($b.Code -ne 0 -or $b.Errors.Count -gt 0) {
		$problems++
		Add-Line "**$($b.Code) failed check(s), $($b.Errors.Count) error line(s).** Journal: ``bot_reports/bot_journal_latest.md``"
		Add-Line '```'
		$b.Errors | Select-Object -First 30 | ForEach-Object { Add-Line $_ }
		Add-Line '```'
	}
	else { Add-Line "Played grain-to-glass clean. Journal: ``bot_reports/bot_journal_latest.md``" }
}
else { Add-Line "Skipped (run with -Bot)." }

# -- 5. menu visibility bot -------------------------------------------------
Add-Line ""
Add-Line "## 5. Menu Visibility Bot"
if ($Menus) {
	Write-Host "[5/5] menu visibility bot (a few minutes)..."
	$m = Invoke-Godot @("--headless", "--path", "`"$Project`"", "-s", "res://tools/menu_vis_bot.gd") "menu_vis_bot" 1800
	$summary = @([IO.File]::ReadAllText($m.Log) -split "`r?`n" | Where-Object { $_ -match "^=== Menu Visibility Bot" }) | Select-Object -Last 1
	if ($m.TimedOut) { $problems++; Add-Line "**TIMED OUT** after 30 min." }
	elseif ($m.Code -ne 0) {
		# exit code = offenders at 1280x720 + canaries the bot failed to catch
		$problems += [math]::Max(1, $m.Code)
		Add-Line "**$($m.Code) offender(s).** Report: ``bot_reports/menu_vis_latest.md``"
	}
	else { Add-Line "Every menu fits at 1280x720, nothing covers a button, and every pop-up counts as a menu. Report: ``bot_reports/menu_vis_latest.md``" }
	if ($summary) { Add-Line "``$summary``" }
	if ($m.Errors.Count -gt 0) {
		# The bot presses buttons out of their usual context, so game-code errors it shakes loose
		# are listed for a look but don't count as menu problems.
		Add-Line ""
		Add-Line "$($m.Errors.Count) game error line(s) hit while pressing buttons (not counted):"
		Add-Line '```'
		$m.Errors | Select-Object -First 20 | ForEach-Object { Add-Line $_ }
		Add-Line '```'
	}
}
else { Add-Line "Skipped (run with -Menus)." }

# -- write report -----------------------------------------------------------
$mins = [math]::Round(((Get-Date) - $started).TotalMinutes, 1)
$verdict = if ($problems -eq 0) { "HEALTHY" } else { "$problems PROBLEM(S)" }
$head = @("# Health Bot - $verdict", "", "$(Get-Date -Format 'yyyy-MM-dd HH:mm') - $mins min - Godot 4.6.2", "")
$text = ($head + $report) -join "`r`n"
$stamp = Get-Date -Format "yyyy-MM-ddTHH-mm-ss"
[IO.File]::WriteAllText((Join-Path $Reports "health_latest.md"), $text)
[IO.File]::WriteAllText((Join-Path $Reports "health_$stamp.md"), $text)
Write-Host ""
Write-Host "Health Bot: $verdict  ->  bot_reports\health_latest.md"
exit $problems
