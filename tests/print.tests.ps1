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
Remove-Printer 'Test Printer'
Write-Host 'OK'
exit 0
