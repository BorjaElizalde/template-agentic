---
name: stack
description: Use when a task's plan needs several PRs, because its solution is too large to review as one. Cuts the plan into pieces, each a sub-issue and a PR, builds them one on another in the task's worktree, and merges them into the task's branch, whose PR into `develop` holds the whole solution.
---

A stack delivers one task's solution as several PRs. The task's issue states the problem once,
and the plan cuts the solution into pieces, each one PR that builds on the piece before it. The
pieces merge into the task's branch, and only the task's branch merges into `develop`, in the
final PR, so `develop` never holds part of a solution. You build every piece yourself, in the
task's worktree: the pieces build on each other, so no other session could build one meanwhile.

Below, `<n>` is the task's issue, and `<task>` is the task's branch, which the worktree starts on.

1. Name the pieces in the plan, in the order they build on each other, each with what it builds.
   A piece is one PR that a person can review alone and that passes `/gate`. Use as few pieces as
   that review needs.
2. Once the plan is posted, spawn the `plan-reviewer` agent on it before you build, whatever the
   size of the change: a wrong cut costs the whole stack. Reply to its report as execution mode
   says, take each design it presents unless a reason stands against it, and post the plan again
   when it changed. No person answers the plan.
3. Create one sub-issue per piece, in the plan's order, with
   `gh issue create -R BorjaElizalde/template-agentic --parent <n> --title "<title>" --body-file <file>`. A
   piece is part of a solution, so its issue states no problem: its title names what the piece
   builds, and its body is the piece's entry in the plan. When the plan changes later, bring the
   sub-issues in line with it: `gh issue edit` a piece that changed, and close a piece that the
   plan dropped with `gh issue close <m> -R BorjaElizalde/template-agentic --reason "not planned"`.
4. Push the task's branch with `git push -u origin HEAD`: it is the base of the first piece's PR.
5. Build the pieces in order. For the piece with sub-issue `<m>`:
   - Create its branch on the branch it builds on, which is the task's branch for the first piece
     and the branch of the piece before it for each other one: `git switch -c <task>-<m>`. The
     name starts with the task's branch, so that the task's scripts and the Bash guard read the
     branch as this task's.
   - Build the piece, commit it and pass `/gate`. Then open its PR with `/pull-request`, with the
     branch it builds on as the base and `Part of BorjaElizalde/template-agentic#<m>` in place of the closing
     keyword, and stop before the step that marks it ready.
6. Once the last piece's draft PR is open, the task waits for the owner's word on the stack, as
   execution mode says of a task's draft PR: end each turn by saying that the stack's draft PRs
   wait for the owner's word. No PR of the stack merges before that word.
7. At the owner's word, first make the changes they asked for, each on the branch of its piece:
   `git switch <task>-<m>`, commit and push. Then bring each branch above it up to date, lowest
   first, with `git switch <branch>`, `git merge --no-edit <the branch below>` and `git push`.
   Never rebase a branch of the stack: a rebase needs a force push.
8. Then merge each piece that is still open into the task's branch, lowest first, since the
   owner can merge pieces themselves: `gh pr edit <pr> --base <task>`, `gh pr ready <pr>`, then
   `gh pr merge <pr> --merge`. GitHub moves a PR to the task's branch by itself only where the
   repository deletes a merged branch. Merge with a merge commit: the branch above holds the
   piece's commits, and after a squash it conflicts with its base wherever it changed a line that
   the piece added.
9. Return to the task's branch with `git switch <task>` and `git pull`: it holds the whole
   solution. Pass `/gate` and open the final PR with `/pull-request`, into `develop`, stopping
   before the step that marks it ready. Add to its body one `Closes BorjaElizalde/template-agentic#<m>` line
   per piece, so that GitHub closes the sub-issues with the task's issue when the PR merges. Then
   go on as execution mode says from its code review on: the owner's word on the stack is the
   task's only wait.
