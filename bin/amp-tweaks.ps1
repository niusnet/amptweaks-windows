<#
.SYNOPSIS
  amp-tweaks - load your own CSS/JS into the Amp Windows app (and ampcode.com) through a local, scoped proxy.

.DESCRIPTION
  Windows port of https://github.com/thesammykins/amptweaks (MIT, by thesammykins).
  Works in Windows PowerShell 5.1 and PowerShell 7. Run `amp-tweaks help` for the commands.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)] [string] $Command = 'help',
  [Parameter(Position = 1, ValueFromRemainingArguments = $true)] [string[]] $Rest = @()
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# AMP_TWEAKS_ROOT: the install this CLI manages, when it runs from a copy (uninstall.ps1 does that).
$ROOT = if ($env:AMP_TWEAKS_ROOT) { $env:AMP_TWEAKS_ROOT } else { Split-Path -Parent $PSScriptRoot }
$PORT = if ($env:AMP_TWEAKS_PORT) { [int]$env:AMP_TWEAKS_PORT } else { 8787 }
$PAC_PORT = if ($env:AMP_TWEAKS_PAC_PORT) { [int]$env:AMP_TWEAKS_PAC_PORT } else { 8788 }
$PAC_URL = "http://127.0.0.1:$PAC_PORT/proxy.pac"
$TASK = 'amp-tweaks proxy'
# State (CA, previous proxy settings, logs and, for one-line installs, this checkout) is per machine: %LOCALAPPDATA%.
# Your tweaks and settings roam with your profile: %APPDATA%\amp-tweaks (the ~/.amp-tweaks of the Mac version).
$STATE = if ($env:AMP_TWEAKS_HOME) { $env:AMP_TWEAKS_HOME } else { Join-Path $env:LOCALAPPDATA 'amp-tweaks' }
$TWEAKS_DIR = if ($env:AMP_TWEAKS_DIR) { $env:AMP_TWEAKS_DIR } else { Join-Path $env:APPDATA 'amp-tweaks' }
$CA_DIR = Join-Path $STATE 'ca'
$LOG_DIR = Join-Path $STATE 'logs'
$LOG = Join-Path $LOG_DIR 'amp-tweaks.log'
$ERR_LOG = Join-Path $LOG_DIR 'amp-tweaks.err.log'
$REPORTS = Join-Path $STATE 'reports'
$PREVIOUS = Join-Path $STATE 'previous-proxy.json'
$INET = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'

function Say([string] $Text) { Write-Host $Text }
function Die([string] $Text) { Write-Host "amp-tweaks: $Text" -ForegroundColor Red; exit 1 }

# Windows command-line quoting (CommandLineToArgvW rules), so paths with spaces reach mitmdump intact.
function Quote-Arg([string] $a) {
  if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
  $s = $a -replace '(\\*)"', '$1$1\"'
  $s = $s -replace '(\\+)$', '$1$1'
  return '"' + $s + '"'
}

function Find-Mitmdump {
  $c = Get-Command mitmdump.exe -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  $candidates = @(
    (Join-Path $env:ProgramFiles 'mitmproxy\bin\mitmdump.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\mitmproxy\bin\mitmdump.exe'),
    (Join-Path $env:USERPROFILE '.local\bin\mitmdump.exe')
  )
  # pip install --user puts scripts in %APPDATA%\Python\PythonXY\Scripts; pip into a python.org install in its Scripts.
  foreach ($base in @((Join-Path $env:APPDATA 'Python'), (Join-Path $env:LOCALAPPDATA 'Programs\Python'))) {
    if (Test-Path $base) { Get-ChildItem $base -Directory | ForEach-Object { $candidates += (Join-Path $_.FullName 'Scripts\mitmdump.exe') } }
  }
  foreach ($p in $candidates) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
  return $null
}

function Need {
  $m = Find-Mitmdump
  if (-not $m) { Die 'missing: mitmproxy (winget install -e --id mitmproxy.mitmproxy, or: py -m pip install --user mitmproxy)' }
  if (-not (Get-Process -Name 'Amp' -ErrorAction SilentlyContinue) -and -not (Test-Path (Join-Path $env:LOCALAPPDATA 'Programs\Amp'))) {
    Say 'note: the Amp app is not running and was not found in %LOCALAPPDATA%\Programs\Amp; tweaks still apply to ampcode.com in your browser'
  }
  if (-not (Get-Command amp -ErrorAction SilentlyContinue)) {
    Say "note: amp CLI not found (https://ampcode.com/install); the focus sidebar uses it for thread lists and archive"
  }
  return $m
}

# A CA constrained to ampcode.com: it cannot sign certificates for any other site. Made by ca/make_ca.py inside mitmdump.
function Make-CA([string] $Mitmdump) {
  if (Test-Path -LiteralPath (Join-Path $CA_DIR 'mitmproxy-ca.pem')) { return }
  Say "creating a local CA (constrained to ampcode.com) in $CA_DIR"
  New-Item -ItemType Directory -Force -Path $CA_DIR | Out-Null
  $env:AMP_TWEAKS_CA_DIR = $CA_DIR
  & $Mitmdump --set server=false --set termlog_verbosity=warn -s (Join-Path $ROOT 'ca\make_ca.py')
  if (-not (Test-Path -LiteralPath (Join-Path $CA_DIR 'mitmproxy-ca.pem'))) { Die "couldn't create the CA (see the output above)" }
  # Only you can read the CA's private key.
  & icacls.exe $CA_DIR /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" | Out-Null
}

function Get-CACert {
  $f = Join-Path $CA_DIR 'cert.pem'
  if (-not (Test-Path -LiteralPath $f)) { return $null }
  $b64 = ((Get-Content -LiteralPath $f) | Where-Object { $_ -notmatch '^-----' }) -join ''
  return New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 (, [Convert]::FromBase64String($b64))
}

function Open-RootStore([string] $Mode) {
  $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'CurrentUser')
  $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::$Mode)
  return $store
}

function CA-Trusted {
  $cert = Get-CACert
  if (-not $cert) { return $false }
  $store = Open-RootStore 'ReadOnly'
  try { return [bool]($store.Certificates | Where-Object { $_.Thumbprint -eq $cert.Thumbprint }) } finally { $store.Close() }
}

# Adding to CurrentUser\Root needs no admin rights, but Windows shows a security warning you have to accept.
function Trust-CA {
  $store = Open-RootStore 'ReadWrite'
  try { $store.Add((Get-CACert)) } finally { $store.Close() }
}

function Untrust-CA {
  $cert = Get-CACert
  if (-not $cert) { return $false }
  $store = Open-RootStore 'ReadWrite'
  try {
    $found = @($store.Certificates | Where-Object { $_.Thumbprint -eq $cert.Thumbprint })
    foreach ($c in $found) { $store.Remove($c) }
    return ($found.Count -gt 0)
  } finally { $store.Close() }
}

# Tells WinINET (and so WebView2/Chromium apps like Amp) that the proxy settings changed, so they re-read them.
function Notify-ProxyChanged {
  if (-not ('AmpTweaks.WinInet' -as [type])) {
    Add-Type -Namespace AmpTweaks -Name WinInet -MemberDefinition @'
[DllImport("wininet.dll", SetLastError = true)]
public static extern bool InternetSetOption(System.IntPtr hInternet, int dwOption, System.IntPtr lpBuffer, int dwBufferLength);
'@
  }
  [void][AmpTweaks.WinInet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)  # INTERNET_OPTION_SETTINGS_CHANGED
  [void][AmpTweaks.WinInet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)  # INTERNET_OPTION_REFRESH
}

function Current-PAC {
  $v = Get-ItemProperty -Path $INET -Name AutoConfigURL -ErrorAction SilentlyContinue
  if ($v) { return [string]$v.AutoConfigURL }
  return $null
}

function Ours([string] $Url) { return ($Url -and $Url.StartsWith($PAC_URL, [StringComparison]::OrdinalIgnoreCase)) }

function Set-PAC([string] $Url) {
  Set-ItemProperty -Path $INET -Name AutoConfigURL -Value $Url
  Notify-ProxyChanged
}

# Asks Windows' own proxy resolution (which honours the PAC, like Amp does) where ampcode.com goes.
# 0: through the proxy. 1: straight to ampcode.com. 2: no answer (offline, or ampcode.com down).
function Routed {
  try {
    $r = Invoke-WebRequest -Uri 'https://ampcode.com/__amp-tweaks/manifest.json' -UseBasicParsing -TimeoutSec 15 -Headers @{ 'Cache-Control' = 'no-cache' }
    if ([string]$r.Content -like '*"modules"*') { return 0 }
    return 1
  } catch {
    if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { return 1 }
    return 2
  }
}

# WinINET caches a failed fetch of the PAC and then goes direct with the setting still on. Pointing it at a new URL
# for the same script (a different query string; the proxy ignores it) makes it fetch the script again.
function Refetch-PAC {
  if (-not (Ours (Current-PAC))) { return }
  Set-PAC ("{0}?t={1}" -f $PAC_URL, [DateTime]::UtcNow.Ticks)
}

function Proxy-Listening {
  $c = New-Object System.Net.Sockets.TcpClient
  try { return $c.ConnectAsync('127.0.0.1', $PORT).Wait(1000) -and $c.Connected } catch { return $false } finally { $c.Close() }
}

# mitmdump processes started by this install (matched on our addon's path), so disable can stop them.
function Proxy-Processes {
  $addon = Join-Path $ROOT 'addon.py'
  @(Get-CimInstance Win32_Process -Filter "Name = 'mitmdump.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine.Contains($addon) })
}

function Stop-Proxy {
  $t = Get-ScheduledTask -TaskName $TASK -ErrorAction SilentlyContinue
  if ($t) { Stop-ScheduledTask -TaskName $TASK -ErrorAction SilentlyContinue }
  # Stopping the task ends its PowerShell, not always mitmdump under it.
  foreach ($p in Proxy-Processes) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Disabled-List {
  $f = Join-Path $TWEAKS_DIR 'disabled'
  if (-not (Test-Path -LiteralPath $f)) { return @() }
  return @(Get-Content -LiteralPath $f -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
}

function Write-Disabled([string[]] $Names) {
  New-Item -ItemType Directory -Force -Path $TWEAKS_DIR | Out-Null
  # UTF-8 without a BOM, the same file the proxy edits from the Tweaks menu.
  $text = ($Names | ForEach-Object { "$_`n" }) -join ''
  [IO.File]::WriteAllText((Join-Path $TWEAKS_DIR 'disabled'), $text, (New-Object Text.UTF8Encoding($false)))
}

function Cli-Dir { return (Join-Path $ROOT 'bin') }

function Add-ToUserPath {
  $dir = Cli-Dir
  $cur = [Environment]::GetEnvironmentVariable('Path', 'User')
  $parts = @(if ($cur) { $cur -split ';' | Where-Object { $_ } } else { @() })
  if ($parts -contains $dir) { return }
  [Environment]::SetEnvironmentVariable('Path', (($parts + $dir) -join ';'), 'User')
  Say "added $dir to your PATH (new terminals get the amp-tweaks command)"
}

function Remove-FromUserPath {
  $dir = Cli-Dir
  $cur = [Environment]::GetEnvironmentVariable('Path', 'User')
  if (-not $cur) { return }
  $parts = @($cur -split ';' | Where-Object { $_ -and $_ -ne $dir })
  [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), 'User')
}

function Powershell-Exe {
  $p = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  if (Test-Path -LiteralPath $p) { return $p }
  return (Get-Process -Id $PID).Path
}

switch ($Command) {
  'run' {
    if (-not (Test-Path -LiteralPath (Join-Path $CA_DIR 'mitmproxy-ca.pem'))) { Die 'no CA yet; run: amp-tweaks enable' }
    $mitmdump = Find-Mitmdump
    if (-not $mitmdump) { Die 'mitmproxy not found' }
    New-Item -ItemType Directory -Force -Path $LOG_DIR | Out-Null
    $env:AMP_TWEAKS_PORT = "$PORT"
    $env:AMP_TWEAKS_PAC_PORT = "$PAC_PORT"
    $env:AMP_TWEAKS_DIR = $TWEAKS_DIR
    $env:AMP_TWEAKS_HOME = $STATE
    $env:AMP_TWEAKS_REPORTS = $REPORTS
    # Python on Windows writes logs in the ANSI code page unless told otherwise.
    $env:PYTHONUTF8 = '1'
    $env:PYTHONIOENCODING = 'utf-8'
    $margs = @(
      '--set', "confdir=$CA_DIR",
      '--set', 'connection_strategy=lazy',
      '--set', 'termlog_verbosity=warn',
      '--set', 'flow_detail=0',
      '--allow-hosts', '^(ampcode\.com|127\.0\.0\.1)(:\d+)?$',
      '--mode', "regular@127.0.0.1:$PORT",
      '--mode', "reverse:http://127.0.0.1:9@127.0.0.1:$PAC_PORT",
      '-s', (Join-Path $ROOT 'addon.py')
    )
    $line = ($margs | ForEach-Object { Quote-Arg $_ }) -join ' '
    $watchdog = Join-Path $LOG_DIR 'watchdog.log'
    function Note([string] $Text) { Add-Content -LiteralPath $watchdog -Encoding UTF8 -Value ("[{0:yyyy-MM-dd HH:mm:ss}] amp-tweaks: {1}" -f (Get-Date), $Text) }
    if ((Test-Path -LiteralPath $watchdog) -and (Get-Item -LiteralPath $watchdog).Length -gt 1MB) { Clear-Content -LiteralPath $watchdog }
    # This loop is what keeps the proxy up (Task Scheduler's restart-on-failure doesn't fire on a non-zero exit code):
    # mitmdump is restarted when it exits, and every 5 minutes we check Windows still routes ampcode.com through us and
    # make it re-fetch the PAC if not. Each mitmdump start begins a fresh log.
    while ($true) {
      # A previous run (the task restarted, or `run` by hand) may still hold the port.
      foreach ($p in Proxy-Processes) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
      $proc = Start-Process -FilePath $mitmdump -ArgumentList $line -NoNewWindow -PassThru `
        -RedirectStandardOutput $LOG -RedirectStandardError $ERR_LOG
      $null = $proc.Handle  # keeps ExitCode readable after exit
      $first = $true
      while (-not $proc.HasExited) {
        [void]$proc.WaitForExit($(if ($first) { 30000 } else { 300000 }))
        $first = $false
        if ($proc.HasExited) { break }
        if ((Routed) -eq 1) {
          Note 'Windows was sending ampcode.com direct; re-fetched the PAC (quit and reopen Amp to pick it up)'
          Refetch-PAC
        }
      }
      Note "mitmdump exited ($($proc.ExitCode)); restarting in 10 seconds (see $ERR_LOG)"
      Start-Sleep -Seconds 10
    }
  }

  'enable' {
    $mitmdump = Need
    Make-CA $mitmdump
    New-Item -ItemType Directory -Force -Path $TWEAKS_DIR, $LOG_DIR | Out-Null

    # A scheduled task at logon, for this user only (no admin rights needed), restarted if the proxy exits.
    $psArgs = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File {0} run' -f (Quote-Arg (Join-Path $ROOT 'bin\amp-tweaks.ps1'))
    $action = New-ScheduledTaskAction -Execute (Powershell-Exe) -Argument $psArgs -WorkingDirectory $ROOT
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
      -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Stop-Proxy
    Register-ScheduledTask -TaskName $TASK -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
      -Description 'amp-tweaks: local proxy that loads your tweaks into Amp (ampcode.com only)' -Force | Out-Null
    Start-ScheduledTask -TaskName $TASK
    for ($i = 0; $i -lt 40 -and -not (Proxy-Listening); $i++) { Start-Sleep -Milliseconds 250 }
    if (Proxy-Listening) { Say "proxy running (log: $LOG)" } else { Say "proxy is starting (if it doesn't: amp-tweaks logs, and $ERR_LOG)" }

    if (-not (CA-Trusted)) {
      Say 'trusting the local CA for your user (Windows will ask you to confirm: choose Yes)...'
      try { Trust-CA } catch { Die "couldn't trust the CA: $($_.Exception.Message)" }
      if (-not (CA-Trusted)) { Die 'the CA was not trusted; run amp-tweaks enable again and choose Yes' }
    }

    # Remember the previous auto-config script once, so disable can put it back. Never record our own as "previous"
    # (re-running enable, or upgrading).
    if (-not (Test-Path -LiteralPath $PREVIOUS)) {
      $cur = Current-PAC
      $prev = if ($cur -and -not (Ours $cur)) { @{ AutoConfigURL = $cur } } else { @{ AutoConfigURL = $null } }
      $prev | ConvertTo-Json | Set-Content -LiteralPath $PREVIOUS -Encoding UTF8
    }
    Set-PAC $PAC_URL
    Say "routing only ampcode.com through 127.0.0.1:$PORT (everything else goes direct)"
    Add-ToUserPath
    Say 'done: quit and reopen Amp'
  }

  'disable' {
    $prev = $null
    if (Test-Path -LiteralPath $PREVIOUS) { $prev = Get-Content -LiteralPath $PREVIOUS -Raw | ConvertFrom-Json }
    if ($prev -and $prev.AutoConfigURL) {
      Set-PAC $prev.AutoConfigURL
      Say "restored previous proxy script ($($prev.AutoConfigURL))"
    } elseif (Ours (Current-PAC)) {
      Remove-ItemProperty -Path $INET -Name AutoConfigURL -ErrorAction SilentlyContinue
      Notify-ProxyChanged
      Say 'routing off'
    }
    Remove-Item -LiteralPath $PREVIOUS -Force -ErrorAction SilentlyContinue
    Stop-Proxy
    if (Get-ScheduledTask -TaskName $TASK -ErrorAction SilentlyContinue) {
      Unregister-ScheduledTask -TaskName $TASK -Confirm:$false
      Say 'proxy stopped'
    }
    if ($Rest -contains '--untrust') {
      if (Untrust-CA) { Say 'removed CA trust' }
    }
    Say 'disabled: quit and reopen Amp'
  }

  'status' {
    $t = Get-ScheduledTask -TaskName $TASK -ErrorAction SilentlyContinue
    if (-not $t) { Say 'proxy:    not installed' }
    elseif (Proxy-Listening) { Say 'proxy:    running' }
    else { Say "proxy:    not running (task: $($t.State))" }
    $pac = Current-PAC
    if (Ours $pac) {
      switch (Routed) {
        0 { Say 'routing:  on' }
        1 { Say "routing:  on, but Windows is ignoring it (run: amp-tweaks repair)" }
        default { Say "routing:  on (couldn't reach ampcode.com to check)" }
      }
    } elseif ($pac) { Say "routing:  off (another proxy script is set: $pac)" }
    else { Say 'routing:  off' }
    if (-not (Get-CACert)) { Say 'CA:       not created' }
    elseif (CA-Trusted) { Say 'CA:       trusted' }
    else { Say 'CA:       not trusted' }
    $amp = @(Get-Process -Name 'Amp' -ErrorAction SilentlyContinue | Sort-Object StartTime)
    $loaded = Join-Path $REPORTS 'loaded.json'
    if ($amp.Count) {
      $line = 'Amp:      running'
      try { $line += " ($($amp[0].MainModule.FileVersionInfo.ProductVersion))" } catch { }
      if ((Test-Path -LiteralPath $loaded) -and (Get-Item -LiteralPath $loaded).LastWriteTime -ge $amp[0].StartTime) {
        $line += ', tweaks loaded {0:HH:mm}' -f (Get-Item -LiteralPath $loaded).LastWriteTime
      } else { $line += ', without tweaks (quit and reopen Amp)' }
      Say $line
    }
    $sidebar = Join-Path $REPORTS 'focus-sidebar.json'
    if (Test-Path -LiteralPath $sidebar) {
      $at = '{0:d MMM HH:mm}' -f (Get-Item -LiteralPath $sidebar).LastWriteTime
      try { $r = Get-Content -LiteralPath $sidebar -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $r = $null }
      $missing = if ($r -and $r.PSObject.Properties['missing']) { @($r.missing) -join ', ' } else { '' }
      if ($missing) { Say "sidebar:  Amp's sidebar changed, can't find: $missing ($at)" } else { Say "sidebar:  ok ($at)" }
      if ($r -and $r.PSObject.Properties['ampFilters'] -and $r.ampFilters) {
        $filters = ($r.ampFilters.PSObject.Properties | ForEach-Object { "$($_.Name): $($_.Value)" }) -join ', '
        if ($filters) { Say "          Amp's own filters are hiding threads from it: $filters (clear them in Amp's filter menu)" }
      }
    }
    Say "tweaks:   $TWEAKS_DIR (+ bundled in $(Join-Path $ROOT 'tweaks'))"
    Say "log:      $LOG"
    Say "reports:  $REPORTS"
  }

  'repair' {
    if (-not (Ours (Current-PAC))) { Die 'routing is off; run: amp-tweaks enable' }
    Refetch-PAC
    Start-Sleep -Seconds 1
    if ((Routed) -eq 0) { Say 'Windows is routing ampcode.com through the proxy again: quit and reopen Amp' }
    else { Say 'still not routed; check: amp-tweaks status, amp-tweaks logs'; exit 1 }
  }

  'tweaks' {
    $sub = if ($Rest.Count -ge 1) { $Rest[0] } else { 'list' }
    $name = if ($Rest.Count -ge 2) { $Rest[1] } else { '' }
    $off = Disabled-List
    switch ($sub) {
      'list' {
        # A tweak is a folder (bundled in tweaks\, or yours in the tweaks dir); loose .js/.css files there also count.
        $rows = [ordered]@{}
        Get-ChildItem -LiteralPath (Join-Path $ROOT 'tweaks') -Directory -ErrorAction SilentlyContinue | Sort-Object Name |
          ForEach-Object { $rows[$_.Name] = 'bundled' }
        if (Test-Path -LiteralPath $TWEAKS_DIR) {
          Get-ChildItem -LiteralPath $TWEAKS_DIR -ErrorAction SilentlyContinue | Sort-Object Name |
            Where-Object { -not $_.Name.StartsWith('_') -and -not $_.Name.StartsWith('.') -and ($_.PSIsContainer -or $_.Extension -in '.js', '.css') } |
            ForEach-Object { $rows[$_.Name] = 'yours' }
        }
        foreach ($n in ($rows.Keys | Sort-Object)) {
          if ($n.StartsWith('_')) { continue }
          $stem = [IO.Path]::GetFileNameWithoutExtension($n)
          $onoff = if ($off -contains $n -or $off -contains $stem) { 'off' } else { 'on ' }
          Say "  $onoff  $n ($($rows[$n]))"
        }
      }
      'disable' {
        if (-not $name) { Die 'usage: amp-tweaks tweaks disable <name>' }
        if ($off -notcontains $name) { Write-Disabled (@($off) + $name) }
        Say "disabled $name"
      }
      'enable' {
        if (-not $name) { Die 'usage: amp-tweaks tweaks enable <name>' }
        Write-Disabled @($off | Where-Object { $_ -ne $name })
        Say "enabled $name"
      }
      default { Die 'usage: amp-tweaks tweaks [list|enable <name>|disable <name>]' }
    }
  }

  'uninstall' {
    & $PSCommandPath disable --untrust
    Remove-FromUserPath
    Say "kept your tweaks in $TWEAKS_DIR (delete it yourself if you don't want them)"
    # Last: the state dir holds the CA, logs, reports and, for one-line installs, this script's own checkout.
    Set-Location $env:USERPROFILE
    Remove-Item -LiteralPath $STATE -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $STATE) { Say "couldn't remove all of $STATE (a file is in use); delete it yourself" }
    else { Say "removed $STATE" }
  }

  'logs' {
    if (-not (Test-Path -LiteralPath $LOG)) { Die "no log yet ($LOG)" }
    Get-Content -LiteralPath $LOG -Tail 50 -Wait -Encoding UTF8
  }

  { $_ -in 'help', '-h', '--help', '/?' } {
    @'
usage: amp-tweaks <command>

  enable              start the proxy, trust its ampcode.com-only CA, route ampcode.com through it
  disable [--untrust] undo enable (restores the previous proxy script; --untrust also removes the CA)
  uninstall           disable, remove the CA, logs and app; keeps your %APPDATA%\amp-tweaks
  status              what's running, and whether Amp is actually getting the tweaks
  repair              make Windows re-read the proxy script when status says it's ignoring it
  tweaks              list tweaks (bundled and yours) and whether they're on
  tweaks disable N    turn a tweak off (e.g. focus-sidebar)
  tweaks enable N     turn it back on
  logs                follow the proxy log
  run                 run the proxy in the foreground (debugging; the scheduled task runs this)
'@ | Write-Host
  }

  default { Die "unknown command: $Command (try: amp-tweaks help)" }
}
