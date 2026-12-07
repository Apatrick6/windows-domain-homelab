<#
.SYNOPSIS
    Sets the domain password and lockout policy and creates two baseline GPOs.
.DESCRIPTION
    Run on DC01 after 13-Initialize-ADStructure.ps1.
      - Default domain password/lockout policy from config\lab.psd1
      - LAB-Workstation-Baseline: screen lock after 15 minutes, autorun disabled
      - LAB-Server-Baseline: command-line process auditing, PowerShell script block
        logging, SMB1 server disabled
    These are a lab baseline, not a full DISA STIG. Import the real DISA GPO package
    later and measure the difference. Idempotent. Supports -WhatIf.
.EXAMPLE
    .\14-New-BaselineGPOs.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory, GroupPolicy
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

Import-Module ActiveDirectory, GroupPolicy
$cfg    = Import-PowerShellDataFile -Path $ConfigPath
$pp     = $cfg.PasswordPolicy
$domain = Get-ADDomain
$base   = "OU=$($cfg.OrgName),$($domain.DistinguishedName)"

# --- Domain password and lockout policy ---
if ($PSCmdlet.ShouldProcess($domain.DNSRoot, 'Set default domain password policy')) {
    Set-ADDefaultDomainPasswordPolicy -Identity $domain.DNSRoot `
        -ComplexityEnabled $true `
        -MinPasswordLength $pp.MinLength `
        -PasswordHistoryCount $pp.History `
        -MaxPasswordAge (New-TimeSpan -Days $pp.MaxAgeDays) `
        -LockoutThreshold $pp.LockoutThreshold `
        -LockoutDuration (New-TimeSpan -Minutes $pp.LockoutMinutes) `
        -LockoutObservationWindow (New-TimeSpan -Minutes $pp.LockoutMinutes)
}

function New-LabGpo {
    param([string]$Name, [string]$TargetOU, [hashtable[]]$Settings)

    if (-not (Get-GPO -Name $Name -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($Name, 'Create GPO')) {
            $null = New-GPO -Name $Name -Comment 'Lab baseline. Managed by 14-New-BaselineGPOs.ps1'
        }
    }
    if (Get-GPO -Name $Name -ErrorAction SilentlyContinue) {
        foreach ($s in $Settings) {
            if ($PSCmdlet.ShouldProcess($Name, "Set $($s.Key)\$($s.ValueName)")) {
                $null = Set-GPRegistryValue -Name $Name -Key $s.Key -ValueName $s.ValueName -Type DWord -Value $s.Value
            }
        }
        $linked = (Get-GPInheritance -Target $TargetOU).GpoLinks | Where-Object DisplayName -eq $Name
        if (-not $linked -and $PSCmdlet.ShouldProcess($TargetOU, "Link $Name")) {
            $null = New-GPLink -Name $Name -Target $TargetOU -LinkEnabled Yes
        }
    }
}

New-LabGpo -Name 'LAB-Workstation-Baseline' -TargetOU "OU=Workstations,$base" -Settings @(
    @{ Key = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';   ValueName = 'InactivityTimeoutSecs'; Value = 900 }
    @{ Key = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; ValueName = 'NoDriveTypeAutoRun';    Value = 255 }
)

New-LabGpo -Name 'LAB-Server-Baseline' -TargetOU "OU=Servers,$base" -Settings @(
    @{ Key = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Audit';          ValueName = 'ProcessCreationIncludeCmdLine_Enabled'; Value = 1 }
    @{ Key = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging';        ValueName = 'EnableScriptBlockLogging';              Value = 1 }
    @{ Key = 'HKLM\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters';                ValueName = 'SMB1';                                  Value = 0 }
)

Write-Host 'Password policy and baseline GPOs are in place.' -ForegroundColor Green
