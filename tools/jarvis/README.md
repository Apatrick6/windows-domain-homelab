# Jarvis - Phase 1

A text chat assistant for the homelab. You ask in plain English, Jarvis picks the right PowerShell tool, runs it against the lab, and answers.

```
You: anyone locked out?
  [tool] get_locked_out_users
Jarvis: One account is locked out: jsmith (HR). Unlock it with
        Unlock-ADAccount jsmith on DC01 or ADMIN01.
```

## How it works

```
You ──► jarvis.py ──► AI model (picks a tool) ──► tools.py ──► PowerShell ──► Hyper-V / VMs
                 ◄── answer in plain English ◄── tool output (JSON) ◄────────────┘
```

- **jarvis.py**: the chat loop. Sends your question plus the tool list to the AI, runs whatever tools it asks for, sends back the results, prints the answer.
- **tools.py**: the only commands Jarvis can run. The AI never writes PowerShell itself.
- VM commands use **PowerShell Direct** (`Invoke-Command -VMName`), so they work even though LabNet has no internet.

## What it can do

| Read-only (runs right away) | Changes something (asks you to type `yes`) |
| --- | --- |
| VM status, host CPU/RAM/disk, checkpoints | Start a VM |
| Locked-out users, one user's details, stale users | Shut down a VM |
| Group members, FS01 shares + NTFS groups | Take a dated checkpoint |
| Recent System log errors on any VM | |

## Setup (about 10 minutes)

1. Install Python 3.11+ from python.org (tick **Add python.exe to PATH**).
2. Get an API key at console.anthropic.com (pay-as-you-go; light lab use costs very little).
3. Copy this folder to the host, e.g. `C:\Lab\Jarvis`.
4. Open **PowerShell as Administrator** in that folder and run:
   ```powershell
   .\setup.ps1
   $env:ANTHROPIC_API_KEY = "sk-ant-..."
   python jarvis.py
   ```
5. Test a tool without the AI: `python tools.py get_vm_status`

To keep the key across sessions: `[Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY','sk-ant-...','User')`. Never commit the key to GitHub.

## Things to try

- "Which VMs are running and how much RAM are they using?"
- "Is FS01 healthy? Check its recent errors."
- "Who is in GG-HR, and which share does that give them?"
- "Any users who haven't logged in for 30 days?"
- "Take a checkpoint of DC01 called before-CL01."

## Security design

- **Allow-list, not free text:** VM names must be in `LAB_VMS`; usernames and groups must match `^[A-Za-z0-9._-]{1,64}$`. Anything else is rejected before PowerShell runs, which blocks command injection.
- **Human in the loop:** every change needs you to type `yes`.
- **Encrypted credential:** `setup.ps1` stores it with `Export-Clixml` (Windows DPAPI): readable only by your account on this PC.
- **Least privilege (next step):** create a lab account with only the read rights Jarvis needs instead of using Administrator.

## Add your own tool

1. Write a function in `tools.py` that validates its inputs and calls `run_ps(...)` (or `run_ps(in_vm('DC01', ...))`).
2. Add an entry to `TOOLS` with a clear `description`: the AI chooses tools by reading these.
3. Test it with `python tools.py <tool_name> '{"param":"value"}'`.

Good next tools: run your health check script, DHCP leases, GPO report, disk space on every VM.

## Settings

| Setting | Where | Default |
| --- | --- | --- |
| Model | `$env:JARVIS_MODEL` | `claude-sonnet-5-5` |
| VM names | `LAB_VMS` in tools.py | DC01, FS01, ADMIN01, CL01 |
| Show tool calls | `SHOW_TOOL_CALLS` in jarvis.py | on |
