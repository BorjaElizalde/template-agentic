#!/usr/bin/env bash
# Regression suite for .claude/skills/task/scripts/task.sh in a project rendered from the template,
# and in a parent rendered from it.
# Run from the repository's root: bash tests/skills/task/scripts/task.test.sh <project> <parent>
# Two clones of one throwaway origin, named backend and frontend, stand in for two repositories,
# each with a real tmux server of its own on a private socket folder.
# Stub sleep waits a tenth of a second, as a window's shell takes real time to start.
set -uo pipefail
. tests/check.sh
PROJECT="$(cd "$1" && pwd)"
PARENT_PROJECT="$(cd "$2" && pwd)"
WORK="$(mktemp -d)" && WORK="$(cd "$WORK" && pwd -P)" || exit
export TASK_TEST_STATE="$WORK/state"
export CLAUDE_CONFIG_DIR="$WORK/claude"
unset CLAUDE_PID # a start runs from no session, unless a check names the pid of one
# tmux talks to the server that TMUX names before any other, and keeps its sockets in TMUX_TMPDIR.
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$WORK"
# The pid of a session this suite lists without launching it: a process of its own, never this
# suite's, and out of its jobs, so its end prints nothing.
LISTED_PID=$(
  sleep 3600 >/dev/null 2>&1 &
  echo $!
)
trap 'kill "$LISTED_PID"; for socket in "$WORK"/tmux-*/*; do tmux -S "$socket" kill-server; done; rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$TASK_TEST_STATE" "$WORK/seed/.claude/skills/task/scripts" "$WORK/seed/.claude/hooks" "$WORK/repos"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ ! -f "$TASK_TEST_STATE/gh-down" ] || exit 1
cd "$TASK_TEST_STATE" || exit 1
title() {
  case "$1" in
    42) echo "Add a retry_limit setting to the upload client" ;;
    7) echo "Second task" ;;
    5) echo "Already done" ;;
    23) echo "Task 23, with a title longer than the forty characters of a task line" ;;
    25) echo "Design the next step" ;;
    26) echo "Design a launch longer than a tty line" ;;
    8|9|1[0-9]|2[0-4]|2[7-9]|30) echo "Task $1" ;;
    *) return 1 ;;
  esac
}
state() { cat "issue-$1" 2>/dev/null || echo OPEN; }
issue() {
  local labels blockers comments parent
  labels=$(jq -R '{name: .}' "labels-$1" 2>/dev/null | jq -s .)
  blockers=$(for m in $(cat "blocked-by-$1" 2>/dev/null); do jq -n --argjson number "$m" --arg state "$(state "$m")" '{$number, $state}'; done | jq -s .)
  comments=$(for f in "comment-$1"???; do [ ! -f "$f" ] || jq -Rs --arg url "$(comment_url "${f#comment-}")" '{url: $url, body: .}' "$f"; done | jq -s .)
  parent=$(cat "parent-$1" 2>/dev/null || echo null)
  jq -n --argjson number "$1" --arg state "$(state "$1")" --arg title "$(title "$1")" --argjson labels "$labels" \
    --argjson nodes "$blockers" --argjson comments "$comments" --argjson total "$(cat "sub-issues-$1" 2>/dev/null || echo 0)" \
    --argjson completed "$(cat "closed-sub-issues-$1" 2>/dev/null || echo 0)" \
    --argjson parent "$parent" --arg parent_title "$(title "$parent")" \
    '{$number, $state, $title, $labels, blockedBy: {$nodes}, $comments, subIssuesSummary: {$total, $completed},
      parent: (if $parent then {number: $parent, title: $parent_title} else null end)}'
}
# A comment is the file comment-<id>, which holds its text. Its id is its issue's number, then
# three digits that count the issue's comments from 000.
comment_url() { echo "https://github.com/acme/tasks/issues/${1%???}#issuecomment-$1"; }
case "$1 $2" in
  "issue view")
    # Each read is a line of the file reads-<n>.
    title "$3" >/dev/null || exit 1
    echo "$7" >>"reads-$3"
    if [ "$7" = state,title ]; then echo "$(state "$3") $(title "$3")"; elif [ "${8:-}" = -q ]; then issue "$3" | jq -r "$9"; else issue "$3"; fi ;;
  "issue list")
    # The open issues, newest first, as gh lists them for --state open, with the label --label names.
    label=; while [ $# -gt 0 ]; do [ "$1" != --label ] || label=$2; shift; done
    for n in 42 {24..7} 5; do [ "$(state "$n")" != OPEN ] || issue "$n"; done |
      jq -s --arg label "$label" 'map(select($label == "" or any(.labels[]; .name == $label)))' ;;
  "issue comment")
    # Like gh, it prints the URL of the comment it posts.
    n=$3; while [ $# -gt 0 ]; do [ "$1" != --body ] || body=$2; shift; done
    id=$n$(printf '%03d' "$(find . -name "comment-$n???" | wc -l)")
    printf '%s' "$body" >"comment-$id"
    comment_url "$id" ;;
  "issue edit")
    # Like gh, it adds no label the repository lacks.
    n=$3; while [ $# -gt 0 ]; do
      if [ "$1" = --add-label ]; then
        grep -qxF "$2" "$TASK_TEST_STATE/repo-labels" 2>/dev/null || exit 1
        echo "$2" >>"$TASK_TEST_STATE/labels-$n"
      fi
      shift
    done ;;
  "label create")
    # --force updates a label that exists, so the repository lists it once.
    grep -qxF "$3" "$TASK_TEST_STATE/repo-labels" 2>/dev/null || echo "$3" >>"$TASK_TEST_STATE/repo-labels" ;;
  "api -X")
    id=${4#repos/acme/tasks/issues/comments/}
    case "$3 $id" in
      "PATCH "*) printf '%s' "${6#body=}" >"comment-$id" ;;
      "PUT "*/pin) id=${id%/pin}; echo "$id" >"pinned-${id%???}" ;;
      *) exit 1 ;;
    esac ;;
  "pr list")
    while [ $# -gt 0 ]; do case "$1" in --head) branch=$2 ;; --state) state=$2 ;; -q) query=$2 ;; esac; shift; done
    if [ "$state" = merged ]; then
      # Each merged PR is a line of the file merged: its branch, then its commits.
      awk -v branch="$branch" '$1 == branch { $1 = ""; print }' merged 2>/dev/null |
        jq -nR '[inputs | {commits: [splits(" ") | select(. != "") | {oid: .}]}]' | jq -r "$query"
    else
      cat "$TASK_TEST_STATE/pr-${branch//\//-}" 2>/dev/null || echo '[]'
    fi
    exit 0 ;;
  *) exit 1 ;;
esac
EOF
# A tmux window's login shell, as zsh is with a chpwd hook: it runs each line typed on its tty,
# where a line past MAX_CANON never arrives whole, and each cd it runs exports HOOK_FOLDER, the
# folder it entered.
cat >"$WORK/bin/window-shell" <<'EOF'
#!/usr/bin/env bash
cd() { builtin cd "$@" && export HOOK_FOLDER=$PWD; }
while IFS= read -r line; do eval "$line"; done
EOF
# claude agents --json, as Claude Code prints it; any other call launches a session. A launch's
# arguments each end in a NUL, since the system prompt spans lines. A launch records its tmux server
# and pane, which its hooks would inherit as TMUX and TMUX_PANE.
cat >"$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
if [ "$*" != "agents --json" ]; then
  [ ! -f "$TASK_TEST_STATE/no-start" ] || exit 1
  printf '%s\0' "$@" >"$TASK_TEST_STATE/launched"
  echo "${*//$'\n'/ }" >>"$TASK_TEST_STATE/launches"
  echo $$ >"$TASK_TEST_STATE/claude-pid"
  echo "$TMUX" >"$TASK_TEST_STATE/claude-tmux"
  echo "$TMUX_PANE" >"$TASK_TEST_STATE/claude-pane"
  echo "${HOOK_FOLDER:-}" >"$TASK_TEST_STATE/hook-folder"
  echo "$(pwd -P) $$" >>"$TASK_TEST_STATE/running"
  while read -r _; do :; done
  exit 0
fi
[ ! -f "$TASK_TEST_STATE/claude-down" ] || exit 1
[ -f "$TASK_TEST_STATE/running" ] || { echo '[]'; exit 0; }
while read -r cwd pid status; do
  kill -0 "$pid" 2>/dev/null || continue
  jq -n --arg cwd "$cwd" '{id: "b0b0b0b0", $cwd, kind: "background", name: "a background session", state: "blocked"}'
  jq -n --arg cwd "$cwd" --argjson pid "$pid" --arg status "${status:-busy}" '{$pid, $cwd, kind: "interactive", name: "a task session", $status}'
done <"$TASK_TEST_STATE/running" | jq -s .
EOF
# The main session's command, as make claude runs it: records its pane, its folder, the folder its
# window's shell hooks entered, the variable CALLER_VARIABLE and its arguments, - for one unset.
cat >"$WORK/bin/main-claude" <<'EOF'
#!/usr/bin/env bash
echo "$TMUX_PANE $(pwd -P) ${HOOK_FOLDER:--} ${CALLER_VARIABLE:--} $*" >"$TASK_TEST_STATE/main-session"
while read -r _; do :; done
EOF
# tmux, except that the suite's terminal attaches to no tmux: an attach prints the tmux's name and
# the window it would show.
TMUX_BIN="$(command -v tmux)"
cat >"$WORK/bin/tmux" <<EOF
#!/usr/bin/env bash
[ "\${3:-}" != attach-session ] || set -- "\$1" "\$2" display -p "\$2: #{window_name}"
exec $TMUX_BIN "\$@"
EOF
SLEEP="$(command -v sleep)"
printf '#!/usr/bin/env bash\nexec %s 0.1\n' "$SLEEP" >"$WORK/bin/sleep"
chmod +x "$WORK/bin/gh" "$WORK/bin/window-shell" "$WORK/bin/claude" "$WORK/bin/main-claude" "$WORK/bin/tmux" "$WORK/bin/sleep"
export PATH="$WORK/bin:$PATH" SHELL="$WORK/bin/window-shell"
echo CLOSED >"$TASK_TEST_STATE/issue-5"

SCRIPTS="$PROJECT/.claude/skills/task/scripts"
SESSION="$PROJECT/.claude/skills/task/session"
cp -R "$SCRIPTS/." "$WORK/seed/.claude/skills/task/scripts/"
cp "$PROJECT/.claude/hooks/pr-checks.jq" "$WORK/seed/.claude/hooks/"
cp "$PROJECT/.claude/tmux.conf" "$WORK/seed/.claude/"
cp -R "$SESSION" "$WORK/seed/.claude/skills/task/"
printf 'ISSUES_REPO=acme/tasks\nWORKTREE_ROOT=../worktrees\n' >"$WORK/seed/.claude/agentic.conf"
printf 'settings.local.json\n' >"$WORK/seed/.claude/.gitignore"
# The project's own settings: a variable, and a PostToolUse hook beside the session's own.
printf '{"env": {"PROJECT_VARIABLE": "set"}, "hooks": {"PostToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "echo project hook"}]}]}}\n' \
  >"$WORK/seed/.claude/settings.project.json"
git init -q -b develop "$WORK/seed"
git -C "$WORK/seed" add -A
git -C "$WORK/seed" -c user.name=t -c user.email=t@t commit -qm seed
git clone -q --bare "$WORK/seed" "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/repos/backend"
git clone -q "$WORK/origin.git" "$WORK/repos/frontend"
BACKEND="$WORK/repos/backend"
FRONTEND="$WORK/repos/frontend"

task() { bash "$1/.claude/skills/task/scripts/task.sh" "${@:2}"; }
branch_of() { git -C "$1" rev-parse --abbrev-ref HEAD; }
sessions() { grep -c -F "$1" "$TASK_TEST_STATE/launches"; }
tmux_main() { tmux -L "$(basename "$1")" new-session -d -s "$(basename "$1")" -n main -c "$1"; } # repository $1's tmux, as make claude starts it
has_window() { tmux -L "$1" list-windows -F '#{window_name}' | grep -qxF "$2"; }                 # has_window <repository> <window>: in its tmux
in_view() { prints main tmux -L "$1" list-windows -f '#{window_active}' -F '#{window_name}'; }   # main is the window in view
closes() {                                                                                       # closes <repository> <window>: that window of the repository's tmux closes within 3 seconds
  for _ in {1..30}; do
    has_window "$@" || return 0
    sleep
  done
  return 1
}
listed_as() { # listed_as <folder> <status>: the session that runs in that folder is listed with that status
  awk -v folder="$1" -v status="$2" '$1 == folder { $3 = status } 1' "$TASK_TEST_STATE/running" >"$WORK/running" &&
    mv "$WORK/running" "$TASK_TEST_STATE/running"
}
sessions_exit() { # every running session exits, and its window closes; each repository's main window stays
  local socket
  for socket in "$WORK"/tmux-*/*; do tmux -S "$socket" kill-window -a -t main; done
  rm -f "$TASK_TEST_STATE/running"
}
launched() { jq -e -Rs 'split("\u0000")[:-1] | '"$1" "$TASK_TEST_STATE/launched"; } # launched <jq filter>: over the last launch's arguments
launched_arg() { launched ".[index(\"$1\") + 1]" | jq -r .; }                       # the value the launch gave option $1
# launches_in execution|design: the session last opened launches in that mode, with its permission
# prompts denied.
launches_in() {
  local prompt
  prompt="$(cat "$SESSION/prompt.md" "$SESSION/$1.md")" &&
    launched_arg --settings | jq -e '.hooks.PermissionRequest' &&
    prints "$prompt" launched_arg --append-system-prompt
}
# The session last opened has the project's own settings too: its variable, and its hook in the
# same list as the session's own hook on gh pr create.
has_project_settings() {
  launched_arg --settings | jq -e '.env.PROJECT_VARIABLE == "set" and
    ([.hooks.PostToolUse[].hooks[].command] | any(. == "echo project hook") and any(contains("on-pr-create")))'
}
# pr_hook_ran <worktree> <command> <stdout>: the session last opened, in that worktree, runs that
# Bash command, which prints that output, and its hook on gh pr create runs after it as Claude Code
# runs it: from the worktree, in the session's tmux server and pane.
pr_hook_ran() {
  local hook server pane
  hook=$(launched_arg --settings |
    jq -r '.hooks.PostToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.if == "Bash(gh pr create *)") | .command') &&
    server=$(cat "$TASK_TEST_STATE/claude-tmux") &&
    pane=$(cat "$TASK_TEST_STATE/claude-pane") &&
    jq -n --arg command "$2" --arg stdout "$3" '{hook_event_name: "PostToolUse", tool_name: "Bash",
      tool_input: {$command}, tool_response: {$stdout, stderr: ""}}' |
    (cd "$1" && CLAUDE_PROJECT_DIR=$1 TMUX=$server TMUX_PANE=$pane bash -c "$hook")
}
pr_created() { pr_hook_ran "$1" 'gh pr create --base develop --draft' "$2"; } # pr_created <worktree> <stdout>: its gh pr create prints that output
# bash_ran <checkout> <command> <stdout>: a session in that checkout runs that command, which prints
# that output, and the project's hook on gh issue create runs as Claude Code runs it after a command
# it cannot split: from the checkout, whatever the command.
bash_ran() {
  local hook
  hook=$(jq -r '.hooks.PostToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.if == "Bash(gh issue create *)") | .command' \
    "$PROJECT/.claude/settings.json") &&
    jq -n --arg command "$2" --arg stdout "$3" '{hook_event_name: "PostToolUse", tool_name: "Bash",
      tool_input: {$command}, tool_response: {$stdout, stderr: ""}}' |
    (cd "$1" && CLAUDE_PROJECT_DIR=$1 bash -c "$hook")
}
# issue_created <checkout> <stdout>: a session in that checkout runs a gh issue create that prints
# that output.
issue_created() { bash_ran "$1" 'gh issue create -R acme/tasks --title Work --body-file issue.md' "$2"; }
told() { # told <command...>: what the hook that the command runs tells the session, in the one JSON object that Claude Code reads
  "$@" | jq -ers 'select(length == 1)[0].hookSpecificOutput | select(.hookEventName == "PostToolUse").additionalContext'
}
# The session last opened runs claude interactively, as its window's only process.
interactive() {
  local pid
  pid="$(cat "$TASK_TEST_STATE/claude-pid")" &&
    launched 'all(.[]; . != "-p" and . != "--print")' &&
    tmux -L backend list-panes -a -F '#{pane_pid}' | grep -qxF "$pid"
}
transcript() { # transcript <folder> [<name> <[CC]YYMMDDhhmm>]: a claude session in that folder writes it, now or then
  local file
  file="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$1" | tr -c 'a-zA-Z0-9' '-')/${2:-session}.jsonl"
  mkdir -p "$(dirname "$file")" && touch ${3:+-t "$3"} "$file"
}
pr_from() { # pr_from <branch> <state> <isDraft> <statusCheckRollup>: the newest PR from that branch, #21
  printf '[{"number": 21, "state": "%s", "isDraft": %s, "statusCheckRollup": %s}]\n' "$2" "$3" "$4" \
    >"$TASK_TEST_STATE/pr-${1//\//-}"
}
status_line() { grep "^Issue #$1 " "$WORK/out"; }                                    # the line the last run_in ... status printed for issue $1
under() { awk -v heading="$1:" '!/#/ { on = $0 == heading; next } on' "$WORK/out"; } # its lines under heading $1
fails_saying() {                                                                     # fails_saying <reason pattern> <checkout> <task.sh args...>: task.sh fails, and says why
  local out
  if out="$(task "${@:2}" 2>&1)"; then
    echo "FAIL it ran"
    return 1
  fi
  grep -qE -- "$1" <<<"$out" || fail_showing "$out"
}
refuses() { check "$1" fails_saying "${@:2}"; } # refuses <desc> <reason pattern> <checkout> <task.sh args...>
commit() { git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work; }
run_in() { # run_in <folder> <task.sh args...>: its own task.sh, run from inside it; output in $WORK/out
  (cd "$1" && bash .claude/skills/task/scripts/task.sh "${@:2}") >"$WORK/out" 2>&1
}
squash_merged() { # squash_merged <branch>: a PR from that branch of backend squash-merges, with the branch's tip as its last commit
  local tip
  tip="$(git -C "$BACKEND" rev-parse "$1")" && echo "$1 $tip" >>"$TASK_TEST_STATE/merged"
}
merge_pr() { # a PR with every change in the seed merges into origin's develop
  git -C "$WORK/seed" add -A && commit "$WORK/seed" && git -C "$WORK/seed" push -q "$WORK/origin.git" develop
}
at_origin() { # backend's main checkout is at origin's develop
  local develop
  develop="$(git -C "$WORK/origin.git" rev-parse develop)" && prints "$develop" git -C "$BACKEND" rev-parse HEAD
}
pr_adds() { echo "$2" >>"$WORK/seed/$1" && merge_pr; } # pr_adds <file> <line>: a PR that adds that line to that file merges
says_behind() {                                        # says_behind <commits> <text>...: the last status said the main checkout lacks them, with each text
  local text
  grep -q "^The main checkout lacks origin/develop's newest commits ($1): " "$WORK/out" || return 1
  for text in "${@:2}"; do grep -qF -- "$text" "$WORK/out" || return 1; done
}
lines_per_task() { # lines_per_task <tasks>: that many lines under In progress, each a task's line
  local lines
  lines="$(under 'In progress')" &&
    prints "$1" grep -c '^Issue #[0-9]* Task [0-9]*: ' <<<"$lines" && prints "$1" grep -c '' <<<"$lines"
}
larger_than() { # larger_than <file> <bytes>: the file holds more than that many bytes
  local bytes
  bytes="$(wc -c <"$1")" && [ "$bytes" -gt "$2" ]
}
make_claude() { # make_claude <folder> <command...>: make claude, run from that folder; output in $WORK/out
  rm -f "$TASK_TEST_STATE/main-session"
  run_in "$1" main-session "${@:2}"
}
make_claude_in() { # make_claude_in <tmux> <pane> <folder> <command...>: make claude, run from that folder in that pane of that tmux
  local socket
  socket="$(tmux -L "$1" display -p '#{socket_path}')" && TMUX="$socket,1,0" TMUX_PANE=$2 make_claude "${@:3}"
}
main_ran() { # main_ran <tmux> <window> <record>: within 3 seconds, main-claude runs in that window of that tmux, and records "<folder> <hook folder> <CALLER_VARIABLE> <arguments>"
  local pane record
  for _ in {1..30}; do
    [ ! -f "$TASK_TEST_STATE/main-session" ] || break
    sleep
  done
  read -r pane record <"$TASK_TEST_STATE/main-session" &&
    prints "$2" tmux -L "$1" display -p -t "$pane" '#{window_name}' && prints "$3" echo "$record"
}
status_lines() { # status_lines <tmux>: its status option, then each status line it shows
  local status lines i
  status="$(tmux -L "$1" show -gv status)" && echo "$status" || return
  lines=$status
  [ "$status" != on ] || lines=1
  for ((i = 0; i < lines; i++)); do tmux -L "$1" show -gv "status-format[$i]" || return; done
}
shows() { prints "$(printf '%s\n' "${@:2}")" status_lines "$1"; } # shows <tmux> <status> <line>...: that tmux's status option is that, and it shows those lines
bar_line() {                                                      # bar_line <folder> [<name>]: the status line of that repository's bar, after its name
  echo " ${2:+$2: }#(while :; do bash $1/.claude/skills/task/scripts/task.sh bar; sleep 300; done)"
}
windows_named() { tmux -L "$1" list-windows -F '#{window_name}' | grep -cxF "$2"; } # windows_named <tmux> <name>: how many windows of that tmux have that name

ISSUE42="$WORK/repos/worktrees/42-add-a-retry-limit-setting-to-the-upload"
ISSUE7="$WORK/repos/worktrees/7-second-task"

echo "-- start: one folder per issue, one subfolder per repository"
tmux_main "$BACKEND"
check "backend starts issue 42" run_in "$BACKEND" start 42
check "the worktree is <root>/<n>-<slug>/backend" test -d "$ISSUE42/backend"
check "its branch is feat/<n>-<slug>" prints feat/42-add-a-retry-limit-setting-to-the-upload branch_of "$ISSUE42/backend"
check "it branches off origin/develop" git -C "$ISSUE42/backend" merge-base --is-ancestor origin/develop HEAD
check "its session opens with the issue name" prints 1 sessions 'Issue #42 backend: Add a retry_limit setting to the upload'
check "and the start names its mode" grep -qxF '✓ session opened in execution mode: Issue #42 backend: Add a retry_limit setting to the upload' "$WORK/out"
check "with a first prompt that reads its issue" bash -c "tail -n 1 '$TASK_TEST_STATE/launches' | grep -qF 'gh issue view 42 -R acme/tasks --json title,body,comments'"
check "and names no orchestrator in its first prompt, as no session runs the start" launched '.[-1] | contains("Your orchestrator") | not'
check "an interactive claude, never -p or --print, its window's only process" interactive
check "in window Issue #42 of backend's tmux" has_window backend 'Issue #42'
check "behind the main window, still in view" in_view backend
check "with the folder hooks of its window's shell run in its worktree" prints "$ISSUE42/backend" cat "$TASK_TEST_STATE/hook-folder"
check "in execution mode, its permission prompts denied" launches_in execution
check "and the project's own settings beside the session's" has_project_settings
sessions_exit
check "starting again resumes, creates nothing" task "$BACKEND" start 42
check "the session opens a second time" prints 2 sessions 'Issue #42 backend:'
check "both fresh: no transcript exists yet" bash -c "! grep -q -- --continue '$TASK_TEST_STATE/launches'"
refuses "a start where the repository's tmux does not run" 'start the main session with make claude' "$FRONTEND" start 42
check "starts no tmux of its own" bash -c "! tmux -L frontend has-session"
tmux_main "$FRONTEND"
check "frontend joins the same issue folder" task "$FRONTEND" start 42
check "side by side, no collision" test -d "$ISSUE42/frontend"
check "in window Issue #42 of frontend's own tmux" has_window frontend 'Issue #42'
check "a start inside a worktree" task "$ISSUE42/backend" start 7 fix
check "resolves from the main checkout" test -d "$ISSUE7/backend"
check "and takes the branch type" prints fix/7-second-task branch_of "$ISSUE7/backend"
check "a fix launches in execution mode too" launches_in execution
refuses "a closed issue does not start" 'is CLOSED' "$BACKEND" start 5

echo "-- start: an existing issue picks up its session"
transcript "$ISSUE42/backend"
sessions_exit
echo "$BACKEND $LISTED_PID" >"$TASK_TEST_STATE/running"
CLAUDE_PID=$LISTED_PID check "a session with a transcript, started from a session in the main checkout" task "$BACKEND" start 42
check "resumes it with --continue" launched 'index("--continue") != null'
check "and the same first prompt" bash -c "tail -n 1 '$TASK_TEST_STATE/launches' | grep -qF 'Work on issue #42 in acme/tasks.'"
check "which names that session its orchestrator" bash -c "tail -n 1 '$TASK_TEST_STATE/launches' | grep -qF 'Your orchestrator, the session that started this task, is \`a task session\`.'"
check "still interactive" interactive
check "a running session" run_in "$BACKEND" start 42
check "is left where it runs" grep -qxF '✓ session already running in execution mode: Issue #42 backend: Add a retry_limit setting to the upload' "$WORK/out"
check "and never opened twice" prints 3 sessions 'Issue #42 backend:'
check "while the main window stays in view" in_view backend
sessions_exit

echo "-- the window's name: the issue, then the PR from the moment it opens"
check "a session whose branch has no PR" task "$BACKEND" start 42
check "runs in window Issue #42" has_window backend 'Issue #42'
PRINTED_LINK="tests/skills/task/scripts/task.test.sh:315: 'https://github.com/acme/service/pull/21'"
check "a hook run after a command that printed another PR's link" pr_hook_ran "$ISSUE42/backend" 'grep -rn pull/ tests | head -1' "$PRINTED_LINK"
check "leaves the name" has_window backend 'Issue #42'
check "and so does one after a command that names gh pr create too" pr_hook_ran "$ISSUE42/backend" "grep -rn 'gh pr create' tests | head -1" "$PRINTED_LINK"
check "which still leaves the name" has_window backend 'Issue #42'
pr_from feat/42-add-a-retry-limit-setting-to-the-upload OPEN true '[]'
check "its gh pr create, which opens PR #21, runs its hook" pr_created "$ISSUE42/backend" 'https://github.com/acme/backend/pull/21'
check "which names the window Issue #42 PR #21" has_window backend 'Issue #42 PR #21'
check "and leaves the main window in view" in_view backend
sessions_exit
check "a session whose branch has a PR" task "$BACKEND" start 42
check "opens in window Issue #42 PR #21" has_window backend 'Issue #42 PR #21'
sessions_exit
rm "$TASK_TEST_STATE/pr-feat-42-add-a-retry-limit-setting-to-the-upload"

echo "-- start: an existing issue picks up its branch"
commit "$ISSUE7/backend"
rm -rf "$ISSUE7/backend"
check "a branch whose folder was deleted" task "$BACKEND" start 7
check "gets it back, on its own branch" prints fix/7-second-task branch_of "$ISSUE7/backend"
check "with its commit" prints 1 git -C "$ISSUE7/backend" rev-list --count origin/develop..HEAD
git -C "$ISSUE7/backend" push -q origin HEAD 2>/dev/null
PUSHED7="$(git -C "$ISSUE7/backend" rev-parse HEAD)"
ELSEWHERE="$WORK/elsewhere/backend"
git clone -q "$WORK/origin.git" "$ELSEWHERE"
check "a branch only on origin, in another clone" task "$ELSEWHERE" start 7
check "is checked out at origin's commit" prints "$PUSHED7" git -C "$WORK/elsewhere/worktrees/7-second-task/backend" rev-parse HEAD
check "tracking origin's branch" prints origin/fix/7-second-task git -C "$WORK/elsewhere/worktrees/7-second-task/backend" rev-parse --abbrev-ref '@{upstream}'

echo "-- start: the branch type is the task's mode, for its life"
ISSUE25="$WORK/repos/worktrees/25-design-the-next-step"
check "backend starts issue 25 as design" run_in "$BACKEND" start 25 design
check "on a design branch" prints design/25-design-the-next-step branch_of "$ISSUE25/backend"
check "and the start names design mode" grep -qxF '✓ session opened in design mode: Issue #25 backend: Design the next step' "$WORK/out"
check "in design mode, its permission prompts denied" launches_in design
check "and the project's own settings, its hook among them" has_project_settings
transcript "$ISSUE25/backend"
sessions_exit
check "a start with no type" run_in "$BACKEND" start 25
check "resumes it in design mode" grep -qxF '✓ session resumed in design mode: Issue #25 backend: Design the next step' "$WORK/out"
check "and launches it so" launches_in design
check "a start with another type" run_in "$BACKEND" start 25 feat
check "finds the running session, still in design mode" grep -qxF '✓ session already running in design mode: Issue #25 backend: Design the next step' "$WORK/out"
run_in "$BACKEND" status
check "the status line of a design task says so" prints 'Issue #25 Design the next step: design mode, session busy, no PR, active 0 min ago' status_line 25
check "and an execution task's names no mode" bash -c "grep -q '^Issue #42 ' '$WORK/out' && ! grep -q '^Issue #42 .*mode' '$WORK/out'"
sessions_exit
commit "$ISSUE25/backend"
rm -rf "$ISSUE25/backend"
check "a design branch whose folder was deleted" run_in "$BACKEND" start 25
check "comes back in design mode" bash -c "grep -qF '(branch design/25-design-the-next-step)' '$WORK/out' && grep -qF '✓ session resumed in design mode: ' '$WORK/out'"
check "and launches so" launches_in design
refuses "an unknown type is refused" '^unknown type feature: ' "$BACKEND" start 24 feature
check "before anything is created" test ! -e "$WORK/repos/worktrees/24-task-24"
squash_merged design/25-design-the-next-step
echo CLOSED >"$TASK_TEST_STATE/issue-25"
check "a design task finishes as any other" task "$BACKEND" finish 25

echo "-- start: --chrome turns on Claude in Chrome in the session it opens"
check "a start with --chrome" task "$BACKEND" start 29 feat --chrome
check "launches its session with --chrome" launched 'index("--chrome") != null'
sessions_exit
echo CLOSED >"$TASK_TEST_STATE/issue-29"
run_in "$BACKEND" finish 29

echo "-- start: a session launched by a command longer than the 1024 bytes a tty line holds"
# The length comes from the folders above the repository: a tmux socket's path, which holds the
# repository's name, holds about 100 bytes.
LONG="$WORK/$(printf 'long-%.0s' {1..30})/backend"
ISSUE26="$(dirname "$LONG")/worktrees/26-design-a-launch-longer-than-a-tty-line/backend"
git clone -q "$WORK/origin.git" "$LONG"
check "a design task in a repository with a long path" run_in "$LONG" start 26 design
GIT_DIR26="$(git -C "$ISSUE26" rev-parse --absolute-git-dir)"
check "has a command over 1024 bytes" larger_than "$GIT_DIR26/task-session.sh" 1024
check "and its session runs" grep -qxF "✓ session opened in design mode: Issue #26 backend: Design a launch longer than a tty line" "$WORK/out"
check "in design mode" launches_in design
check "its window's only process" interactive
sessions_exit
touch "$TASK_TEST_STATE/no-start"
check "a start whose session never runs fails" bash -c "! (cd '$LONG' && bash .claude/skills/task/scripts/task.sh start 26) >'$WORK/out' 2>&1"
check "says why, and never that a session opened" bash -c "
  tail -n 1 '$WORK/out' | grep -q '^no session runs in .* 30 seconds after its launch: ' && ! grep -q '^✓ session' '$WORK/out'"
check "and its window has closed" closes backend 'Issue #26'
rm "$TASK_TEST_STATE/no-start"

echo "-- start: refused while the project's own settings are not JSON"
printf '{bad\n' >"$LONG/.claude/settings.project.json"
LAUNCHES=$(wc -l <"$TASK_TEST_STATE/launches")
refuses "a start whose project settings are not JSON fails, and names the file" 'settings\.project\.json' "$LONG" start 26
check "and launches nothing" prints "$LAUNCHES" wc -l <"$TASK_TEST_STATE/launches"
git -C "$LONG" checkout -q -- .claude/settings.project.json

echo "-- finish: refused while anything would be lost"
refuses "an open issue does not finish" 'still open' "$BACKEND" finish 42
check "a task whose session runs" task "$BACKEND" start 42
echo CLOSED >"$TASK_TEST_STATE/issue-42"
echo notes >"$ISSUE42/backend/notes.md"
refuses "untracked files block it" 'untracked files' "$BACKEND" finish 42
check "and the worktree stays" test -f "$ISSUE42/backend/notes.md"
check "and so does its session" has_window backend 'Issue #42'
rm "$ISSUE42/backend/notes.md"
commit "$ISSUE42/backend"
refuses "a commit that no merged PR holds blocks it" 'feat/42-add-a-retry-limit-setting-to-the-upload has commits that no merged PR holds$' "$BACKEND" finish 42
git -C "$ISSUE42/backend" push -q origin HEAD 2>/dev/null
squash_merged feat/42-add-a-retry-limit-setting-to-the-upload

echo "-- finish: closed issue, nothing unshipped"
check "a merged PR that holds the branch's tip covers it" task "$BACKEND" finish 42
check "its session ended, and its window closed" closes backend 'Issue #42'
check "its worktree is gone" test ! -e "$ISSUE42/backend"
check "its local branch is gone" bash -c "! git -C '$BACKEND' rev-parse -q --verify feat/42-add-a-retry-limit-setting-to-the-upload"
check "the issue folder stays for frontend" test -d "$ISSUE42/frontend"
check "a branch with no commits finishes" task "$FRONTEND" finish 42
check "the last one removes the issue folder" test ! -e "$ISSUE42"

echo "-- finish: never from inside the worktree it removes"
echo CLOSED >"$TASK_TEST_STATE/issue-7"
commit "$ISSUE7/backend"
check "not from a shell inside it" bash -c "cd '$ISSUE7/backend' && bash '$BACKEND/.claude/skills/task/scripts/task.sh' finish 7 2>&1 | grep -q 'from outside its worktree'"
refuses "not through its own copy of task.sh" "main checkout's" "$ISSUE7/backend" finish 7
refuses "its unpushed commit blocks it" 'no merged PR holds' "$BACKEND" finish 7

echo "-- finish: commits made after the task's PR merged"
squash_merged fix/7-second-task
commit "$ISSUE7/backend"
refuses "a commit made after its PR merged blocks it" 'no merged PR holds' "$BACKEND" finish 7
git -C "$ISSUE7/backend" push -q origin HEAD 2>/dev/null
refuses "pushed, it blocks it all the same" 'no merged PR holds' "$BACKEND" finish 7
squash_merged fix/7-second-task
check "a second merged PR, which holds it, covers it" task "$BACKEND" finish 7
check "its worktree is gone" test ! -e "$ISSUE7/backend"

echo "-- finish: every local branch of the issue"
ISSUE12="$WORK/repos/worktrees/12-task-12"
check "backend starts issue 12" task "$BACKEND" start 12
commit "$ISSUE12/backend"
# The task moves on to a second branch for a follow-up PR and leaves its first one unpushed.
git -C "$ISSUE12/backend" switch -q -c docs/12-follow-up origin/develop
git -C "$BACKEND" branch -q feat/112-other origin/develop
echo CLOSED >"$TASK_TEST_STATE/issue-12"
refuses "an unshipped branch beside the worktree's blocks it" 'feat/12-task-12 has commits' "$BACKEND" finish 12
check "before anything is removed" test -d "$ISSUE12/backend"

echo "-- finish: --force drops the commits that no merged PR holds"
DROPPED12="$(git -C "$BACKEND" rev-parse --short feat/12-task-12)"
check "a forced finish ends the task" run_in "$BACKEND" finish 12 --force
check "and names the last commit of each branch it deletes" grep -qxF "Deleted branch feat/12-task-12 (was $DROPPED12)." "$WORK/out"
check "both branches of the issue are gone" prints '' git -C "$BACKEND" for-each-ref 'refs/heads/*/12-*'
check "another issue's branch stays" git -C "$BACKEND" rev-parse -q --verify feat/112-other

echo "-- finish: a worktree whose folder git cannot delete in full"
ISSUE30="$WORK/repos/worktrees/30-task-30"
check "backend starts issue 30" task "$BACKEND" start 30
echo CLOSED >"$TASK_TEST_STATE/issue-30"
chmod a-w "$ISSUE30/backend/.claude/hooks"
check "its finish ends the task all the same" run_in "$BACKEND" finish 30
check "and names what is left to delete by hand" grep -qxF "✓ issue 30 finished: session closed, worktree removed, branches removed: feat/30-task-30; delete by hand what is left of $ISSUE30/backend" "$WORK/out"
check "its session ended, and its window closed" closes backend 'Issue #30'
check "its branch is gone" bash -c "! git -C '$BACKEND' rev-parse -q --verify feat/30-task-30"
chmod -R u+w "$ISSUE30" && rm -rf "$ISSUE30"

echo "-- cleanup: finishes every task whose issue is closed"
ISSUE8="$WORK/repos/worktrees/8-task-8"
ISSUE9="$WORK/repos/worktrees/9-task-9"
ISSUE10="$WORK/repos/worktrees/10-task-10"
check "backend starts issue 8" task "$BACKEND" start 8
check "and issue 9" task "$BACKEND" start 9
check "and issue 10" task "$BACKEND" start 10
echo CLOSED >"$TASK_TEST_STATE/issue-8"
echo CLOSED >"$TASK_TEST_STATE/issue-9"
echo notes >"$ISSUE8/backend/notes.md"
check "a cleanup goes on past a refused finish" run_in "$BACKEND" cleanup
check "it finished the closed task" test ! -e "$ISSUE9"
check "and removed its branch" bash -c "! git -C '$BACKEND' rev-parse -q --verify feat/9-task-9"
check "it reported the finish in one line" grep -qxF '✓ issue 9 finished: session closed, worktree removed, branches removed: feat/9-task-9' "$WORK/out"
check "and the refusal in one line, with why" grep -qx "✗ issue 8 not finished: $ISSUE8/backend has uncommitted or untracked files: .*" "$WORK/out"
check "with no line of git's own" bash -c "! grep -q '^fatal:' '$WORK/out'"
check "and kept the refused worktree" test -f "$ISSUE8/backend/notes.md"

echo "-- cleanup: on its own"
rm "$ISSUE8/backend/notes.md"
check "a cleanup runs on its own" run_in "$BACKEND" cleanup
check "it finished the closed task" test ! -e "$ISSUE8"
check "it left the open task alone" test -d "$ISSUE10/backend"
check "and printed one line, for the finish" prints '✓ issue 8 finished: session closed, worktree removed, branches removed: feat/8-task-8' cat "$WORK/out"

echo "-- cleanup: from inside a task worktree"
echo CLOSED >"$TASK_TEST_STATE/issue-10"
check "a cleanup from the task's own session" run_in "$ISSUE10/backend" cleanup
check "refuses the finish of its own worktree" grep -qx '✗ issue 10 not finished: finish issue 10 from outside its worktree: .*' "$WORK/out"
check "which stays" test -d "$ISSUE10/backend"
run_in "$BACKEND" cleanup
check "until a cleanup from the main checkout" test ! -e "$ISSUE10"

echo "-- status: every task in one view, and it finishes none"
ISSUE11="$WORK/repos/worktrees/11-task-11"
ISSUE13="$WORK/repos/worktrees/13-task-13"
ISSUE14="$WORK/repos/worktrees/14-task-14"
ISSUE17="$WORK/repos/worktrees/17-task-17"
check "backend starts issue 11" task "$BACKEND" start 11
check "and issue 13" task "$BACKEND" start 13
check "and issue 14" task "$BACKEND" start 14
check "and issue 17" task "$BACKEND" start 17
echo CLOSED >"$TASK_TEST_STATE/issue-14"
echo "$ISSUE11/backend $LISTED_PID idle" >"$TASK_TEST_STATE/running"
transcript "$ISSUE11/backend" old 200001010000
transcript "$ISSUE11/backend"
PENDING='{"__typename": "CheckRun", "name": "lint", "status": "IN_PROGRESS", "conclusion": ""}'
FAILED='{"__typename": "CheckRun", "name": "test", "status": "COMPLETED", "conclusion": "FAILURE"}'
CONTEXT='{"__typename": "StatusContext", "context": "ci", "state": "SUCCESS"}'
PASSED='{"__typename": "CheckRun", "workflowName": "Gate", "name": "gate", "status": "COMPLETED", "conclusion": "SUCCESS"}'
pr_from feat/11-task-11 OPEN false "[$PENDING, $CONTEXT]"
check "a look runs" run_in "$BACKEND" status
check "a task's session, PR, checks and last write" prints "Issue #11 Task 11: session idle, PR #21 open, checks pending, active 0 min ago" status_line 11
check "a task with none of them yet, marked" prints "Issue #13 Task 13: no session, no PR, no transcript, needs attention" status_line 13
check "it finishes no task whose issue closed" test -d "$ISSUE14/backend"
check "and lists it" status_line 14
check "it opens with the In progress heading" prints 'In progress:' head -n 1 "$WORK/out"
check "under which is one line per task" lines_per_task 4
pr_from feat/11-task-11 OPEN true "[$FAILED, $CONTEXT]"
run_in "$BACKEND" status
check "a draft, with the verdict on its checks" bash -c "grep -qF 'Issue #11 Task 11: session idle, PR #21 draft, checks failed,' '$WORK/out'"
pr_from feat/11-task-11 CLOSED true "[]"
run_in "$BACKEND" status
check "a PR closed while it was a draft, which GitHub still marks as one, is closed" \
  prints "Issue #11 Task 11: session idle, PR #21 closed, no checks, active 0 min ago" status_line 11
pr_from feat/11-task-11 MERGED false "[]"
transcript "$ISSUE11/backend" session 200001010000
run_in "$BACKEND" status
check "a merged PR with no checks" bash -c "grep -qF 'PR #21 merged, no checks,' '$WORK/out'"
check "a session idle for days, marked" bash -c "grep -qE '^Issue #11 Task 11: session idle, .*, active [0-9]+ d ago, needs attention$' '$WORK/out'"

echo "-- status: marks the tasks that need attention"
transcript "$ISSUE13/backend" old 200001010000
run_in "$BACKEND" status
check "a session idle for 10 minutes" grep -qE '^Issue #11 Task 11: session idle, .*, needs attention$' "$WORK/out"
check "and a session gone for 10 minutes" grep -qE '^Issue #13 Task 13: no session, .*, needs attention$' "$WORK/out"
transcript "$ISSUE11/backend"
transcript "$ISSUE13/backend"
run_in "$BACKEND" status
check "not a session idle, nor one gone, for less than 10 minutes" bash -c "
  grep -q '^Issue #11 Task 11: session idle,' '$WORK/out' && grep -q '^Issue #13 Task 13: no session,' '$WORK/out' &&
  ! grep -qE '^Issue #1[13] .*needs attention' '$WORK/out'"
echo "$ISSUE11/backend $LISTED_PID waiting" >"$TASK_TEST_STATE/running"
run_in "$BACKEND" status
check "a waiting session at once" bash -c "grep -qE '^Issue #11 Task 11: session waiting, .*, needs attention$' '$WORK/out' && ! grep -qE '^Issue #13 .*needs attention' '$WORK/out'"
echo "$ISSUE11/backend $LISTED_PID" >"$TASK_TEST_STATE/running"
transcript "$ISSUE11/backend" session 200001010000
transcript "$ISSUE11/backend" old 200001010000
run_in "$BACKEND" status
check "nor a busy one whose PR merged, however long ago it wrote" bash -c "grep -qE '^Issue #11 Task 11: session busy, PR #21 merged, .*, active [0-9]+ d ago$' '$WORK/out'"
pr_from feat/11-task-11 OPEN false "[$PASSED]"
run_in "$BACKEND" status
check "but a busy one quiet for 10 minutes at a ready PR whose checks passed, as it waits for the merge" \
  grep -qE '^Issue #11 Task 11: session busy, PR #21 open, checks passed, .*, needs attention$' "$WORK/out"
pr_from feat/11-task-11 OPEN false "[$CONTEXT]"
run_in "$BACKEND" status
check "or whose gate did not run" grep -qE '^Issue #11 Task 11: session busy, PR #21 open, gate not run, .*, needs attention$' "$WORK/out"
pr_from feat/11-task-11 OPEN true "[$FAILED]"
run_in "$BACKEND" status
check "or at a draft, whatever its checks, as it may wait for the owner's word" \
  grep -qE '^Issue #11 Task 11: session busy, PR #21 draft, checks failed, .*, needs attention$' "$WORK/out"
transcript "$ISSUE11/backend" session/subagents/agent-a
run_in "$BACKEND" status
check "not one whose subagent writes, such as its reviewer" grep -qE '^Issue #11 Task 11: session busy, PR #21 draft, checks failed, active 0 min ago$' "$WORK/out"
transcript "$ISSUE11/backend" session/subagents/agent-a 200001010000
pr_from feat/11-task-11 OPEN false "[$PASSED, $FAILED]"
run_in "$BACKEND" status
check "nor one whose checks failed, since the failure wakes it" grep -qE '^Issue #11 Task 11: session busy, PR #21 open, checks failed, active [0-9]+ d ago$' "$WORK/out"
pr_from feat/11-task-11 OPEN false "[$PASSED, $PENDING]"
run_in "$BACKEND" status
check "nor one whose checks run" grep -qE '^Issue #11 Task 11: session busy, PR #21 open, checks pending, active [0-9]+ d ago$' "$WORK/out"
pr_from feat/11-task-11 OPEN false "[$PASSED]"
transcript "$ISSUE11/backend"
run_in "$BACKEND" status
check "nor one at a ready PR that wrote less than 10 minutes ago" grep -qE '^Issue #11 Task 11: session busy, PR #21 open, checks passed, active 0 min ago$' "$WORK/out"

echo "-- status: a task whose issue must wait is on hold, and needs no attention"
transcript "$ISSUE11/backend" session 200001010000
echo 23 >"$TASK_TEST_STATE/blocked-by-11"
run_in "$BACKEND" status
check "a finished PR whose issue is blocked, with the open blocker" \
  grep -qE '^Issue #11 Task 11: session busy, PR #21 open, checks passed, active [0-9]+ d ago, on hold: blocked by #23$' "$WORK/out"
echo backlog >"$TASK_TEST_STATE/labels-11"
printf '%s' 'Parked: waits for the release' >"$TASK_TEST_STATE/comment-11000"
run_in "$BACKEND" status
check "and parked too, with the reason" grep -qE '^Issue #11 .* on hold: blocked by #23; parked: waits for the release$' "$WORK/out"
listed_as "$ISSUE11/backend" waiting
run_in "$BACKEND" status
check "but not one whose session waits for an answer, which needs attention all the same" grep -qE '^Issue #11 Task 11: session waiting, .*, needs attention$' "$WORK/out"
listed_as "$ISSUE11/backend" busy
rm "$TASK_TEST_STATE"/{blocked-by-11,labels-11,comment-11000}
run_in "$BACKEND" status
check "which needs attention once the hold ends" grep -qE '^Issue #11 .*, checks passed, active [0-9]+ d ago, needs attention$' "$WORK/out"

echo "-- on-session-start: sends the session to /task:status, which runs the cleanup and the status"
echo CLOSED >"$TASK_TEST_STATE/issue-17"
touch "$TASK_TEST_STATE/gh-down" "$TASK_TEST_STATE/claude-down"
check "a session start in the main checkout, with gh and claude down" run_in "$BACKEND" on-session-start
check "prints only the line that names /task:status" prints 'In your first reply, report the status to the owner through /task:status.' cat "$WORK/out"
check "and finishes nothing" bash -c "test -d '$ISSUE14/backend' && test -d '$ISSUE17/backend'"
check "a session start in a task worktree" run_in "$ISSUE11/backend" on-session-start
check "says nothing" test ! -s "$WORK/out"
check "a session start where no task is" run_in "$FRONTEND" on-session-start
check "says nothing either" test ! -s "$WORK/out"
rm "$TASK_TEST_STATE/gh-down" "$TASK_TEST_STATE/claude-down"
run_in "$BACKEND" cleanup

echo "-- start: leaves the cleanup and the status to /task:status"
ISSUE16="$WORK/repos/worktrees/16-task-16"
check "backend starts issue 16" task "$BACKEND" start 16
echo CLOSED >"$TASK_TEST_STATE/issue-16"
check "a start" run_in "$BACKEND" start 15
check "finishes no task, and prints no task line" bash -c "test -d '$ISSUE16/backend' && ! grep -q '^Issue #' '$WORK/out'"
run_in "$BACKEND" cleanup

echo "-- park and block: a start refuses an issue that must wait, and says why"
check "an issue parks where the label never was" task "$BACKEND" park 18 "planned in #19"
check "which creates the label" grep -qx backlog "$TASK_TEST_STATE/repo-labels"
check "labels the issue" grep -qx backlog "$TASK_TEST_STATE/labels-18"
check "and gives the reason in a comment" prints 'Parked: planned in #19' cat "$TASK_TEST_STATE/comment-18000"
refuses "a start refuses a parked issue, naming the reason" '^issue 18 is parked: planned in #19$' "$BACKEND" start 18
check "and creates nothing" test ! -e "$WORK/repos/worktrees/18-task-18"
printf '%s' "A comment of the owner's" >"$TASK_TEST_STATE/comment-18001"
check "a park where the label is" task "$BACKEND" park 18 "waits for the review"
refuses "the reason named is the last one given" '^issue 18 is parked: waits for the review$' "$BACKEND" start 18
printf '18\n5\n' >"$TASK_TEST_STATE/blocked-by-19"
echo backlog >"$TASK_TEST_STATE/labels-19"
refuses "a start refuses a blocked issue, naming its open blocker only" '^issue 19 is blocked by #18$' "$BACKEND" start 19
refuses "and, parked too, the reason, even when no comment gives one" '^issue 19 is parked: no reason given$' "$BACKEND" start 19
echo CLOSED >"$TASK_TEST_STATE/issue-18"
run_in "$BACKEND" start 19
check "a block clears itself when its blocker closes" prints 'issue 19 is parked: no reason given' cat "$WORK/out"
rm "$TASK_TEST_STATE/labels-19"
check "and a released issue starts" task "$BACKEND" start 19
check "with its worktree" test -d "$WORK/repos/worktrees/19-task-19/backend"

echo "-- start: an issue that has sub-issues is a task with the pieces of its stack"
echo 2 >"$TASK_TEST_STATE/sub-issues-19"
check "a task whose issue has sub-issues starts again" task "$BACKEND" start 19
rm "$TASK_TEST_STATE/sub-issues-19"

echo "-- status: every open issue, under the first heading that fits"
# By now 11, 13, 15 and 19 have a task worktree in backend, and every other issue up to 19 is closed.
echo backlog >"$TASK_TEST_STATE/labels-11"
echo backlog >"$TASK_TEST_STATE/labels-20"
printf '%s' 'Parked: planned in #19' >"$TASK_TEST_STATE/comment-20000"
echo backlog >"$TASK_TEST_STATE/labels-21"
printf '%s' 'Parked: waits for the review' >"$TASK_TEST_STATE/comment-21000"
echo 22 >"$TASK_TEST_STATE/blocked-by-21"
printf '20\n5\n' >"$TASK_TEST_STATE/blocked-by-22"
check "a look runs" run_in "$BACKEND" status
check "four headings, in order" prints "$(printf '%s\n' 'In progress:' Ready: Blocked: Parked:)" grep -v '#' "$WORK/out"
check "a task's issue only under In progress, even parked" bash -c "
  test \"\$(grep -c '#11 ' '$WORK/out')\" -eq 1 && grep -q '^Issue #11 Task 11: session ' '$WORK/out'"
rm "$TASK_TEST_STATE/labels-11"
check "ready issues, lowest number first, each with its whole title" \
  prints "$(printf '#23 Task 23, with a title longer than the forty characters of a task line\n#24 Task 24')" under Ready
check "a blocked one, naming its open blockers" prints '#22 Task 22: blocked by #20' under Blocked
check "a parked one with its reason, and one parked and blocked, once, naming its blocker" \
  prints "$(printf '#20 Task 20: planned in #19\n#21 Task 21: waits for the review; blocked by #22')" under Parked
echo 23 >"$TASK_TEST_STATE/parent-24"
run_in "$BACKEND" status
check "a sub-issue of a listed issue, a piece of that issue's stack, is left out" \
  prints '#23 Task 23, with a title longer than the forty characters of a task line' under Ready
echo 11 >"$TASK_TEST_STATE/parent-24"
run_in "$BACKEND" status
check "and so is a piece of a task in progress" \
  prints '#23 Task 23, with a title longer than the forty characters of a task line' under Ready
rm "$TASK_TEST_STATE/parent-24"
echo CLOSED >"$TASK_TEST_STATE/issue-22"
run_in "$BACKEND" status
check "a closed issue leaves, with its block and its empty heading" bash -c "
  ! grep -qE '^Blocked:|^#22 ' '$WORK/out' && grep -qx '#21 Task 21: waits for the review' '$WORK/out'"
touch "$TASK_TEST_STATE/claude-down"
check "a look where there is no task worktree, with claude down" run_in "$FRONTEND" status
check "lists the backlog, with no In progress heading" bash -c "
  ! grep -q '^In progress:' '$WORK/out' && grep -qx '#24 Task 24' '$WORK/out'"
rm "$TASK_TEST_STATE/claude-down"

echo "-- status: pulls origin/develop into the main checkout, and loses none of its files"
# The PR's line comes second in task.sh: a file written in place would break the bash that runs it.
{
  head -n 1 "$SCRIPTS/task.sh"
  echo '# A later version.'
  tail -n +2 "$SCRIPTS/task.sh"
} >"$WORK/seed/.claude/skills/task/scripts/task.sh"
merge_pr
echo notes >"$BACKEND/notes.md"
echo '# The owner changed this.' >>"$BACKEND/.claude/agentic.conf"
check "a status after a PR that changes task.sh itself merged" run_in "$BACKEND" status
check "brings the main checkout to origin/develop" at_origin
check "keeps an untracked file, and an uncommitted change to a file the PR leaves alone" bash -c "
  test \"\$(cat '$BACKEND/notes.md')\" = notes && test \"\$(tail -n 1 '$BACKEND/.claude/agentic.conf')\" = '# The owner changed this.'"
check "and says nothing of the checkout" bash -c "! grep -q 'main checkout' '$WORK/out'"
pr_adds README.md 'A second PR.'
BRANCH11="$(git -C "$ISSUE11/backend" rev-parse HEAD)"
check "a status from a task's worktree" run_in "$ISSUE11/backend" status
check "pulls the main checkout" at_origin
check "and leaves the task's branch where it was" prints "$BRANCH11" git -C "$ISSUE11/backend" rev-parse HEAD

echo "-- status: says that the main checkout is behind, and why, when it can't pull"
HELD="$(git -C "$BACKEND" rev-parse HEAD)"
pr_adds notes.md 'The notes of the PR.'
check "a status where an untracked file is in a PR's way" run_in "$BACKEND" status
check "says how many commits the checkout lacks, with git's reason and the file" says_behind 1 'would be overwritten by merge' notes.md
check "after the tasks and the backlog" bash -c "grep -q '^#24 ' '$WORK/out' && ! sed -n '/^The main checkout lacks/,\$p' '$WORK/out' | grep -q '#'"
check "and leaves the checkout as it was" prints "$HELD" git -C "$BACKEND" rev-parse HEAD
check "and the file" prints notes cat "$BACKEND/notes.md"
rm "$BACKEND/notes.md"
pr_adds .claude/agentic.conf '# The PR changed this.'
run_in "$BACKEND" status
check "an uncommitted change to a file a PR changes holds both PRs back, and is named" says_behind 2 'would be overwritten by merge' agentic.conf
check "and stays as it was" prints '# The owner changed this.' tail -n 1 "$BACKEND/.claude/agentic.conf"
git -C "$BACKEND" restore .claude/agentic.conf
echo .env >>"$BACKEND/.git/info/exclude"
echo secret >"$BACKEND/.env"
pr_adds .env 'The key of the PR.'
run_in "$BACKEND" status
check "a file that git ignores holds a PR back too, and is named" says_behind 3 'would be overwritten by merge' .env
check "and stays as it was" prints secret cat "$BACKEND/.env"
rm "$BACKEND/.env"
git -C "$BACKEND" switch -q -c side
run_in "$BACKEND" status
check "on another branch, the status names it" says_behind 3 'it is on side, not on develop'
check "and moves neither that branch nor develop" prints "$(printf '%s\n' "$HELD" "$HELD")" git -C "$BACKEND" rev-parse side develop
git -C "$BACKEND" switch -q develop
git -C "$BACKEND" branch -q -D side
git -C "$BACKEND" remote set-url origin "$WORK/none.git"
check "a status that can't reach origin fails" bash -c "! (cd '$BACKEND' && bash .claude/skills/task/scripts/task.sh status) >'$WORK/out' 2>&1"
check "with git's reason, after the tasks" bash -c "grep -q '^Issue #11 ' '$WORK/out' && grep -q '^fatal: ' '$WORK/out'"
git -C "$BACKEND" remote set-url origin "$WORK/origin.git"
run_in "$BACKEND" status
check "with each cause gone, the next status pulls" at_origin

echo "-- plan: a task's design, its first plan kept and its final plan pinned"
# The heading of the owner's comment only starts like a plan's.
OWNERS="$(printf '## Planning, in the words of the owner\n\nA note.')"
printf '%s' "$OWNERS" >"$TASK_TEST_STATE/comment-24000"
FIRST="$(printf '## Plan\n\nBuild one thing.')"
printf 'Build one thing.\n' >"$ISSUE11/backend/plan.md"
check "a session posts its plan, from a path relative to its folder" run_in "$ISSUE11/backend" plan 24 plan.md
check "as a comment that holds the heading Plan, then the file's text, and nothing else" \
  prints "$FIRST" cat "$TASK_TEST_STATE/comment-24001"
check "the issue's pinned comment" prints 24001 cat "$TASK_TEST_STATE/pinned-24"
REVIEW="$(printf '## Plan review\n\nAbout right.')"
printf '%s' "$REVIEW" >"$TASK_TEST_STATE/comment-24002"
PLAN='Build another thing.

It adds no setting.'
printf '%s\n' "$PLAN" >"$WORK/plan.md"
check "a plan posted again" task "$BACKEND" plan 24 "$WORK/plan.md"
check "is the final plan, a new comment below the review" \
  prints "$(printf '## Plan\n\n%s' "$PLAN")" cat "$TASK_TEST_STATE/comment-24003"
check "the first plan stays as it was" prints "$FIRST" cat "$TASK_TEST_STATE/comment-24001"
check "the pin moves to the final plan" prints 24003 cat "$TASK_TEST_STATE/pinned-24"
rm "$TASK_TEST_STATE/pinned-24"
printf 'Build a third thing.\n' >"$WORK/plan.md"
check "a plan posted a third time" task "$BACKEND" plan 24 "$WORK/plan.md"
check "replaces the text of the final plan, under the same heading" \
  prints "$(printf '## Plan\n\nBuild a third thing.')" cat "$TASK_TEST_STATE/comment-24003"
check "adds no third plan" test ! -e "$TASK_TEST_STATE/comment-24004"
check "and pins it again, where the pin was lost" prints 24003 cat "$TASK_TEST_STATE/pinned-24"
check "the first plan still stays as it was" prints "$FIRST" cat "$TASK_TEST_STATE/comment-24001"
check "the owner's comment stays as it was" prints "$OWNERS" cat "$TASK_TEST_STATE/comment-24000"
check "and so does the review" prints "$REVIEW" cat "$TASK_TEST_STATE/comment-24002"
refuses "a file that is not there posts no plan" 'No such file' "$BACKEND" plan 23 "$WORK/none.md"
check "not even an empty one" test ! -e "$TASK_TEST_STATE/comment-23000"

echo "-- bar and mark: each task under its mark, those that need the owner first"
# By now 11, 13, 15 and 19 have a task worktree in backend, and issue 24 has a plan.
check "backend starts issue 23 in design mode" task "$BACKEND" start 23 design
check "and issue 24 as chore" task "$BACKEND" start 24 chore
listed_as "$ISSUE11/backend" idle
transcript "$ISSUE11/backend" session 200001010000
transcript "$ISSUE13/backend"
transcript "$WORK/repos/worktrees/19-task-19/backend"
check "a plan posted on issue 13" task "$BACKEND" plan 13 "$WORK/plan.md"
pr_from feat/11-task-11 OPEN false "[$PASSED]"
pr_from feat/19-task-19 OPEN true "[$PENDING]"
pr_from design/23-task-23-with-a-title-longer-than-the OPEN false "[$PASSED]"
DESIGN23="$WORK/repos/worktrees/23-task-23-with-a-title-longer-than-the/backend"
transcript "$DESIGN23" session 200001010000
run_in "$BACKEND" bar
check "a busy session quiet for 10 minutes at a ready PR whose checks passed is stalled too" \
  prints '🛑 Issue #11 PR #21, Issue #23 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
transcript "$DESIGN23"
run_in "$BACKEND" bar
check "a task that needs attention is stalled, every other one runs, and one stalled task needs the owner" \
  prints '🛑 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #23 PR #21, Issue #24 · 1 needs you' cat "$WORK/out"
check "the main session marks a PR ready to merge" run_in "$BACKEND" mark 11 🟢
check "and prints nothing" test ! -s "$WORK/out"
run_in "$BACKEND" reply
check "the reply's lines: how many tasks need the owner, then the table, those that need the owner first, each task's name with its PR in a column, its title, a ✓ under each step done and the mark at the step the task is at, then the legend" \
  prints "$(
    printf '%s\n\n' '1 thing needs you.'
    printf '%58s%s\n' '' 'plan    build   review  merge'
    printf '%-18s%-40s%s\n' 'Issue #11 PR #21' 'Task 11' '✓       ✓       ✓       🟢' 'Issue #13' 'Task 13' '✓       ⏳' \
      'Issue #15' 'Task 15' '⏳' 'Issue #19 PR #21' 'Task 19' '✓       ✓       ⏳' \
      'Issue #23 PR #21' 'Task 23, with a title longer than the' '✓       ✓       ✓       ⏳' 'Issue #24' 'Task 24' '✓       ⏳'
    printf '\n%s\n' '🟢 PR ready to merge · 💬 your answer · 🛑 stalled · ⏳ running · 💤 on hold'
  )" cat "$WORK/out"
run_in "$BACKEND" bar
check "the bar gives the same marks" \
  prints '🟢 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #23 PR #21, Issue #24 · 1 needs you' cat "$WORK/out"
transcript "$ISSUE11/backend"
run_in "$BACKEND" bar
check "a mark lapses once its session writes" \
  prints '⏳ Issue #11 PR #21, Issue #13, Issue #15, Issue #19 PR #21, Issue #23 PR #21, Issue #24 · 0 need you' cat "$WORK/out"
run_in "$BACKEND" reply
check "and the reply then opens with nothing that needs the owner" prints 'Nothing needs you. 6 tasks are running.' head -n 1 "$WORK/out"
transcript "$ISSUE11/backend" session 200001010000
task "$BACKEND" mark 11 🟢 >/dev/null
check "a new mark replaces those given before" run_in "$BACKEND" mark 23 💬
run_in "$BACKEND" bar
check "and each mark is a group of its own" \
  prints '💬 Issue #23 PR #21 · 🛑 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
task "$BACKEND" mark 11 🟢 23 💬 >/dev/null
run_in "$BACKEND" bar
check "two marks given at once" \
  prints '🟢 Issue #11 PR #21 · 💬 Issue #23 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
pr_from feat/11-task-11 OPEN false "[$FAILED]"
run_in "$BACKEND" bar
check "a mark lapses once its PR changes, and the others stand" \
  prints '💬 Issue #23 PR #21 · 🛑 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
echo 24 >"$TASK_TEST_STATE/blocked-by-23"
run_in "$BACKEND" bar
check "a task put on hold comes last and needs nothing, whatever mark it had" \
  prints '🛑 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 💤 Issue #23 PR #21 · 1 needs you' cat "$WORK/out"
echo 24 >"$TASK_TEST_STATE/blocked-by-11"
run_in "$BACKEND" reply
check "and the reply does not count it as running" prints 'Nothing needs you. 4 tasks are running.' head -n 1 "$WORK/out"
rm "$TASK_TEST_STATE"/{blocked-by-11,blocked-by-23}
pr_from feat/13-task-13 CLOSED true '[]'
run_in "$BACKEND" reply
check "a task whose PR was closed is back at the build" \
  grep -qxF "$(printf '%-18s%-40s%s' 'Issue #13 PR #21' 'Task 13' '✓       ⏳')" "$WORK/out"
rm "$TASK_TEST_STATE/pr-feat-13-task-13"
refuses "a running mark is the task's state's to give" 'gives 🟢 or 💬, not ⏳' "$BACKEND" mark 15 ⏳
refuses "a mark for an issue with no task" 'issue 42 has no task in progress' "$BACKEND" mark 42 🟢
refuses "nor for a task's issue with a leading zero" 'issue 011 has no task in progress' "$BACKEND" mark 011 🟢
refuses "an issue with no mark" '^usage:' "$BACKEND" mark 23 💬 15
run_in "$BACKEND" bar
check "a refused mark leaves the marks given before" \
  prints '💬 Issue #23 PR #21 · 🛑 Issue #11 PR #21 · ⏳ Issue #13, Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
echo CLOSED >"$TASK_TEST_STATE/issue-13"
run_in "$BACKEND" bar
check "a task whose issue closed leaves the bar" \
  prints '💬 Issue #23 PR #21 · 🛑 Issue #11 PR #21 · ⏳ Issue #15, Issue #19 PR #21, Issue #24 · 2 need you' cat "$WORK/out"
run_in "$FRONTEND" bar
check "where no task is in progress, the bar says only that nothing needs the owner" prints '0 need you' cat "$WORK/out"
run_in "$FRONTEND" reply
check "and the reply says so, with no table" prints 'Nothing needs you. 0 tasks are running.' cat "$WORK/out"
touch "$TASK_TEST_STATE/gh-down"
run_in "$BACKEND" bar
check "a bar whose read of the tasks fails says so, and gives no count" prints 'The bar could not read the tasks.' cat "$WORK/out"
check "and a reply whose read fails fails, and prints nothing" bash -c "! (cd '$BACKEND' && bash .claude/skills/task/scripts/task.sh reply) >'$WORK/out' 2>&1 && test ! -s '$WORK/out'"
rm "$TASK_TEST_STATE/gh-down"

echo "-- a project that is a git submodule: its main checkout is the folder that holds its files"
# Named api, in parent/service, so the data folder's name differs from the files' folder's.
PARENT="$WORK/parent"
SUBMODULE="$PARENT/service"
ISSUE24="$PARENT/worktrees/24-task-24"
ISSUE23="$PARENT/worktrees/23-task-23-with-a-title-longer-than-the"
git init -q -b develop "$PARENT"
git -C "$PARENT" -c protocol.file.allow=always submodule add -q --name api "$WORK/origin.git" service
git -C "$PARENT" -c user.name=t -c user.email=t@t commit -qm parent
tmux_main "$SUBMODULE"
check "a submodule's main checkout starts issue 24" run_in "$SUBMODULE" start 24
check "the worktree is <root>/<n>-<slug>/service, the root resolved from the submodule's files" test -d "$ISSUE24/service"
check "a worktree of the submodule's repository, with its files at the root" bash -c "
  test \"\$(git -C '$ISSUE24/service' rev-parse --path-format=absolute --git-common-dir)\" = '$PARENT/.git/modules/api' &&
  test -f '$ISSUE24/service/.claude/agentic.conf'"
check "on branch feat/<n>-<slug>" prints feat/24-task-24 branch_of "$ISSUE24/service"
check "in window Issue #24 of the tmux named after the files' folder" has_window service 'Issue #24'
check "a start inside the submodule's worktree" task "$ISSUE24/service" start 23
check "resolves from the main checkout" test -d "$ISSUE23/service"
SUBMODULE_TASKS="$(printf 'Issue #23 Task 23, with a title longer than the: session busy, no PR, no transcript\nIssue #24 Task 24: session busy, no PR, no transcript')"
check "a look from the main checkout" run_in "$SUBMODULE" status
check "lists its tasks" prints "$SUBMODULE_TASKS" under 'In progress'
run_in "$ISSUE24/service" status
check "and so does a look from a task's worktree" prints "$SUBMODULE_TASKS" under 'In progress'
check "a session start in its main checkout" run_in "$SUBMODULE" on-session-start
check "names /task:status" prints 'In your first reply, report the status to the owner through /task:status.' cat "$WORK/out"
check "a session start in its task worktree" run_in "$ISSUE24/service" on-session-start
check "says nothing" test ! -s "$WORK/out"
echo CLOSED >"$TASK_TEST_STATE/issue-24"
check "a closed task finishes from the main checkout" task "$SUBMODULE" finish 24
check "its session ended, and its window closed" closes service 'Issue #24'
check "its worktree is gone" test ! -e "$ISSUE24"
check "and its branch" bash -c "! git -C '$SUBMODULE' rev-parse -q --verify feat/24-task-24"
echo CLOSED >"$TASK_TEST_STATE/issue-23"
check "a cleanup from the main checkout" run_in "$SUBMODULE" cleanup
check "finishes the other" grep -qxF '✓ issue 23 finished: session closed, worktree removed, branches removed: feat/23-task-23-with-a-title-longer-than-the' "$WORK/out"

echo "-- a workspace: a parent that holds .claude/workspace.conf shares its tmux with its submodules"
ISSUE27="$PARENT/worktrees/27-task-27/service"
ISSUE28="$PARENT/worktrees/28-task-28/service"
make_claude "$SUBMODULE" main-claude --continue
check "make claude in a submodule whose parent holds no workspace.conf attaches to the submodule's own tmux" prints 'service: main' cat "$WORK/out"
check "a start there opens issue 28" task "$SUBMODULE" start 28
check "in window Issue #28 of its own tmux" has_window service 'Issue #28'
mkdir -p "$PARENT/.claude"
touch "$PARENT/.claude/workspace.conf"
pr_from feat/28-task-28 OPEN true '[]'
check "issue 28, which started before the parent held workspace.conf, opens its PR" pr_created "$ISSUE28" 'https://github.com/acme/service/pull/21'
check "and its window, in the tmux it runs in, shows the PR" has_window service 'Issue #28 PR #21 service'
refuses "a start where the workspace's tmux does not run, though the submodule's own runs" \
  '^no tmux runs for parent: start the main session with make claude' "$SUBMODULE" start 27
tmux_main "$PARENT"
check "a submodule of a workspace starts issue 27" task "$SUBMODULE" start 27
check "in window Issue #27 service of the parent's tmux" has_window parent 'Issue #27 service'
check "behind the main window, still in view" in_view parent
pr_from feat/27-task-27 OPEN true '[]'
check "its gh pr create runs its hook" pr_created "$ISSUE27" 'https://github.com/acme/service/pull/21'
check "which names the window Issue #27 PR #21 service" has_window parent 'Issue #27 PR #21 service'
rm "$TASK_TEST_STATE/pr-feat-28-task-28" "$TASK_TEST_STATE/pr-feat-27-task-27"

echo "-- a workspace: an issue carries its repository's label, and each backlog lists its own"
check "a session in a repository with no workspace creates issue 19" issue_created "$BACKEND" 'https://github.com/acme/tasks/issues/19'
check "which gets no label, and creates none" bash -c "test ! -e '$TASK_TEST_STATE/labels-19' && ! grep -qx backend '$TASK_TEST_STATE/repo-labels'"
check "a session of a workspace's submodule creates issue 15" issue_created "$SUBMODULE" 'https://github.com/acme/tasks/issues/15'
check "which creates the label named after the submodule's folder" grep -qx service "$TASK_TEST_STATE/repo-labels"
check "and gives it to the issue" prints service cat "$TASK_TEST_STATE/labels-15"
check "and tells the session how to take it off an issue that is not for that repository alone" \
  names 'gh issue edit 15 -R acme/tasks --remove-label service' told issue_created "$SUBMODULE" 'https://github.com/acme/tasks/issues/15'
check "an issue it creates in another repository" issue_created "$SUBMODULE" 'https://github.com/acme/service/issues/19'
check "labels no issue of the issues repository" test ! -e "$TASK_TEST_STATE/labels-19"
check "a command that creates issues 31 and 32, whose hook names both" \
  names 'gh issue edit 31 32 -R acme/tasks --remove-label service' told bash_ran "$SUBMODULE" \
  'gh issue create -R acme/tasks --title A --body-file a.md && gh issue create -R acme/tasks --title B --body-file b.md' \
  "$(printf '%s\n' https://github.com/acme/tasks/issues/31 https://github.com/acme/tasks/issues/32)"
check "labels both" bash -c "grep -qx service '$TASK_TEST_STATE/labels-31' && grep -qx service '$TASK_TEST_STATE/labels-32'"
check "an issue whose URL names the issues repository in another case" issue_created "$SUBMODULE" 'https://github.com/Acme/Tasks/issues/33'
check "gets the label too" prints service cat "$TASK_TEST_STATE/labels-33"
check "a command that only prints an issue's URL, alone on its line" bash_ran "$SUBMODULE" \
  'gh issue view 16 -R acme/tasks --json url --jq .url | cat' 'https://github.com/acme/tasks/issues/16'
check "labels no issue" test ! -e "$TASK_TEST_STATE/labels-16"
check "a command that names gh issue create and prints an issue's URL inside a line" bash_ran "$SUBMODULE" \
  "grep -rn 'gh issue create' tests | head -1" "tests/a.sh:9: issue_created \"\$S\" 'https://github.com/acme/tasks/issues/17'"
check "labels no issue either" test ! -e "$TASK_TEST_STATE/labels-17"
check "the parent's session gives issue 19 to the submodule through the submodule's task.sh" \
  bash -c "cd '$PARENT' && bash '$SUBMODULE/.claude/skills/task/scripts/task.sh' label 19"
check "which gives it the submodule's label" prints service cat "$TASK_TEST_STATE/labels-19"
refuses "a repository with no workspace refuses to label an issue" '^only a submodule of a parent' "$BACKEND" label 19
refuses "a label with no issue is refused" '^usage:' "$SUBMODULE" label
check "the submodule's status" run_in "$SUBMODULE" status
check "lists its tasks, and of the backlog only the open issues with its label" \
  prints "$(printf '%s\n' 'In progress:' 'Issue #27 Task 27: session busy, no PR, no transcript' \
    'Issue #28 Task 28: session busy, no PR, no transcript' Ready: '#15 Task 15' '#19 Task 19')" cat "$WORK/out"
# Issue 20 has no repository's label: a problem that spans the workspace's repositories.
echo 2 >"$TASK_TEST_STATE/sub-issues-20"
echo 20 >"$TASK_TEST_STATE/parent-15"
echo 15 >"$TASK_TEST_STATE/parent-19"
run_in "$SUBMODULE" status
check "of that problem's sub-issues it lists its own, and no piece of that sub-issue's stack" prints '#15 Task 15' under Ready
refuses "a start refuses the problem, a parent whose sub-issues hold the work" '^issue 20 is a parent: start its sub-issues$' "$SUBMODULE" start 20
echo service >"$TASK_TEST_STATE/labels-27"
echo 1 >"$TASK_TEST_STATE/sub-issues-27"
check "and starts again a task whose issue has the label and sub-issues, the pieces of its stack" task "$SUBMODULE" start 27
rm "$TASK_TEST_STATE"/{sub-issues-20,parent-15,parent-19,labels-27,sub-issues-27}

echo "-- make claude: the main session in its window of the repository's tmux, whose status lines are the bars"
LOOSE="$PARENT/loose"
WEB="$PARENT/web.app"
git clone -q "$WORK/origin.git" "$LOOSE"
git -C "$PARENT" -c protocol.file.allow=always submodule add -q "$WORK/origin.git" web.app
git init -q "$WORK/plain" && commit "$WORK/plain" # a repository without the task scripts
git -C "$PARENT" -c protocol.file.allow=always submodule add -q "$WORK/plain" docs
git -C "$PARENT" -c user.name=t -c user.email=t@t commit -qm 'web.app and docs'
CALLER_VARIABLE=caller make_claude "$LOOSE" main-claude --continue
check "a clone that sits in the parent's folder unregistered starts a tmux of its own, named after its folder, and attaches to it with window main in view" \
  prints 'loose: main' cat "$WORK/out"
check "the command runs in that window, from the folder make claude runs in, with its shell's environment" main_ran loose main "$LOOSE - caller --continue"
check "the tmux has the options of tmux.conf" prints on tmux -L loose show -sv extended-keys
LOOSE_BAR="$(bar_line "$LOOSE")"
check "and one status line, the repository's bar" shows loose on "$LOOSE_BAR"
tmux -L loose new-window -n other
make_claude "$LOOSE" main-claude --continue
check "make claude where its tmux runs attaches to it as it is" prints 'loose: other' cat "$WORK/out"
check "and opens no window" prints 1 windows_named loose main
TMUX=/tmp/tmux-1000/default,1,0 make_claude "$LOOSE" main-claude --continue
check "and so does make claude inside another tmux" prints 'loose: other' cat "$WORK/out"
PANE=$(tmux -L loose display -p '#{pane_id}')
make_claude_in loose "$PANE" "$LOOSE" pwd -P
check "inside its tmux, make claude runs the command in place" prints "$LOOSE" cat "$WORK/out"
check "in its window, which it names main" prints main tmux -L loose display -p -t "$PANE" '#{window_name}'
CALLER_VARIABLE=caller make_claude "$SUBMODULE" main-claude --continue
check "make claude in a submodule of a workspace, whose tmux runs, attaches to it with window main service in view" \
  prints 'parent: main service' cat "$WORK/out"
check "a window it opens, whose shell enters the submodule, so the command gets the folder's environment, not that of make claude's shell" \
  main_ran parent 'main service' "$SUBMODULE $SUBMODULE - --continue"
SERVICE_BAR="$(bar_line "$SUBMODULE" service)"
WEB_BAR="$(bar_line "$WEB" web.app)"
check "the shared tmux has a status line per submodule with the task scripts, after its folder's name, and none for any other folder" \
  shows parent 2 "$SERVICE_BAR" "$WEB_BAR"
tmux -L parent select-window -t ':=main'
make_claude "$SUBMODULE" main-claude --continue
check "where window main service runs, make claude brings it into view" prints 'parent: main service' cat "$WORK/out"
check "and opens no second" prints 1 windows_named parent 'main service'
make_claude "$WEB" main-claude --continue
check "make claude in a submodule whose folder name holds a dot opens its window main web.app, in view" prints 'parent: main web.app' cat "$WORK/out"
tmux -L parent select-window -t ':=main'
make_claude "$WEB" main-claude --continue
check "and where that window runs, brings it into view" prints 'parent: main web.app' cat "$WORK/out"
check "and opens no second" prints 1 windows_named parent 'main web.app'
PANE=$(tmux -L parent new-window -P -F '#{pane_id}' -n other)
make_claude_in parent "$PANE" "$WEB" pwd -P
check "inside the shared tmux, make claude in another submodule runs the command in place" prints "$WEB" cat "$WORK/out"
check "in its window, which it names main web.app" prints 'main web.app' tmux -L parent display -p -t "$PANE" '#{window_name}'
make_claude "$WEB" main-claude --continue
check "where two windows have that name, make claude brings one into view" prints 'parent: main web.app' cat "$WORK/out"
check "and opens no third" prints 2 windows_named parent 'main web.app'
tmux -L parent kill-server
CALLER_VARIABLE=caller make_claude "$SUBMODULE" main-claude --continue
check "where no shared tmux runs, make claude in a submodule starts it, named after the parent's folder, and attaches to it with window main service in view" \
  prints 'parent: main service' cat "$WORK/out"
check "the command runs in that window with its shell's environment" main_ran parent 'main service' "$SUBMODULE - caller --continue"
check "with a status line per submodule with the task scripts" shows parent 2 "$SERVICE_BAR" "$WEB_BAR"
make_claude "$ISSUE27" main-claude --continue
check "make claude in the submodule's task worktree joins the parent's tmux too" prints 'parent: main service' cat "$WORK/out"

echo "-- a parent rendered from the template: its own tasks, in the tmux it shares, and their pieces"
cp -R "$PARENT_PROJECT/.claude/." "$PARENT/.claude/"
git -C "$PARENT" add .claude && commit "$PARENT"
git clone -q --bare "$PARENT" "$WORK/parent.git"
git -C "$PARENT" remote add origin "$WORK/parent.git"
git -C "$PARENT" fetch -q origin
PARENT_BAR="$(bar_line "$PARENT" parent)"
tmux -L parent kill-server
CALLER_VARIABLE=caller make_claude "$PARENT" main-claude --continue
check "where no shared tmux runs, make claude in the parent starts it, with window main parent in view" prints 'parent: main parent' cat "$WORK/out"
check "the command runs in that window, in the parent's folder" main_ran parent 'main parent' "$PARENT - caller --continue"
check "under a status line for the parent, then one per submodule with the task scripts" shows parent 3 "$PARENT_BAR" "$SERVICE_BAR" "$WEB_BAR"
tmux -L parent kill-server
make_claude "$SUBMODULE" main-claude --continue
check "and the tmux that a submodule starts shows the parent's status line too" shows parent 3 "$PARENT_BAR" "$SERVICE_BAR" "$WEB_BAR"
# Issue 20, which carries no submodule's label, has two pieces in the submodules.
rm "$TASK_TEST_STATE/labels-20"
echo 2 >"$TASK_TEST_STATE/sub-issues-20"
check "the parent starts issue 20, though it has sub-issues" task "$PARENT" start 20
check "in window Issue #20 parent of the shared tmux" has_window parent 'Issue #20 parent'
# Issue 21 is the piece of issue 20 in the submodule.
echo service >"$TASK_TEST_STATE/labels-21"
echo 20 >"$TASK_TEST_STATE/parent-21"
echo "$SUBMODULE $LISTED_PID" >>"$TASK_TEST_STATE/running"
CLAUDE_PID=$LISTED_PID check "the submodule's main session starts issue 21, a piece of issue 20" task "$SUBMODULE" start 21
check "which still names the session of issue 20 its orchestrator" \
  names "Your orchestrator, the session of the task your issue is a piece of, is \`Issue #20 parent: Task 20\`." tail -n 1 "$TASK_TEST_STATE/launches"
rm "$TASK_TEST_STATE"/{labels-21,parent-21}
check "a session of the parent creates issue 16" issue_created "$PARENT" 'https://github.com/acme/tasks/issues/16'
check "which gets no label" test ! -e "$TASK_TEST_STATE/labels-16"
reads_reach() { # reads_reach <count>: within 5 seconds, issue 20 has been read that many times
  for _ in {1..50}; do
    awk -v count="$1" 'END { exit NR < count }' "$TASK_TEST_STATE/reads-20" && return
    sleep
  done
  echo "FAIL issue 20 was not read $1 times"
  return 1
}
ends() { # ends <pid>: that process ends within 5 seconds, and succeeds
  for _ in {1..50}; do
    kill -0 "$1" 2>/dev/null || break
    sleep
  done
  kill "$1" 2>/dev/null && {
    echo "FAIL it still waits"
    return 1
  }
  wait "$1"
}
awaits_a_piece() { # await-pieces.sh 20 waits while no piece closes, though a piece is added, and ends once one closes
  local pid reads
  : >"$TASK_TEST_STATE/reads-20"
  bash "$PARENT/.claude/skills/task/scripts/await-pieces.sh" 20 >"$WORK/out" 2>&1 &
  pid=$!
  reads_reach 2 || return
  echo 3 >"$TASK_TEST_STATE/sub-issues-20"
  reads=$(awk 'END { print NR }' "$TASK_TEST_STATE/reads-20")
  reads_reach $((reads + 2)) || return
  echo 1 >"$TASK_TEST_STATE/closed-sub-issues-20"
  ends "$pid" && prints 'issue 20: 1 of its 3 pieces closed' cat "$WORK/out"
}
check "a parent's task waits for its pieces, a new one among them, and is told when one closes" awaits_a_piece
returns_at_once() { # with every piece closed, await-pieces.sh 20 returns after one read
  : >"$TASK_TEST_STATE/reads-20"
  bash "$PARENT/.claude/skills/task/scripts/await-pieces.sh" 20 >"$WORK/out" 2>&1 &
  ends $! && prints 'issue 20: 3 of its 3 pieces closed' cat "$WORK/out" &&
    prints 1 awk 'END { print NR }' "$TASK_TEST_STATE/reads-20"
}
echo 3 >"$TASK_TEST_STATE/closed-sub-issues-20"
check "and returns at once when every piece has closed" returns_at_once
rm "$TASK_TEST_STATE"/{sub-issues-20,closed-sub-issues-20}

echo "-- usage"
refuses "no command is refused" '^usage:' "$BACKEND"
refuses "a park with no reason is refused" '^usage:' "$BACKEND" park 18
refuses "a plan with no file is refused" '^usage:' "$BACKEND" plan 24
refuses "a main session with no command is refused" '^usage:' "$BACKEND" main-session

report
