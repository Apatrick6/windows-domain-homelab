# Changelog and lab notes

Newest first. Each entry records what I did, what broke, and how I fixed it.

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
