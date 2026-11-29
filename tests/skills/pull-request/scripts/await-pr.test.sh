#!/usr/bin/env bash
# Regression suite for .claude/skills/pull-request/scripts/await-pr.sh in a project rendered from
# the template. Run: bash tests/skills/pull-request/scripts/await-pr.test.sh <project>
# Stub gh gives the nth line of its answers on its nth call, and the last line after that.
# shellcheck source-path=SCRIPTDIR
set -u
. "$(dirname "$0")/../../../check.sh"
. "$(dirname "$0")/../../../await-stubs.sh"
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
[ "$*" = "pr view 7 --json state,statusCheckRollup" ] || exit 64
n=$(grep -c '^gh ' "$AWAIT_TEST_STATE/log")
last=$(wc -l <"$AWAIT_TEST_STATE/answers")
answer=$(sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/answers")
[ "$answer" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
echo "$answer"
EOF
chmod +x "$WORK/bin/gh"

await_pr() {  # await_pr <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/answers"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/pull-request/scripts/await-pr.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
pr() {  # pr <state> <check>...: gh's JSON for a PR in that state, with those checks on its head
  jq -nc --arg state "$1" '{state: $state, statusCheckRollup: [$ARGS.positional[] | fromjson]}' --args "${@:2}"
}
GATE_PASSED='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "COMPLETED", "conclusion": "SUCCESS"}'
GATE_RUNNING='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "IN_PROGRESS", "conclusion": ""}'
BEHIND='{"__typename": "StatusContext", "context": "up-to-date", "state": "FAILURE"}'
PASSED="$(pr OPEN "$GATE_PASSED")"

echo "-- usage"
check "no PR is refused"                         exits 2 await_pr "$PASSED"
check "with the usage line"                      grep -q '^Usage: .*await-pr\.sh <pr-number>$' "$WORK/err"
check "and asks gh nothing"                      test "$(count gh)" -eq 0

echo "-- the PR leaves the open state"
check "a merged PR exits 0"                      exits 0 await_pr "$(pr MERGED "$GATE_PASSED")" 7
check "and says so"                              printed 'PR #7 merged.'
check "after one sleep, of 60 seconds, before its read" test "$(head -n 1 "$AWAIT_TEST_STATE/log")" = 'sleep 60'
check "a closed PR exits 0"                      exits 0 await_pr "$(pr CLOSED "$BEHIND")" 7
check "and says so, whatever its checks"         printed 'PR #7 closed.'

echo "-- a check fails"
check "a failed up-to-date status, from a push to develop, exits 1" exits 1 await_pr "$(pr OPEN "$GATE_PASSED" "$BEHIND")" 7
check "and says that checks failed"              printed 'PR #7: checks failed.'
check "and so does a failed gate"                exits 1 await_pr "$(pr OPEN "${GATE_PASSED/SUCCESS/FAILURE}")" 7

echo "-- nothing to report yet"
check "checks that run or passed, no gate and a failed read each mean poll again" exits 1 \
  await_pr "$(printf '%s\n' "$(pr OPEN "$GATE_RUNNING")" "$PASSED" "$(pr OPEN)" error "$(pr OPEN "$BEHIND")")" 7
check "five reads"                               test "$(count gh)" -eq 5
check "each after a sleep of 60 seconds"         test "$(count 'sleep 60$')" -eq 5
await_pr "$PASSED" 7
check "an open PR whose checks passed keeps it polling" test "$(count gh)" -eq 19

report
