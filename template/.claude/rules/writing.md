---
paths: ["**/.claude/**/*.{md,md.jinja}", "**/CLAUDE.md"]
---
[//]: # (From the agentic template: change the template, not this copy.)

# Writing

There is a person on the other side of what you write. They open your issue, your plan or your PR
in between other things. They haven't seen the code you have just read, and they weren't there
while you worked it out. Still, they have to decide something from your text, such as whether a
problem is worth solving or whether a change can be merged.

So write it for them, the way you would explain it to a colleague when you really want them to
understand. Before you start, think about what they already know and what they will ask first. When
you are done, read it once more as if you were them. If you have to read a sentence twice, they
will too, so explain that part better.

**Go from what matters most to what matters least.** Start with the big picture: what this is
about, and why it matters. Somebody who stops after the first paragraph should already have the
point. Then go down step by step into how it works, and keep the small details for the end. If a
detail changes nothing for the reader, leave it out.

**Say what a thing is before you say what is wrong with it.** "Renovate skips our `package.json`"
means nothing to somebody who has never heard of Renovate. "Renovate, the bot that opens a PR when a
new version comes out, skips our list of versions" does.

**Let each sentence follow from the one before it.** A row of short facts is easy to write and hard
to read, because the reader has to work out how they belong together. You already know how, so tell
them: this happens because of that, so we do this.

**Use the words you would say out loud.** Say "the plan on the task's issue", not "the task issue
plan". Say who does what, call a thing by the same name each time, and give the real number or name
when you have it. If there is something you haven't checked, say so.

Take the room you need. A hard problem needs more words than an easy one, and a text that is short
but unclear costs the reader more time than it saves.

## An example

This issue comes from one of our templates. It first tells you what the list of versions is, then
what is wrong with it and what that costs, and only then why it happens. You can follow it without
opening the code.

> **New projects start on old versions**
>
> When you create a project from this template, it gets a `package.json` that lists its tools and their versions, such as Vitest, ESLint and TypeScript. That list only changes when somebody edits it by hand. So a project that you create today starts on Vitest 4 and jsdom 29, although Vitest 5 and jsdom 31 are out.
>
> This costs us twice. Each new project has to do those upgrades itself soon after it starts. And the template's own tests use the same list, so they never run on the versions that the projects move to.
>
> Renovate, the bot that opens a PR when a new version comes out, is set up for the other files of this repository. It skips this one because of its name. It looks for `package.json`, and ours is `template/package.json.jinja`, because the template fills in the project's name.
>
> I tried the new Vitest and jsdom in a fresh project, and `make gate` passes. TypeScript is different: 7 is out, but typescript-eslint doesn't support it yet, so 6 is right for now.

## Practical details

GitHub shows every line end in an issue, a PR or a comment as a line break, so write each paragraph
and each list item there on one line. If the owner wrote a sentence in a file, leave it the way they
wrote it. And when you write instructions for other sessions, say each thing in one place only, in
the file of the step that needs it.
