---
paths: ["**/.claude/agents/plan-reviewer.md", "**/.claude/rules/agentic.{md,md.jinja}"]
---
# Test a change to the plan review on past plans

`tests/plan-review/` holds past plans, each with what the owner concluded. They show whether a new
review text reaches the owner's conclusions. The review text is `plan-reviewer.md` and the Design
Philosophy in `agentic.md`. A text that was written to fit a case will pass that case and prove
nothing. So when you change what the review concludes:

- **Never open a case that is out of sample**, in this repository or in another one. That covers the
  files in `tests/plan-review/out-of-sample/`, their issues and their PRs. The file names give the
  numbers of the issues.
- **Try your drafts on the cases in sample**, which are the other files in `tests/plan-review/`, and
  on other past plans. Quote or paraphrase none of them in the text.
- **Let another session run the cases out of sample** once your text is final and committed. Ask
  your orchestrator for it, and name each of these cases that you know something about. That session
  tells you only a count, such as "3 of 5". Put the count in your PR's body, beside the count of the
  text before yours.
