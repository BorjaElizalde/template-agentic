#!/usr/bin/env bash
# The gate's stand-in for a stack's practice checks: it answers by the lines the edit adds.
EDIT="$(cat)"
ADDED="$(jq -r '.added[].line' <<<"$EDIT")" || exit
while IFS= read -r line; do
  case "$line" in
    *STOP*) echo '{"level": "stop", "text": "stopped"}' ;;
    *REMIND*) echo '{"level": "remind", "text": "reminded"}' ;;
    *CONTEXT*) jq -c '{level: "remind", text: tojson}' <<<"$EDIT" ;;
    *NOTJSON*) echo 'not json' ;;
    *FAIL*) exit 2 ;;
  esac
done <<<"$ADDED"
