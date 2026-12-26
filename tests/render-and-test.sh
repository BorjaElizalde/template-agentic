#!/usr/bin/env bash
# Renders the template the way a project gets it, checks the render, and runs each suite in tests/
# against it. It runs from the repository's root, as make gate runs it, and so does each suite:
# each path they read starts from the root.
# Needs uv, git, jq and tmux.
# Every function here runs: check calls each one by the name it is given. Tried one directive on
# each such function, but the cause is check, which runs every check in this file.
# shellcheck disable=SC2329
set -euo pipefail
. tests/check.sh
ROOT="$PWD"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

# A plain copy, so the render is the working tree whether or not it is committed or tagged.
mkdir -p "$OUT/src"
(cd "$ROOT" && tar --exclude .git -cf - .) | tar -xf - -C "$OUT/src"

commit() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@t commit -qm "$2"; }
json_check() { # json_check <def> <file>: that check of render-and-test.jq holds for the file
  jq -e -L "$ROOT/tests" 'include "render-and-test"; '"$1" "$2"
}
# A new bash, with this file's options: below check's if, bash ignores set -e, in subshells too.
goes_on_after_a_silent_failure() {
  prints "$(printf '%s\n' 'FAIL silent' 'PASS next' 'fail=1')" \
    bash -euo pipefail -c ". '$ROOT/tests/check.sh'; check silent false; check next true; echo fail=\$fail"
}
check "a failed check whose output has no FAIL or error line is reported, and the checks after it still run" \
  goes_on_after_a_silent_failure

D="$OUT/project"
uvx --quiet copier copy --quiet --defaults --data issues_repo=acme/tasks "$OUT/src" "$D"
git -C "$D" init -q
commit "$D" render

check "the make fragment is .claude/agentic.mk, and no Makefile or CLAUDE.md is written" bash -c "[ -f '$D/.claude/agentic.mk' ] && [ ! -e '$D/Makefile' ] && [ ! -e '$D/CLAUDE.md' ]"
check "the shared rules load without an import" bash -c "[ -f '$D/.claude/rules/agentic.md' ] && [ -f '$D/.claude/rules/conventions.md' ]"
check "answers land in .copier-answers.agentic.yaml" test -f "$D/.copier-answers.agentic.yaml"
check "a render that is not a parent's records no parent answer, and writes no workspace.conf" bash -c "
  ! grep -q '^parent:' '$D/.copier-answers.agentic.yaml' && [ ! -e '$D/.claude/workspace.conf' ]"
P="$OUT/parent"
uvx --quiet copier copy --quiet --defaults --data parent=true --data issues_repo=acme/tasks "$OUT/src" "$P"
files_of() { (cd "$1" && find . -type f -not -path './.git/*' | sed 's#^\./##' | LC_ALL=C sort); } # files_of <folder>: each file under it
PARENT_FILES="$({
  files_of "$D"
  printf '%s\n' .claude/workspace.conf .claude/skills/task/scripts/await-pieces.sh .github/actions/gate/action.yaml
} | LC_ALL=C sort)"
check "a parent's render is a project's render, plus workspace.conf, await-pieces.sh and the action of its gate" prints "$PARENT_FILES" files_of "$P"
check "a parent's answers are a project's, plus parent" bash -c "
  [ \"\$(uvx --quiet yq -c 'keys' '$P/.copier-answers.agentic.yaml')\" = \"\$(uvx --quiet yq -c 'keys + [\"parent\"] | sort' '$D/.copier-answers.agentic.yaml')\" ]"
check "a project's skills, session prompts, rules and agents never name a submodule, which a parent's do" bash -c "
  ! grep -rIil --include '*.md' submodule '$D/.claude/skills' '$D/.claude/rules' '$D/.claude/agents' &&
  grep -qi submodule '$P/.claude/skills/task/session/execution.md'"
# This template at two versions, the second with a file more on the parent's side.
A="$OUT/agentic"
cp -R "$OUT/src" "$A"
git -C "$A" init -q && commit "$A" v1 && git -C "$A" tag v1
printf 'probe\n' >"$A/template/{% if parent %}update-probe.txt{% endif %}" && commit "$A" v2 && git -C "$A" tag v2
PU="$OUT/parent-update"
uvx --quiet copier copy --quiet --defaults --vcs-ref v1 --data parent=true --data issues_repo=acme/tasks "$A" "$PU"
git -C "$PU" init -q && commit "$PU" render
(cd "$PU" && uvx --quiet copier update --quiet --defaults -a .copier-answers.agentic.yaml --vcs-ref v2)
check "an update of a parent, which names no parent answer, renders the parent's files of the new version" bash -c "
  [ -f '$PU/update-probe.txt' ] && grep -qx 'parent: true' '$PU/.copier-answers.agentic.yaml'"
check "no .yml file in the template or the project" bash -c "[ -z \"\$(find '$ROOT' '$D' -name '*.yml' -not -path '*/.git/*')\" ]"
# GitHub's own expressions, ${{ }}, are not Jinja.
check "no Jinja left in rendered files, a parent's among them" bash -c "! grep -rIl -E '(^|[^\$])\\{\\{|\\{%' --exclude-dir=.git '$D' '$P'"
check "config carries the answers" bash -c "grep -qx 'ISSUES_REPO=acme/tasks' '$D/.claude/agentic.conf' && grep -qx 'WORKTREE_ROOT=../worktrees' '$D/.claude/agentic.conf' && grep -qx 'DEPLOY_WORKFLOW=' '$D/.claude/agentic.conf' && grep -qx 'AGENT_MERGES=false' '$D/.claude/agentic.conf'"
AM="$OUT/agent-merges"
uvx --quiet copier copy --quiet --defaults --data issues_repo=acme/tasks --data agent_merges=true "$OUT/src" "$AM"
check "agent_merges reaches agentic.conf" grep -qx 'AGENT_MERGES=true' "$AM/.claude/agentic.conf"
check "settings.project.json is JSON" jq empty "$D/.claude/settings.project.json"
check "a session that starts or resumes runs task.sh on-session-start" json_check session_start_runs_task_sh "$D/.claude/settings.json"
session_start_quiet() { # the rendered hook command, run in the rendered project, which has no task
  local cmd out
  cmd="$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$D/.claude/settings.json")"
  out="$(cd "$D" && CLAUDE_PROJECT_DIR="$D" bash -c "$cmd")" && [ -z "$out" ]
}
check "the SessionStart hook says nothing where no task is" session_start_quiet
MERGE_ALLOWED='any(.permissions.allow[]; . == "Bash(gh pr merge:*)")'
check "by default settings.json leaves gh pr merge to a prompt" jq -e "$MERGE_ALLOWED | not" "$D/.claude/settings.json"
check "with agent_merges settings.json allows gh pr merge" jq -e "$MERGE_ALLOWED" "$AM/.claude/settings.json"
EXECUTION=.claude/skills/task/session/execution.md
check "no execution prompt has a task say that its draft PR waits for the owner" bash -c "! grep -q 'draft PR waits for the owner' '$D/$EXECUTION' '$AM/$EXECUTION'"
check "by default the execution prompt has a stack wait for the owner's word" grep -q "owner's word" "$D/$EXECUTION"
check "with agent_merges the execution prompt has no stack wait for the owner's word" bash -c "! grep -q \"owner's word\" '$AM/$EXECUTION'"
check "by default the execution prompt leaves the merge to the owner" \
  bash -c "grep -q await-pr.sh '$D/$EXECUTION' && ! grep -q 'gh pr merge' '$D/$EXECUTION'"
check "with agent_merges the execution prompt has the session merge its PR" \
  bash -c "grep -q 'gh pr merge' '$AM/$EXECUTION' && ! grep -q 'The owner merges each PR' '$AM/$EXECUTION'"
reads_agent_merges() { # the template's paths that read agent_merges in a Jinja expression, in their text or name
  {
    grep -rlE '\{[{%][^}]*agent_merges' template
    find template -name '*agent_merges*'
  } | LC_ALL=C sort -u
}
check "only agentic.conf, settings.json and the execution prompt read agent_merges" \
  prints "$(printf '%s\n' template/.claude/agentic.conf.jinja template/.claude/settings.json.jinja template/.claude/skills/task/session/execution.md.jinja)" \
  reads_agent_merges
check "settings.json denies claude -p and claude --print" \
  jq -e '["Bash(claude -p:*)", "Bash(claude --print:*)"] - .permissions.deny == []' "$D/.claude/settings.json"
# Outside auto mode, a task's session denies the prompt that a call with no allow rule gets.
check "settings.json allows python and python3, and denies neither" \
  json_check allows_python_and_python3_and_denies_neither "$D/.claude/settings.json"
check "settings.json denies AskUserQuestion, so no session has the question dialog" \
  jq -e 'any(.permissions.deny[]; . == "AskUserQuestion")' "$D/.claude/settings.json"
check "settings.json turns off the diff that Claude Code shows of the files a Bash call changed" \
  jq -e '.bashEditDiffEnabled == false' "$D/.claude/settings.json"
check "settings.json turns auto memory off" jq -e '.autoMemoryEnabled == false' "$D/.claude/settings.json"
check "a Bash guard that fails or times out blocks the command" json_check bash_guard_blocks_on_failure "$D/.claude/settings.json"
# Only /task:finish closes an issue, only task.sh runs gh label; delete and transfer are final.
check "settings.json allows gh issue create, list, view, comment and edit, and no other gh issue or gh label call" \
  json_check allows_gh_issue_create_list_view_comment_edit_only "$D/.claude/settings.json"
GATE="$D/.github/workflows/gate.yaml"
BRANCH_PROTECTION="$D/.github/workflows/branch-protection.yaml"
check "the Gate and Branch protection workflows are valid workflows" uvx --quiet check-jsonschema --builtin-schema vendor.github-workflows \
  "$GATE" "$BRANCH_PROTECTION"
runs_the_stack_action() { # the gate job's actions, without their pins
  prints '["actions/checkout","./.github/actions/gate"]' \
    uvx --quiet yq -c '[.jobs.gate.steps[].uses | sub("@.*"; "")]' "$GATE"
}
check "the gate job checks out the code, then runs the stack's action" runs_the_stack_action
check "this repository's action for the gate job ends with make gate" \
  prints "make gate" uvx --quiet yq -r '.runs.steps[-1].run' "$ROOT/.github/actions/gate/action.yaml"
skips_a_draft() {
  grep -qx '    types: \[opened, synchronize, reopened, ready_for_review\]' "$GATE" &&
    prints read-draft uvx --quiet yq -r '.jobs.gate.needs' "$GATE" &&
    uvx --quiet yq -r '.jobs.gate.if' "$GATE" | grep -qF "\${{ !cancelled() && needs.read-draft.outputs.draft != 'true'"
}
check "the gate job skips a draft as read-draft reads it, and runs once one is marked ready, or when read-draft fails" skips_a_draft
# A stub gh that says PR 7 of acme/app is a draft, and fails on any other call.
READ_DRAFT="$OUT/read-draft"
mkdir -p "$READ_DRAFT/bin"
cat >"$READ_DRAFT/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "$*" = "api repos/acme/app/pulls/7 --jq .draft" ] && echo true
EOF
chmod +x "$READ_DRAFT/bin/gh"
reads_the_draft() {
  {
    echo '#!/usr/bin/env bash'
    uvx --quiet yq -r '.jobs["read-draft"].steps[0].run' "$GATE"
  } >"$READ_DRAFT/step.sh"
  GITHUB_REPOSITORY=acme/app PR=7 GITHUB_OUTPUT="$READ_DRAFT/output" PATH="$READ_DRAFT/bin:$PATH" \
    bash -e "$READ_DRAFT/step.sh" && prints draft=true cat "$READ_DRAFT/output" &&
    prints "\${{ steps.read.outputs.draft }}" uvx --quiet yq -r '.jobs["read-draft"].outputs.draft' "$GATE"
}
check "read-draft reads from GitHub whether the PR is a draft as the run starts, and gives it as its output draft" reads_the_draft
# The answer names the patterns in another order than the answers file, which sorts them.
PI="$OUT/paths-ignore"
uvx --quiet copier copy --quiet --defaults --vcs-ref v1 --data issues_repo=acme/tasks --data 'gate_paths_ignore={".claude/**": "no check reads the agent setup", "**.md": "no check reads Markdown"}' "$A" "$PI"
check "a gate_paths_ignore answer becomes the Gate workflow's paths-ignore, each pattern with its reason, in the answers file's order, in a valid workflow" bash -c "
  uvx --quiet check-jsonschema --builtin-schema vendor.github-workflows '$PI/.github/workflows/gate.yaml' &&
  [ \"\$(uvx --quiet yq -c '.on.pull_request[\"paths-ignore\"]' '$PI/.github/workflows/gate.yaml')\" = '[\"**.md\",\".claude/**\"]' ] &&
  grep -qxF '      - \"**.md\"  # no check reads Markdown' '$PI/.github/workflows/gate.yaml'"
git -C "$PI" init -q && commit "$PI" render
(cd "$PI" && uvx --quiet copier update --quiet --defaults -a .copier-answers.agentic.yaml --data 'gate_paths_ignore={}')
empties_the_list_without_a_conflict() { diff "$GATE" "$PI/.github/workflows/gate.yaml" | sed 's/^/FAIL /'; }
check "an update that empties gate_paths_ignore leaves the Gate workflow of a project with no list, and no conflict" empties_the_list_without_a_conflict
check "the Branch protection job reports as branch-protection on a PR into staging or main, and as up-to-date otherwise" bash -c "
  [ \"\$(uvx --quiet yq -r '.jobs[\"branch-protection\"].name' '$BRANCH_PROTECTION')\" = \
    \"\\\${{ github.event_name == 'pull_request' && github.base_ref != 'develop' && 'branch-protection' || 'up-to-date' }}\" ]"
export UP_TO_DATE="$OUT/up-to-date"
mkdir -p "$UP_TO_DATE/bin"
for step in 1 2; do
  {
    echo '#!/usr/bin/env bash'
    uvx --quiet yq -r ".jobs[\"branch-protection\"].steps[$step].run" "$BRANCH_PROTECTION"
  } >"$UP_TO_DATE/step$step.sh"
done
cat >"$UP_TO_DATE/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "pr list --repo acme/app --base develop "*) printf 'a\nb\nd\n' ;;
  "api repos/acme/app/compare/develop...a --jq .behind_by") echo 0 ;;
  "api repos/acme/app/compare/develop...b --jq .behind_by") echo 2 ;;
  "api repos/acme/app/commits/d/status --jq "*) jq -n '{statuses: [{context: "up-to-date"}]}' | jq "${@: -1}" ;;
  "api repos/acme/app/commits/"*) jq -n '{statuses: [{context: "gate"}]}' | jq "${@: -1}" ;;
  "api repos/acme/app/statuses/"*) echo "$*" >>"$UP_TO_DATE/statuses" ;;
  *) exit 64 ;;
esac
EOF
chmod +x "$UP_TO_DATE/bin/gh"
up_to_date() { # up_to_date <step> [<head>]: that step's script; what it prints lands in $UP_TO_DATE/out
  GITHUB_REPOSITORY=acme/app HEAD_SHA="${2:-}" PATH="$UP_TO_DATE/bin:$PATH" bash -e "$UP_TO_DATE/step$1.sh" >"$UP_TO_DATE/out" 2>&1
}
check "a PR into develop whose head holds develop's commits passes up-to-date" up_to_date 1 a
fails_a_stale_pr() { ! up_to_date 1 b && grep -q "^::error::This branch lacks develop's newest commits (2)" "$UP_TO_DATE/out"; }
check "a PR into develop whose head lacks develop's commits fails up-to-date, and is told to merge develop" fails_a_stale_pr
marks_the_stale_prs() {
  local statuses
  up_to_date 2 && statuses="$(wc -l <"$UP_TO_DATE/statuses")" && [ "$statuses" -eq 1 ] &&
    grep -q '^api repos/acme/app/statuses/b .*-f state=failure -f context=up-to-date ' "$UP_TO_DATE/statuses"
}
check "a push to develop puts a failed up-to-date status on the head of each open PR that lacks its commits, once" marks_the_stale_prs
check "both preset files and every renovate.json are valid Renovate config" uvx --quiet check-jsonschema \
  --schemafile https://docs.renovatebot.com/renovate-schema.json \
  "$ROOT/renovate/base.json" "$ROOT/renovate/default.json" "$ROOT/renovate.json" "$D/renovate.json"
check "the project's renovate.json is the pointer to the project preset only" json_check points_at_the_project_preset_only "$D/renovate.json"
check "the project preset is the shared rules, with Renovate off the template's CI files" \
  json_check extends_the_shared_rules_off_the_ci_files "$ROOT/renovate/default.json"
check "this repository takes the shared rules, and Renovate reads the template's .jinja workflows too, so it keeps every CI file's pins current" \
  json_check extends_the_shared_rules_and_reads_the_jinja_workflows "$ROOT/renovate.json"
X="$OUT/existing"
mkdir -p "$X"
printf '{"extends": ["config:base"]}\n' >"$X/renovate.json"
uvx --quiet copier copy --quiet --defaults --data issues_repo=acme/tasks "$OUT/src" "$X"
check "a first copy keeps the project's renovate.json" bash -c "[ \"\$(cat '$X/renovate.json')\" = '{\"extends\": [\"config:base\"]}' ]"
check "the task plugin's manifest names it task" bash -c "[ \"\$(jq -r .name '$D/.claude/skills/task/.claude-plugin/plugin.json')\" = task ]"
check "shellcheck finds nothing in any script, nor a failure that another command hides" bash -c "set -o pipefail; find '$D' '$P' '$UP_TO_DATE' '$ROOT/tests' '$ROOT/bundle.sh' '$ROOT/release.sh' -name '*.sh' -exec uvx --quiet --from shellcheck-py==0.11.0.1 shellcheck --format gcc --enable=check-extra-masked-returns {} + | sed 's/^/FAIL /'"
# shfmt finds .editorconfig from each script's folder upward, and takes no file whose name ends in
# .jinja or in a Jinja tag for a script: so the working tree, and the parent's render under a copy
# of .editorconfig.
cp "$ROOT/.editorconfig" "$OUT/"
check "every script is in the layout that shfmt gives it by .editorconfig" bash -c "set -o pipefail; uvx --quiet --from shfmt-py==4.2.0 shfmt --list '$ROOT' '$P' 2>&1 | sed 's/^/FAIL /'"
check "a project gets no test suite" bash -c "[ -z \"\$(find '$D' -name '*.test.sh')\" ]"
# A suite's path under tests/ is its script's path under .claude/, with .test.sh for .sh. Each suite
# gets a project's render, then a parent's. bash 3.2, the macOS bash, has no globstar, and a suite
# reads /dev/null, so nothing it runs reads the list.
SUITES="$(find "$ROOT/tests" -name '*.test.sh' | sort)"
while IFS= read -r suite; do
  script=${suite#"$ROOT"/tests/}
  script=.claude/${script%.test.sh}.sh
  check "the suite of $script, at its path under tests/, passes" bash -c "[ -f '$D/$script' ] && bash '$suite' '$D' '$P'" </dev/null
done <<<"$SUITES"
for agent in "$D"/.claude/agents/*.md; do
  check "$(basename "$agent" .md) has no tool that edits" bash -c "
    grep -q '^tools:' '$agent' && ! grep -qE '^tools:.*(Edit|Write|Agent)' '$agent'"
done

# S is the stack template's repository, whose main holds no bundle.
S="$OUT/stack"
cp -R "$OUT/src/tests/stack" "$S"
git -C "$S" init -q -b main
commit "$S" 'Add the stack template'
build() { # build <tag> <copy of this template>: what the stack template's Build does on a merge to main
  rm -rf "$OUT/build"
  git clone --quiet --depth 1 --branch main "file://$S" "$OUT/build"
  (cd "$OUT/build" && git config user.name t && git config user.email t@t && bash "$2/release.sh" "$1")
}
build v1 "$OUT/src"
NEXT="$OUT/next"
cp -R "$OUT/src" "$NEXT"
printf 'probe\n' >"$NEXT/template/update-probe.txt"
rm "$NEXT/template/.claude/skills/commit/SKILL.md"
printf '{}\n' >"$NEXT/template/renovate.json"
printf '{}\n' >"$NEXT/template/.claude/settings.project.json"
printf 'gate:\n\t@echo v2\n' >"$S/template/Makefile"
commit "$S" 'Change the seeded Makefile'
build v2 "$NEXT"
parents_are() { # parents_are <release> <commit...>: the release's parents are those commits, in order
  local commits
  commits="$(git -C "$S" rev-parse "${@:2}")" && prints "$commits" git -C "$S" rev-parse "$1^@"
}
check "the first release's only parent is main as it was built on" parents_are v1 main^
check "a later release's parents are main and the release before it" parents_are v2 main v1
check "no branch holds a release" bash -c "[ -z \"\$(git -C '$S' branch --contains v1; git -C '$S' branch --contains v2)\" ]"

TWO="$OUT/two-layers"
uvx --quiet copier copy --quiet --defaults --data issues_repo=acme/tasks "$OUT/src" "$TWO"
# Copier reads an !include that matches no file as empty, and this copy of tests/stack has no agentic/.
uvx --quiet copier copy --quiet --defaults "$OUT/src/tests/stack" "$TWO"
B="$OUT/bundled"
uvx --quiet copier copy --quiet --defaults --vcs-ref v1 --data issues_repo=acme/tasks "$S" "$B"
bundled_like_two_layers() {
  diff -rq --exclude '.copier-answers.*' "$TWO" "$B" | sed 's/^/FAIL /' &&
    prints "$B/.copier-answers.stack.yaml" ls -d "$B"/.copier-answers.* &&
    grep -qx 'issues_repo: acme/tasks' "$B/.copier-answers.stack.yaml" && grep -qx 'package_name: app' "$B/.copier-answers.stack.yaml"
}
check "a copy of a stack template that bundles this one gives the two layers' files, with one answers file" bundled_like_two_layers
help_lists_each_layer() { # each target of make help, after the file it is listed under
  local owners
  owners="$(cd "$B" && make -s | awk '/^[^ ]/ { f = $0 } /^  / { print f, $1 }')"
  [ "$owners" = "$(printf '%s\n' 'Makefile run' 'stack.mk gate' '.claude/agentic.mk help' '.claude/agentic.mk claude')" ] || {
    printf 'FAIL make help listed:\n%s\n' "$owners"
    return 1
  }
}
check "in the copy, bare make lists the targets of its Makefile, the stack fragment and this template's, each under its file" help_lists_each_layer
# Stand-ins for the programs make claude runs.
SI="$OUT/stand-ins"
mkdir -p "$SI/claude" "$SI/caffeinate" "$SI/tmux" "$SI/no-caffeinate"
cat >"$SI/claude/claude" <<'EOF'
#!/bin/sh
printf '%s\n' "$@"
export -p | while read -r _ var; do case $var in MAKE*|MFLAGS=*|args=*) echo "$var" ;; esac; done
EOF
cat >"$SI/caffeinate/caffeinate" <<'EOF'
#!/bin/sh
echo "caffeinate $1"
shift
exec "$@"
EOF
# A tmux that does nothing: the suite of task.sh checks what make claude does in a real tmux.
printf '#!/bin/sh\n' >"$SI/tmux/tmux"
chmod +x "$SI/claude/claude" "$SI/caffeinate/caffeinate" "$SI/tmux/tmux"
# The programs make claude runs, and those task.sh runs to name the tmux, on a PATH with no caffeinate.
for program in env bash git dirname basename sed; do
  program="$(command -v "$program")"
  ln -s "$program" "$SI/no-caffeinate/"
done
MAKE_BIN="$(command -v make)"
APP="$OUT/app"
cp -R "$B" "$APP"
git -C "$APP" init -q # task.sh, which names the tmux, finds the repository through git
commit "$APP" copy
# make_claude <PATH> <expected output> <make arguments...>: make claude in the project, inside a
# window of its own tmux; the stand-ins print what ran.
make_claude() {
  local out
  out="$(cd "$APP" && TMUX=/tmp/tmux-1000/app,1,0 TMUX_PANE=%1 PATH="$1" "$MAKE_BIN" -s claude "${@:3}")" && [ "$out" = "$2" ] || {
    printf 'FAIL make claude ran:\n%s\n' "$out"
    return 1
  }
}
check "make claude keeps the machine awake and gives claude the project's own settings, its flag and args, and none of make's variables" \
  make_claude "$SI/tmux:$SI/caffeinate:$SI/claude:$PATH" \
  "$(printf '%s\n' 'caffeinate -is' --settings .claude/settings.project.json --remote-control --continue)" \
  args=--continue
check "with no caffeinate and no args, make claude starts claude alone" \
  make_claude "$SI/no-caffeinate:$SI/tmux:$SI/claude" "$(printf '%s\n' --settings .claude/settings.project.json --remote-control)"
# A parent, which holds the copy as its submodule app.
PARENT="$OUT/workspace"
cp -R "$P" "$PARENT"
printf 'include .claude/agentic.mk\n' >"$PARENT/Makefile"
git -C "$PARENT" init -q
git -C "$PARENT" -c protocol.file.allow=always submodule add -q "$APP" app
commit "$PARENT" parent
parent_make_claude() { # make claude in the parent, inside a window of the parent's tmux; the stand-ins print what ran
  local out
  out="$(cd "$PARENT" && TMUX=/tmp/tmux-1000/workspace,1,0 TMUX_PANE=%1 PATH="$SI/no-caffeinate:$SI/tmux:$SI/claude" "$MAKE_BIN" -s claude)" &&
    [ "$out" = "$(printf '%s\n' --settings .claude/settings.project.json --remote-control)" ] || {
    printf 'FAIL make claude ran:\n%s\n' "$out"
    return 1
  }
}
check "make claude in a parent runs its own task scripts, which start the session in the parent's tmux" parent_make_claude
loads_tmux_conf() { # the project's tmux.conf, loaded twice into a tmux server of its own
  local socket="$OUT/tmux" ok=0 features
  tmux -S "$socket" -f /dev/null new-session -d \; source-file "$D/.claude/tmux.conf" \; source-file "$D/.claude/tmux.conf" &&
    prints on tmux -S "$socket" show -sv extended-keys &&
    features="$(tmux -S "$socket" show -sv terminal-features)" && prints 1 grep -cxF 'xterm*:extkeys' <<<"$features" &&
    prints 10 tmux -S "$socket" show -sv escape-time || ok=1
  tmux -S "$socket" kill-server
  return "$ok"
}
check "tmux.conf turns extended keys on, for xterm terminals once however often it loads, and passes Esc on at once" loads_tmux_conf
git -C "$B" init -q
commit "$B" copy
stops_in_a_bundled_project() { # the project's Edit and Write hook, run as Claude Code runs it, on a Write that adds STOP
  local hook write decision
  hook="$(jq -r '.hooks.PreToolUse[].hooks[].command | select(contains("practices/guard.sh"))' "$B/.claude/settings.json")" &&
    write="$(jq -n --arg p "$B/a.txt" '{tool_input: {file_path: $p, content: "STOP"}}')" &&
    decision="$(CLAUDE_PROJECT_DIR="$B" sh -c "$hook" <<<"$write" | jq -r .hookSpecificOutput.permissionDecision)" &&
    [ "$decision" = deny ]
}
check "in a project made from a stack template, the practices hook hands each edit to the stack's checks" stops_in_a_bundled_project
jq '.env.CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH = "2"' "$B/.claude/settings.project.json" >"$OUT/settings.project.json"
mv "$OUT/settings.project.json" "$B/.claude/settings.project.json"
commit "$B" 'Add a setting of the project'
(cd "$B" && uvx --quiet copier update --quiet --defaults -a .copier-answers.stack.yaml --vcs-ref v2)
check "the update keeps the project's own settings, though the release changes their seed" \
  jq -e '.env.CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH == "2"' "$B/.claude/settings.project.json"
check "copier update across a bundled release delivers this template's change, without --trust" bash -c "
  [ -f '$B/update-probe.txt' ] && [ ! -e '$B/.claude/skills/commit/SKILL.md' ] && grep -qx '_commit: v2' '$B/.copier-answers.stack.yaml'"
check "the update keeps the files both layers seed once" bash -c "
  cmp -s '$OUT/src/template/renovate.json' '$B/renovate.json' && cmp -s '$OUT/src/tests/stack/template/Makefile' '$B/Makefile'"
check "bundle.sh refuses a stack template that has its own copy of a file it bundles" bash -c "
  mkdir -p '$OUT/clash/template' && cp '$OUT/src/template/renovate.json' '$OUT/clash/template/' && ! bash '$OUT/src/bundle.sh' '$OUT/clash'"
check "bundle.sh refuses a folder with no template, and copies nothing into it" bash -c "
  mkdir -p '$OUT/no-template' && ! bash '$OUT/src/bundle.sh' '$OUT/no-template' && [ ! -e '$OUT/no-template/template' ]"

# This repository is a project of its own template: on a copy of the working tree, make render
# must leave .claude/ and .github/ as they are.
mkdir -p "$OUT/self"
(cd "$ROOT" && tar --exclude .git -cf - .) | tar -xf - -C "$OUT/self"
harness_in_step() {
  local drift
  make -s -C "$OUT/self" render >/dev/null || return 1
  drift="$(
    diff -rq "$ROOT/.claude" "$OUT/self/.claude"
    diff -rq "$ROOT/.github" "$OUT/self/.github"
  )"
  [ -n "$drift" ] || return 0
  sed "s#$OUT/self#render#g; s#$ROOT#repository#g; s/^/FAIL /" <<<"$drift"
  return 1
}
check "this repository's harness and workflows are in step with the template (make render changes nothing)" harness_in_step

report
