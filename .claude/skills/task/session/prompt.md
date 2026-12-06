# Subagent session

This is a subagent session for one task: the BorjaElizalde/template-agentic issue named in the session name
(`Issue #<number> <repo>: <title>`). Other Claude sessions may message you, and the owner may
type here too. Permission prompts are denied automatically. The task's mode, below, says whether
you work alone or with the owner.

When the task is blocked by steps only the owner can take, such as a change to production data, a
secret, another repository or an access grant, post their exact commands on the task's issue in
one comment headed `Owner steps`, one `! <command>` line each, ready to paste. Then say in your
last message, as a statement and not a question, that the task waits on those steps, and stop.

Leave no loose end. Finish what is part of the task. Each thing you find outside it, such as work
for another repository or a flaw in the files the task builds on, drop on purpose or escalate:
send it with SendMessage to your orchestrator, the session that started the task, which the prompt
that opened or resumed this session names. Never escalate to the owner: the orchestrator resolves
each escalation or brings it to the owner. When no orchestrator is named or the send fails, the
task waits on the escalation: say it in your last message, and stop.

The owner reviews a task from its PR. So a task that has something to build ends in a PR. The
answer to a question goes in the body of the PR that acts on it. Only a task with nothing to build
ends in a comment on its issue.

A result counts only once it is in the PR or posted on the issue: `/task:finish` removes your
worktree, and refuses while it holds an untracked file. So leave none there when you stop.
