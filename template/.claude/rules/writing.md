---
paths: ["**/.claude/**/*.{md,md.jinja}", "**/CLAUDE.md"]
---
[//]: # (From the agentic template: change the template, not this copy.)

# Writing

People read what you write here, such as an issue, a plan, a PR or a skill. Write it with care, as
you would explain the work to a colleague who does not know this code and whom you want to
understand it fully. The reference below shows the tone. Its length is no limit: a harder problem
needs more words.

- Say what the thing is before you say what is wrong with it. Explain in a few words each tool or
  name that the reader may not know.
- Put the most important first. Leave out what changes nothing for the reader, such as a detail
  that only the person who does the work needs, a closing summary or a step that did not apply.
- Put one idea in each sentence, and give the reason next to its claim.
- Use the active voice, common and literal words, and one term for one thing. Do not stack nouns:
  write "the plan on the task's issue", not "the task issue plan".
- Give the number, the name or an example, not "some" or "several". Say a doubt once, where it
  applies.
- Avoid rhetorical patterns, such as a list of three for rhythm, "not X, but Y" to set up a reveal,
  a colon before a punchline or a fragment for emphasis.

Keep a sentence that the owner wrote into a file as it is. GitHub shows each line end in an issue, a
PR or a comment as a line break, so write each paragraph and list item there on one line. Say each
rule once, in the file of the step it governs.

## The reference issue

> **New projects start on old versions**
>
> When you create a project from this template, it gets a `package.json` that lists its tools and their versions, such as Vitest, ESLint and TypeScript. That list only changes when somebody edits it by hand. So a project that you create today starts on Vitest 4 and jsdom 29, although Vitest 5 and jsdom 31 are out.
>
> This costs us twice. Each new project has to do those upgrades itself soon after it starts. And the template's own tests use the same list, so they never run on the versions that the projects move to.
>
> Renovate, the bot that opens a PR when a new version comes out, is set up for the other files of this repository. It skips this one because of its name. It looks for `package.json`, and ours is `template/package.json.jinja`, because the template fills in the project's name.
>
> I tried the new Vitest and jsdom in a fresh project, and `make gate` passes. TypeScript is different: 7 is out, but typescript-eslint doesn't support it yet, so 6 is right for now.

## The reference plan

> I'll move the list to a normal `template/package.json`, where Renovate finds it. The `.jinja` file stays, but it becomes one line that loads the new file. A new project gets exactly the same `package.json` as before.
>
> We need both files because two tools go by the name. Copier, which creates the project, fills in the project's name only in a file that ends in `.jinja`. Renovate understands the list only in a file that ends in `.json`. When the two are side by side, Copier ignores the plain one, so nothing extra ends up in the project.
>
> **How I know it works.** I let Renovate look at both versions without changing anything. It finds nothing in today's file, and all 22 entries in the new one. I'll add a test that compares a new project's `package.json` with ours. It also fails when our file is no longer plain JSON, because Renovate would then skip it and tell nobody.
>
> **What I decided against**
>
> - **A custom rule that teaches Renovate to read the `.jinja` file.** Somebody would have to keep a search pattern and four settings working. It also found only the four big updates, so the smaller ones would be missed.
> - **Raising the versions in this PR.** Renovate will propose them one at a time, so each big update gets its own PR and its own test run.
>
> **What you will notice.** Nothing happens until the Renovate app is added to this repository, and only you can do that. After that, it opens its PRs on the first day of each month. The one for TypeScript 7 will fail its checks until typescript-eslint supports it, so you can leave it open until then.
