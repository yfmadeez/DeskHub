# Tests going dark and back on a real Windows, with a stand-in for ControlMyMonitor.exe that keeps
# the "monitor" in mon.txt: brightness, contrast, power (1 = on).
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$t = Join-Path $env:TEMP 'deskhub screen test'
if (Test-Path $t) { Remove-Item $t -Recurse -Force }
New-Item -ItemType Directory $t | Out-Null
Copy-Item "$repo\*.bat", "$repo\*.vbs", "$repo\config.ini" $t
Add-Type -OutputType ConsoleApplication -OutputAssembly "$t\ControlMyMonitor.exe" -TypeDefinition @"
using System; using System.IO; using System.Threading;
class P { static int Main(string[] a) {
  using (var m = new Mutex(false, "DeskHubFakeMonitor")) { m.WaitOne(); try {
    var v = File.ReadAllText("mon.txt").Trim().Split(' ');
    int i = a[2] == "10" ? 0 : a[2] == "12" ? 1 : 2;
    if (a[0] == "/GetValue") return int.Parse(v[i]);
    v[i] = a[3]; File.WriteAllText("mon.txt", string.Join(" ", v)); return 0;
  } finally { m.ReleaseMutex(); } } } }
"@
Set-Location $t
$script:failed = 0
function Check($what, $ok) { if ($ok) { Write-Host "ok    $what" } else { Write-Host "FAIL  $what  (monitor: $(Get-Mon))"; $script:failed++ } }
function Set-Mon($v) { [IO.File]::WriteAllText("$t\mon.txt", $v) }
function Get-Mon { "$(Get-Content "$t\mon.txt")".Trim() }
function Saved { "$(Get-Content saved_brightness.txt -ErrorAction SilentlyContinue) $(Get-Content saved_contrast.txt -ErrorAction SilentlyContinue)" }
function Set-Setting($n, $v) { (Get-Content config.ini) -replace "^$n=.*", "$n=$v" | Set-Content config.ini }
function Run($bat) { Start-Process cmd.exe -ArgumentList '/c', "`"$t\$bat`"" -Wait -WindowStyle Hidden }
function Watchers { @(Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'cmd.exe' -and $_.CommandLine -like '*keep-dark.bat*' }).Count }

Set-Setting 'WakeAlert' '0'; Set-Setting 'KeepDark' '0'
Set-Mon '86 75 1'; Run 'Screen OFF.bat'
Check 'going dark' ((Get-Mon) -eq '0 0 4' -and (Saved) -eq '86 75')
Set-Mon '40 25 1'; Run 'Screen OFF.bat'
Check 'going dark again saves nothing' ((Get-Mon) -eq '0 0 4' -and (Saved) -eq '86 75')
Run 'Screen ON.bat'
Check 'back on' ((Get-Mon) -eq '86 75 1' -and -not (Test-Path dark.flag))
Set-Mon '86 25 1'; Run 'Screen OFF.bat'
Check 'an unusually low contrast is not saved' ((Saved) -eq '86 75' -and (Test-Path level-log.txt))
Run 'Screen ON.bat'
Set-Setting 'NormalBrightness' '60'; Set-Setting 'NormalContrast' '70'
Run 'Screen OFF.bat'; Run 'Screen ON.bat'
Check 'fixed normal levels win' ((Get-Mon) -eq '60 70 1')
Remove-Item saved_*.txt; Set-Setting 'NormalBrightness' ''; Set-Setting 'NormalContrast' ''
Set-Mon '5 60 1'; Run 'Screen OFF.bat'
Check 'a single-digit level is saved' ((Saved) -eq '5 60')
Run 'Screen ON.bat'

Set-Setting 'KeepDark' '1'
foreach ($i in 1..6) { Start-Process cmd.exe -ArgumentList '/c', "`"$t\Screen OFF.bat`"" -WindowStyle Hidden }
Start-Sleep 20
Check "one watcher after going dark six times (found $(Watchers))" ((Watchers) -eq 1)
Remove-Item wake-log.txt -ErrorAction SilentlyContinue
Set-Mon '50 60 1'; Start-Sleep 10
Check 'one wake-up is darkened and noted once' ((Get-Mon) -eq '0 0 4' -and @(Get-Content wake-log.txt).Count -eq 1)
Set-Mon '0 25 4'; Start-Sleep 10
Check 'a contrast-only change is undone, without an alert' ((Get-Mon) -eq '0 0 4' -and @(Get-Content wake-log.txt).Count -eq 1)
Run 'Screen ON.bat'; Start-Sleep 8
Check 'the watcher stops with the screen on' ((Watchers) -eq 0 -and (Get-Mon) -eq '5 60 1')

Write-Host "$script:failed failed"
if ($script:failed) { exit 1 }
