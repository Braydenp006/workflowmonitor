#!/usr/bin/env bash
set -euo pipefail

# Universal, project-scoped GitHub Actions workflow status checker.
# Inspects only the repository and branch of the current working directory.

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -z "$REPO_ROOT" ]]; then
  echo "ERROR: Not inside a git repository." >&2
  exit 3
fi

cd "$REPO_ROOT"
BRANCH="${1:-$(git rev-parse --abbrev-ref HEAD)}"
REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"

echo "Repo: $REPO | Branch: $BRANCH"

JSON="$(gh run list --repo "$REPO" --branch "$BRANCH" --limit 25 \
  --json databaseId,workflowName,displayTitle,status,conclusion,headSha,createdAt)"

python3 - "$JSON" <<'PY'
import json, sys

runs = json.loads(sys.argv[1])
if not runs:
    print("No workflow runs found for this branch.")
    sys.exit(0)

# Keep only the latest run per workflowName
latest = {}
for r in runs:
    wf = r["workflowName"]
    if wf not in latest:
        latest[wf] = r

failed = []
running = []
passed = []

for wf, r in sorted(latest.items()):
    status = r["status"]
    concl = r["conclusion"] or ""
    sha = r["headSha"][:7]
    rid = r["databaseId"]
    title = r["displayTitle"]
    if status != "completed":
        running.append((wf, rid, sha, status, title))
    elif concl in ("success", "skipped", "neutral"):
        passed.append((wf, rid, sha, concl, title))
    else:
        failed.append((wf, rid, sha, concl, title))

for label, group in (("FAILED", failed), ("RUNNING", running), ("PASSED", passed)):
    for wf, rid, sha, state, title in group:
        print(f"[{label}] {wf} (#{rid}, {sha}, {state}) - {title}")

if failed:
    sys.exit(1)
if running:
    sys.exit(2)
sys.exit(0)
PY
