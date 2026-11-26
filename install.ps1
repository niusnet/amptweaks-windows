# One-line install / update (PowerShell):
#   irm https://raw.githubusercontent.com/niusnet/amptweaks-windows/main/install.ps1 | iex
# Windows port of https://github.com/thesammykins/amptweaks (MIT). No admin rights needed.
$ErrorActionPreference = 'Stop'

& {
  $repo = if ($env:AMP_TWEAKS_REPO) { $env:AMP_TWEAKS_REPO } else { 'https://github.com/niusnet/amptweaks-windows.git' }
  $state = if ($env:AMP_TWEAKS_HOME) { $env:AMP_TWEAKS_HOME } else { Join-Path $env:LOCALAPPDATA 'amp-tweaks' }
  $app = Join-Path $state 'app'

  if ($env:OS -ne 'Windows_NT') { Write-Host 'amp-tweaks-windows is Windows-only (the Mac version: github.com/thesammykins/amptweaks)'; return }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host 'amp-tweaks needs git: winget install -e --id Git.Git, then open a new terminal and run this again'; return
  }

  function Find-Mitmdump {
    if (Get-Command mitmdump.exe -ErrorAction SilentlyContinue) { return $true }
    foreach ($p in @((Join-Path $env:ProgramFiles 'mitmproxy\bin\mitmdump.exe'), (Join-Path $env:LOCALAPPDATA 'Programs\mitmproxy\bin\mitmdump.exe'))) {
      if (Test-Path -LiteralPath $p) { return $true }
    }
    return $false
  }

  if (-not (Find-Mitmdump)) {
    Write-Host 'installing mitmproxy...'
    if (Get-Command winget -ErrorAction SilentlyContinue) {
      # The winget package is a machine-wide installer, so Windows may ask for admin approval once.
      winget install -e --id mitmproxy.mitmproxy --silent --accept-package-agreements --accept-source-agreements
    } elseif (Get-Command py -ErrorAction SilentlyContinue) {
      py -m pip install --user --upgrade mitmproxy
    } elseif (Get-Command python -ErrorAction SilentlyContinue) {
      python -m pip install --user --upgrade mitmproxy
    } else {
      Write-Host 'amp-tweaks needs mitmproxy: install winget (App Installer from the Microsoft Store) or Python 3.12+, then run this again'; return
    }
  }

  if (Test-Path -LiteralPath (Join-Path $app '.git')) {
    git -C $app pull --ff-only --quiet
  } else {
    New-Item -ItemType Directory -Force -Path $state | Out-Null
    git clone --quiet --depth 1 $repo $app
  }
  if ($LASTEXITCODE) { Write-Host 'amp-tweaks: git failed (see above)'; return }

  # A fresh process: picks up the PATH winget just changed, and any execution policy blocks this script only.
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  $env:Path = "$machine;$user"
  & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $app 'bin\amp-tweaks.ps1') enable
}
