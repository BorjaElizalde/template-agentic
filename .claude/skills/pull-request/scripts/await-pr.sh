#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Wait until one PR merges or closes, or a check on its head fails, then say which. With --passed,
# it also ends when every check on its head has passed, the gate among them, and names that head.
#   0  the PR merged or closed
#   1  a check on its head failed
#   2  usage
#   3  with --passed, every check on its head passed
# It has no deadline: a ready PR waits for the owner's merge, which can take days.
set -u -o pipefail

pr=${1:-}
passed=${2:-}
[[ -n "$pr" && "$passed" =~ ^(--passed)?$ ]] || {
  printf 'Usage: %s <pr-number> [--passed]\n' "$0" >&2
  exit 2
}
hooks="$(cd "$(dirname "$0")/../../../hooks" && pwd)"

# Each read comes after a sleep: a PR read just after a push may still show its old head's checks.
# The head and its verdict come from one read, so the head named is the one whose checks passed.
while sleep 60; do
  lookup=$(gh pr view "$pr" --json state,headRefOid,statusCheckRollup 2>/dev/null |
    jq -r -L "$hooks" 'import "pr-checks" as checks; .headRefOid + " " + if .state == "OPEN" then checks::verdict else .state | ascii_downcase end') || continue
  read -r head outcome <<<"$lookup"
  case $outcome in
    merged | closed)
      printf 'PR #%s %s.\n' "$pr" "$outcome"
      exit 0
      ;;
    "checks failed")
      printf 'PR #%s: checks failed.\n' "$pr"
      exit 1
      ;;
    "checks passed")
      [[ -n "$passed" ]] || continue
      printf 'PR #%s: checks passed on %s.\n' "$pr" "$head"
      exit 3
      ;;
  esac
done
