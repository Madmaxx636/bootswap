# Build the Windows setup wizard with Inno Setup.
# Usage: build-setup.ps1 -Version 0.1.0 -Exe target\release\bootswap.exe -OutDir dist
param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Exe,
    [Parameter(Mandatory)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')

$iscc = Get-ChildItem 'C:\Program Files*\Inno Setup*\ISCC.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $iscc) {
    choco install innosetup -y --no-progress | Out-Host
    $iscc = Get-ChildItem 'C:\Program Files*\Inno Setup*\ISCC.exe' | Select-Object -First 1
}
if (-not $iscc) { throw 'Inno Setup (ISCC.exe) not found' }

$stage = Join-Path ([IO.Path]::GetTempPath()) "bootswap-setup-$([guid]::NewGuid())"
New-Item -ItemType Directory -Force -Path $stage, $OutDir | Out-Null
Copy-Item $Exe (Join-Path $stage 'bootswap.exe')
Copy-Item (Join-Path $PSScriptRoot 'install.ps1'), (Join-Path $PSScriptRoot 'uninstall.ps1') $stage
Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'LICENSE') $stage

& $iscc.FullName "/DAppVersion=$Version" "/DSourceDir=$stage" "/DOutputDir=$((Resolve-Path $OutDir).Path)" (Join-Path $PSScriptRoot 'bootswap-setup.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC failed with exit code $LASTEXITCODE" }
Remove-Item -Recurse -Force $stage
