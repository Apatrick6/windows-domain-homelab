# Windows Domain Homelab

A scripted, rebuildable Windows Server / Active Directory lab on Hyper-V, built to practice and show systems administration and security-compliance skills. Everything in it is fictional ("LabCorp"). No real organization, system, or classified data is used or referenced.

## What it builds

| Layer | What you get |
|---|---|
| Identity | `lab.local` forest, OU tree, 15 users from CSV, department groups (global and domain local), AD Recycle Bin |
| Policy | Domain password and lockout policy, workstation and server baseline GPOs |
| Services | DHCP, DNS with forwarder, department file shares with access-based enumeration |
| Operations | Checkpoints, health check, offboarding script, AD account audit report |

Machines: DC01 (AD DS, DNS, DHCP), FS01 (department file shares), ADMIN01 (Windows 11 admin workstation with RSAT), CL01 (Windows 11 client for GPO tests). All on an internal Hyper-V network (192.168.50.0/24) with NAT to the internet.

## Requirements

- Windows 11 Pro (or Enterprise) with Hyper-V, 32 GB RAM recommended (16 GB is tight), 200 GB or more free on the VM drive
- BIOS: SVM Mode (AMD) or VT-x (Intel) enabled, plus fTPM or TPM for Windows 11 VMs
- ISOs from the Microsoft Evaluation Center: Windows Server 2022 and Windows 11 Enterprise
- PowerShell 5.1 or 7

## Safety and scope

- No secrets in the repo. Passwords are typed at a prompt and never saved.
- Isolated lab. The network is internal with NAT outbound only.
- Evaluation licenses last 180 days. Rebuild from the scripts when they expire.
- Not production code. Nothing from a real or classified environment is included.

## Status

Built and run on a Hyper-V host (Ryzen 5 4600G, 16 GB RAM in practice): DC01, FS01, and ADMIN01 are deployed, domain-joined, and the health check reports all checks passing. CL01 is planned for when more RAM is available. Break/fix post-mortems go in docs/changelog.md.

## Verified

Each layer was tested after it was built, not assumed to work. Full commands and output are in [docs/verification.md](docs/verification.md).

| Check | Result |
|---|---|
| GPO links | Server baseline on the Servers OU, workstation baseline on the Workstations OU, all enabled, none enforced |
| GPOs applying (`gpresult`) | LAB-Server-Baseline on FS01, LAB-Workstation-Baseline on ADMIN01 |
| Share access model (AGDLP) | Each `DL-Share-*-RW` group holds only its `GG-*` group; NTFS grants Modify to the DL group, inheritance off |
| Real-user test | HR user can open and write to `\\FS01\HR` and is denied on `\\FS01\Finance` |
| Remote administration | RSAT on ADMIN01 manages AD, GPO, DNS and DHCP without signing in to DC01 |
| Reverse DNS | `192.168.50.0/24` zone added; `192.168.50.10` resolves to DC01.lab.local |

## Tools

| Tool | What it does |
|---|---|
| [tools/breakfix](tools/breakfix) | Automated drills: breaks one of 9 things on purpose, gives a help-desk ticket, checks the fix, logs time to resolve, and can undo itself |
| [tools/jarvis](tools/jarvis) | AI chat assistant for the lab: answers plain-English questions by running allow-listed PowerShell tools over PowerShell Direct; any change (start/stop VM, checkpoint) needs a typed `yes` |

## Next phases

1. Microsoft Entra Connect or Cloud Sync to a Microsoft 365 developer tenant, with MFA and Conditional Access
2. DISA STIG GPO import and measured before and after results
3. Wazuh or Splunk Free for central logging
4. Backups and a tested restore, then break/fix scenarios
5. Intune enrollment, Linux and Ansible, and AD Certificate Services

## License

MIT.
