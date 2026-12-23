<# DeskHub - uninstaller. Run via uninstall.bat. Leaves this folder in place. #>
$ErrorActionPreference = 'Continue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (Test-Path (Join-Path $dir 'ControlMyMonitor.exe')) {
    Write-Host 'Turning the screen back on...'
    Start-Process cmd.exe -ArgumentList '/c', "`"$dir\Screen ON.bat`"" -WindowStyle Hidden -Wait
}
# Only what runs from this folder: Screen Privacy may be set up next to DeskHub
function Test-Here($text) { return "$text".IndexOf($dir + '\', [StringComparison]::OrdinalIgnoreCase) -ge 0 }
Get-CimInstance Win32_Process | Where-Object {
    ((Test-Here $_.CommandLine) -and ($_.CommandLine -like '*keep-dark.bat*' -or ($_.Name -like 'AutoHotkey*' -and $_.CommandLine -like '*hotkeys.ahk*') -or ($_.Name -like 'powershell*' -and $_.CommandLine -like '*companion.ps1*' -and $_.ProcessId -ne $PID))) -or
    ($_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*\remote-mic.ps1*')
} |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Unregister-ScheduledTask -TaskName 'DeskHub - restore' -Confirm:$false -ErrorAction SilentlyContinue
$desk = [Environment]::GetFolderPath('Desktop'); $startup = [Environment]::GetFolderPath('Startup')
$ws = New-Object -ComObject WScript.Shell
foreach ($f in (Join-Path $desk 'Screen OFF.lnk'), (Join-Path $desk 'Screen ON.lnk')) {
    if ((Test-Path $f) -and (Test-Here $ws.CreateShortcut($f).Arguments)) { Remove-Item $f -Force }
}
foreach ($f in (Join-Path $startup 'DeskHub hotkeys.lnk'), (Join-Path $startup 'DeskHub companion.lnk'), (Join-Path $startup 'DeskHub remote mic.lnk'), (Join-Path $dir 'Go Dark.lnk'), (Join-Path $dir 'dark.flag'), (Join-Path $dir 'watcher.id')) {
    if (Test-Path $f) { Remove-Item $f -Force }
}
& (Join-Path $dir 'remove-print.ps1')   # printing, from an earlier version
$sm = Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub'
if (Test-Path $sm) { Remove-Item $sm -Recurse -Force }
$micData = Join-Path $env:LOCALAPPDATA 'DeskHub'
if (Test-Path $micData) {
    Start-Sleep -Seconds 2   # the remote mic needs a moment to let go of its files
    Remove-Item $micData -Recurse -Force
}
Write-Host 'Removed: scheduled task, desktop and Start menu shortcuts, hotkeys. Unpin "Go Dark" from the taskbar yourself if you pinned it.'
Write-Host 'If you installed VB-CABLE for the remote mic, remove it under Settings > Apps, or by running its setup again.'
Write-Host 'You can now delete this folder.'
