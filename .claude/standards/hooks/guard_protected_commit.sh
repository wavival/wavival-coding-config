#!/usr/bin/env bash
# guard_protected_commit.sh: git pre-commit hook.
# Blocks direct commits on dev, stg and main, and added lines with the
# em-dash (guard_no_em_dash.sh). Concluding a conflicted merge
# (MERGE_HEAD exists) is not a direct commit: it is delegated to
# guard_merge_confirmation.sh.
#
# Standalone: run inside the repo. exit 0 allows, exit 1 blocks.

set -u

PROTECTED='dev stg main'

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

git rev-parse --git-dir >/dev/null 2>&1 || exit 0

if [ -f "$(git rev-parse --git-path MERGE_HEAD)" ]; then
  exec bash "$(self_dir)/guard_merge_confirmation.sh"
fi

# The em-dash rule of the agent standard, on the lines this commit adds.
bash "$(self_dir)/guard_no_em_dash.sh" --staged || exit 1

# symbolic-ref also resolves the branch before the first commit; with a
# detached HEAD the commit does not land on any branch.
branch="$(git symbolic-ref --quiet --short HEAD 2>/dev/null)" || exit 0

for p in $PROTECTED; do
  if [ "$branch" = "$p" ]; then
    {
      echo "[guard_protected_commit] Commit rejected: '$branch' does not accept direct commits."
      echo "  Create a branch from dev (git switch -c <type>/<description> dev) and open a PR."
    } >&2
    exit 1
  fi
done

exit 0
