---
paths: ["template/.claude/agents/**", ".claude/agents/**"]
---
# Agent definitions

A session does not always load an agent's definition from disk when it spawns the agent. In a real
run, a reviewer spawned 2.6 minutes after an edit of `code-reviewer.md`, in the same turn, had the
text from before the edit. A probe spawned six minutes after the edit, in a later turn, had the new
text. So before you spawn an agent on a change to its own definition, spawn a probe of the same
type. Tell it to use no tool and to quote a changed line of its instructions. Spawn the real agent
once the probe quotes the new line.
