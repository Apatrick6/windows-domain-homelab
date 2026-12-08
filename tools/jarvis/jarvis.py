"""
Jarvis - Phase 1 (text only)

A chat loop: you type a question, the AI decides which lab tool(s) to call,
tools.py runs them in PowerShell, and the AI answers in plain English.

Run from an ELEVATED PowerShell on the Hyper-V host (the Hyper-V commands
need admin):
    python jarvis.py

Type 'exit' to quit, 'reset' to clear the conversation.
"""

import os
import sys
from datetime import datetime

try:
    import anthropic
except ImportError:
    sys.exit("Missing package. Run:  pip install -r requirements.txt")

from tools import TOOL_SPECS, run_tool

MODEL = os.environ.get("JARVIS_MODEL", "claude-sonnet-5-5")
MAX_TOOL_ROUNDS = 8          # safety stop so one question can't loop forever
SHOW_TOOL_CALLS = True       # print which tools Jarvis uses (good for learning)

SYSTEM_PROMPT = f"""You are Jarvis, a concise assistant for Austen's Windows homelab.
Lab: Hyper-V host running VMs DC01 (domain controller for lab.local, DNS, DHCP),
FS01 (file server), ADMIN01 (Windows 11 admin workstation) and CL01 (client, may not exist yet).
Shares use AGDLP: users -> GG-* global groups -> DL-Share-*-RW domain local groups -> NTFS Modify.

Rules:
- Use the tools to get real data. Never guess lab state.
- If a VM is off, a tool against it will fail; say so and suggest starting it.
- Keep answers short: lead with the answer, then the key details.
- When something looks wrong, say what it likely means and the PowerShell command to fix it,
  but do not claim you ran a fix unless a tool did it.
Today is {datetime.now():%A %Y-%m-%d}."""


def ask(client, messages):
    """Send the conversation to the AI and keep running tools until it gives
    a final text answer."""
    for _ in range(MAX_TOOL_ROUNDS):
        response = client.messages.create(
            model=MODEL,
            max_tokens=1500,
            system=SYSTEM_PROMPT,
            tools=TOOL_SPECS,
            messages=messages,
        )
        messages.append({"role": "assistant", "content": response.content})

        if response.stop_reason != "tool_use":
            return "".join(b.text for b in response.content if b.type == "text")

        tool_results = []
        for block in response.content:
            if block.type == "tool_use":
                if SHOW_TOOL_CALLS:
                    print(f"  [tool] {block.name} {block.input or ''}")
                output = run_tool(block.name, block.input)
                tool_results.append({
                    "type": "tool_result",
                    "tool_use_id": block.id,
                    "content": output,
                })
        messages.append({"role": "user", "content": tool_results})

    return "I stopped after too many tool calls. Try a narrower question."


def main():
    if not os.environ.get("ANTHROPIC_API_KEY"):
        sys.exit("Set your API key first:  $env:ANTHROPIC_API_KEY = 'sk-ant-...'")

    client = anthropic.Anthropic()
    messages = []
    print("Jarvis online. Ask about your lab ('exit' to quit, 'reset' to clear).\n")

    while True:
        try:
            question = input("You: ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            break
        if not question:
            continue
        if question.lower() in ("exit", "quit"):
            break
        if question.lower() == "reset":
            messages = []
            print("Jarvis: Conversation cleared.\n")
            continue

        start = len(messages)
        messages.append({"role": "user", "content": question})
        try:
            answer = ask(client, messages)
        except anthropic.APIError as e:
            del messages[start:]  # drop the failed exchange, keep history clean
            answer = f"API error: {e}"
        print(f"\nJarvis: {answer}\n")


if __name__ == "__main__":
    main()
