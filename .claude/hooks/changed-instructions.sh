#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Tells a subagent which project instructions changed on disk after the session started: Claude Code
# gives it CLAUDE.md and each rule with no paths: as the session loaded them. A session loads them
# after its process starts, so no changed text is older than the process.
set -euo pipefail
shopt -s nullglob
cd "$CLAUDE_PROJECT_DIR"

# find cannot read the date that ps writes in some languages.
SESSION_START="$(LC_ALL=C ps -o lstart= -p "$CLAUDE_PID")"
CHANGED="$(find -L CLAUDE*.md .claude/CLAUDE*.md .claude/rules -newermt "$SESSION_START")"
[ -n "$CHANGED" ] || exit 0
NOTE="These project instructions changed on disk after this session loaded them, so your context can hold an older text of them. The text on disk is the one that holds: read it before you start. A folder is in the list when a file in it was replaced or deleted: a rule that is not on disk does not hold."
jq -n --arg context "$NOTE"$'\n'"$CHANGED" \
  '{hookSpecificOutput: {hookEventName: "SubagentStart", additionalContext: $context}}'
