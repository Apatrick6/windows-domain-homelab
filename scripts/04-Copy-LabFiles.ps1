<#
.SYNOPSIS
    Copies the repo's scripts, config, and data into a running VM using PowerShell Direct.
.DESCRIPTION
    PowerShell Direct talks to the VM over the Hyper-V bus, so no network is needed.
    The VM must be running Windows 10 / Server 2016 or newer, with a local or domain
    administrator account you can sign in with. Files land in C:\Lab inside the VM.
.EXAMPLE
    .\04-Copy-LabFiles.ps1 -VMName DC01 -Credential (Get-Credential)
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$VMName,
    [Parameter(Mandatory)][pscredential]$Credential
)

$repoRoot = Split-Path $PSScriptRoot -Parent
$session  = New-PSSession -VMName $VMName -Credential $Credential -ErrorAction Stop

try {
    if ($PSCmdlet.ShouldProcess($VMName, 'Copy scripts, config, and data to C:\Lab')) {
        Invoke-Command -Session $session -ScriptBlock {
            New-Item -ItemType Directory -Path 'C:\Lab' -Force | Out-Null
        }
        foreach ($folder in 'scripts', 'config', 'data') {
            Copy-Item -Path (Join-Path $repoRoot $folder) -Destination 'C:\Lab' -ToSession $session -Recurse -Force
        }
        Write-Host "Copied to C:\Lab on $VMName." -ForegroundColor Green
    }
}
finally {
    Remove-PSSession $session
}
