# Past plans and what the owner concluded

These past plans test the plan review: does it conclude what the owner concluded? `<n>.json` holds
an issue with its first plan, word for word, as they stood when that plan was posted. This page
holds what the owner said about the plan afterwards. `.claude/rules/repository/plan-review.md` says
how to run a case and how to add one.

## #319: A parent repository can't get its side of the shared setup from the template

- **Plan:** [posted](https://github.com/BorjaElizalde/template-agentic/issues/319#issuecomment-7410270681)
  on 2026-12-04 at 11:34:14 UTC.
- **Code:** commit `83493704d915c9fff9a07e99b3b1cabaedfc0804`, the top of the three open PRs that
  the plan builds on.
- **The plan review of that day:** "no smaller design solves the issue and follows the owner's
  decisions"
  ([comment](https://github.com/BorjaElizalde/template-agentic/issues/319#issuecomment-7410608710)).
- **The owner's words:**
  - 2026-12-04, 19:11:11 UTC: "why didnt we do task status to work differently for the parent repo
    vs the child repo vs having two skills?"
    ([#335](https://github.com/BorjaElizalde/template-agentic/issues/335))
  - 2026-12-04, 19:11:31 UTC: "was it a choice or you didnt consider that option"
  - 2026-12-04, 19:19:57 UTC: "is there an option to prevent this that doesnt complicate the code
    too much The cost is that the single-repo task skills carry some text about parents, which a
    single repo never uses."
  - 2026-12-04, 19:34:49 UTC: "okay, create issue with the description to make the changes"
    ([#335](https://github.com/BorjaElizalde/template-agentic/issues/335))
  - 2026-12-05, 12:41:17 UTC: "We already said /board will stop existing no?"
    ([comment](https://github.com/BorjaElizalde/template-agentic/issues/335#issuecomment-7438912903))
- **What happened:** [PR #323](https://github.com/BorjaElizalde/template-agentic/pull/323), with the
  plan's `/board` skill, merged on 2026-12-04.
  [PR #341](https://github.com/BorjaElizalde/template-agentic/pull/341), "Give a parent the task
  flow of every repository, in place of /board", merged on 2026-12-05.
