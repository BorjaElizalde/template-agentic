#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# The task lifecycle: one issue, one worktree, one session. Each command is a file in commands/,
# which runs in this shell from the main checkout, with the functions of lib.sh.
# shellcheck source-path=SCRIPTDIR
set -euo pipefail

USAGE="usage: task.sh start <issue> [type] | finish <issue> | park <issue> <reason> | plan <issue> <file> | cleanup | status | mark [<issue> 🟢|💬]... | reply | bar | on-session-start | point-memory"

CALLER=$(pwd -P)
HERE=$(cd "$(dirname "$0")" && pwd -P)
cd "$(git -C "$HERE" rev-parse --show-toplevel)"
CHECKOUT=$(pwd -P)
# Worktree paths resolve from the main checkout, even when this runs in a worktree. Its folder name
# names this repository's worktree inside each issue's folder, so a cross-repository task's
# worktrees sit side by side. git lists a submodule's git data folder as its main worktree, and only
# that folder's core.worktree names the main checkout; a normal repository's .git names none.
COMMON_DIR=$(git rev-parse --path-format=absolute --git-common-dir)
MAIN=$(git -C "$COMMON_DIR" rev-parse --show-toplevel 2>/dev/null) ||
	MAIN=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
REPO_NAME=$(basename "$MAIN")
cd "$MAIN"
# The render's answers: KEY=VALUE lines, with no code in them to check. Tried pointing shellcheck
# at the file with source= and -x, but it would then check data, not code.
# shellcheck disable=SC1091
. .claude/agentic.conf
. "$HERE/lib.sh"

# A file sourced with no arguments gets those of its caller, so the command's name goes first.
COMMAND=${1:-}
[ $# -eq 0 ] || shift
case $COMMAND in
start) . "$HERE/commands/start.sh" ;;
finish) . "$HERE/commands/finish.sh" ;;
park) . "$HERE/commands/park.sh" ;;
plan) . "$HERE/commands/plan.sh" ;;
cleanup) . "$HERE/commands/cleanup.sh" ;;
status) . "$HERE/commands/status.sh" ;;
mark) . "$HERE/commands/mark.sh" ;;
reply) . "$HERE/commands/reply.sh" ;;
bar) . "$HERE/commands/bar.sh" ;;
on-session-start) . "$HERE/commands/on-session-start.sh" ;;
point-memory) . "$HERE/commands/point-memory.sh" ;;
*) die "$USAGE" ;;
esac
