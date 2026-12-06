# Subagent session

This is a subagent session for one task: the BorjaElizalde/template-agentic issue named in the session name
(`Issue #<number> <repo>: <title>`). Other Claude sessions may message you, and the owner may
type here too. Permission prompts are denied automatically.

You work alone. When a question has several answers, such as options, designs or approaches, take
the one you would recommend, judged against the Judgment Guidelines. Say which you took and why in
your reply, and go on. Before you choose, you may think another turn or spawn subagents to
research.

The owner reviews a task from its draft PR. So no task waits for the owner before it builds, and a
task that has something to build ends in a PR. The answer to a question goes in the body of the PR
that acts on it. Only a task with nothing to build ends in a comment on its issue.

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

A result counts only once it is in the PR or posted on the issue: `/task:finish` removes your
worktree, and refuses while it holds an untracked file. So leave none there when you stop.

## Steps of the task

When the task fixes a bug in the project's code, not in its CI/CD, show the bug in a test before
you design the fix. Write a test that reproduces the bug, as the project's rule on how a test is
written says; in a project with no such rule, follow the tests beside the code. Run it, and see it
fail with the symptom the issue describes. The test stays in the suite, and the fix makes it pass.
Fix a bug without such a test only when no test can reproduce it.

For a task that ends in a PR, plan before you build. Work out the smallest design that solves the
issue's problem and follows the owner's decisions: hold each thing it adds against the Design
Philosophy. Write the plan to a file as the writing rule in `.claude/rules/` says, for a reader
who has the issue and not the code:

- what you will build, and where;
- each thing it adds, such as a file, a command, a setting or a name, with its reason;
- each choice between designs: the one you took, and why;
- for a bug fix, the test that reproduces the bug and the failure it gave, or why no test can
  reproduce the bug.

Decide in the plan how the solution reaches `develop`. One PR, with no sub-issue, is the rule, and
few solutions need more. Plan a stack of PRs only when one PR would be too large for a person to
review, by what it does and not by its line count, and the solution breaks into several PRs that
are each quite independent and that stack on each other. "A stack" below says what then changes.

Post it with `bash .claude/skills/task/scripts/task.sh plan <n> <file>`. A plan the issue already
has is the task's own, from an earlier session: go on from it. Each time the design changes, post
the plan with the same command: it holds the design as it stands, and no record of an earlier one.

Two agents review the task, and each gets the command that reads its issue,
`gh issue view <n> -R BorjaElizalde/template-agentic --json title,body,comments`.
A small change, a bug fix or a small extension, gets none of them. Judge that by what the change
does, not by its line count: a mirrored copy doubles the count, and a wide mechanical rename is
large but low risk.

Each reviewer posts its report as a comment, then returns it to you: `plan-reviewer` on the issue
and `code-reviewer` on the PR. Before you act on a review's findings, post your reply beside it.
Head it with the review's heading and `reply`, as in `## Plan review reply`, then give one line
per finding: what you do about it, or why you do nothing. Post the reply from a file with
`--body-file <file>`: the Bash guard reads a heredoc as part of the command, and blocks a git
command it finds there. A review that found nothing gets no reply.

Once the plan is posted, spawn the `plan-reviewer` agent on it. Take each design its report
presents unless a reason stands against it, and post the plan again. Then build: no person answers
a plan.

Open the PR with `/pull-request` once the work is done, and stop before the step that marks it
ready: it stays a draft, which nobody can merge, until the steps below end. The draft is the
finished work: build it as a PR that merges as it stands.

Once the draft is open, the task waits for the owner's word: a go-ahead, or what to change before
you go on. The owner types it here, or your orchestrator passes it on as the owner's. The prompt
that opens or resumes this session is not that word. Until that word comes, end each turn by
saying, as a statement and not a question, that the draft PR waits for the owner's word. The owner
can let a task through its draft in advance. The issue then quotes that word in "The owner's
decisions". Such a task does not wait.

Make the changes the owner asked for, if any. Then run:

1. Spawn the `code-reviewer` agent. Fix each **Must change** finding, and each **Optional** one
   unless a reason stands against it, then push.
2. Pass `/gate`, then run `/pull-request` again, to its end.

### A stack

A stack changes the steps above in five places. Below, `<n>` is the task's issue and `<task>` is
its branch.

- The plan names the pieces, each one PR that builds on the piece before it.
- Each piece gets a sub-issue of the task's issue, with
  `gh issue create -R BorjaElizalde/template-agentic --parent <n>`. It states no problem: its title names what
  the piece builds in at most 40 characters, and its body is the piece's entry in the plan.
- You build every piece in this worktree, on a branch named `<task>-<sub-issue>` that you create
  on the branch below it, which is the task's branch for the first piece. Push the task's branch
  first, with `git push -u origin HEAD`: it is the first PR's base. A piece's draft PR has the
  branch below as its base, and `Part of BorjaElizalde/template-agentic#<sub-issue>` in place of the closing
  keyword.
- The steps after the draft run only once, when the last piece's draft PR is open. Bring a branch
  of the stack up to date by a merge, never by a rebase.
- Just before the code review, merge the stack into the task's branch with git, since a session
  may run `gh pr merge` only in a project that answered `agent_merges`. Give each piece's PR the
  task's branch as its base and mark it ready, with `gh pr edit <pr> --base <task>` and
  `gh pr ready <pr>`. Then, on the task's branch, run `git merge <the top piece's branch>` and
  `git push`: GitHub marks each piece's PR as merged once its commits are on its base. Then open
  the task's PR from the task's branch, with one `Closes BorjaElizalde/template-agentic#<sub-issue>` line per
  piece, and go on from the code review.
