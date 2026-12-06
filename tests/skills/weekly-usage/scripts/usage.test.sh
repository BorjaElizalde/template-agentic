#!/usr/bin/env bash
# Regression suite for .claude/skills/weekly-usage/scripts/usage.sh in a project rendered from the
# template.
# Run from the repository's root: bash tests/skills/weekly-usage/scripts/usage.test.sh <project>
# A stub claude stands in for Claude Code, in a real tmux server on a private socket folder.
# Stub sleep waits a tenth of a second.
set -uo pipefail
. tests/check.sh
PROJECT="$(cd "$1" && pwd)"
WORK="$(mktemp -d)" && WORK="$(cd "$WORK" && pwd -P)" || exit
export USAGE_TEST_STATE="$WORK/state"
# tmux talks to the server that TMUX names before any other, and keeps its sockets in TMUX_TMPDIR.
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$WORK"
trap 'tmux -L weekly-usage kill-server 2>/dev/null; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin" "$USAGE_TEST_STATE"

# Claude Code: its start screen, then its /usage screen once /usage is typed. It logs each line
# typed, and shows no start screen while $USAGE_TEST_STATE/no-start exists.
cat >"$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
stty -echo
[ -f "$USAGE_TEST_STATE/no-start" ] || echo '? for shortcuts'
while IFS= read -r line; do
  echo "$line" >>"$USAGE_TEST_STATE/typed"
  [ "$line" != /usage ] || cat "$USAGE_TEST_STATE/usage-screen"
done
EOF
cat >"$USAGE_TEST_STATE/usage-screen" <<'EOF'
  Current session
  ####                39% used
  Resets 1:30am (Europe/Madrid)

  Current week (all models)
  #####               49% used
  Resets Dec 12 at 8pm (Europe/Madrid)

  Sessions contributing to your usage
  a session in backend 12%
EOF
SLEEP="$(command -v sleep)"
printf '#!/usr/bin/env bash\nexec %s 0.1\n' "$SLEEP" >"$WORK/bin/sleep"
chmod +x "$WORK/bin/claude" "$WORK/bin/sleep"
# tmux runs claude through SHELL, and a login shell such as zsh can put the real claude first.
SHELL="$(command -v bash)"
export PATH="$WORK/bin:$PATH" SHELL

usage() { # the script, run from the work folder; what it prints lands in $WORK/out
  (cd "$WORK" && bash "$PROJECT/.claude/skills/weekly-usage/scripts/usage.sh") >"$WORK/out" 2>&1
}
closed() { ! tmux -L weekly-usage has-session 2>/dev/null; } # no tmux runs on the script's socket

echo "-- Claude starts"
check "the script succeeds" exits 0 usage
check "and prints the screen, with no blank line and nothing from 'contributing to your usage' on" \
  prints "$(printf '%s\n' '? for shortcuts' '  Current session' '  ####                39% used' \
    '  Resets 1:30am (Europe/Madrid)' '  Current week (all models)' '  #####               49% used' \
    '  Resets Dec 12 at 8pm (Europe/Madrid)')" cat "$WORK/out"
check "it types /usage and nothing else, so it sends no prompt" prints /usage cat "$USAGE_TEST_STATE/typed"
check "and closes its tmux" closed

echo "-- Claude does not start"
touch "$USAGE_TEST_STATE/no-start"
rm "$USAGE_TEST_STATE/typed"
check "the script exits 1" exits 1 usage
check "and says that the session did not start" prints 'the session did not start:' head -n 1 "$WORK/out"
check "it types nothing" test ! -e "$USAGE_TEST_STATE/typed"
check "and closes its tmux" closed

report
