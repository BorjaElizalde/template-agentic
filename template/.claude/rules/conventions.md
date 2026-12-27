[//]: # (From the agentic template: change the template, not this copy.)

## Readable code

Code is readable when a person who knows the problem can follow it from the code alone, and finds
there what their intuition expects. A person who reads code that plans a schedule with an optimizer
looks for five steps: define the decision variables, build the objective, build the constraints,
solve, and turn the solution into a schedule. Readable code for that problem has one function that
names those steps in that order and a function for each step, and no block that mixes them.

1. The code is what the reader expects to see.
2. Each function does one task, at one level.
3. Names say what the thing is in the problem's words.
4. The path through the code is straight: little nesting, positive conditions.
5. Nothing extra: no unused code, no boilerplate, no custom version of what the language already
   has.

Comments, docstrings and documents do not count toward readable: where code misses a property,
change the code.

## Code style

- Adapt to the existing code: before you extend a module, and above all before you create a file,
  read similar files beside it and match their structure, naming and idiom. Comment density is
  not style to match: the rules below govern comments.

## Comments

- Write no comment, in code or in a config file, except a line that a tool reads, such as a linter
  directive, and the reason for a skipped check. Say the rest with a name, a type, a smaller
  function or a test.
- Write a docstring only for a reader outside the code, such as one who reads the API docs or a
  command's help text. Internal code has none.
- A file in a language without docstrings, such as a shell script or a YAML file, may open with a
  comment that says what it is for, the contract it keeps and how to run it, in as few lines as
  that takes, and nothing that the code below it shows.
- A comment or docstring says what holds, not what changed.
- Remove an old comment or docstring that these rules refuse when an edit changes it, makes it
  false or moves it to another file. Leave the others.

## Skipped checks

- A skipped check is a comment or marker that tells a tool not to check a line or run a test. A
  loosened config does the same for more than a line: an ignore or exclude entry, a lower report
  level, an option that skips tests, or a change to the gate, a git hook or CI that stops a tool
  from running or from failing. A stack's own rule lists its directives and the tools whose docs
  to read.
- First check whether a skip or a loosened config is really the only way. Read the current
  documentation: the rule's page in the tool's docs and the docs of any library involved, since a
  newer version often adds a setting, an idiom or a typed API that makes the skip unnecessary.
  Then look for a cleaner approach: fix the code so the check passes, narrow the construct,
  restructure, or use the idiom the rule's docs give as its fix. If one works, use it.
- Keep the skip only if no approach leaves the project easier to maintain. Its reason then has
  three parts: the rule code where the tool has one, in the directive or at the start of a config
  entry's comment; why this is right here and the most maintainable option, answering what a
  reader of the line would ask, never why the tool flags it; and one `Tried <alternative>, but
  <why it was discarded>.` sentence per alternative, the rule's documented fix among them.
- The reason goes after the directive, on the same line. When that line would pass the project's
  line length, or the directive must stand alone on its line, the reason goes on the comment lines
  directly above, and the line keeps only the directive. A config entry's reason goes on its line
  or the comment lines above it; when the loosening removes a line, in a comment where it was.
