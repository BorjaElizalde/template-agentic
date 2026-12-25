---
paths: ["**/.claude/agents/plan-reviewer.md", "**/.claude/rules/agentic.{md,md.jinja}"]
---
# Test a change to the plan review on past plans

`tests/plan-review.md` lists past plans as cases, each with what the owner concluded. They show
whether a new review text reaches the owner's conclusions. The review text is `plan-reviewer.md` and
the Design Philosophy in `agentic.md`. A text whose author has seen a case proves nothing on that
case. So when you change what the review concludes:

- **Never open a case**, in this repository or in another one. That covers `tests/plan-review.md`,
  and the issue and the PR of each case. It also covers the issues and the PRs that added the cases,
  because their comments describe them. Ask your orchestrator for the numbers to stay out of.
- **Try your drafts on other past plans.** Quote or paraphrase none of them in the text: it holds
  general rules only.
- **Let another session run the cases** once your text is final and committed. Ask your orchestrator
  for it. That session tells you only a count, such as "3 of 5". Put the count in your PR's body,
  beside the count of the text before yours. A text that does not reach more cases than the one
  before it does not go in.
