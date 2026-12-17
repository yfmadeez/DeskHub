' Runs a .bat file from this folder with no visible window: wscript run-hidden.vbs "file.bat"
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "cmd /c """ & dir & "\" & WScript.Arguments(0) & """", 0, False
