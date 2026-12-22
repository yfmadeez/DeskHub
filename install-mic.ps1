<#
  DeskHub - Remote Mic installer, for the computer you control. Run via install-mic.bat
  (double-click). Safe to run again any time. Nothing is installed where you sit.
  Options:  -Yes        answer "yes" to the download questions
            -SkipCable  don't look for or install VB-CABLE
#>
param([switch]$Yes, [switch]$SkipCable)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads many times slower
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$tmp = Join-Path $env:TEMP 'deskhub-mic'

. (Join-Path $dir 'install-common.ps1')

if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp | Out-Null

# Stop a running copy, so its files can be replaced
Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*\remote-mic.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# ---------------------------------------------------------------------------
Install-WebView2 'Remote Mic'

# ---------------------------------------------------------------------------
Step 'Start menu and automatic start'
$ws = New-Object -ComObject WScript.Shell
function New-MicShortcut($path, $extra) {
    $s = $ws.CreateShortcut($path)
    $s.TargetPath = "$env:WINDIR\System32\wscript.exe"
    $s.Arguments = "`"$dir\remote-mic.vbs`"$extra"
    $s.WorkingDirectory = $dir
    $s.IconLocation = "$env:WINDIR\System32\mmres.dll,5"
    $s.Save()
}
$startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub'
New-Item -ItemType Directory -Path $startMenu -Force | Out-Null
New-MicShortcut (Join-Path $startMenu 'Remote Mic.lnk') ''
New-MicShortcut (Join-Path ([Environment]::GetFolderPath('Startup')) 'DeskHub remote mic.lnk') ' -Hidden'
Write-Host 'Added "Remote Mic" to the Start menu. It also starts by itself, in the tray, when you sign in.'

# ---------------------------------------------------------------------------
$restart = $false
if (-not $SkipCable) {
    Step 'VB-CABLE (VB-Audio, donationware)'
    if (Get-CimInstance Win32_SoundDevice | Where-Object { $_.Name -match 'VB-Audio' }) {
        Write-Host 'Already installed.'
    } else {
        Write-Host 'Remote Mic needs a virtual cable that apps such as Slack can use as a microphone.'
        Write-Host 'VB-CABLE is free (donations welcome). Its own installer opens: click "Install Driver".'
        if (Ask 'Download and install VB-CABLE from vb-audio.com now?') {
            try {
                $zip = Join-Path $tmp 'vbcable.zip'
                Invoke-WebRequest 'https://download.vb-audio.com/Download_CABLE/VBCABLE_Driver_Pack46.zip' -OutFile $zip -UseBasicParsing
                $cable = Join-Path $tmp 'vbcable'
                Expand-Archive $zip -DestinationPath $cable
                $setup = Join-Path $cable $(if ([Environment]::Is64BitOperatingSystem) { 'VBCABLE_Setup_x64.exe' } else { 'VBCABLE_Setup.exe' })
                if (-not (Test-Signer $setup 'Burel')) { throw 'the download is not signed by VB-Audio (Vincent Burel).' }
                Start-Process $setup -Verb RunAs -Wait
                $restart = $true
            } catch {
                Write-Host "Could not install VB-CABLE: $($_.Exception.Message)" -ForegroundColor Yellow
                Write-Host 'Install it yourself from https://vb-audio.com/Cable/ and restart the computer.' -ForegroundColor Yellow
            }
        } else {
            Write-Host 'Skipped. Apps cannot hear the mic until VB-CABLE is installed.' -ForegroundColor Yellow
        }
    }
}

Step 'Done'
if ($restart) {
    Write-Host 'Restart this computer to finish installing VB-CABLE. Remote Mic starts by itself after you sign in.' -ForegroundColor Yellow
    Write-Host 'After the restart, check that your normal speakers are still the output in Windows sound settings.'
} else {
    Start-Process wscript.exe -ArgumentList "`"$dir\remote-mic.vbs`""
}
Write-Host 'In Slack or any other app on this computer, choose "CABLE Output" as the microphone.'
