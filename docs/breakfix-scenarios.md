# Break/fix scenarios

For each one: take a checkpoint, cause the problem, diagnose it **without** looking at how you caused it, fix it, then write a post-mortem in `docs/changelog.md` using the template at the bottom.

| # | Scenario | How to cause it | Skills practiced |
|---|---|---|---|
| 1 | Accidentally deleted user | `Remove-ADUser jokafor` after disabling OU protection if needed | AD Recycle Bin: `Get-ADObject -IncludeDeletedObjects`, `Restore-ADObject` |
| 2 | Accidentally deleted OU | Remove protection on an OU, delete it | Recycle Bin restore order, recreate protection |
| 3 | Clients cannot find the domain | Change DC01's DNS address on a client, or stop the DNS service | DNS troubleshooting, `nslookup`, `Resolve-DnsName`, SRV records |
| 4 | Kerberos failures from clock skew | Set CL01's time 15 minutes off with `Set-Date`, disable time sync | `w32tm`, Event Viewer, Kerberos basics |
| 5 | Account lockouts | Fail logons repeatedly against `amorgan` | Event ID 4740 and 4625, `Unlock-ADAccount`, lockout policy |
| 6 | Bad GPO breaks clients | Set an invalid or too-strict value in a GPO linked to Workstations | `gpresult /r`, `gpupdate /force`, GPO modeling, rollback |
| 7 | Clients stop getting addresses | Deauthorize DHCP or deactivate the scope | DHCP authorization, scope settings |
| 8 | Share permission problem | Remove a group from `DL-Share-Finance-RW` | Effective access, group nesting, access-based enumeration |
| 9 | Domain controller will not boot or is lost | Restore from backup or rebuild DC01 from the repo | DSRM, authoritative restore concepts, rebuild from code |
| 10 | Stale and risky accounts | Add a user to Domain Admins, leave one inactive | `20-New-LabAuditReport.ps1`, privileged access review |

## Post-mortem template

```
### YYYY-MM-DD: <short title>
- Symptom:
- How I diagnosed it (tools, logs, event IDs):
- Root cause:
- Fix:
- Prevention / monitoring I would add:
- Time to resolve:
```

Keep these. In an interview, "here is something I broke, how I found it, and what I changed" is a strong answer.
