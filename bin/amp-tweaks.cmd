@echo off
rem amp-tweaks for cmd.exe, and for PowerShell when its execution policy blocks amp-tweaks.ps1.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0amp-tweaks.ps1" %*
