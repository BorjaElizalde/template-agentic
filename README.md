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
- Two review agents: `plan-reviewer` checks a task's plan, and `code-reviewer` checks its pull
  request.
- A choice of who merges a task's pull request into `develop`: the owner, or the agent once every
  check has passed, as
  [Let the agent merge its pull requests](#let-the-agent-merge-its-pull-requests) says.
- Hooks that block risky actions, such as an edit in the main checkout instead of a worktree.
- Rules for how Claude writes code and text, in `.claude/rules/`.
- Two CI workflows: `Gate` runs the project's checks on each pull request, and
  `Branch protection` checks that `main` takes pull requests only from `staging`, `staging` only
  from `develop`, and that a pull request into `develop` is up to date.

## Set up the repository on GitHub

Each repository that takes this template needs these settings on GitHub once. Make them after the
first copy is committed on `main`:

- The branches `main`, `staging` and `develop`. `/release` ships `develop` to `main` through
  `staging`, and the `Branch protection` workflow fails any other pull request into `staging` or
  `main`.
- `develop` as the default branch, since GitHub reads a closing keyword only in a pull request into
  the default branch.
- Dependabot alerts, so that GitHub reports each package with a known vulnerability.
- Mend's [Renovate app](https://github.com/apps/renovate), which opens the pull requests that bring
  template releases and dependency updates. It is set up in the browser, so a Claude session asks
  the owner to do it. What to do depends on how the app is installed:
  - On selected repositories: add this one in the app's settings on GitHub. The app skips it until
    then.
  - On all repositories: turn Silent mode off in Mend's portal, <https://developer.mend.io>, once
    for the whole organization. The app starts each new repository in that mode, and Renovate opens
    no PRs in it.

Then switch the main checkout to `develop`: `/task:status` brings the main checkout up to date
with `origin/develop` only there.

```bash
git push origin main main:staging main:develop
gh repo edit --default-branch develop
gh api -X PUT "repos/{owner}/{repo}/vulnerability-alerts"
git switch -c develop origin/develop
```

In a new repository, a Claude session can commit the first copy and run these commands itself. The
push must then be the first push to the remote, so that it creates the three branches in one
command: the hooks block a session's push to `main`, `staging` or `develop` once the remote has a
branch.

Then check that Renovate opens its first PR in the repository. It comes by the first day of the
next month, when the shared preset's schedule runs, or sooner when a template release comes out.
Nothing else tells you that Renovate opens no PRs, since the preset turns the dependency dashboard
off. When no PR comes, read the repository's job log in Mend's portal: `mode=silent` there means
that Silent mode is still on.

## Use it in a project

Start Claude from the project's folder:

```bash
make claude
```

This starts Claude in a tmux named after the project's folder, or attaches to that tmux if it
already runs. From there:

- Ask Claude for what you want. Each task gets an issue, a git worktree, its own session in a
  tmux window, and a pull request into `develop`.
- To let tasks use Claude in Chrome on a site, add `ClaudeInChromeDomain(<host>)`, with the port
  when the site has one, to the `permissions.allow` list of `.claude/settings.project.json`.

## Let the agent merge its pull requests

The Copier answer `agent_merges` says who merges a task's pull request into `develop`: the owner, or
the agent, which is the task's own Claude session.

- `false`, the default: the owner merges it. The reviews of a stack of pull requests also wait for
  the owner's word.
- `true`: the agent merges it. The task does not stop at its draft. Once every check on the pull
  request's head has passed, the `Gate` workflow's check among them, the agent squash-merges it.
  So a pull request can reach `develop` before a person reads it. While the task's issue is blocked
  or parked, the agent waits with the merge.

Copier asks the question on the first copy. To change the answer later, run an update with the
repository's answers file. That is the stack template's file, such as
`.copier-answers.python-service.yaml`, or `.copier-answers.agentic.yaml` in a parent repository.
With `--vcs-ref=:current:`, the update keeps the template release that the repository has, so it
changes only the files that read the answer. Copier refuses an update while the checkout has
uncommitted changes, so commit the first copy before it.

```bash
uvx copier update --defaults --vcs-ref=:current: -a <answers file> --data agent_merges=true
```

Commit the result and merge it into `develop`. Then run `/task:status`, which brings the main
checkout up to date: a task's session reads its instructions from there. Each task that starts
after that follows the new answer.

The agent merges only a pull request whose `Gate` check has passed. A pull request that changes
only files on the `gate_paths_ignore` list gets no `Gate` run, so the owner still merges it. A
stack template can give that answer a default list, as `template-python-service` does. To have the
agent merge every pull request, also answer `gate_paths_ignore` with `{}`. Every pull request then
runs the gate.

```bash
uvx copier update --defaults --vcs-ref=:current: -a <answers file> \
  --data agent_merges=true --data 'gate_paths_ignore={}'
```

In a project first copied from an older release, `.github/workflows/gate.yaml` can list the
patterns in another order than the answers file. There, this update stops on a conflict in that
file. Resolve it by deleting the marked lines, from `<<<<<<< before updating` to
`>>>>>>> after updating`. Later updates do not meet this conflict again.

## Add it to a stack template

A stack template takes this template in four steps:

1. Apply this template to the stack template's own repository:

   ```bash
   uvx copier copy https://github.com/BorjaElizalde/template-agentic.git .
   ```

   Then make its `renovate.json` extend `github>BorjaElizalde/template-agentic//renovate/base`.
   Commit, and set up the repository as
   [Set up the repository on GitHub](#set-up-the-repository-on-github) says.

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

This template calls some files that it does not ship. The stack template supplies them in its
own `template/` folder, and each file that calls one says what it expects:

- the make fragment that includes `.claude/agentic.mk` and defines `make gate`, with the tests in a
  target named `test`, which `/gate` skips;
- the action `.github/actions/gate`, which installs what `make gate` needs and runs it;
- if the stack wants them, the hooks `.claude/hooks/stack/practices.sh`, which checks each edit
  against the stack's coding practices, and `.claude/hooks/stack/format.sh`, which runs after
  each edit. `/gate` also runs the practice checks on all that the branch changes, since the hooks
  never see an edit made through the shell. On a branch that takes a release of the template, it
  leaves out the files that the template owns, because a project cannot fix what a release brings.
  It knows such a file by the words `change the template, not this copy` in its first two lines.
  So put them there in each file that the stack template owns and its checks read, and never in a
  seeded file.

The stack's own rules go in its `template/.claude/rules/`. They cover what this template's rules
and skills leave to the stack.

Claude Code reads only one project settings file, `.claude/settings.json`, so this template
renders it for every stack. To give a stack its own permissions or environment, add them to that
file here, in this repository, with lines that change nothing for the other stacks. For example,
the rule that denies `pip` changes nothing outside Python. A project's own settings go in
`.claude/settings.project.json`. This template creates that file once and never overwrites it,
and both `make claude` and each task's session load it.

To run a check once per release, such as slow end-to-end specs, the stack ships the workflow
`.github/workflows/release-checks.yaml`, which runs on pull requests into `staging`. `/release`
waits for every check on that pull request, and stops when this one fails. Give no job in it a
`needs`: GitHub creates such a job only after the job before it has ended, so `/release` can see no
pending check in between and merge too early.

## Share one tmux between the submodules of a parent repository

A product can be split into several repositories, kept as git submodules of one parent
repository. All of them can then open their tasks in one shared tmux, so that one session sees
every task of the product.

To turn this on, the parent holds a file at `.claude/workspace.conf`. This template's parent mode
creates it, as [Set up a parent repository](#set-up-a-parent-repository) says. Its content does not
matter: a submodule only checks that the file exists.

When the parent holds the file, it and its submodules work in the parent's tmux, which is named
after the parent's folder. There, each repository's main session and each of its tasks have their
own window. Each window's name adds the repository's folder, so that you can tell which repository
a window belongs to. The table shows the names in a made-up product, a parent `product` with a
submodule `backend`, beside those of a repository with no parent, or whose parent has no such
file:

| | The parent, or a submodule of a parent with the file | Any other repository |
| --- | --- | --- |
| The tmux's name | `product`, the parent's folder | the repository's own folder |
| The main session's window | `main product`, `main backend` | `main` |
| A task's window | `Issue #123 backend`, which becomes `Issue #123 PR #45 backend` when its PR opens | `Issue #123`, then `Issue #123 PR #45` |
| The status line | one line for the parent and for each submodule that has the task scripts, such as `backend: <its tasks>` | the repository's tasks |

`make claude` in the parent or a submodule works this way:

- When the parent's tmux does not run, it starts that tmux, with the repository's main session in
  its window.
- When the tmux runs, it opens the repository's main session window, or selects that window if it
  exists, and then attaches to the tmux.
- Inside the tmux, it runs the main session in the current window and renames that window.

In any other repository, `make claude` attaches to the repository's own tmux as it is when that
tmux runs, and opens no window.

tmux shows at most 5 status lines, so `make claude` fails in a parent with more than 4 submodules
that have the task scripts, since the parent has a line too.

Only a submodule that the parent registers, with `git submodule add`, joins the shared tmux. A
repository that is only cloned into the parent's folder keeps its own tmux, because git does not
report a parent for it.

The submodules can also share one issues repository. Each issue then says which repository it is
for, with a label named after that repository's folder, such as `backend`:

- When a session in a submodule creates an issue with `gh issue create`, a hook gives the issue
  the label. The hook creates the label the first time it needs it. It also tells the session how to
  take the label off again, for an issue whose work is not that repository's alone.
- A submodule's `/task:status` lists only the open issues that have its label.
- An issue with no repository label is the parent's. Its task owns the whole solution: it gives
  each submodule's work a sub-issue, as that submodule's task, then has the owner check it.
- A submodule's `/task:start` refuses a parent's issue that has sub-issues, because its sub-issues
  hold the work.

Any other repository labels no issue, and its `/task:status` lists every open issue.

In every repository, `/task:status` leaves out a sub-issue of an issue that it lists: that
sub-issue is a piece of the issue's stack, and the issue's task builds it.

## Set up a parent repository

A parent repository holds a product's repositories as submodules, and its own issues are the
product's board. Parent mode renders a project's task flow, so that the parent's own files change
through tasks, and adds the file that opts the submodules in and the Gate workflow's action. In
the parent, `/task:start`, `/task:status` and `/task:finish` also cover the submodules' tasks. A
first copy into a parent that has its own `.claude/` files meets those of the same names.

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
   with that line. As in a stack template's project, bare `make` then lists the targets. Add a
   `gate` target whose prerequisites are the checks that the parent's documents need, or none:
   `/gate` and the Gate workflow run `make gate`. Commit. Then set up the parent's repository as
   [Set up the repository on GitHub](#set-up-the-repository-on-github) says.
4. In each submodule, apply its stack template, or update it with
   `--data issues_repo=<owner>/<parent>`, so that its issues go to the board.
5. Move each submodule's open issues to the board, each with the submodule's label. Finish the
   submodule's tasks in progress first: a moved issue gets a new number, while a task's branch,
   worktree and window carry the old one. `gh issue transfer` prints the moved issue's URL:

   ```bash
   for n in $(gh issue list -R <owner>/<repo> --state open --limit 1000 --json number -q '.[].number'); do
     url=$(gh issue transfer "$n" <owner>/<parent> -R <owner>/<repo>)
     bash <folder>/.claude/skills/task/scripts/task.sh label "${url##*/}"
   done
   ```

6. Park each issue on the board that is not to be started yet, since the parent's main session
   starts every issue that is neither parked nor blocked. Release one later with
   `gh issue edit <n> -R <owner>/<parent> --remove-label backlog`.

   ```bash
   bash .claude/skills/task/scripts/task.sh park <n> "<reason>"
   ```

7. Run `make claude` in the parent. It starts the parent's main session in the window
   `main <parent folder>` of the parent's tmux, under a status line for the parent and one per
   submodule.

The answers file keeps parent mode, so `uvx copier update -a .copier-answers.agentic.yaml` takes a
new release in the parent. Update the parent each time its submodules take a stack template
release that bundles a newer version of this template, so that both sides stay in step. A parent's
update from a release with `/board` removes it and adds the task flow: resolve each conflict with a
file of the parent's own, then take step 3.

## Work on this template

This repository uses its own template, so its `.claude/` and `.github/workflows/` must match a
render of `template/`. After you change a file under `template/`, run `make render` to update
them. A rule about this repository's own files goes in `.claude/rules/repository/`: `make render`
leaves that folder as it is. Then run `make gate`: it renders the template the way a project gets it, checks the result,
and runs every test suite in `tests/`.
