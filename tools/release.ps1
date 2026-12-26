<#
.SYNOPSIS
  Builds a signed arm64 release APK for Ember and generates latest.json.

.DESCRIPTION
  Reads `version: <semver>+<versionCode>` from pubspec.yaml, runs
  `flutter analyze` and `flutter test`, builds `app-arm64-v8a-release.apk`
  using android/key.properties (never printing secrets), computes the SHA-256
  checksum and exact byte size, writes `build/release/latest.json`, and prints
  exact publish steps. If `gh` CLI is installed and logged in, offers to
  create the GitHub release interactively.

.PARAMETER ReleasesRepo
  GitHub repository hosting releases and latest.json (default: patelkevin/Ember).

.PARAMETER ReleaseNotes
  Plain text or markdown release notes written into latest.json.

.PARAMETER MinVersionCode
  Optional minimum supported versionCode (default: 10000).

.PARAMETER SkipChecks
  Skip `flutter analyze` and `flutter test` (not recommended for production).
#>
param(
  [string]$ReleasesRepo = "patelkevin/Ember",
  [string]$ReleaseNotes = "",
  [int]$MinVersionCode = 10000,
  [switch]$SkipChecks
)

$ErrorActionPreference = "Stop"
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
Push-Location $RepoRoot

try {
  # 1. Verify signing config exists (never read or print its contents).
  $keyProps = Join-Path $RepoRoot "android\key.properties"
  if (-not (Test-Path $keyProps)) {
    throw "Missing android\key.properties. Configure release signing before running release.ps1."
  }

  # 2. Read versionName + versionCode from pubspec.yaml.
  $pubspec = Get-Content (Join-Path $RepoRoot "pubspec.yaml") -Raw
  if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+[^\s+]*)\+([0-9]+)\s*$') {
    throw "Could not parse version: <semver>+<versionCode> from pubspec.yaml."
  }
  $versionName = $Matches[1]
  $versionCode = [int]$Matches[2]
  $tag = "v$versionName"
  Write-Host "Preparing Ember release $tag (versionCode $versionCode)..." -ForegroundColor Cyan

  # 3. Quality checks.
  if (-not $SkipChecks) {
    Write-Host "`n[1/4] Running flutter analyze..." -ForegroundColor Yellow
    flutter analyze --no-fatal-infos
    if ($LASTEXITCODE -ne 0) { throw "flutter analyze failed." }

    Write-Host "`n[2/4] Running flutter test..." -ForegroundColor Yellow
    flutter test
    if ($LASTEXITCODE -ne 0) { throw "flutter test failed." }
  } else {
    Write-Host "`n[1-2/4] Skipping analyze/test (-SkipChecks)." -ForegroundColor DarkYellow
  }

  # 4. Build signed arm64 release APK.
  Write-Host "`n[3/4] Building signed arm64-v8a release APK..." -ForegroundColor Yellow
  flutter build apk --release --split-per-abi --target-platform android-arm64
  if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed." }

  $builtApk = Join-Path $RepoRoot "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
  if (-not (Test-Path $builtApk)) {
    throw "Expected APK not found at $builtApk"
  }

  # 5. Stage artifact & compute SHA-256 + size.
  Write-Host "`n[4/4] Generating checksum and latest.json..." -ForegroundColor Yellow
  $outDir = Join-Path $RepoRoot "build\release"
  if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }

  $apkName = "ember-$versionName-arm64-v8a.apk"
  $stagedApk = Join-Path $outDir $apkName
  Copy-Item $builtApk $stagedApk -Force

  $sizeBytes = (Get-Item $stagedApk).Length
  $sha256 = (Get-FileHash $stagedApk -Algorithm SHA256).Hash.ToLowerInvariant()
  $publishedAt = [DateTime]::UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ")
  $apkUrl = "https://github.com/$ReleasesRepo/releases/download/$tag/$apkName"

  # Read the actual versionCode baked into the split-per-abi APK (Flutter adds
  # an ABI offset, e.g. +2000 for arm64-v8a), falling back to pubspec value.
  $aapt2 = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools" -Filter "aapt2.exe" -Recurse -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
  if ($null -ne $aapt2) {
    $badging = & $aapt2.FullName dump badging $stagedApk | Select-String -Pattern "versionCode='(\d+)'" | Select-Object -First 1
    if ($null -ne $badging -and $badging.Line -match "versionCode='(\d+)'") {
      $versionCode = [int]$Matches[1]
    }
  }

  if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
    $ReleaseNotes = "Ember $tag release."
  }

  $manifest = [ordered]@{
    versionName    = $versionName
    versionCode    = $versionCode
    apkUrl         = $apkUrl
    sha256         = $sha256
    size           = $sizeBytes
    minVersionCode = $MinVersionCode
    releaseNotes   = $ReleaseNotes
    publishedAt    = $publishedAt
  }

  $manifestPath = Join-Path $outDir "latest.json"
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 4), $utf8NoBom)

  Write-Host "`nRelease artifacts ready:" -ForegroundColor Green
  Write-Host "  APK:         $stagedApk"
  Write-Host "  Size:        $sizeBytes bytes"
  Write-Host "  SHA-256:     $sha256"
  Write-Host "  Manifest:    $manifestPath"

  Write-Host "`nNext steps to publish:" -ForegroundColor Cyan
  Write-Host "  1. Create release $tag on https://github.com/$ReleasesRepo/releases/new"
  Write-Host "  2. Upload $stagedApk"
  Write-Host "  3. Commit and push $manifestPath to the root of $ReleasesRepo (main branch)."

  # Offer gh CLI release creation only if already installed & authenticated.
  $gh = Get-Command gh -ErrorAction SilentlyContinue
  if ($null -ne $gh) {
    gh auth status *> $null
    if ($LASTEXITCODE -eq 0) {
      $answer = Read-Host "`ngh CLI is logged in. Create GitHub release $tag on $ReleasesRepo now? (y/N)"
      if ($answer -match '^[Yy]$') {
        gh release create $tag $stagedApk --repo $ReleasesRepo --title "ember $tag" --notes $ReleaseNotes
        if ($LASTEXITCODE -ne 0) {
          Write-Warning "gh release create exited with code $LASTEXITCODE."
        } else {
          Write-Host "Release $tag created. Don't forget to push latest.json to $ReleasesRepo main." -ForegroundColor Green
        }
      }
    }
  }
} finally {
  Pop-Location
}
