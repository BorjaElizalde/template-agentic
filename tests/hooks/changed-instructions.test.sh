#!/usr/bin/env bash
# Regression suite for .claude/hooks/changed-instructions.sh in a project rendered from the template.
# Run from the repository's root: bash tests/hooks/changed-instructions.test.sh <project>
# A sleep stands in for the Claude Code process of the session.
set -uo pipefail
. tests/check.sh
HOOK="$(cd "$1" && pwd)/.claude/hooks/changed-instructions.sh"
WORK="$(mktemp -d)" || exit
sleep 600 &
export CLAUDE_PID=$!
disown  # so that bash does not report its end
sleep 2 # ps gives the start in whole seconds, and find lists only a file of a later second
trap 'kill "$CLAUDE_PID"; rm -rf "$WORK"' EXIT

# new_project: $CLAUDE_PROJECT_DIR becomes a project whose files are all older than the session.
new_project() {
  CLAUDE_PROJECT_DIR="$(mktemp -d "$WORK/XXXXXX")" || exit
  export CLAUDE_PROJECT_DIR
  RULES="$CLAUDE_PROJECT_DIR/.claude/rules"
  mkdir -p "$RULES/repository"
  touch "$CLAUDE_PROJECT_DIR/CLAUDE.md" "$RULES/shared.md" "$RULES/repository/own.md"
  find "$CLAUDE_PROJECT_DIR" -exec touch -t 202001010000 {} +
}
note() { bash "$HOOK" | jq -r "$1"; } # note <jq filter>: that part of what the hook tells Claude Code
listed() { note '.hookSpecificOutput.additionalContext | split("\n")[1:][]'; }

new_project
check "nothing changed: the hook says nothing" prints '' bash "$HOOK"

echo new >>"$CLAUDE_PROJECT_DIR/CLAUDE.md"
check "a changed CLAUDE.md is listed, alone" prints CLAUDE.md listed
check "the note is context for a subagent that starts" prints SubagentStart note .hookSpecificOutput.hookEventName
check "the note says that the text on disk holds" names "The text on disk is the one that holds" bash "$HOOK"
LC_ALL=en_GB.UTF-8 check "a session in another language gets the same list" prints CLAUDE.md listed

new_project
mv "$CLAUDE_PROJECT_DIR/CLAUDE.md" "$CLAUDE_PROJECT_DIR/.claude/CLAUDE.md"
echo new >>"$CLAUDE_PROJECT_DIR/.claude/CLAUDE.md"
check "a changed CLAUDE.md in .claude/ is listed, alone" prints .claude/CLAUDE.md listed

new_project
mv "$CLAUDE_PROJECT_DIR/CLAUDE.md" "$CLAUDE_PROJECT_DIR/AGENTS.md"
ln -s AGENTS.md "$CLAUDE_PROJECT_DIR/CLAUDE.md"
touch -h -t 202001010000 "$CLAUDE_PROJECT_DIR/CLAUDE.md"
echo new >>"$CLAUDE_PROJECT_DIR/AGENTS.md"
check "a CLAUDE.md that links to a changed file is listed" prints CLAUDE.md listed

new_project
echo new >>"$RULES/repository/own.md"
check "a changed rule in a subfolder is listed, alone" prints .claude/rules/repository/own.md listed

new_project
rm "$RULES/shared.md"
check "a deleted rule lists its folder" prints .claude/rules listed

new_project
rm "$CLAUDE_PROJECT_DIR/CLAUDE.md"
echo new >>"$RULES/shared.md"
check "a project with no CLAUDE.md gets its changed rule listed" prints .claude/rules/shared.md listed

report
