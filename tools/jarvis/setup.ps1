# Jarvis setup - run once, in PowerShell AS ADMINISTRATOR on the Hyper-V host.
# 1. Installs the Python package Jarvis needs.
# 2. Saves your lab admin credential, encrypted so only YOUR Windows account
#    on THIS PC can read it (Export-Clixml uses Windows DPAPI).

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host "Checking Python..." -ForegroundColor Cyan
python --version
if ($LASTEXITCODE -ne 0) { throw "Python not found. Install it from python.org and tick 'Add to PATH'." }

Write-Host "Installing packages..." -ForegroundColor Cyan
python -m pip install -r requirements.txt

$folder = Join-Path $env:USERPROFILE '.jarvis'
New-Item -ItemType Directory -Path $folder -Force | Out-Null

Write-Host "Enter the lab admin account Jarvis will use (e.g. LAB\Administrator)." -ForegroundColor Cyan
Write-Host "Better: create a separate read-only account later and use that." -ForegroundColor DarkGray
Get-Credential -Message "Lab credential for Jarvis" | Export-Clixml (Join-Path $folder 'labcred.xml')

Write-Host "Testing PowerShell Direct to DC01..." -ForegroundColor Cyan
$cred = Import-Clixml (Join-Path $folder 'labcred.xml')
Invoke-Command -VMName DC01 -Credential $cred -ScriptBlock { "Connected to $env:COMPUTERNAME" }

Write-Host ""
Write-Host "Done. Next:" -ForegroundColor Green
Write-Host '  $env:ANTHROPIC_API_KEY = "sk-ant-..."   # your key from console.anthropic.com'
Write-Host '  python jarvis.py'
