' Pop-up shown when the monitor was woken during dark mode and re-darkened
msg = "Someone turned on your monitor at " & FormatDateTime(Now, vbLongTime) & " on " & FormatDateTime(Now, vbShortDate) & "." & vbCrLf & vbCrLf & "It has been darkened again."
CreateObject("WScript.Shell").Popup msg, 0, "Screen privacy alert", 48 + 4096
