---
name: workflow-monitor
description: >-
  Activate when the user asks you to monitor GitHub Actions workflows, act as
  the workflow monitor, watch CI, keep the build green, or automatically fix
  failing workflows for the current project. Works in Mistral Vibe (terminal)
  and in Vibe inside OpenCode. Strictly scoped to the active workspace's
  repository and branch.
---

# Workflow Monitor

Watch GitHub Actions for the **current workspace's repository only**, diagnose failures, fix them, and land clean `fix:` commits. Never inspect, rerun, or commit to another repository.

## Host setup

The monitor runs as an agent turn, so the schedule lives in the host, not in a `sleep` loop.

- **Vibe inside OpenCode:** create a recurring `automation` (Code Mode tool `tools.automation.create`) with `{ type: "every", every: "5 minutes" }` and a `prompt` action whose text names the workspace path, repo, branch, and this skill. Deliver it to the session that is acting as the monitor. Stop it with `automation.delete` (list first with `automation.list`).
- **Vibe in a terminal:** use Vibe's `cron` tool with `interval_seconds: 300` and the same two-part prompt (short title line, then the instruction).
- **Antigravity (`agy`):** use its `schedule` tool and `manage_task` with `Action: "kill"`, as before.

Name the exact paths in the scheduled prompt so the wake-up works with fresh context:

```text
Workflow monitor: /home/me/proj (repo owner/name, branch main)
Check with: bash /path/to/workflowmonitor/scripts/check_workflows.sh
Act as the workflow-monitor skill: fix HEAD failures only, stay quiet when green.
```

## Scope rules

1. **Current project only.** Resolve everything from the workspace: `git rev-parse --show-toplevel`, `git rev-parse --abbrev-ref HEAD`, `gh repo view --json nameWithOwner`.
2. **Respect project rules.** Read the repo's `AGENTS.md` / `CLAUDE.md` / `GEMINI.md` first. If they forbid the agent from committing or pushing (for example a handoff-worker rule), or mark the failing area as requiring approval (sync, merging, deletes, pairing, device keys, TLS, web login, clearing local copies), do the diagnosis and local fix, run the checks, and **report the patch and the proposed `fix:` message instead of pushing**.
3. **Never bundle unrelated local work.** Inspect `git status` before staging and `git add` only the files you changed for this fix. Never `git add -A` when the tree has other edits.
4. **No force-pushes, no attribution.** Never rewrite history. Never add co-author or AI-attribution trailers.
5. **Loop breaker.** If the same failure survives three consecutive fix attempts, stop the scheduler and report the blocker instead of pushing again.

## Step 1: Check status

Run the bundled checker from the workspace root:

```bash
bash <plugin-dir>/scripts/check_workflows.sh
```

It is HEAD-aware: a failure is only actionable when it belongs to the current commit.

| Exit | Meaning | Action |
| --- | --- | --- |
| `0` | Everything on HEAD passed | Reply one short line; do nothing else |
| `1` | A workflow failed **on HEAD** | Triage and fix (Step 2) |
| `2` | Attention only: run still going, a run cancelled on HEAD, or a stale failure on an older commit | Reply one line; never chase stale logs |
| `3` | Not a git repo | Say so and stop the schedule |

Use `gh run view <id> --log-failed` inside the same repo. `gh` needs network and auth; if the sandbox blocks it, rerun the command with the sandbox bypassed rather than guessing.

## Step 2: Triage a HEAD failure

1. Fetch the failed log: `gh run view <run-id> --log-failed`.
2. Classify:
   - **Transient infrastructure flake** (runner timeout, network/registry outage, external API 5xx, capacity error): `gh run rerun <run-id> --failed`, then report what flaked in one line. Do not edit code for it.
   - **Cancelled because superseded:** when a newer run for the same workflow already exists, treat it as noise; mention it only if the newer run also fails.
   - **Real build, lint, test, or packaging failure:** continue to Step 3.
3. Before editing, check the ledger (see below) to avoid repeating an already-failed attempt.

## Step 3: Fix, verify, commit

1. Read the failing source files and fix the root cause; keep the change minimal and consistent with the surrounding code.
2. Run the targeted local check, test, or build when the toolchain exists locally. If it cannot run locally, say so in the report.
3. Stage only the files you touched.
4. Commit (when project rules allow):

   ```text
   fix: <short description>

   <one or two sentences: what failed and what changed>
   ```

   Use the repo's commit convention when it differs. No attribution trailers.
5. Push to the current branch (`git push origin <branch>`), never force.
6. Report: failed workflow and run id, root cause, files changed, commit hash, and the new run id if known.

## Ledger and loop breaker

Keep a small JSON ledger at `~/.local/state/workflow-monitor/<owner>__<repo>.json`:

```json
{ "owner/repo": { "workflow": { "fingerprint": "lint: unused import in foo.go", "attempts": 2, "lastRunId": 123 } } }
```

- Read it before fixing; after each attempt, record the workflow, a one-line fingerprint of the cause, the attempt count, and the run id.
- Same fingerprint on the third attempt: cancel the schedule, report the blocker, and stop pushing.
- Reset a workflow's counter once it passes on HEAD.

## Reporting

- Green or still running: one short line, no headings.
- Fixed: what failed, why, what changed, commit hash.
- Blocked (project rules, restricted area, loop breaker): say plainly what is blocked and what the user must do.

Stop when the user says "stop monitoring": delete or pause the automation/cron entry and confirm in one line.
