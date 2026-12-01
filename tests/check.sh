# shellcheck shell=bash
# The checks of a suite and their tally: each suite in tests/ and render-and-test.sh source it, and
# end with report. A failed check prints the lines of its command's output that have FAIL or error
# in them, so a command explains its failure on lines that start with FAIL, and a suite run as a
# check shows its failed checks only.
pass=0 fail=0

# check <desc> <command...>: the command runs in a subshell, so it sets no variable of the suite.
check() {
  local out
  if out="$("${@:2}" 2>&1)"; then
    pass=$((pass + 1))
    echo "PASS $1"
  else
    fail=$((fail + 1))
    echo "FAIL $1"
    awk '/FAIL|rror/ && n++ < 20 { print "    " $0 }' <<<"$out"
  fi
}
fail_showing() { # fail_showing <output>: fails, with each line of what a command printed
  echo "FAIL printed: ${1//$'\n'/$'\n'FAIL printed: }"
  return 1
}
exits() { # exits <status> <command...>: the command exits with that status
  local status=0
  "${@:2}" || status=$?
  [ "$status" -eq "$1" ] || {
    echo "FAIL exit $status, not $1"
    return 1
  }
}
prints() { # prints <text> <command...>: the command succeeds, and prints that text and nothing else
  local out status=0
  out="$("${@:2}")" || status=$?
  [ "$status" -eq 0 ] || echo "FAIL exit $status"
  [ "$status" -eq 0 ] && [ "$out" = "$1" ] || fail_showing "$out"
}
names() { # names <text> <command...>: what the command prints, on stdout or stderr, holds the text
  local out
  out="$("${@:2}" 2>&1)"
  [[ "$out" == *"$1"* ]] || fail_showing "$out"
}
report() { # the tally; fails when a check failed
  echo "== $pass passed, $fail failed"
  [ "$fail" -eq 0 ]
}
