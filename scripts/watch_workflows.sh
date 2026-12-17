#!/usr/bin/env bash
set -uo pipefail

# Watches the current repository's GitHub Actions without waking an agent on
# every poll. It checks on an interval and prints nothing while things are fine;
# when a workflow fails on HEAD it prints the status and exits 1, which is the
# signal the agent runtime reports back.
#
# Usage: watch_workflows.sh [interval-seconds] [max-hours]
#   interval-seconds  how often to check (default 180)
#   max-hours         stop after this long with no failure (default 12)
#
# Exit codes:
#   0  Ran max-hours with no HEAD failure (restart it if you want to keep watching)
#   1  A workflow failed on HEAD; the status is printed
#   3  Not inside a git repository

INTERVAL="${1:-180}"
MAX_HOURS="${2:-12}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "watch: not inside a git repository" >&2; exit 3; }

deadline=$(( $(date +%s) + MAX_HOURS * 3600 ))
while :; do
  out="$(bash "$HERE/check_workflows.sh" 2>&1)"
  code=$?

  case "$code" in
    1)
      printf '%s\n' "$out"
      echo "watch: failure on HEAD"
      exit 1
      ;;
    3)
      printf '%s\n' "$out" >&2
      exit 3
      ;;
  esac

  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "watch: ${MAX_HOURS}h with no failure on HEAD"
    exit 0
  fi
  sleep "$INTERVAL"
done
