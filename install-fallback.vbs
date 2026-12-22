' DeskHub - basic installer, used automatically by install.bat when PowerShell
' is blocked or the main installer fails. Needs no PowerShell. Sets up Windows hotkeys
' (no badge or tray icon), the shortcuts and the automatic restore. Safe to run again.
' Run with: cscript //nologo install-fallback.vbs
Option Explicit
Dim fso, sh, dir, cfgPath, cfg
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
cfgPath = dir & "\config.ini"

Sub Say(t)
    WScript.Echo t
End Sub

Function ReadCfg(cfgPath)
    Dim d, f, line, p
    Set d = CreateObject("Scripting.Dictionary")
    d.CompareMode = 1
    If fso.FileExists(cfgPath) Then
        Set f = fso.OpenTextFile(cfgPath, 1)
        Do Until f.AtEndOfStream
            line = Trim(f.ReadLine)
            If line <> "" And Left(line, 1) <> ";" And Left(line, 1) <> "#" Then
                p = InStr(line, "=")
                If p > 1 Then d(Trim(Left(line, p - 1))) = Trim(Mid(line, p + 1))
            End If
        Loop
        f.Close
    End If
    Set ReadCfg = d
End Function

Function GetCfg(n, def)
    If cfg.Exists(n) Then
        If cfg(n) <> "" Then
            GetCfg = cfg(n)
            Exit Function
        End If
    End If
    GetCfg = def
End Function

Sub SetCfg(n, v)
    Dim f, text, re
    Set f = fso.OpenTextFile(cfgPath, 1)
    text = f.ReadAll
    f.Close
    Set re = New RegExp
    re.Multiline = True
    re.Pattern = "^" & n & "=[^\r\n]*"
    text = re.Replace(text, n & "=" & Replace(v, "$", "$$"))
    Set f = fso.OpenTextFile(cfgPath, 2)
    f.Write text
    f.Close
    cfg(n) = v
End Sub

Function Download(url, path)
    Dim x, st
    Download = False
    On Error Resume Next
    Set x = CreateObject("MSXML2.ServerXMLHTTP.6.0")
    x.Open "GET", url, False
    x.Send
    If Err.Number = 0 Then
        If x.Status = 200 Then
            Set st = CreateObject("ADODB.Stream")
            st.Type = 1
            st.Open
            st.Write x.ResponseBody
            st.SaveToFile path, 2
            st.Close
            If Err.Number = 0 Then Download = True
        End If
    End If
    Err.Clear
    On Error GoTo 0
End Function

Function IsValidHotkey(k)
    Dim re, re2
    Set re = New RegExp
    re.IgnoreCase = True
    re.Pattern = "^((Ctrl|Alt|Shift|Win)\+){1,3}([A-Z0-9]|F([1-9]|1[0-9]|2[0-4]))$"
    Set re2 = New RegExp
    re2.IgnoreCase = True
    re2.Pattern = "\b(Ctrl|Alt)\b"
    IsValidHotkey = re.Test(k) And re2.Test(k) And Not (InStr(1, k, "Win", 1) > 0)
End Function

Function AskHotkey(label, n, def)
    Dim cur, k
    cur = GetCfg(n, def)
    Do
        WScript.StdOut.Write "  " & label & " hotkey (Enter = keep " & cur & "): "
        k = Replace(Trim(WScript.StdIn.ReadLine), " ", "")
        If k = "" Then
            AskHotkey = cur
            Exit Function
        End If
        If IsValidHotkey(k) Then
            AskHotkey = k
            Exit Function
        End If
        Say "  Use a format like Ctrl+Alt+K or Ctrl+Shift+F9 (needs Ctrl or Alt; Win is not possible here)."
    Loop
End Function

' The folder of the copy that is set up now (this one, an earlier DeskHub, or Screen Privacy), or ""
Function EarlierFolder()
    Dim l, d
    EarlierFolder = ""
    For Each l In Array(sh.SpecialFolders("Programs") & "\DeskHub\Go Dark.lnk", sh.SpecialFolders("Programs") & "\Screen Privacy\Go Dark.lnk", _
        sh.SpecialFolders("Startup") & "\Screen privacy companion.lnk", sh.SpecialFolders("Startup") & "\Screen privacy hotkeys.lnk")
        If fso.FileExists(l) Then
            d = sh.CreateShortcut(l).WorkingDirectory
            If d <> "" And fso.FileExists(d & "\config.ini") Then
                EarlierFolder = d
                Exit Function
            End If
        End If
    Next
End Function

Sub MakeShortcut(path, bat, hotkey, icon)
    Dim s
    Set s = sh.CreateShortcut(path)
    s.TargetPath = sh.ExpandEnvironmentStrings("%WINDIR%") & "\System32\wscript.exe"
    s.Arguments = """" & dir & "\run-hidden.vbs"" """ & bat & """"
    s.WorkingDirectory = dir
    s.Hotkey = hotkey
    s.WindowStyle = 7
    If icon <> "" Then s.IconLocation = icon
    s.Save
End Sub

' ===========================================================================
Dim exe, zip, app, i, mon, rc, darkKey, onKey, desk, startup, progs, icon, wmi, p, user, earlier, old, k, f, chosen, moved
Set cfg = ReadCfg(cfgPath)
Say ""
Say "DeskHub - basic installer (no PowerShell needed)"
Say "This sets up Windows hotkeys, the shortcuts and the automatic restore."
Say "The on-screen badge and tray icon need PowerShell, so they are not available here."
Say "The remote mic and printing need PowerShell too."
WScript.StdOut.Write ">>> QUESTION: Set up screen privacy this way? Type Y or N, then Enter: "
If LCase(Left(Trim(WScript.StdIn.ReadLine), 1)) <> "y" Then
    Say "Screen privacy was not changed."
    WScript.Quit 0
End If

' Take over the settings of the copy that is set up now, so nothing has to be chosen again
earlier = EarlierFolder()
moved = earlier <> "" And LCase(earlier) <> LCase(dir)
If moved Then
    Set old = ReadCfg(earlier & "\config.ini")
    For Each k In old.Keys
        If cfg.Exists(k) Then
            If cfg(k) <> old(k) Then SetCfg k, old(k)
        End If
    Next
    For Each f In Array("saved_brightness.txt", "saved_contrast.txt", "badge-position.ini", "dark.flag", "ControlMyMonitor.exe")
        If fso.FileExists(earlier & "\" & f) Then fso.CopyFile earlier & "\" & f, dir & "\" & f, True
    Next
    ' Without these, the earlier copy stops keeping the screen dark and blocking input
    For Each f In Array("dark.flag", "block.flag")
        If fso.FileExists(earlier & "\" & f) Then fso.DeleteFile earlier & "\" & f, True
    Next
    If fso.FileExists(dir & "\dark.flag") And GetCfg("KeepDark", "1") = "1" Then sh.Run "wscript.exe """ & dir & "\run-hidden.vbs"" ""keep-dark.bat""", 0, False
    Say "Kept your settings from " & earlier & "."
End If

' ---------------------------------------------------------------------------
Say ""
Say "== ControlMyMonitor (NirSoft, freeware)"
exe = dir & "\ControlMyMonitor.exe"
If fso.FileExists(exe) Then
    Say "Already here."
Else
    Say "Downloading from https://www.nirsoft.net/utils/control_my_monitor.html ..."
    zip = sh.ExpandEnvironmentStrings("%TEMP%") & "\controlmymonitor.zip"
    If Download("https://www.nirsoft.net/utils/controlmymonitor.zip", zip) Then
        Set app = CreateObject("Shell.Application")
        app.NameSpace(dir).CopyHere app.NameSpace(zip).Items, 4 + 16
        For i = 1 To 40
            If fso.FileExists(exe) Then Exit For
            WScript.Sleep 500
        Next
        On Error Resume Next
        fso.DeleteFile zip
        On Error GoTo 0
    End If
    If fso.FileExists(exe) Then
        Say "Done."
    Else
        Say "Could not download ControlMyMonitor. Download controlmymonitor.zip from"
        Say "https://www.nirsoft.net/utils/control_my_monitor.html, unzip it into this folder,"
        Say "and run install.bat again."
        WScript.Quit 1
    End If
End If

mon = GetCfg("Monitor", "Primary")
rc = sh.Run("""" & exe & """ /GetValue """ & mon & """ 10", 0, True)
If fso.FileExists(dir & "\dark.flag") Then
    Say "The monitor is dark at the moment, and stays dark."
ElseIf rc <= 0 Then
    Say "Warning: the monitor did not report its brightness. It may not support DDC/CI,"
    Say "or DDC/CI is turned off in the monitor's own menu. Turn it on there and try again."
Else
    Say "Monitor answers DDC/CI (current brightness: " & rc & ")."
End If

' ---------------------------------------------------------------------------
Say ""
Say "== Hotkeys"
If LCase(GetCfg("Hotkeys", "builtin")) <> "none" Then
    SetCfg "Hotkeys", "windows"
    darkKey = GetCfg("HotkeyDark", "Ctrl+Alt+F")
    onKey = GetCfg("HotkeyOn", "Ctrl+Alt+O")
    chosen = moved Or LCase(darkKey) <> "ctrl+alt+f" Or LCase(onKey) <> "ctrl+alt+o"
    If chosen And IsValidHotkey(darkKey) And IsValidHotkey(onKey) Then
        Say "Your key combinations stay the same. To change them, edit HotkeyDark and HotkeyOn in config.ini"
        Say "and run install.bat again."
    Else
        Say ">>> QUESTION: Pick your own key combinations (or press Enter to keep the defaults)."
        Say "The defaults are public (they are in the README),"
        Say "so choosing your own keeps anyone else from knowing how to turn your screen back on."
        Do
            darkKey = AskHotkey("Go dark", "HotkeyDark", "Ctrl+Alt+F")
            onKey = AskHotkey("Screen on", "HotkeyOn", "Ctrl+Alt+O")
            If LCase(darkKey) <> LCase(onKey) Then Exit Do
            Say "  The two hotkeys must be different."
        Loop
    End If
    SetCfg "HotkeyDark", darkKey
    SetCfg "HotkeyOn", onKey
Else
    darkKey = ""
    onKey = ""
End If

' Stop a running companion / AutoHotkey script and remove their sign-in entries
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
For Each p In wmi.ExecQuery("SELECT * FROM Win32_Process WHERE CommandLine LIKE '%companion.ps1%' OR CommandLine LIKE '%hotkeys.ahk%'")
    On Error Resume Next
    p.Terminate
    On Error GoTo 0
Next
startup = sh.SpecialFolders("Startup")
If fso.FileExists(startup & "\DeskHub companion.lnk") Then fso.DeleteFile startup & "\DeskHub companion.lnk"
If fso.FileExists(startup & "\DeskHub hotkeys.lnk") Then fso.DeleteFile startup & "\DeskHub hotkeys.lnk"
' DeskHub replaces Screen Privacy: remove what it set up here (its own folder stays)
If fso.FileExists(startup & "\Screen privacy companion.lnk") Then fso.DeleteFile startup & "\Screen privacy companion.lnk"
If fso.FileExists(startup & "\Screen privacy hotkeys.lnk") Then fso.DeleteFile startup & "\Screen privacy hotkeys.lnk"
If fso.FolderExists(sh.SpecialFolders("Programs") & "\Screen Privacy") Then fso.DeleteFolder sh.SpecialFolders("Programs") & "\Screen Privacy", True

desk = sh.SpecialFolders("Desktop")
icon = sh.ExpandEnvironmentStrings("%WINDIR%") & "\System32\imageres.dll,96"
MakeShortcut desk & "\Screen OFF.lnk", "Screen OFF.bat", UCase(darkKey), icon
MakeShortcut desk & "\Screen ON.lnk", "Screen ON.bat", UCase(onKey), ""
MakeShortcut dir & "\Go Dark.lnk", "Screen OFF.bat", "", icon
If darkKey <> "" Then
    Say "Windows hotkeys: " & darkKey & " = dark, " & onKey & " = on."
Else
    Say "No hotkeys (Hotkeys=none). Use the desktop shortcuts."
End If

' ---------------------------------------------------------------------------
Say ""
Say "== Automatic restore"
Dim svc, root, td, t, a, taskName, when
taskName = "DeskHub - restore"
user = sh.ExpandEnvironmentStrings("%USERDOMAIN%\%USERNAME%")
On Error Resume Next
Set svc = CreateObject("Schedule.Service")
svc.Connect
Set root = svc.GetFolder("\")
root.DeleteTask taskName, 0
root.DeleteTask "Screen Privacy - restore", 0
Err.Clear
Set td = svc.NewTask(0)
td.Settings.DisallowStartIfOnBatteries = False
td.Settings.StopIfGoingOnBatteries = False
td.Settings.ExecutionTimeLimit = "PT2M"
td.Principal.UserId = user
td.Principal.LogonType = 3
when = ""
If GetCfg("RestoreOnLock", "1") = "1" Then
    Set t = td.Triggers.Create(11)
    t.StateChange = 7
    t.UserId = user
    when = when & "lock, "
End If
If GetCfg("RestoreOnUnlock", "1") = "1" Then
    Set t = td.Triggers.Create(11)
    t.StateChange = 8
    t.UserId = user
    when = when & "unlock, "
End If
If GetCfg("RestoreOnSignIn", "1") = "1" Then
    Set t = td.Triggers.Create(9)
    t.UserId = user
    when = when & "sign-in, "
End If
If when <> "" Then
    Set a = td.Actions.Create(0)
    a.Path = "wscript.exe"
    a.Arguments = """" & dir & "\run-hidden.vbs"" ""Screen ON.bat"""
    a.WorkingDirectory = dir
    root.RegisterTaskDefinition taskName, td, 6, user, , 3
    If Err.Number = 0 Then
        Say "Screen turns back on automatically at: " & Left(when, Len(when) - 2) & "."
    Else
        Say "Could not create the automatic-restore task: " & Err.Description
        Say "Use the Screen ON shortcut or hotkey to turn the screen back on."
    End If
Else
    Say "Automatic restore is off (all Restore* settings are 0)."
End If
Err.Clear
On Error GoTo 0

' ---------------------------------------------------------------------------
Say ""
Say "== Start menu and taskbar"
On Error Resume Next
progs = sh.SpecialFolders("Programs") & "\DeskHub"
If Not fso.FolderExists(progs) Then fso.CreateFolder progs
MakeShortcut progs & "\Go Dark.lnk", "Screen OFF.bat", "", icon
MakeShortcut progs & "\Screen ON.lnk", "Screen ON.bat", "", ""
If Err.Number = 0 Then Say "Added ""Go Dark"" and ""Screen ON"" to the Start menu (type ""Go Dark"" in Start)."
Err.Clear
On Error GoTo 0
Say "Windows does not let installers pin to the taskbar, but it takes one click."
WScript.StdOut.Write ">>> QUESTION: Open the folder with ""Go Dark"" selected so you can pin it? Type Y or N, then Enter: "
If LCase(Left(Trim(WScript.StdIn.ReadLine), 1)) = "y" Then
    sh.Run "explorer.exe /select,""" & dir & "\Go Dark.lnk""", 1, False
    Say "Right-click ""Go Dark"" > Pin to taskbar (on Windows 11 it may be under ""Show more options"")."
End If

Say ""
Say "== Done"
Say "Desktop shortcuts: ""Screen OFF"" and ""Screen ON"". Start menu: ""Go Dark"", ""Screen ON""."
