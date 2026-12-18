#!/usr/bin/env bash
# guard_no_em_dash.sh: the "never use the em-dash (U+2014)" rule of the agent
# standard, for added text only, so files written before the rule do not block
# unrelated changes.
#
# Usage:
#   guard_no_em_dash.sh --staged          lines added in the index (pre-commit)
#   guard_no_em_dash.sh --range A..B      lines added between two commits (CI)
#   guard_no_em_dash.sh --stdin           any text on standard input
#
# exit 0 allows, exit 1 blocks and lists where the character is.
# The character is built at run time, so this file never contains it.

set -u

DASH="$(printf '\342\200\224')"

added_lines() {
  # file:line:text for every added line of a unified diff with -U0.
  awk -v dash="$DASH" '
    /^\+\+\+ / { file = substr($0, 5); sub(/^b\//, "", file); next }
    /^@@ / {
      split($3, a, ",")
      line = substr(a[1], 2) + 0
      next
    }
    /^\+/ {
      if (index($0, dash)) print file ":" line ": " substr($0, 2)
      line++
      next
    }
  '
}

report() {
  local hits="$1" where="$2"
  [ -n "$hits" ] || exit 0
  printf '[standards] The em-dash (U+2014) is not allowed anywhere (agent standard). Found in %s:\n' "$where" >&2
  printf '%s\n' "$hits" | head -20 | sed 's/^/  /' >&2
  printf 'Use a comma, colon, period or parentheses instead.\n' >&2
  exit 1
}

case "${1:-}" in
  --staged)
    git rev-parse --git-dir >/dev/null 2>&1 || exit 0
    report "$(git diff --cached --no-color --no-ext-diff -U0 --diff-filter=ACMR | added_lines)" "the staged changes"
    ;;
  --range)
    [ -n "${2:-}" ] || { echo "Usage: $0 --range A..B" >&2; exit 2; }
    report "$(git diff --no-color --no-ext-diff -U0 --diff-filter=ACMR "$2" | added_lines)" "the changes of $2"
    ;;
  --stdin)
    report "$(grep -n -F -- "$DASH" || true)" "the text"
    ;;
  *)
    echo "Usage: $0 --staged | --range A..B | --stdin" >&2
    exit 2
    ;;
esac
