# shellcheck shell=bash
# The work folder and the stubs that the suites of the scripts that wait on GitHub share: source it
# after check.sh, then write the suite's own stub gh into $WORK/bin. Each stub logs its calls in
# $AWAIT_TEST_STATE/log. Stub sleep ends the script at its 20th call, so a script that would poll
# forever fails its case instead of hanging the suite.
WORK="$(mktemp -d)" && WORK="$(cd "$WORK" && pwd -P)" || exit
trap 'rm -rf "$WORK"' EXIT
export AWAIT_TEST_STATE="$WORK/state"
mkdir -p "$WORK/bin" "$AWAIT_TEST_STATE"
cat >"$WORK/bin/sleep" <<'EOF'
#!/usr/bin/env bash
echo "sleep $*" >>"$AWAIT_TEST_STATE/log"
[ "$(grep -c '^sleep' "$AWAIT_TEST_STATE/log")" -lt 20 ] || kill "$PPID"
EOF
chmod +x "$WORK/bin/sleep"
export PATH="$WORK/bin:$PATH"

count() { # count <start>: the logged calls that start so
  awk -v start="^$1" '$0 ~ start { n++ } END { print n + 0 }' "$AWAIT_TEST_STATE/log"
}
printed() { prints "$(printf '%s\n' "$@")" cat "$WORK/out"; } # printed <line>...: all the script printed
