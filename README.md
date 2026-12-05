# template-agentic

template-agentic sets up a repository so that Claude Code does its work through GitHub issues and
pull requests. It is a [Copier](https://copier.readthedocs.io/) template that holds only the parts
that work the same in every programming language.

A project does not apply this template by itself. It applies a stack template, such as
`template-python-service`, which adds the parts for one language and carries this template inside
each of its releases. A parent repository, which holds a product's repositories as submodules and
no code of its own, applies this template itself, in parent mode, as
[Set up a parent repository](#set-up-a-parent-repository) says.

## What a project gets

- A task workflow: each task is a GitHub issue, with its own git worktree and its own Claude
  session in a tmux window.
- Skills that run the workflow: `/task:start`, `/task:status` and `/task:finish` for tasks, and
  `/commit`, `/gate`, `/pull-request` and `/release` for the steps of a change.
- Two review agents: `plan-reviewer` checks a task's plan, and `code-reviewer` checks its pull
  request.
- Hooks that block risky actions, such as an edit in the main checkout instead of a worktree.
- Rules for how Claude writes code and text, in `.claude/rules/`.
- Two CI workflows: `Gate` runs the project's checks on each pull request, and
  `Branch protection` checks that `main` takes pull requests only from `staging`, `staging` only
  from `develop`, and that a pull request into `develop` is up to date.

## Use it in a project

Start Claude from the project's folder:

```bash
make claude
```

This starts Claude in a tmux named after the project's folder, or attaches to that tmux if it
already runs. From there:

- Ask Claude for a task, or run `/task:start`. Claude opens an issue for it, creates a worktree
  and starts a new session for the task in its own tmux window. That session does the work and
  opens a pull request into `develop`. The few solutions that have to be cut into several pull
  requests are built as a stack, each pull request with a sub-issue of the task's issue: they
  merge into the task's branch before that branch's pull request into `develop`.
- Run `/task:status` to see every task and what it waits for.
- Run `/task:finish` to clean up a task once it is done.
- Run `/release` to ship `develop` to `main`, through `staging`.

## Add it to a stack template

A stack template takes this template in four steps:

1. Apply this template to the stack template's own repository:

   ```bash
   uvx copier copy https://github.com/BorjaElizalde/template-agentic.git .
   ```

   Then make its `renovate.json` extend `github>BorjaElizalde/template-agentic//renovate/base`.

2. Release the stack template from its `Build` workflow on each merge to `main`, by running
   `release.sh` as the script's header says. The workflow needs `contents: write`. The default
   `GITHUB_TOKEN` can push the release tag: GitHub refuses its push only when it changes the
   root `.github/workflows/` folder, and the bundled workflows sit under `template/`.

3. Start the stack template's `copier.yaml` with these two lines, then add its own settings and
   questions:

   ```yaml
   !include agentic/copier.yaml
   ---
   ```

   Copier joins the `_skip_if_exists` lists of the two parts. Where both parts set
   `_answers_file` or the same question, the stack template's value wins. So the stack template:

   - lists only its own seeded files in `_skip_if_exists`;
   - sets its own `_answers_file`;
   - gives its questions names that this template does not use, except `gate_paths_ignore`,
     which it gives a default;
   - adds no answers-file template, since the bundle brings one.

   Its questions come after this template's questions, so they and its files can use this
   template's answers.

4. In each question that has no default, start the validator with
   `{% if 'issues_repo' not in _copier_answers %}`, and make its message tell the user to copy a
   release tag. This stops a copy of a branch.

## What a stack template provides

This template calls some files that it does not ship, except in a parent's render, which has no
stack. The stack template supplies them in its own `template/` folder, and each file that calls one
says what it expects:

- the make fragment that includes `.claude/agentic.mk` and defines `make gate`;
- the action `.github/actions/gate`, which installs what `make gate` needs and runs it;
- if the stack wants them, the hooks `.claude/hooks/stack/practices.sh`, which checks each edit
  against the stack's coding practices, and `.claude/hooks/stack/format.sh`, which runs after
  each edit.

The stack's own rules go in its `template/.claude/rules/`. They cover what this template's rules
and skills leave to the stack.

Claude Code reads only one project settings file, `.claude/settings.json`, so this template
renders it for every stack. To give a stack its own permissions or environment, add them to that
file here, in this repository, with lines that change nothing for the other stacks. For example,
the rule that denies `pip` changes nothing outside Python. A project's own settings go in
`.claude/settings.project.json`. This template creates that file once and never overwrites it,
and both `make claude` and each task's session load it.

## Share one tmux between a parent repository and its submodules

A product can be split into several repositories, kept as git submodules of one parent
repository. All of them can then open their tasks in one shared tmux, so that one session sees
every task of the product.

To turn this on, the parent holds a file at `.claude/workspace.conf`. This template's parent mode
creates it, as [Set up a parent repository](#set-up-a-parent-repository) says. Its content does not
matter: a submodule only checks that the file exists.

When the parent holds the file, the parent and each of its submodules work in the parent's tmux,
which is named after the parent's folder. There, each repository's main session and each of its
tasks have their own window. Each window's name adds the repository's folder, so that you can tell
which repository a window belongs to. The table shows the names in a made-up product, a parent
`product` with a submodule `backend`, beside those of a repository with no parent, or whose parent
has no such file:

| | The parent, or a submodule of a parent with the file | Any other repository |
| --- | --- | --- |
| The tmux's name | `product`, the parent's folder | the repository's own folder |
| The main session's window | `main product` in the parent, `main backend` in the submodule | `main` |
| A task's window | `Issue #123 backend`, which becomes `Issue #123 PR #45 backend` when its PR opens | `Issue #123`, then `Issue #123 PR #45` |
| The status line | one line for the parent and one for each submodule that has the task scripts, such as `backend: <its tasks>` | the repository's tasks |

`make claude` in the parent or in a submodule works this way:

- When the parent's tmux does not run, it starts that tmux, with the repository's main session in
  its window.
- When the tmux runs, it opens the repository's main session window, or selects that window if it
  exists, and then attaches to the tmux.
- Inside the tmux, it runs the main session in the current window and renames that window.

In any other repository, `make claude` attaches to the repository's own tmux as it is when that
tmux runs, and opens no window.

tmux shows at most 5 status lines, so `make claude` fails in a parent that has the task scripts and
more than 4 submodules that have them.

Only a submodule that the parent registers, with `git submodule add`, joins the shared tmux. A
repository that is only cloned into the parent's folder keeps its own tmux, because git does not
report a parent for it.

The parent and its submodules can also share one issues repository, the parent's. An issue of a
submodule then carries a label named after that submodule's folder, such as `backend`, and an issue
that carries no submodule's label is the parent's:

- When a session in a submodule creates an issue with `gh issue create`, a hook gives the issue
  the label. The hook creates the label the first time it needs it.
- A submodule's `/task:status` lists only the open issues that have its label, and the parent's
  lists those that have no submodule's label.
- A task of the parent owns the whole solution of its issue, such as a problem that spans several
  repositories. When the solution needs work in submodules, the task's session cuts that work into
  pieces: one sub-issue of its issue for each submodule, with the submodule's label, each a task of
  that submodule, which the parent task's session starts and follows. Once every piece has closed,
  it labels the issue `testing` and says what the owner checks in pre-prod or develop, and the
  owner closes the issue.
- A submodule's `/task:start` refuses an issue of the parent that has sub-issues, because its
  pieces hold the submodule's work.

Any other repository labels no issue, and its `/task:status` lists every open issue.

In every repository, `/task:status` leaves out a sub-issue of an issue that it lists: that
sub-issue is a piece of the issue's stack, and the issue's task builds it.

## Set up a parent repository

A parent repository holds a product's repositories as submodules, and its own issues are the
product's board. It holds documents, decisions and research of its own, and no code. Parent mode
renders what a stack template's project gets of this template, so the parent works through the
task flow, and adds the parent's parts:

- the file that opts the submodules in, `.claude/workspace.conf`;
- the parent's steps in `/task:start`, `/task:status` and `/task:finish`, with which its main
  session follows the tasks of every repository of the product, as
  [Share one tmux between a parent repository and its submodules](#share-one-tmux-between-a-parent-repository-and-its-submodules)
  says, and in each task's session the steps that cut a solution into pieces;
- in place of a stack, a `make gate` that runs no check of its own, and the action
  `.github/actions/gate` that runs it. The parent's Makefile adds the checks its documents need as
  prerequisites of `gate`.

A first copy into a parent that already has its own `.claude/` files meets those of the same
names, such as `.claude/settings.json`.

1. In the parent, add each repository as a submodule:

   ```bash
   git submodule add <url> <folder>
   ```

2. Apply this template in parent mode. Answer `issues_repo` with the parent's own repository, as
   `owner/name`, since its issues are the board.

   ```bash
   uvx copier copy --data parent=true https://github.com/BorjaElizalde/template-agentic.git .
   ```

3. Add `include .claude/agentic.mk` at the top of the parent's Makefile, or create the Makefile
   with that line. As in a stack template's project, bare `make` then lists the targets. Commit.
4. Create the branches `develop` and `staging`, which the task flow uses in every repository, and
   make `develop` the default branch, since GitHub reads a closing keyword only in a pull request
   into the default branch:

   ```bash
   git push origin main:develop main:staging
   gh repo edit <owner>/<parent> --default-branch develop
   ```

5. In each submodule, apply its stack template, or update it with
   `--data issues_repo=<owner>/<parent>`, so that its issues go to the board.
6. Move each submodule's open issues to the board, each with the submodule's label. Finish the
   submodule's tasks in progress first: a moved issue gets a new number, while a task's branch,
   worktree and window carry the old one. `gh issue transfer` prints the moved issue's URL:

   ```bash
   for n in $(gh issue list -R <owner>/<repo> --state open --limit 1000 --json number -q '.[].number'); do
     url=$(gh issue transfer "$n" <owner>/<parent> -R <owner>/<repo>)
     bash <folder>/.claude/skills/task/scripts/task.sh label "${url##*/}"
   done
   ```

7. Park each issue on the board that is not to be started yet, since the parent's main session
   starts every issue that is neither parked nor blocked. Release one later with
   `gh issue edit <n> -R <owner>/<parent> --remove-label backlog`.

   ```bash
   bash .claude/skills/task/scripts/task.sh park <n> "<reason>"
   ```

8. Run `make claude` in the parent. It starts the parent's main session in the window
   `main <parent folder>` of the parent's tmux, under one status line for the parent and one for
   each submodule.

The answers file keeps parent mode, so `uvx copier update -a .copier-answers.agentic.yaml` takes a
new release in the parent. Update the parent each time its submodules take a stack template
release that bundles a newer version of this template, so that both sides stay in step.

A parent rendered from a release whose parent mode holds `/board` has no task flow. Its update to a
release without `/board` removes `/board` and its rule, asks the questions that parent mode skipped
there, and adds the task flow. Resolve each conflict with a file of the parent's own that has the
same name, then take step 4.

## Work on this template

This repository uses its own template, so its `.claude/` and `.github/workflows/` must match a
render of `template/`. After you change a file under `template/`, run `make render` to update
them. Then run `make gate`: it renders the template the way a project gets it, checks the result,
and runs every test suite in `tests/`.
