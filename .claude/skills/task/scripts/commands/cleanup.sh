#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh cleanup: finishes every task worktree of this checkout whose issue is closed: a PR merged
# on GitHub closes its issue, but nothing finishes its task.

# A worktree whose folder was deleted by hand still holds its branch until git forgets it.
git worktree prune
for issue in $(task_issues); do
	view=$(issue_view "$issue") || continue
	[ "${view%% *}" = CLOSED ] || continue
	# A refusal exits, so each finish runs as a task.sh of its own, whose last line says what it
	# did or why it refused, and the cleanup goes on. From the caller's folder, $0 resolves and
	# finish sees a cleanup from inside the worktree it would remove.
	if out=$(cd "$CALLER" && bash "$0" finish "$issue" 2>&1); then
		tail -n 1 <<<"$out"
	else
		echo "✗ issue $issue not finished: $(tail -n 1 <<<"$out")"
	fi
done
