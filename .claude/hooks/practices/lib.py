# From the agentic template: change the template, not this copy.
"""What a practice reads and gives, and the text that every practice module shares."""

import re
from typing import Literal, NamedTuple, Self


class Verdict(NamedTuple):
    level: Literal["stop", "remind"]
    text: str


class Added(NamedTuple):
    """A line that the edit adds, at index `at` of `Edit.new`."""

    line: str
    at: int


class Edit(NamedTuple):
    """What one edit changes in a file.

    `rel` is the file's path from the repository's root. `old` holds its lines on disk and `new`
    its lines as the edit will leave them. `added` and `removed` are a set difference on stripped
    lines, not a diff: a line that only moves or changes indentation is neither added nor
    removed, so refactoring old code never re-judges it.
    """

    rel: str
    old: list[str]
    new: list[str]
    added: list[Added]
    removed: list[str]

    @classmethod
    def of(cls, rel: str, old_file: str, new_file: str) -> Self:
        old, new = _lines(old_file), _lines(new_file)
        old_stripped = {line.strip() for line in old}
        new_stripped = {line.strip() for line in new}
        return cls(
            rel=rel,
            old=old,
            new=new,
            added=[
                Added(line, at) for at, line in enumerate(new) if line.strip() not in old_stripped
            ],
            removed=[line for line in old if line.strip() not in new_stripped],
        )


def _lines(file: str) -> list[str]:
    # Not str.splitlines, which also ends a line at a form feed and at Unicode separators.
    return file.split("\n") if file else []


def short(line: str) -> str:
    line = line.lstrip()
    return line if len(line) <= 90 else line[:87] + "..."


DURABILITY = (
    "Will it still be true, and still make sense, in a year, to a reader who never saw today's"
    " change? Say what holds, not what changed: no versions it moved from, no past bugs, no"
    ' "now", "no longer", "since" or "used to".'
)


def reason_form(text: str) -> bool:
    """Whether a text holds a reason in the form a rule in .claude/rules/ gives.

    The form is why this is right here, then one "Tried <alternative>, but <why it was
    discarded>." per alternative. A Tried sentence starts the text or follows a full stop, a `#`
    or a line break.
    """
    why, *tried = re.split(r"(?:^|[.#\n])\s*tried\s", text, flags=re.IGNORECASE)
    return (
        bool(tried)
        and re.search(r"[a-z]", why, re.IGNORECASE) is not None
        and all(re.search(r"\bbut\s+\S", sentence, re.IGNORECASE) for sentence in tried)
    )


def reason_steps(doing: str, it: str, tools: str) -> str:
    """The steps that open every stop for a skipped check or a loosened config.

    They make the agent look for a cleaner approach before it writes a reason. `doing` names the
    skip, `it` what it adds, and `tools` the stack's checkers, whose docs the agent reads first.
    """
    return (
        f"First stop and check whether {doing} is really the only way. Read the current"
        f" documentation: the rule's page in the tool's docs ({tools}) and the docs of any library"
        " involved; a newer version often adds a setting, an idiom or a typed API that makes the"
        " skip unnecessary. Then look for a cleaner approach: fix the code so the check passes,"
        " narrow the construct, restructure, or use the idiom the rule's docs give as its fix. If"
        f" one works, use it and drop {it}.\n"
        f"Keep {it} only if no approach leaves the project easier to maintain. Its reason then"
        " says why this is the most maintainable option and why each alternative was discarded, in"
        " this form: <why this is right here>. Tried <alternative>, but <why it was discarded>."
        ' Write one "Tried ..., but ..." sentence per alternative, the rule\'s documented fix among'
        " them. The hook checks only this form; review judges whether the reason holds.\n"
    )
