#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Bash guard: the git and shell policy of the worktree workflow.
# Pure bash 3.2 regex via [[ =~ ]] — NO grep (grep can be a ugrep shim, which
# mis-parses flags like --force-with-lease).
# Every function here runs: any_segment calls each segment_* check by the name it is given, and the
# checks call the rest. Tried one directive on each segment_* check, but their helpers stay flagged.
# shellcheck disable=SC2329
# -f: the guard splits command text into words, and must never expand it into file names.
set -fuo pipefail
# Bytes, not characters: each character the guard looks for is ASCII, and bash takes a string apart
# several times faster in bytes.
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

# What may stand before a command's name: the start, a blank, a separator, the ( of a subshell or
# of $( ), or the / of the command's path, as in /usr/bin/git.
RE_START='(^|[[:space:]&;|(/])'
RE_PUSH="${RE_START}git[[:space:]]+([^&|;]*[[:space:]])?push([[:space:]&;|)]|$)"
RE_PUSH_WORDS='[[:space:]]push([[:space:]]+(.*))?$'
# git's -c <key=value> and -C <dir> before a subcommand. Push reads any words there, a shape that
# for switch, reset or commit would also match `git help checkout`.
RE_GIT_OPTS='(-[Cc][[:space:]]+[^[:space:]]+[[:space:]]+)*'
RE_SWITCH="${RE_START}git[[:space:]]+$RE_GIT_OPTS(switch|checkout)([[:space:]]|$)"
RE_NEWBRANCH='(switch|checkout)[[:space:]]+(-[a-zA-Z]*[[:space:]]+)*(-c|-b|-C|-B)([[:space:]]|$)'
RE_FILEISH='checkout[[:space:]]+(--([[:space:]]|$)|\.([[:space:]]|$)|--[[:space:]])'
RE_SWITCH_TO="${RE_START}git[[:space:]]+$RE_GIT_OPTS(switch|checkout)[[:space:]]+([^[:space:]-][^[:space:]]*)"
RE_TASK_BRANCH='^[^/]+/([0-9]+)-'
RE_PROT_BRANCH='^(develop|staging|main)$'
RE_RMRF="$RE_START"'rm[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*[fF]|-[a-zA-Z]*[fF][a-zA-Z]*[rR])([[:space:]]+--)?[[:space:]]+"?(/|~|[$]HOME|[$][{]HOME[}])"?/?[*]?"?([[:space:]]|$)'
RE_RESET="git[[:space:]]+${RE_GIT_OPTS}reset[[:space:]]+--hard[[:space:]]+(origin|upstream)/(main|staging|develop)"
RE_DIR_C='git[[:space:]]+-C[[:space:]]+([^[:space:]]+)'
RE_DIR_CD='(^|[;&|(])[[:space:]]*cd[[:space:]]+([^[:space:];&|)]+)'
RE_COMMIT="${RE_START}git[[:space:]]+${RE_GIT_OPTS}commit([[:space:]]|$)"
RE_NO_VERIFY='(^|[[:space:]])--no-verify([[:space:]=]|$)'
RE_SHORT_N='(^|[[:space:]])-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)'
RE_HOOK_ENV='(^|[[:space:]])(SKIP|HUSKY)=[^[:space:]]'
RE_HOOK_ENV_EXPORT="${RE_START}export[[:space:]]+(SKIP|HUSKY)="
# git reads a config key whatever its case.
RE_HOOKS_PATH="${RE_START}git[[:space:]].*[cC][oO][rR][eE]\.[hH][oO][oO][kK][sS][pP][aA][tT][hH]"
RE_PR_MERGE="${RE_START}gh[[:space:]]+([^&|;]*[[:space:]])?pr[[:space:]]+merge([[:space:]]|$)"
RE_MERGE_COMMIT='^[[:space:]]*gh[[:space:]]+pr[[:space:]]+merge[[:space:]]+([^[:space:]-][^[:space:]]*)[[:space:]]+--merge[[:space:]]*$'
RE_MERGE_SQUASH='^[[:space:]]*gh[[:space:]]+pr[[:space:]]+merge[[:space:]]+([^[:space:]-][^[:space:]]*)[[:space:]]+--squash[[:space:]]+--match-head-commit[[:space:]]+([^[:space:]]+)[[:space:]]*$'
RE_GH_API="${RE_START}gh[[:space:]]+api([[:space:]]|$)"
RE_API_REST_MERGE='pulls/[^[:space:]/]+/merge([^a-zA-Z_-]|$)'
RE_API_PUT='(-X|--method)[[:space:]=]*(PUT|put)'
RE_API_GRAPHQL_MERGE='mergePullRequest|enablePullRequestAutoMerge'
RE_GH_URL='github\.com[:/]+([^/]+/[^/]+)$'
RE_WRAPPER='(^|[[:space:]])((ba)?sh[[:space:]]+-c|eval)[[:space:]]+'

# The folder git runs in: the folder after git -C, else after cd, with its quotes removed. gh has no
# -C, so a merge looks its PR up from the folder after cd.
CD_DIR=.
[[ "$COMMAND" =~ $RE_DIR_CD ]] && CD_DIR="${BASH_REMATCH[2]//[\"\']/}"
DIR="$CD_DIR"
[[ "$COMMAND" =~ $RE_DIR_C ]] && DIR="${BASH_REMATCH[1]//[\"\']/}"

block() {
  echo "Blocked: $1" >&2
  exit 2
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
  known="$(git -C "$DIR" for-each-ref --count=1 "refs/remotes/$1" 2>/dev/null)" || return 1
  [ -z "$known" ] || return 1
  git -C "$DIR" ls-remote --exit-code "$1" 'refs/heads/*' >/dev/null 2>&1
  [ $? = 2 ]
}

# Does a push of this refspec write a protected branch? PUSH_WHY then says how. git reads a refspec
# as [+][<src>][:<dst>] and writes <dst>, or <src> without one: every branch for no name or a
# pattern, the checkout's branch for HEAD or @. The guard cannot read a name the shell expands.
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
      [[ "$BRANCH" =~ $RE_PROT_BRANCH ]] || return 1
      PUSH_WHY="current branch '$BRANCH' is protected; direct push is disabled. Open a PR instead."
      ;;
    *)
      [[ "$dst" =~ $RE_PROT_BRANCH ]] || return 1
      PUSH_WHY="direct push to a protected branch (develop/staging/main). Open a PR instead."
      ;;
  esac
}

# Does ONE shell segment push to a protected branch of a remote that holds a branch? A push to a
# remote with none creates its first branches, so it overwrites no work. `bare` has each quoted
# span replaced by a `_` word, so prose can never qualify a segment as a push; `lit` keeps that
# content with only the quote delimiters dropped, so a quoted refspec still shows. git reads the
# words after `push` as [<option>...] [<repository> [<refspec>...]], and pushes the checkout's
# branch when they name no refspec and none of --all, --branches and --mirror, which stand for
# refspecs. `git push -h` lists the options that take their value as the next word.
segment_targets_protected() {
  local bare="$1" lit="$2" word skip_next="" repository="" refspecs=0 writes=""
  [[ "$bare" =~ $RE_PUSH ]] && [[ "$lit" =~ $RE_PUSH_WORDS ]] || return 1
  for word in ${BASH_REMATCH[2]}; do
    if [ -n "$skip_next" ]; then
      skip_next=""
      continue
    fi
    # A redirection's target, and the number of the descriptor it redirects, are no words of git's.
    case "$word" in
      *[\<\>]*)
        [[ "$word" == *[\<\>] ]] && skip_next=1
        word="${word%%[\<\>]*}"
        [[ "$word" =~ ^[0-9]*$ ]] && continue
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
  [ -n "$writes" ] && ! remote_is_empty "$repository"
}

# Does ONE shell segment commit or push past the commit hooks? Read on `bare`, so a commit message
# that only mentions --no-verify never qualifies. `-n` is --no-verify for commit only; for push
# it is --dry-run.
segment_skips_hooks() {
  local bare="$1"
  [[ "$bare" =~ $RE_HOOKS_PATH ]] && return 0
  if [[ "$bare" =~ $RE_COMMIT ]]; then
    [[ "${bare#*commit}" =~ $RE_NO_VERIFY ]] || [[ "${bare#*commit}" =~ $RE_SHORT_N ]] ||
      [[ "$bare" =~ $RE_HOOK_ENV ]]
  else
    [[ "$bare" =~ $RE_PUSH ]] && [[ "${bare#*push}" =~ $RE_NO_VERIFY ]]
  fi
}

# Does the command switch to another branch of the task its worktree is on? Each branch of a task
# is named <type>/<issue>-<slug> after the task's issue, and a task that builds a stack has one
# branch per piece beside its own.
switches_within_task() {
  local target current same_task
  [[ "$COMMAND" =~ $RE_SWITCH_TO ]] || return 1
  target="${BASH_REMATCH[4]}"
  current="$(git -C "$DIR" rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  [[ "$current" =~ $RE_TASK_BRANCH ]] || return 1
  same_task="^[^/]+/${BASH_REMATCH[1]}-"
  [[ "$target" =~ $same_task ]]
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

# Does ONE shell segment merge a PR into a protected branch? The guard reads a merge only in the
# two forms the skills write, word for word, and blocks any other form. Only GitHub knows the
# base, so the PR is looked up, and a failed lookup blocks. A promotion passes only as a merge
# commit: a squash gives the target commits the source never had. With agent_merges,
# agent_may_merge decides a PR into develop.
segment_merges_protected() {
  local bare="$1" pr strategy match="" out base head oid prrepo verdict
  [[ "$bare" =~ $RE_PR_MERGE ]] || return 1
  if [[ "$bare" =~ $RE_MERGE_COMMIT ]]; then
    pr="${BASH_REMATCH[1]}" strategy=merge
  elif [[ "$bare" =~ $RE_MERGE_SQUASH ]]; then
    pr="${BASH_REMATCH[1]}" strategy=squash match="${BASH_REMATCH[2]}"
  else
    MERGE_WHY="merging a PR in a form the guard does not read. Merge as 'gh pr merge <pr> --merge' or 'gh pr merge <n> --squash --match-head-commit <sha>', word for word."
    return 0
  fi
  out="$(cd "$CD_DIR" 2>/dev/null && gh pr view "$pr" --json baseRefName,headRefName,headRefOid,url,statusCheckRollup \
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

# Does ONE shell segment merge through the GitHub API? Read on `lit`: the route is usually quoted.
segment_api_merges() {
  local bare="$1" lit="$2"
  [[ "$bare" =~ $RE_GH_API ]] || return 1
  [[ "$lit" =~ $RE_API_GRAPHQL_MERGE ]] ||
    { [[ "$lit" =~ $RE_API_REST_MERGE ]] && [[ "$lit" =~ $RE_API_PUT ]]; }
}

# Does ONE shell segment hand a blocked command to bash -c, sh -c or eval? `bare` hides the quoted
# command, so the guard runs itself on `lit` after the wrapper: the text the shell passes on.
segment_wraps_blocked() {
  local bare="$1" lit="$2"
  [[ "$bare" =~ $RE_WRAPPER ]] || return 1
  jq -n --arg c "${lit#*"${BASH_REMATCH[0]}"}" '{tool_input:{command:$c}}' | bash "$0"
  [ $? = 2 ]
}

# Run the segment check named by $1 on every shell segment, via a single left-to-right pass that
# CARRIES QUOTE STATE. Two invariants any rewrite must preserve:
#   * quote state is tracked, never paired by regex: a `"` inside single quotes (or `'` inside
#     double quotes) is literal, and blind pairing shifts every later span — enough for an
#     UNQUOTED `git push origin main` to read as quoted and skip the check;
#   * the pass stays linear: a guard killed at the hook timeout cannot emit exit 2, and this file
#     fails OPEN, so anything superlinear in command length silently disables the check.
# Segments split only on UNQUOTED separators, ( and ) among them; `\` escapes the next character.
# A # that starts a word starts a comment, which ends at its line's end and is read by no check.
NL=$'\n'
BS="\\"
BRK_NONE="[\"'|;&()#${BS}${BS}${NL}]"
BRK_DQ="[\"${BS}${BS}]"
BRK_SQ="[']"
any_segment() {
  local check="$1" rest="$COMMAND" state=none bare="" lit="" chunk ch nx comment
  while [ -n "$rest" ]; do
    # Each BRK_* is a bracket pattern, unquoted so it matches any one of its characters. Tried
    # quoting it, the rule's fix, but then it matches only its own text.
    # shellcheck disable=SC2295
    case "$state" in
      none) chunk="${rest%%$BRK_NONE*}" ;;
      dq) chunk="${rest%%$BRK_DQ*}" ;;
      *) chunk="${rest%%$BRK_SQ*}" ;;
    esac
    if [ "$chunk" = "$rest" ]; then
      if [ "$state" = none ]; then bare+="$chunk"; else bare+="_"; fi
      lit+="$chunk"
      break
    fi
    ch="${rest:${#chunk}:1}"
    rest="${rest:${#chunk}+1}"
    if [ "$state" = none ]; then
      bare+="$chunk"
      lit+="$chunk"
      case "$ch" in
        '"') state=dq ;;
        "'") state=sq ;;
        "$BS")
          nx="${rest:0:1}"
          rest="${rest:1}"
          bare+="$nx"
          lit+="$nx"
          ;;
        "#")
          if [[ "$bare" == "" || "$bare" == *[[:space:]] ]]; then
            comment="${rest%%"$NL"*}"
            rest="${rest:${#comment}}"
          else
            bare+="#"
            lit+="#"
          fi
          ;;
        *)
          "$check" "$bare" "$lit" && return 0
          bare=""
          lit=""
          ;;
      esac
    else
      bare+="_"
      lit+="$chunk"
      if [ "$state" = dq ] && [ "$ch" = "$BS" ]; then
        nx="${rest:0:1}"
        rest="${rest:1}"
        lit+="$nx"
      else
        state=none
      fi
    fi
  done
  "$check" "$bare" "$lit"
}

# --- Block rm -rf of / or home, and a hard reset onto a protected remote ref ---
[[ "$COMMAND" =~ $RE_RMRF ]] && block "'rm -rf' targeting filesystem root or home directory."
[[ "$COMMAND" =~ $RE_RESET ]] && block "'git reset --hard' against a protected remote ref. Use 'git revert' or run it manually outside Claude."

# --- Block a blocked command that bash -c, sh -c or eval runs ---
any_segment segment_wraps_blocked && exit 2

# --- Block switching to an EXISTING branch ---
if [[ "$COMMAND" =~ $RE_SWITCH ]] && ! [[ "$COMMAND" =~ $RE_NEWBRANCH ]] && ! [[ "$COMMAND" =~ $RE_FILEISH ]] &&
  ! switches_within_task; then
  block "switching to an existing branch is disabled in this worktree workflow. Use 'git switch -c <new>' to branch, or 'git restore' / 'git checkout -- <file>' for files. A task's worktree switches only between the branches of its own issue."
fi

# --- Block direct push to a protected branch ---
if [[ "$COMMAND" =~ $RE_PUSH ]]; then
  BRANCH="$(git -C "$DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  PUSH_WHY=""
  any_segment segment_targets_protected && block "$PUSH_WHY"
fi

# --- Block merging a PR in another form or into a protected branch, and the API merge routes ---
if [[ "$COMMAND" =~ $RE_PR_MERGE ]]; then
  MERGE_WHY=""
  any_segment segment_merges_protected && block "$MERGE_WHY"
fi
if [[ "$COMMAND" =~ $RE_GH_API ]]; then
  any_segment segment_api_merges &&
    block "merging through the GitHub API. Use 'gh pr merge', which checks the PR's base branch."
fi

# --- Block skipping the commit hooks ---
# The commit hooks are the only check some files get before CI, so a skipped hook lands unchecked
# code. An exported SKIP/HUSKY reaches a later segment's commit, hence the whole-command test
# beside the per-segment one.
if any_segment segment_skips_hooks ||
  { [[ "$COMMAND" =~ $RE_COMMIT ]] && [[ "$COMMAND" =~ $RE_HOOK_ENV_EXPORT ]]; }; then
  block "skipping the commit hooks. Fix what the hook reports; if a hook itself is broken, tell the user."
fi

# --- Block committing in the PRIMARY working tree (main checkout), on any branch ---
# Complements worktree-guard.sh: catches changes that reached the main
# checkout another way (hand-edits, stash pop, merge) OR a feature branch created in the
# main checkout instead of a worktree. Linked worktrees are unaffected — git-dir equals
# git-common-dir only in the primary checkout. An empty repository takes its first commit here:
# it has no branch to start a worktree from or to open a PR into.
if [[ "$COMMAND" =~ $RE_COMMIT ]]; then
  GD="$(git -C "$DIR" rev-parse --absolute-git-dir 2>/dev/null || true)"
  CD="$(git -C "$DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -n "$GD" ] && [ "$GD" = "$CD" ] && ! repository_is_empty "$DIR"; then
    CB="$(git -C "$DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
    block "committing in the main checkout (branch '$CB'). Feature work belongs in a linked worktree — start the task with /task:start (.claude/rules/)."
  fi
fi

exit 0
