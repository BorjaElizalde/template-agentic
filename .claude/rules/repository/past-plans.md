---
paths: ["tests/plan-review.md"]
---
# Run the plan review on past plans

The cases in `tests/plan-review.md` test a text of the plan review: does it conclude what the owner
concluded? GitHub keeps the issues and their plans, so the file has only what a run needs beside
them. For each case that is the issue's link, the time when its first plan was posted, the commit
that the plan started from, the owner's words, and the PR that shows what happened. The results of
the runs come after the cases.

A case from a private project stays in that project's repository, with its results. This repository
is public, so nothing here names the project or quotes the case. Ask your orchestrator where those
cases are.

## Keep the test fair

The cases are only for the test. A text that was written with a case in view passes that case and
proves nothing.

- **Run only a text that another session wrote.** Tell its author the count and nothing else, such
  as "3 of 5": not which case failed, and not why.
- **Say nowhere else what a case is about**, such as in an issue, a PR or a message.
- **Look for the cases before you run them:** in the transcript of the text's author, in the text,
  and in the rules that every session loads, because the reviewer gets those too.
- **Delete a case that an author has learned more about than the count**, or that the text or a rule
  repeats.

## Add a case

A new decision of the owner on a plan is the best new case. Run the text of `develop` on it before
anyone changes the text because of it. Keep plans whose design the owner kept, beside those that the
owner stopped or had redone: without them, a text that cuts every plan does best.

Quote what the owner typed, with its UTC time, and never write a reason for them. The transcripts
have their words in messages and in `queued_command` attachments, both with `origin.kind` `human`.

## Run the cases

A run is a subagent in your session. The owner wants the runs on the fixed-price subscription, so
use no API key and no GitHub Actions. Use no `claude -p`, which `settings.json` denies, and no
`claude plugin eval`, which starts the same kind of session.

Each run is a whole review, and all sessions share the subscription's weekly limit. So run each case
once. Run it twice more when its result differs from the last text's, or when it has no result yet:
one text can reach two conclusions on the same plan. A text reaches a case when most of its runs do.

1. Check out the commit of the text. Then make a folder for the run, with the issue as it stood when
   the plan was posted. `<time>` is that moment, such as `2026-12-04T11:34:14Z`. Today's texts can
   show the outcome, so the command takes each text and the title from GitHub's edit history:

   ```bash
   run="$(mktemp -d)"
   gh api graphql -f owner=<owner> -f repo=<repository> -F n=<n> -f query='
     query($owner: String!, $repo: String!, $n: Int!) {
       repository(owner: $owner, name: $repo) { issue(number: $n) {
         title body userContentEdits(first: 100) { nodes { editedAt diff } }
         timelineItems(first: 100, itemTypes: RENAMED_TITLE_EVENT) {
           nodes { ... on RenamedTitleEvent { createdAt previousTitle } } }
         comments(first: 100) { nodes {
           createdAt body userContentEdits(first: 100) { nodes { editedAt diff } } } } } } }' |
     jq --arg time <time> '
       def body_then:
         ([.userContentEdits.nodes[] | select(.editedAt <= $time)] | max_by(.editedAt) | .diff)
         // .body;
       def title_then:
         ([.timelineItems.nodes[] | select(.createdAt > $time)] | min_by(.createdAt)
           | .previousTitle) // .title;
       .data.repository.issue | {
         title: title_then,
         body: body_then,
         comments: [.comments.nodes[] | select(.createdAt <= $time) | {body: body_then}]
       }' >"$run/issue.json"
   ```

   Add the code, once for each commit that the case gives. `<url>` is what
   `git remote get-url origin` prints in a checkout of that commit's repository:

   ```bash
   code="$run/code/<repository>" commit=<commit>
   git init -q "$code"
   git -C "$code" fetch -q --no-tags <url> "${commit}:refs/remotes/origin/develop"
   git -C "$code" switch -q -c case --no-track origin/develop
   ```

   Keep your notes on the cases out of your scratch folder: the reviewer gets the same one.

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
5. Write the results into the file of the case, in a PR of your own, under a heading with the commit
   of the text, the date and the model. Give each case one row: how many runs reached the
   conclusion, such as "2 of 3", and what the reviews concluded.
