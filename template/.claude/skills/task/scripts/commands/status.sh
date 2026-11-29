#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh status: one line per task in progress, then every other open issue under Ready, Blocked
# or Parked, then the pull of origin/develop into the main checkout.

active_line() {
	local age=$1
	if [ -z "$age" ]; then
		echo "no transcript"
	elif [ "$age" -lt 3600 ]; then
		echo "active $((age / 60)) min ago"
	elif [ "$age" -lt 86400 ]; then
		echo "active $((age / 3600)) h ago"
	else
		echo "active $((age / 86400)) d ago"
	fi
}

task_lines() {
	local issue worktree session age view branch pr mode mark
	for issue in $(task_issues); do
		worktree=$(issue_worktree "$issue")
		session=$(session_line "$worktree")
		age=$(transcript_age "$worktree")
		view=$(issue_view "$issue")
		branch=$(git -C "$worktree" branch --show-current)
		pr=$(pr_line "$branch")
		mode=
		if [ "$(task_mode "$branch")" = design ]; then mode="design mode, "; fi
		mark=
		if needs_attention "$session" "$age" "$pr"; then mark=", needs attention"; fi
		echo "#$issue $(short_title "${view#* }"): $mode$session, $pr, $(active_line "$age")$mark"
	done
}

# A line keeps the whole title, so the reply can say what the issue is: the backlog never goes
# through the hook, whose bound the task lines' cut is for. gh lists 30 issues unless told more.
backlog_lines() {
	gh issue list -R "$ISSUES_REPO" --state open --limit 1000 --json number,title,labels,blockedBy,comments |
		jq -r -L "$HERE" --argjson tasks "[$(task_issues | paste -sd , -)]" 'include "task"; backlog_lines($tasks)'
}

pull_develop() {
	local missing refusal
	git fetch origin develop -q
	missing=$(git rev-list --count HEAD..origin/develop)
	[ "$missing" -gt 0 ] || return 0
	refusal=$(fast_forward_develop 2>&1) ||
		echo "The main checkout lacks origin/develop's newest commits ($missing): $refusal"
}

# The merge's options make git refuse to overwrite any uncommitted, untracked or ignored file.
fast_forward_develop() {
	local branch
	branch=$(git branch --show-current)
	if [ "$branch" = develop ]; then
		git merge --ff-only --no-overwrite-ignore --no-autostash -q origin/develop
	else
		# The merge would move another branch to develop.
		echo "it is on ${branch:-no branch}, not on develop"
		return 1
	fi
}

if [ -n "$(task_issues)" ]; then
	echo "In progress:"
	list_sessions
	task_lines
fi
backlog_lines
# The pull comes last: a fetch that fails ends the command with the tasks and the backlog printed.
pull_develop
