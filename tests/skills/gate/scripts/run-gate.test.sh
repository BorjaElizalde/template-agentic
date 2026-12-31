#!/usr/bin/env bash
# Regression suite for .claude/skills/gate/scripts/run-gate.sh in a project rendered from the
# template.
# Run from the repository's root: bash tests/skills/gate/scripts/run-gate.test.sh <project>
# A throwaway repository stands in for the project, and stub make for its gate.
set -uo pipefail
. tests/check.sh
PROJECT="$(cd "$1" && pwd)"
WORK="$(mktemp -d)" && WORK="$(cd "$WORK" && pwd -P)" || exit
trap 'rm -rf "$WORK"' EXIT
export GATE_TEST_STATE="$WORK/state"

mkdir -p "$WORK/bin" "$GATE_TEST_STATE" "$WORK/tmp" "$WORK/elsewhere"
cat >"$WORK/bin/make" <<'EOF'
#!/usr/bin/env bash
pwd -P >"$GATE_TEST_STATE/make.cwd"
seq "${GATE_TEST_LINES:-10}" | sed 's/^/line /'
echo "gate exit ${GATE_TEST_EXIT:-0}" >&2
exit "${GATE_TEST_EXIT:-0}"
EOF
chmod +x "$WORK/bin/make"
export PATH="$WORK/bin:$PATH"

REPO="$WORK/repo"
git init -q "$REPO"
mkdir -p "$REPO/sub"
echo a >"$REPO/a.txt"
echo b >"$REPO/sub/b.txt"
echo '*.log' >"$REPO/.gitignore"
printf '%s\n' 'gate: lint test' 'lint: ; @echo lint ran' 'test: ; @exit 1' >"$REPO/Makefile"
git -C "$REPO" add -A
git -C "$REPO" -c user.name=t -c user.email=t@t commit -qm init

run_gate() { # run_gate <folder> [<args>...]
  (cd "$1" && TMPDIR="$WORK/tmp" bash "$PROJECT/.claude/skills/gate/scripts/run-gate.sh" "${@:2}") >"$WORK/out" 2>"$WORK/err"
}
fingerprint() { run_gate "$1" --fingerprint && cat "$WORK/out"; }
fingerprint_differs() { # fingerprint_differs <folder>: its fingerprint is not that of the clean checkout, $FP
  local fp
  fp="$(fingerprint "$1")" && [ "$fp" != "$FP" ]
}
warned() { grep -qxF -- "$1" "$WORK/err"; } # warned <line>: the last run printed it on stderr
temp_files() { find "$WORK/tmp" -type f; }
numbered() { seq "$1" "$2" | sed 's/^/line /'; } # numbered <from> <to>: the stub's lines

echo "-- outside a Git worktree"
check "outside a Git worktree it refuses" exits 2 run_gate "$WORK/elsewhere"
check "and says so" warned 'Not inside a Git worktree.'

echo "-- --fingerprint: HEAD's tree plus every change git does not ignore"
FP="$(fingerprint "$REPO")"
check "a clean checkout's is HEAD's tree" prints "$FP" git -C "$REPO" rev-parse 'HEAD^{tree}'
check "the same from a subfolder" prints "$FP" fingerprint "$REPO/sub"
echo changed >>"$REPO/a.txt"
check "an edited file changes it" fingerprint_differs "$REPO"
git -C "$REPO" checkout -q -- a.txt
echo new >"$REPO/new.txt"
check "a new file changes it" fingerprint_differs "$REPO"
check "and stays untracked: the real index is untouched" prints '?? new.txt' git -C "$REPO" status --porcelain
rm "$REPO/new.txt"
echo log >"$REPO/run.log"
check "an ignored file leaves it" prints "$FP" fingerprint "$REPO"
check "no temporary index is left" prints '' temp_files

echo "-- a gate that passes"
check "exits 0" exits 0 run_gate "$REPO/sub"
check "make gate ran at the top of the worktree" prints "$REPO" cat "$GATE_TEST_STATE/make.cwd"
PASSED="$(
  printf '%s\n' 'Gate: PASS' "Tree: $FP"
  numbered 4 10
  echo 'gate exit 0'
)"
check "it prints PASS, the tree and the log's last 8 lines, stderr among them" prints "$PASSED" sed 3d "$WORK/out"
check "and, third, the duration" grep -qxE 'Duration: [0-9]+s' "$WORK/out"
check "the log is removed" prints '' temp_files
PATH="${PATH#*:}" check "with the real make, a project's test target does not run" exits 0 run_gate "$REPO"
check "and its other checks do" grep -qx 'lint ran' "$WORK/out"

echo "-- a gate that fails"
GATE_TEST_EXIT=2 GATE_TEST_LINES=100 check "exits with make's status, 2 for a failed recipe" exits 2 run_gate "$REPO"
LOG="$(sed -n 's/^Log: //p' "$WORK/out")"
check "it prints FAIL with that status, the tree and the log's path" \
  prints "$(printf '%s\n' 'Gate: FAIL (exit 2)' "Tree: $FP" "Log: $LOG" 'Failure output (last 80 lines):')" head -n 4 "$WORK/out"
check "the log is kept in TMPDIR" prints "$LOG" temp_files
MAKE_OUTPUT="$(
  numbered 1 100
  echo 'gate exit 2'
)"
check "with all of make's output, stderr among it" prints "$MAKE_OUTPUT" cat "$LOG"
LOG_TAIL="$(tail -n 80 "$LOG")"
check "then the log's last 80 lines" prints "$LOG_TAIL" tail -n +5 "$WORK/out"
rm "$LOG"

report
