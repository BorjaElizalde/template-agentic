#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh reply: the lines the status reply takes from the marks: how many tasks need the owner; the
# table, a row per task in the bar's order, with a ✓ under each step done and the mark under the
# step the task is at; and the legend.

tasks=$(open_tasks)
printf '%s' "$tasks" | jq -Rrs -L "$HERE" 'include "task"; reply'
