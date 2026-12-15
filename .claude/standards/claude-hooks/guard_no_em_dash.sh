#!/usr/bin/env bash
# Claude Code PreToolUse adapter for the em-dash rule of the agent standard
# (Write, Edit, MultiEdit, NotebookEdit and Bash). The rule lives in
# hooks/guard_no_em_dash.sh; this extracts the text the tool would write or
# run and translates the result (exit 1 = deny).
#
# A Bash command is checked too: heredocs, `git commit -m`, `gh pr create
# --body` and `sed` replacements all write text. To search for the character,
# spell it as an escape (`grep -P '\x{2014}'`, `$'\u2014'`).
set -uo pipefail

p="${BASH_SOURCE[0]}"
while [ -L "$p" ]; do
  t="$(readlink "$p")"
  case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
done
LW_SELF_DIR="$(cd "$(dirname "$p")" && pwd -P)"
# shellcheck source=lib/common.sh
. "$LW_SELF_DIR/lib/common.sh"

EXCLUDED_DIR="${HOME:-}/Projects/fluidattacks"

lw_read_input
case "$LW_CWD" in "$EXCLUDED_DIR" | "$EXCLUDED_DIR"/*) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0
LW_HOOKS="$(lw_hooks_dir)" || exit 0

text="$(jq -r '
  .tool_input
  | [.command, .content, .new_string, .new_source, (.edits // [] | .[].new_string)]
  | map(select(type == "string"))
  | join("\n")' <<<"$LW_INPUT" 2>/dev/null)" || exit 0
[ -n "$text" ] || exit 0

if ! out="$(printf '%s\n' "$text" | bash "$LW_HOOKS/guard_no_em_dash.sh" --stdin 2>&1)"; then
  lw_decide deny "$out (To search for the character, spell it as an escape, such as grep -P '\\x{2014}'.)"
fi
exit 0
