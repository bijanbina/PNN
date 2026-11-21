<#
.SYNOPSIS
Creates a Qt 6 bundle for offline setup on Windows x64.

.EXAMPLE
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Prepare-Qt6-Online.ps1

.NOTES
Keep the companion Setup-Qt6.ps1 next to this script. Run this script on a
connected PC, then transfer the entire destination folder to the same path
on the offline PC. Run Setup-Qt6.ps1 from the transferred folder.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string] $Destination = 'C:\Qt6'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Run this script from 64-bit PowerShell on x64 Windows.'
}

$companion = Join-Path $PSScriptRoot 'Setup-Qt6.ps1'
if (-not (Test-Path -LiteralPath $companion -PathType Leaf)) {
    throw 'Save Setup-Qt6.ps1 next to Prepare-Qt6-Online.ps1 and run this script again.'
}

$bundle = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
[void][IO.Directory]::CreateDirectory($bundle)
$offlineSetup = Join-Path $bundle 'Setup-Qt6.ps1'
if (-not [IO.File]::Exists($offlineSetup)) {
    [IO.File]::Copy($companion, $offlineSetup)
} elseif ((Get-FileHash -LiteralPath $companion).Hash -ne (Get-FileHash -LiteralPath $offlineSetup).Hash) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmssfff'
    $backup = Join-Path $bundle "Setup-Qt6.previous-$stamp.ps1.bak"
    [IO.File]::Copy($offlineSetup, $backup)
    [IO.File]::Copy($companion, $offlineSetup, $true)
    Write-Host "Saved the previous setup script as $backup."
}

Write-Host "Preparing the offline Qt 6 bundle in $bundle..."
& $offlineSetup -Mode Prepare
