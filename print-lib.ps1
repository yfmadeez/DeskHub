<# DeskHub - functions shared by print.ps1 (the print window) and print-pdf.ps1 (which does the printing).
   Uses only what comes with Windows 10 and 11: its own PDF reader draws the pages. #>
Add-Type -AssemblyName System.Drawing, System.Runtime.WindowsRuntime
[void][Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
[void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]

# Windows' newer functions run in the background; these wait for them to finish.
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
$waitResult = $asTask | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$waitAction = $asTask | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1
function Wait-Result($operation, [Type]$type) {
    $task = $waitResult.MakeGenericMethod($type).Invoke($null, @($operation))
    [void]$task.Wait(-1)
    return $task.Result
}
function Wait-Action($action) { [void]$waitAction.Invoke($null, @($action)).Wait(-1) }

function Open-Pdf($path) {
    $file = Wait-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    return Wait-Result ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])
}

# Draws one page (counted from 1) into a PNG file that is $width pixels wide.
function Save-PdfPage($pdf, [int]$number, [string]$path, [int]$width) {
    $folder = Wait-Result ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync((Split-Path -Parent $path))) ([Windows.Storage.StorageFolder])
    $file = Wait-Result ($folder.CreateFileAsync((Split-Path -Leaf $path), [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
    $stream = Wait-Result ($file.OpenAsync([Windows.Storage.FileAccessMode]::ReadWrite)) ([Windows.Storage.Streams.IRandomAccessStream])
    $page = $pdf.GetPage($number - 1)
    try {
        $options = New-Object Windows.Data.Pdf.PdfPageRenderOptions
        $options.DestinationWidth = $width
        Wait-Action ($page.RenderToStreamAsync($stream, $options))
    } finally {
        $page.Dispose()
        $stream.Dispose()
    }
}

# The printer's own settings window (staples, booklets, colour profiles...). Its answer is an opaque
# block of bytes, the DEVMODE, that is kept as text and given back to the printer when printing.
if (-not ('DeskHub.PrinterDialog' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Drawing.Printing;
using System.Runtime.InteropServices;
namespace DeskHub {
    public static class PrinterDialog {
        [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool OpenPrinter(string name, out IntPtr printer, IntPtr defaults);
        [DllImport("winspool.drv")] static extern bool ClosePrinter(IntPtr printer);
        [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)] static extern int DocumentProperties(IntPtr window, IntPtr printer, string name, IntPtr output, IntPtr input, int mode);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags, UIntPtr bytes);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr memory);
        [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr memory);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalFree(IntPtr memory);
        const int Output = 2, Prompt = 4, Input = 8;

        // Returns the chosen settings, or null when the person cancelled.
        public static byte[] Show(IntPtr window, PrinterSettings settings) {
            IntPtr printer;
            if (!OpenPrinter(settings.PrinterName, out printer, IntPtr.Zero)) throw new Win32Exception();
            IntPtr current = IntPtr.Zero, chosen = IntPtr.Zero;
            try {
                int size = DocumentProperties(window, printer, settings.PrinterName, IntPtr.Zero, IntPtr.Zero, 0);
                if (size <= 0) throw new Win32Exception();
                current = settings.GetHdevmode(settings.DefaultPageSettings);
                chosen = Marshal.AllocHGlobal(size);
                int answer = DocumentProperties(window, printer, settings.PrinterName, chosen, GlobalLock(current), Output | Prompt | Input);
                GlobalUnlock(current);
                if (answer < 0) throw new Win32Exception();
                if (answer != 1) return null;
                byte[] bytes = new byte[size];
                Marshal.Copy(chosen, bytes, 0, size);
                return bytes;
            } finally {
                if (chosen != IntPtr.Zero) Marshal.FreeHGlobal(chosen);
                if (current != IntPtr.Zero) GlobalFree(current);
                ClosePrinter(printer);
            }
        }

        public static void Apply(PrinterSettings settings, byte[] bytes) {
            IntPtr memory = GlobalAlloc(0x42, (UIntPtr)(uint)bytes.Length);
            try {
                Marshal.Copy(bytes, 0, GlobalLock(memory), bytes.Length);
                GlobalUnlock(memory);
                settings.SetHdevmode(memory);
                settings.DefaultPageSettings.SetHdevmode(memory);
            } finally { GlobalFree(memory); }
        }
    }
}
'@
}

function Get-PrinterSettings([string]$printer, [string]$devmode) {
    $ps = New-Object Drawing.Printing.PrinterSettings
    $ps.PrinterName = $printer
    if (-not $ps.IsValid) { throw "The printer `"$printer`" is not available." }
    if ($devmode) { [DeskHub.PrinterDialog]::Apply($ps, [Convert]::FromBase64String($devmode)) }
    return $ps
}
