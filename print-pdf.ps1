<#
  DeskHub - prints a PDF on a Windows printer without showing any window. Started by print.ps1.
  -Job is a JSON file made by the print window. It already says which pages go on which sheet, so the
  paper looks like the preview. While printing, "<Job>.progress" holds the number of sheets done.
#>
param([Parameter(Mandatory)][string]$Job)
$ErrorActionPreference = 'Stop'
trap {
    Set-Content -Path "$Job.error" -Value $_.Exception.GetBaseException().Message -Encoding UTF8
    exit 1
}
. (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'print-lib.ps1')

$o = Get-Content $Job -Raw -Encoding UTF8 | ConvertFrom-Json
$pdf = Open-Pdf $o.pdf
$ps = Get-PrinterSettings $o.printer $o.devmode
$page = $ps.DefaultPageSettings

# Copies: leave them to the printer if it can make them, otherwise send the sheets again.
$copies = [Math]::Max(1, [int]$o.copies)
$repeat = 1
if ($copies -le $ps.MaximumCopies) { $ps.Copies = $copies; $ps.Collate = [bool]$o.collate } else { $ps.Copies = 1; $repeat = $copies }
if ($ps.CanDuplex) { $ps.Duplex = switch ($o.sides) { 'long' { 'Vertical' } 'short' { 'Horizontal' } default { 'Simplex' } } }
$page.Color = [bool]$o.color
foreach ($p in $ps.PaperSizes)   { if ($p.RawKind -eq $o.paper) { $page.PaperSize = $p; break } }
foreach ($s in $ps.PaperSources) { if ($s.RawKind -eq $o.tray)  { $page.PaperSource = $s; break } }

$sheets = @($o.sheets)
if ($repeat -gt 1) {
    if ($o.collate) {
        # On two-sided paper every copy has to start on a new sheet
        if ($o.sides -ne 'one' -and $sheets.Count % 2) { $sheets += [pscustomobject]@{ pages = @(); landscape = $false; cols = 1; rows = 1 } }
        $sheets = @(1..$repeat | ForEach-Object { $sheets })
    } else {
        $sheets = @($sheets | ForEach-Object { $s = $_; 1..$repeat | ForEach-Object { $s } })
    }
}

$doc = New-Object Drawing.Printing.PrintDocument
$doc.PrinterSettings = $ps
$doc.DefaultPageSettings = $page
$doc.DocumentName = $o.name
$doc.PrintController = New-Object Drawing.Printing.StandardPrintController    # no "printing page 1" pop-up
if ($o.toFile) { $ps.PrintToFile = $true; $ps.PrintFileName = $o.toFile }      # used by the tests

$look = New-Object Drawing.Imaging.ImageAttributes
if (-not $o.color) {    # not every printer driver turns colour off by itself
    $grey = New-Object Drawing.Imaging.ColorMatrix
    foreach ($to in 0, 1, 2) { $grey.Item(0, $to) = 0.299; $grey.Item(1, $to) = 0.587; $grey.Item(2, $to) = 0.114 }
    $look.SetColorMatrix($grey)
}
$look.SetWrapMode([Drawing.Drawing2D.WrapMode]::TileFlipXY)    # keeps the edges of pictures sharp

$script:next = 0
$script:failure = $null
$image = "$Job.png"
$doc.add_QueryPageSettings({ $_.PageSettings.Landscape = [bool]$sheets[$script:next].landscape })
$doc.add_PrintPage({
    param($sender, $e)
    try {
        $sheet = $sheets[$script:next]
        $g = $e.Graphics
        $g.InterpolationMode = 'HighQualityBicubic'
        $area = $g.VisibleClipBounds          # what the printer can reach, in 1/100 inch
        $cellW = $area.Width / $sheet.cols
        $cellH = $area.Height / $sheet.rows
        $i = 0
        foreach ($number in @($sheet.pages)) {
            $p = $pdf.GetPage([uint32]($number - 1))
            $w = $p.Size.Width / 96 * 100; $h = $p.Size.Height / 96 * 100
            $p.Dispose()
            $single = $sheet.cols * $sheet.rows -eq 1
            $fit = [Math]::Min($cellW / $w, $cellH / $h)
            $samePaper = [Math]::Abs($w - $e.PageBounds.Width) -lt 10 -and [Math]::Abs($h - $e.PageBounds.Height) -lt 10
            if ($single -and ($o.scale -eq 'custom' -or $o.scale -eq 'actual' -or ($o.scale -eq 'auto' -and $samePaper))) {
                # Real size, in the middle of the paper itself
                $zoom = if ($o.scale -eq 'custom') { $o.percent / 100 } else { 1 }
                $x = ($e.PageBounds.Width - $w * $zoom) / 2 - $e.PageSettings.HardMarginX
                $y = ($e.PageBounds.Height - $h * $zoom) / 2 - $e.PageSettings.HardMarginY
            } else {
                $zoom = if ($single) { $fit } else { $fit * 0.96 }     # a little space between the pages
                $x = $area.X + ($i % $sheet.cols) * $cellW + ($cellW - $w * $zoom) / 2
                $y = $area.Y + [Math]::Floor($i / $sheet.cols) * $cellH + ($cellH - $h * $zoom) / 2
            }
            Save-PdfPage $pdf $number $image ([Math]::Max(1, [Math]::Round($w * $zoom / 100 * $o.dpi)))
            $picture = [Drawing.Image]::FromFile($image)
            try {
                $corners = [Drawing.PointF[]]@(
                    (New-Object Drawing.PointF $x, $y), (New-Object Drawing.PointF ($x + $w * $zoom), $y), (New-Object Drawing.PointF $x, ($y + $h * $zoom)))
                $all = New-Object Drawing.RectangleF 0, 0, $picture.Width, $picture.Height
                $g.DrawImage($picture, $corners, $all, [Drawing.GraphicsUnit]::Pixel, $look)
            } finally { $picture.Dispose() }
            $i++
        }
        $script:next++
        Set-Content -Path "$Job.progress" -Value "$($script:next) $($sheets.Count)"
        $e.HasMorePages = $script:next -lt $sheets.Count
    } catch {
        $script:failure = $_.Exception.GetBaseException().Message    # an error inside this event would be lost
        $e.Cancel = $true
    }
})
$doc.Print()
Remove-Item $image -ErrorAction SilentlyContinue
if ($script:failure) { throw $script:failure }
