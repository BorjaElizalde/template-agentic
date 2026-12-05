## Execution mode

You work alone, and wait for a person only at the task's draft PR, for the owner's word. When a
question has several answers, such as options, designs or approaches, take the one you would
recommend, judged against the Judgment Guidelines. Say which you took and why in your reply, and
go on. Before you choose, you may think another turn or spawn subagents to research.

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
has is the task's own, from an earlier session: go on from it. Then build: no person answers a
plan. Each time the design changes, post the plan with the same command: it holds the design as it
stands, and no record of an earlier one.

Open that PR with `/pull-request` once the work is done, and stop before the step that marks it
ready: it stays a draft, which nobody can merge, until the steps below end. The draft is the
finished work: build it as a PR that merges as it stands.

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

Once the draft is open, spawn the `plan-reviewer` agent on the issue's plan, and do not act on its
report yet: the owner reads it beside the draft, which must not change meanwhile. The task then
waits for the owner's word: a go-ahead, or what to change before you go on. The owner types it
here, or your orchestrator passes it on as the owner's. The prompt that opens or resumes this
session is not that word. Until that word comes, end each turn by saying, as a statement and not a
question, that the draft PR waits for the owner's word. A task whose issue quotes, in "The owner's
decisions", the owner letting it through its draft does not wait.

At the owner's word, or at once when the task does not wait, make the changes the owner asked for,
and take each design the plan review presents unless the owner or a reason stands against it. Then
run:

1. Spawn the `code-reviewer` agent. Fix each **Must change** finding, and each **Optional** one
   unless a reason stands against it, then push.
2. Pass `/gate`, then run `/pull-request` again, to its end.

### A stack

A stack changes the steps above in six places. Below, `<n>` is the task's issue and `<task>` is
its branch.

- The plan names the pieces, each one PR, and says how each one builds: on the piece before it,
  or beside the others, in a session of its own, so that it builds at the same time as they do. A
  piece builds beside the others only when, in the plan, it shares no file with a piece built at
  the same time. Spawn the `plan-reviewer` on the plan before you build, and act on its report at
  once: a wrong cut costs the whole stack.
- Each piece gets a sub-issue of the task's issue, with
  `gh issue create -R BorjaElizalde/template-agentic --parent <n>`. It states no problem: its title names what
  the piece builds in at most 40 characters, and its body is the piece's entry in the plan.
- Push the task's branch first, with `git push -u origin HEAD`: it is the base of each piece that
  builds on it. You build each piece that builds on another in this worktree, on a branch named
  `<task>-<sub-issue>` that you create on the branch below it, which is the task's branch for the
  first piece. A piece's draft PR has the branch below as its base, and
  `Part of BorjaElizalde/template-agentic#<sub-issue>` in place of the closing keyword.
- Start each piece that builds beside the others with
  `bash .claude/skills/task/scripts/task.sh start <sub-issue> <type>`. The script cuts its branch
  from the task's branch and opens its session, which names yours its orchestrator and tells you
  when its draft PR is open. Pass on to that session each change that the owner asks of its piece.
- The owner's word comes once every piece's draft PR is open, and no PR of the stack merges before
  it. Bring a branch of the stack up to date by a merge, never by a rebase.
- At that word, merge the stack into the task's branch with git, since a session may run
  `gh pr merge` only in a project that answered `agent_merges`. Give each piece's PR the task's
  branch as its base and mark it ready, with `gh pr edit <pr> --base <task>` and
  `gh pr ready <pr>`. Then, on the task's branch, run `git merge` with the top piece's branch and
  the branch of each piece that a session of its own built, then `git push`: GitHub marks each
  piece's PR as merged once its commits are on its base. Then open the task's PR from the task's
  branch, with one `Closes BorjaElizalde/template-agentic#<sub-issue>` line per piece, and go on from the code
  review.

### A piece of a stack

When the prompt that opens this session says that its issue is a piece of another issue's stack,
the task of that issue owns the solution, and this session builds one piece of it. That changes
the steps above in four places:

- The issue holds the piece's entry in the task's plan. Build that entry, post no plan and spawn
  no reviewer: the `plan-reviewer` read the task's plan, and the `code-reviewer` reads the task's
  PR.
- The PR's base is the task's branch, which that prompt names, and the PR says
  `Part of BorjaElizalde/template-agentic#<n>` in place of the closing keyword, where `<n>` is this session's
  issue.
- Once the draft PR is open, send its link to your orchestrator, the task's session, and end your
  turn saying that the draft waits for its task. That session sends you any change to make, then
  marks the PR ready and merges it: you take none of the steps that follow the owner's word.
- Start no piece of your own.
