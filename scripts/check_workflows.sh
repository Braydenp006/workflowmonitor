#!/usr/bin/env bash
set -euo pipefail

# Universal, project-scoped GitHub Actions workflow status checker.
# Inspects only the repository and branch of the current working directory.
#
# Exit codes:
#   0  No failure on HEAD (PASSED, or only stale/cancelled runs to keep in mind).
#   1  At least one workflow's latest run on HEAD failed.
#   2  No HEAD failure, but something needs attention: a workflow is still
#      running/queued on HEAD, a run was cancelled on HEAD, or a failure exists
#      on an older commit (stale).
#   3  Not inside a git repository.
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
HEAD_SHA="$(git rev-parse HEAD)"
REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"

echo "Repo: $REPO | Branch: $BRANCH | HEAD: ${HEAD_SHA:0:7}"

JSON="$(gh run list --repo "$REPO" --branch "$BRANCH" --limit 50 \
  --json databaseId,workflowName,displayTitle,status,conclusion,headSha,createdAt)"

python3 - "$JSON" "$HEAD_SHA" <<'PY'
import json, sys

runs = json.loads(sys.argv[1])
head = sys.argv[2]
if not runs:
    print("No workflow runs found for this branch.")
    sys.exit(0)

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
    on_head = sha.startswith(head)
    short = sha[:7]
    rid = r["databaseId"]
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

if failed:
    sys.exit(1)
if running or cancelled or stale_failed:
    sys.exit(2)
sys.exit(0)
PY
