<#
.SYNOPSIS
    Adds fine-grained password policies and one user GPO per department.
.DESCRIPTION
    Run on DC01 after 13 and 18. Idempotent. Supports -WhatIf.
      - Fine-grained password policies: PSO-Admins (stricter, applies to the tier admin groups)
        and PSO-ServiceAccounts (very long password, no expiry)
      - One GPO per department, LAB-User-<Dept>, linked to OU=<Dept>,OU=Users:
          * screen lock timeout (stricter for Finance, HR, Legal)
          * light software restriction: blocks regedit.exe, cmd.exe and powershell.exe from
            Explorer for departments that do not need them (IT, Security, Engineering exempt)
        DisallowRun only stops programs launched from Explorer. It is a teaching control,
        not a full block. AppLocker is the next step.
      - A strict LAB-User-Contractors GPO on OU=Contractors
      - With -MapDrives: sets each user's H: drive to \\FS01\<Dept> through the AD HomeDrive
        and HomeDirectory attributes (a Group Policy Preferences drive map is a later step)
.EXAMPLE
    .\19-New-DepartmentPolicies.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory, GroupPolicy
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [string]$FileServer = 'FS01',
    [switch]$MapDrives
)

Import-Module ActiveDirectory, GroupPolicy
$cfg     = Import-PowerShellDataFile -Path $ConfigPath
$domain  = Get-ADDomain
$base    = "OU=$($cfg.OrgName),$($domain.DistinguishedName)"
$usersOU = "OU=Users,$base"

# ---------------- Fine-grained password policies ----------------
function New-LabPso {
    param([string]$Name, [int]$Precedence, [int]$MinLength, [int]$MaxAgeDays, [string[]]$AppliesTo)
    if (-not (Get-ADFineGrainedPasswordPolicy -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($Name, 'Create fine-grained password policy')) {
            New-ADFineGrainedPasswordPolicy -Name $Name -Precedence $Precedence `
                -MinPasswordLength $MinLength -PasswordHistoryCount 24 -ComplexityEnabled $true `
                -ReversibleEncryptionEnabled $false `
                -MaxPasswordAge (New-TimeSpan -Days $MaxAgeDays) -MinPasswordAge (New-TimeSpan -Days 1) `
                -LockoutThreshold 3 -LockoutDuration (New-TimeSpan -Minutes 30) `
                -LockoutObservationWindow (New-TimeSpan -Minutes 30)
        }
    }
    if (Get-ADFineGrainedPasswordPolicy -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue) {
        foreach ($g in $AppliesTo) {
            if (Get-ADGroup -Filter "Name -eq '$g'" -ErrorAction SilentlyContinue) {
                if ($PSCmdlet.ShouldProcess($g, "Apply $Name")) {
                    Add-ADFineGrainedPasswordPolicySubject -Identity $Name -Subjects $g -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
New-LabPso -Name 'PSO-Admins' -Precedence 10 -MinLength 16 -MaxAgeDays 30 `
    -AppliesTo 'GG-Tier0-Admins', 'GG-Tier1-Admins', 'GG-Tier2-Admins'

# Service accounts are users, so a PSO needs a group. Create GG-ServiceAccounts if missing.
if (-not (Get-ADGroup -Filter "Name -eq 'GG-ServiceAccounts'" -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess('GG-ServiceAccounts', 'Create group')) {
        New-ADGroup -Name 'GG-ServiceAccounts' -GroupScope Global -GroupCategory Security -Path "OU=Groups,$base"
    }
}
foreach ($s in Get-ADUser -Filter "SamAccountName -like 'svc-*'" -ErrorAction SilentlyContinue) {
    if ($PSCmdlet.ShouldProcess($s.SamAccountName, 'Add to GG-ServiceAccounts')) {
        Add-ADGroupMember -Identity 'GG-ServiceAccounts' -Members $s -ErrorAction SilentlyContinue
    }
}
New-LabPso -Name 'PSO-ServiceAccounts' -Precedence 20 -MinLength 24 -MaxAgeDays 365 -AppliesTo 'GG-ServiceAccounts'

# ---------------- Per-department user GPOs ----------------
$cmdExempt = 'IT', 'Security', 'Engineering'
$strictLock = 'Finance', 'HR', 'Legal'

function Set-UserGpoSettings {
    param([string]$GpoName, [int]$LockMinutes, [bool]$BlockTools)
    $desk = 'HKCU\Software\Policies\Microsoft\Windows\Control Panel\Desktop'
    $null = Set-GPRegistryValue -Name $GpoName -Key $desk -ValueName 'ScreenSaveActive'    -Type String -Value '1'
    $null = Set-GPRegistryValue -Name $GpoName -Key $desk -ValueName 'ScreenSaveTimeOut'   -Type String -Value ([string]($LockMinutes * 60))
    $null = Set-GPRegistryValue -Name $GpoName -Key $desk -ValueName 'ScreenSaverIsSecure' -Type String -Value '1'
    if ($BlockTools) {
        $exp = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        $null = Set-GPRegistryValue -Name $GpoName -Key $exp -ValueName 'DisallowRun' -Type DWord -Value 1
        $i = 1
        foreach ($exe in 'regedit.exe', 'cmd.exe', 'powershell.exe') {
            $null = Set-GPRegistryValue -Name $GpoName -Key "$exp\DisallowRun" -ValueName "$i" -Type String -Value $exe
            $i++
        }
    }
}

$targets = @()
foreach ($d in $cfg.Departments) {
    $targets += @{
        Name = "LAB-User-$d"; OU = "OU=$d,$usersOU"
        Lock = $(if ($strictLock -contains $d) { 5 } else { 10 })
        Block = -not ($cmdExempt -contains $d)
    }
}
$targets += @{ Name = 'LAB-User-Contractors'; OU = "OU=Contractors,$usersOU"; Lock = 5; Block = $true }

foreach ($t in $targets) {
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$($t.OU)'" -ErrorAction SilentlyContinue)) {
        Write-Warning "OU not found, skipping: $($t.OU)"
        continue
    }
    if (-not (Get-GPO -Name $t.Name -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($t.Name, 'Create GPO')) {
            $null = New-GPO -Name $t.Name -Comment 'Department user policy. Managed by 19-New-DepartmentPolicies.ps1'
        }
    }
    if (Get-GPO -Name $t.Name -ErrorAction SilentlyContinue) {
        if ($PSCmdlet.ShouldProcess($t.Name, 'Set user settings')) {
            Set-UserGpoSettings -GpoName $t.Name -LockMinutes $t.Lock -BlockTools $t.Block
        }
        $linked = (Get-GPInheritance -Target $t.OU).GpoLinks | Where-Object DisplayName -eq $t.Name
        if (-not $linked -and $PSCmdlet.ShouldProcess($t.OU, "Link $($t.Name)")) {
            $null = New-GPLink -Name $t.Name -Target $t.OU -LinkEnabled Yes
        }
    }
}

# ---------------- Optional: H: drive per department ----------------
if ($MapDrives) {
    foreach ($d in $cfg.Departments) {
        $ou = "OU=$d,$usersOU"
        $users = Get-ADUser -Filter * -SearchBase $ou -SearchScope OneLevel -ErrorAction SilentlyContinue
        foreach ($u in $users) {
            if ($PSCmdlet.ShouldProcess($u.SamAccountName, "Map H: to \\$FileServer\$d")) {
                Set-ADUser -Identity $u -HomeDrive 'H:' -HomeDirectory "\\$FileServer\$d"
            }
        }
    }
}

Write-Host 'Fine-grained password policies and department GPOs are in place (a dry run changes nothing).' -ForegroundColor Green
