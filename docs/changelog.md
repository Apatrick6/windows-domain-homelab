# Changelog and lab notes

Newest first. Each entry records what I did, what broke, and how I fixed it.

## 2026-12-12: Scaled the lab to 500 users across 10 departments
- Goal: Make the lab look like a mid-sized company so break/fix practice is more realistic.
- What I did: Generated a fictional 500-user roster (`data/users-500.csv`) covering IT, HR, Finance, Operations, Security, Sales, Legal, Engineering, Marketing and Support. Added the five new departments to `config/lab.psd1`. Took a checkpoint on DC01 and FS01 first. Ran `13-Initialize-ADStructure.ps1 -UserCsv ..\data\users-500.csv` with `-WhatIf` to preview, then for real. Ran `16-Configure-FileServer.ps1` on FS01 to create the new department shares.
- Verification: 500 users in the Users OU and 90 members in GG-Sales. Ten department shares on FS01. Health check passed.
- Notes: The dry run prints "in place" even with `-WhatIf`, so I read the planned changes before running it for real. Script 13 skips existing users, so the original 15 were unchanged. All names are fictional.
- Next: Add more fault types to the random drill (GPO, time skew, stale DNS records, share/NTFS conflicts).

## 2026-12-12: Health check failed on FS01 (Public firewall profile)
- Symptom: `22-Test-LabHealth.ps1` reported "FS01 reachable: FAIL" while every other check on DC01 passed. From DC01, `Test-Connection` to FS01 and to the host gateway (192.168.50.1) failed with "Error due to lack of resources".
- How I diagnosed it: worked from the bottom up and ruled out each layer.
  - DC01: `ipconfig /all` showed the correct address, mask, gateway and DNS, and DC01 could ping itself.
  - Host: `Get-VMSwitch`, `Get-VMNetworkAdapter`, `Get-NetAdapter`, `Get-NetIPAddress` and `Get-NetNat` showed LabNet attached to both VMs, the host adapter up with 192.168.50.1, and LabNAT active.
  - FS01: `ipconfig /all` showed 192.168.50.20 with DNS 192.168.50.10, and `Test-NetConnection 192.168.50.10` succeeded from FS01. `Get-NetConnectionProfile` showed `NetworkCategory: Public`.
- Root cause: FS01 was classified as a Public network, so its firewall blocked inbound ping and the health check reported it as unreachable even though the server was up. This can happen when a member server starts before it can reach the domain controller.
- Fix: restarted FS01's network connection so Windows re-detected the domain network, then re-ran the health check, which passed. Restarting the Network Location Awareness service failed because other services depend on it, so I did not use that route.
- Prevention / monitoring I would add: start DC01 and let it finish booting before member servers; add a check for `NetworkCategory` to the health check; in production, monitor member servers for the wrong firewall profile.
- Time to resolve: about 35 minutes.

## 2026-12-07: Break/fix 2, HR department denied on \\FS01\HR
- Symptom: every HR user got "Access is denied" on \\FS01\HR. Finance, IT, Operations and Security could open their shares. Users reported that nobody had changed the share.
- How I diagnosed it: scoped it first. All of HR failing while every other department worked pointed to something specific to HR's access path, not FS01, the network or a single account. Then I checked each layer of the AGDLP chain from ADMIN01 using RSAT and remoting:
  - Share permission (Invoke-Command -ComputerName FS01 { Get-SmbShareAccess HR }): unchanged, Authenticated Users Full.
  - NTFS (Get-Acl C:\Shares\HR): unchanged, LAB\DL-Share-HR-RW Modify.
  - Groups: Get-ADGroupMember GG-HR still listed both HR users, but Get-ADGroupMember DL-Share-HR-RW returned nothing.
- Root cause: GG-HR had been removed from DL-Share-HR-RW, which broke the link between the HR users and the NTFS permission for the whole department at once.
- Fix: Add-ADGroupMember -Identity DL-Share-HR-RW -Members GG-HR. Confirmed with Get-ADGroupMember. Affected users must sign out and back in to get a new access token that includes the group.
- What I considered and rejected: adding an HR user straight to DL-Share-HR-RW. It would have fixed one person, left the rest of HR denied, and broken the AGDLP design by putting a user account directly in a resource group.
- Prevention / monitoring I would add: audit security group membership changes and alert on event 4733 (member removed from a security-enabled local group) for DL-Share-* groups; limit who can modify resource groups; review group nesting in the monthly audit report.
- Time to resolve: about 15 minutes of hands-on troubleshooting.

## 2026-12-07: RSAT on ADMIN01 and reverse DNS
- Goal: manage the domain from the admin workstation instead of signing in to DC01.
- Steps taken: added a temporary Hyper-V Default Switch adapter to ADMIN01, installed the AD DS, Group Policy, DNS and DHCP RSAT tools over PowerShell Direct with Add-WindowsCapability, confirmed each tool against DC01, then removed the temporary adapter.
- Found: DNS had no reverse lookup zone for 192.168.50.0/24, so IP-to-name lookups failed.
- Fix: Add-DnsServerPrimaryZone -NetworkId 192.168.50.0/24 -ReplicationScope Domain, then ipconfig /registerdns on ADMIN01 and on DC01 (through Invoke-Command -ComputerName).
- Problems and fixes:
  - Pasting into the VM console does not work in a basic Hyper-V session. Used PowerShell Direct (Enter-PSSession -VMName) from the host instead.
  - Lesson: LabNet already has NAT through the host (config/lab.psd1), so the temporary adapter probably wasn't needed. Next time, test with Test-NetConnection first.
  - Invoke-Command -VMName failed inside ADMIN01 ("Hyper-V module not available"): -VMName only works on the Hyper-V host. Used -ComputerName (WinRM) from ADMIN01.
- Result: Resolve-DnsName 192.168.50.10 returns DC01.lab.local. Details in docs/verification.md.

## 2026-12-06: Verified GPOs and file share permissions
- Goal: prove scripts 14 and 16 did what they were meant to.
- Checks: Get-GPInheritance on every OU, Get-ADComputer to confirm OU placement, gpresult /r /scope computer on FS01 and ADMIN01, Get-SmbShareAccess and Get-Acl on every share, Get-ADGroupMember on each DL-Share group.
- Real-user test: signed in to ADMIN01 as an HR user; whoami /groups showed GG-HR and DL-Share-HR-RW; could write to \\FS01\HR and was denied on \\FS01\Finance.
- Result: all GPOs apply where intended and the AGDLP chain works end to end. Details in docs/verification.md.

## 2026-12-06: Break/fix 1, restored a deleted AD user
- Symptom: a user account could not be found in Active Directory after deletion.
- How I diagnosed it: searched deleted objects with Get-ADObject -IncludeDeletedObjects; confirmed who deleted the account and when from Security event 4726 on the domain controller.
- Root cause: account deleted (simulated).
- Fix: Restore-ADObject from the AD Recycle Bin; verified OU placement and group memberships with Get-ADUser -Properties MemberOf.
- Prevention / monitoring I would add: enable protection from accidental deletion on OUs, limit delete rights, alert on event 4726.

## 2026-12-05: First full build of the lab
- Goal: build DC01, FS01, and ADMIN01 on a single Hyper-V host and prove the domain works.
- Steps taken: configured the host (BIOS virtualization, Hyper-V), created the internal network and NAT, built DC01 and promoted it to a domain controller for lab.local, configured DHCP, DNS, OUs, groups, users, and baseline GPOs, built FS01 (department shares with NTFS/SMB permissions), built ADMIN01 (Windows 11 with RSAT), and ran the health check.
- Problems and fixes:
  - Windows install crashed with MEMORY_MANAGEMENT and PAGE_FAULT_IN_NONPAGED_AREA stop codes. Tested RAM sticks one at a time, found one faulty stick, and ran on the good one (16 GB).
  - ISO files saved as .iso.iso because of a hidden file extension. Fixed with Rename-Item.
  - Windows 11 needs 4 GB startup memory to install. Set 4 GB for the install, then lowered it with Set-VMMemory.
  - The health check replication test used the wrong cmdlet pattern. Fixed to count failures from Get-ADReplicationFailure.
- Result: 22-Test-LabHealth.ps1 reports all checks passing.
