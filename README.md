# template-agentic

A [Copier](https://copier.readthedocs.io/) template for the language-neutral half of an agentic
coding setup: the Claude Code hooks, rules, skills and agents, the issue → worktree → session
task workflow, and the CI workflows. A stack template, such as `template-python-service`, carries
it inside each of its releases and fills its plug-in points for one stack, so a project applies
the stack template only.

## Bundle into a stack template

A stack template takes this template in four steps:

1. Apply this template to the stack template's own repository, and make its `renovate.json`
   extend `renovate/base`:

   ```bash
   uvx copier copy https://github.com/BorjaElizalde/template-agentic.git .
   ```

2. Release from the `Build` workflow on each merge to `main`, with `contents: write`, by running
   `release.sh` as its header says. `GITHUB_TOKEN` may push the tag: GitHub refuses a workflow
   file at the root `.github/workflows/` only.
3. Open the stack template's `copier.yaml` with `!include agentic/copier.yaml` and `---`, then
   give its own settings and questions. Copier joins the two documents' `_skip_if_exists` lists,
   and where both name `_answers_file` or a question, the stack template's wins. So list only its
   own seeded files, name its own `_answers_file`, and give its questions names that this
   template does not use, except `gate_paths_ignore`, which it gives a default. They come after
   this template's questions, so they and its files may read this template's answers. Add no
   answers-file template: the bundle brings one.
4. Start the validator of a question that has no default with
   `{% if 'issues_repo' not in _copier_answers %}`, whose message says to copy a release tag. It
   stops a copy of a branch.

## What a stack template supplies

A stack template's `template/` supplies each file that this template's files call but do not
ship, such as the make fragment that defines `gate`. The file it plugs into states its contract.
The stack's own rules go in its `template/.claude/rules/`, and hold what this template's rules
and skills leave to a stack.

Claude Code reads one project settings file, `.claude/settings.json`, so this template renders it
for every stack. A new stack adds its permissions and environment to it in this repository, each
line one that changes nothing in the other stacks, as the `pip` deny changes nothing outside
Python. A project's own settings go in `.claude/settings.project.json`, which this template seeds
once and its launchers load.

## A product of several repositories

The repositories of one product, kept as git submodules of one parent repository, can open all
their task windows in one tmux. The parent opts its submodules in with a file at
`.claude/workspace.conf`, which the parent's own setup writes; this template only checks that the
file exists. A submodule whose parent holds the file opens its task windows in the parent's tmux,
named after the parent's folder. `make claude` in the submodule runs its main session in that
tmux's window `main backend`: it starts the tmux, or opens or selects that window in the tmux that
runs, and attaches; inside that tmux, it runs the session in place. Each task window's name holds
the repository's folder name after the issue, as `#123 backend`, and `#123 backend PR #45` once
the PR opens (a made-up example). The status line shows one line for each submodule that holds the
task scripts, with its bar after its folder's name, whichever repository's `make claude` ran last.
A repository with no parent, or whose parent holds no such file, keeps its own tmux, named after
its folder, with its main session in the window `main`, task windows named `#123` and
`#123 PR #45`, and its bar alone on the status line. Only a submodule that the parent registers
joins: git names no parent to a clone that sits in the parent's folder unregistered.

The same submodules can share one issues repository, since each issue names the repository it is
for. In a submodule whose parent holds the file, a hook on `gh issue create` gives each issue that
a session creates a label named after the repository's folder, as `backend`, and creates the label
on its first use. `/task:status` then lists only the open issues with that label. A problem that
spans the repositories is a parent issue, which the parent's own setup creates with one sub-issue
per repository, each with that repository's label. The parent issue carries no repository label,
so no repository lists it, and `/task:start` refuses an issue that has sub-issues, in any
repository, since its sub-issues hold the work. A repository with no parent, or whose parent holds
no such file, labels no issue and lists every open one.
