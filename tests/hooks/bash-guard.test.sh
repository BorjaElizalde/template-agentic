#!/usr/bin/env bash
# Table-driven regression suite for .claude/hooks/bash-guard.sh in a project rendered from the
# template.
# Run from the repository's root: bash tests/hooks/bash-guard.test.sh <project>
# Exit 2 = guard blocked, 0 = guard allowed. Every case documents a policy decision or a class
# that once regressed or bypassed.
set -uo pipefail
. tests/check.sh
PROJECT="$(cd "$1" && pwd)"

check_run() { # check_run <name> <workflow> <status> <conclusion> [<started at>]
  printf '{"__typename":"CheckRun","name":"%s","workflowName":"%s","status":"%s","conclusion":"%s","startedAt":"%s"}' \
    "$1" "$2" "$3" "$4" "${5:-}"
}
status_context() { printf '{"__typename":"StatusContext","context":"%s","state":"%s"}' "$1" "$2"; }
GATE_NAME=gate
GATE="$(check_run "$GATE_NAME" Gate COMPLETED SUCCESS)"
FAILED="$(check_run test Test COMPLETED FAILURE)"

# A stub gh answers the guard's PR lookup with the PR's JSON in the shape gh prints.
STUB="$(mktemp -d)"
trap 'rm -rf "$STUB"' EXIT
H=1111111111111111111111111111111111111111
{
  echo '#!/usr/bin/env bash'
  declare -p H GATE FAILED
} >"$STUB/gh"
cat >>"$STUB/gh" <<'EOF'
[ "$1 $2" = "pr view" ] || exit 1
shift 2
pr="" repo=""
while [ $# -gt 0 ]; do
  case "$1" in
    -R|--repo) repo="$2"; shift ;;
    --json|--jq) shift ;;
    -*) ;;
    *) [ -n "$pr" ] || pr="${1##*/}" ;;
  esac
  shift
done
if [ -z "$repo" ]; then
  url="$(git remote get-url origin 2>/dev/null)" && repo="${url#https://github.com/}" && repo="${repo%.git}"
fi
pr_json() {  # pr_json <base> <head> <checks>
  printf '{"baseRefName":"%s","headRefName":"%s","headRefOid":"%s","url":"https://github.com/%s/pull/%s","statusCheckRollup":[%s]}\n' \
    "$1" "$2" "$H" "${repo:-acme/app}" "${pr:-1}" "$3"
}
case "$pr" in
  11) pr_json develop feat/x "$GATE" ;;
  12) pr_json staging develop "$GATE" ;;
  13) pr_json main staging "$GATE" ;;
  14) pr_json feat/x fix/y "$GATE" ;;
  15) pr_json main feat/x "$GATE" ;;
  16) pr_json staging bugfix/x "$GATE" ;;
  17) pr_json develop feat/x "$GATE,$FAILED" ;;
  "") pr_json feat/x fix/y "$GATE" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$STUB/gh"
export PATH="$STUB:$PATH"

# Each guard copy below runs beside a fixture answer and origin, so the cases never depend on the
# answers this project was rendered with.
fixture() { # fixture <dir> <agent_merges> [<origin>]
  mkdir -p "$1/.claude/hooks"
  cp "$PROJECT"/.claude/hooks/{bash-guard.sh,bash-guard.jq,pr-checks.jq} "$1/.claude/hooks/"
  printf 'AGENT_MERGES=%s\n' "$2" >"$1/.claude/agentic.conf"
  git init -q "$1"
  [ -z "${3:-}" ] || git -C "$1" remote add origin "$3"
}
fixture "$STUB/off" false https://github.com/Acme/App.git
fixture "$STUB/on" true https://github.com/Acme/App.git
fixture "$STUB/on-ssh" true git@github.com:acme/app.git
fixture "$STUB/on-no-origin" true
git init -q "$STUB/other"
git -C "$STUB/other" remote add origin https://github.com/other/app.git
GUARD="$STUB/off/.claude/hooks/bash-guard.sh"

# The guard blocks a commit in a main checkout, so the folder a case runs in decides its verdict.
# Every case runs in $STUB, which is no repo; the main-checkout cases name their repo with cd.
git init -q "$STUB/repo"
git -C "$STUB/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$STUB/repo" worktree add -q --detach "$STUB/worktree"
git -C "$STUB/repo" worktree add -q -b feat/7-first "$STUB/task" # the worktree of the task of issue 7
git -C "$STUB/repo" worktree add -q -b develop "$STUB/develop"   # a checkout on a protected branch

guard() { (cd "$STUB" && jq -n --arg c "$2" '{tool_input:{command:$c}}' | bash "$1"); } # guard <guard> <command>
guard_case() { check "($2) $3" exits "$2" guard "$1" "$4"; }                            # guard_case <guard> <want> <desc> <command>
t() { guard_case "$GUARD" "$@"; }
t_on() { guard_case "$STUB/on/.claude/hooks/bash-guard.sh" "$@"; }
says() { # says <phrase> <desc> <command>: the opt-in guard blocks, naming <phrase>
  check "(says) $2" names "$1" guard "$STUB/on/.claude/hooks/bash-guard.sh" "$3"
}
verdict() { # verdict <checks>: the verdict on a PR with those checks
  jq -r -L "$PROJECT/.claude/hooks" 'import "pr-checks" as checks; checks::verdict' <<<"{\"statusCheckRollup\": [$1]}"
}
verdict_is() { check "($1) $2" prints "$1" verdict "$3"; } # verdict_is <verdict> <desc> <checks>

echo "-- protected pushes (must block)"
t 2 "push main" 'git push origin main'
t 2 "push staging" 'git push origin staging'
t 2 "push develop" 'git push origin develop'
t 2 "push quoted main" 'git push origin "main"'
t 2 "push single-quoted staging" "git push origin 'staging'"
t 2 "push full ref" 'git push origin refs/heads/main'
t 2 "push refspec to full ref" 'git push origin HEAD:refs/heads/main'
t 2 "push quoted full ref" 'git push origin "refs/heads/staging"'
t 2 "force refspec" 'git push origin +main'
t 2 "deletion refspec" 'git push origin :main'
t 2 "refspec to main" 'git push origin HEAD:main'
t 2 "quoted refspec to main" 'git push origin "HEAD:main"'
t 2 "force push main" 'git push --force origin main'
t 2 "lease still direct-push-blocked" 'git push --force-with-lease origin main'
t 2 "push main, then a comment that names push" 'git push origin main # push the release'
t 2 "push main, joined to a redirection" 'git push origin main>/dev/null'
t 2 "push main after a redirection of errors to output" "cd $STUB/task && git push 2>&1 origin main"
t 2 "push main after a redirection of all output" "cd $STUB/task && git push &>/dev/null origin main"

echo "-- a push that names no branch, or names it as HEAD or @, writes the branch its checkout is on"
t 2 "no refspec" "cd $STUB/develop && git push"
t 2 "no refspec, then another command" "cd $STUB/develop && git push && gh pr create --fill"
t 2 "no refspec, then another command after ;" "cd $STUB/develop && git push; gh pr create --fill"
t 2 "no refspec, output piped on" "cd $STUB/develop && git push origin 2>&1 | tail -3"
t 2 "no refspec, output to a file" "cd $STUB/develop && git push origin > /dev/null"
t 2 "no refspec, errors to a file" "cd $STUB/develop && git push origin 2>push.log"
t 2 "no refspec, before a comment" "cd $STUB/develop && git push # ship it"
t 2 "no refspec, after an option's value" "cd $STUB/develop && git push -o ci.skip origin"
t 2 "no refspec, after a long option's value" "cd $STUB/develop && git push --recurse-submodules no origin"
t 2 "no refspec, after a -c that names push" "cd $STUB/develop && git -c push.default=current push origin"
t 2 "HEAD" "cd $STUB/develop && git push origin HEAD"
t 2 "@" "cd $STUB/develop && git push origin @"
t 2 "HEAD after an option" "cd $STUB/develop && git push -u origin HEAD"
t 2 "forced HEAD" "cd $STUB/develop && git push origin +HEAD"
t 2 "quoted HEAD" "cd $STUB/develop && git push origin \"HEAD\""
t 0 "HEAD in a task's worktree" "cd $STUB/task && git push -u origin HEAD"
t 0 "no refspec in a task's worktree" "cd $STUB/task && git push"
t 0 "another branch by name" "cd $STUB/develop && git push origin feat/x"
t 0 "deleting another branch" "cd $STUB/develop && git push origin --delete feat/x"
t 0 "HEAD to another branch" "cd $STUB/develop && git push origin HEAD:refs/heads/feat/x"
t 0 "another branch by name, after a redirection of errors to output" "cd $STUB/develop && git push 2>&1 origin feat/x"

echo "-- a push of every branch writes the protected ones (must block)"
t 2 "--all" 'git push --all origin'
t 2 "--branches" 'git push --branches origin'
t 2 "--mirror" 'git push --mirror origin'
t 2 "pattern refspec" "git push origin 'refs/heads/*'"
t 2 "matching refspec" 'git push origin :'
says "every branch" "the block of --all names every branch, on a protected checkout too" "cd $STUB/develop && git push --all origin"

echo "-- a push to a branch that the shell works out is one the guard cannot read (must block)"
t 2 "a variable" "cd $STUB/task && git push origin \"\$b\""
t 2 "a command's output" "cd $STUB/task && git push -u origin \"\$(git branch --show-current)\""
says "as HEAD" "the block names HEAD as the way to push the current branch" "git push origin \"\$b\""

echo "-- mixed quoting (a stray quote must not shift span pairing and hide a real push)"
t 2 "inch mark in commit msg" 'git commit -m '"'"'fix: 5" gap'"'"' && git push origin main && echo "done"'
t 2 "double quote inside single" 'echo '"'"'a"b'"'"' ; git push origin main ; echo "c"'
t 2 "escaped quote inside double" 'git commit -m "say \"x" && git push origin main && echo "ok"'
t 2 "escaped quote inside \$''" "echo \$'it\\'s' && git push origin main"
t 2 "an escaped \$ before ( inside double quotes" "echo \"\\\$(\"; git push origin main"

echo "-- a comment ends at its line's end, whatever quote it holds"
t 2 "an apostrophe in a comment" $'git status # don\'t worry\ngit push origin main'
t 2 "a double quote in a comment" $'git status # say "hi\ngit push origin main'
t 2 "an apostrophe in a comment, then a commit past the hooks" $'git status # don\'t worry\ngit commit --no-verify -m x'
t 2 "a # inside a word starts no comment" 'git push origin feat/x#1 main'
t 2 "a # after an escaped blank starts no comment" 'echo a\ #b; git push origin main'
t 2 "a # after a \$( ) starts no comment" "echo \$(date)#x; git push origin main"
t 2 "a # after an empty '' starts no comment" "echo ''#x; git push origin main"
t 2 "a # after an empty \"\" starts no comment" 'echo ""#x; git push origin main'

echo "-- a folder that cd or git -C names in quotes, or after another cd"
t 2 "commit after cd to a quoted main checkout" "cd \"$STUB/repo\" && git commit -m x"
t 2 "push after cd to a single-quoted checkout on develop" "cd '$STUB/develop' && git push"
t 2 "commit -C a quoted main checkout" "git -C \"$STUB/repo\" commit -m x"
t 2 "commit after a second cd" "cd $STUB/worktree && cd $STUB/repo && git commit -m x"
t 2 "commit after a cd from the folder of the cd before it" "cd $STUB && cd repo && git commit -m x"
t 0 "commit after a cd in a subshell, which moves the subshell only" "(cd $STUB/repo) && git commit -m x"
t 2 "push after a cd that moves only its subshell" "(cd /tmp && ls) && cd $STUB/develop && git push"
t 2 "commit after a cd that moves only its \$( )" "w=\$(cd $STUB/worktree && pwd) && cd $STUB/repo && git commit -m x"

echo "-- a command in ( ), \$( ) or backticks, or named by its path (must block)"
t 2 "push in a subshell" '(git push origin main)'
t 2 "push in \$( )" "x=\$(git push origin main)"
t 2 "push in backticks" "x=\`git push origin main\`"
t 2 "push in \$( ) in double quotes" "echo \"\$(git push origin main)\""
t 2 "push by git's path" '/usr/bin/git push origin main'
t 2 "push of the current branch in a subshell after cd" "(cd $STUB/develop && git push)"
t 2 "switch in a subshell" '(git switch develop)'
t 2 "commit --no-verify by git's path" '/usr/bin/git commit --no-verify -m x'
t 2 "merge in a subshell" '(gh pr merge 11 --merge)'
t 2 "rm -rf root by rm's path" '/bin/rm -rf /'
t 2 "push that bash -c runs, by bash's path" '/bin/bash -c "git push origin main"'

echo "-- a word before the program can end in a program's name too (must block)"
t 2 "push after an assignment of a shell's path" 'SHELL=/bin/bash git push origin main'
t 2 "push after env and the assignment" 'env SHELL=/bin/bash git push origin main'
t 2 "push with git's own -c after the assignment" 'SHELL=/bin/bash git -c x=y push origin main'
t 2 "merge after the assignment" 'SHELL=/bin/bash gh pr merge 11 --merge'
t 2 "rm -rf root after the assignment" 'SHELL=/bin/sh rm -rf /'
t 2 "push after an option's value" 'env -C /srv/git git push origin main'
t 2 "push after a redirection" '>/tmp/sh git push origin main'
t 2 "push that a script gets as its arguments" 'bash run.sh git push origin main'
t 2 "commit past a hook whose name ends in a shell's" 'SKIP=lint,/bin/sh git commit -m x'

echo "-- a quoted word stays one word"
t 2 "no refspec, after an option's quoted value with a space" "cd $STUB/develop && git push -o \"ci.skip extra\" origin"
t 0 "a refspec to another branch whose source the shell works out" "cd $STUB/task && git push origin \"\$(git rev-parse HEAD):refs/heads/feat/x\""

echo "-- a heredoc's body is data when its delimiter is quoted, and a shell reads it as commands"
t 2 "an apostrophe in a quoted heredoc, then a push" $'cat <<\'EOF\'\ndon\'t\nEOF\ngit push origin main'
t 2 "an apostrophe in each of two heredocs on a line, then a push" $'cat <<\'A\' - <<\'B\'\nit\'s\nA\nit\'s\nB\ngit push origin main'
t 2 "a tab-indented heredoc, then a push" $'cat <<-\'EOF\'\n\tdon\'t\n\tEOF\ngit push origin main'
t 0 "a quoted heredoc's prose names a command in parentheses" $'gh pr comment --body-file - <<\'EOF\'\nit runs (git push origin main)\nEOF'
t 0 "a quoted heredoc in \$( ) in double quotes" $'gh pr create --body "$(cat <<\'EOF\'\nit runs `git push origin main`\nEOF\n)"'
t 2 "a nested command in an unquoted heredoc" $'cat <<EOF\n$(git push origin main)\nEOF'
t 0 "prose in an unquoted heredoc" $'cat <<EOF\nnever git push origin main\nEOF'
t 2 "a heredoc that a shell reads" $'bash <<\'EOF\'\ngit push origin main\nEOF'
t 2 "a heredoc piped to a shell" $'cat <<\'EOF\' | sh\ngit push origin main\nEOF'
t 2 "a heredoc with no line that ends it, read as commands" $'cat <<\'EOF\'\ngit push origin main'
t 2 "a single-quoted delimiter with a blank, then a push" $'cat <<\'E O F\'\nbody\nE O F\ngit push origin main'
t 2 "a double-quoted delimiter with a blank, then a push" $'cat <<"E O F"\nbody\nE O F\ngit push origin main'
t 0 "a quoted heredoc after a shell that runs a script" $'bash x.sh && gh pr comment 1 --body-file - <<\'EOF\'\nit runs `git push origin main`\nEOF'

echo "-- other reliable blocks"
t 2 "rm -rf root" 'rm -rf /'
t 2 "rm -rf home" 'rm -rf ~'
t 2 "rm -rf \$HOME" "rm -rf \$HOME"
t 2 "rm -rf quoted \$HOME" "rm -rf \"\$HOME\""
t 2 "rm -rf \${HOME}" "rm -rf \${HOME}"
t 2 "rm -rf everything under root" 'rm -rf /*'
t 2 "rm -rf everything under home" 'rm -rf ~/*'
t 0 "rm -rf a folder under \$HOME" "rm -rf \$HOME/build"
t 0 "rm -rf a quoted folder under \$HOME" "rm -rf \"\$HOME/build\""
t 2 "reset hard origin main" 'git reset --hard origin/main'
t 2 "reset hard after -C" 'git -C x reset --hard origin/main'
t 2 "reset hard onto a commit before origin main's tip" "cd $STUB/task && git reset --hard origin/main~1"
t 2 "switch existing branch" 'git switch develop'
t 2 "switch after -c" 'git -c x=y switch main'
t 2 "push after --attr-source and its value" 'git --attr-source HEAD push origin main'
t 2 "switch from a task's worktree to develop" "cd $STUB/task && git switch develop"
t 2 "switch from a task's worktree to a branch of another task" "cd $STUB/task && git switch feat/71-other"
t 2 "switch the main checkout to a task's branch" "cd $STUB/repo && git switch feat/7-first"

echo "-- a guard that cannot read the command fails, and Claude Code then blocks the command"
mkdir "$STUB/no-jq"
guard_without_jq() { (cd "$STUB" && PATH="$STUB/no-jq" "$BASH" "$GUARD" <<<'{"tool_input":{"command":"git push origin main"}}'); }
check "(1) a guard with no jq cannot read the command, and fails" exits 1 guard_without_jq

echo "-- a command that bash -c, sh -c or eval runs is checked as if sent on its own"
t 2 "bash -c merge" 'bash -c "gh pr merge 12 --squash"'
t 2 "sh -c push" 'sh -c "git push origin main"'
t 2 "eval push" 'eval "git push origin main"'
t 2 "bash -c in bash -c" "bash -c \"bash -c 'git push origin main'\""
t 2 "push after -c and --" 'bash -c -- "git push origin main"'
t 2 "push after -c and another option" 'bash -c -e "git push origin main"'
t 2 "push after -c and an option's value" 'bash -c -o pipefail "git push origin main"'
t 2 "push after an option's value, with -c in the same word" 'bash -ceo pipefail "git push origin main"'
t 2 "push after -c and a redirection" 'bash -c 2>/dev/null "git push origin main"'
t 0 "bash -c of an allowed command" 'bash -c "git status"'
t 0 "a text that a script gets, which no shell runs" 'bash run.sh "never git push origin main"'
t 0 "bash -c commit whose msg names a push" 'bash -c "git commit -m \"a; git push origin main\""'

echo "-- merges: only 'gh pr merge <pr> --merge' and 'gh pr merge <n> --squash --match-head-commit <sha>'"
t 2 "feature PR into develop" 'gh pr merge 11 --merge'
t 2 "feature PR into main" "gh pr merge 15 --squash --match-head-commit $H"
t 2 "after cd" 'cd /tmp && gh pr merge 11 --merge'
t 2 "promotion squashed" "gh pr merge 12 --squash --match-head-commit $H"
t 2 "PR not found" 'gh pr merge 99 --merge'
t 2 "another form, into a feature branch" 'gh pr merge 14 --squash -d'
t 2 "another form, no strategy" 'gh pr merge 12'
t 2 "another form, a flag before pr" 'gh -R o/r pr merge 12 --merge'
t 2 "another form, --repo between pr and merge" 'gh pr --repo x/y merge 11 --merge'
t 2 "another form, -R between pr and merge" 'gh pr -R x/y merge 11 --merge'
t 2 "REST merge route" 'gh api -X PUT repos/o/r/pulls/14/merge'
t 2 "GraphQL merge mutation" "gh api graphql -f query='mutation { mergePullRequest(input: {pullRequestId: \"x\"}) { clientMutationId } }'"
t 0 "promotion develop→staging" 'gh pr merge 12 --merge'
t 0 "promotion staging→main" 'gh pr merge 13 --merge'
t 0 "promotion named by its URL" 'gh pr merge https://github.com/acme/app/pull/12 --merge'
t 0 "stacked PR into a feature branch" "gh pr merge 14 --squash --match-head-commit $H"
t 0 "PR lookup only" 'gh pr view 11'
t 0 "REST read of merge state" 'gh api repos/o/r/pulls/11/merge'
t 0 "the release creates a missing staging at main" "gh api repos/{owner}/{repo}/git/refs -f ref=refs/heads/staging -f sha=$H"
t 0 "msg mentions a merge" 'git commit -m "gh pr merge 11"'
t 0 "local merge into a feature branch" 'git merge origin/develop'
t 2 "without agent_merges, a green pinned squash is still the owner's" "gh pr merge 11 --squash --match-head-commit $H"

echo "-- the verdict on a PR's checks, which the merge guard and the status line both give"
READ_DRAFT="$(check_run read-draft Gate COMPLETED SUCCESS)"
READ_DRAFT_RERUN="$(check_run read-draft Gate COMPLETED SUCCESS 2026-01-01T00:00:10Z)"
READ_DRAFT_CANCELLED="$(check_run read-draft Gate COMPLETED CANCELLED 2026-01-01T00:00:00Z)"
GATE_RUNNING="$(check_run "$GATE_NAME" Gate IN_PROGRESS '')"
GATE_SKIPPED="$(check_run "$GATE_NAME" Gate COMPLETED SKIPPED)"
GATE_CANCELLED="$(check_run "$GATE_NAME" Gate COMPLETED CANCELLED)"
READ_DRAFT_RUNNING="$(check_run read-draft Gate IN_PROGRESS '')"
GATE_FROM_LINT="$(check_run "$GATE_NAME" Lint COMPLETED SUCCESS)"
LINT_PASSED="$(check_run lint Lint COMPLETED SUCCESS)"
LINT_RUNNING="$(check_run lint Lint IN_PROGRESS '')"
LINT_CANCELLED="$(check_run lint Lint COMPLETED CANCELLED)"
DOCS_SKIPPED="$(check_run docs Docs COMPLETED SKIPPED)"
NO_CONCLUSION="$(check_run test Test COMPLETED '')"
UP_TO_DATE_RUN="$(check_run up-to-date 'Branch protection' COMPLETED SUCCESS)"
BEHIND="$(status_context up-to-date FAILURE)"
LEGACY_PASSED="$(status_context legacy/ci SUCCESS)"
LEGACY_PENDING="$(status_context legacy/ci PENDING)"
verdict_is "checks passed" "every check passed, skipped or neutral, the gate among them" "$READ_DRAFT,$GATE,$DOCS_SKIPPED,$LEGACY_PASSED"
verdict_is "checks pending" "the gate still running" "$GATE_RUNNING"
verdict_is "gate not run" "no gate among the checks" "$LINT_PASSED"
verdict_is "checks failed" "a check failed" "$GATE,$FAILED"
verdict_is "checks failed" "a failed check outweighs a pending one" "$LINT_RUNNING,$FAILED"
verdict_is "checks pending" "a status still pending" "$GATE,$LEGACY_PENDING"
verdict_is "gate not run" "the gate cancelled" "$READ_DRAFT,$GATE_CANCELLED"
verdict_is "checks pending" "the gate cancelled by a newer run, whose own gate is still to come" "$READ_DRAFT_RUNNING,$GATE_CANCELLED"
verdict_is "checks failed" "a failed check outweighs a cancelled gate" "$GATE_CANCELLED,$FAILED"
verdict_is "checks failed" "a cancelled check of another workflow" "$GATE,$LINT_CANCELLED"
verdict_is "no checks" "no checks at all" ""
# An empty conclusion is not a pass, even on a check that says it completed.
verdict_is "checks failed" "a check completed with no conclusion" "$GATE,$NO_CONCLUSION"
verdict_is "checks failed" "a failed up-to-date status, though the checks passed" "$GATE,$UP_TO_DATE_RUN,$BEHIND"
verdict_is "gate not run" "the gate's check name from another workflow" "$GATE_FROM_LINT"
verdict_is "gate not run" "the gate skipped" "$GATE_SKIPPED"
verdict_is "gate not run" "the gate skipped, read-draft passed" "$READ_DRAFT,$GATE_SKIPPED"
verdict_is "checks passed" "a check counts by its newest run, not by an earlier one cancelled" "$READ_DRAFT_RERUN,$READ_DRAFT_CANCELLED,$GATE"

echo "-- agent_merges: the agent's own PR into develop, squashed, pinned to a head whose checks passed"
t_on 0 "own green PR, squash, pinned head" "gh pr merge 11 --squash --match-head-commit $H"
t_on 0 "promotion still passes" 'gh pr merge 12 --merge'
t_on 2 "pin to another commit" 'gh pr merge 11 --squash --match-head-commit 2222222222222222222222222222222222222222'
t_on 2 "a merge commit into develop" 'gh pr merge 11 --merge'
t_on 2 "--auto" "gh pr merge 11 --squash --auto --match-head-commit $H"
t_on 2 "checks not passed" "gh pr merge 17 --squash --match-head-commit $H"
t_on 2 "another repository after cd" "cd $STUB/other && gh pr merge 11 --squash --match-head-commit $H"
t_on 2 "bugfix into staging stays the owner's" "gh pr merge 16 --squash --match-head-commit $H"
t_on 2 "feature into main stays the owner's" "gh pr merge 15 --squash --match-head-commit $H"
t_on 2 "a squashed promotion still blocks" "gh pr merge 12 --squash --match-head-commit $H"
t_on 2 "REST merge route still blocks" 'gh api -X PUT repos/acme/app/pulls/11/merge'
guard_case "$STUB/on-ssh/.claude/hooks/bash-guard.sh" 0 "own repo from an ssh origin" "gh pr merge 11 --squash --match-head-commit $H"
guard_case "$STUB/on-no-origin/.claude/hooks/bash-guard.sh" 2 "no origin, so no own repository" "gh pr merge 11 --squash --match-head-commit $H"
says "--match-head-commit <sha>', word for word" "a merge in another form names the two forms" 'gh pr merge 11 --squash'
says "read 'checks failed'" "checks not passed are named by their verdict" "gh pr merge 17 --squash --match-head-commit $H"
says "only its own repository" "another repository is named as not this project's" "cd $STUB/other && gh pr merge 11 --squash --match-head-commit $H"

echo "-- skipping the commit hooks (must block)"
t 2 "commit --no-verify" 'git commit --no-verify -m "x"'
t 2 "commit -n" 'git commit -n -m "x"'
t 2 "commit -nm cluster" 'git commit -nm "x"'
t 2 "-c before commit --no-verify" 'git -c user.name=z commit --no-verify -m x'
t 2 "SKIP env on commit" 'SKIP=lint git commit -m "x"'
t 2 "quoted SKIP env on commit" 'SKIP="lint" git commit -m "x"'
t 2 "HUSKY=0 on commit" 'HUSKY=0 git commit -m "x"'
t 2 "exported SKIP, later commit" 'export SKIP=lint && git commit -m "x"'
t 2 "hooksPath override on commit" 'git -c core.hooksPath=/dev/null commit -m "x"'
t 2 "hooksPath set persistently" 'git config core.hooksPath /dev/null'
t 2 "hooksPath override in lowercase, as git reads a key whatever its case" 'git -c core.hookspath=/dev/null commit -m "x"'
t 2 "hooksPath set persistently in uppercase" 'git config CORE.HOOKSPATH /dev/null'
t 2 "push --no-verify" 'git push --no-verify origin feat/x'
t 2 "no-verify after a quoted msg" 'git commit -m "x" --no-verify'
t 2 "heredoc commit with --no-verify" $'git commit --no-verify -F - <<\'EOF\'\nx\nEOF'

echo "-- committing in a main checkout (must block); a linked worktree may commit"
t 2 "commit after cd to a main checkout" "cd $STUB/repo && git commit -m \"x\""
t 2 "commit -C a main checkout" "git -C $STUB/repo commit -m \"x\""
t 0 "commit in a linked worktree" "cd $STUB/worktree && git commit -m \"x\""

echo "-- a new project's setup: its first commit, then the push that creates the protected branches"
git init -q --bare "$STUB/remote.git"
git init -q -b main "$STUB/new"
git -C "$STUB/new" remote add origin "$STUB/remote.git"
t 0 "first commit, in the main checkout of a repository with no commit" "cd $STUB/new && git commit -m \"x\""
git init -q -b main "$STUB/broken"
echo "$H" >"$STUB/broken/.git/refs/heads/main"
t 2 "commit in a repository whose branch points at a missing object" "cd $STUB/broken && git commit -m \"x\""
git -C "$STUB/new" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$STUB/new" symbolic-ref HEAD refs/heads/unborn
t 2 "commit on an unborn branch of a repository that holds a commit" "cd $STUB/new && git commit -m \"x\""
t 0 "push that creates main, staging and develop on a remote with no branch" "cd $STUB/new && git push origin main main:staging main:develop"
t 0 "the same push after an option" "cd $STUB/new && git push --quiet origin main main:staging main:develop"
git -C "$STUB/new" symbolic-ref HEAD refs/heads/main
t 0 "push of HEAD on main to a remote with no branch" "cd $STUB/new && git push -u origin HEAD"
t 0 "push of every branch to a remote with no branch" "cd $STUB/new && git push --all origin"
t 2 "push that names no remote, though the remote has no branch" "cd $STUB/new && git push"
t 2 "protected push to a remote that does not answer" "cd $STUB/new && git push upstream main"
git -C "$STUB/repo" push -q "$STUB/remote.git" HEAD:refs/heads/feat/x
t 2 "protected push once the remote has a branch" "cd $STUB/new && git push origin main main:staging main:develop"
git -C "$STUB/new" fetch -q origin
git -C "$STUB/remote.git" update-ref -d refs/heads/feat/x
t 2 "protected push from a repository that knows a branch of the remote, though the remote lost it" "cd $STUB/new && git push origin main main:staging main:develop"
t 0 "the main checkout creates its develop from origin's" "cd $STUB/new && git switch -c develop origin/develop"

echo "-- false positives (must pass)"
t 0 "msg only mentions --no-verify" 'git commit -m "never use --no-verify"'
t 0 "msg mentions SKIP=" 'git commit -m "document SKIP=lint"'
t 0 "msg starts with SKIP=" 'git commit -m "x" -m "SKIP=lint is set in CI"'
t 0 "msg mentions core.hooksPath" 'git commit -m "document core.hooksPath"'
t 0 "heredoc msg mentions --no-verify" $'git commit -F - <<\'EOF\'\nBlock hook skips\n\n- never pass --no-verify or -n\nEOF'
# A reviewer posts its report from a quoted heredoc, and writes each command in it in backticks.
t 0 "review names git cmds in backticks" $'gh pr comment --body-file - <<\'EOF\'\n## Code review\n- it runs `git push origin main`, then `git switch main`\nEOF'
t 0 "commit msg names a switch after a separator" 'git commit -m "x; git switch main"'
t 0 "commit msg names rm -rf of root" 'git commit -m "never rm -rf /"'
t 0 "the word push in a git command that is no push" "cd $STUB/develop && git log --grep push"
t 0 "amend --no-edit" 'git commit --amend --no-edit'
t 0 "signoff flag" 'git commit -s -m "x"'
t 0 "push -n is a dry run" 'git push -n origin feat/x'
t 0 "commit msg mentions main" 'git commit -m "align with main"'
t 0 "commit msg with push+main prose" 'git commit -m "push to main later"'
t 0 "separator inside quoted prose" 'git commit -m "talk ; git push origin main"'
t 0 "push feat + pr base main" 'git push origin feat/x && gh pr create --base main'
t 0 "commit main msg then push feat" 'git commit -m "main" && git push origin feat/x'
t 0 "branch name contains main" 'git push origin fix/main-page'
t 0 "full ref to unprotected branch" 'git push origin refs/heads/feat/x'
t 0 "protected branch as the source only" 'git push origin main:refs/heads/feat/review'
t 0 "prose only" 'echo "deploy to staging"'
t 0 "new branch switch" 'git switch -c feat/new-thing'
t 0 "switch from a task's worktree to another branch of its task" "cd $STUB/task && git switch feat/7-first-9"
t 0 "the same switch with -C" "git -C $STUB/task switch fix/7-follow-up"
t 0 "lease on feature branch" 'git push --force-with-lease origin feat/x'
LARGE_BODY="$(awk 'BEGIN{for(i=0;i<200;i++) printf "\"old\" | \"new\" row%d ", i}')"
t 0 "large push + quoted PR body" "git push origin feat/x && gh pr create --body \"$LARGE_BODY\""

report
