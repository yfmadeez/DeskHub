<# DeskHub - removes the printing that earlier versions could set up: the "DeskHub" printer, its window
   and its files. Used by install.ps1 and uninstall.ps1, or run it by itself via remove-print.bat. #>
$ErrorActionPreference = 'Continue'
$startup = [Environment]::GetFolderPath('Startup')
Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*\print.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
foreach ($f in "$startup\DeskHub print.lnk", "$([Environment]::GetFolderPath('Programs'))\DeskHub\DeskHub Print.lnk") {
    if (Test-Path $f) { Remove-Item $f -Force }
}
$printer = Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue
if ($printer) {
    Write-Host 'Removing the "DeskHub" printer. Windows may ask for permission.'
    # Windows can hold on to the port for a while, or until its print service restarts
    $remove = @'
Get-PrintJob -PrinterName 'DeskHub' | Remove-PrintJob
Remove-Printer -Name 'DeskHub'
foreach ($i in 1..6) {
    if (-not (Get-PrinterPort -Name 'PORT' -ErrorAction SilentlyContinue)) { break }
    if ($i -eq 4 -and -not (Get-Printer | Get-PrintJob -ErrorAction SilentlyContinue)) { Restart-Service Spooler -Force }
    Start-Sleep 2
    Remove-PrinterPort -Name 'PORT' -ErrorAction SilentlyContinue
}
'@.Replace('PORT', $printer.PortName.Replace("'", "''"))
    try { Start-Process powershell.exe -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '-NoProfile', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($remove))) } catch { }
    if (Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue) { Write-Host 'The printer is still there. Remove it under Settings > Bluetooth & devices > Printers.' -ForegroundColor Yellow }
}
$printData = Join-Path $env:LOCALAPPDATA 'DeskHub\Print'
if (Test-Path $printData) {
    Start-Sleep -Seconds 2   # the print window needs a moment to let go of its files
    Remove-Item $printData -Recurse -Force -ErrorAction SilentlyContinue
}
