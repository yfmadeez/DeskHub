<# Screen Privacy - uninstaller. Run via uninstall.bat. Leaves this folder in place. #>
$ErrorActionPreference = 'Continue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
Write-Host 'Turning the screen back on...'
Start-Process cmd.exe -ArgumentList '/c', "`"$dir\Screen ON.bat`"" -WindowStyle Hidden -Wait
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*keep-dark.bat*' -or ($_.Name -like 'AutoHotkey*' -and $_.CommandLine -like '*hotkeys.ahk*') -or ($_.Name -like 'powershell*' -and $_.CommandLine -like '*companion.ps1*' -and $_.ProcessId -ne $PID) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Unregister-ScheduledTask -TaskName 'Screen Privacy - restore' -Confirm:$false -ErrorAction SilentlyContinue
$desk = [Environment]::GetFolderPath('Desktop'); $startup = [Environment]::GetFolderPath('Startup')
foreach ($f in (Join-Path $desk 'Screen OFF.lnk'), (Join-Path $desk 'Screen ON.lnk'), (Join-Path $startup 'Screen privacy hotkeys.lnk'), (Join-Path $startup 'Screen privacy companion.lnk'), (Join-Path $dir 'Go Dark.lnk'), (Join-Path $dir 'dark.flag')) {
    if (Test-Path $f) { Remove-Item $f -Force }
}
$sm = Join-Path ([Environment]::GetFolderPath('Programs')) 'Screen Privacy'
if (Test-Path $sm) { Remove-Item $sm -Recurse -Force }
Write-Host 'Removed: scheduled task, desktop and Start menu shortcuts, hotkeys. Unpin "Go Dark" from the taskbar yourself if you pinned it.'
Write-Host 'You can now delete this folder.'
