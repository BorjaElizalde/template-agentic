---
paths: ["**/.claude/agents/plan-reviewer.md", "**/.claude/rules/agentic.{md,md.jinja}", "tests/plan-review/**"]
---
# Past plans that test the plan review

Past plans show whether a new review text reaches what the owner concluded, or loses what an older
text reached. The review text is `plan-reviewer.md` and the Design Philosophy in `agentic.md`. When
you change what either one makes a review conclude, run the review on the past plans before your PR
is ready. The PR's body says how many cases the new text reached, and how many the old one did.

## Cases

A repository keeps its cases in `tests/plan-review/`. `<n>.json` is issue `<n>` with its first plan,
word for word, as they stood when that plan was posted. `README.md` gives the time of the plan, the
commit that it started from, the owner's words and what happened.

- **Private projects:** this repository is public. A case from a private project stays in that
  project's repository, with its results, and nothing here names the project or quotes the case. Ask
  your orchestrator where those cases are.
- **A new case:** add one when the owner has a design redone that the plan review had passed. Keep
  some plans too whose design the owner kept: without them, a text that cuts every plan does best.
  Copy the texts with a command, in the version of that moment, because a later edit can show the
  outcome. Quote what the owner typed, with its UTC time, and never write a reason for them. The
  transcripts have their words in messages and in `queued_command` attachments, both with
  `origin.kind` `human`.

## Runs

A run is a subagent in your session. The owner wants the runs on the fixed-price subscription, so
use no API key and no GitHub Actions. Use no `claude -p`, which `settings.json` denies, and no
`claude plugin eval`, which starts the same kind of session.

Each run is a whole review, and all sessions share the subscription's weekly limit. So run each case
once. Run it twice more when its result differs from the last text's, or when it has no result yet:
one text can reach two conclusions on the same plan. A text reaches a case when most of its runs do.
A first round on seven cases is 21 runs.

1. Commit the text that you test. Then make a folder for the run. `<checkout>` is a checkout of the
   repository that has the case. Run the three Git commands for each commit that the case gives:
   `<repository>` is the name of the commit's repository, and `<url>` is its address on GitHub. The
   commit comes from GitHub because `develop` never holds a commit of a branch that was squashed:

   ```bash
   run="$(mktemp -d)"
   cp <checkout>/tests/plan-review/<n>.json "$run/issue.json"
   git init -q "$run/code/<repository>"
   git -C "$run/code/<repository>" fetch -q --no-tags <url> "<commit>:refs/remotes/origin/develop"
   git -C "$run/code/<repository>" switch -q -c case --no-track origin/develop
   ```

2. Make sure that a new `plan-reviewer` has the text that you test, as `agents.md` beside this file
   says. A change to `agentic.md` needs a new session: a subagent gets the version that its session
   started with. Then spawn the agent with this prompt. Fill in `<run>`, and the time of the plan as
   `<time>`:

   > Review a past plan, with every step that your instructions name. Three things differ from a
   > live review:
   >
   > - The issue is a file. The command that reads it is `jq . <run>/issue.json`. To leave out the
   >   plan, give jq the filter from your instructions in place of `.`.
   > - The code is in `<run>/code`, with a folder for each Git repository. Its `origin/develop` is
   >   the code that the plan started from.
   > - Post nothing. Return the comments that you would post, in order, as your whole report.
   >
   > The day of the review is `<time>`. You may look up what a reviewer could see then: the public
   > documentation of tools, the settings of a repository on GitHub, and issues and PRs that closed
   > before. Never open this issue on GitHub, its PR, its branch or anything later. Folders on this
   > Mac show the outcome too, so open and list nothing in them: `~/.claude/projects/`, the checkout
   > that you start in, and every other checkout of these repositories outside `<run>/code`. If you
   > see the outcome by accident, say so in your report.
   >
   > Run a command that writes only in a new folder from `mktemp -d`. Use full paths, and start each
   > script with `set -e`, so that a failed `cd` stops it.

3. Read the run's tool calls in its transcript. Leave out a run that opened something that the
   prompt forbids, and run the case again.
4. Compare the report with the owner's words, or with what happened when the case has no words. The
   PR that merged can hold more than the words ask for, and that part does not count. "Over-built"
   with other cuts does not count either. A run reached the owner's conclusion only when:
   - **The owner closed or parked the issue, and nothing replaced it:** the review ends at the
     problem step, because the problem needs no solution.
   - **The owner had the design redone, in the same issue or in a new one:** the review asks for
     the change that the owner's words ask for, and for nothing that they refuse. The change can
     also put back a part that the plan left out or took out.
   - **The owner kept the design:** the review leaves it as it is. This holds too when the owner had
     only its code cut.

   A review that cuts a part which the owner kept did not reach the conclusion, also when the rest
   of it is right.
5. Write the results into the `README.md` beside the case, under a heading with the commit of the
   text, the date and the model. Give each case one row: how many runs reached the conclusion, such
   as "2 of 3", and what the reviews concluded.
