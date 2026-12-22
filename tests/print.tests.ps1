# Prints two documents to the "DeskHub" printer the way any program does, then lets print.test.js use
# the print window. Afterwards it checks what came out of a second printer that writes to a file.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
$tmp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$env:SHOTS = "$tmp\shots"
[void](New-Item -ItemType Directory -Force $env:SHOTS)
Add-Type -AssemblyName System.Drawing

$out = "$env:SHOTS\printed.pdf"
Add-PrinterPort -Name $out
Add-Printer -Name 'Test Printer' -DriverName 'Microsoft Print To PDF' -PortName $out

function Print-Document($name, $pages) {
    $script:n = 0
    $d = New-Object Drawing.Printing.PrintDocument
    $d.PrinterSettings.PrinterName = 'DeskHub'
    $d.PrintController = New-Object Drawing.Printing.StandardPrintController
    $d.DocumentName = $name
    $d.add_PrintPage({
        $script:n++
        $_.Graphics.DrawString("$name, page $($script:n)", (New-Object Drawing.Font 'Segoe UI', 24), [Drawing.Brushes]::DarkBlue, 80, 100)
        $_.Graphics.DrawRectangle([Drawing.Pens]::Red, 80, 160, 600, 700)
        $_.HasMorePages = $script:n -lt $pages
    }.GetNewClosure())
    $d.Print()
}

# What AnyDesk writes in its log when somebody connects
[void](New-Item -ItemType Directory -Force "$env:ProgramData\AnyDesk")
Set-Content "$env:ProgramData\AnyDesk\ad_svc.trace" "   info $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff')       back   2472   2496                app.backend_session - Incoming session request: Front desk (123456789)"

(Get-Content config.ini) -replace '^PrintPage=.*', 'PrintPage=http://localhost:8080/print/' -replace '^MicServer=.*', 'MicServer=http://localhost:8080' | Set-Content config.ini
$app = Start-Process powershell -PassThru -ArgumentList '-NoProfile -STA -ExecutionPolicy Bypass -File .\print.ps1 -Hidden -BrowserArgs "--remote-debugging-port=9334"' -RedirectStandardError "$tmp\app-errors.txt" -RedirectStandardOutput "$tmp\app-output.txt"
npm install --no-save --prefix $tmp playwright-core@1
$env:NODE_PATH = "$tmp\node_modules"
Print-Document 'Microsoft Word - Test order.docx' 3
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    try { if ((Invoke-RestMethod 'http://127.0.0.1:9334/json') | Where-Object { $_.url -like '*dialog.html*' }) { break } } catch { }
}
Print-Document 'Second document' 1

node tests\print.test.js
$failed = $LASTEXITCODE
Write-Host "App still running: $(-not $app.HasExited)"
Get-Content "$tmp\app-*.txt"
Get-ChildItem "$env:LOCALAPPDATA\DeskHub\Print" -Recurse -File -Exclude *.log | Where-Object { $_.FullName -notlike '*\window\*' } | ForEach-Object { Write-Host "$($_.FullName) $($_.Length)" }
if ($failed) { exit 1 }

. .\print-lib.ps1
$pdf = Open-Pdf $out
if ($pdf.PageCount -ne 2) { throw "Expected 2 printed sides, got $($pdf.PageCount)" }
$p = $pdf.GetPage(0)
if ($p.Size.Width -le $p.Size.Height) { throw 'Two upright pages side by side should be printed on a landscape sheet' }
Save-PdfPage $pdf 1 "$env:SHOTS\printed.png" 1100
if (Get-ChildItem "$env:LOCALAPPDATA\DeskHub\Print\jobs") { throw 'A document was left behind' }
if (Get-PrintJob -PrinterName 'DeskHub') { throw 'The print queue still holds documents' }

# Where the ink is on a page, as parts of its width and height
function Find-Ink($file, $page) {
    $doc = Open-Pdf $file
    $png = "$env:SHOTS\ink-$([Guid]::NewGuid().ToString('N')).png"
    Save-PdfPage $doc $page $png 425
    $b = [Drawing.Bitmap]::FromFile($png)
    $r = @{ left = 1.0; right = 0.0; top = 1.0; bottom = 0.0; color = $false; pages = $doc.PageCount }
    for ($y = 0; $y -lt $b.Height; $y += 2) { for ($x = 0; $x -lt $b.Width; $x++) {
        $c = $b.GetPixel($x, $y)
        if ($c.R + $c.G + $c.B -gt 690) { continue }
        $r.left = [Math]::Min($r.left, $x / $b.Width); $r.right = [Math]::Max($r.right, $x / $b.Width)
        $r.top = [Math]::Min($r.top, $y / $b.Height); $r.bottom = [Math]::Max($r.bottom, $y / $b.Height)
        if ([Math]::Max($c.R, [Math]::Max($c.G, $c.B)) - [Math]::Min($c.R, [Math]::Min($c.G, $c.B)) -gt 60) { $r.color = $true }
    } }
    $b.Dispose()
    return $r
}
$ink = Find-Ink $out 1
if ($ink.left -gt 0.2 -or $ink.right -lt 0.8 -or -not $ink.color) { throw "The two pages are not side by side in color: $($ink | ConvertTo-Json)" }

# print-pdf.ps1 by itself, with other options
$source = "$env:SHOTS\source.pdf"
Add-PrinterPort -Name $source
Set-Printer -Name 'Test Printer' -PortName $source
function Wait-Pdf($file) {
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        try { $f = [IO.File]::Open($file, 'Open', 'Read', 'None'); $n = $f.Length; $f.Dispose(); if ($n) { return } } catch { }
    }
    throw "$file was not printed"
}
$d = New-Object Drawing.Printing.PrintDocument
$d.PrinterSettings.PrinterName = 'Test Printer'
$d.PrintController = New-Object Drawing.Printing.StandardPrintController
$script:n = 0
$d.add_PrintPage({ $script:n++; $_.Graphics.FillRectangle([Drawing.Brushes]::Red, 200, 300, 400, 500); $_.HasMorePages = $script:n -lt 2 })
$d.Print()
Wait-Pdf $source
$before = Find-Ink $source 1

function Test-Print($name, $changes) {
    $o = @{ pdf = $source; name = $name; printer = 'Test Printer'; devmode = ''; copies = 1; collate = $true; color = $true; sides = 'one'; paper = 0; tray = 0
        scale = 'auto'; percent = 100; dpi = 150; toFile = "$env:SHOTS\$name.pdf"
        sheets = @(@{ pages = @(1); landscape = $false; cols = 1; rows = 1 }, @{ pages = @(2); landscape = $false; cols = 1; rows = 1 }) }
    foreach ($k in $changes.Keys) { $o[$k] = $changes[$k] }
    Set-Content "$tmp\$name.json" ($o | ConvertTo-Json -Depth 6) -Encoding UTF8
    $p = Start-Process powershell -PassThru -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -File .\print-pdf.ps1 -Job `"$tmp\$name.json`""
    if ($p.ExitCode) { return Get-Content "$tmp\$name.json.error" -Raw }
    Wait-Pdf $o.toFile
    $r = Find-Ink $o.toFile 1
    Write-Host "$name $($r | ConvertTo-Json -Compress)"
    return $r
}
$same = Test-Print 'same' @{}
foreach ($k in 'left', 'right', 'top', 'bottom') {
    if ([Math]::Abs($same[$k] - $before[$k]) -gt 0.01) { throw "On the same paper the page must not move or shrink ($k)" }
}
$half = Test-Print 'half' @{ scale = 'custom'; percent = 50; color = $false }
if ([Math]::Abs(($half.right - $half.left) * 2 - ($before.right - $before.left)) -gt 0.02) { throw 'Half size is not half' }
if ($half.color) { throw 'Black and white came out in color' }
$three = Test-Print 'three' @{ copies = 3 }
if ($three.pages -ne 6) { throw "3 copies of 2 pages gave $($three.pages) pages" }
$wrong = Test-Print 'wrong' @{ printer = 'No such printer' }
if ("$wrong" -notmatch 'is not available') { throw "A missing printer gave: $wrong" }

Remove-Printer 'Test Printer'
Write-Host 'OK'
exit 0
