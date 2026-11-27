<#
.SYNOPSIS
  Builds Cortex Desk for Windows (Tauri 2) and prints the installer paths.

.DESCRIPTION
  Fresh Windows 11 machine with Node.js >= 24, Rust stable (x86_64-pc-windows-msvc),
  Visual Studio Build Tools (C++ workload), WebView2 and Git. Steps:
    1. prerequisite checks (Node, Rust MSVC host, MSVC C++ tools, WebView2,
       sibling checkout ..\cortex-app-core, public license key)
    2. npm ci (in app\)
    3. tests: cargo test --locked (app\src-tauri) and npm test (vitest)
    4. tauri build --bundles nsis,msi (Tauri downloads NSIS/WiX on first run)
    5. prints artifact paths, sizes and SHA-256

  Cortex Desk shows the versioned Desk framework (rules, templates) only. It stores no
  patient data. The Rust crate depends on the sibling repository cortex-app-core
  via relative path, so both repositories must be cloned side by side.

  Windows PowerShell 5.1 compatible. Native tools write progress to stderr; they
  are run with a local ErrorActionPreference of 'Continue' and judged by exit code.
  This file is ASCII-only on purpose (PowerShell 5.1 reads BOM-less files as ANSI).

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\app\windows\build-windows.ps1

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\app\windows\build-windows.ps1 -Bundles nsis
#>
[CmdletBinding()]
param(
  [ValidateSet('nsis,msi', 'nsis', 'msi')]
  [string]$Bundles = 'nsis,msi',
  [switch]$SkipNpmCi,
  [switch]$SkipTests
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$AppDir   = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$RepoRoot = (Resolve-Path (Join-Path $AppDir '..')).Path
$TauriDir = Join-Path $AppDir 'src-tauri'

function Write-Step([string]$Text) { Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Fail([string]$Text) { Write-Host ''; Write-Host "FEHLER: $Text" -ForegroundColor Red; exit 1 }

# Runs a native program. stderr is shown but never turns into a terminating error;
# success is decided by the exit code only.
function Invoke-Native {
  param([Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory = $AppDir)
  Write-Host ("> " + $FilePath + " " + ($ArgumentList -join ' ')) -ForegroundColor DarkGray
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  Push-Location $WorkingDirectory
  try {
    & $FilePath @ArgumentList 2>&1 | ForEach-Object {
      if ($_ -is [System.Management.Automation.ErrorRecord]) { Write-Host $_.Exception.Message }
      else { Write-Host $_ }
    }
    $code = $LASTEXITCODE
  } finally {
    Pop-Location
    $ErrorActionPreference = $previous
  }
  if ($code -ne 0) { Fail "$FilePath beendet mit Exit-Code $code" }
}

# Runs a native program and returns its combined output as one string (no throw).
function Get-NativeOutput {
  param([string]$FilePath, [string[]]$ArgumentList = @(), [string]$WorkingDirectory = $AppDir)
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  Push-Location $WorkingDirectory
  try {
    $lines = & $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" }
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = ($lines -join "`n") }
  } catch {
    return [pscustomobject]@{ Code = -1; Text = $_.Exception.Message }
  } finally {
    Pop-Location
    $ErrorActionPreference = $previous
  }
}

function Require-Command([string]$Name, [string]$Hint) {
  $cmd = Get-Command $Name -ErrorAction SilentlyContinue
  if ($null -eq $cmd) { Fail "$Name nicht gefunden. $Hint" }
  return $cmd.Source
}

# ---------------------------------------------------------------------------
Write-Step 'Voraussetzungen pruefen'

# Never let tenant paths of an operator shell leak into tests or build.
foreach ($key in @('CORTEX_TENANT_DIR', 'TENANT_DB', 'DATABASE_URL', 'TAURI_CONFIG')) {
  Remove-Item -Path ("Env:" + $key) -ErrorAction SilentlyContinue
}

# npm.cmd instead of npm.ps1: works regardless of the script execution policy.
$node = Require-Command 'node.exe' 'Node.js >= 24 installieren: winget install OpenJS.NodeJS.LTS'
$npm  = Require-Command 'npm.cmd'  'npm gehoert zu Node.js; Node.js neu installieren.'
$nodeVersion = (Get-NativeOutput $node @('--version')).Text.Trim().TrimStart('v')
try { $nodeParsed = [version]$nodeVersion } catch { Fail "Node-Version nicht lesbar: '$nodeVersion'" }
if ($nodeParsed.Major -lt 24) { Fail "Node.js $nodeVersion gefunden, benoetigt wird >= 24." }
Write-Host "Node.js   $nodeVersion"

$cargo = Require-Command 'cargo.exe' 'Rust installieren: winget install Rustlang.Rustup; danach: rustup default stable-x86_64-pc-windows-msvc'
$rustc = Require-Command 'rustc.exe' 'Rust installieren: winget install Rustlang.Rustup'
$rustInfo = (Get-NativeOutput $rustc @('-vV')).Text
$hostLine = ($rustInfo -split "`n" | Where-Object { $_ -like 'host:*' } | Select-Object -First 1)
if ($null -eq $hostLine -or $hostLine -notmatch 'pc-windows-msvc') {
  Fail "Rust-Host ist '$hostLine'. Benoetigt: stable-x86_64-pc-windows-msvc (rustup default stable-x86_64-pc-windows-msvc)."
}
$releaseLine = ($rustInfo -split "`n" | Where-Object { $_ -like 'release:*' } | Select-Object -First 1)
Write-Host "Rust      $releaseLine, $hostLine"

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $vswhere)) {
  Fail 'Visual Studio Build Tools fehlen. Installieren: winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"'
}
$vsPath = (Get-NativeOutput $vswhere @('-latest', '-products', '*', '-requires',
  'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath')).Text.Trim()
if ([string]::IsNullOrWhiteSpace($vsPath)) {
  Fail 'Visual Studio ist installiert, aber ohne C++-Werkzeuge (Workload "Desktopentwicklung mit C++" / VCTools) nachinstallieren.'
}
Write-Host "MSVC      $vsPath"

$webView2Keys = @(
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKCU:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}')
$webView2 = $null
foreach ($k in $webView2Keys) {
  $p = Get-ItemProperty -Path $k -Name pv -ErrorAction SilentlyContinue
  if ($null -ne $p -and $p.pv -and $p.pv -ne '0.0.0.0') { $webView2 = $p.pv; break }
}
if ($null -eq $webView2) { Write-Host 'WebView2  nicht gefunden (Installer laedt ihn bei Bedarf nach)' -ForegroundColor Yellow }
else { Write-Host "WebView2  $webView2" }

# Sibling repository required by the relative Cargo path dependencies.
$coreDir = Join-Path (Split-Path $RepoRoot -Parent) 'cortex-app-core'
if (-not (Test-Path (Join-Path $coreDir 'crates\cortex-app-core\Cargo.toml'))) {
  Fail "cortex-app-core fehlt neben dem Repository ($coreDir). Klonen: git clone https://github.com/Sanexio/cortex-app-core.git `"$coreDir`""
}
$git = Get-Command 'git.exe' -ErrorAction SilentlyContinue
if ($null -ne $git) {
  $coreHead = (Get-NativeOutput $git.Source @('-C', $coreDir, 'log', '-1', '--format=%h %s')).Text.Trim()
  Write-Host "Core      $coreHead"
}

# Release builds embed the public license key (build.rs refuses otherwise).
$keyFile = Join-Path $AppDir 'schluessel\lizenz-oeffentlich.txt'
if (-not $env:CORTEX_LIZENZ_OEFFENTLICH_DATEI -and -not (Test-Path $keyFile)) {
  Fail "Oeffentlicher Lizenzschluessel fehlt: $keyFile"
}

# ---------------------------------------------------------------------------
if (-not $SkipNpmCi) {
  Write-Step 'npm ci'
  Invoke-Native $npm @('ci', '--no-audit', '--no-fund')
}

if (-not $SkipTests) {
  Write-Step 'Tests: Rust (cargo test --locked)'
  Invoke-Native $cargo @('test', '--locked') $TauriDir
  Write-Step 'Tests: Oberflaeche (npm test)'
  Invoke-Native $npm @('test')
}

# ---------------------------------------------------------------------------
Write-Step "Tauri-Build ($Bundles)"
# Local CLI from package-lock (npm ci); tauri.windows.conf.json is merged automatically.
$tauriCmd = Join-Path $AppDir 'node_modules\.bin\tauri.cmd'
if (-not (Test-Path $tauriCmd)) { Fail "Tauri-CLI fehlt ($tauriCmd). Ohne -SkipNpmCi erneut starten." }
Invoke-Native $tauriCmd @('build', '--ci', '--bundles', $Bundles)

# ---------------------------------------------------------------------------
Write-Step 'Artefakte'
$bundleDir = Join-Path $TauriDir 'target\release\bundle'
$artifacts = @()
foreach ($pattern in @('nsis\*.exe', 'msi\*.msi')) {
  $artifacts += @(Get-ChildItem -Path (Join-Path $bundleDir $pattern) -ErrorAction SilentlyContinue)
}
$exe = Join-Path $TauriDir 'target\release\cortex-desk-app.exe'
if (Test-Path $exe) { $artifacts += @(Get-Item $exe) }
if ($artifacts.Count -eq 0) { Fail "Keine Artefakte unter $bundleDir gefunden." }
foreach ($a in $artifacts) {
  $hash = (Get-FileHash -Algorithm SHA256 -Path $a.FullName).Hash.ToLowerInvariant()
  $mb = [math]::Round($a.Length / 1MB, 2)
  Write-Host ("{0}`n    {1} MB  sha256 {2}" -f $a.FullName, $mb, $hash)
}
exit 0
