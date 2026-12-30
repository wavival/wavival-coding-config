#!/usr/bin/env bash
# Claude Code Stop hook for the em-dash rule of the agent standard in chat
# replies: when the last reply contains U+2014, Claude is sent back to write
# it again without the character. Once only (stop_hook_active), so a reply
# that quotes the character on purpose can never loop.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
[ "$(jq -r '.stop_hook_active // false' <<<"$input" 2>/dev/null)" = true ] && exit 0

# The reply text: last_assistant_message when Claude Code sends it, otherwise
# the text blocks of the last assistant entry of the transcript.
reply="$(jq -r '.last_assistant_message // empty' <<<"$input" 2>/dev/null)"
if [ -z "$reply" ]; then
  transcript="$(jq -r '.transcript_path // empty' <<<"$input" 2>/dev/null)"
  [ -n "$transcript" ] && [ -f "$transcript" ] || exit 0
  reply="$(tail -n 200 "$transcript" | jq -rs '
    map(select(.type == "assistant")) | last // {}
    | .message.content // []
    | if type == "string" then . else map(select(.type == "text") | .text) | join("\n") end' 2>/dev/null)"
fi
[ -n "$reply" ] || exit 0

if [[ $reply == *$'\xe2\x80\x94'* ]]; then
  printf '{"decision":"block","reason":%s}\n' \
    "$(jq -Rs . <<<"Your last reply contains the em-dash (U+2014), which the agent standard forbids everywhere, chat included. Send the same reply again with a comma, colon, period or parentheses in its place.")"
fi
exit 0
