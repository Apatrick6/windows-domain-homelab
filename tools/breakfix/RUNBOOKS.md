# Break/Fix Runbooks (spoilers)

Read a runbook **after** you fix a ticket, or after `-Reset`. Each one is written the way a real runbook is: symptom, investigation, cause, fix, prevention. Copy the template at the bottom for your own write-ups; they make strong portfolio pieces.

---

## 1. User cannot sign in (Easy)

**Symptom:** One user can't sign in anywhere. Password is right; the account isn't locked or disabled.

**Investigate**
```powershell
Get-ADUser jsmith -Properties Enabled, LockedOut, AccountExpirationDate, PasswordExpired, PasswordLastSet
```
**Cause:** `AccountExpirationDate` is in the past. Expired accounts are refused at sign-in even with a correct password. Common with contractor accounts.

**Fix**
```powershell
Clear-ADAccountExpiration jsmith        # or Set-ADAccountExpiration jsmith -DateTime <new date>
```
**Prevent:** A weekly report of accounts expiring in the next 14 days:
`Search-ADAccount -AccountExpiring -TimeSpan 14.00:00:00`

---

## 2. Whole department denied (Medium)

**Symptom:** Every HR user is denied on `\\FS01\HR`; other departments work.

**Investigate:** Walk the AGDLP chain: user → global group → domain local group → permission.
```powershell
Get-ADPrincipalGroupMembership jsmith | Select-Object Name   # user is in GG-HR?
Get-ADGroupMember DL-Share-HR-RW                              # GG-HR is in the DL group?
```
**Cause:** `GG-HR` was removed from `DL-Share-HR-RW`, which breaks the chain for the whole department at once.

**Fix**
```powershell
Add-ADGroupMember DL-Share-HR-RW -Members GG-HR
```
Users must **sign out and back in** (or reboot) to get a new token with the group. `whoami /groups` shows what their token holds right now.

**Prevent:** Turn on AD Recycle Bin and audit group membership changes (event ID 4729/4733 for removals). Alert on changes to `DL-Share-*` groups.

---

## 3. Finance share locked out (Medium)

**Symptom:** Finance users denied on `\\FS01\Finance`; their AD groups are correct.

**Investigate** (on FS01)
```powershell
Get-SmbShareAccess Finance                                   # share level: still Authenticated Users Full
(Get-Acl C:\Shares\Finance).Access | Format-Table IdentityReference, FileSystemRights
```
**Cause:** The NTFS entry for `LAB\DL-Share-Finance-RW` was removed from the folder. Effective access is the most restrictive of share + NTFS, so NTFS alone can lock people out.

**Fix**
```powershell
icacls C:\Shares\Finance /grant "LAB\DL-Share-Finance-RW:(OI)(CI)M"
```
`(OI)(CI)` = applies to files and subfolders; `M` = Modify.

**Prevent:** Back up ACLs: `icacls C:\Shares /save C:\Lab\acl-backup.txt /T`; restore with `icacls C:\ /restore C:\Lab\acl-backup.txt`. Audit permission changes on file servers.

---

## 4. All shares down (Easy)

**Symptom:** No share on FS01 opens; FS01 pings.

**Investigate** (on FS01)
```powershell
Get-Service LanmanServer | Select-Object Name, Status, StartType
Test-NetConnection FS01 -Port 445     # from another machine: SMB port closed?
```
**Cause:** The **Server** service (`LanmanServer`), which serves SMB shares, was stopped and set to Disabled.

**Fix**
```powershell
Set-Service LanmanServer -StartupType Automatic
Start-Service LanmanServer
```
Setting it to Automatic matters: just starting it would fail again on the next reboot.

**Prevent:** Monitor critical services; event ID 7036/7040 records service state and start-type changes.

---

## 5. File server not found (Medium)

**Symptom:** "The network path was not found" for `\\FS01`; FS01 itself is fine.

**Investigate**
```powershell
Resolve-DnsName fs01.lab.local                                 # from a client: fails
Get-DnsServerResourceRecord -ZoneName lab.local -Name FS01     # on DC01: no A record
Test-NetConnection <FS01 IP> -Port 445                         # by IP: works
```
**Cause:** FS01's DNS **A record** was deleted. Name resolution fails, so everything that uses the name fails, while the IP still works.

**Fix** (either)
```powershell
ipconfig /registerdns                                            # on FS01: re-registers itself
Add-DnsServerResourceRecordA -ZoneName lab.local -Name FS01 -IPv4Address <FS01 IP>   # on DC01
```
Then `ipconfig /flushdns` on clients, which may have cached the failed lookup.

**Prevent:** Protect important records from accidental deletion; servers re-register on reboot and every 24 hours.

---

## 6. New PCs get no address (Medium)

**Symptom:** Restarted PCs come back with `169.254.x.x` (APIPA); static servers fine.

**Investigate** (on DC01)
```powershell
Get-Service DHCPServer
Get-DhcpServerv4Scope | Select-Object ScopeId, State, StartRange, EndRange
Get-DhcpServerv4ScopeStatistics                   # also check the scope isn't full
```
**Cause:** The DHCP scope was set to **Inactive**. The service runs but hands out nothing.

**Fix**
```powershell
Set-DhcpServerv4Scope -ScopeId <scope> -State Active
ipconfig /renew                                   # on the client
```
**Prevent:** Alert on scope state and on scopes over 80% used. Consider DHCP failover with a second server.

---

## 7. Workstation policy missing (Medium)

**Symptom:** Workstation settings stopped applying; `gpupdate` shows no errors.

**Investigate**
```powershell
gpresult /r /scope computer                                       # on ADMIN01: baseline not listed
Get-GPInheritance -Target "OU=Workstations,OU=LabCorp,DC=lab,DC=local" |
    Select-Object -ExpandProperty GpoLinks                         # Enabled = False
```
**Cause:** The GPO **link** on the Workstations OU was disabled. The GPO itself is untouched, which is why it looks fine in GPMC at first glance.

**Fix**
```powershell
Set-GPLink -Name LAB-Workstation-Baseline -Target "OU=Workstations,OU=LabCorp,DC=lab,DC=local" -LinkEnabled Yes
gpupdate /force                                                    # on ADMIN01
```
**Prevent:** Back up GPOs and links regularly (`Backup-GPO -All`); review link changes in change control.

---

## 8. PC lost its settings after AD cleanup (Easy)

**Symptom:** One PC lost its workstation baseline; the GPO and link are fine.

**Investigate**
```powershell
Get-ADComputer ADMIN01 | Select-Object DistinguishedName    # now in CN=Computers
```
**Cause:** ADMIN01 was moved out of the Workstations OU into the default `Computers` container, where no GPO is linked. GPOs linked to an OU only apply to objects inside it.

**Fix**
```powershell
Get-ADComputer ADMIN01 | Move-ADObject -TargetPath "OU=Workstations,OU=LabCorp,DC=lab,DC=local"
gpupdate /force                                             # on ADMIN01
```
**Prevent:** `redircmp` so new computers land in the right OU, and enable "Protect from accidental deletion" on OUs.

---

## 9. One PC cannot find the domain (Hard)

**Symptom:** On one PC: "no logon servers available" for new sign-ins, `\\FS01` not found. Cached sign-ins may still work, which hides the problem.

**Investigate** (on ADMIN01, sign in with a cached account or local admin)
```powershell
ipconfig /all                              # DNS Servers: 1.1.1.1, not DC01
nltest /dsgetdc:lab.local                  # fails: can't locate a DC
Resolve-DnsName _ldap._tcp.dc._msdcs.lab.local -Type SRV
```
**Cause:** The PC's DNS server was changed to a public resolver. Domain members find domain controllers through DNS SRV records that only DC01's DNS has.

**Fix**
```powershell
Set-DnsClientServerAddress -InterfaceAlias Ethernet -ServerAddresses <DC01 IP>
ipconfig /flushdns
nltest /dsgetdc:lab.local                  # now succeeds
```
**Prevent:** Hand out DNS through DHCP (option 006) instead of setting it by hand; never point domain members at public DNS. DC01 forwards outside lookups instead.

---

## Write-up template (copy for each drill)

```markdown
## <Ticket title>
**Date / time to fix:** 
**Symptom (what the user reported):** 
**Investigation (commands + what each showed):** 
**Root cause:** 
**Fix:** 
**Verification:** 
**Prevention:** 
**What I'd do faster next time:** 
```
