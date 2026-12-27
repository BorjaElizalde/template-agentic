#!/usr/bin/env bash
# Regression suite for .claude/skills/task/scripts/await-pr.sh in a project rendered from
# the template.
# Run from the repository's root: bash tests/skills/task/scripts/await-pr.test.sh <project>
# Stub gh answers the nth read of the PR with the nth line of the file pr, and each read after its
# last line with that line. It answers the reads of the PR's issue from the file issue in the same way.
# As gh does, it prints the fields asked for.
set -uo pipefail
. tests/check.sh
. tests/await-stubs.sh
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
answer() { # answer <pr or issue>: the answer to this read of it
  local n last
  n=$(grep -c "^gh $1 " "$AWAIT_TEST_STATE/log")
  last=$(wc -l <"$AWAIT_TEST_STATE/$1")
  sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/$1"
}
case "$*" in
  "pr view 7 --json "*) answer=$(answer pr) ;;
  "issue view 12 -R acme/tasks --json "*) answer=$(answer issue) ;;
  *) exit 64 ;;
esac
[ "$answer" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
jq -c "{${*: -1}}" <<<"$answer"
EOF
chmod +x "$WORK/bin/gh"

await_pr() { # await_pr <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/pr"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/task/scripts/await-pr.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
pr() { # pr <state> <check>...: gh's JSON for issue 12's PR in that state, with those checks on its head
  jq -nc --arg state "$1" '{state: $state, headRefName: "fix/12-task-12", statusCheckRollup: [$ARGS.positional[] | fromjson],
    author: {login: "owner"}, comments: [], reviews: []}' --args "${@:2}"
}
commented() { # commented <PR> <comment>...: gh's JSON for that PR with those comments
  jq -c '.comments = [$ARGS.positional[] | fromjson]' --args "${@:2}" <<<"$1"
}
comment() { # comment <login> <time> <body>: gh's JSON for one comment
  jq -nc --arg login "$1" --arg time "$2" --arg body "$3" '{author: {login: $login}, createdAt: $time, body: $body}'
}
reviewed() { # reviewed <PR> <time>: gh's JSON for that PR with a comment of the owner's on a line, a review with no body
  jq -c --argjson time "$2" '.reviews = [{author: {login: "owner"}, submittedAt: $time, body: ""}]' <<<"$1"
}
issue() { # issue <label> <state>: gh's JSON for issue 12 with that label, blocked by an issue in that state
  jq -nc --arg label "$1" --arg state "$2" \
    '{labels: [{name: $label}], blockedBy: {nodes: [{number: 9, state: $state}]}, comments: []}'
}
issue_reads() { printf '%s\n' "$@" >"$AWAIT_TEST_STATE/issue"; } # issue_reads <answer>...: the answers to the reads of issue 12
FREE="$(issue bug CLOSED)"
BLOCKED="$(issue bug OPEN)"
PARKED="$(issue backlog CLOSED)"
issue_reads "$FREE"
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
check "after one sleep, of 5 minutes, before its read" prints 'sleep 300' head -n 1 "$AWAIT_TEST_STATE/log"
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
issue_reads "$BLOCKED"
check "a blocked issue: a failed up-to-date is nothing to report" exits 0 await_pr "$(printf '%s\n' "$STALE" "$MERGED")" 7
check "so the script goes on to the merge" printed 'PR #7 merged.'
BEHIND_RUN="$(pr OPEN "$GATE_PASSED" '{"__typename": "CheckRun", "workflowName": "Branch protection", "name": "up-to-date", "status": "COMPLETED", "conclusion": "FAILURE"}')"
check "nor is the same check failed by the PR's own run" exits 0 await_pr "$(printf '%s\n' "$BEHIND_RUN" "$MERGED")" 7
check "but a failed gate is" exits 1 await_pr "$FAILED" 7
issue_reads "$PARKED"
check "a parked issue: a failed up-to-date is nothing to report either" exits 0 await_pr "$(printf '%s\n' "$STALE" "$MERGED")" 7
issue_reads error "$BLOCKED"
check "a failed read of the issue, which may be on hold, means poll again" exits 0 \
  await_pr "$(printf '%s\n' "$STALE" "$STALE" "$MERGED")" 7

echo "-- the hold ends"
issue_reads "$BLOCKED" "$FREE"
check "a hold that ends with every check passed exits 3" exits 3 await_pr "$PASSED" 7
check "and says so" printed 'PR #7: its hold is over.'
check "one that ends with a failed up-to-date exits 1" exits 1 await_pr "$STALE" 7
issue_reads "$FREE"

echo "-- the owner comments"
FIRST="$(comment owner 2026-12-26T10:00:00Z 'Rename this.')"
SECOND="$(comment owner 2026-12-26T10:02:00Z 'And this.')"
ANSWER="$(comment owner 2026-12-26T10:03:00Z '## Reply to the owner up to 2026-12-26T10:00:00Z')"
REVIEW="$(comment owner 2026-12-26T10:00:00Z '## Code review')"
STRANGER="$(comment stranger 2026-12-26T10:00:00Z 'Rename this.')"
ASKED="$(commented "$PASSED" "$FIRST")"
ASKED_ON_A_LINE="$(reviewed "$PASSED" '"2026-12-26T10:00:00Z"')"
ASKED_AGAIN="$(commented "$PASSED" "$FIRST" "$SECOND" "$ANSWER")"
ASKED_ON_FAILED="$(commented "$FAILED" "$FIRST")"
check "a comment of the owner's exits 4" exits 4 await_pr "$ASKED" 7
check "and prints the heading of the reply" printed \
  'PR #7: the owner commented. Head your reply: ## Reply to the owner up to 2026-12-26T10:00:00Z'
check "so does one on a line" exits 4 await_pr "$ASKED_ON_A_LINE" 7
check "and one that came before the reply, but after the comments it answers" exits 4 await_pr "$ASKED_AGAIN" 7
check "and one on a PR with a failed check" exits 4 await_pr "$ASKED_ON_FAILED" 7
issue_reads "$BLOCKED"
check "and one on a PR on hold" exits 4 await_pr "$ASKED" 7
issue_reads "$FREE"
polls_on() { exits 0 await_pr "$(printf '%s\n' "$1" "$MERGED")" 7; } # polls_on <PR>: it reports nothing, and goes on to the merge
ANSWERED="$(commented "$PASSED" "$FIRST" "$ANSWER")"
BOTH_ANSWERED="$(commented "$PASSED" "$FIRST" "$SECOND" "${ANSWER/10:00:00Z/10:02:00Z}")"
REVIEWED="$(commented "$PASSED" "$REVIEW")"
STRANGER_ASKED="$(commented "$PASSED" "$STRANGER")"
NOT_SUBMITTED="$(reviewed "$PASSED" null)"
ASKED_ON_MERGED="$(commented "$MERGED" "$FIRST")"
check "a comment that has its reply is nothing to report" polls_on "$ANSWERED"
check "nor are two that one reply answers" polls_on "$BOTH_ANSWERED"
check "nor is a session's, which has a heading" polls_on "$REVIEWED"
check "nor another person's" polls_on "$STRANGER_ASKED"
check "nor a review the owner has not submitted" polls_on "$NOT_SUBMITTED"
check "a merged PR exits 0 whatever its comments" exits 0 await_pr "$ASKED_ON_MERGED" 7

echo "-- nothing to report yet"
RUNNING="$(pr OPEN "$GATE_RUNNING")"
NO_GATE="$(pr OPEN)"
STALE_NO_GATE="$(pr OPEN "$BEHIND")"
check "checks that run or passed, no gate and a failed read each mean poll again" exits 1 \
  await_pr "$(printf '%s\n' "$RUNNING" "$PASSED" "$NO_GATE" error "$STALE_NO_GATE")" 7
check "five reads" prints 5 count 'gh pr'
check "each after a sleep of 5 minutes" prints 5 count 'sleep 300$'
await_pr "$PASSED" 7
check "an open PR whose checks passed keeps it polling" prints 19 count 'gh pr'

report
