#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh park <issue> <reason>: a comment that gives the reason, then the backlog label, so the
# label never stands without its reason. The label is created on its first use in the issues
# repository; --force updates one that exists.

[ $# -ge 2 ] || die "$USAGE"
gh label create backlog -R "$ISSUES_REPO" --force --color ededed \
	--description "Parked: no agent starts it until the owner releases it" >/dev/null
gh issue comment "$1" -R "$ISSUES_REPO" --body "Parked: $2" >/dev/null
gh issue edit "$1" -R "$ISSUES_REPO" --add-label backlog >/dev/null
echo "✓ issue $1 parked: $2"
