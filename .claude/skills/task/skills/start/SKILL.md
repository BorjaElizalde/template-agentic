---
name: start
description: Use to start, open or resume the session of any task or subagent — a new task, or an existing issue with or without a worktree or a session. Finds or creates the issue, creates or reuses its worktree, and opens, resumes or brings forward its session. Also use to park, release or link an issue, and to plan a backlog.
allowed-tools: Bash(bash:*)
---

Every subagent session belongs to one issue in BorjaElizalde/template-agentic and works in its own worktree.
The same steps start a new task and pick up an existing one.

1. Find the issue. Given a number, use it. Otherwise search the open issues with
   `gh issue list -R BorjaElizalde/template-agentic --state open --search "<keywords>"` and reuse one that
   covers the task. Otherwise create one with `gh issue create -R BorjaElizalde/template-agentic`, written as
   "Write an issue" below says. On an existing issue, add what was settled since as a comment,
   written the same way.
2. Pick the branch type. It is the task's mode, for the task's life:
   - **Execution**, the default: `feat`, `fix`, `refactor` or `chore`. Its session works alone.
   - **Design**: `design`, only when the owner asks to work the task out together ("with me",
     "let's design", "let's discuss"), never on your own guess. Its session asks the owner
     what is the owner's to decide: in its window while the owner chats there, else through you.
     Then it builds what they decided itself, as an execution task does: it holds the context of
     the discussion.

   The type names a new branch only: an issue that has a branch keeps it, and its mode. To talk
   an execution task through, the owner uses its PR.
3. Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/task.sh" start <n> <type> --model <model>` at each
   start and resume, with your own model ID, as your system prompt names it, for `<model>`. The
   task's session and its agents then run on your model. Without `--model`, the session takes the
   model of the owner's user settings, which can stop at a limit that yours has not reached. Add
   `--chrome` when the task's work needs a browser; a running session gets it only at its next
   resume. Its session then works in Claude in Chrome only on the sites that a
   `ClaudeInChromeDomain(<host>)` rule allows. On a refusal, tell the owner why, and start nothing
   in its place. A session that was already running gets no prompt: send it what changed with
   SendMessage.
4. Return the issue URL and what the script printed. Then report the status through
   `/task:status`.

## Write an issue

An issue states a problem, and the task that starts from it finds the solution. So the issue holds
no design, no option tried and no advice on how to build it, except what the owner decided. A piece
of a task's stack is no such issue: the task's own session writes it, from its plan.

The owner reads the issue to decide whether the work is worth doing, and the task's session starts
from the same text. Write it for the owner, as the writing rule in `.claude/rules/` says, like the
reference issue there. Say what the thing is, what is wrong with it, whom that costs and how, and
what shows it, such as a number or an error. Then quote the owner's decisions that still hold, if
any, under the heading `## The owner's decisions`.

The session reads the code and the web itself, so leave out what it finds there, such as a list of
`file:line`. It sees nothing of the conversation that started it, so add what else it needs, such as
the result of a trial. When that is long, such as a log, put it in a `<details>` block at the end.
Never point a task at a scratchpad, `/tmp` or `/private/tmp` path, since a restart wipes them.

The title names the problem in at most 40 characters, so that the task's branch, session and status
line show it whole: "A restart wipes a task's input files", not the step "Move task inputs out of
/tmp".

## Issues that must wait

No agent starts an issue that is blocked or parked. GitHub holds both facts:

- **Blocked:** a "blocked by" link to an open issue. The link is the reason, and it clears itself
  when the blocker closes. Add one with
  `gh issue edit <n> -R BorjaElizalde/template-agentic --add-blocked-by <m>`, or with `--blocked-by <m>` on
  `gh issue create`; `--remove-blocked-by <m>` removes one.
- **Parked:** the `backlog` label, with a comment that starts with `Parked:` and gives the reason.
  Only the owner's word parks or releases an issue. Park it with
  `bash "${CLAUDE_PLUGIN_ROOT}/scripts/task.sh" park <n> "<reason>"`, which posts the comment,
  then adds the label, which it creates where it does not exist yet. Release it with
  `gh issue edit <n> -R BorjaElizalde/template-agentic --remove-label backlog`.

Both also put a task in progress on hold. Use a "blocked by" link when the owner decides that a
finished PR must merge after another task. `/task:status` then shows the task as on hold, and its
session leaves the PR as it is. The hold ends with the link's blocker or with the label.

## Plan a backlog

When the owner says "plan X", start a `chore` task for it, whose session works alone. When the
owner says "plan X with me", start a `design` task, whose session works the plan out with them.
Either issue's body asks its session to:

1. study the code and the open issues;
2. create one issue per problem, written as "Write an issue" in `/task:start` says, and none for
   a part of a solution: the task that takes a problem plans its solution, and cuts it into
   several PRs itself when one PR cannot hold it;
3. put them in order, creating each one `--blocked-by` the issues it waits for;
4. park each one with
   `bash .claude/skills/task/scripts/task.sh park <n> "planned in #<this issue>, waits for the owner's review"`;
5. post, as its result, a comment on this issue that lists them in order.

A `chore` session never waits for the owner, who corrects its plan afterwards. Either way, the
owner tells the main session which issues to release.
