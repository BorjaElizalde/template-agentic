#!/usr/bin/env bash
# Regression suite for .claude/skills/pull-request/scripts/await-pr.sh in a project rendered from
# the template.
# Run from the repository's root: bash tests/skills/pull-request/scripts/await-pr.test.sh <project>
# Stub gh gives the nth line of its answers on its nth call, and the last line after that.
set -uo pipefail
. tests/check.sh
. tests/await-stubs.sh
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
[ "$*" = "pr view 7 --json state,headRefOid,statusCheckRollup" ] || exit 64
n=$(grep -c '^gh ' "$AWAIT_TEST_STATE/log")
last=$(wc -l <"$AWAIT_TEST_STATE/answers")
answer=$(sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/answers")
[ "$answer" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
echo "$answer"
EOF
chmod +x "$WORK/bin/gh"

await_pr() { # await_pr <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/answers"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/pull-request/scripts/await-pr.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
HEAD_SHA=1111111111111111111111111111111111111111
pr() { # pr <state> <check>...: gh's JSON for a PR in that state, with those checks on its head
  jq -nc --arg state "$1" --arg head "$HEAD_SHA" \
    '{state: $state, headRefOid: $head, statusCheckRollup: [$ARGS.positional[] | fromjson]}' --args "${@:2}"
}
GATE_PASSED='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "COMPLETED", "conclusion": "SUCCESS"}'
GATE_RUNNING='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "IN_PROGRESS", "conclusion": ""}'
BEHIND='{"__typename": "StatusContext", "context": "up-to-date", "state": "FAILURE"}'
PASSED="$(pr OPEN "$GATE_PASSED")"

echo "-- usage"
check "no PR is refused" exits 2 await_pr "$PASSED"
check "with the usage line" grep -q '^Usage: .*await-pr\.sh <pr-number> \[--passed\]$' "$WORK/err"
check "and asks gh nothing" prints 0 count gh
check "an option other than --passed is refused" exits 2 await_pr "$PASSED" 7 --merged

echo "-- the PR leaves the open state"
MERGED="$(pr MERGED "$GATE_PASSED")"
CLOSED="$(pr CLOSED "$BEHIND")"
check "a merged PR exits 0" exits 0 await_pr "$MERGED" 7
check "and says so" printed 'PR #7 merged.'
check "after one sleep, of 60 seconds, before its read" prints 'sleep 60' head -n 1 "$AWAIT_TEST_STATE/log"
check "a closed PR exits 0" exits 0 await_pr "$CLOSED" 7
check "and says so, whatever its checks" printed 'PR #7 closed.'

echo "-- a check fails"
STALE="$(pr OPEN "$GATE_PASSED" "$BEHIND")"
FAILED="$(pr OPEN "${GATE_PASSED/SUCCESS/FAILURE}")"
check "a failed up-to-date status, from a push to develop, exits 1" exits 1 await_pr "$STALE" 7
check "and says that checks failed" printed 'PR #7: checks failed.'
check "and so does a failed gate" exits 1 await_pr "$FAILED" 7

echo "-- nothing to report yet"
RUNNING="$(pr OPEN "$GATE_RUNNING")"
NO_GATE="$(pr OPEN)"
STALE_NO_GATE="$(pr OPEN "$BEHIND")"
check "checks that run or passed, no gate and a failed read each mean poll again" exits 1 \
  await_pr "$(printf '%s\n' "$RUNNING" "$PASSED" "$NO_GATE" error "$STALE_NO_GATE")" 7
check "five reads" prints 5 count gh
check "each after a sleep of 60 seconds" prints 5 count 'sleep 60$'
await_pr "$PASSED" 7
check "an open PR whose checks passed keeps it polling" prints 19 count gh

echo "-- with --passed, the checks pass"
check "checks that run, no gate and a failed read still mean poll again, then passed checks exit 3" exits 3 \
  await_pr "$(printf '%s\n' "$RUNNING" "$NO_GATE" error "$PASSED")" 7 --passed
check "four reads" prints 4 count gh
check "and it names the head whose checks passed" printed "PR #7: checks passed on $HEAD_SHA."
check "a failed check still exits 1" exits 1 await_pr "$FAILED" 7 --passed
check "and a merged PR still exits 0" exits 0 await_pr "$MERGED" 7 --passed

report
