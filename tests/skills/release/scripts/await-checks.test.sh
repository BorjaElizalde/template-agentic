#!/usr/bin/env bash
# Regression suite for .claude/skills/release/scripts/await-checks.sh in a project rendered from
# the template. Run: bash tests/skills/release/scripts/await-checks.test.sh <project>
# Like gh, stub gh exits 8 while a check is pending.
# Bash takes SECONDS from the environment, so SECONDS=301 starts the script past its 300s grace,
# and SECONDS=3601 past its one-hour deadline.
# shellcheck source-path=SCRIPTDIR
set -u
. "$(dirname "$0")/../../../check.sh"
. "$(dirname "$0")/../../../await-stubs.sh"
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
[ "$*" = "pr checks 7 --json name,bucket,link" ] || exit 64
n=$(grep -c '^gh ' "$AWAIT_TEST_STATE/log")
last=$(wc -l <"$AWAIT_TEST_STATE/checks")
answer=$(sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/checks")
[ "$answer" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
echo "$answer"
case "$answer" in
  *'"pending"'*) exit 8 ;;
  *'"fail"'* | *'"cancel"'*) exit 1 ;;
esac
EOF
chmod +x "$WORK/bin/gh"

await_checks() {  # await_checks <answers> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/checks"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/release/scripts/await-checks.sh" "${@:2}" >"$WORK/out" 2>"$WORK/err"
}
answer() {  # answer <name>:<bucket>...: gh's JSON for those checks, each linking to https://ci/<name>
  jq -nc '[$ARGS.positional[] | split(":") | {name: .[0], bucket: .[1], link: "https://ci/\(.[0])"}]' --args "$@"
}
TAB=$'\t'
GREEN="$(answer branch-protection:pass gate:skipping)"
PENDING="$(answer branch-protection:pending gate:skipping)"

echo "-- usage"
check "no PR is refused"                         exits 2 await_checks "$GREEN"
check "with the usage line"                      grep -q '^Usage: .*await-checks\.sh <pr-number>$' "$WORK/err"
check "and asks gh nothing"                      test "$(count gh)" -eq 0

echo "-- checks already done"
check "passed or skipped exits 0"                exits 0 await_checks "$GREEN" 7
check "it prints each check: bucket, name, link" printed "pass${TAB}branch-protection${TAB}https://ci/branch-protection" "skipping${TAB}gate${TAB}https://ci/gate"
check "without a sleep"                          test "$(count sleep)" -eq 0
check "a failed check exits 1"                   exits 1 await_checks "$(answer branch-protection:pass test:fail)" 7
check "and still prints every check"             printed "pass${TAB}branch-protection${TAB}https://ci/branch-protection" "fail${TAB}test${TAB}https://ci/test"
check "a cancelled check exits 1"                exits 1 await_checks "$(answer branch-protection:pass test:cancel)" 7
check "a failed up-to-date is no red"            exits 0 await_checks "$(answer branch-protection:pass up-to-date:fail)" 7
check "and is still printed"                     printed "pass${TAB}branch-protection${TAB}https://ci/branch-protection" "fail${TAB}up-to-date${TAB}https://ci/up-to-date"

echo "-- checks still running"
check "it polls until none is pending"           exits 0 await_checks "$(printf '%s\n' "$PENDING" "$PENDING" "$GREEN")" 7
check "three polls"                              test "$(count gh)" -eq 3
check "30 seconds apart"                         test "$(count 'sleep 30$')" -eq 2
check "printing only the final checks"           printed "pass${TAB}branch-protection${TAB}https://ci/branch-protection" "skipping${TAB}gate${TAB}https://ci/gate"

echo "-- checks not registered yet"
SKIPPED="$(answer gate:skipping)"
check "within the grace window, no check, an error and a skipped gate alone mean poll again" exits 0 \
  await_checks "$(printf '%s\n' '[]' error "$SKIPPED" "$GREEN")" 7
check "four polls"                               test "$(count gh)" -eq 4
SECONDS=301 check "past it, no check ever registered exits 3" exits 3 await_checks '[]' 7
check "and says so"                              printed 'No branch-protection check registered on PR #7 within 300s.'
SECONDS=301 check "and so does a skipped gate with no branch-protection" exits 3 await_checks "$SKIPPED" 7
SECONDS=301 check "once branch-protection was seen, an error past it never reads as no check" exits 0 \
  await_checks "$(printf '%s\n' "$PENDING" error "$GREEN")" 7

echo "-- the deadline"
SECONDS=3601 check "checks still pending past it exit 2" exits 2 await_checks "$PENDING" 7
check "and say so"                               printed 'PR #7 still has pending checks after 3600s.'
SECONDS=3601 check "checks done when it passed are still reported" exits 0 await_checks "$GREEN" 7

report
