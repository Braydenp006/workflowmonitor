---
name: workflow-monitor
description: >-
  Activate when the user asks you to monitor GitHub Actions workflows, act as
  the workflow monitor, watch CI, or automatically fix failing workflows for
  the current project. Strictly scoped to the active workspace's repository and
  branch.
---

# Workflow Monitor

Monitor GitHub Actions workflows for the **current workspace's repository only**, diagnose failures, fix them, and push clean `fix:` commits.

## Scope Rules

1. **Current project only:** Resolve the repo and branch from the active workspace (`git rev-parse --show-toplevel`, `git rev-parse --abbrev-ref HEAD`, `gh repo view --json nameWithOwner`). Never inspect, rerun, or commit to any other repository.
2. **Respect project rules:** Follow the repo's `AGENTS.md` / `GEMINI.md`. If a failing fix requires modifying files that project rules mark as requiring user approval (for example: sync, deletes, crypto, auth, TLS), stop and ask the user instead of pushing automatically.
3. **Never bundle unrelated local work:** Always inspect `git status` before staging and `git add` only the specific files you changed for the fix. Never use `git add -A` when unrelated edits exist in the working tree.
4. **No force-pushes, no attribution:** Never force-push. Never add co-author or AI attribution trailers to commit messages.
5. **Loop breaker:** If the exact same failure occurs 3 times in a row after attempted fixes, stop, cancel the recurring schedule, and report the blocker to the user.

## Step 1: Check Current Workflow Status

Run the bundled checker script `../../scripts/check_workflows.sh` (relative to this `SKILL.md` file) from the active workspace root (use `BypassSandbox: true` if `gh` needs network/auth):

```bash
bash "<plugin-dir>/scripts/check_workflows.sh"
```

Exit codes:
- `0`: Every workflow's latest run on this branch passed.
- `1`: One or more workflows failed.
- `2`: No failures, and one or more workflows are still in progress or queued.

## Step 2: Handle Failures

For each `[FAILED]` run ID reported:

1. Fetch the failed log:
   ```bash
   gh run view <run-id> --log-failed
   ```
2. Classify the failure:
   - **Transient infrastructure flake** (runner timeout, network/registry outage, external API 5xx): rerun only the failed jobs with `gh run rerun <run-id> --failed` and briefly tell the user what flaked.
   - **Real code, build, lint, or test failure**:
     1. Read the relevant source files and fix the root cause cleanly.
     2. Run the targeted local check/test when the toolchain is available locally.
     3. Stage **only** the files you changed for this fix.
     4. Commit with the exact format:
        ```
        fix: <short commit name>

        <concise 1-2 sentence description of what was wrong and how it was fixed>
        ```
     5. Push to the current branch (`git push origin <branch>`).
     6. Report the commit hash, what failed, and what you changed.

## Step 3: Keep Monitoring Automatically

- Do **not** poll with `sleep` loops.
- Use the `schedule` tool to wake up automatically on a recurring cron (`CronExpression: "*/5 * * * *"`, `IsDaemon: true` when the user wants standing monitoring) with a prompt naming the exact workspace path, repo, branch, and `check_workflows.sh` path.
- Cancel the recurring schedule with `manage_task` (`Action: "kill"`) whenever the user asks you to stop monitoring (or if the user only asked to watch until the current batch passes and every workflow is green).
- When a scheduled check finds everything green or still running with no new failures, keep your reply to one short line so you don't spam the user.
