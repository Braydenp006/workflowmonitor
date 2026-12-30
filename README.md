# workflowmonitor

A universal, project-scoped GitHub Actions workflow monitor. It turns your agent into an active CI watcher for whichever repository you activate it in: it checks the workflows, diagnoses HEAD failures, fixes the root cause, and lands clean `fix:` commits.

Works with **Claude Code**, **Mistral Vibe** (terminal and inside OpenCode), **Antigravity**, and any agent that can run a background command.

## Requirements

- `git`
- `gh` (GitHub CLI, authenticated via `gh auth login`)
- `python3`

## Install

The same skill folder works on every host; only the install path differs.

**Claude Code / OpenCode:**

```bash
git clone https://github.com/Braydenp006/workflowmonitor.git ~/Projects/workflowmonitor
ln -s ~/Projects/workflowmonitor/skills/workflow-monitor ~/.claude/skills/workflow-monitor
```

**Vibe terminal:**

```bash
ln -s ~/Projects/workflowmonitor/skills/workflow-monitor ~/.vibe/skills/workflow-monitor
```

**Antigravity CLI:**

```bash
agy plugin install https://github.com/Braydenp006/workflowmonitor
```

## Usage

Open any GitHub-backed project and ask the agent:

- "Monitor workflows"
- "You are the workflow monitor"
- "Watch CI and fix anything that fails"

The agent will:

1. Scope itself strictly to the active workspace's repository and branch.
2. Check every workflow's latest run with the bundled checker, which distinguishes failures on HEAD from stale failures on older commits.
3. On a HEAD failure: read the failed log lines sent with the wake-up, diagnose, fix the root cause, using [handoff](https://github.com/Braydenp006/handoff) for mechanical fixes if it is installed (leaving unrelated uncommitted edits untouched and respecting the project's `AGENTS.md`), and push a commit formatted as:

   ```text
   fix: <short commit name>

   <concise 1-2 sentence description of what was wrong and how it was fixed>
   ```

4. Re-run transient infrastructure flakes with `gh run rerun <id> --failed` instead of touching code.
5. Stop and ask when a fix needs restricted changes, when project rules forbid the agent from committing, or when the same failure repeats three times.

Monitoring is event-driven by default: `scripts/watch_workflows.sh [interval-seconds] [max-hours] [session-id]` polls GitHub on an interval and only speaks up when a workflow fails, so the agent is woken by that failure instead of on every check. Run it detached (`setsid nohup … &`) so an app-server restart cannot drop it; with a session id it wakes that session through `opencode api`, and it never wakes twice for the same failure. If GitHub cannot be reached five times in a row, it says so instead of staying quiet. A six-hourly watchdog prompt restarts the watcher if the host loses it.

| Host | Background watcher | Fallback schedule |
| --- | --- | --- |
| Claude Code | background command | scheduled prompt |
| Vibe inside OpenCode | `tools.process.start` | `automation` tool |
| Vibe terminal | process tool / shell background job | `cron` tool |
| Antigravity | shell background job | `schedule` tool |

Say **"stop monitoring"** at any time to cancel the watcher and schedule.

## Checker exit codes

`scripts/check_workflows.sh` runs from any directory inside the repo:

| Exit | Meaning |
| --- | --- |
| `0` | Everything that ran on HEAD passed |
| `1` | A workflow failed on HEAD — actionable |
| `2` | Attention only: nothing has run on HEAD yet, run in progress, cancelled run, or a stale failure on an older commit |
| `3` | Not inside a git repository |
| `4` | GitHub could not be read, so the status is unknown |

HEAD is the branch's latest commit on GitHub, not your local checkout.

## Tests

```bash
bash tests/run.sh
```
