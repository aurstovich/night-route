param(
    [string]$Godot = "E:\tools\Godot\Godot_v4.7.2-stable_win64_console.exe"
)
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$tmp = Join-Path $env:TEMP "nightroute_tests"
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$results = @()

function Run-Case([string]$name, [string[]]$arguments) {
    $log = Join-Path $tmp ($name + ".log")
    $err = $log + ".err"
    $argLine = $arguments -join " "
    $cmdLine = '""{0}" {1} > "{2}" 2> "{3}""' -f $Godot, $argLine, $log, $err
    & cmd.exe /c $cmdLine | Out-Null
    $code = $LASTEXITCODE
    return @{ name = $name; code = $code; log = $log }
}

Push-Location $root
$results += Run-Case "audio_check" @("--headless", "--path", $root, "-s", "res://tools/tests/audio_check.gd")
$results += Run-Case "radio_net" @("--headless", "--path", $root, "-s", "res://tools/tests/radio_net_check.gd")
$results += Run-Case "lubrication" @("--headless", "--fixed-fps", "60", "--path", $root, "-s", "res://tools/tests/lubrication_test.gd")
$results += Run-Case "vehicle_spec" @("--headless", "--path", $root, "-s", "res://tools/tests/vehicle_spec_test.gd")
$results += Run-Case "powertrain" @("--headless", "--path", $root, "-s", "res://tools/tests/powertrain_test.gd")
$results += Run-Case "systems" @("--headless", "--path", $root, "-s", "res://tools/tests/systems_test.gd")
$results += Run-Case "vehicle_state" @("--headless", "--path", $root, "-s", "res://tools/tests/vehicle_state_test.gd")
$results += Run-Case "flowtest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=flowtest")
$results += Run-Case "lubetest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=lubetest")
$results += Run-Case "spectest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=spectest")
$results += Run-Case "statetest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=statetest")
$results += Run-Case "brake_probe" @("--headless", "--fixed-fps", "60", "--path", $root, "res://tools/tests/brake_probe.tscn")
$results += Run-Case "drivertest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=drivertest")
$results += Run-Case "foottest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=foottest")
$results += Run-Case "menutest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=menutest")
$results += Run-Case "autoplay" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=autoplay")
$results += Run-Case "autoplay_pass" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=autoplay_pass")
$results += Run-Case "quittest" @("--headless", "--path", $root, "--fixed-fps", "60", "--", "--plan=quittest")
Pop-Location

$failed = 0
foreach ($r in $results) {
    $ok = ($r.code -eq 0)
    if (-not $ok) { $failed += 1 }
    $status = if ($ok) { "PASS" } else { "FAIL" }
    Write-Host ("{0,-14} {1} (exit {2})  log: {3}" -f $r.name, $status, $r.code, $r.log)
}
if ($failed -gt 0) {
    Write-Host ("{0} checks failed" -f $failed)
    exit 1
}
Write-Host "All checks passed"
exit 0
