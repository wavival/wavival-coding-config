#!/usr/bin/env bash
# guard_merge_confirmation.sh: git pre-merge-commit hook.
# Every merge is blocked unless the environment has LUMINA_MERGE_CONFIRMED=1.
# It first validates the branch chain with guard_push_chain.sh --merge (stg
# only from dev, main only from stg); the confirmation does not lift that rule.
#
# Merge source, in order: arguments, MERGE_HEAD (a conflicted merge concluded
# with git commit), GIT_REFLOG_ACTION (git merge) and FETCH_HEAD (git pull).
# pre-merge-commit does not see MERGE_HEAD, hence the last two.
#
# Standalone:
#   guard_merge_confirmation.sh                  detects the source as above
#   guard_merge_confirmation.sh <rev>...         validates merging <rev> into the current branch
#   guard_merge_confirmation.sh --confirm-only   only checks the confirmation
# exit 0 allows, exit 1 blocks.

set -u

self_dir() {
  local p="${BASH_SOURCE[0]}" t
  while [ -L "$p" ]; do
    t="$(readlink "$p")"
    case "$t" in
      /*) p="$t" ;;
      *) p="$(dirname "$p")/$t" ;;
    esac
  done
  cd "$(dirname "$p")" && pwd -P
}

detect_sources() {
  local f
  f="$(git rev-parse --git-path MERGE_HEAD 2>/dev/null)"
  if [ -f "$f" ]; then
    cat "$f"
    return
  fi
  case "${GIT_REFLOG_ACTION:-}" in
    'merge '*)
      printf '%s\n' ${GIT_REFLOG_ACTION#merge }
      return
      ;;
    pull*)
      # Lines without "not-for-merge" in the second field are the ones merged.
      f="$(git rev-parse --git-path FETCH_HEAD 2>/dev/null)"
      [ -f "$f" ] && awk -F '\t' '$2 == "" { print $1 }' "$f"
      ;;
  esac
}

confirm_only=0
if [ "${1:-}" = "--confirm-only" ]; then
  confirm_only=1
  shift
fi

if [ "$confirm_only" -eq 0 ] && git rev-parse --git-dir >/dev/null 2>&1; then
  sources=("$@")
  if [ ${#sources[@]} -eq 0 ]; then
    while IFS= read -r s; do
      [ -n "$s" ] && sources+=("$s")
    done < <(detect_sources)
  fi
  target="$(git symbolic-ref --quiet --short HEAD 2>/dev/null)" || target=""
  if [ -n "$target" ] && [ ${#sources[@]} -gt 0 ]; then
    bash "$(self_dir)/guard_push_chain.sh" --merge "$target" "${sources[@]}" || exit 1
  fi
fi

if [ "${LUMINA_MERGE_CONFIRMED:-}" != "1" ]; then
  {
    echo "[guard_merge_confirmation] Merge blocked: explicit confirmation required."
    echo "  If a person confirmed it, rerun the command with LUMINA_MERGE_CONFIRMED=1, for example:"
    echo "    LUMINA_MERGE_CONFIRMED=1 git merge <branch>"
  } >&2
  exit 1
fi

exit 0
