<# DeskHub - functions shared by install-mic.ps1 and install-print.ps1.
   They use $dir (this folder), $tmp (a folder for downloads) and $Yes from the installer. #>
function Step($msg) { Write-Host ''; Write-Host "== $msg" -ForegroundColor Cyan }
function Ask($question) {
    Write-Host ">>> QUESTION: $question Type Y or N, then Enter." -ForegroundColor Yellow
    return $Yes -or (Read-Host '[Y/N]') -match '^[Yy]'
}
# Downloaded programs run only if they are signed by the company they should come from.
function Test-Signer($file, $company) {
    $sig = Get-AuthenticodeSignature $file
    return $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match $company
}

# The Edge engine that shows the windows of Remote Mic and DeskHub Print
function Install-WebView2($app) {
    $lib = Join-Path $dir 'webview2'
    Step 'WebView2 (Microsoft)'
    $version = '1.0.4402.50'
    $sha256  = 'CE932A5FC2E49A050839434EEC3D31F8FF0B7CB8E2FFCC79CB541B256F4B1F2B'
    if ((Get-Content (Join-Path $lib 'version.txt') -ErrorAction SilentlyContinue) -eq $version) {
        Write-Host 'Already here.'
    } else {
        Write-Host 'Downloading from nuget.org ...'
        $zip = Join-Path $tmp 'webview2.zip'
        Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg" -OutFile $zip -UseBasicParsing
        if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $sha256) { throw 'The WebView2 download is damaged or was changed. Run the installer again.' }
        $pkg = Join-Path $tmp 'webview2'
        Expand-Archive $zip -DestinationPath $pkg
        $arch = switch ($env:PROCESSOR_ARCHITECTURE) { 'ARM64' { 'win-arm64' } 'x86' { 'win-x86' } default { 'win-x64' } }
        New-Item -ItemType Directory -Path $lib -Force | Out-Null
        Copy-Item "$pkg\lib\net462\Microsoft.Web.WebView2.Core.dll", "$pkg\lib\net462\Microsoft.Web.WebView2.WinForms.dll",
            "$pkg\runtimes\$arch\native\WebView2Loader.dll", "$pkg\LICENSE.txt" $lib -Force
        Set-Content (Join-Path $lib 'version.txt') $version
        Write-Host 'Done.'
    }

    # The WebView2 engine itself is part of Windows 11 and of nearly every Windows 10
    $id = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
    $engine = foreach ($key in "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\$id", "HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\$id", "HKCU:\Software\Microsoft\EdgeUpdate\Clients\$id") {
        (Get-ItemProperty $key -ErrorAction SilentlyContinue).pv
    }
    if (-not ($engine | Where-Object { $_ -and $_ -ne '0.0.0.0' })) {
        if (-not (Ask "$app needs the free Microsoft WebView2 Runtime. Download and install it from Microsoft now?")) { throw "$app cannot run without it." }
        $setup = Join-Path $tmp 'MicrosoftEdgeWebview2Setup.exe'
        Invoke-WebRequest 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $setup -UseBasicParsing
        if (-not (Test-Signer $setup 'Microsoft Corporation')) { throw 'The WebView2 Runtime download is not signed by Microsoft.' }
        Start-Process $setup -ArgumentList '/silent', '/install' -Wait
    }
}
