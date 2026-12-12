# Break/fix catalog

Target: 40 to 50 scenarios. Status: **Done** means practiced in the lab and documented. **Built** means added to `23-Invoke-RandomDrill.ps1` but not practiced yet. **Planned** means not built yet.

| # | Area | Scenario | First check | Status |
|---|---|---|---|---|
| 1 | Accounts | User removed from department group | `Get-ADPrincipalGroupMembership` | Done |
| 2 | Accounts | User account disabled | `Get-ADUser -Properties Enabled` | Done |
| 3 | Accounts | Account locked out (4740) | `Get-ADUser -Properties LockedOut` | Built |
| 4 | Accounts | Password expired | `PasswordExpired`, `PasswordLastSet` | Planned |
| 5 | Accounts | User in the wrong OU | `Get-ADUser` DistinguishedName | Built |
| 6 | Accounts | Contractor account expired | `Get-ADUser -Properties AccountExpirationDate` | Built |
| 7 | Accounts | Stale computer account (secure channel broken) | `Test-ComputerSecureChannel` | Built |
| 8 | Accounts | Deleted user restored from the Recycle Bin | `Get-ADObject -IncludeDeletedObjects` | Done |
| 9 | Access | Share permission loss (HR denied) | Share and NTFS permissions | Done |
| 10 | Access | NTFS and share permissions conflict | `Get-SmbShareAccess`, `Get-Acl` | Planned |
| 11 | Access | Inheritance broken on a folder | `Get-Acl` | Planned |
| 12 | Access | Nested group loop | `Get-ADGroupMember -Recursive` | Planned |
| 13 | Access | User in two conflicting groups (deny wins) | effective access | Planned |
| 14 | Access | Admin tier account used on the wrong tier | event 4624 logon type | Planned |
| 15 | Network | DNS service stopped | `Get-Service DNS`, `nslookup` | Done |
| 16 | Network | DHCP scope deactivated | `Get-DhcpServerv4Scope` | Done |
| 17 | Network | Firewall profile set to Public (FS01) | `Get-NetConnectionProfile` | Done |
| 18 | Network | Wrong default gateway | `ipconfig /all` | Built |
| 19 | Network | Stale or missing DNS record | `Resolve-DnsName`, `Get-DnsServerResourceRecord` | Built |
| 20 | Network | Client uses the wrong DNS server | `ipconfig /all` | Planned |
| 21 | Network | DHCP lease pool exhausted | `Get-DhcpServerv4ScopeStatistics` | Planned |
| 22 | Network | Reverse lookup zone missing | `nslookup <ip>` | Done |
| 23 | Replication | DC02 out of sync | `repadmin /replsummary` | Planned |
| 24 | Replication | Time skew breaks Kerberos | `w32tm /query /status` | Built |
| 25 | Replication | SYSVOL not replicating | `dcdiag /test:sysvolcheck` | Planned |
| 26 | Replication | Site subnet missing, client in the wrong site | `nltest /dsgetsite` | Planned |
| 27 | Replication | FSMO role holder offline | `netdom query fsmo` | Planned |
| 28 | GPO | GPO not applying (link disabled) | `gpresult /r`, `Get-GPInheritance` | Built |
| 29 | GPO | GPO linked to the wrong OU | `Get-GPInheritance` | Planned |
| 30 | GPO | Security filtering blocks the policy | `Get-GPPermission` | Built |
| 31 | GPO | WMI filter excludes the machine | `Get-GPO` WmiFilter | Planned |
| 32 | GPO | Loopback processing missing | `gpresult /h` | Planned |
| 33 | GPO | Block inheritance on an OU | `Get-GPInheritance` | Planned |
| 34 | GPO | Verified GPOs applying (servers, workstations) | `gpresult /r` | Done |
| 35 | Security | Brute-force flood of 4625 events | Event Viewer, `Get-WinEvent` | Planned |
| 36 | Security | Rogue account added to Domain Admins (4728) | `Get-ADGroupMember "Domain Admins"` | Built |
| 37 | Security | Audit log cleared (1102) | `Get-WinEvent -Id 1102` | Built |
| 38 | Security | Service account password never expires finding | `Get-ADUser -Properties PasswordNeverExpires` | Built |
| 39 | Security | Offboarding done wrong (account still active) | `21-Invoke-UserOffboarding.ps1` report | Done |
| 40 | Linux | LNX01 SSH key rejected | `ssh -v`, `authorized_keys` permissions | Planned |
| 41 | Linux | sssd stopped, domain logins fail | `systemctl status sssd` | Planned |
| 42 | Linux | Clock drift breaks the domain join | `chronyc tracking` | Planned |
| 43 | Linux | Disk full | `df -h` | Planned |
| 44 | Linux | DNS settings wrong on LNX01 | `resolvectl status` | Planned |
| 45 | Backup | Restore a deleted file from a shadow copy or backup | `vssadmin list shadows` | Planned |
| 46 | Network | DNS forwarder wrong (internal works, internet does not) | `Get-DnsServerForwarder`, `nslookup` | Built |
| 47 | Accounts | Logon hours set to never | `Get-ADUser -Properties LogonHours` | Built |
| 48 | Accounts | Account restricted to one workstation | `Get-ADUser -Properties LogonWorkstations` | Built |
| 49 | Accounts | Contractor expiry date cleared (IAM finding) | `Get-ADUser -Properties AccountExpirationDate` | Built |
| 50 | Accounts | Service account disabled, job fails | `Get-ADUser -Properties Enabled`, event 4725 | Built |
| 51 | Accounts | Computer account moved to the wrong OU | `Get-ADComputer`, `gpresult /r` | Built |
| 52 | Access | Department group removed from the share group (AGDLP chain broken) | `Get-ADGroupMember DL-Share-<Dept>-RW` | Built |
| 53 | Access | User added to a group they should not be in | `Get-ADPrincipalGroupMembership`, event 4728 | Built |
| 54 | Network | DHCP pool fully excluded | `Get-DhcpServerv4ExclusionRange` | Built |
| 55 | Network | DHCP hands out the wrong DNS server | `ipconfig /all`, `Get-DhcpServerv4OptionValue -OptionId 6` | Built |
| 56 | Network | DNS dynamic updates turned off | `Get-DnsServerZone` DynamicUpdate | Built |
| 57 | GPO | GPO link removed from the OU | `Get-GPInheritance` | Built |
| 58 | Security | Password spray under the lockout threshold | `Get-WinEvent` 4625 and 4771 | Built |

Each scenario gets a changelog entry with the symptom, how I diagnosed it, the root cause, the fix, and the prevention.
