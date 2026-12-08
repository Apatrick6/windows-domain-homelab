# Break/Fix Drill Kit

Nine realistic outages for the lab.local homelab. The script breaks one thing, hands you a help-desk style ticket, and checks your fix. Every scenario can be undone automatically.

## Setup

1. Copy this folder to the Hyper-V host, e.g. `C:\Lab\BreakFix`.
2. Open **PowerShell as Administrator** there.
3. If Jarvis setup was run, the saved lab credential is reused; otherwise you'll be asked for `LAB\Administrator`.
4. If script execution is blocked: `Set-ExecutionPolicy RemoteSigned -Scope CurrentUser`, then `Unblock-File .\BreakFix.ps1`.

## Use

```powershell
.\BreakFix.ps1 -List         # scenario titles and difficulty, no spoilers
.\BreakFix.ps1 -Random       # start a surprise ticket
.\BreakFix.ps1 -Scenario 4   # start a specific one
.\BreakFix.ps1 -Status       # show the ticket again
.\BreakFix.ps1 -Hint         # a nudge if you're stuck
.\BreakFix.ps1 -Check        # did you fix it? logs your time to history.csv
.\BreakFix.ps1 -Reset        # give up and undo it automatically
```

Fix things the way you would at work: from ADMIN01 or the VM consoles, not by reading the script.

## Scenarios

| # | Ticket | Level | Skills |
| --- | --- | --- | --- |
| 1 | User cannot sign in | Easy | AD account properties |
| 2 | Whole department denied | Medium | AGDLP, group nesting, tokens |
| 3 | Finance share locked out | Medium | NTFS vs share permissions |
| 4 | All shares down | Easy | Windows services |
| 5 | File server not found | Medium | DNS records |
| 6 | New PCs get no address | Medium | DHCP scopes, APIPA |
| 7 | Workstation policy missing | Medium | GPO links |
| 8 | PC lost its settings after AD cleanup | Easy | OUs and GPO scope |
| 9 | One PC cannot find the domain | Hard | Client DNS, DC locator |

Every scenario needs DC01 running. Scenarios 3 and 4 also need FS01, and 7, 8 and 9 need ADMIN01 (9 breaks ADMIN01 itself; for 7 and 8 it's where you see the symptom).

## Safety

- The script offers a checkpoint of the affected VM before every break. Say yes.
- Only one scenario can be open at a time; `state.json` tracks it.
- Nothing is deleted except a DNS record (scenario 5), and its IP is saved so `-Reset` can put it back.

## After each drill

Read that scenario in **RUNBOOKS.md**, then write your own version using the template at the bottom. Five written-up drills plus `history.csv` showing your times is strong evidence of troubleshooting skill for interviews.
