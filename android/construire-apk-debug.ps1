# Construit l'APK de debug de SIGTB Terrain et passe les tests JVM (lot T6).
#
# L'APK est signe avec la cle de debug generee par le plugin Android dans
# %USERPROFILE%\.android\debug.keystore (hors depot). Il sert aux essais sur
# tablette de test ; il ne remplace pas la version release signee par la cle
# du proprietaire (docs/SIGTB_GPS_ANDROID_SPEC.md, section signature).
#
# Mise a jour integree (D-221) : une APK ne s'installe par-dessus que si elle
# porte la MEME cle de signature que l'application installee. Toutes les APK
# de debug d'une meme serie doivent donc etre construites sur le MEME poste
# (meme debug.keystore). Le passage a la cle de diffusion du proprietaire
# imposera UNE desinstallation, une seule fois (saisies en attente envoyees
# avant) ; ensuite toutes les mises a jour passent par-dessus.
#
# Usage (PowerShell, depuis le dossier android) :
#   .\construire-apk-debug.ps1
#   .\construire-apk-debug.ps1 -AnonKey '<cle anon publique>' -Url 'https://sigtb.infranetgn.com'
#
# Rien n'est commite : local.properties, l'APK et les cles sont ignores par
# android/.gitignore. Le script n'installe rien sur un appareil.
param(
  [string]$Sdk = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:USERPROFILE\android-sdk" }),
  [string]$Temp = 'C:\sdktmp',
  [string]$AnonKey = '',
  [string]$Url = ''
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

if (-not (Test-Path $Sdk)) { throw "SDK Android introuvable : $Sdk (parametre -Sdk ou variable ANDROID_HOME)" }
if (-not (Test-Path 'local.properties')) {
  $chemin = ($Sdk -replace '\\', '/') -replace ':', '\:'
  Set-Content -Path 'local.properties' -Value "sdk.dir=$chemin" -Encoding ascii
  Write-Host "local.properties cree (non commite) : sdk.dir=$chemin"
}

# Repertoire temporaire court : evite les erreurs de chemin et de socket Unix de Gradle sous Windows.
New-Item -ItemType Directory -Force -Path $Temp | Out-Null
$env:TMP = $Temp
$env:TEMP = $Temp
$env:GRADLE_OPTS = "-Djava.io.tmpdir=$($Temp -replace '\\','/') -Djdk.net.unixdomain.tmpdir=$($Temp -replace '\\','/')"

$proprietes = @()
if ($AnonKey) { $proprietes += "-PSIGTB_ANON_KEY=$AnonKey" }
if ($Url) { $proprietes += "-PSIGTB_URL=$Url" }

& .\gradlew.bat --no-daemon @proprietes testDebugUnitTest assembleDebug
if ($LASTEXITCODE -ne 0) { throw "Echec Gradle (code $LASTEXITCODE)" }

$apk = Resolve-Path 'app\build\outputs\apk\debug\app-debug.apk'
$outils = Get-ChildItem (Join-Path $Sdk 'build-tools') -Directory | Sort-Object Name | Select-Object -Last 1
& (Join-Path $outils.FullName 'apksigner.bat') verify --print-certs $apk | Select-Object -First 1
if ($LASTEXITCODE -ne 0) { throw 'Signature de l''APK invalide' }

$taille = (Get-Item $apk).Length
$empreinte = (Get-FileHash $apk -Algorithm SHA256).Hash.ToLower()
Write-Host "APK : $apk"
Write-Host ("Taille : {0:N0} octets ({1:N1} Mo)" -f $taille, ($taille / 1MB))
Write-Host "SHA-256 : $empreinte"

# Fiche de version (D-207, lue par la mise a jour integree D-221) ecrite A COTE de l'APK, dans
# app/build (ignore par git). Elle n'est deposee nulle part : la diffusion sur le serveur
# (/opt/sigtb/telechargements, sigtb-terrain.apk + sigtb-terrain.json) reste une decision a part.
$gradle = Get-Content 'app\build.gradle.kts' -Raw
$versionName = [regex]::Match($gradle, 'versionName = "([^"]+)"').Groups[1].Value
$versionCode = [int][regex]::Match($gradle, 'versionCode = (\d+)').Groups[1].Value
$fiche = [ordered]@{
  version = $versionName
  version_code = $versionCode
  taille_octets = $taille
  sha256 = $empreinte
  publie_le = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  signature = 'debug'
  android_minimum = '10'
}
$cheminFiche = Join-Path (Split-Path $apk) 'sigtb-terrain.json'
$fiche | ConvertTo-Json | Set-Content -Path $cheminFiche -Encoding utf8
Write-Host "Fiche de version (non deposee) : $cheminFiche"
if (-not $AnonKey) { Write-Host 'Attention : sans -AnonKey, l''application ne peut pas joindre le serveur (essais d''interface seulement).' }
