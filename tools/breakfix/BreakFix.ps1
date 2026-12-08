<#
.SYNOPSIS
    Break/fix drills for the lab.local homelab. Breaks one thing on purpose,
    gives you the user's complaint, and checks your fix.

.DESCRIPTION
    Run on the Hyper-V HOST, in PowerShell as Administrator. Talks to the VMs
    with PowerShell Direct, so no network is needed.

      .\BreakFix.ps1 -List              # list the scenarios (no spoilers)
      .\BreakFix.ps1 -Random            # start a random scenario
      .\BreakFix.ps1 -Scenario 3        # start scenario 3
      .\BreakFix.ps1 -Status            # show the current ticket again
      .\BreakFix.ps1 -Check             # test your fix
      .\BreakFix.ps1 -Hint              # stuck? get a nudge
      .\BreakFix.ps1 -Reset             # give up: put it back automatically

    Only one scenario runs at a time. Every scenario is reversible with -Reset.
    The script offers to take a checkpoint before it breaks anything.

.NOTES
    Answers and full write-ups are in RUNBOOKS.md - try not to peek.
#>
[CmdletBinding(DefaultParameterSetName = 'List')]
param(
    [Parameter(ParameterSetName = 'List')]   [switch]$List,
    [Parameter(ParameterSetName = 'Start')]  [int]$Scenario,
    [Parameter(ParameterSetName = 'Random')] [switch]$Random,
    [Parameter(ParameterSetName = 'Status')] [switch]$Status,
    [Parameter(ParameterSetName = 'Check')]  [switch]$Check,
    [Parameter(ParameterSetName = 'Hint')]   [switch]$Hint,
    [Parameter(ParameterSetName = 'Reset')]  [switch]$Reset
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Lab settings - change these if your names differ
# ---------------------------------------------------------------------------
$Config = @{
    Domain       = 'lab.local'
    DomainDN     = 'DC=lab,DC=local'
    WorkstationOU = 'OU=Workstations,OU=LabCorp,DC=lab,DC=local'
    ComputersCN  = 'CN=Computers,DC=lab,DC=local'
    DC           = 'DC01'
    FileServer   = 'FS01'
    AdminPC      = 'ADMIN01'
    TestUser     = ''          # leave empty to use the first user in GG-HR
}

$StatePath   = Join-Path $PSScriptRoot 'state.json'
$HistoryPath = Join-Path $PSScriptRoot 'history.csv'
$CredPath    = Join-Path $env:USERPROFILE '.jarvis\labcred.xml'

# ---------------------------------------------------------------------------
# Scenarios
#   Break : runs inside the VM, returns data needed to test/undo
#   Test  : runs inside the VM, returns $true when healthy
#   Undo  : runs inside the VM, puts things back
#   Ticket: the complaint you get. {Name} placeholders come from Break's data
# ---------------------------------------------------------------------------
$Scenarios = @(
    @{
        Id = 1; Title = 'User cannot sign in'; Level = 'Easy'; Vm = 'DC01'
        Ticket = 'HR user {User} says they cannot sign in to any PC since this morning. Their password is correct.'
        Hint   = 'The account is enabled and not locked. What other account properties can stop a sign-in? Try Get-ADUser {User} -Properties *.'
        Break  = {
            param($c)
            $u = $c.TestUser
            if (-not $u) {
                $u = (Get-ADGroupMember GG-HR | Where-Object objectClass -eq 'user' | Select-Object -First 1).SamAccountName
            }
            if (-not $u) { throw 'No user found in GG-HR. Set TestUser in the script.' }
            Set-ADAccountExpiration -Identity $u -DateTime (Get-Date).AddDays(-1)
            @{ User = $u }
        }
        Test = {
            param($c, $d)
            $a = Get-ADUser $d.User -Properties Enabled, AccountExpirationDate
            $a.Enabled -and (-not $a.AccountExpirationDate -or $a.AccountExpirationDate -gt (Get-Date))
        }
        Undo = { param($c, $d) Clear-ADAccountExpiration -Identity $d.User }
    },
    @{
        Id = 2; Title = 'Whole department denied'; Level = 'Medium'; Vm = 'DC01'
        Ticket = 'Everyone in HR gets "Access is denied" on \\FS01\HR. Finance, IT and the others are fine. Nobody changed the share.'
        Hint   = 'The share and NTFS permissions are untouched. Follow the AGDLP chain from user to permission. Remember users must sign out and in to get new group membership.'
        Break  = {
            param($c)
            Remove-ADGroupMember -Identity 'DL-Share-HR-RW' -Members 'GG-HR' -Confirm:$false
            @{}
        }
        Test = { param($c, $d) (Get-ADGroupMember 'DL-Share-HR-RW').Name -contains 'GG-HR' }
        Undo = { param($c, $d) Add-ADGroupMember -Identity 'DL-Share-HR-RW' -Members 'GG-HR' }
    },
    @{
        Id = 3; Title = 'Finance share locked out'; Level = 'Medium'; Vm = 'FS01'
        Ticket = 'Finance users get "Access is denied" on \\FS01\Finance. Their group memberships look correct in AD.'
        Hint   = 'AD is fine this time. Check the permissions on the folder itself on FS01, not the share.'
        Break  = {
            param($c)
            $path = 'C:\Shares\Finance'
            $acl = Get-Acl $path
            $acl.Access | Where-Object { $_.IdentityReference -like '*DL-Share-Finance-RW' } |
                ForEach-Object { [void]$acl.RemoveAccessRule($_) }
            Set-Acl -Path $path -AclObject $acl
            @{}
        }
        Test = {
            param($c, $d)
            [bool]((Get-Acl 'C:\Shares\Finance').Access | Where-Object {
                $_.IdentityReference -like '*DL-Share-Finance-RW' -and $_.FileSystemRights -match 'Modify' -and $_.AccessControlType -eq 'Allow' })
        }
        Undo = { param($c, $d) icacls 'C:\Shares\Finance' /grant 'LAB\DL-Share-Finance-RW:(OI)(CI)M' | Out-Null }
    },
    @{
        Id = 4; Title = 'All shares down'; Level = 'Easy'; Vm = 'FS01'
        Ticket = 'Nobody can open ANY share on FS01. FS01 is powered on and still answers ping.'
        Hint   = 'Shares are served by a Windows service. Which one, and is it running? Will it survive a reboot?'
        Break  = {
            param($c)
            Set-Service -Name LanmanServer -StartupType Disabled
            Stop-Service -Name LanmanServer -Force
            @{}
        }
        Test = {
            param($c, $d)
            $s = Get-Service LanmanServer
            $s.Status -eq 'Running' -and $s.StartType -eq 'Automatic'
        }
        Undo = {
            param($c, $d)
            Set-Service -Name LanmanServer -StartupType Automatic
            Start-Service -Name LanmanServer
        }
    },
    @{
        Id = 5; Title = 'File server not found'; Level = 'Medium'; Vm = 'DC01'
        Ticket = 'Users get "The network path was not found" for \\FS01. FS01 is running and its shares look fine on the server itself.'
        Hint   = 'Can clients turn the name FS01 into an address? Try Resolve-DnsName fs01.lab.local, and look at the lab.local zone on DC01.'
        Break  = {
            param($c)
            $r = Get-DnsServerResourceRecord -ZoneName $c.Domain -Name $c.FileServer -RRType A
            $ip = @($r)[0].RecordData.IPv4Address.IPAddressToString
            Remove-DnsServerResourceRecord -ZoneName $c.Domain -Name $c.FileServer -RRType A -Force
            @{ IP = $ip }
        }
        Test = {
            param($c, $d)
            [bool](Get-DnsServerResourceRecord -ZoneName $c.Domain -Name $c.FileServer -RRType A -ErrorAction SilentlyContinue)
        }
        Undo = { param($c, $d) Add-DnsServerResourceRecordA -ZoneName $c.Domain -Name $c.FileServer -IPv4Address $d.IP }
    },
    @{
        Id = 6; Title = 'New PCs get no address'; Level = 'Medium'; Vm = 'DC01'
        Ticket = 'Any PC that restarts comes back with a 169.254.x.x address and cannot reach anything. Servers with static IPs are fine.'
        Hint   = '169.254 means no DHCP answer. The DHCP service is running. Look at the scope itself: Get-DhcpServerv4Scope.'
        Break  = {
            param($c)
            $s = Get-DhcpServerv4Scope | Select-Object -First 1
            if (-not $s) { throw 'No DHCP scope found on DC01.' }
            Set-DhcpServerv4Scope -ScopeId $s.ScopeId -State InActive
            @{ Scope = $s.ScopeId.IPAddressToString }
        }
        Test = { param($c, $d) (Get-DhcpServerv4Scope -ScopeId $d.Scope).State -eq 'Active' }
        Undo = { param($c, $d) Set-DhcpServerv4Scope -ScopeId $d.Scope -State Active }
    },
    @{
        Id = 7; Title = 'Workstation policy missing'; Level = 'Medium'; Vm = 'DC01'
        Ticket = 'Workstation settings stopped applying on ADMIN01. gpupdate /force finishes without errors. The GPO itself was not edited.'
        Hint   = 'Compare gpresult /r on ADMIN01 with what you saw before. Then check the links on the Workstations OU: Get-GPInheritance.'
        Break  = {
            param($c)
            Set-GPLink -Name 'LAB-Workstation-Baseline' -Target $c.WorkstationOU -LinkEnabled No | Out-Null
            @{}
        }
        Test = {
            param($c, $d)
            $l = (Get-GPInheritance -Target $c.WorkstationOU).GpoLinks | Where-Object DisplayName -eq 'LAB-Workstation-Baseline'
            [bool]$l -and $l.Enabled
        }
        Undo = { param($c, $d) Set-GPLink -Name 'LAB-Workstation-Baseline' -Target $c.WorkstationOU -LinkEnabled Yes | Out-Null }
    },
    @{
        Id = 8; Title = 'PC lost its settings after AD cleanup'; Level = 'Easy'; Vm = 'DC01'
        Ticket = 'After "someone tidied up AD" yesterday, ADMIN01 no longer gets the workstation baseline. The GPO and its link look fine.'
        Hint   = 'A GPO linked to an OU only applies to objects inside that OU. Where is ADMIN01 now?'
        Break  = {
            param($c)
            Get-ADComputer $c.AdminPC | Move-ADObject -TargetPath $c.ComputersCN
            @{}
        }
        Test = { param($c, $d) (Get-ADComputer $c.AdminPC).DistinguishedName -like "*,$($c.WorkstationOU)" }
        Undo = { param($c, $d) Get-ADComputer $c.AdminPC | Move-ADObject -TargetPath $c.WorkstationOU }
    },
    @{
        Id = 9; Title = 'One PC cannot find the domain'; Level = 'Hard'; Vm = 'ADMIN01'
        Ticket = 'On ADMIN01 only: new domain sign-ins fail with "There are currently no logon servers available" and \\FS01 cannot be found. Every other machine is fine.'
        Hint   = 'Domain members find DCs through DNS. Which DNS server is ADMIN01 asking? ipconfig /all.'
        Break  = {
            param($c)
            $if = Get-NetAdapter | Where-Object Status -eq 'Up' | Sort-Object ifIndex | Select-Object -First 1
            $old = (Get-DnsClientServerAddress -InterfaceIndex $if.ifIndex -AddressFamily IPv4).ServerAddresses
            Set-DnsClientServerAddress -InterfaceIndex $if.ifIndex -ServerAddresses '1.1.1.1'
            Clear-DnsClientCache
            @{ Index = $if.ifIndex; Old = @($old) }
        }
        Test = {
            param($c, $d)
            $s = (Get-DnsClientServerAddress -InterfaceIndex $d.Index -AddressFamily IPv4).ServerAddresses
            (-not ($s -contains '1.1.1.1')) -and [bool](Resolve-DnsName $c.Domain -Type A -ErrorAction SilentlyContinue)
        }
        Undo = {
            param($c, $d)
            if (@($d.Old).Count -gt 0) { Set-DnsClientServerAddress -InterfaceIndex $d.Index -ServerAddresses @($d.Old) }
            else { Set-DnsClientServerAddress -InterfaceIndex $d.Index -ResetServerAddresses }
            Clear-DnsClientCache
        }
    }
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Get-LabCredential {
    if (Test-Path $CredPath) { return Import-Clixml $CredPath }
    Get-Credential -Message 'Lab admin credential (e.g. LAB\Administrator)'
}

function Invoke-InVm($vm, [scriptblock]$block, [object[]]$arguments) {
    Invoke-Command -VMName $vm -Credential $script:Cred -ScriptBlock $block -ArgumentList $arguments
}

function Get-State {
    if (Test-Path $StatePath) { Get-Content $StatePath -Raw | ConvertFrom-Json }
}

function Format-Text($text, $data) {
    if ($data) {
        foreach ($p in $data.PSObject.Properties) { $text = $text.Replace("{$($p.Name)}", "$($p.Value)") }
    }
    $text
}

function Show-Ticket($sc, $data, $started) {
    Write-Host ''
    Write-Host "  TICKET #$($sc.Id): $($sc.Title)   [$($sc.Level)]" -ForegroundColor Yellow
    Write-Host "  Opened: $started"
    Write-Host ''
    Write-Host "  $(Format-Text $sc.Ticket $data)"
    Write-Host ''
    Write-Host '  Investigate and fix it, then run: .\BreakFix.ps1 -Check' -ForegroundColor DarkGray
    Write-Host ''
}

function Assert-VmRunning($vm) {
    $v = Get-VM -Name $vm -ErrorAction SilentlyContinue
    if (-not $v) { throw "VM $vm not found on this host." }
    if ($v.State -ne 'Running') { throw "VM $vm is $($v.State). Start it first: Start-VM $vm" }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
$state = Get-State

switch ($PSCmdlet.ParameterSetName) {

    'List' {
        Write-Host "`n  Break/fix scenarios (one at a time):`n"
        $Scenarios | ForEach-Object { '  {0,2}. {1,-40} {2}' -f $_.Id, $_.Title, $_.Level }
        if ($state) { Write-Host "`n  Active now: #$($state.Id). Use -Status to see it." -ForegroundColor Yellow }
        Write-Host ''
    }

    { $_ -in 'Start', 'Random' } {
        if ($state) { throw "Scenario #$($state.Id) is still open. Fix it (-Check) or undo it (-Reset) first." }
        $sc = if ($Random) { Get-Random -InputObject $Scenarios } else { $Scenarios | Where-Object Id -eq $Scenario }
        if (-not $sc) { throw "No scenario $Scenario. Use -List." }

        $needed = @($sc.Vm, $Config.DC) | Select-Object -Unique
        $needed | ForEach-Object { Assert-VmRunning $_ }
        $script:Cred = Get-LabCredential

        $answer = Read-Host "Take a checkpoint of $($sc.Vm) first? (recommended) [Y/n]"
        if ($answer -notmatch '^[nN]') {
            Checkpoint-VM -Name $sc.Vm -SnapshotName ("{0:yyyy-MM-dd HHmm} before breakfix" -f (Get-Date))
            Write-Host "  Checkpoint taken." -ForegroundColor DarkGray
        }

        $data = Invoke-InVm $sc.Vm $sc.Break @($Config)
        $started = Get-Date -Format 'yyyy-MM-dd HH:mm'
        [pscustomobject]@{ Id = $sc.Id; Started = $started; Data = $data } |
            ConvertTo-Json -Depth 4 | Set-Content $StatePath
        Show-Ticket $sc (Get-State).Data $started
    }

    'Status' {
        if (-not $state) { Write-Host 'No scenario running. Start one with -Random.'; break }
        $sc = $Scenarios | Where-Object Id -eq $state.Id
        Show-Ticket $sc $state.Data $state.Started
    }

    'Hint' {
        if (-not $state) { Write-Host 'No scenario running.'; break }
        $sc = $Scenarios | Where-Object Id -eq $state.Id
        Write-Host "`n  Hint: $(Format-Text $sc.Hint $state.Data)`n" -ForegroundColor Cyan
    }

    'Check' {
        if (-not $state) { Write-Host 'No scenario running.'; break }
        $sc = $Scenarios | Where-Object Id -eq $state.Id
        Assert-VmRunning $sc.Vm
        $script:Cred = Get-LabCredential
        $ok = Invoke-InVm $sc.Vm $sc.Test @($Config, $state.Data)
        if ($ok) {
            $mins = [int]((Get-Date) - [datetime]$state.Started).TotalMinutes
            Write-Host "`n  FIXED. Ticket #$($sc.Id) closed in $mins minutes." -ForegroundColor Green
            Write-Host '  Now write it up: symptom, cause, fix, prevention (see RUNBOOKS.md template).' -ForegroundColor DarkGray
            [pscustomobject]@{ Date = Get-Date -Format 'yyyy-MM-dd'; Id = $sc.Id; Title = $sc.Title; Minutes = $mins; Result = 'Fixed' } |
                Export-Csv $HistoryPath -Append -NoTypeInformation
            Remove-Item $StatePath
        }
        else {
            Write-Host "`n  Not fixed yet. Keep going, or try -Hint.`n" -ForegroundColor Red
        }
    }

    'Reset' {
        if (-not $state) { Write-Host 'No scenario running.'; break }
        $sc = $Scenarios | Where-Object Id -eq $state.Id
        Assert-VmRunning $sc.Vm
        $script:Cred = Get-LabCredential
        Invoke-InVm $sc.Vm $sc.Undo @($Config, $state.Data)
        [pscustomobject]@{ Date = Get-Date -Format 'yyyy-MM-dd'; Id = $sc.Id; Title = $sc.Title; Minutes = ''; Result = 'Reset' } |
            Export-Csv $HistoryPath -Append -NoTypeInformation
        Remove-Item $StatePath
        Write-Host "`n  Scenario #$($sc.Id) undone. Read its runbook in RUNBOOKS.md to see what happened.`n" -ForegroundColor Yellow
    }
}
