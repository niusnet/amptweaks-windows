# One-line uninstall (PowerShell):
#   irm https://raw.githubusercontent.com/niusnet/amptweaks-windows/main/uninstall.ps1 | iex
# Restores your previous proxy script, removes the CA from your trusted roots, the scheduled task, logs and the app.
# Keeps your own tweaks in %APPDATA%\amp-tweaks. Leaves mitmproxy installed (winget uninstall mitmproxy.mitmproxy).
$ErrorActionPreference = 'Stop'

& {
  $state = if ($env:AMP_TWEAKS_HOME) { $env:AMP_TWEAKS_HOME } else { Join-Path $env:LOCALAPPDATA 'amp-tweaks' }
  $cli = Join-Path $state 'app\bin\amp-tweaks.ps1'
  if (-not (Test-Path -LiteralPath $cli)) { Write-Host "amp-tweaks isn't installed"; return }
  # Copied out first: uninstall deletes the folder the CLI lives in.
  $tmp = Join-Path $env:TEMP 'amp-tweaks-uninstall'
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Copy-Item -LiteralPath (Join-Path $state 'app') -Destination $tmp -Recurse
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  # The copy must still find the installed state and match the running proxy, which was started from the original path.
  $env:AMP_TWEAKS_HOME = $state
  $env:AMP_TWEAKS_ROOT = Join-Path $state 'app'
  & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tmp 'bin\amp-tweaks.ps1') uninstall
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
