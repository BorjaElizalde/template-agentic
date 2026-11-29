#!/usr/bin/env bash
# Regression suite for .claude/skills/release/scripts/await-run.sh in a project rendered from the
# template. Run: bash tests/skills/release/scripts/await-run.test.sh <project>
# Bash takes SECONDS from the environment, so SECONDS=301 starts the script past its 300s grace.
# shellcheck source-path=SCRIPTDIR
set -u
. "$(dirname "$0")/../../../check.sh"
. "$(dirname "$0")/../../../await-stubs.sh"
PROJECT="$(cd "$1" && pwd)"

cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$AWAIT_TEST_STATE/log"
case "$*" in
  "run list --workflow Deploy --commit abc123 --limit 1 --json databaseId --jq .[0].databaseId")
    n=$(grep -c '^gh run list' "$AWAIT_TEST_STATE/log")
    last=$(wc -l <"$AWAIT_TEST_STATE/ids")
    id=$(sed -n "$((n < last ? n : last))p" "$AWAIT_TEST_STATE/ids")
    [ "$id" != error ] || { echo 'error connecting to api.github.com' >&2; exit 1; }
    echo "$id" ;;
  "run watch "*" --exit-status --interval 30") exit "$(cat "$AWAIT_TEST_STATE/watch-exit")" ;;
  *) exit 64 ;;
esac
EOF
chmod +x "$WORK/bin/gh"

await_run() {  # await_run <ids> <watch exit> [<args>...]
  printf '%s\n' "$1" >"$AWAIT_TEST_STATE/ids"
  echo "$2" >"$AWAIT_TEST_STATE/watch-exit"
  : >"$AWAIT_TEST_STATE/log"
  bash "$PROJECT/.claude/skills/release/scripts/await-run.sh" "${@:3}" >/dev/null 2>"$WORK/err"
}
logged() { grep -qxF -- "$1" "$AWAIT_TEST_STATE/log"; }

echo "-- usage"
check "no argument is refused"                   exits 2 await_run 4242 0
check "with the usage line"                      grep -q '^Usage: .*await-run\.sh <workflow-name> <commit-sha>$' "$WORK/err"
check "a workflow without a commit is refused"   exits 2 await_run 4242 0 Deploy
check "and asks gh nothing"                      test "$(count gh)" -eq 0

echo "-- a run registered at once"
check "a run that succeeds exits 0"              exits 0 await_run 4242 0 Deploy abc123
check "it watches that run, failing on its failure" logged 'gh run watch 4242 --exit-status --interval 30'
check "without a sleep before"                   test "$(count sleep)" -eq 0
check "a run that fails or is cancelled exits 1" exits 1 await_run 4242 1 Deploy abc123

echo "-- a run that registers late"
check "is watched once it shows"                 exits 0 await_run "$(printf '%s\n' '' null error 4242)" 0 Deploy abc123
check "after four polls"                         test "$(count 'gh run list')" -eq 4
check "15 seconds apart"                         test "$(count 'sleep 15$')" -eq 3
check "never read from an empty answer, null or an error" test "$(count 'gh run watch')" -eq 1

echo "-- no run within the grace window"
SECONDS=301 check "exits 2"                      exits 2 await_run '' 0 Deploy abc123
check "it names the workflow, the commit and the window" grep -qxF 'No Deploy run registered for abc123 within 300s.' "$WORK/err"
check "and watches nothing"                      test "$(count 'gh run watch')" -eq 0
SECONDS=301 check "a run that shows on that last poll is still watched" exits 0 await_run 4242 0 Deploy abc123

report
