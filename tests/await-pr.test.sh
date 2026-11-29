#!/usr/bin/env bash
# Regression suite for .claude/skills/pull-request/scripts/await-pr.sh in a project rendered from
# the template. Run: bash tests/await-pr.test.sh <project>
# Stub gh gives the nth line of its answers on its nth call, and the last line after that. Stub
# sleep ends the script at its 20th call, so a script that would poll forever fails its case
# instead of hanging the suite.
set -u
PROJECT="$(cd "$1" && pwd)"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
export AWAIT_TEST_STATE="$WORK/state"
pass=0; fail=0

mkdir -p "$WORK/bin" "$AWAIT_TEST_STATE"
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
cat >"$WORK/bin/sleep" <<'EOF'
#!/usr/bin/env bash
echo "sleep $*" >>"$AWAIT_TEST_STATE/log"
[ "$(grep -c '^sleep' "$AWAIT_TEST_STATE/log")" -lt 20 ] || kill "$PPID"
EOF
chmod +x "$WORK/bin/gh" "$WORK/bin/sleep"
export PATH="$WORK/bin:$PATH"

check() {  # check <desc> <command...>
  if "${@:2}" >/dev/null 2>&1; then pass=$((pass+1)); echo "PASS $1"
  else fail=$((fail+1)); echo "FAIL $1"; fi
}
await_pr() {  # await_pr <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/answers"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/pull-request/scripts/await-pr.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
exits() {  # exits <status> <desc> <await_pr args...>
  await_pr "${@:3}"
  check "$2" test $? -eq "$1"
}
count() { grep -c -- "^$1" "$AWAIT_TEST_STATE/log"; }
printed() { test "$(cat "$WORK/out")" = "$1"; }  # printed <line>: all it printed
pr() {  # pr <state> <check>...: gh's JSON for a PR in that state, with those checks on its head
  jq -nc --arg state "$1" '{state: $state, statusCheckRollup: [$ARGS.positional[] | fromjson]}' --args "${@:2}"
}
GATE_PASSED='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "COMPLETED", "conclusion": "SUCCESS"}'
GATE_RUNNING='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "IN_PROGRESS", "conclusion": ""}'
BEHIND='{"__typename": "StatusContext", "context": "up-to-date", "state": "FAILURE"}'
PASSED="$(pr OPEN "$GATE_PASSED")"

echo "-- usage"
exits 2 "no PR is refused"                         "$PASSED"
check "with the usage line"                        grep -q '^Usage: .*await-pr\.sh <pr-number>$' "$WORK/err"
check "and asks gh nothing"                        test "$(count gh)" -eq 0

echo "-- the PR leaves the open state"
exits 0 "a merged PR exits 0"                      "$(pr MERGED "$GATE_PASSED")" 7
check "and says so"                                printed 'PR #7 merged.'
check "after one sleep, of 60 seconds, before its read" test "$(head -n 1 "$AWAIT_TEST_STATE/log")" = 'sleep 60'
exits 0 "a closed PR exits 0"                      "$(pr CLOSED "$BEHIND")" 7
check "and says so, whatever its checks"           printed 'PR #7 closed.'

echo "-- a check fails"
exits 1 "a failed up-to-date status, from a push to develop, exits 1" "$(pr OPEN "$GATE_PASSED" "$BEHIND")" 7
check "and says that checks failed"                printed 'PR #7: checks failed.'
exits 1 "and so does a failed gate"                "$(pr OPEN "${GATE_PASSED/SUCCESS/FAILURE}")" 7

echo "-- nothing to report yet"
exits 1 "checks that run or passed, no gate and a failed read each mean poll again" \
  "$(printf '%s\n' "$(pr OPEN "$GATE_RUNNING")" "$PASSED" "$(pr OPEN)" error "$(pr OPEN "$BEHIND")")" 7
check "five reads"                                 test "$(count gh)" -eq 5
check "each after a sleep of 60 seconds"           test "$(count 'sleep 60$')" -eq 5
await_pr "$PASSED" 7
check "an open PR whose checks passed keeps it polling" test "$(count gh)" -eq 19

echo "== $pass passed, $fail failed"
[ "$fail" -eq 0 ]
