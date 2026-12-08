# Scripts

Numbered in build order. Every script reads `config\lab.psd1`, so names, addresses and sizes live in one place. Scripts that make changes support `-WhatIf`; run that first.

## Host (elevated PowerShell on the Hyper-V host)

| Script | What it does |
|---|---|
| `00-Test-HostReadiness.ps1` | Checks that the host is ready: virtualization, Hyper-V, RAM, disk, ISOs (read-only) |
| `01-New-LabNetwork.ps1` | Creates the internal LabNet switch and a NAT for outbound updates |
| `02-New-LabVM.ps1` | Creates the lab VMs defined in the config (memory, CPU, disk, TPM for Windows 11) |
| `03-Invoke-LabCheckpoint.ps1` | Creates, lists or restores checkpoints across all lab VMs |
| `04-Copy-LabFiles.ps1` | Copies scripts, config and data into a running VM over PowerShell Direct |

## Build (inside the VMs)

| Script | Run on | What it does |
|---|---|---|
| `10-Initialize-Server.ps1` | Each VM | First-boot setup: computer name, static IP if configured, DNS, time zone |
| `11-Install-DomainController.ps1` | DC01 | Installs AD DS and DNS and creates the `lab.local` forest (DSRM password prompted) |
| `12-Configure-DhcpDns.ps1` | DC01 | Installs and authorizes DHCP, creates the scope, sets the DNS forwarder |
| `13-Initialize-ADStructure.ps1` | DC01 | OUs, AGDLP groups, users from `data\users.csv`, AD Recycle Bin |
| `14-New-BaselineGPOs.ps1` | DC01 | Domain password and lockout policy, server and workstation baseline GPOs |
| `15-Join-Domain.ps1` | Member machines | Joins the domain and places the computer in the correct OU |
| `16-Configure-FileServer.ps1` | FS01 | Department shares: inheritance off, DL group Modify, access-based enumeration |

## Operations (DC01, or ADMIN01 with RSAT)

| Script | What it does |
|---|---|
| `20-New-LabAuditReport.ps1` | Account audit to CSV and HTML: inactive, never logged on, non-expiring passwords, disabled users still in groups, privileged group members (read-only) |
| `21-Invoke-UserOffboarding.ps1` | Disables a user, removes group memberships, records the date, moves them to the Disabled OU |
| `22-Test-LabHealth.ps1` | PASS/FAIL health check: DNS, reachability, DC discovery, SYSVOL/NETLOGON, AD services, replication, time (read-only) |
