<#
  DeskHub - Print installer, for the computer you control. Run via install-print.bat (double-click).
  Safe to run again any time. Nothing is installed where you sit.
  Options:  -Yes       answer "yes" to the download questions
            -Inbox     only add the "DeskHub" printer, saving into this file (used by the installer
                       itself, because Windows lets only administrators add this kind of printer)
#>
param([switch]$Yes, [string]$Inbox = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads many times slower
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$tmp = Join-Path $env:TEMP 'deskhub-print'
. (Join-Path $dir 'install-common.ps1')

$driver = 'Microsoft Print To PDF'
function Test-Printer($file) {
    $p = Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue
    return $p -and $p.PortName -eq $file
}

if ($Inbox) {
    # The driver that Windows' own "Microsoft Print to PDF" uses, with a fixed file instead of a question
    if (-not (Get-PrinterDriver -Name $driver -ErrorAction SilentlyContinue)) { Add-PrinterDriver -Name $driver }
    if (-not (Get-PrinterPort -Name $Inbox -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $Inbox }
    if (Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue) {
        Set-Printer -Name 'DeskHub' -PortName $Inbox
    } else {
        Add-Printer -Name 'DeskHub' -DriverName $driver -PortName $Inbox -Comment 'Opens the DeskHub print window'
    }
    # Finished documents stay in the queue until the print window has read their name and deleted them
    Set-Printer -Name 'DeskHub' -KeepPrintedJobs $true
    exit 0
}

if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp | Out-Null

# Stop a running copy, so its files can be replaced
Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*\print.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# ---------------------------------------------------------------------------
Install-WebView2 'DeskHub Print'

# ---------------------------------------------------------------------------
Step 'The "DeskHub" printer'
$file = Join-Path $env:LOCALAPPDATA 'DeskHub\Print\inbox\document.pdf'
New-Item -ItemType Directory -Path (Split-Path -Parent $file) -Force | Out-Null
if (Test-Printer $file) {
    Write-Host 'Already here.'
} else {
    $options = "-NoProfile -ExecutionPolicy Bypass -File `"$dir\install-print.ps1`" -Inbox `"$file`""
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($admin) {
        Start-Process powershell.exe -ArgumentList $options -Wait -NoNewWindow
    } else {
        Write-Host 'Windows now asks for permission to add the printer.'
        Start-Process powershell.exe -ArgumentList $options -Wait -Verb RunAs -WindowStyle Hidden
    }
    if (-not (Test-Printer $file)) {
        throw 'The printer could not be added. Check that "Microsoft Print to PDF" is turned on (Settings > System > Optional features > More Windows features), then run install-print.bat again.'
    }
    Write-Host 'Added. In any program, choose Print and pick "DeskHub".'
}

# ---------------------------------------------------------------------------
Step 'Start menu and automatic start'
$ws = New-Object -ComObject WScript.Shell
function New-PrintShortcut($path, $extra) {
    $s = $ws.CreateShortcut($path)
    $s.TargetPath = "$env:WINDIR\System32\wscript.exe"
    $s.Arguments = "`"$dir\print.vbs`"$extra"
    $s.WorkingDirectory = $dir
    $s.IconLocation = "$env:WINDIR\System32\printui.exe,0"
    $s.Save()
}
$startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub'
New-Item -ItemType Directory -Path $startMenu -Force | Out-Null
New-PrintShortcut (Join-Path $startMenu 'DeskHub Print.lnk') ''
New-PrintShortcut (Join-Path ([Environment]::GetFolderPath('Startup')) 'DeskHub print.lnk') ' -Hidden'
Start-Process wscript.exe -ArgumentList "`"$dir\print.vbs`"", '-Hidden'
Write-Host 'Added "DeskHub Print" to the Start menu. It also starts by itself, without a window, when you sign in.'

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
