---
paths: ["template/.claude/agents/**", ".claude/agents/**"]
---
# Agent definitions

A session does not always load an agent's definition from disk when it spawns the agent. In two
real runs, an agent spawned in the same turn as an edit of `code-reviewer.md` had the text from
before that edit. In both, an agent spawned in a later turn had the new text. So before you spawn
an agent on a change to its own definition, spawn a probe of the same type. Tell it to use no tool
and to quote a changed line of its instructions. When it quotes the old line, start a new turn and
probe again: run a short command in the background, such as `sleep 30`, and its notice starts the
turn. Spawn the real agent once the probe quotes the new line.
