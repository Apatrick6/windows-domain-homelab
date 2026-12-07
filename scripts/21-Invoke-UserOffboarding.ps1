<#
.SYNOPSIS
    Offboards a user: disable, strip group memberships, record the date, move to the Disabled OU.
.DESCRIPTION
    Supports -WhatIf and -Confirm. Group memberships are saved to a text file before removal
    so the change can be reversed. The account is disabled, not deleted.
.PARAMETER SamAccountName
    The account to offboard.
.EXAMPLE
    .\21-Invoke-UserOffboarding.ps1 -SamAccountName jokafor -WhatIf
#>
#Requires -Version 5.1
#Requires -Modules ActiveDirectory
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
    [string[]]$SamAccountName,

    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [string]$LogPath    = (Join-Path (Get-Location) 'logs')
)

begin {
    Import-Module ActiveDirectory
    $cfg = Import-PowerShellDataFile -Path $ConfigPath
    $disabledOU = "OU=Disabled,OU=$($cfg.OrgName),$((Get-ADDomain).DistinguishedName)"
    $null = New-Item -ItemType Directory -Path $LogPath -Force
}

process {
    foreach ($sam in $SamAccountName) {
        $user = Get-ADUser -Filter "SamAccountName -eq '$sam'" -Properties MemberOf, Description
        if (-not $user) { Write-Warning "User '$sam' not found."; continue }

        $groups = @($user.MemberOf)
        $record = Join-Path $LogPath ("{0}-groups-{1}.txt" -f $sam, (Get-Date -Format 'yyyyMMdd-HHmm'))

        if ($PSCmdlet.ShouldProcess($sam, 'Offboard (disable, remove groups, move to Disabled OU)')) {
            $groups | Set-Content -Path $record
            Disable-ADAccount -Identity $user
            foreach ($g in $groups) { Remove-ADGroupMember -Identity $g -Members $user -Confirm:$false }
            Set-ADUser -Identity $user -Description ("Disabled {0} by {1}. {2}" -f (Get-Date -Format 'yyyy-MM-dd'), $env:USERNAME, $user.Description)
            Move-ADObject -Identity $user.DistinguishedName -TargetPath $disabledOU
            Write-Host "Offboarded $sam. Group list saved to $record" -ForegroundColor Green
        }
    }
}
