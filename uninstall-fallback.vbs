' DeskHub - basic uninstaller, used automatically by uninstall.bat when PowerShell
' is blocked or the main uninstaller fails. Leaves this folder in place.
Option Explicit
Dim fso, sh, dir, wmi, p, svc, f, desk, startup, progs
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)

If fso.FileExists(dir & "\ControlMyMonitor.exe") Then
    WScript.Echo "Turning the screen back on..."
    sh.Run "cmd /c """ & dir & "\Screen ON.bat""", 0, True
End If

On Error Resume Next
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
For Each p In wmi.ExecQuery("SELECT * FROM Win32_Process WHERE CommandLine LIKE '%keep-dark.bat%' OR CommandLine LIKE '%companion.ps1%' OR CommandLine LIKE '%remote-mic.ps1%' OR CommandLine LIKE '%\\print.ps1%' OR CommandLine LIKE '%hotkeys.ahk%'")
    ' Only what runs from this folder: Screen Privacy may be set up next to DeskHub
    If InStr(1, p.CommandLine & "", dir & "\", 1) > 0 Then p.Terminate
Next
Set svc = CreateObject("Schedule.Service")
svc.Connect
svc.GetFolder("\").DeleteTask "DeskHub - restore", 0
Err.Clear

desk = sh.SpecialFolders("Desktop")
startup = sh.SpecialFolders("Startup")
progs = sh.SpecialFolders("Programs") & "\DeskHub"
For Each f In Array(desk & "\Screen OFF.lnk", desk & "\Screen ON.lnk")
    If fso.FileExists(f) Then
        If InStr(1, sh.CreateShortcut(f).Arguments, dir & "\", 1) > 0 Then fso.DeleteFile f, True
    End If
Next
For Each f In Array(startup & "\DeskHub hotkeys.lnk", startup & "\DeskHub companion.lnk", startup & "\DeskHub remote mic.lnk", startup & "\DeskHub print.lnk", dir & "\Go Dark.lnk", dir & "\dark.flag")
    If fso.FileExists(f) Then fso.DeleteFile f, True
Next
For Each p In wmi.ExecQuery("SELECT * FROM Win32_Printer WHERE Name = 'DeskHub'")
    CreateObject("Shell.Application").ShellExecute "rundll32.exe", "printui.dll,PrintUIEntry /dl /n ""DeskHub""", "", "runas", 0
Next
If fso.FolderExists(progs) Then fso.DeleteFolder progs, True
On Error GoTo 0

WScript.Echo "Removed: scheduled task, desktop and Start menu shortcuts, hotkeys. Unpin ""Go Dark"" from the taskbar yourself if you pinned it."
WScript.Echo "You can now delete this folder."
