#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh finish <issue>: once the issue is closed and nothing would be lost, closes its session and
# removes its worktree and its branches.

# Whether branch $1 holds commits that exist nowhere else. They are safe when there are none beyond
# develop, when its remote branch has them all, or when a PR from it merged: a squash merge leaves
# the branch's own commits off develop.
unshipped() {
	[ "$(git rev-list --count "origin/develop..$1")" -eq 0 ] && return 1
	git rev-parse -q --verify "refs/remotes/origin/$1" >/dev/null &&
		[ "$(git rev-list --count "origin/$1..$1")" -eq 0 ] && return 1
	[ -n "$(gh pr list --head "$1" --state merged --json number -q '.[0].number')" ] && return 1
	return 0
}

[ $# -ge 1 ] || die "$USAGE"
issue=$1
worktree=$(issue_worktree "$issue") || die "no worktree for issue $issue"
case "$CALLER/" in "$worktree"/*)
	die "finish issue $issue from outside its worktree: from inside, it would close its own session and delete its own folder" ;;
esac
[ "$CHECKOUT" != "$worktree" ] || die "finish issue $issue with the main checkout's task.sh, not the copy in its worktree"
view=$(issue_view "$issue") || die "no issue $issue in $ISSUES_REPO"
[ "${view%% *}" = CLOSED ] || die "issue $issue is still open: deliver its result through the PR or the issue, then close it"
# Every local branch of the issue, the worktree's among them: a task can open a second branch for
# a follow-up PR. A branch name holds no space or glob character, so the list splits unquoted.
branches=$(git for-each-ref --format='%(refname:lstrip=2)' "refs/heads/*/$issue-*")
git fetch origin -q
for branch in $branches; do
	if unshipped "$branch"; then
		die "branch $branch has commits on no remote branch and in no merged PR: push them first"
	fi
done
git worktree remove "$worktree" ||
	die "$worktree has uncommitted or untracked files: commit them, or move what matters to the PR or the issue"
list_sessions
# The session is its window's only process, so its window closes with it.
if pid=$(running_session "$worktree" | jq .pid); then
	kill "$pid"
fi
# The list splits unquoted, as its comment says. Tried an array, but bash 3.2, the macOS bash
# that runs this, has no mapfile to fill one, and read -a needs IFS and -d set for a list.
# shellcheck disable=SC2086
git branch -D -q $branches
rmdir "$(dirname "$worktree")" 2>/dev/null || true
echo "✓ issue $issue finished: session closed, worktree removed, branches removed: ${branches//$'\n'/ }"
