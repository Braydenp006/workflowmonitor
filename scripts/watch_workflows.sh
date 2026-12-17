#!/usr/bin/env bash
set -uo pipefail

# Watches the current repository's GitHub Actions without a model turn per
# check. It prints nothing while workflows pass or are still running.
#
# Usage: watch_workflows.sh [interval-seconds] [max-hours] [session-id]
#   interval-seconds  how often to check (default 180)
#   max-hours         stop after this long with no failure (default 12)
#   session-id        OpenCode session to wake with `opencode api` (optional)
#
# With a session id the watcher posts the failure to that session, so it keeps
# working when it runs detached (setsid) and the app server is not the owner.
#
# Exit codes:
#   0  Ran max-hours with no failure, or the failure was delivered to the session
#   1  A failure was found but could not be delivered
#   3  Not inside a git repository

INTERVAL="${1:-180}"
MAX_HOURS="${2:-12}"
SESSION="${3:-}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "watch: not inside a git repository" >&2; exit 3; }

repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null || echo unknown)"
branch="$(git rev-parse --abbrev-ref HEAD)"
sig_dir="$HOME/.local/state/workflow-monitor"
sig_file="$sig_dir/watch-$(printf '%s' "$repo" | tr '/ ' '__').sig"
mkdir -p "$sig_dir"

notify() {
  local text="$1"
  if [ -z "$SESSION" ]; then
    printf '%s\n' "$text"
    return 1
  fi
  local json
  json="$(python3 -c 'import json,sys; print(json.dumps({"text": sys.stdin.read()}))' <<<"$text")"
  for _ in 1 2 3; do
    if opencode api POST "/api/session/$SESSION/prompt" -d "$json" >/dev/null 2>&1; then
      return 0
    fi
    sleep 10
  done
  printf '%s\n' "$text"
  return 1
}

deadline=$(( $(date +%s) + MAX_HOURS * 3600 ))
while :; do
  out="$(bash "$HERE/check_workflows.sh" 2>&1)"
  code=$?

  if printf '%s\n' "$out" | grep -qE '^\[(STALE-)?FAILED\]'; then
    # Wake once per set of failing runs: a restart while the same failure stands
    # must not nag the agent again.
    sig="$(printf '%s\n' "$out" | grep -E '^\[(STALE-)?FAILED\]' | grep -oE '#[0-9]+' | sort -u | tr '\n' ' ')"
    if [ -f "$sig_file" ] && [ "$(cat "$sig_file")" = "$sig" ]; then
      sleep "$INTERVAL"
      continue
    fi
    printf '%s' "$sig" > "$sig_file"
    text="Workflow monitor wake-up (automated, not from the user): a checked workflow failed.
Repo: $repo | Branch: $branch

$out

Load the workflow-monitor skill (mcp_opencode_host.skill, id workflow-monitor) and triage. Fix HEAD failures locally; a STALE-FAILED run is on an older commit, so check whether it is still that workflow's latest run before acting. Respect the repo AGENTS.md (for styli: no commits or pushes by the agent; report the patch instead). When done, restart scripts/watch_workflows.sh."
    if notify "$text"; then
      exit 0
    fi
    exit 1
  fi

  case "$code" in
    3)
      printf '%s\n' "$out" >&2
      exit 3
      ;;
  esac

  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "watch: ${MAX_HOURS}h with no failure"
    exit 0
  fi
  rm -f "$sig_file"
  sleep "$INTERVAL"
done
