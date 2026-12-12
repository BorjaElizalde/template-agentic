#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Bash guard: the git and shell policy of the worktree workflow.
# It reads the command as the shell does: it splits the command into simple commands, and each
# simple command into its words, then runs each check on the words.
# Pure bash 3.2 regex via [[ =~ ]] — NO grep (grep can be a ugrep shim, which
# mis-parses flags like --force-with-lease).
# -f: the guard splits command text into words, and must never expand it into file names.
set -fuo pipefail
# Bytes, not characters: each character the reading looks for is ASCII, and bash takes a string
# apart several times faster in bytes.
LC_ALL=C

COMMAND="$(jq -r '.tool_input.command')"

# agentic.conf is read line by line, never sourced, so the guard runs no code but its own.
HERE="$(cd "$(dirname "$0")" && pwd)"
AGENT_MERGES=false
if [ -f "$HERE/../agentic.conf" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in AGENT_MERGES=*) AGENT_MERGES="${line#AGENT_MERGES=}" ;; esac
  done <"$HERE/../agentic.conf"
fi

RE_GIT='(^|/)git$'
RE_GH='(^|/)gh$'
RE_RM='(^|/)rm$'
RE_SHELL='(^|/)(ba|da|k|z)?sh$'
RE_SHELL_C='^-[a-zA-Z]*c[a-zA-Z]*$'
RE_TASK_BRANCH='^[^/]+/([0-9]+)-'
RE_PROT_BRANCH='^(develop|staging|main)$'
RE_PROT_REMOTE_BRANCH='^(origin|upstream)/(main|staging|develop)([~^@]|$)'
RE_RM_FORCE='^-([a-zA-Z]*[rR][a-zA-Z]*f|[a-zA-Z]*f[a-zA-Z]*[rR])[a-zA-Z]*$'
RE_RM_TARGET='^(/|~|[$]HOME|[$][{]HOME[}])/?[*]?$'
RE_NO_VERIFY='^--no-verify(=|$)'
RE_SHORT_N='^-[a-zA-Z]*n[a-zA-Z]*$'
RE_HOOK_ENV='^(SKIP|HUSKY)=.'
RE_HOOKS_PATH='^(--config-env=)?core\.hooksPath'
RE_API_REST_MERGE='pulls/[^[:space:]/]+/merge([^a-zA-Z_-]|$)'
RE_API_PUT='(-X|--method)[[:space:]=]*(PUT|put)'
RE_API_GRAPHQL_MERGE='mergePullRequest|enablePullRequestAutoMerge'
RE_GH_URL='github\.com[:/]+([^/]+/[^/]+)$'
# The rest of a heredoc's operator after its first <: an optional -, then the delimiter word.
RE_HEREDOC='^<(-?)[[:blank:]]*([^[:space:];&|()<>]+)'

block() {
  echo "Blocked: $1" >&2
  exit 2
}

# The place of the first word that matches the regex $1, among the words after $1: AT.
find_word() {
  local re="$1" word
  AT=0
  shift
  for word; do
    AT=$((AT + 1))
    [[ "$word" =~ $re ]] && return 0
  done
  return 1
}

# The folder that the word $2 of cd or git -C names, read from the folder $1: FOLDER.
folder() {
  case "$2" in
    /*) FOLDER="$2" ;;
    *) FOLDER="$1/$2" ;;
  esac
}

# Does the repository in the folder $1 hold no commit? A query that fails answers no.
repository_is_empty() {
  local newest
  newest="$(git -C "$1" rev-list -n 1 --all 2>/dev/null)" && [ -z "$newest" ]
}

# Does the remote $1 hold no branch? A repository that knows a branch of the remote answers no
# itself, so the block of a push there never waits for the network. Else ls-remote decides: it
# exits 2 only when the remote answers and has none, so a remote that does not answer counts as
# holding one.
remote_is_empty() {
  local known
  known="$(git -C "$gitdir" for-each-ref --count=1 "refs/remotes/$1" 2>/dev/null)" || return 1
  [ -z "$known" ] || return 1
  git -C "$gitdir" ls-remote --exit-code "$1" 'refs/heads/*' >/dev/null 2>&1
  [ $? = 2 ]
}

# --- The checks, on the words of one simple command ---
# Each check finds its program among the words, so a path or a word such as sudo before it changes
# nothing. A SKIP or HUSKY that an earlier command exported reaches each later commit.
HOOK_ENV_EXPORTED=""
check_command() {
  if [ "$1" = export ] && find_word "$RE_HOOK_ENV" "$@"; then HOOK_ENV_EXPORTED=1; fi
  check_wrapped "$@"
  check_rm "$@"
  check_gh "$@"
  check_git "$@"
}

# The command that bash -c, sh -c or eval runs is read as commands too, with its line ends back.
check_wrapped() {
  local text
  if find_word '^eval$' "$@"; then
    text="${*:AT+1}"
    read_text "${text//$QUOTED_NL/$NL}" none
  fi
  find_word "$RE_SHELL" "$@" || return 0
  shift "$AT"
  while [ $# -gt 1 ]; do
    if [[ "$1" =~ $RE_SHELL_C ]]; then
      read_text "${2//$QUOTED_NL/$NL}" none
      return 0
    fi
    shift
  done
}

# Block rm -rf of the filesystem's root or the home folder.
check_rm() {
  local word force=""
  find_word "$RE_RM" "$@" || return 0
  shift "$AT"
  for word; do
    [[ "$word" =~ $RE_RM_FORCE ]] && force=1
    [ -n "$force" ] && [[ "$word" =~ $RE_RM_TARGET ]] &&
      block "'rm -rf' targeting filesystem root or home directory."
  done
  return 0
}

# Block a PR merge in another form or into a protected branch, and the API merge routes. The API
# routes are read on the words joined: the route is usually quoted.
check_gh() {
  local word prev="" after
  find_word "$RE_GH" "$@" || return 0
  after="${*:AT+1}"
  if [ "${*:AT+1:1}" = api ] && { [[ "$after" =~ $RE_API_GRAPHQL_MERGE ]] ||
    { [[ "$after" =~ $RE_API_REST_MERGE ]] && [[ "$after" =~ $RE_API_PUT ]]; }; }; then
    block "merging through the GitHub API. Use 'gh pr merge', which checks the PR's base branch."
  fi
  for word in "${@:AT+1}"; do
    if [ "$prev $word" = "pr merge" ]; then
      MERGE_WHY=""
      merges_protected "$@" && block "$MERGE_WHY"
      return 0
    fi
    prev="$word"
  done
}

# Does this gh pr merge command merge a PR into a protected branch? MERGE_WHY then says why. The
# guard reads a merge only in the two forms the skills write, word for word, and blocks any other
# form. Only GitHub knows the base, so the PR is looked up, and a failed lookup blocks. A promotion
# passes only as a merge commit: a squash gives the target commits the source never had. With
# agent_merges, agent_may_merge decides a PR into develop.
merges_protected() {
  local pr strategy match="" out base head oid prrepo verdict
  if [ $# = 5 ] && [ "$1 $2 $3 $5" = "gh pr merge --merge" ] && [[ "$4" != -* ]]; then
    pr="$4" strategy=merge
  elif [ $# = 7 ] && [ "$1 $2 $3 $5 $6" = "gh pr merge --squash --match-head-commit" ] && [[ "$4" != -* ]]; then
    pr="$4" strategy=squash match="$7"
  else
    MERGE_WHY="merging a PR in a form the guard does not read. Merge as 'gh pr merge <pr> --merge' or 'gh pr merge <n> --squash --match-head-commit <sha>', word for word."
    return 0
  fi
  out="$(cd "$dir" 2>/dev/null && gh pr view "$pr" --json baseRefName,headRefName,headRefOid,url,statusCheckRollup \
    2>/dev/null | jq -r -L "$HERE" 'include "bash-guard"; merge_lookup' 2>/dev/null)" || out=""
  read -r base head oid prrepo verdict <<<"$out"
  if [ -z "$base" ]; then
    MERGE_WHY="merging a PR whose base branch could not be looked up; it may be develop, staging or main. Leave the merge to the owner."
    return 0
  fi
  [[ "$base" =~ $RE_PROT_BRANCH ]] || return 1
  case "$head>$base" in
    "develop>staging" | "staging>main")
      [ "$strategy" = merge ] && return 1
      MERGE_WHY="merging the promotion $head → $base as a squash. A squash gives $base commits $head never had, so the branches drift apart and the next promotion conflicts: merge it with --merge."
      return 0
      ;;
  esac
  if [ "$base" = develop ] && [ "$AGENT_MERGES" = true ]; then
    agent_may_merge && return 1
    return 0
  fi
  MERGE_WHY="merging a PR into '$base'. Nothing lands on develop, staging or main without the owner: leave the merge to them."
}

# In a project that answered agent_merges, may the agent merge this PR into develop? It reads the
# caller's lookup and form. Every condition must hold, else MERGE_WHY names the first that fails.
agent_may_merge() {
  local own
  own="$(own_repo)"
  if [ -z "$own" ] || [ "$prrepo" != "$own" ]; then
    MERGE_WHY="merging a PR of '$prrepo' into develop. This project lets the agent merge only its own repository's PRs${own:+ ($own)}: leave this merge to the owner."
  elif [ "$strategy" != squash ]; then
    MERGE_WHY="merging into develop as a merge commit: develop takes squash merges."
  elif [ "$match" != "$oid" ]; then
    MERGE_WHY="merging into develop without pinning the head the checks ran on: pass --match-head-commit $oid, the PR's head, so a later push cannot land unchecked."
  elif [ "$verdict" != "checks passed" ]; then
    MERGE_WHY="merging into develop while the checks on $oid read '$verdict', not 'checks passed'. Wait with 'gh pr checks <n> --watch', then merge."
  else
    return 0
  fi
  return 1
}

# The owner/name this guard's own checkout pushes to, lowercased, from its origin URL; empty when
# there is none.
own_repo() {
  local url
  url="$(git -C "$HERE" remote get-url origin 2>/dev/null)" || return 0
  url="${url%/}"
  url="${url%.git}"
  [[ "$url" =~ $RE_GH_URL ]] || return 0
  printf '%s\n' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]'
}

# Run the check of the git subcommand, in the folder git runs in. A SKIP or HUSKY before git
# reaches a commit. Before the subcommand come git's options; `git help git` lists those that take
# the next word as their value. -c, --config-env and git config set core.hooksPath, and git reads
# a config key whatever its case.
check_git() {
  local gitdir="$dir" sets_hook_env="" at
  find_word "$RE_GIT" "$@" || return 0
  at="$AT"
  find_word "$RE_HOOK_ENV" "${@:1:at-1}" && sets_hook_env=1
  shift "$at"
  shopt -s nocasematch
  find_word "$RE_HOOKS_PATH" "$@" && block_hook_skip
  shopt -u nocasematch
  while [ $# -gt 0 ]; do
    case "$1" in
      -C)
        folder "$gitdir" "${2-}"
        gitdir="$FOLDER"
        shift
        ;;
      -c | --git-dir | --work-tree | --namespace | --config-env) shift ;;
      -*) ;;
      *) break ;;
    esac
    shift
  done
  case "${1-}" in
    push) check_push "${@:2}" ;;
    commit) check_commit "${@:2}" ;;
    switch | checkout) check_switch "$@" ;;
    reset) check_reset "${@:2}" ;;
  esac
}

# The commit hooks are the only check some files get before CI, so a skipped hook lands unchecked
# code.
block_hook_skip() {
  block "skipping the commit hooks. Fix what the hook reports; if a hook itself is broken, tell the user."
}

# Block a push to a protected branch of a remote that holds a branch, and a push past the hooks.
# A push to a remote with none creates its first branches, so it overwrites no work. git reads the
# words after `push` as [<option>...] [<repository> [<refspec>...]], and pushes the checkout's
# branch when they name no refspec and none of --all, --branches and --mirror, which stand for
# refspecs. `git push -h` lists the options that take their value as the next word. `-n` is
# --dry-run for push.
check_push() {
  local word skip_next="" repository="" refspecs=0 writes="" branch
  branch="$(git -C "$gitdir" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  PUSH_WHY=""
  for word; do
    [[ "$word" =~ $RE_NO_VERIFY ]] && block_hook_skip
    if [ -n "$skip_next" ]; then
      skip_next=""
      continue
    fi
    # A redirection's target, and the number or & of what it redirects, are no words of git's.
    case "$word" in
      *[\<\>]*)
        [[ "$word" == *[\<\>] ]] && skip_next=1
        word="${word%%[\<\>]*}"
        [[ "$word" =~ ^[0-9]*\&?$ ]] && continue
        ;;
    esac
    case "$word" in
      --all | --branches | --mirror)
        refspecs=$((refspecs + 1))
        writes_protected 'refs/heads/*' && writes=1
        ;;
      -o | --push-option | --repo | --receive-pack | --exec | --recurse-submodules) skip_next=1 ;;
      -*) ;;
      *)
        if [ -z "$repository" ]; then
          repository="$word"
        else
          refspecs=$((refspecs + 1))
          writes_protected "$word" && writes=1
        fi
        ;;
    esac
  done
  [ "$refspecs" = 0 ] && writes_protected HEAD && writes=1
  [ -n "$writes" ] && ! remote_is_empty "$repository" && block "$PUSH_WHY"
  return 0
}

# Does a push of this refspec write a protected branch? PUSH_WHY then says how. git reads a refspec
# as [+][<src>][:<dst>] and writes <dst>, or <src> without one: every branch for no name or a
# pattern, the checkout's branch for HEAD or @. The guard cannot read a name the shell works out.
writes_protected() {
  local dst="${1##*:}"
  dst="${dst#+}"
  dst="${dst#refs/heads/}"
  case "$dst" in
    "" | *"*"*)
      PUSH_WHY="pushing every branch, the protected ones (develop/staging/main) among them. Name the branch to push."
      ;;
    *[\$\`]*)
      PUSH_WHY="pushing to '$dst', a branch the guard cannot read. Name the branch, or push the current one as HEAD."
      ;;
    HEAD | @)
      [[ "$branch" =~ $RE_PROT_BRANCH ]] || return 1
      PUSH_WHY="current branch '$branch' is protected; direct push is disabled. Open a PR instead."
      ;;
    *)
      [[ "$dst" =~ $RE_PROT_BRANCH ]] || return 1
      PUSH_WHY="direct push to a protected branch (develop/staging/main). Open a PR instead."
      ;;
  esac
}

# Block a commit past the hooks, and a commit in the PRIMARY working tree (main checkout), on any
# branch. `-n` is --no-verify for commit. The checkout check complements worktree-guard.sh: it
# catches changes that reached the main checkout another way (hand-edits, stash pop, merge) OR a
# feature branch created in the main checkout instead of a worktree. Linked worktrees are
# unaffected — git-dir equals git-common-dir only in the primary checkout. An empty repository
# takes its first commit here: it has no branch to start a worktree from or to open a PR into.
check_commit() {
  local word git_dir common_dir branch
  [ -z "$sets_hook_env$HOOK_ENV_EXPORTED" ] || block_hook_skip
  for word; do
    [[ "$word" =~ $RE_NO_VERIFY ]] || [[ "$word" =~ $RE_SHORT_N ]] && block_hook_skip
  done
  git_dir="$(git -C "$gitdir" rev-parse --absolute-git-dir 2>/dev/null)"
  common_dir="$(git -C "$gitdir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  if [ -n "$git_dir" ] && [ "$git_dir" = "$common_dir" ] && ! repository_is_empty "$gitdir"; then
    branch="$(git -C "$gitdir" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    block "committing in the main checkout (branch '$branch'). Feature work belongs in a linked worktree — start the task with /task:start (.claude/rules/)."
  fi
}

# Block a switch to an existing branch, except to another branch of the task the worktree is on.
# Each branch of a task is named <type>/<issue>-<slug> after the task's issue, and a task that
# builds a stack has one branch per piece beside its own. $1 is switch or checkout.
check_switch() {
  local subcommand="$1" word target="" current same_task
  shift
  for word; do
    case "$word" in -c | -b | -C | -B) return 0 ;; esac
  done
  [ "$subcommand" = checkout ] && case "${1-}" in -- | .) return 0 ;; esac
  for word; do
    case "$word" in
      -*) ;;
      *)
        target="$word"
        break
        ;;
    esac
  done
  current="$(git -C "$gitdir" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  if [[ "$current" =~ $RE_TASK_BRANCH ]]; then
    same_task="^[^/]+/${BASH_REMATCH[1]}-"
    [[ "$target" =~ $same_task ]] && return 0
  fi
  block "switching to an existing branch is disabled in this worktree workflow. Use 'git switch -c <new>' to branch, or 'git restore' / 'git checkout -- <file>' for files. A task's worktree switches only between the branches of its own issue."
}

# Block a hard reset onto a protected remote branch, or onto a revision named from it, such as
# origin/main~1.
check_reset() {
  local word hard="" protected=""
  for word; do
    [ "$word" = --hard ] && hard=1
    [[ "$word" =~ $RE_PROT_REMOTE_BRANCH ]] && protected=1
  done
  [ -n "$hard" ] && [ -n "$protected" ] &&
    block "'git reset --hard' against a protected remote ref. Use 'git revert' or run it manually outside Claude."
  return 0
}

# --- The reading of the command ---
# read_text reads a text as the shell reads a command line, in one left-to-right pass that CARRIES
# QUOTE STATE. Two invariants any rewrite must preserve:
#   * quote state is tracked, never paired by regex: a `"` inside single quotes (or `'` inside
#     double quotes) is literal, and blind pairing shifts every later span — enough for an
#     UNQUOTED `git push origin main` to read as quoted and skip the check;
#   * the pass stays linear: a guard killed at the hook timeout cannot emit exit 2, and this file
#     fails OPEN, so anything superlinear in command length silently disables the check.
# A command's text holds its words one per line: an unquoted blank becomes a line end, and a
# quoted line end becomes QUOTED_NL. Bash 3.2 replaces each match of ${text//...} in time that
# grows with the text's length, so the reading writes the line ends as it goes.
NL=$'\n'
QUOTED_NL=$'\x1d'
TAB=$'\t'
BS="\\"
BREAK_NONE="[\"'|;&()\`\$#< $TAB${BS}${BS}${NL}]"
BREAK_DQ="[\"\`\$${BS}${BS}${NL}]"
BREAK_BODY="[\`\$${BS}${BS}${NL}]"
BREAK_SQ="['${NL}]"
BREAK_ANSI="['${BS}${BS}${NL}]"
dir=.

# Read the text $1 as commands of its own, from the state $2.
read_text() {
  local rest="$1" heredocs=() line_runs_shell=""
  read_commands "" "$2"
}

# Read commands off the front of rest until the character $1 closes the nested command that holds
# them, or rest ends. $2 is the state the reading starts in: none for commands, or body for a
# heredoc's body, where only a nested command is code. A nested command, in ( ), $( ) or
# backticks, is read as commands of its own; in the outer command its word reads as $_, a value
# the shell works out. A cd moves the commands after it, in its own nested command only.
read_commands() {
  local close="$1" state="$2" text="" chunk ch nx dir="$dir"
  while [ -n "$rest" ]; do
    # Each BREAK_* is a bracket pattern, unquoted so it matches any one of its characters. Tried
    # quoting it, the rule's fix, but then it matches only its own text.
    # shellcheck disable=SC2295
    case "$state" in
      none) chunk="${rest%%$BREAK_NONE*}" ;;
      dq) chunk="${rest%%$BREAK_DQ*}" ;;
      body) chunk="${rest%%$BREAK_BODY*}" ;;
      sq) chunk="${rest%%$BREAK_SQ*}" ;;
      ansi) chunk="${rest%%$BREAK_ANSI*}" ;;
    esac
    ch="${rest:${#chunk}:1}"
    rest="${rest:${#chunk}+1}"
    text+="$chunk"
    case "$state$ch" in
      none" " | none"$TAB") text+="$NL" ;;
      sq"$NL" | dq"$NL" | body"$NL" | ansi"$NL") text+="$QUOTED_NL" ;;
      none\') state=sq ;;
      none\") state=dq ;;
      sq\' | dq\" | ansi\') state=none ;;
      none\\ | dq\\ | body\\ | ansi\\) read_escaped ;;
      none\; | none\|) end_command ;;
      none\&) read_ampersand ;;
      none"$NL")
        end_command
        read_heredocs
        ;;
      none\() read_commands ")" none ;;
      none\))
        end_command
        [ "$close" = ")" ] && return 0
        ;;
      none\` | dq\` | body\`)
        if [ "$state$close" = "none\`" ]; then
          end_command
          return 0
        fi
        read_commands "\`" none
        text+="\$_"
        ;;
      none\$ | dq\$ | body\$) read_dollar ;;
      none\#) read_hash ;;
      none\<) read_redirection ;;
    esac
  done
  end_command
}

# Split the command's text into its words, and start the next command. A word that names a shell
# marks the line, so its heredocs are read as commands. A cd moves the commands after it.
end_command() {
  local words=()
  IFS="$NL" read -r -d '' -a words <<<"$text"
  text=""
  [ ${#words[@]} -gt 0 ] || return 0
  find_word "$RE_SHELL" "${words[@]}" && line_runs_shell=1
  if [ "${words[0]}" = cd ] && [ ${#words[@]} -gt 1 ]; then
    folder "$dir" "${words[1]}"
    dir="$FOLDER"
  fi
  check_command "${words[@]}"
}

# Read the character after a \ just taken off rest. A \ before a line end joins the lines; in
# double quotes, it escapes only $, `, " and \.
read_escaped() {
  nx="${rest:0:1}"
  rest="${rest:1}"
  case "$state$nx" in
    *"$NL") ;;
    none* | ansi* | *[\$\`\"\\]) text+="$nx" ;;
    *) text+="$BS$nx" ;;
  esac
}

# Read a & just taken off rest: in a redirection such as 2>&1 or &>file, it is part of the word.
read_ampersand() {
  if [[ "$text" == *[\<\>] ]] || [ "${rest:0:1}" = ">" ]; then
    text+="&"
  else
    end_command
  fi
}

# Read a $ just taken off rest: a nested command $( ), a $'' string, or a plain $.
read_dollar() {
  case "$state${rest:0:1}" in
    *"(")
      rest="${rest:1}"
      read_commands ")" none
      text+="\$_"
      ;;
    none\')
      rest="${rest:1}"
      state=ansi
      ;;
    *) text+='$' ;;
  esac
}

# Read a # just taken off rest: at the start of a word, it starts a comment, which ends at its
# line's end.
read_hash() {
  local comment
  if [ -n "$text" ] && [[ "$text" != *"$NL" ]]; then
    text+="#"
  else
    comment="${rest%%"$NL"*}"
    rest="${rest:${#comment}}"
  fi
}

# Read a < just taken off rest. A heredoc's operator queues its delimiter for the line's end; a
# heredoc whose delimiter has a quote or a backslash in it is quoted.
read_redirection() {
  local delim quoted=u
  if [ "${rest:0:2}" = "<<" ]; then
    text+="<<<"
    rest="${rest:2}"
  elif [[ "$rest" =~ $RE_HEREDOC ]]; then
    rest="${rest:${#BASH_REMATCH[0]}}"
    delim="${BASH_REMATCH[2]//[\'\"\\]/}"
    [ "$delim" = "${BASH_REMATCH[2]}" ] || quoted=q
    heredocs+=("$quoted${BASH_REMATCH[1]:-.}$delim")
    text+="<<$delim"
  else
    text+="<"
  fi
}

# Read the body of each heredoc that the line opened, in order. A body is data, unless a shell
# reads it, or its delimiter is unquoted so the shell runs its nested commands. A body with no
# line that ends it runs to the end, and is read as commands.
read_heredocs() {
  local heredoc shell="$line_runs_shell"
  line_runs_shell=""
  for heredoc in ${heredocs[@]+"${heredocs[@]}"}; do
    take_body "${heredoc#??}" "${heredoc:1:1}"
    if [ -n "$shell" ] || [ -z "$FOUND" ]; then
      read_text "$BODY" none
    elif [ "${heredoc:0:1}" = u ]; then
      read_text "$BODY" body
    fi
  done
  heredocs=()
}

# Take a heredoc's body off the front of rest, up to the line that holds only its delimiter $1:
# BODY. With $2 = -, the tabs that start each line are no part of it. FOUND is empty when no line
# ends the body.
take_body() {
  local delim="$1" lines="$NL$rest$NL"
  if [ "$2" = - ]; then
    while [[ "$lines" == *"$NL$TAB"* ]]; do lines="${lines//"$NL$TAB"/$NL}"; done
  fi
  FOUND=""
  BODY="$lines"
  rest=""
  if [[ "$lines" == *"$NL$delim$NL"* ]]; then
    FOUND=1
    BODY="${lines%%"$NL$delim$NL"*}"
    rest="${lines:${#BODY}+${#delim}+2}"
    rest="${rest%"$NL"}"
  fi
  BODY="${BODY#"$NL"}"
}

read_text "$COMMAND" none
exit 0
