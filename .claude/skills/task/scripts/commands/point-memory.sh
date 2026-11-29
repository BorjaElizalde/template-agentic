#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# task.sh point-memory: points the auto memory of this checkout's session at its committed store.

point_memory "$CHECKOUT"
echo "✓ auto memory points at $CHECKOUT/.claude/memory"
