# Verification Log

Each part of the lab was checked after it was built. Commands are shown with what they proved.

## Group Policy (verified 2026-12-06)

```powershell
Get-GPO -All | Select-Object DisplayName, GpoStatus
```
Four GPOs, all `AllSettingsEnabled`: Default Domain Policy, Default Domain Controllers Policy, LAB-Workstation-Baseline, LAB-Server-Baseline.

```powershell
Get-ADOrganizationalUnit -Filter * | ForEach-Object {
    (Get-GPInheritance -Target $_.DistinguishedName).GpoLinks |
        Select-Object @{n='OU';e={$_.Target}}, DisplayName, Enabled, Enforced
}
```

| OU | GPO | Enabled | Enforced |
| --- | --- | --- | --- |
| Domain Controllers | Default Domain Controllers Policy | True | False |
| Workstations | LAB-Workstation-Baseline | True | False |
| Servers | LAB-Server-Baseline | True | False |

Default Domain Policy is linked at the domain root.

```powershell
Get-ADComputer -Filter * | Select-Object Name, DistinguishedName
```
DC01 in Domain Controllers, FS01 in `OU=Servers,OU=LabCorp`, ADMIN01 in `OU=Workstations,OU=LabCorp`.

```powershell
gpupdate /force; gpresult /r /scope computer
```
- **FS01:** applied LAB-Server-Baseline + Default Domain Policy, from DC01.lab.local.
- **ADMIN01:** applied LAB-Workstation-Baseline + Default Domain Policy, from DC01.lab.local.

## File shares and AGDLP (verified 2026-12-06)

**Share permissions** (FS01, `Get-SmbShareAccess`): Finance, HR, IT, Operations and Security each grant `Authenticated Users: Full`. NTFS does the restricting.

**NTFS permissions** (`(Get-Acl C:\Shares\<name>).Access`), same on all five folders:

| Identity | Rights | Inherited |
| --- | --- | --- |
| NT AUTHORITY\SYSTEM | FullControl | False |
| BUILTIN\Administrators | FullControl | False |
| LAB\DL-Share-<Dept>-RW | Modify, Synchronize | False |

**Group nesting** (`Get-ADGroupMember` on each DL group):

| Domain local group | Member |
| --- | --- |
| DL-Share-Finance-RW | GG-Finance |
| DL-Share-HR-RW | GG-HR |
| DL-Share-IT-RW | GG-IT |
| DL-Share-Operations-RW | GG-Operations |
| DL-Share-Security-RW | GG-Security |

**Real-user test** (signed in to ADMIN01 as an HR user): `whoami /groups` showed GG-HR and DL-Share-HR-RW; the user could open and create a file in `\\FS01\HR` and was denied on `\\FS01\Finance`.

## Remote administration from ADMIN01 (verified 2026-12-07)

RSAT installed with `Add-WindowsCapability` (AD DS, Group Policy, DNS, DHCP tools). Checks run from ADMIN01:

| Command | Result |
| --- | --- |
| `Get-ADUser -Filter * \| Measure-Object` | 18 users |
| `Get-GPO -All` | 4 GPOs listed |
| `Get-DnsServerZone -ComputerName DC01` | `lab.local`, `_msdcs.lab.local` + defaults |
| `Get-DhcpServerv4Scope -ComputerName DC01` | Scope 192.168.50.0, Active |

ADMIN01 was given a temporary adapter on the Hyper-V Default Switch for the download, then it was removed.

## Reverse DNS (added 2026-12-07)

```powershell
Add-DnsServerPrimaryZone -ComputerName DC01 -NetworkId "192.168.50.0/24" -ReplicationScope Domain
ipconfig /registerdns                                   # on ADMIN01
Invoke-Command -ComputerName DC01 { ipconfig /registerdns }
Resolve-DnsName 192.168.50.10
```
Result: `10.50.168.192.in-addr.arpa  PTR  DC01.lab.local`.
