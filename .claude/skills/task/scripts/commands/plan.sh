#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh plan <issue> <file>: an issue holds one plan, so a run that finds the comment under
# PLAN_HEADING gives it the file's text and posts none. Every run pins it: GitHub keeps one pinned
# comment per issue, and a pin on a pinned comment changes nothing. A comment's URL ends in the id
# the REST API knows it by.

[ $# -ge 2 ] || die "$USAGE"
text=$(cd "$CALLER" && cat "$2")
body=$PLAN_HEADING$'\n\n'$text
url=$(gh issue view "$1" -R "$ISSUES_REPO" --json comments | plan_urls | tail -n 1)
if [ -n "$url" ]; then
	gh api -X PATCH "repos/$ISSUES_REPO/issues/comments/${url##*-}" -f body="$body" >/dev/null
else
	url=$(gh issue comment "$1" -R "$ISSUES_REPO" --body "$body")
fi
gh api -X PUT "repos/$ISSUES_REPO/issues/comments/${url##*-}/pin" >/dev/null
echo "✓ issue $1: plan posted and pinned"
