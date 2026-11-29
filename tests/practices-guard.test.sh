#!/usr/bin/env bash
# Regression suite for the practice guard, the hook that hands each edit to a stack's checks.
# Run: bash tests/practices-guard.test.sh <project>
# The guard runs from a copy, first with no stack checks, then beside the gate's fixture checks.
# Expect S = stopped, R = goes on with a note, 0 = silent, 1 = the guard gave no answer.
set -u
PROJECT="$(cd "$1" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"; NOGIT="$(mktemp -d)"
trap 'rm -rf "$WORK" "$NOGIT"' EXIT
mkdir -p "$WORK/practices" "$WORK/stack"
cp "$PROJECT/.claude/hooks/practices/guard.sh" "$PROJECT/.claude/hooks/practices/guard.jq" "$WORK/practices/"
GUARD="$WORK/practices/guard.sh"
REPO="$WORK/repo"
git init -q "$REPO"
printf 'ignored.txt\n' >"$REPO/.gitignore"
pass=0; fail=0

answer() {  # answer <payload>: S, R or 0, or the guard's exit code when it is not 0
  local out code
  out="$(bash "$GUARD" <<<"$1" 2>/dev/null)"; code=$?
  if [ "$code" -ne 0 ]; then echo "$code"
  elif [ -z "$out" ]; then echo 0
  elif [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$out")" = deny ]; then echo S
  else echo R; fi
}
result() {  # result <want> <got> <desc>
  if [ "$2" = "$1" ]; then pass=$((pass+1)); echo "PASS $3"
  else fail=$((fail+1)); echo "FAIL (want $1, got $2) $3"; fi
}
check() { result "$1" "$(answer "$3")" "$2"; }  # check <want> <desc> <payload>
# sees <want> <desc> <payload>: the edit the checks read, as {rel, added, removed}
sees() { result "$1" "$(bash "$GUARD" <<<"$3" | jq -c '.hookSpecificOutput.additionalContext | fromjson | {rel, added, removed}')" "$2"; }

write() { jq -n --arg p "$1" --arg c "$2" '{tool_input:{file_path:$p, content:$c}}'; }
edit() { jq -n --arg p "$1" --arg o "$2" --arg n "$3" '{tool_input:{file_path:$p, old_string:$o, new_string:$n}}'; }

echo "-- no stack checks: nothing runs"
check 0 "STOP with no stack checks"       "$(write "$REPO/a.txt" "STOP")"

cp "$HERE/stack/template/.claude/hooks/stack/practices.sh" "$WORK/stack/"
echo "-- the answer to the checks' findings"
check S "added STOP"                      "$(write "$REPO/a.txt" "STOP")"
check R "added REMIND"                    "$(write "$REPO/a.txt" "REMIND")"
check 0 "nothing to report"               "$(write "$REPO/a.txt" "fine")"
check S "stop beats remind"               "$(write "$REPO/a.txt" $'REMIND\nSTOP')"

echo "-- the edit the checks read"
sees '{"rel":"new/dir/a.txt","added":[{"line":"CONTEXT","at":0}],"removed":[]}' \
  "a new file in a new folder, by its path from the repository's root" "$(write "$REPO/new/dir/a.txt" "CONTEXT")"
printf 'one\nold\nthree\n' >"$REPO/c.txt"
sees '{"rel":"c.txt","added":[{"line":"CONTEXT","at":1}],"removed":["old"]}' \
  "an Edit's added line, with its index, and its removed line" "$(edit "$REPO/c.txt" "old" "CONTEXT")"

echo "-- only added lines are judged"
printf 'STOP\nold\n' >"$REPO/b.txt"
check 0 "edit beside an existing STOP"    "$(edit "$REPO/b.txt" "old" "new")"
check 0 "edit that removes a STOP"        "$(edit "$REPO/b.txt" "STOP" "gone")"
check S "edit that adds a STOP"           "$(edit "$REPO/b.txt" "old" "STOP again")"

echo "-- paths where no check runs"
check 0 "git-ignored file"                "$(write "$REPO/ignored.txt" "STOP")"
check 0 "outside a git repo"              "$(write "$NOGIT/a.txt" "STOP")"
check 0 "no file path"                    '{"tool_input":{}}'

echo "-- checks that fail never refuse the edit"
check 1 "checks that exit 2, as uv does when it can't start a program" "$(write "$REPO/a.txt" "FAIL")"
check 1 "checks that print what is not JSON" "$(write "$REPO/a.txt" "NOTJSON")"

echo "-- a file larger than the argument limit: 1 MiB on macOS, 128 KiB for one argument on Linux"
{ yes filler | head -n 200000; echo old; } >"$REPO/big.txt"
check S "an Edit that adds STOP to the file"  "$(edit "$REPO/big.txt" "old" "STOP")"
printf 'exit 0\n' >"$WORK/stack/practices.sh"
check 0 "checks that never read the edit let it go on" "$(edit "$REPO/big.txt" "old" "new")"

echo "== $pass passed, $fail failed"
[ "$fail" -eq 0 ]
