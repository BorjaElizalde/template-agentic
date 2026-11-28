#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Regression suite for the guard and for the reason form in lib.py. Run from any checkout:
# bash .claude/hooks/practices/guard.test.sh
# The guard runs from a copy beside a fixture registry, so no stack practice is involved.
# Expect S = stopped, R = goes on with a reminder, 0 = silent, 1 = the guard gave no answer.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"; NOGIT="$(mktemp -d)"
trap 'rm -rf "$WORK" "$NOGIT"' EXIT
mkdir -p "$WORK/practices" "$WORK/no-python"
cp "$HERE/guard.sh" "$HERE/guard.py" "$HERE/lib.py" "$WORK/practices/"
GUARD="$WORK/practices/guard.sh"
REPO="$WORK/repo"
git init -q "$REPO"
printf 'ignored.txt\n' >"$REPO/.gitignore"
pass=0; fail=0

registry() {
  cat >"$WORK/practices/registry.py" <<'EOF'
import re
from collections.abc import Iterator

from lib import Edit, Verdict, reason_form, reason_steps


def practices(edit: Edit) -> Iterator[Verdict]:
    if not edit.rel.endswith(".txt"):
        return
    for line, _ in edit.added:
        if "STOP" in line:
            yield Verdict("stop", "stopped")
        if "REMIND" in line:
            yield Verdict("remind", "reminded")
        if "WHERE" in line:
            yield Verdict("remind", f"in {edit.rel}")
        if "RAISE" in line:
            raise RuntimeError("the practice broke")
        skip = re.search(r"SKIP:\s*(.*)", line)
        if skip and not reason_form(skip[1]):
            yield Verdict("stop", reason_steps("skipping", "the skip", "acme-lint"))
EOF
}

level() {  # the level of the guard's answer on stdin
  jq -rs 'first.hookSpecificOutput
    | if .permissionDecision == "deny" then "S" elif .additionalContext then "R" else 0 end'
}

check() {  # check <want> <desc> <payload>
  local out got
  if out="$(bash "$GUARD" <<<"$3" 2>/dev/null)"; then got="$(level <<<"$out")"; else got=$?; fi
  if [ "$got" = "$1" ]; then pass=$((pass+1)); echo "PASS ($got) $2"
  else fail=$((fail+1)); echo "FAIL (want $1, got $got) $2"; fi
}

says() {  # says <desc> <text of the guard> <phrase...>: the text holds every phrase
  local phrase
  for phrase in "${@:3}"; do
    [[ "$2" == *"$phrase"* ]] || { fail=$((fail+1)); echo "FAIL $1"; return; }
  done
  pass=$((pass+1)); echo "PASS $1"
}

write() { jq -n --arg p "$1" --arg c "$2" '{tool_input:{file_path:$p, content:$c}}'; }
edit() { jq -n --arg p "$1" --arg o "$2" --arg n "$3" '{tool_input:{file_path:$p, old_string:$o, new_string:$n}}'; }

echo "-- no registry: the stack layer is absent, nothing runs"
check 0 "STOP with no registry"           "$(write "$REPO/a.txt" "STOP")"

registry
echo "-- verdict levels"
check S "added STOP"                      "$(write "$REPO/a.txt" "STOP")"
check R "added REMIND"                    "$(write "$REPO/a.txt" "REMIND")"
check 0 "nothing to report"               "$(write "$REPO/a.txt" "fine")"
check S "stop beats remind"               "$(write "$REPO/a.txt" $'REMIND\nSTOP')"

echo "-- the reason form: a why, then one Tried ..., but ... sentence per alternative"
TRIED='Tried the fix the rule gives, but it breaks the callers.'
check 0 "a why and a Tried sentence"      "$(write "$REPO/a.txt" "SKIP: the loader defines it. $TRIED")"
check 0 "two Tried sentences"             "$(write "$REPO/a.txt" "SKIP: the loader defines it. $TRIED Tried a stub, but it drifts.")"
check S "a why, no Tried sentence"        "$(write "$REPO/a.txt" "SKIP: the loader defines it")"
check S "Tried with no but"               "$(write "$REPO/a.txt" "SKIP: the loader defines it. Tried importing it.")"
check S "Tried with no why before it"     "$(write "$REPO/a.txt" "SKIP: $TRIED")"
check S "a second Tried with no but"      "$(write "$REPO/a.txt" "SKIP: the loader defines it. $TRIED Tried a stub.")"
says "the stop names the stack's tools and spells out the form" \
  "$(bash "$GUARD" <<<"$(write "$REPO/a.txt" "SKIP: no reason")" | jq -r .hookSpecificOutput.permissionDecisionReason)" \
  "tool's docs (acme-lint)" "Tried <alternative>, but <why it was discarded>"

echo "-- only added lines are judged"
printf 'STOP\nold\n' >"$REPO/b.txt"
check 0 "edit beside an existing STOP"    "$(edit "$REPO/b.txt" "old" "new")"
check 0 "edit that removes a STOP"        "$(edit "$REPO/b.txt" "STOP" "gone")"
check S "edit that adds a STOP"           "$(edit "$REPO/b.txt" "old" "STOP again")"

echo "-- files that no practice judges, and files in a new folder"
check 0 "file the registry skips"         "$(write "$REPO/a.md" "STOP")"
check 0 "git-ignored file"                "$(write "$REPO/ignored.txt" "STOP")"
check 0 "outside a git repo"              "$(write "$NOGIT/a.txt" "STOP")"
check 0 "no file path"                    '{"tool_input":{}}'
check 0 "new file in a new folder"        "$(write "$REPO/new/dir/a.txt" "fine")"
check S "new file in a new folder, STOP"  "$(write "$REPO/new/dir/a.txt" "STOP")"
mkdir "$REPO/src"
says "a practice reads the file's path from the repository's root" \
  "$(bash "$GUARD" <<<"$(write "$REPO/src/new/a.txt" "WHERE")" | jq -r .hookSpecificOutput.additionalContext)" \
  "in src/new/a.txt"

echo "-- a guard that fails to run refuses nothing"
check R "a practice raises"               "$(write "$REPO/a.txt" "RAISE")"
says "the reminder says that no practice judged the edit, and gives the error" \
  "$(bash "$GUARD" <<<"$(write "$REPO/a.txt" "RAISE")" | jq -r .hookSpecificOutput.additionalContext)" \
  "no practice judged this edit" "RuntimeError: the practice broke"
printf '#!/bin/sh\nexit 2\n' >"$WORK/no-python/uv"
chmod +x "$WORK/no-python/uv"
PATH="$WORK/no-python:$PATH" check 1 "uv can't start Python, and exits 2" "$(write "$REPO/a.txt" "STOP")"
printf 'def practices(:\n' >"$WORK/practices/registry.py"
check R "a registry that does not load"   "$(write "$REPO/a.txt" "STOP")"

echo "-- a practice imports no package of the project"
uv venv --quiet --python '>=3.11' "$REPO/.venv"
printf 'installed = True\n' >"$(echo "$REPO"/.venv/lib/python*/site-packages)/project_package.py"
printf 'import project_package\n' >"$WORK/practices/registry.py"
says "in a project whose virtual environment holds the package, the registry does not load" \
  "$(cd "$REPO" && bash "$GUARD" <<<"$(write "$REPO/a.txt" "fine")" | jq -r .hookSpecificOutput.additionalContext)" \
  "No module named 'project_package'"

echo "== $pass passed, $fail failed"
[ "$fail" -eq 0 ]
