# Builds the Nexus Mods upload: Release\AuraFarming-<version>.zip, laid out to be extracted
# into StarRupture\Binaries\Win64 (so the mod lands in ue4ss\Mods\AuraFarming). The version
# is read from AuraFarming\Scripts\main.lua. Your own settings.txt is never included.
param([string]$Out = (Join-Path $PSScriptRoot "..\Release"))
$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..")
$mod = Join-Path $root "AuraFarming"
$main = Get-Content (Join-Path $mod "Scripts\main.lua") -Raw
if ($main -notmatch 'local VERSION = "([\d.]+)"') { throw "no VERSION in main.lua" }
$version = $Matches[1]

$stage = Join-Path ([IO.Path]::GetTempPath()) ("AuraFarming-pkg-" + [guid]::NewGuid())
$dest = Join-Path $stage "ue4ss\Mods\AuraFarming"
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item (Join-Path $mod "enabled.txt") $dest
Copy-Item (Join-Path $mod "Scripts") $dest -Recurse
Get-ChildItem $dest -Recurse -Filter settings.txt | Remove-Item

New-Item -ItemType Directory -Force $Out | Out-Null
$zip = Join-Path (Resolve-Path $Out) "AuraFarming-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path (Join-Path $stage "ue4ss") -DestinationPath $zip
Remove-Item $stage -Recurse -Force
Write-Output "built $zip"
