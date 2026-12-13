# Copies the AuraFarming mod into StarRupture's UE4SS Mods folder.
param([string]$Game = "E:\SteamLibrary\steamapps\common\StarRupture")
$ErrorActionPreference = "Stop"
$src = Join-Path $PSScriptRoot "..\AuraFarming"
$mods = Join-Path $Game "StarRupture\Binaries\Win64\ue4ss\Mods"
if (-not (Test-Path $mods)) { throw "UE4SS Mods folder not found: $mods" }
$dst = Join-Path $mods "AuraFarming"
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item (Join-Path $src "*") $dst -Recurse -Force
Get-ChildItem $dst -Recurse -File | ForEach-Object { "deployed " + $_.FullName.Substring($mods.Length + 1) }
