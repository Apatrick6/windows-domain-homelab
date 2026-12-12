<#
.SYNOPSIS
    Random break/fix drill for the LabCorp lab: breaks one thing at random and gives you a user-style ticket.
.DESCRIPTION
    Run on DC01 as a domain admin. Take a checkpoint first.
      -Action Break   Picks a random fault, applies it, prints the ticket (not the cause).
      -Action Reveal  Shows what was broken and how to diagnose it. Use it after you try.
      -Action Repair  Undoes the fault and clears the drill. Always run this when you are done.
    The cause is stored encoded in C:\Lab\Drills\state.dat so you do not see it by accident.
    Safety: refuses to run unless the domain matches config\lab.psd1 (lab.local).

    Faults (30): the ValidateSet on -Fault lists every name; docs\breakfix-catalog.md explains them.
    Some faults need earlier scripts: 18-New-CompanyStructure.ps1 (service accounts, contractors),
    19-New-DepartmentPolicies.ps1 (department GPOs), and a domain-joined computer in
    OU=Workstations (ADMIN01) for the computer-account faults.
    TimeSkew and AuditLogCleared are lab-only: Hyper-V time sync may re-sync the clock, and a
    cleared Security log cannot be restored.
    Use -Fault to practice one specific fault instead of a random one.
.EXAMPLE
    .\23-Invoke-RandomDrill.ps1 -Action Break
.EXAMPLE
    .\23-Invoke-RandomDrill.ps1 -Action Break -Fault BadDnsForwarder
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Break', 'Reveal', 'Repair')][string]$Action,
    [ValidateSet('RemoveFromGroup', 'DisableUser', 'StopDns', 'DeactivateDhcpScope',
        'ExpireAccount', 'MoveToWrongOU', 'DeleteDnsRecord', 'WrongDnsRecord', 'DisableGpoLink',
        'RogueDomainAdmin', 'WrongDhcpGateway', 'BadDnsForwarder',
        'LockoutUser', 'LogonHoursDenied', 'LogonWorkstationRestricted',
        'ExpiredContractorReactivated', 'PasswordNeverExpiresSet', 'DisableComputerAccount',
        'ComputerInWrongOU', 'ServiceAccountDisabled', 'RemoveGroupNesting',
        'UserInWrongGroup', 'DhcpPoolExcluded', 'DhcpWrongDnsServer',
        'DnsDynamicUpdatesOff', 'TimeSkew', 'GpoPermissionRemoved',
        'GpoLinkRemoved', 'AuditLogCleared', 'PasswordSpray')][string]$Fault,
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

$cfg    = Import-PowerShellDataFile -Path $ConfigPath
$domain = Get-ADDomain
if ($domain.DNSRoot -ne $cfg.DomainName) {
    throw "Safety stop: this domain is '$($domain.DNSRoot)', not '$($cfg.DomainName)'. Lab use only."
}

$stateDir  = 'C:\Lab\Drills'
$stateFile = Join-Path $stateDir 'state.dat'
$labOU     = "OU=$($cfg.OrgName),$($domain.DistinguishedName)"
$usersOU   = "OU=Users,$labOU"
$zone      = $cfg.DomainName
$fsName    = ($cfg.Machines | Where-Object { $_.Role -eq 'FileServer' } | Select-Object -First 1).Name

function Save-State($obj) {
    if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir | Out-Null }
    $json = $obj | ConvertTo-Json -Compress
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)) | Set-Content -Path $stateFile -Encoding ASCII
}
function Get-State {
    if (-not (Test-Path $stateFile)) { return $null }
    $b64 = (Get-Content -Path $stateFile -Raw).Trim()
    [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) | ConvertFrom-Json
}
function Get-FsRecord {
    $rec = Get-DnsServerResourceRecord -ZoneName $zone -Name $fsName -RRType A -ErrorAction SilentlyContinue
    if (-not $rec) { throw "No DNS A record for $fsName in $zone. Is the file server joined?" }
    return $rec
}

switch ($Action) {

    'Break' {
        if (Test-Path $stateFile) { throw 'A drill is already active. Run -Action Repair first.' }
        Write-Host 'Have you taken a checkpoint of the lab VMs? Type YES to continue: ' -NoNewline
        if ((Read-Host) -ne 'YES') { Write-Host 'Cancelled.'; return }

        $all = $MyInvocation.MyCommand.Parameters['Fault'].Attributes.Where({ $_ -is [System.Management.Automation.ValidateSetAttribute] }).ValidValues
        $fault = if ($Fault) { $Fault } else { Get-Random -InputObject $all }

        # Pick a normal enabled lab user (never built-in, admin, service or contractor accounts)
        $users = Get-ADUser -Filter 'Enabled -eq $true' -SearchBase $usersOU -Properties Department, AccountExpirationDate |
            Where-Object { $_.Department -and $_.Department -ne 'Contractors' -and
                           $_.SamAccountName -notin @('Administrator', 'krbtgt', 'Guest') }

        switch ($fault) {
            'RemoveFromGroup' {
                $cands = foreach ($u in $users) {
                    $g = "GG-$($u.Department)"
                    if (Get-ADGroup -Filter "Name -eq '$g'" -ErrorAction SilentlyContinue) {
                        $member = Get-ADGroupMember -Identity $g | Where-Object SamAccountName -eq $u.SamAccountName
                        if ($member) { [pscustomobject]@{ User = $u; Group = $g } }
                    }
                }
                $pick = Get-Random -InputObject @($cands)
                Remove-ADGroupMember -Identity $pick.Group -Members $pick.User -Confirm:$false
                Save-State @{ Fault = $fault; Sam = $pick.User.SamAccountName; Group = $pick.Group }
                $ticket = "$($pick.User.GivenName) $($pick.User.Surname) in $($pick.User.Department) says they can't open the $($pick.User.Department) shared folder this morning. It said 'Access is denied'. It worked yesterday."
            }
            'DisableUser' {
                $pick = Get-Random -InputObject @($users)
                Disable-ADAccount -Identity $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says their password stopped working and they can't sign in to their computer. They haven't changed anything."
            }
            'StopDns' {
                Stop-Service -Name DNS -Force
                Save-State @{ Fault = $fault }
                $ticket = 'Several users say shared drives won''t open and logging in is very slow. Started a few minutes ago.'
            }
            'DeactivateDhcpScope' {
                Set-DhcpServerv4Scope -ScopeId $cfg.Network.Prefix -State InActive
                Save-State @{ Fault = $fault; Scope = $cfg.Network.Prefix }
                $ticket = 'A newly started computer says it has no network connection. Machines that were already on are working.'
            }
            'ExpireAccount' {
                $pick = Get-Random -InputObject @($users | Where-Object { -not $_.AccountExpirationDate })
                Set-ADAccountExpiration -Identity $pick.SamAccountName -DateTime (Get-Date).AddDays(-1)
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says Windows told them their account has expired and won't let them sign in. They are a full-time employee and nobody told them anything."
            }
            'MoveToWrongOU' {
                $pick = Get-Random -InputObject @($users)
                $orig = ($pick.DistinguishedName -split ',', 2)[1]
                $wrong = "OU=Contractors,$usersOU"
                if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$wrong'" -ErrorAction SilentlyContinue)) {
                    throw 'OU=Contractors is missing. Run 18-New-CompanyStructure.ps1 first.'
                }
                Move-ADObject -Identity $pick.DistinguishedName -TargetPath $wrong
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName; Original = $orig }
                $ticket = "$($pick.GivenName) $($pick.Surname) in $($pick.Department) says their screen locks much sooner than their coworkers' screens, and some tools that coworkers can open are blocked for them. It started after the weekend."
            }
            'DeleteDnsRecord' {
                $rec = Get-FsRecord
                $ip  = $rec.RecordData.IPv4Address.IPAddressToString
                Remove-DnsServerResourceRecord -ZoneName $zone -InputObject $rec -Force
                Save-State @{ Fault = $fault; Name = $fsName; IP = $ip }
                $ticket = "Users say the shared drives won't open and the error says the network path was not found. The file server is turned on and some people connected earlier today."
            }
            'WrongDnsRecord' {
                $rec = Get-FsRecord
                $old = $rec.RecordData.IPv4Address.IPAddressToString
                $new = $rec.Clone()
                $new.RecordData.IPv4Address = [System.Net.IPAddress]::Parse('192.168.50.99')
                Set-DnsServerResourceRecord -ZoneName $zone -OldInputObject $rec -NewInputObject $new
                Save-State @{ Fault = $fault; Name = $fsName; IP = $old }
                $ticket = "Everyone says the shared drives time out and never open since this morning. The file server shows as running in Hyper-V."
            }
            'DisableGpoLink' {
                $depts = foreach ($d in $cfg.Departments) {
                    if (Get-GPO -Name "LAB-User-$d" -ErrorAction SilentlyContinue) { $d }
                }
                if (-not $depts) { throw 'No LAB-User-* GPOs found. Run 19-New-DepartmentPolicies.ps1 first.' }
                $d  = Get-Random -InputObject @($depts)
                $ou = "OU=$d,$usersOU"
                Set-GPLink -Name "LAB-User-$d" -Target $ou -LinkEnabled No
                Save-State @{ Fault = $fault; Dept = $d; OU = $ou }
                $ticket = "People in $d say their computers no longer lock on their own after a few minutes of sitting idle. Security noticed it in a review. Nobody has changed anything on the computers."
            }
            'RogueDomainAdmin' {
                $pick = Get-Random -InputObject @($users | Where-Object { $_.Department -ne 'IT' })
                Add-ADGroupMember -Identity 'Domain Admins' -Members $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "The security team's weekly review flagged an unfamiliar account with administrator rights. Nobody on the IT team remembers granting it. Find out who it is, how it happened, and fix it."
            }
            'WrongDhcpGateway' {
                $scope = $cfg.Network.Prefix
                $old   = (Get-DhcpServerv4OptionValue -ScopeId $scope -OptionId 3).Value -join ','
                Set-DhcpServerv4OptionValue -ScopeId $scope -Router '192.168.50.254'
                Save-State @{ Fault = $fault; Scope = $scope; Router = $old }
                $ticket = "A newly started computer gets an IP address and can open the file server, but it has no internet. Computers that were already on are fine."
            }
            'BadDnsForwarder' {
                $old = (Get-DnsServerForwarder).IPAddress.IPAddressToString -join ','
                Set-DnsServerForwarder -IPAddress '10.255.255.1'
                Save-State @{ Fault = $fault; Forwarders = $old }
                $ticket = "Websites won't load on anybody's computer, but the shared drives and internal tools still work fine. Started this morning."
            }
            'LockoutUser' {
                $pick = Get-Random -InputObject @($users)
                1..6 | ForEach-Object {
                    try {
                        $de = New-Object System.DirectoryServices.DirectoryEntry("LDAP://$($domain.PDCEmulator)", "$($cfg.NetbiosName)\$($pick.SamAccountName)", 'Wrong-Pass-123!')
                        $null = $de.NativeObject
                    } catch { Write-Verbose 'Expected: bad password attempt.' }
                }
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says they typed their password a few times and now Windows says the account is locked. They are sure the password is right."
            }
            'LogonHoursDenied' {
                $pick = Get-Random -InputObject @($users)
                Set-ADUser -Identity $pick.SamAccountName -Replace @{ logonHours = [byte[]](,0 * 21) }
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says Windows shows a message about a restriction on when they can sign in. They work normal hours and nobody told them about a change."
            }
            'LogonWorkstationRestricted' {
                $pick = Get-Random -InputObject @($users)
                Set-ADUser -Identity $pick.SamAccountName -LogonWorkstations 'NOPE01'
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says Windows says their account is not allowed to sign in to this computer. It is the computer they use every day."
            }
            'ExpiredContractorReactivated' {
                $cons = Get-ADUser -Filter 'Enabled -eq $true' -SearchBase "OU=Contractors,$usersOU" -Properties AccountExpirationDate |
                    Where-Object AccountExpirationDate
                if (-not $cons) { throw 'No contractors with an expiry date found. Run 18-New-CompanyStructure.ps1 first.' }
                $pick = Get-Random -InputObject @($cons)
                $orig = $pick.AccountExpirationDate.ToString('yyyy-MM-dd')
                Clear-ADAccountExpiration -Identity $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName; Expires = $orig }
                $ticket = "An access review found a contractor account that was meant to expire when the contract ended, but it has no expiry date any more and still works. Find the account and find out what happened."
            }
            'PasswordNeverExpiresSet' {
                $picks = @($users | Get-Random -Count 5)
                foreach ($u in $picks) { Set-ADAccountControl -Identity $u.SamAccountName -PasswordNeverExpires $true }
                Save-State @{ Fault = $fault; Sams = @($picks | ForEach-Object { $_.SamAccountName }) }
                $ticket = "An auditor says some regular user accounts are not following the password expiry policy. Find which accounts and fix them."
            }
            'DisableComputerAccount' {
                $comps = Get-ADComputer -Filter 'Enabled -eq $true' -SearchBase "OU=Workstations,$labOU"
                if (-not $comps) { throw 'No computer accounts in OU=Workstations. Join a workstation (ADMIN01) first.' }
                $pick = Get-Random -InputObject @($comps)
                Disable-ADAccount -Identity $pick.DistinguishedName
                Save-State @{ Fault = $fault; Name = $pick.Name; DN = $pick.DistinguishedName }
                $ticket = "A user says the workstation $($pick.Name) shows 'The trust relationship between this workstation and the primary domain failed' when they try to sign in with their domain account."
            }
            'ComputerInWrongOU' {
                $comps = Get-ADComputer -Filter 'Enabled -eq $true' -SearchBase "OU=Workstations,$labOU"
                if (-not $comps) { throw 'No computer accounts in OU=Workstations. Join a workstation (ADMIN01) first.' }
                $pick = Get-Random -InputObject @($comps)
                $orig = ($pick.DistinguishedName -split ',', 2)[1]
                Move-ADObject -Identity $pick.DistinguishedName -TargetPath "OU=Servers,$labOU"
                Save-State @{ Fault = $fault; Name = $pick.Name; Original = $orig }
                $ticket = "The workstation $($pick.Name) has the wrong policies since this morning. The screen no longer locks after 15 minutes, but it now has server-style logging. Nobody touched the computer."
            }
            'ServiceAccountDisabled' {
                $svc = Get-ADUser -Filter 'Enabled -eq $true -and SamAccountName -like "svc-*"' -SearchBase "OU=ServiceAccounts,$labOU"
                if (-not $svc) { throw 'No service accounts found. Run 18-New-CompanyStructure.ps1 first.' }
                $pick = Get-Random -InputObject @($svc)
                Disable-ADAccount -Identity $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "An application owner says a scheduled job that runs under a service account failed last night with an authentication error. It had worked for months."
            }
            'RemoveGroupNesting' {
                $depts = foreach ($d in $cfg.Departments) {
                    $dl = Get-ADGroup -Filter "Name -eq 'DL-Share-$d-RW'" -ErrorAction SilentlyContinue
                    if ($dl -and (Get-ADGroupMember -Identity $dl | Where-Object Name -eq "GG-$d")) { $d }
                }
                $d = Get-Random -InputObject @($depts)
                Remove-ADGroupMember -Identity "DL-Share-$d-RW" -Members "GG-$d" -Confirm:$false
                Save-State @{ Fault = $fault; Dept = $d }
                $ticket = "Everyone in $d says they can't open the $d shared folder today. It said 'Access is denied'. It worked yesterday for all of them."
            }
            'UserInWrongGroup' {
                $pick = Get-Random -InputObject @($users | Where-Object { $_.Department -notin @('HR', 'Finance') })
                $grp = Get-Random -InputObject @('GG-HR', 'GG-Finance')
                Add-ADGroupMember -Identity $grp -Members $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName; Group = $grp }
                $ticket = "A manager mentions that someone outside HR and Finance was able to open a folder they should not see. Find out who and how, and fix it."
            }
            'DhcpPoolExcluded' {
                Add-DhcpServerv4ExclusionRange -ScopeId $cfg.Network.Prefix -StartRange $cfg.Network.DhcpStart -EndRange $cfg.Network.DhcpEnd
                Save-State @{ Fault = $fault; Scope = $cfg.Network.Prefix; Start = $cfg.Network.DhcpStart; End = $cfg.Network.DhcpEnd }
                $ticket = "Newly started computers say there is no network connection, even though the DHCP scope shows Active. Computers that were already on still work."
            }
            'DhcpWrongDnsServer' {
                $scope = $cfg.Network.Prefix
                $old   = (Get-DhcpServerv4OptionValue -ScopeId $scope -OptionId 6 -ErrorAction SilentlyContinue).Value -join ','
                Set-DhcpServerv4OptionValue -ScopeId $scope -DnsServer '8.8.8.8'
                Save-State @{ Fault = $fault; Scope = $scope; Dns = $old }
                $ticket = "A newly started computer can browse websites, but it cannot find the file server and domain sign-in fails. Computers that were already on are fine."
            }
            'DnsDynamicUpdatesOff' {
                Set-DnsServerPrimaryZone -Name $zone -DynamicUpdate None
                Save-State @{ Fault = $fault; Zone = $zone }
                $ticket = "After a computer was restarted and got a new address, nobody can reach it by name any more. Its old name seems to point to the wrong place. This keeps happening."
            }
            'TimeSkew' {
                Stop-Service -Name W32Time -ErrorAction SilentlyContinue
                Set-Date -Adjust (New-TimeSpan -Minutes 10) | Out-Null
                Save-State @{ Fault = $fault; Minutes = 10 }
                $ticket = "Some people can't sign in or open shared folders in the last few minutes, and the error mentions something about the time. People who were already signed in are fine."
            }
            'GpoPermissionRemoved' {
                $depts = foreach ($d in $cfg.Departments) {
                    if (Get-GPO -Name "LAB-User-$d" -ErrorAction SilentlyContinue) { $d }
                }
                if (-not $depts) { throw 'No LAB-User-* GPOs found. Run 19-New-DepartmentPolicies.ps1 first.' }
                $d = Get-Random -InputObject @($depts)
                Set-GPPermission -Name "LAB-User-$d" -TargetName 'Authenticated Users' -TargetType Group -PermissionLevel None -Replace
                Save-State @{ Fault = $fault; Dept = $d }
                $ticket = "People in $d say their computers no longer lock after a few minutes idle. The policy looks linked to their group in Group Policy Management, so nobody knows why it stopped."
            }
            'GpoLinkRemoved' {
                $depts = foreach ($d in $cfg.Departments) {
                    if (Get-GPO -Name "LAB-User-$d" -ErrorAction SilentlyContinue) { $d }
                }
                if (-not $depts) { throw 'No LAB-User-* GPOs found. Run 19-New-DepartmentPolicies.ps1 first.' }
                $d  = Get-Random -InputObject @($depts)
                $ou = "OU=$d,$usersOU"
                Remove-GPLink -Name "LAB-User-$d" -Target $ou
                Save-State @{ Fault = $fault; Dept = $d; OU = $ou }
                $ticket = "People in $d say their computers lock after a long time again, and some blocked programs open now. It changed over the weekend. Nobody edited the policy settings."
            }
            'AuditLogCleared' {
                wevtutil cl Security
                Save-State @{ Fault = $fault }
                $ticket = "The security team says the Security event log on the domain controller looks suspiciously short. A report that normally lists weeks of logons only starts a few minutes ago."
            }
            'PasswordSpray' {
                $targets = @($users | Get-Random -Count 25)
                foreach ($t in $targets) {
                    1..2 | ForEach-Object {
                        try {
                            $de = New-Object System.DirectoryServices.DirectoryEntry("LDAP://$($domain.PDCEmulator)", "$($cfg.NetbiosName)\$($t.SamAccountName)", 'Winter2026!')
                            $null = $de.NativeObject
                        } catch { Write-Verbose 'Expected: bad password attempt.' }
                    }
                }
                Save-State @{ Fault = $fault }
                $ticket = "Security monitoring raised an alert: a burst of failed sign-ins against many different accounts in a few minutes, but no single account was locked out. Investigate what happened and what you would do."
            }
        }
        Write-Host ''
        Write-Host '=== TICKET ===' -ForegroundColor Yellow
        Write-Host $ticket
        Write-Host ''
        Write-Host 'Diagnose it out loud, as if on an interview. Run -Action Reveal when done, then -Action Repair.'
    }

    'Reveal' {
        $s = Get-State
        if (-not $s) { Write-Host 'No active drill.'; return }
        Write-Host "Cause: $($s.Fault)" -ForegroundColor Cyan
        switch ($s.Fault) {
            'RemoveFromGroup'     { Write-Host "User $($s.Sam) was removed from $($s.Group). Check: Get-ADPrincipalGroupMembership $($s.Sam). Change event: 4729 on a DC." }
            'DisableUser'         { Write-Host "Account $($s.Sam) was disabled. Check: Get-ADUser $($s.Sam) -Properties Enabled. Change event: 4725." }
            'StopDns'             { Write-Host 'The DNS service on the DC was stopped. Check: ipconfig /all, nslookup, Get-Service DNS, dcdiag /test:dns.' }
            'DeactivateDhcpScope' { Write-Host "The DHCP scope $($s.Scope) was deactivated. Check: Get-DhcpServerv4Scope, ipconfig /renew." }
            'ExpireAccount'       { Write-Host "Account $($s.Sam) was given an expiration date in the past. Check: Get-ADUser $($s.Sam) -Properties AccountExpirationDate. Fix: Clear-ADAccountExpiration." }
            'MoveToWrongOU'       { Write-Host "User $($s.Sam) was moved to OU=Contractors from $($s.Original), so the strict contractor GPO applied. Check: Get-ADUser $($s.Sam) (DistinguishedName), gpresult /r. Fix: Move-ADObject back." }
            'DeleteDnsRecord'     { Write-Host "The DNS A record for $($s.Name) ($($s.IP)) was deleted. Check: nslookup $($s.Name), Resolve-DnsName, Get-DnsServerResourceRecord. Note: the server may re-register itself with ipconfig /registerdns." }
            'WrongDnsRecord'      { Write-Host "The DNS A record for $($s.Name) was changed to 192.168.50.99 (correct: $($s.IP)). Check: nslookup $($s.Name) against ping and ipconfig on the server." }
            'DisableGpoLink'      { Write-Host "The link of LAB-User-$($s.Dept) to $($s.OU) was disabled. Check: gpresult /r on a $($s.Dept) user, Get-GPInheritance -Target '$($s.OU)'." }
            'RogueDomainAdmin'    { Write-Host "Account $($s.Sam) was added to Domain Admins. Check: Get-ADGroupMember 'Domain Admins'. Change event: 4728 on a DC (who added it and when). Fix: remove it, then investigate." }
            'WrongDhcpGateway'    { Write-Host "The DHCP router option (003) was changed to 192.168.50.254 (correct: $($s.Router)). Check: ipconfig /all on the client, Get-DhcpServerv4OptionValue -OptionId 3." }
            'BadDnsForwarder'     { Write-Host "The DNS forwarder was changed to 10.255.255.1 (correct: $($s.Forwarders)). Check: nslookup for an internal name vs an internet name, Get-DnsServerForwarder." }
            'LockoutUser'         { Write-Host "Account $($s.Sam) was locked out by repeated bad passwords. Check: Get-ADUser $($s.Sam) -Properties LockedOut, BadLogonCount. Events: 4740 (lockout) and 4625/4771 (failures). Fix: Unlock-ADAccount." }
            'LogonHoursDenied'    { Write-Host "Account $($s.Sam) had logon hours set to never. Check: Get-ADUser $($s.Sam) -Properties LogonHours. Fix: clear the logonHours attribute." }
            'LogonWorkstationRestricted' { Write-Host "Account $($s.Sam) can only sign in to a computer called NOPE01. Check: Get-ADUser $($s.Sam) -Properties LogonWorkstations. Fix: clear it." }
            'ExpiredContractorReactivated' { Write-Host "Contractor $($s.Sam) had its expiry date ($($s.Expires)) cleared. Check: Get-ADUser $($s.Sam) -Properties AccountExpirationDate. Fix: set the date back, then find out who changed it (event 4738)." }
            'PasswordNeverExpiresSet' { Write-Host "Password never expires was set on: $($s.Sams -join ', '). Check: Get-ADUser -Filter 'PasswordNeverExpires -eq `$true' -SearchBase 'OU=Users,OU=LabCorp,DC=lab,DC=local'. Fix: Set-ADUser -PasswordNeverExpires `$false. Event 4738." }
            'DisableComputerAccount' { Write-Host "Computer account $($s.Name) was disabled in AD. Check: Get-ADComputer $($s.Name) -Properties Enabled, and Test-ComputerSecureChannel on the machine. Fix: Enable-ADAccount." }
            'ComputerInWrongOU'   { Write-Host "Computer $($s.Name) was moved to OU=Servers from $($s.Original), so the server GPO applied. Check: Get-ADComputer $($s.Name) (DistinguishedName), gpresult /r. Fix: Move-ADObject back." }
            'ServiceAccountDisabled' { Write-Host "Service account $($s.Sam) was disabled. Check: Get-ADUser $($s.Sam) -Properties Enabled. Event 4725. Fix: Enable-ADAccount, then ask what depends on it." }
            'RemoveGroupNesting'  { Write-Host "GG-$($s.Dept) was removed from DL-Share-$($s.Dept)-RW, so the whole department lost access (AGDLP chain broken). Check: Get-ADGroupMember DL-Share-$($s.Dept)-RW. Fix: add the GG back." }
            'UserInWrongGroup'    { Write-Host "User $($s.Sam) was added to $($s.Group). Check: Get-ADPrincipalGroupMembership $($s.Sam) and Get-ADGroupMember $($s.Group). Event 4728. Fix: remove them." }
            'DhcpPoolExcluded'    { Write-Host "The whole pool $($s.Start) to $($s.End) was set as an exclusion range, so DHCP has no addresses to give out. Check: Get-DhcpServerv4ExclusionRange, Get-DhcpServerv4ScopeStatistics." }
            'DhcpWrongDnsServer'  { Write-Host "The DHCP DNS option (006) was changed to 8.8.8.8 (correct: $($s.Dns)). Check: ipconfig /all on the client, Get-DhcpServerv4OptionValue -OptionId 6." }
            'DnsDynamicUpdatesOff' { Write-Host "Dynamic updates were turned off on the DNS zone $($s.Zone), so records go stale. Check: Get-DnsServerZone $($s.Zone) | Select DynamicUpdate. Fix: Secure." }
            'TimeSkew'            { Write-Host "The DC clock was moved ahead $($s.Minutes) minutes and the time service stopped, so Kerberos (5 minute limit) rejects clients. Check: w32tm /query /status, compare Get-Date with a client, KRB_AP_ERR_SKEW. Hyper-V time sync may have already corrected it." }
            'GpoPermissionRemoved' { Write-Host "Authenticated Users lost Read/Apply on LAB-User-$($s.Dept), so the policy is linked but never applies. Check: Get-GPPermission -Name LAB-User-$($s.Dept) -All, gpresult /r. Fix: Set-GPPermission with GpoApply." }
            'GpoLinkRemoved'      { Write-Host "The link of LAB-User-$($s.Dept) to $($s.OU) was removed. Check: Get-GPInheritance -Target '$($s.OU)'. Fix: New-GPLink." }
            'AuditLogCleared'     { Write-Host "The Security log was cleared with wevtutil. Check: Get-WinEvent -FilterHashtable @{LogName='Security';Id=1102}. It cannot be undone; the point is to detect it and say how you would prevent it (forward logs off the box)." }
            'PasswordSpray'       { Write-Host "About 25 accounts got 2 bad-password attempts each (a password spray, kept under the lockout threshold of 3). Check: Get-WinEvent for 4625 and 4771 grouped by source, then Get-ADUser -Properties BadLogonCount. Nothing to undo." }
        }
    }

    'Repair' {
        $s = Get-State
        if (-not $s) { Write-Host 'No active drill.'; return }
        switch ($s.Fault) {
            'RemoveFromGroup'     { Add-ADGroupMember -Identity $s.Group -Members $s.Sam -ErrorAction SilentlyContinue }
            'DisableUser'         { Enable-ADAccount -Identity $s.Sam }
            'StopDns'             { Start-Service -Name DNS }
            'DeactivateDhcpScope' { Set-DhcpServerv4Scope -ScopeId $s.Scope -State Active }
            'ExpireAccount'       { Clear-ADAccountExpiration -Identity $s.Sam }
            'MoveToWrongOU'       {
                $u = Get-ADUser -Identity $s.Sam
                Move-ADObject -Identity $u.DistinguishedName -TargetPath $s.Original
            }
            'DeleteDnsRecord'     {
                if (-not (Get-DnsServerResourceRecord -ZoneName $zone -Name $s.Name -RRType A -ErrorAction SilentlyContinue)) {
                    Add-DnsServerResourceRecordA -ZoneName $zone -Name $s.Name -IPv4Address $s.IP
                }
            }
            'WrongDnsRecord'      {
                $rec = Get-FsRecord
                $new = $rec.Clone()
                $new.RecordData.IPv4Address = [System.Net.IPAddress]::Parse($s.IP)
                Set-DnsServerResourceRecord -ZoneName $zone -OldInputObject $rec -NewInputObject $new
            }
            'DisableGpoLink'      { Set-GPLink -Name "LAB-User-$($s.Dept)" -Target $s.OU -LinkEnabled Yes }
            'RogueDomainAdmin'    { Remove-ADGroupMember -Identity 'Domain Admins' -Members $s.Sam -Confirm:$false }
            'WrongDhcpGateway'    { Set-DhcpServerv4OptionValue -ScopeId $s.Scope -Router ($s.Router -split ',') }
            'BadDnsForwarder'     { Set-DnsServerForwarder -IPAddress ($s.Forwarders -split ',') }
            'LockoutUser'         { Unlock-ADAccount -Identity $s.Sam }
            'LogonHoursDenied'    { Set-ADUser -Identity $s.Sam -Clear logonHours }
            'LogonWorkstationRestricted' { Set-ADUser -Identity $s.Sam -Clear userWorkstations }
            'ExpiredContractorReactivated' { Set-ADAccountExpiration -Identity $s.Sam -DateTime ([datetime]::Parse($s.Expires)) }
            'PasswordNeverExpiresSet' { foreach ($x in $s.Sams) { Set-ADAccountControl -Identity $x -PasswordNeverExpires $false } }
            'DisableComputerAccount' { Enable-ADAccount -Identity $s.DN }
            'ComputerInWrongOU'   {
                $c = Get-ADComputer -Identity $s.Name
                Move-ADObject -Identity $c.DistinguishedName -TargetPath $s.Original
            }
            'ServiceAccountDisabled' { Enable-ADAccount -Identity $s.Sam }
            'RemoveGroupNesting'  { Add-ADGroupMember -Identity "DL-Share-$($s.Dept)-RW" -Members "GG-$($s.Dept)" }
            'UserInWrongGroup'    { Remove-ADGroupMember -Identity $s.Group -Members $s.Sam -Confirm:$false }
            'DhcpPoolExcluded'    { Remove-DhcpServerv4ExclusionRange -ScopeId $s.Scope -StartRange $s.Start -EndRange $s.End }
            'DhcpWrongDnsServer'  {
                if ($s.Dns) { Set-DhcpServerv4OptionValue -ScopeId $s.Scope -DnsServer ($s.Dns -split ',') }
                else { Remove-DhcpServerv4OptionValue -ScopeId $s.Scope -OptionId 6 }
            }
            'DnsDynamicUpdatesOff' { Set-DnsServerPrimaryZone -Name $s.Zone -DynamicUpdate Secure }
            'TimeSkew'            {
                Start-Service -Name W32Time -ErrorAction SilentlyContinue
                & w32tm.exe /resync /force | Out-Null
                Write-Host "If Get-Date still looks wrong, fix it with: Set-Date -Adjust (New-TimeSpan -Minutes -$($s.Minutes))" -ForegroundColor Yellow
            }
            'GpoPermissionRemoved' { Set-GPPermission -Name "LAB-User-$($s.Dept)" -TargetName 'Authenticated Users' -TargetType Group -PermissionLevel GpoApply -Replace }
            'GpoLinkRemoved'      { New-GPLink -Name "LAB-User-$($s.Dept)" -Target $s.OU -LinkEnabled Yes | Out-Null }
            'AuditLogCleared'     { Write-Host 'The Security log cannot be restored. Nothing to repair.' }
            'PasswordSpray'       { Write-Host 'Nothing to undo. Bad-password counts reset after the next good sign-in.' }
        }
        Remove-Item -Path $stateFile -Force
        Write-Host "Repaired ($($s.Fault)). Drill cleared. Run .\22-Test-LabHealth.ps1 to confirm." -ForegroundColor Green
    }
}
