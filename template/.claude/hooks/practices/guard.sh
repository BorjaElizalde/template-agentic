#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Starts the coding-practice guard, guard.py, which states what the stack layer supplies. With no
# registry.py beside it no stack supplies a practice, and nothing runs. guard.py gives every
# answer with exit code 0, so any other code means that it gave no answer.
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$HERE/registry.py" ] || exit 0
# No answer must never refuse the edit, and uv exits 2, a hook's code for a refusal.
uv run --no-project --python '>=3.11' "$HERE/guard.py" || exit 1
