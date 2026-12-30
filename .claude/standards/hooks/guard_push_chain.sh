#!/usr/bin/env bash
# guard_push_chain.sh: git pre-push hook.
# Promotion chain: dev accepts any branch, stg only from dev and main only
# from stg.
#
# Push: the source must be the required branch (dev:stg, stg:main). When the
# same branch is pushed (stg:stg, main:main), every new non-merge commit must
# already exist in the required branch, local or remote. Deleting stg or main
# is blocked.
# Merge (--merge): what is being merged must already exist in the required
# branch.
#
# As a hook: git passes <remote> <url> and, on stdin, one line per ref:
#   <local ref> <local sha> <remote ref> <remote sha>
# Standalone:
#   guard_push_chain.sh <remote> [<url>] < refs            same format as the hook
#   guard_push_chain.sh --merge <target-branch> <rev>...   validates a merge
# exit 0 allows, exit 1 blocks.

set -u

required_source() {
  case "$1" in
    stg) echo dev ;;
    main) echo stg ;;
    *) return 1 ;;
  esac
}

fail() {
  echo "[guard_push_chain] $1" >&2
  shift
  local line
  for line in "$@"; do echo "  $line" >&2; done
}

# Local and remote refs (refs/remotes/<remote>/<branch>) of a branch.
branch_refs() {
  git for-each-ref --format='%(refname)' "refs/heads/$1" "refs/remotes/" |
    grep -E "^refs/heads/$1\$|^refs/remotes/[^/]+/$1\$"
}

# foreign_commits <sha> <required-branch> [<exclude>...]: non-merge commits
# reachable from <sha> that are neither in the required branch nor excluded.
foreign_commits() {
  local tip="$1" src="$2"
  shift 2
  local src_refs
  src_refs="$(branch_refs "$src")" || return 2
  # shellcheck disable=SC2086
  git rev-list --no-merges "$tip" --not "$@" $src_refs
}

report_foreign() {
  local action="$1" target="$2" src="$3" label="$4" foreign="$5"
  local count
  count="$(printf '%s\n' "$foreign" | wc -l | tr -d ' ')"
  fail "$action rejected: $target only accepts changes that are already in $src." \
    "Source: $label -> target: $target" \
    "$count commit(s) not in $src:"
  printf '%s\n' "$foreign" | head -5 | xargs git log --no-walk --format='    %h %s' >&2
  echo "  Integrate into $src first (PR against $src) and promote from there." >&2
}

check_merge() {
  local target="$1"
  shift
  local src rev sha foreign rc status=0
  src="$(required_source "$target")" || return 0
  if [ -z "$(branch_refs "$src")" ]; then
    fail "Merge rejected: $target only accepts merges from $src, and branch $src does not exist."
    return 1
  fi
  for rev in "$@"; do
    if ! sha="$(git rev-parse --verify --quiet "$rev^{commit}")"; then
      fail "Merge rejected: could not resolve '$rev'."
      status=1
      continue
    fi
    foreign="$(foreign_commits "$sha" "$src" HEAD)"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      fail "Merge rejected: could not analyze '$rev'."
      status=1
    elif [ -n "$foreign" ]; then
      report_foreign "Merge" "$target" "$src" "$rev" "$foreign"
      status=1
    fi
  done
  return "$status"
}

check_push() {
  local remote="${1:-}"
  local zero_re='^0+$'
  local lref lsha rref rsha target src label foreign status=0
  while read -r lref lsha rref rsha; do
    [ -n "$lref" ] || continue
    case "$rref" in
      refs/heads/*) target="${rref#refs/heads/}" ;;
      *) continue ;;
    esac
    src="$(required_source "$target")" || continue
    label="${lref#refs/heads/}"
    # `git push <remote> HEAD:<branch>` arrives as HEAD: it is the current branch.
    if [ "$label" = HEAD ]; then
      label="$(git symbolic-ref --quiet --short HEAD 2>/dev/null)" || label=HEAD
    fi

    if [[ $lsha =~ $zero_re ]]; then
      fail "Push rejected: deleting $target is not allowed."
      status=1
      continue
    fi
    [ "$label" = "$src" ] && continue

    if [ "$label" != "$target" ]; then
      fail "Push rejected: $target only accepts pushes from $src." \
        "Source: $label -> target: $target" \
        "Integrate into $src first and promote with: git push <remote> $src:$target"
      status=1
      continue
    fi

    # Same branch (stg:stg, main:main): allowed if it brings nothing foreign to $src.
    local exclude=()
    if ! [[ $rsha =~ $zero_re ]] && git cat-file -e "$rsha^{commit}" 2>/dev/null; then
      exclude=("$rsha")
    elif [ -n "$remote" ] && git rev-parse --verify --quiet "refs/remotes/$remote/$target" >/dev/null; then
      exclude=("refs/remotes/$remote/$target")
    fi
    if [ -z "$(branch_refs "$src")" ]; then
      fail "Push rejected: $target only accepts pushes from $src, and branch $src does not exist."
      status=1
      continue
    fi
    if ! foreign="$(foreign_commits "$lsha" "$src" ${exclude[@]+"${exclude[@]}"})"; then
      fail "Push rejected: could not analyze $label."
      status=1
    elif [ -n "$foreign" ]; then
      report_foreign "Push" "$target" "$src" "$label" "$foreign"
      status=1
    fi
  done
  return "$status"
}

if [ "${1:-}" = "--merge" ]; then
  [ $# -ge 3 ] || { fail "Usage: guard_push_chain.sh --merge <target-branch> <rev>..."; exit 1; }
  target="$2"
  shift 2
  check_merge "$target" "$@"
  exit $?
fi

check_push "${1:-}"
exit $?
