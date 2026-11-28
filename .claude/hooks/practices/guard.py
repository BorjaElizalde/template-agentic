# From the agentic template: change the template, not this copy.
"""Coding-practice guard: the hook that judges each edit by the stack's practices.

The stack layer supplies registry.py beside this file, the one plug-in point:
    practices(edit: lib.Edit) -> Iterable[lib.Verdict]
A verdict's level is stop, which refuses the edit, or remind, which adds a note to its result.
No practice asks the owner: an unattended session counts a permission prompt as a refusal.
A practice imports only the standard library and lib.py. guard.sh holds it to that by starting
Python without site packages: uv runs this file from the project's virtual environment where it
finds one and from an installed Python elsewhere, so a package of the project would import in
one checkout and not in the next. A practice that raises refuses nothing: the edit goes on, with
a note that no practice judged it. The note is how the session learns of the failure: Claude
Code shows the error of a hook that fails in the transcript only, where the model does not read
it.
"""

import json
import subprocess
import sys
from pathlib import Path
from typing import Any

from lib import Edit, Verdict

FAILED_TO_RUN = (
    "The practices hook failed to run, so no practice judged this edit. The fault is in the hook,"
    " not in the edit:\n"
)


def main() -> None:
    try:
        verdicts = judge(json.load(sys.stdin)["tool_input"])
    except Exception:
        # Imported here because it is slow to load, and every edit would pay for it.
        import traceback

        verdicts = [Verdict("remind", FAILED_TO_RUN + traceback.format_exc())]
    answer(verdicts)


def judge(tool_input: dict[str, Any]) -> list[Verdict]:
    # Imported here so that a registry that fails to load is reported like a practice that raises.
    from registry import practices

    if "file_path" not in tool_input:
        return []
    file = Path(tool_input["file_path"])
    rel = path_in_repository(file)
    if rel is None:
        return []
    on_disk = file.read_text(encoding="utf-8", errors="replace") if file.is_file() else ""
    edit = Edit.of(rel, on_disk, file_after(tool_input, on_disk))
    return list(practices(edit))


def path_in_repository(file: Path) -> str | None:
    """The file's path from its repository's root, or None outside one or where git ignores it."""
    # A new file may sit in a folder that the edit will create.
    folder = next(parent for parent in file.parents if parent.is_dir())
    prefix = git(folder, "rev-parse", "--show-prefix")
    if prefix.returncode != 0:
        return None
    if git(folder, "check-ignore", "--quiet", "--", str(file)).returncode == 0:
        return None
    return prefix.stdout.rstrip("\n") + file.relative_to(folder).as_posix()


def git(folder: Path, *arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", folder, *arguments], capture_output=True, text=True, check=False
    )


def file_after(tool_input: dict[str, Any], on_disk: str) -> str:
    if "content" in tool_input:
        return tool_input["content"]
    return on_disk.replace(tool_input["old_string"], tool_input["new_string"])


def answer(verdicts: list[Verdict]) -> None:
    stops = [verdict.text for verdict in verdicts if verdict.level == "stop"]
    reminders = [verdict.text for verdict in verdicts if verdict.level == "remind"]
    if stops:
        decision = {"permissionDecision": "deny", "permissionDecisionReason": "\n\n".join(stops)}
    elif reminders:
        decision = {"additionalContext": "\n".join(reminders)}
    else:
        return
    json.dump({"hookSpecificOutput": {"hookEventName": "PreToolUse", **decision}}, sys.stdout)


if __name__ == "__main__":
    main()
