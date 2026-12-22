<#
  DeskHub - Print. Runs on the computer you control. Start it with print.vbs.
  Programs print to the "DeskHub" printer, which saves the document as a PDF in the inbox folder. This
  script then opens the print window (print\dialog.html in WebView2, the Edge engine built into Windows),
  where you choose on which computer, by name, and how the document is printed.
  Options:  -Hidden       wait for documents without opening the window
            -DataDir      where documents and settings are kept (for tests; the printer uses the default)
            -BrowserArgs  extra WebView2 options (for tests)
#>
param([switch]$Hidden, [string]$DataDir = "$env:LOCALAPPDATA\DeskHub\Print", [string]$BrowserArgs = '')
$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$lib = Join-Path $dir 'webview2'

# Only one copy runs. Opening it again shows the window of the first one.
$first = $false
$mutex = New-Object Threading.Mutex($true, 'Local\DeskHubPrint', [ref]$first)
$showSignal = New-Object Threading.EventWaitHandle($false, 'AutoReset', 'Local\DeskHubPrintShow')
if (-not $first) {
    if (-not $Hidden) { [void]$showSignal.Set() }
    exit
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
function Show-Problem($text) { [void][Windows.Forms.MessageBox]::Show($text, 'DeskHub Print', 'OK', 'Warning') }
trap { Show-Problem "DeskHub Print stopped: $($_.Exception.GetBaseException().Message)"; exit 1 }

if (-not (Test-Path (Join-Path $lib 'Microsoft.Web.WebView2.WinForms.dll'))) {
    Show-Problem "DeskHub Print is not installed yet. Run install-print.bat in this folder first:`n$dir"
    exit 1
}
Add-Type -Path (Join-Path $lib 'Microsoft.Web.WebView2.Core.dll')
Add-Type -Path (Join-Path $lib 'Microsoft.Web.WebView2.WinForms.dll')
[Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath($lib)
. (Join-Path $dir 'print-lib.ps1')
if (-not ('DeskHub.Session' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace DeskHub {
    public static class Session {
        [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode)] static extern bool WTSQuerySessionInformation(IntPtr server, int session, int info, out IntPtr buffer, out int bytes);
        [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr memory);
        // The name of the computer a Windows Remote Desktop session comes from, or "".
        public static string ClientName() {
            IntPtr buffer; int bytes;
            if (!WTSQuerySessionInformation(IntPtr.Zero, -1, 10, out buffer, out bytes)) return "";
            try { return Marshal.PtrToStringUni(buffer) ?? ""; } finally { WTSFreeMemory(buffer); }
        }
    }
}
'@
}

$cfg = @{}
Get-Content (Join-Path $dir 'config.ini') | Where-Object { $_ -match '^\s*[^;#\s][^=]*=' } | ForEach-Object {
    $k, $v = $_ -split '=', 2; $cfg[$k.Trim()] = $v.Trim()
}

# Documents are private: whatever an earlier run left behind is deleted at the start.
$inbox = Join-Path $DataDir 'inbox\document.pdf'
$jobs  = Join-Path $DataDir 'jobs'
$namesFile = Join-Path $DataDir 'names.json'
Remove-Item $jobs -Recurse -Force -ErrorAction SilentlyContinue
[void](New-Item -ItemType Directory -Force -Path $jobs, (Split-Path -Parent $inbox))

# ---------- the computer you are sitting at ----------
# Windows Remote Desktop tells its name. AnyDesk writes the caller's name and address in its log.
# With other apps the name is typed once, in the window or on the web page.
function Find-LocalComputer {
    if ([Windows.Forms.SystemInformation]::TerminalServerSession) {
        $n = [DeskHub.Session]::ClientName()
        if ($n) { return @{ key = "rdp:$n"; name = $n; source = 'Remote Desktop' } }
    }
    $log = @("$env:ProgramData\AnyDesk\ad_svc.trace", "$env:APPDATA\AnyDesk\ad.trace") | Where-Object { Test-Path $_ } |
        Get-Item | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-1) } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($log) {
        try {
            $s = New-Object IO.FileStream($log.FullName, 'Open', 'Read', 'ReadWrite,Delete')
            try {
                [void]$s.Seek(-[Math]::Min($s.Length, 1MB), 'End')      # the newest part is enough
                $text = (New-Object IO.StreamReader($s)).ReadToEnd()
            } finally { $s.Dispose() }
            $calls = [regex]::Matches($text, '(\d{4}-\d\d-\d\d) [^\r\n]*Incoming session request: ([^\r\n]*?) \((\d+)\)')
            if ($calls.Count) {
                $c = $calls[$calls.Count - 1]
                if ([datetime]$c.Groups[1].Value -ge (Get-Date).Date.AddDays(-1)) {
                    return @{ key = "anydesk:$($c.Groups[3].Value)"; name = $c.Groups[2].Value; source = 'AnyDesk' }
                }
            }
        } catch { }     # the log may be unreadable; the name can still be typed
    }
    return @{ key = ''; name = ''; source = '' }
}
function Read-Names {
    $names = @{}
    try { (Get-Content $namesFile -Raw -Encoding UTF8 | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $names[$_.Name] = $_.Value } } catch { }
    return $names
}
function Send-LocalComputer {
    $found = Find-LocalComputer
    $names = Read-Names
    if ($found.key -and $names[$found.key]) { $found.name = $names[$found.key]; $found.source = 'saved' }
    Send-Page @{ kind = 'local'; key = $found.key; name = $found.name; source = $found.source }
}

# ---------- printers ----------
function Send-Printers {
    $info = @{}
    try { Get-CimInstance Win32_Printer | ForEach-Object { $info[$_.Name] = $_ } } catch { }
    $list = @(foreach ($name in [Drawing.Printing.PrinterSettings]::InstalledPrinters) {
        if ($name -eq 'DeskHub') { continue }
        $i = $info[$name]
        # Remote-desktop apps add printers here that really print where you are sitting
        $via = if ($name -match '\(redirected \d+\)$' -or ($i -and $i.PortName -match '^TS\d+')) { 'Remote Desktop' }
               elseif ($name -match '^(AnyDesk|TeamViewer)') { $Matches[1] } else { '' }
        @{ name = $name; via = $via; default = [bool]($i -and $i.Default); offline = [bool]($i -and $i.WorkOffline) }
    })
    Send-Page @{ kind = 'printers'; list = $list }
}
function Get-Abilities([string]$printer, [string]$devmode) {
    $ps = Get-PrinterSettings $printer $devmode
    $page = $ps.DefaultPageSettings
    return @{
        kind = 'abilities'; printer = $printer
        duplex = $ps.CanDuplex; color = $ps.SupportsColor
        papers = @($ps.PaperSizes | Where-Object { $_.Width -gt 0 } | ForEach-Object { @{ id = $_.RawKind; name = $_.PaperName; w = $_.Width; h = $_.Height } })
        trays = @($ps.PaperSources | ForEach-Object { @{ id = $_.RawKind; name = $_.SourceName } })
        now = @{
            paper = $page.PaperSize.RawKind; tray = $page.PaperSource.RawKind; color = $page.Color; copies = $ps.Copies
            sides = switch ("$($ps.Duplex)") { 'Vertical' { 'long' } 'Horizontal' { 'short' } default { 'one' } }
        }
    }
}

# ---------- documents ----------
$script:doc = $null            # the document in the window: id, path, name, pdf
$script:waiting = New-Object Collections.Queue
$script:printing = $null

# The PDF itself has no title, so the name comes from the print queue, which keeps finished documents
# until they are deleted here.
function Get-DocumentName {
    try {
        $all = @(Get-PrintJob -PrinterName 'DeskHub' -ErrorAction Stop | Sort-Object Id)
        $all | Remove-PrintJob -ErrorAction SilentlyContinue
        if ($all.Count) { return $all[-1].DocumentName }
    } catch { }
    return 'Document'
}
function Test-Inbox {
    if (-not (Test-Path $inbox)) { return }
    try { $s = New-Object IO.FileStream($inbox, 'Open', 'ReadWrite', 'None') } catch { return }    # still being written
    try {
        if ($s.Length -lt 64) { return }
        $tail = New-Object byte[] ([Math]::Min(1024, $s.Length))
        [void]$s.Seek(-$tail.Length, 'End')
        [void]$s.Read($tail, 0, $tail.Length)
    } finally { $s.Dispose() }
    if ([Text.Encoding]::ASCII.GetString($tail) -notmatch '%%EOF') { return }
    $id = [Guid]::NewGuid().ToString('N')
    $path = Join-Path $jobs "$id.pdf"
    try { Move-Item $inbox $path } catch { return }
    Add-Document $id $path (Get-DocumentName)
}
function Add-Document($id, $path, $name) {
    # Programs add things like "Microsoft Word - "
    $name = ($name -replace '^Microsoft (Word|Excel|PowerPoint|Outlook) - ', '').Trim()
    $script:waiting.Enqueue(@{ id = $id; path = $path; name = $name })
    Show-Window
    if ($script:doc) { Send-Page @{ kind = 'waiting'; count = $script:waiting.Count } } else { Show-NextDocument }
}
function Show-NextDocument {
    if (-not $script:pageReady) { return }
    if ($script:waiting.Count -eq 0) { $script:doc = $null; Send-Page @{ kind = 'empty' }; return }
    $script:doc = $script:waiting.Dequeue()
    try {
        $pdf = Open-Pdf $script:doc.path
        $sizes = @(for ($i = 0; $i -lt $pdf.PageCount; $i++) {
            $p = $pdf.GetPage($i); @{ w = [Math]::Round($p.Size.Width / 0.96, 1); h = [Math]::Round($p.Size.Height / 0.96, 1) }; $p.Dispose()
        })
        $script:doc.pdf = $pdf
        Send-Page @{ kind = 'document'; id = $script:doc.id; name = $script:doc.name; pages = $sizes; waiting = $script:waiting.Count }
    } catch {
        $bad = $script:doc.name
        Remove-Document
        Send-Page @{ kind = 'problem'; text = "`"$bad`" could not be opened. It may be damaged or need a password." }
        Show-NextDocument
    }
}
function Remove-Document {
    if (-not $script:doc) { return }
    $id = $script:doc.id
    $script:doc = $null
    [GC]::Collect(); [GC]::WaitForPendingFinalizers()     # Windows' PDF reader holds the file until then
    Get-ChildItem $jobs -Filter "$id*" | Remove-Item -Force -ErrorAction SilentlyContinue
}

# ---------- printing on a Windows printer ----------
function Start-Printing($m) {
    if ($script:printing -or -not $script:doc) { return }
    $job = Join-Path $jobs "$($script:doc.id).json"
    $o = $m.options
    $o | Add-Member pdf $script:doc.path -Force
    $o | Add-Member name $script:doc.name -Force
    Remove-Item "$job*" -Force -ErrorAction SilentlyContinue
    Set-Content -Path $job -Value ($o | ConvertTo-Json -Depth 6) -Encoding UTF8
    $p = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -File `"$dir\print-pdf.ps1`" -Job `"$job`""
    [void]$p.Handle      # without this, Windows PowerShell can't tell the exit code later
    $script:printing = @{ process = $p; job = $job; last = '' }
}
function Test-Printing {
    if (-not $script:printing) { return }
    $job = $script:printing.job
    if (-not $script:printing.process.HasExited) {
        $now = Get-Content "$job.progress" -ErrorAction SilentlyContinue
        if ($now -and $now -ne $script:printing.last) {
            $script:printing.last = $now
            $done, $all = "$now" -split ' '
            Send-Page @{ kind = 'progress'; done = [int]$done; all = [int]$all }
        }
        return
    }
    $failed = $script:printing.process.ExitCode -ne 0
    $script:printing = $null
    $why = if (Test-Path "$job.error") { (Get-Content "$job.error" -Raw -Encoding UTF8).Trim() } else { 'The printer did not answer.' }
    if ($failed) { Send-Page @{ kind = 'failed'; text = $why } } else { Send-Page @{ kind = 'printed' } }
}

# ---------- window ----------
$form = New-Object Windows.Forms.Form
$form.Text = 'DeskHub Print'
$form.AutoScaleMode = 'Dpi'
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.ClientSize = New-Object Drawing.Size ([Math]::Min(1040, $area.Width - 40)), ([Math]::Min(780, $area.Height - 60))
$form.MinimumSize = New-Object Drawing.Size 640, 480
$form.StartPosition = 'CenterScreen'
$printIcon = Join-Path $env:WINDIR 'System32\printui.exe'
if (Test-Path $printIcon) { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon($printIcon) }

$script:pageReady = $false
function Send-Page($message) {
    if ($script:pageReady) { $web.CoreWebView2.PostWebMessageAsJson((ConvertTo-Json $message -Depth 6 -Compress)) }
}
function Show-Window {
    $form.Show()
    if ($form.WindowState -eq 'Minimized') { $form.WindowState = 'Normal' }
    $form.TopMost = $true; $form.TopMost = $false     # comes to the front even while another program is in use
    $form.Activate()
}
# Closing the window cancels the document in it. The connection to the other computer stays.
$form.add_FormClosing({
    if ($_.CloseReason -ne 'UserClosing') { return }
    $_.Cancel = $true
    if ($script:printing) { return }
    Remove-Document
    $form.Hide()
    Show-NextDocument
    if ($script:doc) { Show-Window }
})

$web = New-Object Microsoft.Web.WebView2.WinForms.WebView2
$web.Dock = 'Fill'
$props = New-Object Microsoft.Web.WebView2.WinForms.CoreWebView2CreationProperties
$props.UserDataFolder = Join-Path $DataDir 'window'
# Keep the page at full speed while its window is hidden, so the other computer stays connected.
$props.AdditionalBrowserArguments = "--disable-background-timer-throttling --disable-renderer-backgrounding --disable-backgrounding-occluded-windows $BrowserArgs"
$web.CreationProperties = $props
$form.Controls.Add($web)

# .example names never exist on the internet, so these addresses can only mean the local folders.
$site = 'print.example'
$filesSite = 'print-files.example'
$query = foreach ($p in @(@('page', 'PrintPage'), @('server', 'MicServer'), @('stun', 'MicStun'))) {
    if ($cfg[$p[1]]) { "$($p[0])=$([Uri]::EscapeDataString($cfg[$p[1]]))" }
}
$start = "https://$site/print/dialog.html?$($query -join '&')"

function Invoke-PageCommand($m) {
    switch ($m.cmd) {
        'ready' {
            $script:pageReady = $true
            Send-Page @{ kind = 'remote'; name = $env:COMPUTERNAME }
            Send-LocalComputer
            Send-Printers
            if ($script:doc) { $script:waiting.Enqueue($script:doc); $script:doc = $null }    # the page was reloaded
            Show-NextDocument
        }
        'refresh'    { Send-LocalComputer; Send-Printers }
        'abilities'  { Send-Page (Get-Abilities $m.printer $m.devmode) }
        'preview'    {
            if ($script:doc -and $m.id -eq $script:doc.id) {
                $file = "$($m.id)-$([int]$m.page).png"
                if (-not (Test-Path (Join-Path $jobs $file))) { Save-PdfPage $script:doc.pdf $m.page (Join-Path $jobs $file) 900 }
                Send-Page @{ kind = 'preview'; id = $m.id; page = [int]$m.page; file = $file }
            }
        }
        'properties' {
            $ps = Get-PrinterSettings $m.printer $m.devmode
            $bytes = [DeskHub.PrinterDialog]::Show($form.Handle, $ps)
            if ($bytes) {
                $text = [Convert]::ToBase64String($bytes)
                $a = Get-Abilities $m.printer $text
                $a.devmode = $text
                Send-Page $a
            }
        }
        'print'      { Start-Printing $m }
        'done'       { Remove-Document; Show-NextDocument; if (-not $script:doc -and -not $m.stay) { $form.Hide() } }
        'save'       {
            $d = New-Object Windows.Forms.SaveFileDialog
            $d.Filter = 'PDF|*.pdf'
            $d.FileName = ($script:doc.name -replace '[\\/:*?"<>|]', ' ' -replace '\.\w{2,4}$', '').Trim() + '.pdf'
            if ($d.ShowDialog($form) -eq 'OK') { Copy-Item $script:doc.path $d.FileName -Force; Send-Page @{ kind = 'saved'; file = $d.FileName } }
        }
        'open'       {
            $d = New-Object Windows.Forms.OpenFileDialog
            $d.Filter = 'PDF|*.pdf'
            if ($d.ShowDialog($form) -eq 'OK') {
                $id = [Guid]::NewGuid().ToString('N')
                Copy-Item $d.FileName (Join-Path $jobs "$id.pdf")
                Add-Document $id (Join-Path $jobs "$id.pdf") (Split-Path -Leaf $d.FileName)
            }
        }
        'name'       {
            if ($m.key) {
                $names = Read-Names
                $names[$m.key] = $m.name
                Set-Content -Path $namesFile -Value ($names | ConvertTo-Json) -Encoding UTF8
            }
        }
    }
}

$web.add_CoreWebView2InitializationCompleted({
    param($s, $e)
    if (-not $e.IsSuccess) {
        Show-Problem "DeskHub Print could not start: $($e.InitializationException.Message)`n`nRun install-print.bat again."
        [Windows.Forms.Application]::Exit()
        return
    }
    $core = $web.CoreWebView2
    $core.Settings.AreDefaultContextMenusEnabled = $false
    $core.Settings.IsStatusBarEnabled = $false
    $core.Settings.AreBrowserAcceleratorKeysEnabled = $false
    $core.SetVirtualHostNameToFolderMapping($site, $dir, 'DenyCors')
    $core.SetVirtualHostNameToFolderMapping($filesSite, $jobs, 'Allow')
    $core.add_WebMessageReceived({
        param($s, $e)
        try { Invoke-PageCommand ($e.TryGetWebMessageAsString() | ConvertFrom-Json) }
        catch { Send-Page @{ kind = 'problem'; text = $_.Exception.GetBaseException().Message } }
    })
    $core.add_ProcessFailed({
        param($s, $e)
        if ($e.ProcessFailedKind -eq 'BrowserProcessExited') {
            $script:restart = $true
            [Windows.Forms.Application]::Exit()
        } elseif ($e.ProcessFailedKind -eq 'RenderProcessExited') { $script:pageReady = $false; $web.Reload() }
    })
    $web.Source = [Uri]$start
})
$form.add_Shown({ [void]$web.EnsureCoreWebView2Async($null) })

# When this computer is locked, the page ends the connection and makes a new link.
$script:restart = $false
$onSession = [Microsoft.Win32.SessionSwitchEventHandler] {
    param($s, $e)
    if ($e.Reason -eq 'SessionLock') { Send-Page @{ kind = 'locked' } }
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 400
$timer.add_Tick({
    try {
        if ($showSignal.WaitOne(0)) { Show-Window; Send-LocalComputer; Send-Printers }
        Test-Inbox
        Test-Printing
    } catch { Send-Page @{ kind = 'problem'; text = $_.Exception.GetBaseException().Message } }
})
$timer.Start()

# The window, and the browser engine in it, only start when they are needed.
$app = New-Object Windows.Forms.ApplicationContext
[void]$form.Handle
[Microsoft.Win32.SystemEvents]::add_SessionSwitch($onSession)
if (-not $Hidden) { Show-Window }
[Windows.Forms.Application]::Run($app)

[Microsoft.Win32.SystemEvents]::remove_SessionSwitch($onSession)
$web.Dispose()
$mutex.ReleaseMutex()
$mutex.Dispose()
if ($script:restart) { Start-Process wscript.exe -ArgumentList "`"$dir\print.vbs`"", '-Hidden' }
