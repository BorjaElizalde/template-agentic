#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Runs the stack's practice checks on all that a branch changes, for run-gate.sh: guard.sh never
# sees an edit made through the shell. Run from the repository: bash branch.sh <tree>
# Each file that differs between <tree> and the branch's base on origin/develop counts as one
# Write. Prints each stop after its file's path, and exits 1 on a stop or when a check fails to run.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CHECKS="$HERE/../stack/practices.sh"
[ -f "$CHECKS" ] || exit 0

# A project cannot fix a file that a template owns, so no stop comes from one. Its head says so: on
# line 1, on line 2 below a #! line, or on line 3 in JSON.
template_owns() { # template_owns <blob>
  git cat-file blob "$1" |
    jq -Rse 'split("\n")[:3] | any(contains("change the template, not this copy"))' >/dev/null
}

stops() { # stops <path> <old blob> <new blob>
  # A new file has no old blob, so it reads as empty.
  git cat-file blob "$3" |
    jq -Rsc -L "$HERE" --rawfile old <(git cat-file blob "$2" 2>/dev/null || true) --arg rel "$1" \
      'include "guard"; {tool_input: {content: .}} | edit_context($old; $rel)' |
    bash "$CHECKS" |
    jq -r --arg rel "$1" 'select(.level == "stop") | "\($rel): \(.text)"'
}

# While a merge is open, HEAD is still the branch's old tip, and MERGE_HEAD is what comes in.
MERGED="$(git rev-parse -q --verify MERGE_HEAD || echo HEAD)"
BASE="$(git merge-base origin/develop HEAD "$MERGED")" || exit 1
# The line of a renamed file holds its old path, then its new one.
STOPS="$(git -c core.quotePath=false diff-tree -r -M --diff-filter=d --ignore-submodules \
  "$BASE" "$1" |
  while IFS= read -r change; do
    read -r _ _ old new _ <<<"${change%%$'\t'*}"
    path="${change##*$'\t'}"
    template_owns "$new" && continue
    stops "$path" "$old" "$new" || echo "$path: the practice checks failed"
  done)" || exit 1
[ -z "$STOPS" ] || {
  printf '%s\n' "$STOPS"
  exit 1
}
