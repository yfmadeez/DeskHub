<#
  DeskHub - installer. Run via install.bat (double-click). Safe to run again any time.
  Asks what to install, then sets up only that. Anything you don't pick stays as it is.
  Options:  -Install <list> what to install, instead of asking: all, or any of screen,block,mic,print
            -Yes            no questions: keep hotkeys, install AutoHotkey if Hotkeys=autohotkey.
                            Without -Install, sets up screen privacy only
            -SkipAutoHotkey never install AutoHotkey (falls back to the built-in mode)
#>
param([string]$Install = '', [switch]$Yes, [switch]$SkipAutoHotkey)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$dir      = Split-Path -Parent $MyInvocation.MyCommand.Path
$startup  = [Environment]::GetFolderPath('Startup')
$programs = [Environment]::GetFolderPath('Programs')
$ws       = New-Object -ComObject WScript.Shell

function Step($msg) { Write-Host ''; Write-Host "== $msg" -ForegroundColor Cyan }

# ---------------------------------------------------------------------------
# What is on this PC already? DeskHub includes Screen Privacy, so that counts too.
$oldTask  = 'Screen Privacy - restore'
$oldItems = @((Join-Path $programs 'Screen Privacy'), (Join-Path $startup 'Screen privacy companion.lnk'),
    (Join-Path $startup 'Screen privacy hotkeys.lnk')) | Where-Object { Test-Path $_ }
$task = Get-ScheduledTask -TaskName $oldTask -ErrorAction SilentlyContinue
$hasOld = [bool]($oldItems -or $task)

# The folder of the copy that is set up now: this one, an earlier DeskHub, or Screen Privacy
$folders = @(foreach ($lnk in "$programs\DeskHub\Go Dark.lnk", "$programs\Screen Privacy\Go Dark.lnk",
    "$startup\Screen privacy companion.lnk", "$startup\Screen privacy hotkeys.lnk") {
    if (Test-Path $lnk) { try { $ws.CreateShortcut($lnk).WorkingDirectory } catch { } }
})
if ($task) { $folders += $task.Actions[0].WorkingDirectory }
$earlier = $folders | Where-Object { $_ -and (Test-Path (Join-Path $_ 'config.ini')) } | Select-Object -First 1

$hasScreen = Test-Path "$programs\DeskHub\Go Dark.lnk"
$hasBlock  = $hasScreen -and $earlier -and (Select-String -Path (Join-Path $earlier 'config.ini') -Pattern '^BlockInput=1' -Quiet)
$hasMic    = Test-Path "$startup\DeskHub remote mic.lnk"
$hasPrint  = [bool](Get-Printer -Name 'DeskHub' -ErrorAction SilentlyContinue)

# ---------------------------------------------------------------------------
$all  = 'screen', 'block', 'mic', 'print'
$pick = @()
if ($Install) {
    $pick = @($Install.ToLower() -split '[,\s]+' | Where-Object { $_ })
    if ($pick -contains 'all') { $pick = $all }
    $unknown = $pick | Where-Object { $all -notcontains $_ }
    if ($unknown) { throw "-Install does not know '$($unknown -join ', ')'. Use all, or any of $($all -join ', ')." }
} elseif ($Yes) {
    $pick = @('screen')
} else {
    function Show-Item($key, $name, $about, $state) {
        Write-Host ("  {0}  {1,-28}" -f $key, $name) -NoNewline -ForegroundColor White
        Write-Host $about -NoNewline
        if ($state) { Write-Host "  [$state]" -NoNewline -ForegroundColor Green }
        Write-Host ''
    }
    $done = 'already set up'
    Step 'What do you want to install?'
    Show-Item 1 'Screen privacy'               'Turn this monitor black with a hotkey.' $(if ($hasScreen) { $done } elseif ($hasOld) { 'you have Screen Privacy' })
    Show-Item 2 'Block keyboard and mouse'     'Going dark also blocks them here. Includes 1.' $(if ($hasBlock) { $done })
    Show-Item 3 'Remote mic'                   'Slack, Zoom and other apps here hear you.' $(if ($hasMic) { $done })
    Show-Item 4 'Printing'                     'Print here or where you are sitting.' $(if ($hasPrint) { $done })
    Show-Item A 'Full suite'                   'Everything above.'
    Show-Item Q 'Quit'                         'Change nothing.'
    Write-Host ''
    Write-Host 'Anything you do not pick stays as it is.'
    if ($hasOld) {
        Write-Host 'Screen Privacy keeps working if you pick only 3 or 4. With 1, 2 or A, DeskHub takes its place'
        Write-Host 'and keeps your hotkeys and settings.'
    }
    Write-Host '>>> QUESTION: Type the numbers you want, for example 3,4 - or A for everything. Then Enter.' -ForegroundColor Yellow
    foreach ($try in 1..5) {
        $answer = "$(Read-Host '[1-4, A or Q]')".Trim()
        if ($answer -match '^(q|quit)$') { break }
        if ($answer -match '^(a|all|full|full suite)$') { $pick = $all; break }
        if ($answer -match '^[1-4][1-4,\s]*$') {
            $pick = @([regex]::Matches($answer, '[1-4]') | ForEach-Object { $all[[int]$_.Value - 1] })
            break
        }
        Write-Host '  Type one or more of 1, 2, 3 and 4 (for example 3,4), or A, or Q.' -ForegroundColor Yellow
    }
    if (-not $pick) { Write-Host 'Nothing was changed.'; exit 0 }
}

# ---------------------------------------------------------------------------
$failed = $false
if ($pick -contains 'screen' -or $pick -contains 'block') {
    # If this fails, the rest is still set up, and install.bat then offers the basic installer
    try { . (Join-Path $dir 'install-screen.ps1') }
    catch { Write-Host "Could not set up screen privacy: $($_.Exception.Message)" -ForegroundColor Red; $failed = $true }
}
if ($pick -contains 'mic') {
    try { & (Join-Path $dir 'install-mic.ps1') -Yes:$Yes }
    catch { Write-Host "Could not set up the remote mic: $($_.Exception.Message)" -ForegroundColor Yellow }
}
if ($pick -contains 'print') {
    try { & (Join-Path $dir 'install-print.ps1') -Yes:$Yes }
    catch { Write-Host "Could not set up printing: $($_.Exception.Message)" -ForegroundColor Yellow }
}
if ($failed) { exit 1 }

Step 'All done'
Write-Host 'To add something else later, run install.bat again.'
