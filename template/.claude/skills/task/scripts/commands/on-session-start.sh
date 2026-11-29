#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh on-session-start: the SessionStart hook's words. A hook can't call a skill, only add to
# the context. It says nothing in a task worktree, so task sessions start untouched.

[ "$(git -C "$CHECKOUT" rev-parse --absolute-git-dir)" = \
	"$(git -C "$CHECKOUT" rev-parse --path-format=absolute --git-common-dir)" ] || exit 0
[ -n "$(task_issues)" ] || exit 0
echo "In your first reply, report the status to the owner through /task:status."
