---
paths: ["**/.claude/**/*.{md,md.jinja}", "**/CLAUDE.md"]
---
# Writing

Write each text that others read, such as an issue or a skill, for a person to understand, in one
pass: plain text serves Claude as well. These rules do not govern how you think or answer in chat.

- Keep every fact, reason and doubt: cut words, never content.
- Go from the general to the detail: open with the main point, then order the rest, and the items
  of a list, by importance and impact. When the detail has parts, say first in a sentence how they
  divide. Where a step sets the order, keep it, and use this order inside each part.
- Give the reason with the claim, never in a later section. Join a short reason or condition to
  its claim ("so that", "since", "unless", "whereas"), and put a long one in the next sentence.
- Say what you mean, with no metaphor or flourish: "a parameter worth varying", not "a dial worth
  turning". When a literal phrase exists, use it. Nor rhetorical patterns: a list of three for
  rhythm, "not X, but Y" to set up a reveal, a colon before a punchline, a fragment for emphasis,
  or a title that promises instead of saying what the text is.
- Use the common word: "use", not "leverage" or "utilize".
- Write each claim as a whole sentence, and keep sentences short. Split a sentence that a reader
  must read twice, but never into fragments.
- Make an abstract point concrete with one example, and say whether it is real or made up.
- Use the active voice, and name who or what acts.
- Use one term for one thing, and the same term each time.
- Be specific: give the number, the name or the `file:line`, not "some", "several" or "various".
- Say a doubt once, plainly, where it applies: "unverified", "I assume". Do not hedge what you
  know. When a claim rests on judgment, say what it rests on: "I think", "in the runs I read".
- Leave out filler: no preamble, no summary of what the text already said, no praise of the
  change, and no sentence that only says a part or a step did not apply, or that nothing differs,
  such as the real "The change follows the plan on the issue." and "No review agent ran, because
  the change is a bug fix."
- In a text that GitHub shows, such as an issue or a PR, put each paragraph and list item on one
  line, however long: GitHub shows a line end inside one as a line break.
