#!/usr/bin/env bash
# The gate's stand-in for a stack's practice checks: it answers by the name of the edited file.
case "$(cat)" in
  *'/stop.txt"'*) echo '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": "stopped"}}' ;;
  *'/remind.txt"'*) echo '{"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": "reminded"}}' ;;
  *'/fails.txt"'*) exit 2 ;;
esac
