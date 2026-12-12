#!/usr/bin/env bash
# Table-driven regression suite for .claude/hooks/worktree-guard.sh in a project rendered from the
# template.
# Run from the repository's root: bash tests/hooks/worktree-guard.test.sh <project>
# Exit 2 = guard blocked, 0 = guard allowed. A throwaway repository stands in for the project: its
# main checkout, with a submodule, and a linked worktree.
set -uo pipefail
. tests/check.sh
PROJECT="$(cd "$1" && pwd)"
WORK="$(mktemp -d)" && WORK="$(cd "$WORK" && pwd -P)" || exit
trap 'rm -rf "$WORK"' EXIT

# The guard's copy runs beside a fixture answer, so the cases never depend on the answers this
# project was rendered with.
mkdir -p "$WORK/.claude/hooks" "$WORK/scratch"
cp "$PROJECT/.claude/hooks/worktree-guard.sh" "$WORK/.claude/hooks/"
printf 'WORKTREE_ROOT=../trees\n' >"$WORK/.claude/agentic.conf"
GUARD="$WORK/.claude/hooks/worktree-guard.sh"

g() { git -c user.name=t -c user.email=t@t -c protocol.file.allow=always "$@"; }
MAIN="$WORK/repo"
WT="$WORK/trees/1-task/repo"
g init -q -b develop "$WORK/lib"
echo lib >"$WORK/lib/lib.txt"
g -C "$WORK/lib" add -A
g -C "$WORK/lib" commit -qm lib
g init -q -b develop "$MAIN"
mkdir -p "$MAIN/src"
echo app >"$MAIN/src/app.py"
printf '.env\nnode_modules/\n' >"$MAIN/.gitignore"
g -C "$MAIN" add -A
g -C "$MAIN" submodule add -q "$WORK/lib" lib
g -C "$MAIN" commit -qm init
g -C "$MAIN" worktree add -q -b feat/1-task "$WT"

edit() { jq -n --arg p "$1" '{tool_input:{file_path:$p}}'; }
guard() { (cd "${2:-$WORK}" && edit "$1" | bash "$GUARD"); } # guard <file_path> [<folder the session runs in>]
# A block explains itself on stderr; an allowed edit goes on in silence.
answers() { # answers <want> <file_path> [<folder the session runs in>]: the guard's exit status is <want>
  local out got=0
  out="$(guard "${@:2}" 2>&1)" || got=$?
  if [ "$got" -eq "$1" ] && { [ "$got" -eq 2 ] || [ -z "$out" ]; }; then return; fi
  echo "FAIL exit $got"
  fail_showing "$out"
}
t() { check "($1) $2" answers "$1" "${@:3}"; }             # t <want> <desc> <file_path> [<folder the session runs in>]
block_reason() { { guard "$1" >/dev/null; } 2>&1; }        # block_reason <file_path>: the guard's stderr on an edit of the file
says() { check "(says) $2" names "$1" block_reason "$3"; } # says <phrase> <desc> <file_path>: the guard blocks, naming <phrase>

echo "-- the main checkout: any file git would track is blocked"
t 2 "a tracked file" "$MAIN/src/app.py"
t 2 "a new file" "$MAIN/src/new.py"
t 2 "a new file in folders not yet made" "$MAIN/src/a/b/new.py"
t 2 "a file of a submodule" "$MAIN/lib/lib.txt"
t 2 "from a session in a linked worktree" "$MAIN/src/app.py" "$WT"
says "in the main checkout (branch 'develop')" "the block names the file's branch" "$MAIN/src/app.py"
says "edit under ../trees/" "and where the worktrees go" "$MAIN/src/app.py"
g -C "$MAIN" switch -q -c feat/in-main
t 2 "on a feature branch too" "$MAIN/src/app.py"
says "(branch 'feat/in-main')" "the block names that branch" "$MAIN/src/app.py"

echo "-- a repository with no commit: allowed, until its first commit"
NEW="$WORK/new"
g init -q -b main "$NEW"
g -C "$NEW" submodule add -q "$WORK/lib" lib
t 0 "a new file" "$NEW/Makefile"
t 0 "a file that a tool wrote there" "$NEW/.gitmodules"
t 2 "a file of its submodule, which holds a commit" "$NEW/lib/lib.txt"
g init -q -b main "$WORK/broken"
printf '%040d\n' 1 >"$WORK/broken/.git/refs/heads/main"
t 2 "a file in a repository whose branch points at a missing object" "$WORK/broken/Makefile"
g init -q -b main "$WORK/fetched"
g -C "$WORK/fetched" fetch -q "$WORK/lib" 'refs/heads/*:refs/remotes/origin/*'
t 2 "a file in a repository whose one commit is a fetched branch's" "$WORK/fetched/Makefile"
g -C "$NEW" commit -qm "first copy"
t 2 "a file after the first commit" "$NEW/Makefile"
g -C "$NEW" symbolic-ref HEAD refs/heads/unborn
t 2 "a file on an unborn branch of a repository that holds a commit" "$NEW/Makefile"

echo "-- a linked worktree: allowed"
t 0 "a tracked file" "$WT/src/app.py"
t 0 "a new file in folders not yet made" "$WT/src/a/b/new.py"
t 0 "from a session in the main checkout" "$WT/src/app.py" "$MAIN"

echo "-- fails open"
t 0 "a file outside any git repository" "$WORK/scratch/notes.md"
t 0 "a file in a folder that is nowhere" "/no-such-folder/notes.md"
t 0 "a git-ignored file in the main checkout" "$MAIN/.env"
t 0 "a new file in an ignored folder not yet made" "$MAIN/node_modules/pkg/index.js"

report
