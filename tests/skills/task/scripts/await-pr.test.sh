#!/usr/bin/env bash
# Regression suite for .claude/skills/task/scripts/await-pr.sh in a project rendered from
# the template.
# Run from the repository's root: bash tests/skills/task/scripts/await-pr.test.sh <project>
# Stub gh gives the nth line of its answers on its nth read of the PR, and the last line after that,
# and the file issue on each read of the PR's issue. As gh does, it prints the fields asked for.
set -uo pipefail
. tests/check.sh
. tests/await-stubs.sh
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
fields="{${*: -1}}"
case "$*" in
  "pr view 7 --json "*) ;;
  "issue view 12 -R acme/tasks --json "*) jq -c "$fields" "$AWAIT_TEST_STATE/issue"; exit ;;
  *) exit 64 ;;
esac
n=$(grep -c '^gh pr ' "$AWAIT_TEST_STATE/log")
last=$(wc -l <"$AWAIT_TEST_STATE/answers")
answer=$(sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/answers")
[ "$answer" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
jq -c "$fields" <<<"$answer"
EOF
chmod +x "$WORK/bin/gh"

await_pr() { # await_pr <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/answers"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/task/scripts/await-pr.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
pr() { # pr <state> <check>...: gh's JSON for issue 12's PR in that state, with those checks on its head
  jq -nc --arg state "$1" '{state: $state, headRefName: "fix/12-task-12", statusCheckRollup: [$ARGS.positional[] | fromjson]}' --args "${@:2}"
}
issue() { # issue <label> <state>: issue 12 has that label, and is blocked by an issue in that state
  jq -n --arg label "$1" --arg state "$2" \
    '{labels: [{name: $label}], blockedBy: {nodes: [{number: 9, state: $state}]}, comments: []}' >"$AWAIT_TEST_STATE/issue"
}
issue bug CLOSED
GATE_PASSED='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "COMPLETED", "conclusion": "SUCCESS"}'
GATE_RUNNING='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "IN_PROGRESS", "conclusion": ""}'
BEHIND='{"__typename": "StatusContext", "context": "up-to-date", "state": "FAILURE"}'
PASSED="$(pr OPEN "$GATE_PASSED")"

echo "-- usage"
check "no PR is refused" exits 2 await_pr "$PASSED"
check "with the usage line" grep -q '^Usage: .*await-pr\.sh <pr-number>$' "$WORK/err"
check "and asks gh nothing" prints 0 count gh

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

echo "-- a newer run cancels a check"
CANCELLED="$(pr OPEN "${GATE_PASSED/SUCCESS/CANCELLED}")"
check "a gate that a newer run cancelled is no failure" exits 0 await_pr "$(printf '%s\n' "$CANCELLED" "$MERGED")" 7
check "so the script goes on to the merge" printed 'PR #7 merged.'

echo "-- the PR's issue is on hold, so the PR cannot merge yet"
issue bug OPEN
check "a blocked issue: a failed up-to-date is nothing to report" exits 0 await_pr "$(printf '%s\n' "$STALE" "$MERGED")" 7
check "so the script goes on to the merge" printed 'PR #7 merged.'
BEHIND_RUN="$(pr OPEN "$GATE_PASSED" '{"__typename": "CheckRun", "workflowName": "Branch protection", "name": "up-to-date", "status": "COMPLETED", "conclusion": "FAILURE"}')"
check "nor is the same check failed by the PR's own run" exits 0 await_pr "$(printf '%s\n' "$BEHIND_RUN" "$MERGED")" 7
check "but a failed gate is" exits 1 await_pr "$FAILED" 7
issue backlog CLOSED
check "a parked issue: a failed up-to-date is nothing to report either" exits 0 await_pr "$(printf '%s\n' "$STALE" "$MERGED")" 7
issue bug CLOSED
check "once the hold ends, it exits 1" exits 1 await_pr "$STALE" 7
rm "$AWAIT_TEST_STATE/issue"
await_pr "$STALE" 7
check "a failed read of the issue, which may be on hold, keeps it polling" prints 19 count 'gh pr'
issue bug CLOSED

echo "-- nothing to report yet"
RUNNING="$(pr OPEN "$GATE_RUNNING")"
NO_GATE="$(pr OPEN)"
STALE_NO_GATE="$(pr OPEN "$BEHIND")"
check "checks that run or passed, no gate and a failed read each mean poll again" exits 1 \
  await_pr "$(printf '%s\n' "$RUNNING" "$PASSED" "$NO_GATE" error "$STALE_NO_GATE")" 7
check "five reads" prints 5 count 'gh pr'
check "each after a sleep of 60 seconds" prints 5 count 'sleep 60$'
await_pr "$PASSED" 7
check "an open PR whose checks passed keeps it polling" prints 19 count 'gh pr'

report
