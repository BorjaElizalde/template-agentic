#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh bar: the bar of the repository's tmux: each mark with its tasks, then how many tasks need
# the owner. tmux shows only what the command prints, so a read that fails says so there.

if ! tasks=$(open_tasks); then
	echo "The bar could not read the tasks."
	exit 0
fi
printf '%s' "$tasks" | jq -Rrs -L "$HERE" 'include "task"; bar'
