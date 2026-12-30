#!/usr/bin/env bash
# Runs both scripts against a stand-in `gh`, so no network or login is needed.
set -uo pipefail

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:$PATH"
mkdir -p "$tmp/bin" "$HOME"

cat > "$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
[ "${DOWN:-}" = 1 ] && { echo "HTTP 401: Bad credentials" >&2; exit 4; }
case "$1 $2" in
  "repo view") echo o/r ;;
  "api "*) [ -n "${REMOTE:-}" ] || { echo "gh: Branch not found (HTTP 404)" >&2; exit 1; }; echo "$REMOTE" ;;
  "run list") echo "$RUNS" ;;
  "run view") echo "log line for $3" ;;
esac
GH
printf '#!/usr/bin/env bash\ncat >/dev/null <<<"$*"; printf "%%s" "$*" > "$HOME/sent"\n' > "$tmp/bin/opencode"
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/bin/sleep"
chmod +x "$tmp/bin/"*

git init -q "$tmp/repo" && cd "$tmp/repo" || exit 1
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m local

run() { # id attempt event conclusion sha workflow
  local status=completed; [ -n "$4" ] || status=in_progress
  printf '{"databaseId":%s,"attempt":%s,"event":"%s","conclusion":"%s","status":"%s","headSha":"%s","workflowName":"%s","displayTitle":"t"}' "$1" "$2" "$3" "$4" "$status" "$5" "$6"
}
bad=0
expect() { # name wanted-exit wanted-text command...
  local name="$1" want="$2" text="$3" out code; shift 3
  out="$("$@" 2>&1)"; code=$?
  if [ "$code" = "$want" ] && [[ "$out" == *"$text"* ]]; then echo "ok   $name"
  else echo "FAIL $name (exit $code, wanted $want and \"$text\")"; printf '%s\n' "$out"; bad=1; fi
}
check() { bash "$scripts/check_workflows.sh"; }
watch() { timeout 20 bash "$scripts/watch_workflows.sh" 1 "$@"; }

export DOWN= REMOTE=new RUNS="[$(run 1 1 push success new CI)]"
expect "pass on HEAD" 0 "[PASSED]" check
expect "quiet watcher stops at its deadline" 0 "no new failure" watch 0
RUNS="[$(run 1 1 push failure new CI)]"
expect "failure on GitHub's HEAD counts with an unpushed local commit" 1 "[FAILED]" check
RUNS="[$(run 1 1 push success old CI)]"
expect "older pass is not a pass on HEAD" 2 "No workflow has run on HEAD yet" check
RUNS="[]"
expect "no runs is not green" 2 "No workflow has run on HEAD yet" check
RUNS="[$(run 1 1 push failure old Docs),$(run 2 1 push success new CI)]"
expect "failure on an older commit is stale" 2 "[STALE-FAILED] Docs" check
RUNS="[$(run 1 1 push '' new CI)]"
expect "running" 2 "[RUNNING]" check
RUNS="[$(run 2 1 pull_request success fork CI),$(run 1 1 push failure new CI)]"
expect "a fork's same-named branch cannot hide a failure" 1 "[FAILED]" check
REMOTE= expect "branch not pushed" 2 "not on GitHub yet" check
DOWN=1 expect "gh down is unknown, not green" 4 "status unknown" check
DOWN=1 expect "watcher reports gh being down" 4 "NOT being watched" watch 1
DOWN=1 expect "gh down at the deadline is not 'no failure'" 4 "could not reach" watch 0

RUNS="[$(run 7 1 push failure new CI)]"
expect "watcher wakes with the log" 1 "log line for 7" watch 0
expect "same failure does not wake twice, and still stops" 0 "no new failure" watch 0
DOWN=1 watch 0 >/dev/null
expect "an outage does not wake it again" 0 "no new failure" watch 0
RUNS="[$(run 7 2 push failure new CI)]"
expect "a rerun that fails again wakes it" 1 "attempt 2" watch 0
RUNS="[$(run 8 1 push failure new CI)]"
expect "delivers to an OpenCode session" 0 "" watch 0 abc
expect "delivered text has the log" 0 "log line for 8" cat "$HOME/sent"
cd "$tmp" && expect "outside a repo" 3 "not inside a git repository" watch 0

exit "$bad"
