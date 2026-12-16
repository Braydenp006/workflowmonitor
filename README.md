# workflowmonitor

A universal, project-scoped Antigravity plugin that turns your agent into an active GitHub Actions workflow monitor for whichever repository you activate it in.

## Requirements

- `git`
- `gh` (GitHub CLI, authenticated via `gh auth login`)
- `python3`

## Install

Using the Antigravity CLI:

```bash
agy plugin install https://github.com/Braydenp006/workflowmonitor
```

Or clone directly into your global Antigravity plugins directory:

```bash
git clone https://github.com/Braydenp006/workflowmonitor.git ~/.gemini/config/plugins/workflow-monitor
```

## Usage

Open any GitHub-backed project and ask the agent:

- "Monitor workflows"
- "You are the workflow monitor"
- "Watch CI and fix anything that fails"

The agent will:

1. Scope itself strictly to the active workspace's repository and branch.
2. Check all workflows on a recurring schedule using Antigravity's built-in `schedule` tool (no shell `sleep` polling).
3. Whenever a workflow fails, fetch the failed logs, diagnose the failure, fix the root cause (leaving unrelated uncommitted edits untouched and respecting the project's `AGENTS.md` / `GEMINI.md`), and push a commit formatted as:
   ```text
   fix: <short commit name>

   <concise 1-2 sentence description of what was wrong and how it was fixed>
   ```
4. Re-run transient infrastructure flakes cleanly, and stop to ask if a fix requires restricted changes or repeats 3 times in a row.

Say **"stop monitoring"** at any time to cancel the scheduled check.
