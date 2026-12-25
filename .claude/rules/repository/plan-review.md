---
paths: ["**/.claude/agents/plan-reviewer.md", "**/.claude/rules/agentic.{md,md.jinja}"]
---
# Test a change to the plan review on past plans

`tests/plan-review/` holds past plans, each with what the owner concluded. They show whether a new
review text reaches the owner's conclusions. The review text is `plan-reviewer.md` and the Design
Philosophy in `agentic.md`. A text that was written to fit a case will pass that case and prove
nothing. So when you change what the review concludes:

- **Do not open the cases**, in this repository or in another one. That covers their files in
  `tests/plan-review/`, their issues and their PRs. The file names are the numbers of the issues.
  Try your drafts on other past plans.
- **Put nothing from a case into the text**, also when you have seen the case before.
- **Let another session run the cases** once your text is final and committed. Ask your orchestrator
  for it, and name each case that you have seen. That session tells you only a count, such as
  "3 of 5". Put the count in your PR's body, beside the count of the text before yours.
