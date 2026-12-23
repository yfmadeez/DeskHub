# Tests the installer's choices on a real Windows, next to and over a stand-in for Screen Privacy.
# Answers are typed in through standard input; a question nobody expected would get the wrong one.
$ErrorActionPreference = 'Stop'
$dir      = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$old      = Join-Path $env:TEMP 'Screen Privacy (old)'
$startup  = [Environment]::GetFolderPath('Startup')
$programs = [Environment]::GetFolderPath('Programs')
$desk     = [Environment]::GetFolderPath('Desktop')
$oldTask  = 'Screen Privacy - restore'
$ws       = New-Object -ComObject WScript.Shell
$config   = [IO.File]::ReadAllText("$dir\config.ini")

$script:failed = 0
function Check($what, $ok) { if ($ok) { Write-Host "ok    $what" } else { Write-Host "FAIL  $what"; $script:failed++ } }
function Has-Task($name) { [bool](Get-ScheduledTask $name -ErrorAction SilentlyContinue) }
function Setting($name) { ((Get-Content "$dir\config.ini") -match "^$name=") -replace '^[^=]*=', '' }
function Running($text) { @(Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -like "*$text*" }).Count }
function Install($answers, $program = 'powershell.exe', $options = "-NoProfile -ExecutionPolicy Bypass -File `"$dir\install.ps1`"") {
    # Not a pipe: the programs that the installer starts would keep it open
    Set-Content "$env:TEMP\answers.txt" $answers
    $p = Start-Process $program -ArgumentList $options -PassThru -NoNewWindow -RedirectStandardInput "$env:TEMP\answers.txt" -RedirectStandardOutput "$env:TEMP\output.txt"
    $null = $p.Handle
    if (-not $p.WaitForExit(240000)) { $p.Kill(); Check 'the installer finished' $false }
    $script:output = Get-Content "$env:TEMP\output.txt" -Raw
    Write-Host $script:output
    Check 'the installer reports no error' ($p.ExitCode -eq 0 -and $script:output -notmatch 'Could not set up')
}
function New-Lnk($path) {
    $s = $ws.CreateShortcut($path); $s.TargetPath = "$env:WINDIR\System32\wscript.exe"
    $s.Arguments = "`"$old\run-hidden.vbs`" `"Screen OFF.bat`""; $s.WorkingDirectory = $old; $s.Save()
}
function Add-ScreenPrivacy {
    New-Item -ItemType Directory $old, "$programs\Screen Privacy" -Force | Out-Null
    $text = $config -replace '(?m)^(BlockInput|BlockInputTimeout|Mic\w+|Normal\w+|Low\w+)=.*\n', '' -replace 'HotkeyDark=[^\r\n]*', 'HotkeyDark=Ctrl+Alt+K' `
        -replace 'HotkeyOn=[^\r\n]*', 'HotkeyOn=Ctrl+Shift+F9' -replace 'IndicatorText=[^\r\n]*', 'IndicatorText=IT IS $1 DARK'
    [IO.File]::WriteAllText("$old\config.ini", $text)
    Set-Content "$old\saved_brightness.txt" '63'
    Set-Content "$old\dark.flag" '123'
    New-Lnk "$startup\Screen privacy companion.lnk"
    New-Lnk "$programs\Screen Privacy\Go Dark.lnk"
    New-Lnk "$desk\Screen OFF.lnk"
    Register-ScheduledTask $oldTask -Force -Action (New-ScheduledTaskAction -Execute 'cmd.exe' -WorkingDirectory $old) | Out-Null
}
function Reset {
    & "$dir\uninstall.ps1"
    [IO.File]::WriteAllText("$dir\config.ini", $config)
    Remove-Item "$dir\saved_*.txt" -ErrorAction SilentlyContinue
}

Write-Host '--- quit'
Add-ScreenPrivacy
Install 'hello', 'q'
Check 'a wrong answer asks again' ($output -match 'Type one or more of')
Check 'nothing was changed' ($output -match 'Nothing was changed' -and -not (Test-Path "$programs\DeskHub"))

Write-Host '--- only the mic, next to Screen Privacy'
Install '3', 'n'          # n = VB-CABLE
Check 'it says that Screen Privacy is here' ($output -match 'you have Screen Privacy')
Check 'no question about hotkeys' ($output -notmatch 'Pick your own')
Check 'the mic is set up' (Test-Path "$startup\DeskHub remote mic.lnk")
Check 'screen privacy is not set up' (-not (Test-Path "$programs\DeskHub\Go Dark.lnk") -and -not (Has-Task 'DeskHub - restore'))
Check 'Screen Privacy is untouched' ((Test-Path "$startup\Screen privacy companion.lnk") -and (Has-Task $oldTask) -and (Test-Path "$old\dark.flag"))
Check 'and so is its desktop shortcut' ($ws.CreateShortcut("$desk\Screen OFF.lnk").WorkingDirectory -eq $old)
Reset
Check 'uninstalling removes the mic' (-not (Get-ChildItem $startup -Filter 'DeskHub*'))
Check 'uninstalling leaves Screen Privacy alone' ((Test-Path "$startup\Screen privacy companion.lnk") -and (Has-Task $oldTask) -and (Test-Path "$desk\Screen OFF.lnk"))

Write-Host '--- full suite, over Screen Privacy, with the printing of an earlier version'
$inbox = "$env:LOCALAPPDATA\DeskHub\Print\inbox"
New-Item -ItemType Directory $inbox -Force | Out-Null
Add-PrinterDriver -Name 'Microsoft Print To PDF' -ErrorAction SilentlyContinue
Add-PrinterPort -Name "$inbox\document.pdf"
Add-Printer -Name 'DeskHub' -DriverName 'Microsoft Print To PDF' -PortName "$inbox\document.pdf"
New-Lnk "$startup\DeskHub print.lnk"
Install 'a', 'n'            # n = VB-CABLE
Check 'no question about hotkeys or the taskbar' ($output -notmatch 'Pick your own|so you can pin it')
Check 'the hotkeys are kept' ((Setting 'HotkeyDark') -eq 'Ctrl+Alt+K' -and (Setting 'HotkeyOn') -eq 'Ctrl+Shift+F9')
Check 'other settings are kept' ((Setting 'IndicatorText') -eq 'IT IS $1 DARK')
Check 'settings that only DeskHub has are still there' ((Setting 'MicPage') -like 'https*' -and (Setting 'BlockInputTimeout') -eq '10')
Check 'blocking is on' ((Setting 'BlockInput') -eq '1')
Check 'the saved brightness is kept' ((Get-Content "$dir\saved_brightness.txt") -eq '63')
Check 'the screen stays dark, now by DeskHub' ((Test-Path "$dir\dark.flag") -and -not (Test-Path "$old\dark.flag"))
Check 'Screen Privacy is replaced' (-not (Test-Path "$startup\Screen privacy companion.lnk") -and -not (Test-Path "$programs\Screen Privacy") -and -not (Has-Task $oldTask))
Check 'DeskHub is set up' ((Has-Task 'DeskHub - restore') -and (Test-Path "$startup\DeskHub companion.lnk") -and (Test-Path "$startup\DeskHub remote mic.lnk"))
Check 'the old printer is removed' (-not (Get-Printer 'DeskHub' -ErrorAction SilentlyContinue))
Check 'and its port' (-not (Get-PrinterPort | Where-Object { $_.Name -like '*DeskHub*' }))
Check 'and its start-up shortcut' (-not (Test-Path "$startup\DeskHub print.lnk"))
Check 'and its files' (-not (Test-Path "$env:LOCALAPPDATA\DeskHub\Print"))
Start-Sleep 5
Check 'the companion is running' ((Running 'companion.ps1') -eq 1)

Write-Host '--- again, only screen privacy'
Install '1'
Check 'it says what is set up' ([regex]::Matches($output, 'already set up').Count -ge 3)
Check 'no questions, same hotkeys' ($output -notmatch 'Pick your own|so you can pin it' -and (Setting 'HotkeyDark') -eq 'Ctrl+Alt+K')
Check 'blocking stays on, although it was not picked' ((Setting 'BlockInput') -eq '1')
Check 'the mic is still there' (Test-Path "$startup\DeskHub remote mic.lnk")
Reset
Check 'nothing is left' (-not (Has-Task 'DeskHub - restore') -and -not (Get-ChildItem $startup -Filter 'DeskHub*') -and -not (Test-Path "$desk\Screen OFF.lnk") -and (Running 'companion.ps1') -eq 0)

Write-Host '--- only blocking, on a new PC'
Install '2', 'Ctrl+Alt+J', 'Ctrl+Alt+L', 'n'       # n = taskbar
Check 'it asks for hotkeys' ((Setting 'HotkeyDark') -eq 'Ctrl+Alt+J' -and (Setting 'HotkeyOn') -eq 'Ctrl+Alt+L')
Check 'screen privacy comes with it' ((Test-Path "$startup\DeskHub companion.lnk") -and (Setting 'BlockInput') -eq '1')
Check 'the mic does not' (-not (Test-Path "$startup\DeskHub remote mic.lnk"))
Reset

Write-Host '--- the basic installer, over Screen Privacy'
Add-ScreenPrivacy
Install 'n' 'cscript.exe' "//nologo `"$dir\install-fallback.vbs`""
Check 'saying no changes nothing' ((Test-Path "$startup\Screen privacy companion.lnk") -and -not (Test-Path "$programs\DeskHub"))
Install 'y', 'n' 'cscript.exe' "//nologo `"$dir\install-fallback.vbs`""        # n = taskbar
Check 'no question about hotkeys' ($output -notmatch 'Pick your own')
Check 'the settings are kept' ((Setting 'HotkeyOn') -eq 'Ctrl+Shift+F9' -and (Setting 'IndicatorText') -eq 'IT IS $1 DARK' -and (Setting 'Hotkeys') -eq 'windows')
Check 'the hotkey works through the desktop shortcut' ($ws.CreateShortcut("$desk\Screen OFF.lnk").Hotkey -eq 'Alt+Ctrl+K')
Check 'Screen Privacy is replaced' (-not (Test-Path "$startup\Screen privacy companion.lnk") -and -not (Has-Task $oldTask) -and (Has-Task 'DeskHub - restore'))
Reset

Write-Host "$script:failed failed"
if ($script:failed) { exit 1 }
