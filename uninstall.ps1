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
    ($_.Name -eq 'powershell.exe' -and ($_.CommandLine -like '*\remote-mic.ps1*' -or $_.CommandLine -like '*\print.ps1*'))
} |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Unregister-ScheduledTask -TaskName 'DeskHub - restore' -Confirm:$false -ErrorAction SilentlyContinue
$desk = [Environment]::GetFolderPath('Desktop'); $startup = [Environment]::GetFolderPath('Startup')
$ws = New-Object -ComObject WScript.Shell
foreach ($f in (Join-Path $desk 'Screen OFF.lnk'), (Join-Path $desk 'Screen ON.lnk')) {
    if ((Test-Path $f) -and (Test-Here $ws.CreateShortcut($f).Arguments)) { Remove-Item $f -Force }
}
foreach ($f in (Join-Path $startup 'DeskHub hotkeys.lnk'), (Join-Path $startup 'DeskHub companion.lnk'), (Join-Path $startup 'DeskHub remote mic.lnk'), (Join-Path $startup 'DeskHub print.lnk'), (Join-Path $dir 'Go Dark.lnk'), (Join-Path $dir 'dark.flag')) {
    if (Test-Path $f) { Remove-Item $f -Force }
}
$printer = Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue
if ($printer) {
    Write-Host 'Removing the "DeskHub" printer. Windows may ask for permission.'
    $remove = "Get-PrintJob -PrinterName 'DeskHub' | Remove-PrintJob; Remove-Printer -Name 'DeskHub'; foreach (`$i in 1..10) { Start-Sleep 2; Remove-PrinterPort -Name '$($printer.PortName -replace "'", "''")' -ErrorAction SilentlyContinue; if (`$?) { break } }   # Windows can hold on to the port for a while"
    try { Start-Process powershell.exe -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '-NoProfile', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($remove))) } catch { }
    if (Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue) { Write-Host 'The printer is still there. Remove it under Settings > Bluetooth & devices > Printers.' -ForegroundColor Yellow }
}
$sm = Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub'
if (Test-Path $sm) { Remove-Item $sm -Recurse -Force }
$micData = Join-Path $env:LOCALAPPDATA 'DeskHub'
if (Test-Path $micData) {
    Start-Sleep -Seconds 2   # the remote mic and print windows need a moment to let go of its files
    Remove-Item $micData -Recurse -Force
}
Write-Host 'Removed: scheduled task, desktop and Start menu shortcuts, hotkeys. Unpin "Go Dark" from the taskbar yourself if you pinned it.'
Write-Host 'If you installed VB-CABLE for the remote mic, remove it under Settings > Apps, or by running its setup again.'
Write-Host 'You can now delete this folder.'
