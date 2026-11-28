#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Starts the coding-practice guard, guard.py, which states what the stack layer supplies. With no
# registry.py beside it no stack supplies a practice, and nothing runs. guard.py gives every
# answer with exit code 0. Any other code means that it gave no answer, which must never refuse
# the edit: uv exits 2, a hook's code for a refusal, so this script exits 1 then.
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$HERE/registry.py" ] || exit 0
# -S leaves site packages out: uv starts Python from the project's .venv where it finds one.
uv run --no-project --python '>=3.11' python -S "$HERE/guard.py" || exit 1
