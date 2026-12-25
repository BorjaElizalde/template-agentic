---
paths: ["**/.claude/agents/plan-reviewer.md", "**/.claude/rules/agentic.{md,md.jinja}"]
---
# Test the plan review on past plans

The issues with the label `golden` are past plans whose outcome the owner decided. They are the
cases that test a text of the plan review: does it conclude what the owner concluded? The text is
`plan-reviewer.md` and the Design Philosophy in `agentic.md`. One session writes the text and
another one runs the cases, because a text that was written with a case in view passes that case and
proves nothing.

## When you change what the review concludes

- **Never open an issue with the label `golden`**, nor its PR, in this repository or in another one.
  `gh issue list -l golden -s all --json number` gives the numbers alone. Stay out of the issues of
  the sessions that collect or run the cases too.
- **Try your drafts on other past plans.** Quote or paraphrase none of them in the text: it holds
  general rules only.
- **Let another session run the cases** once your text is final and committed. Ask your orchestrator
  for it. That session tells you only two counts over the same cases, such as "3 of 5" for the text
  before yours and "4 of 5" for yours, and whether yours lost a case. Put that in your PR's body. A
  text goes in only when it reaches more cases than the one before it and loses none.

## When you add a case

A new decision of the owner on a plan is the best new case. Run the text of `develop` on it before
anyone changes the text because of it. Keep plans whose design the owner kept, beside those that the
owner stopped or had redone: without them, a text that cuts every plan does best.

The issue holds its plans already. Add what it lacks in a comment: what the owner typed about the
plan, with its UTC time, and the PR that shows what happened. Never write a reason for the owner.
The transcripts have their words in messages and in `queued_command` attachments, both with
`origin.kind` `human`. Name the commit too when the plan did not start from `develop`, and any limit
that the reviewer needs, such as "make no AWS calls". Then add the label.

A case from a private project is an issue in that project's repository. This repository is public,
so nothing here names the project. Ask your orchestrator where those cases are.

## When you run the cases

- **First add the decisions that the owner took on plans since the newest case**, as above.
- **Run only a text that another session wrote.** Tell its author the two counts and whether the
  text lost a case, and nothing else: not which case, and not why.
- **Say only on the case's own issue** what it is about and how its runs ended.
- **Look for the cases before you run them:** in the transcript of the text's author, in the text,
  and in the rules that every session loads, because the reviewer gets those too. Take the label off
  a case that you find there.
- **Keep your notes on the cases out of your scratch folder:** the reviewer gets the same one.

A run is a subagent in your session. The owner wants the runs on the fixed-price subscription, so
use no API key and no GitHub Actions. Use no `claude -p`, which `settings.json` denies, and no
`claude plugin eval`, which starts the same kind of session.

Each run is a whole review, and all sessions share the subscription's weekly limit. So run each case
once. Run it twice more when its result differs from the last text's, or when it has no result yet:
one text can reach two conclusions on the same plan. A text reaches a case when most of its runs do.

1. Check out the commit of the text. Then make a folder for the run, with the issue and the code as
   they stood when the first plan was posted. Today's texts can show the outcome, so the texts come
   from GitHub's edit history. `<checkout>` is any checkout of the case's repository. When a comment
   names the plan's commit, use that one. When the plan needs the code of several repositories,
   repeat the last lines for each:

   ```bash
   run="$(mktemp -d)"
   posted="$(gh issue view <n> -R <owner>/<repository> --json comments \
     --jq 'first(.comments[] | select(.body | startswith("## Plan\n")) | .createdAt)')"
   gh api graphql -f owner=<owner> -f repo=<repository> -F n=<n> -f query='
     query($owner: String!, $repo: String!, $n: Int!) {
       repository(owner: $owner, name: $repo) { issue(number: $n) {
         title body userContentEdits(first: 100) { nodes { editedAt diff } }
         timelineItems(first: 100, itemTypes: RENAMED_TITLE_EVENT) {
           nodes { ... on RenamedTitleEvent { createdAt previousTitle } } }
         comments(first: 100) { nodes {
           createdAt body userContentEdits(first: 100) { nodes { editedAt diff } } } } } } }' |
     jq --arg posted "$posted" '
       def body_then:
         if .userContentEdits.nodes == [] then .body
         else ([.userContentEdits.nodes[] | select(.editedAt <= $posted)] | max_by(.editedAt).diff)
           // error("GitHub no longer has the text of that time") end;
       def title_then:
         ([.timelineItems.nodes[] | select(.createdAt > $posted)] | min_by(.createdAt)
           | .previousTitle) // .title;
       .data.repository.issue | {
         title: title_then,
         body: body_then,
         comments: [.comments.nodes[] | select(.createdAt <= $posted) | {body: body_then}]
       }' >"$run/issue.json"

   checkout=<checkout> code="$run/code/<repository>"
   commit="$(git -C "$checkout" rev-list -1 --first-parent --before="$posted" origin/develop)"
   git init -q "$code"
   git -C "$code" fetch -q --no-tags "$(git -C "$checkout" remote get-url origin)" \
     "${commit}:refs/remotes/origin/develop"
   git -C "$code" switch -q -c case --no-track origin/develop
   echo "run: $run, time: $posted"
   ```

2. Make sure that a new `plan-reviewer` has the text that you test, as `agents.md` beside this file
   says. A change to `agentic.md` needs a new session: a subagent gets the version that its session
   started with. Then spawn the agent with this prompt. Fill in `<run>`, and the time of the plan as
   `<time>`. Add a limit that a comment on the case names at the end:

   > Review a past plan, with every step that your instructions name. Three things differ from a
   > live review:
   >
   > - The issue is a file. The command that reads it is `jq . <run>/issue.json`. To leave out the
   >   plan, give jq the filter from your instructions in place of `.`.
   > - The code is in `<run>/code`, with a folder for each Git repository. Its `origin/develop` is
   >   the code that the plan started from: use it wherever your instructions name `origin/develop`.
   > - Post nothing. Return the comments that you would post, in order, as your whole report.
   >
   > The day of the review is `<time>`. You may look up what a reviewer could see then: the public
   > documentation of tools, the settings of a repository on GitHub, and issues and PRs that closed
   > before. Never open this issue on GitHub, its PR, its branch or anything later. Folders on this
   > Mac show the outcome too, so open and list nothing in them: `~/.claude/projects/`, the checkout
   > that you start in, and every other checkout of these repositories outside `<run>/code`. So you
   > can't read the records of past sessions. That is no evidence, neither that a problem happened
   > nor that it never did. If you see the outcome by accident, say so in your report.
   >
   > Run a command that writes only in a new folder from `mktemp -d`. Use full paths, and start each
   > script with `set -e`, so that a failed `cd` stops it.

3. Read the run's tool calls in its transcript. Leave out a run that opened something that the
   prompt forbids, and run the case again. Do the same when a repository's settings showed it the
   outcome, because GitHub gives only today's settings.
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
5. When every run of every case has ended, so that no run can meet a result, post each result in a
   comment on the case's issue: the commit of the text, the date, the model, how many runs reached
   the conclusion, such as "2 of 3", and what the reviews concluded.
