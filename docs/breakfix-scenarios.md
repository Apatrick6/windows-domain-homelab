# Break/fix scenarios

For each one: take a checkpoint, cause the problem, diagnose it without looking at how you caused it, fix it, then write a post-mortem in docs/changelog.md using the template at the bottom.

For drills you don't set up yourself, [tools/breakfix](../tools/breakfix) breaks one of 9 things at random, hands you a ticket, checks your fix and logs your time.

| # | Scenario | How to cause it | Skills practiced |
|---|---|---|---|
| 1 | Accidentally deleted user | Remove-ADUser on a test user | AD Recycle Bin: Get-ADObject -IncludeDeletedObjects, Restore-ADObject |
| 2 | Accidentally deleted OU | Remove protection on an OU, delete it | Recycle Bin restore order, recreate protection |
| 3 | Clients cannot find the domain | Change a client's DNS address, or stop the DNS service | DNS troubleshooting, nslookup, Resolve-DnsName, SRV records |
| 4 | Kerberos failures from clock skew | Set a client's time 15 minutes off, disable time sync | w32tm, Event Viewer, Kerberos basics |
| 5 | Account lockouts | Fail logons repeatedly against a test user | Event ID 4740 and 4625, Unlock-ADAccount, lockout policy |
| 6 | Bad GPO breaks clients | Set an invalid or too-strict value in a GPO linked to Workstations | gpresult /r, gpupdate /force, GPO modeling, rollback |
| 7 | Clients stop getting addresses | Deauthorize DHCP or deactivate the scope | DHCP authorization, scope settings |
| 8 | Share permission problem | Remove a group from a share's access group | Effective access, group nesting, access-based enumeration |
| 9 | Domain controller will not boot or is lost | Restore from backup or rebuild DC01 from the scripts | DSRM, authoritative restore concepts, rebuild from code |
| 10 | Stale and risky accounts | Add a user to Domain Admins, leave one inactive | 20-New-LabAuditReport.ps1, privileged access review |

## Post-mortem template

### YYYY-MM-DD: short title
- Symptom:
- How I diagnosed it (tools, logs, event IDs):
- Root cause:
- Fix:
- Prevention / monitoring I would add:
- Time to resolve:
