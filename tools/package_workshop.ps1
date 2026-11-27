<#
  Makes the Steam Workshop upload folder from a finished build:
    dist\workshop\@Arma3Radio   <- point Arma 3 Tools > Publisher at this folder

  Run tools\build_mod.ps1 first (Arma closed). Signs the PBO with the SAME key the Workshop item has always
  used: signing\arma3radio.biprivatekey in this folder (made once with DSCreateKey; moved here from the
  old DiscordRadio folder 2026-11-25). Servers that trust
  arma3radio.bikey keep accepting updates only if they're signed with it. The private key is read in place
  and never copied anywhere, least of all into the upload.
#>
param(
    [string]$ArmaTools = "C:\Program Files (x86)\Steam\steamapps\common\Arma 3 Tools",
    [string]$KeyDir = ""
)
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
if (-not $KeyDir) { $KeyDir = Join-Path $root "signing" }
$src = Join-Path $root "dist\@Arma3Radio"
$out = Join-Path $root "dist\workshop\@Arma3Radio"
$key = Join-Path $KeyDir "arma3radio.biprivatekey"
$pub = Join-Path $KeyDir "arma3radio.bikey"

foreach ($f in "$src\addons\arma3radio.pbo", "$src\arma3radio_x64.dll", "$src\mod.cpp", $key, $pub) {
    if (-not (Test-Path $f)) { throw "Missing $f (build the mod first; the key pair lives in $KeyDir)" }
}
# Nothing from the old Discord build may ship.
if (Get-ChildItem $src -Recurse -File | Where-Object { $_.Name -match "discord|\.ini$" }) { throw "Old Discord files found in $src - rebuild" }

if (Test-Path $out) { Remove-Item -Recurse -Force $out -ErrorAction SilentlyContinue }
if (Test-Path $out) { throw "Could not replace $out (is Arma running with it loaded?)" }
New-Item -ItemType Directory -Force "$out\addons", "$out\keys" | Out-Null

Copy-Item "$src\addons\arma3radio.pbo" "$out\addons\"
& "$ArmaTools\DSSignFile\DSSignFile.exe" $key "$out\addons\arma3radio.pbo" | Out-Null
if (-not (Get-ChildItem "$out\addons" -Filter "*.bisign")) { throw "DSSignFile did not produce a .bisign" }
Copy-Item $pub "$out\keys\"
# -deep re-hashes the PBO contents (without it a changed file still passes). Exit code 0 = good.
$check = & "$ArmaTools\DSSignFile\DSCheckSignatures.exe" -deep "$out\addons" "$out\keys" 2>&1 | ForEach-Object { "$_" }
$code = $LASTEXITCODE
$check | Out-Host
if ($code -ne 0 -or ($check | Select-String -Pattern "does not match|Wrong signature|Missing signature|not signed" -Quiet)) { throw "Signature check failed" }
Write-Host "Signature check (deep): OK"

foreach ($f in "arma3radio_x64.dll", "mod.cpp", "logo_ca.paa", "LICENSE-opus.txt") {
    if (Test-Path "$src\$f") { Copy-Item "$src\$f" $out }
}
# Licences of the open-source audio libraries built into the DLL (all BSD, Xiph.org).
Copy-Item (Join-Path $root "third_party\rnnoise\COPYING") "$out\LICENSE-rnnoise.txt"
Copy-Item (Join-Path $root "third_party\speexdsp\COPYING") "$out\LICENSE-speexdsp.txt"
if (-not (Test-Path "$out\LICENSE-opus.txt")) { Copy-Item (Join-Path $root "third_party\opus\COPYING") "$out\LICENSE-opus.txt" }

if (Get-ChildItem $out -Recurse -Filter "*.biprivatekey") { throw "Private key ended up in the upload folder" }
Write-Host "Workshop folder ready: $out"
Get-ChildItem $out -Recurse -File | Select-Object @{n='File';e={$_.FullName.Substring($out.Length + 1)}}, Length | Format-Table -AutoSize | Out-Host
