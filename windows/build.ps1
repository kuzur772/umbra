param([switch]$SelfContained)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$scFlag = if ($SelfContained) { "true" } else { "false" }
$distDir = Join-Path $PSScriptRoot "dist"
$exeOut  = Join-Path $distDir "standalone"
$msixDir = Join-Path $distDir "msix-staging"

if (Test-Path $distDir) { Remove-Item $distDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $exeOut, $msixDir | Out-Null

Write-Host "1/4 Building UMBRA.exe..." -ForegroundColor Cyan
dotnet publish ".\UMBRA.csproj" -c Release -p:SelfContained=$scFlag -o $exeOut
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed." }

Copy-Item "$exeOut\*" $msixDir -Recurse -Force
Copy-Item ".\AppxManifest.xml" "$msixDir\AppxManifest.xml" -Force

Write-Host "2/4 Generating MSIX icon assets..." -ForegroundColor Cyan
$assetsDir = Join-Path $msixDir "Assets"
New-Item -ItemType Directory -Force -Path $assetsDir | Out-Null

Add-Type -AssemblyName System.Drawing
function New-UmbraLogo($path, $w, $h) {
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::FromArgb(5, 5, 6))
    $s = [int]([Math]::Min($w, $h) * 0.52)
    $x = ($w - $s) / 2
    $y = ($h - $s) / 2
    $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(220, 220, 225), [Math]::Max(2, [int]($s / 18)))
    $g.FillEllipse([System.Drawing.Brushes]::Black, $x, $y, $s, $s)
    $g.DrawEllipse($pen, $x, $y, $s, $s)
    $ew = [Math]::Max(3, [int]($s * 0.13))
    $eh = [Math]::Max(4, [int]($s * 0.17))
    $g.FillEllipse([System.Drawing.Brushes]::White, ($w / 2) - $ew * 1.6, ($h / 2) - ($eh / 2), $ew, $eh)
    $g.FillEllipse([System.Drawing.Brushes]::White, ($w / 2) + $ew * 0.6, ($h / 2) - ($eh / 2), $ew, $eh)
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $pen.Dispose(); $g.Dispose(); $bmp.Dispose()
}

New-UmbraLogo "$assetsDir\StoreLogo.png" 50 50
New-UmbraLogo "$assetsDir\Square44x44Logo.png" 44 44
New-UmbraLogo "$assetsDir\Square150x150Logo.png" 150 150
New-UmbraLogo "$assetsDir\Wide310x150Logo.png" 310 150

Write-Host "3/4 Locating makeappx.exe & signtool.exe..." -ForegroundColor Cyan
$toolsDir = Join-Path $PSScriptRoot ".sdk-tools"

function Find-MsixTools($searchRoots) {
    foreach ($root in $searchRoots) {
        if (-not (Test-Path $root)) { continue }
        $ma = Get-ChildItem -Path $root -Filter "makeappx.exe" -Recurse -ErrorAction SilentlyContinue |
              Where-Object { $_.FullName -match "\\x64\\" -or $_.DirectoryName -match "App Certification Kit" } |
              Sort-Object FullName -Descending | Select-Object -First 1
        if ($ma) {
            $st = Join-Path $ma.DirectoryName "signtool.exe"
            if (-not (Test-Path $st)) {
                $stObj = Get-ChildItem -Path $root -Filter "signtool.exe" -Recurse -ErrorAction SilentlyContinue |
                         Where-Object { $_.FullName -match "\\x64\\" } |
                         Sort-Object FullName -Descending | Select-Object -First 1
                if ($stObj) { $st = $stObj.FullName }
            }
            if ($st -and (Test-Path $st)) {
                return @{ MakeAppx = $ma.FullName; SignTool = $st }
            }
        }
    }
    return $null
}

$tools = Find-MsixTools @("C:\Program Files (x86)\Windows Kits\10", $toolsDir)

if (-not $tools) {
    Write-Host "   Downloading Microsoft.Windows.SDK.BuildTools via dotnet..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null
    $toolsProj = Join-Path $toolsDir "tools.csproj"
    $csprojXml = '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net8.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.Windows.SDK.BuildTools" Version="10.0.22621.3233" /></ItemGroup></Project>'
    Set-Content -Path $toolsProj -Value $csprojXml -Encoding UTF8

    dotnet restore "$toolsProj" --packages "$toolsDir" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to download Microsoft.Windows.SDK.BuildTools." }

    $tools = Find-MsixTools @($toolsDir)
    if (-not $tools) { throw "Could not locate makeappx.exe or signtool.exe even after restore." }
}

$makeappx = $tools.MakeAppx
$signtool = $tools.SignTool
$msixPath = Join-Path $distDir "UMBRA.msix"

Write-Host "4/4 Packing and signing UMBRA.msix..." -ForegroundColor Cyan
& $makeappx pack /d $msixDir /p $msixPath /o
if ($LASTEXITCODE -ne 0) { throw "makeappx failed." }

$pfxPath = Join-Path $distDir "UMBRA-DevCert.pfx"
$certPwd = "umbra-dev-cert"
$cert = New-SelfSignedCertificate -Type Custom -Subject "CN=Rahul" `
    -KeyUsage DigitalSignature -FriendlyName "UMBRA Dev Cert" `
    -CertStoreLocation "Cert:\CurrentUser\My" `
    -TextExtension @("2.5.29.37={text}1.3.6.1.5.5.7.3.3", "2.5.29.19={text}")
$secPwd = ConvertTo-SecureString -String $certPwd -Force -AsPlainText
Export-PfxCertificate -Cert $cert -FilePath $pfxPath -Password $secPwd | Out-Null

& $signtool sign /fd SHA256 /f $pfxPath /p $certPwd $msixPath
if ($LASTEXITCODE -ne 0) { throw "signtool failed." }

Write-Host "`nBuild Complete!" -ForegroundColor Green
Write-Host "EXE  : $exeOut\UMBRA.exe"
Write-Host "MSIX : $msixPath"
Write-Host "Cert : $pfxPath (password: $certPwd)"
