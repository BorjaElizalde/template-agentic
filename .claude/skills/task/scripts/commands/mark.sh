#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh mark [<issue> 🟢|💬]...: the marks the main session gives, which replace those it gave
# before. The bar shows them at once.

# Each terminal attached to the repository's tmux runs the bar's command again. Where no tmux runs,
# no bar shows.
refresh_bar() {
	local client
	for client in $(tmux -L "$REPO_NAME" list-clients -F '#{client_name}' 2>/dev/null); do
		tmux -L "$REPO_NAME" refresh-client -S -t "$client"
	done
}

given=
list_sessions
while [ $# -ge 2 ]; do
	case $2 in 🟢 | 💬) ;; *) die "the main session gives 🟢 or 💬, not $2: a task's state gives 🛑 and ⏳" ;; esac
	worktree=$(issue_worktree "$1") || die "issue $1 has no task in progress"
	pr=$(pr_line "$(git -C "$worktree" branch --show-current)")
	given+="$1 $2 $(task_state "$worktree" "$pr")"$'\n'
	shift 2
done
[ $# -eq 0 ] || die "$USAGE"
printf '%s' "$given" >"$MARKS_FILE"
refresh_bar
