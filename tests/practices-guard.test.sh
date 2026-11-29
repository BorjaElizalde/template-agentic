#!/usr/bin/env bash
# Regression suite for the practice guard, the hook that hands each edit to a stack's checks.
# Run: bash tests/practices-guard.test.sh <project>
# The guard runs from a copy, first with no stack checks, then beside the gate's fixture checks.
# Expect S = stopped, R = goes on with a note, 0 = silent, 1 = the guard gave no answer.
# shellcheck source-path=SCRIPTDIR
set -u
. "$(dirname "$0")/check.sh"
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

answer() {  # answer <payload>: S, R or 0, or the guard's exit code when it is not 0
  local out code
  out="$(bash "$GUARD" <<<"$1" 2>/dev/null)"; code=$?
  if [ "$code" -ne 0 ]; then echo "$code"
  elif [ -z "$out" ]; then echo 0
  elif [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$out")" = deny ]; then echo S
  else echo R; fi
}
t() { check "$2" prints "$1" answer "$3"; }  # t <want> <desc> <payload>
# seen <payload>: the edit the checks read, as {rel, added, removed}
seen() { bash "$GUARD" <<<"$1" | jq -c '.hookSpecificOutput.additionalContext | fromjson | {rel, added, removed}'; }

write() { jq -n --arg p "$1" --arg c "$2" '{tool_input:{file_path:$p, content:$c}}'; }
edit() { jq -n --arg p "$1" --arg o "$2" --arg n "$3" '{tool_input:{file_path:$p, old_string:$o, new_string:$n}}'; }

echo "-- no stack checks: nothing runs"
t 0 "STOP with no stack checks"       "$(write "$REPO/a.txt" "STOP")"

cp "$HERE/stack/template/.claude/hooks/stack/practices.sh" "$WORK/stack/"
echo "-- the answer to the checks' findings"
t S "added STOP"                      "$(write "$REPO/a.txt" "STOP")"
t R "added REMIND"                    "$(write "$REPO/a.txt" "REMIND")"
t 0 "nothing to report"               "$(write "$REPO/a.txt" "fine")"
t S "stop beats remind"               "$(write "$REPO/a.txt" $'REMIND\nSTOP')"

echo "-- the edit the checks read"
check "a new file in a new folder, by its path from the repository's root" \
  prints '{"rel":"new/dir/a.txt","added":[{"line":"CONTEXT","at":0}],"removed":[]}' seen "$(write "$REPO/new/dir/a.txt" "CONTEXT")"
printf 'one\nold\nthree\n' >"$REPO/c.txt"
check "an Edit's added line, with its index, and its removed line" \
  prints '{"rel":"c.txt","added":[{"line":"CONTEXT","at":1}],"removed":["old"]}' seen "$(edit "$REPO/c.txt" "old" "CONTEXT")"

echo "-- only added lines are judged"
printf 'STOP\nold\n' >"$REPO/b.txt"
t 0 "edit beside an existing STOP"    "$(edit "$REPO/b.txt" "old" "new")"
t 0 "edit that removes a STOP"        "$(edit "$REPO/b.txt" "STOP" "gone")"
t S "edit that adds a STOP"           "$(edit "$REPO/b.txt" "old" "STOP again")"

echo "-- paths where no check runs"
t 0 "git-ignored file"                "$(write "$REPO/ignored.txt" "STOP")"
t 0 "outside a git repo"              "$(write "$NOGIT/a.txt" "STOP")"
t 0 "no file path"                    '{"tool_input":{}}'

echo "-- checks that fail never refuse the edit"
t 1 "checks that exit 2, as uv does when it can't start a program" "$(write "$REPO/a.txt" "FAIL")"
t 1 "checks that print what is not JSON" "$(write "$REPO/a.txt" "NOTJSON")"

echo "-- a file larger than the argument limit: 1 MiB on macOS, 128 KiB for one argument on Linux"
{ yes filler | head -n 200000; echo old; } >"$REPO/big.txt"
t S "an Edit that adds STOP to the file"  "$(edit "$REPO/big.txt" "old" "STOP")"
printf 'exit 0\n' >"$WORK/stack/practices.sh"
t 0 "checks that never read the edit let it go on" "$(edit "$REPO/big.txt" "old" "new")"

report
