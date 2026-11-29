#!/usr/bin/env bash
# From the agentic template: change the template, not this copy.
# Coding-practice guard: one hook, one answer per edit. It works out what the edit changes and
# hands it to the stack's practice checks, .claude/hooks/stack/practices.sh, which a stack supplies:
#   stdin:  the edit as JSON, {rel, old, new, added: [{line, at}], removed}, where rel is the path
#           from the repository's root and at is the added line's index in new;
#   stdout: one JSON object per finding, {"level": "stop" | "remind", "text": ...}.
# A stop refuses the edit with its text, and a remind adds its text as a note. When the checks exit
# with a code other than 0, or print what is not JSON, this guard exits 1 and the edit goes on:
# uv exits 2 when it fails to start a program, and Claude Code reads a hook's exit code 2 as a
# refusal. No practice asks the owner: an unattended session counts a permission prompt as a refusal.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CHECKS="$HERE/../stack/practices.sh"
[ -f "$CHECKS" ] || exit 0
PAYLOAD="$(cat)"
FILE_PATH="$(jq -r '.tool_input.file_path // empty' <<<"$PAYLOAD" 2>/dev/null || true)"
[ -n "$FILE_PATH" ] || exit 0

# Nearest existing ancestor (a new file may sit in a not-yet-created dir), resolved physically so
# the repo-relative path survives symlinked prefixes such as macOS /var -> /private/var.
d="$(dirname "$FILE_PATH")"
while [ -n "$d" ] && [ "$d" != "/" ] && [ ! -d "$d" ]; do d="$(dirname "$d")"; done
[ -d "$d" ] || exit 0
TOP="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)" || exit 0
git -C "$d" check-ignore -q -- "$FILE_PATH" 2>/dev/null && exit 0
REAL="$(cd "$d" && pwd -P)${FILE_PATH#"$d"}"
REL="${REAL#"$TOP"/}"
# The trailing x keeps the file's final newlines, which $(...) strips; an Edit whose old_string
# ends at one would otherwise match nothing.
OLD_FILE="$(cat -- "$FILE_PATH" 2>/dev/null; printf x)"
OLD_FILE="${OLD_FILE%x}"

FINDINGS="$(jq -c -L "$HERE" --arg old_file "$OLD_FILE" --arg rel "$REL" 'include "guard"; edit_context($old_file; $rel)' \
  <<<"$PAYLOAD" | bash "$CHECKS")" || exit 1
jq -s -L "$HERE" 'include "guard"; answer' <<<"$FINDINGS" || exit 1
