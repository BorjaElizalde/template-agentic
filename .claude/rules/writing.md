---
paths: ["**/.claude/**/*.{md,md.jinja}", "**/CLAUDE.md"]
---
# Writing

Write each text that a person reads, such as an issue, a PR or a skill, so that they understand it
in one pass: plain text serves Claude as well. The step that writes a text says what it holds;
these rules say how to write it. They do not govern how you think or answer in chat.

- Go from the general to the detail: open with the main point, then order the rest, and the items
  of a list, by importance and impact. When the detail has parts, first say in a sentence how they
  divide. Where a step sets the order, keep it, and use this order inside each part.
- Give the reason with its claim, never in a later section. Join a short reason or condition to
  the claim ("so that", "since", "unless", "whereas"), and put a long one in the next sentence.
- Write short, whole sentences in the active voice, and name who or what acts. Split a sentence
  that a reader must read twice, but never into fragments.
- Say what you mean in common, literal words: "use", not "leverage"; "a parameter worth varying",
  not "a dial worth turning". Use one term for one thing, and the same term each time.
- Use no rhetorical pattern: a list of three for rhythm, "not X, but Y" to set up a reveal, a colon
  before a punchline, a fragment for emphasis, or a title that promises instead of saying what the
  text is.
- Be specific: give the number, the name or the `file:line`, not "some" or "several". Make an
  abstract point concrete with one example, and say whether it is real or made up.
- Say a doubt once, plainly, where it applies: "unverified", "I assume". Do not hedge what you
  know. When a claim rests on judgment, say what it rests on: "I think", "in the runs I read".
- Cut words, never content: keep every fact, reason and doubt. Leave out a preamble, a summary of
  what the text already said, praise, and a sentence that only says a part did not apply or that
  nothing differs, such as the real "The change follows the plan on the issue."
