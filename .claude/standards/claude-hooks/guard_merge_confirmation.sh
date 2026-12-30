#!/usr/bin/env bash
# Claude Code PreToolUse/Bash adapter for `git merge` and `gh pr merge`.
# The rule lives in hooks/guard_merge_confirmation.sh (branch chain and
# LUMINA_MERGE_CONFIRMED=1).
#
# If the script fails: deny. If it passes, it is because the command itself set
# LUMINA_MERGE_CONFIRMED=1, and an agent cannot confirm its own merge: ask, so
# the confirmation comes from a person.
# gh pr merge only goes through the confirmation; its base branch is validated
# by validate-pr-base.yml in CI.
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
lw_mentions "$LW_NET_MERGE" || lw_mentions "$LW_NET_GH_MERGE" || exit 0
lw_prepare "merge"
lw_parse

# merge_plan <dir> <args...>: sets PLAN_MODE (skip|continue|check) and
# PLAN_SOURCES to what the merge would integrate. Fails if something cannot be
# resolved.
merge_plan() {
  local dir="$1" skip_next=0 a
  shift
  PLAN_MODE=check
  PLAN_SOURCES=()
  for a in "$@"; do
    if [ "$skip_next" = 1 ]; then
      skip_next=0
      continue
    fi
    case "$a" in
      --abort | --quit) PLAN_MODE=skip ;;
      --continue) PLAN_MODE=continue ;;
      -m | -F | -s | -X | --message | --file | --strategy | --strategy-option | --into-name) skip_next=1 ;;
      -*) ;;
      *) PLAN_SOURCES+=("$a") ;;
    esac
  done
  [ "$PLAN_MODE" = check ] || return 0
  if [ ${#PLAN_SOURCES[@]} -eq 0 ]; then
    git -C "$dir" rev-parse --verify --quiet '@{upstream}' >/dev/null && PLAN_SOURCES=('@{upstream}')
    return 0
  fi
  for a in "${PLAN_SOURCES[@]}"; do
    git -C "$dir" rev-parse --verify --quiet "$a^{commit}" >/dev/null || return 1
  done
}

found=0
for i in "${!LW_ACTION_KIND[@]}"; do
  kind="${LW_ACTION_KIND[i]}"
  dir="${LW_ACTION_DIR[i]}"
  conf="${LW_ACTION_CONF[i]}"
  case "$kind" in
    ghmerge)
      found=1
      lw_run "${dir:-$LW_CWD}" "$conf" guard_merge_confirmation.sh --confirm-only
      ;;
    merge)
      found=1
      if [ -z "$dir" ] || lw_moved_before "$i"; then
        lw_want_ask "Cannot tell which branch this git merge runs on without running it; confirm it manually."
        continue
      fi
      lw_args "$i"
      if ! merge_plan "$dir" ${LW_ARGV[@]+"${LW_ARGV[@]}"}; then
        lw_want_ask "Cannot resolve what this git merge integrates; confirm it manually."
        continue
      fi
      case "$PLAN_MODE" in
        skip) continue ;;
        continue) lw_run "$dir" "$conf" guard_merge_confirmation.sh ;;
        *)
          if [ ${#PLAN_SOURCES[@]} -gt 0 ]; then
            lw_run "$dir" "$conf" guard_merge_confirmation.sh "${PLAN_SOURCES[@]}"
          else
            lw_run "$dir" "$conf" guard_merge_confirmation.sh --confirm-only
          fi
          ;;
      esac
      ;;
    *) continue ;;
  esac
  rc=$?
  lw_verdict "$rc" "$kind"
  lw_want_ask "$LW_CONF_ASK"
done

[ "$found" = 1 ] || lw_want_ask "The command mentions a merge but could not be parsed; confirm it manually."
lw_finish
