#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# The functions that more than one command of task.sh runs, and the constants they read.

die() {
	echo "$*" >&2
	exit 1
}

issue_view() {
	gh issue view "$1" -R "$ISSUES_REPO" --json state,title -q '.state + " " + .title'
}

PLAN_HEADING='## Plan'

# The URLs of the plan comments of the issue whose JSON is on stdin, oldest first.
plan_urls() {
	jq -r --arg heading "$PLAN_HEADING" '.comments[] | select(.body | startswith($heading + "\n")) | .url'
}

short_title() {
	awk 'length > 40 { $0 = substr($0, 1, 41); sub(/ [^ ]*$/, "") } 1' <<<"$1"
}

issue_worktree() {
	git worktree list --porcelain | awk -v issue="$1" '
		/^worktree / { worktree = substr($0, 10) }
		!found && $0 ~ "^branch refs/heads/[^/]+/" issue "-" { print worktree; found = 1 }
		END { exit !found }'
}

# Nothing else stores the mode, so a task keeps the mode of its branch's type for life.
task_mode() {
	case $1 in
	design/*) echo design ;;
	*) echo execution ;;
	esac
}

# The folder Claude Code writes the transcripts of the sessions in folder $1 to.
transcript_dir() {
	printf '%s/projects/%s' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" "$(printf '%s' "$1" | tr -c 'a-zA-Z0-9' '-')"
}

# `claude agents --json` is the supported way to read session state from outside Claude Code.
list_sessions() {
	SESSIONS=$(claude agents --json)
}

# The interactive session running in folder $1, found in the sessions list_sessions read last.
running_session() {
	jq -ce --arg cwd "$1" 'first(.[] | select(.kind == "interactive" and .cwd == $cwd))' <<<"$SESSIONS"
}

session_line() {
	running_session "$1" | jq -r '"session " + .status' || echo "no session"
}

# autoMemoryDirectory takes only an absolute or ~/ path, so the main checkout's gitignored local
# settings point its own session at its committed store.
point_memory() {
	local checkout=$1 settings=$1/.claude/settings.local.json
	[ -f "$settings" ] || printf '{}\n' >"$settings"
	jq --arg dir "$checkout/.claude/memory" '.autoMemoryDirectory = $dir' "$settings" >"$settings.tmp"
	mv "$settings.tmp" "$settings"
}

task_issues() {
	git worktree list --porcelain | sed -En 's|^branch refs/heads/[^/]+/([0-9]+)-.*|\1|p'
}

pr_line() {
	gh pr list --head "$1" --state all --json number,state,isDraft,statusCheckRollup | jq -r -L "$HERE" 'include "task"; pr_line'
}

# The time a session in folder $1 last wrote, in seconds since the epoch.
last_write() {
	local transcript newest=
	# Any file is newer than no file. In a folder with no transcript, the pattern stays as it is and
	# names no file.
	for transcript in "$(transcript_dir "$1")"/*.jsonl; do
		if [ "$transcript" -nt "$newest" ]; then newest=$transcript; fi
	done
	[ -z "$newest" ] || date -r "$newest" +%s
}

transcript_age() {
	local written
	written=$(last_write "$1")
	[ -z "$written" ] || echo $(($(date +%s) - written))
}

# A session idle or gone for less than this many minutes since it last wrote is left alone.
QUIET_MINUTES=10

# needs_attention <session_line> <transcript_age> <PR line>. A session that ends its turn on a
# background command reads busy, and the command wakes it when it ends. So a busy session is left
# alone, unless its PR is ready and its checks passed or ran no gate: its command then waits for
# the owner's merge, and the session counts as idle.
needs_attention() {
	case $1,$3 in
	"session waiting,"*) return 0 ;;
	"session busy,"*" open, checks passed" | "session busy,"*" open, gate not run") ;;
	"session busy,"*) return 1 ;;
	esac
	[ -z "$2" ] || [ "$2" -ge $((QUIET_MINUTES * 60)) ]
}

# The marks the main session gave, one line each: "<issue> <mark> <state>". It gives 🟢 and 💬 from
# its reading of the issues and the sessions' last messages; a task's state gives 🛑 and ⏳.
MARKS_FILE=$COMMON_DIR/task-marks

# task_state <worktree> <PR line>: what a mark the main session gives holds for.
task_state() {
	echo "$(session_line "$1"), $2, $(last_write "$1")"
}

# task_mark <issue> <worktree> <PR line>: the mark the main session gave, while the task's state is
# the one it was given in; else 🛑 while the task needs attention, else ⏳.
task_mark() {
	local state mark
	state=$(task_state "$2" "$3")
	for mark in 🟢 💬; do
		if grep -qsxF "$1 $mark $state" "$MARKS_FILE"; then
			echo "$mark"
			return
		fi
	done
	if needs_attention "$(session_line "$2")" "$(transcript_age "$2")" "$3"; then echo 🛑; else echo ⏳; fi
}

# steps_done <branch> <PR line> <issue JSON>: how many of the steps plan, build, review and merge
# the task has done. A design task has no steps, so its mark sits in the first column.
steps_done() {
	case $1,$2 in
	design/*) echo 0 ;;
	*,"no PR") if [ -n "$(plan_urls <<<"$3")" ]; then echo 1; else echo 0; fi ;;
	*" draft,"*) echo 2 ;;
	*) echo 3 ;;
	esac
}

# One line per task whose issue is open: "<issue> <mark> <steps done> <title>". A merged PR closes
# its issue, and its task then waits only for the cleanup. bash runs a command substitution without
# errexit, and ignores errexit in a function whose caller tests it, so each read of gh or claude
# returns its own failure: else a read that fails would leave tasks out.
open_tasks() {
	local issue view worktree branch pr
	list_sessions || return
	for issue in $(task_issues); do
		view=$(gh issue view "$issue" -R "$ISSUES_REPO" --json state,title,comments) || return
		[ "$(jq -r .state <<<"$view")" = OPEN ] || continue
		worktree=$(issue_worktree "$issue")
		branch=$(git -C "$worktree" branch --show-current)
		pr=$(pr_line "$branch") || return
		echo "$issue $(task_mark "$issue" "$worktree" "$pr") $(steps_done "$branch" "$pr" "$view") $(short_title "$(jq -r .title <<<"$view")")"
	done
}
