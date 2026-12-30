#!/usr/bin/env bash
# Claude Code PreToolUse/Bash adapter for `git commit`.
# The rule lives in hooks/guard_protected_commit.sh; this only locates the repo
# the commit lands in and translates the result (exit 1 = deny).
set -uo pipefail

p="${BASH_SOURCE[0]}"
while [ -L "$p" ]; do
  t="$(readlink "$p")"
  case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
done
LW_SELF_DIR="$(cd "$(dirname "$p")" && pwd -P)"
# shellcheck source=lib/common.sh
. "$LW_SELF_DIR/lib/common.sh"

lw_read_input
lw_mentions "$LW_NET_COMMIT" || exit 0
lw_prepare "git commit"
lw_parse

found=0
for i in "${!LW_ACTION_KIND[@]}"; do
  [ "${LW_ACTION_KIND[i]}" = commit ] || continue
  found=1
  dir="${LW_ACTION_DIR[i]}"
  conf="${LW_ACTION_CONF[i]}"
  if [ -z "$dir" ] || lw_moved_before "$i"; then
    lw_want_ask "Cannot tell which branch this git commit lands on without running it. Confirm it is not dev, stg or main."
    continue
  fi
  lw_run "$dir" "$conf" guard_protected_commit.sh
  lw_verdict $? "git commit"
  [ "$conf" != 1 ] || lw_want_ask "$LW_CONF_ASK"
done

[ "$found" = 1 ] || lw_want_ask "The command mentions git commit but could not be parsed. Confirm the branch is not dev, stg or main."
lw_finish
