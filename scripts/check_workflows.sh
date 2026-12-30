#!/usr/bin/env bash
set -euo pipefail

# Universal, project-scoped GitHub Actions workflow status checker.
# Inspects only the repository and branch of the current working directory.
#
# Exit codes:
#   0  Everything that ran on HEAD passed.
#   1  At least one workflow's latest run on HEAD failed.
#   2  No HEAD failure, but something needs attention: nothing has run on HEAD
#      yet, a workflow is still running/queued, a run was cancelled, or a
#      failure exists on an older commit (stale).
#   3  Not inside a git repository.
#   4  Could not ask GitHub (gh logged out, offline, API error): status unknown.
#
# HEAD means the branch's latest commit on GitHub, not the local checkout, so an
# unpushed or not-yet-pulled commit does not make a real failure look stale.
#
# Only HEAD failures (exit 1) should trigger a fix. Stale failures belong to an
# older commit and must not be "fixed" by rewriting history or chasing logs.

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -z "$REPO_ROOT" ]]; then
  echo "ERROR: Not inside a git repository." >&2
  exit 3
fi

cd "$REPO_ROOT"
BRANCH="${1:-$(git rev-parse --abbrev-ref HEAD)}"
unknown() { echo "ERROR: could not read $1 from GitHub; status unknown." >&2; exit 4; }

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || unknown "the repository"
if ! HEAD_SHA="$(gh api "repos/$REPO/branches/$BRANCH" --jq .commit.sha 2>&1)"; then
  if [[ "$HEAD_SHA" == *"Branch not found"* ]]; then
    echo "Repo: $REPO | Branch: $BRANCH is not on GitHub yet, so nothing has run."
    exit 2
  fi
  echo "$HEAD_SHA" >&2
  unknown "branch $BRANCH"
fi

echo "Repo: $REPO | Branch: $BRANCH | HEAD: ${HEAD_SHA:0:7}"

JSON="$(gh run list --repo "$REPO" --branch "$BRANCH" --limit 50 \
  --json databaseId,attempt,event,workflowName,displayTitle,status,conclusion,headSha)" \
  || unknown "workflow runs"

python3 - "$JSON" "$HEAD_SHA" <<'PY'
import json, sys

head = sys.argv[2]
# A fork's pull request can come from a branch with the same name, so a pull
# request run counts only when it is for this branch's own commit.
runs = [r for r in json.loads(sys.argv[1])
        if r["headSha"] == head or not r["event"].startswith("pull_request")]

# gh returns newest first. Keep only the latest run per workflowName.
latest = {}
for r in runs:
    wf = r["workflowName"] or "(unnamed workflow)"
    if wf not in latest:
        latest[wf] = r

failed, stale_failed, running, cancelled, passed = [], [], [], [], []

for wf, r in sorted(latest.items()):
    status = r["status"]
    concl = (r["conclusion"] or "").lower()
    sha = r["headSha"]
    on_head = sha == head
    short = sha[:7]
    # A rerun keeps its id, so the attempt is what tells two failures apart.
    rid = f'{r["databaseId"]}, attempt {r["attempt"]}'
    title = r["displayTitle"]

    if status != "completed":
        running.append((wf, rid, short, status, title, on_head))
    elif concl in ("success", "skipped", "neutral"):
        passed.append((wf, rid, short, concl, title, on_head))
    elif concl == "cancelled":
        cancelled.append((wf, rid, short, concl, title, on_head))
    elif on_head:
        failed.append((wf, rid, short, concl, title, on_head))
    else:
        stale_failed.append((wf, rid, short, concl, title, on_head))

def show(label, group):
    for wf, rid, short, state, title, on_head in group:
        where = "HEAD" if on_head else "older commit"
        print(f"[{label}] {wf} (#{rid}, {short}, {state}, {where}) - {title}")

show("FAILED", failed)
show("STALE-FAILED", stale_failed)
show("RUNNING", running)
show("CANCELLED", cancelled)
show("PASSED", passed)

on_head_seen = any(r["headSha"] == head for r in latest.values())
if not on_head_seen:
    print("No workflow has run on HEAD yet.")

if failed:
    sys.exit(1)
if not on_head_seen or running or cancelled or stale_failed:
    sys.exit(2)
sys.exit(0)
PY
