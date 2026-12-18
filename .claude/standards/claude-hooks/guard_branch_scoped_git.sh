#!/usr/bin/env bash
# Claude Code PreToolUse/Bash guard for git commands that move or reshape the
# working tree, plus the adapter for `git push`.
#
# Working tree rules. They are this hook's own logic, because git has no
# native hook for stash, checkout, reset, branch or worktree. The answer is
# always "ask", never "deny": these are legitimate commands, they just must not
# run without a person seeing which branch they land on.
#   - git stash, except list and show
#   - git checkout / switch that changes branch
#   - git reset --hard / --merge / --keep
#   - git branch -d / -D and git worktree remove
#   - a new branch while other worktrees are active, or not started from dev
#     (only in repos that have a dev branch)
#   - git commit while other worktrees are active
#
# Push rule: it lives in hooks/guard_push_chain.sh. This computes, without
# running the push, which refs it would send (same format as pre-push stdin)
# and translates the result (exit 1 = deny). If what it pushes cannot be
# known: ask.
#
# Repos under $HOME/Projects/fluidattacks follow their own conventions and are
# always out of scope.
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

excluded() {
  case "$1" in "$EXCLUDED_DIR" | "$EXCLUDED_DIR"/*) return 0 ;; esac
  return 1
}

lw_read_input
excluded "$LW_CWD" && exit 0
lw_mentions "$LW_NET_BRANCH_SCOPED" || exit 0
lw_require_parsed "git command"
lw_parse

# other_worktrees <dir>: every worktree as " - <path> <branch>" when the repo
# has more than one, nothing otherwise.
other_worktrees() {
  local list
  list="$(git -C "$1" worktree list 2>/dev/null)" || return 0
  [ "$(printf '%s\n' "$list" | wc -l)" -gt 1 ] || return 0
  printf '%s\n' "$list" | awk '{ print " - " $1, $NF }' | tr '\n' ' '
}

# Only repos that follow the dev -> stg -> main flow (a dev branch exists) get
# the start point rule; repos with another convention never see it.
repo_has_dev() {
  git -C "$1" show-ref --verify --quiet refs/heads/dev ||
    git -C "$1" show-ref --verify --quiet refs/remotes/origin/dev
}

# new_branch <i> <name> <start-point> <label>: rules for creating a branch.
new_branch() {
  local i="$1" name="$2" start="$3" label="$4" dir="${LW_ACTION_DIR[$1]}" wts cur
  [ -n "$name" ] || return 0
  if [ -z "$dir" ]; then
    lw_want_ask "Cannot tell which repository $label runs in without running it. Confirm there is no other active worktree for this task and that the branch starts from dev."
    return 0
  fi
  # An existing worktree for another task must stop this, not be left to
  # memory. Whether it really is a different task is still for the person
  # answering the prompt.
  wts="$(other_worktrees "$dir")"
  [ -z "$wts" ] ||
    lw_want_ask "There are other active worktree(s) in this repo before creating '$name':$wts Confirm this new branch is not for the same task already in progress there, and that you are not mixing different goals."

  repo_has_dev "$dir" || return 0
  if [ -n "$start" ]; then
    case "$start" in
      dev | */dev) ;;
      *) lw_want_ask "$label starts from '$start', not from dev. Every new branch must be created from dev (never from stg or main)." ;;
    esac
  elif lw_moved_before "$i"; then
    lw_want_ask "$label gives no start point and the command changes branch before it, so the start point is only known when it runs. Every new branch must be created from dev."
  else
    cur="$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || cur=HEAD
    [ "$cur" = dev ] ||
      lw_want_ask "$label gives no start point and the current branch is '$cur', not dev. Every new branch must be created from dev."
  fi
}

# checkout / switch: creating a branch (-b/-c) is the rule working as
# intended, and `--` restores files, not the branch.
on_switch() {
  local i="$1" verb="$2" first name start="" a
  shift 2
  first="${1:-}"
  [ -n "$first" ] || return 0
  case "$first" in
    -b | -B | -c | -C | --create | --force-create)
      name="${2:-}"
      [ $# -lt 2 ] || shift 2
      for a in "$@"; do
        case "$a" in -*) ;; *) start="$a" && break ;; esac
      done
      new_branch "$i" "$name" "$start" "git $verb $first $name"
      ;;
    --) ;;
    *) lw_want_ask "git $verb $first: changes branch and carries the uncommitted changes of the current tree. Confirm you are not leaving another task's work half done." ;;
  esac
}

on_branch() {
  local i="$1" a create=1 pos=()
  shift
  for a in "$@"; do
    case "$a" in
      --delete | -[!-]*)
        case "$a" in
          --delete | -*[dD]*)
            lw_want_ask "git branch delete: confirm the branch is merged and is not the branch of another task in progress."
            return 0
            ;;
          -f | -t | -q) ;;
          *) create=0 ;;
        esac
        ;;
      --force | --track | --track=* | --no-track | --quiet | --create-reflog | --recurse-submodules) ;;
      -*) create=0 ;;
      *) pos+=("$a") ;;
    esac
  done
  [ "$create" = 1 ] && [ ${#pos[@]} -gt 0 ] || return 0
  new_branch "$i" "${pos[0]}" "${pos[1]:-}" "git branch ${pos[0]}"
}

on_worktree() {
  local i="$1" sub="${2:-}" name="" skip="" a pos=()
  [ $# -lt 2 ] || shift 2
  case "$sub" in
    remove)
      lw_want_ask "git worktree remove: deletes a working tree that may hold another task's uncommitted changes."
      ;;
    add)
      for a in "$@"; do
        case "$skip" in
          name) name="$a" skip="" && continue ;;
          value) skip="" && continue ;;
        esac
        case "$a" in
          -b | -B) skip=name ;;
          --reason) skip=value ;;
          -*) ;;
          *) pos+=("$a") ;;
        esac
      done
      new_branch "$i" "$name" "${pos[1]:-}" "git worktree add -b $name"
      ;;
  esac
}

on_commit() {
  local dir="${LW_ACTION_DIR[$1]}" wts
  if [ -z "$dir" ]; then
    lw_want_ask "Cannot tell which repository this git commit runs in without running it. Check it does not collide with work in other active worktrees."
    return 0
  fi
  # Mechanical collision reminder: it does not replace judging whether the
  # work collides (same file, same target branch), it makes sure the warning
  # always shows up when another worktree is active.
  wts="$(other_worktrees "$dir")"
  [ -z "$wts" ] ||
    lw_want_ask "Before committing: there are other active worktree(s) in this repo:$wts Check that what you are about to commit does not collide (same file, same target branch) with that work before continuing."
}

# push_plan <dir> <args...>: sets PLAN_REMOTE and PLAN_LINES to what git
# would pass to pre-push. Fails if the target cannot be known without running.
push_plan() {
  local dir="$1"
  shift
  local all=0 del=0 remote="" repo_opt="" t cur up spec src dst lref lsha rsha b
  local pos=() specs=() lines=()
  while [ $# -gt 0 ]; do
    t="$1"
    shift
    case "$t" in
      --all | --branches) all=1 ;;
      --mirror) return 1 ;;
      -d | --delete) del=1 ;;
      --repo=*) repo_opt="${t#--repo=}" ;;
      --repo | -o | --push-option | --receive-pack | --exec)
        [ $# -gt 0 ] || break
        [ "$t" = --repo ] && repo_opt="$1"
        shift
        ;;
      --)
        pos+=("$@")
        break
        ;;
      -*) ;;
      *) pos+=("$t") ;;
    esac
  done

  cur="$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null)" || cur=""
  if [ ${#pos[@]} -gt 0 ]; then
    remote="${pos[0]}"
    specs=("${pos[@]:1}")
  else
    remote="$repo_opt"
  fi
  if [ -z "$remote" ]; then
    remote="$(git -C "$dir" config --get "branch.$cur.pushRemote" ||
      git -C "$dir" config --get remote.pushDefault ||
      git -C "$dir" config --get "branch.$cur.remote" ||
      echo origin)"
  fi
  case "$remote" in *'$'* | *'`'*) return 1 ;; esac
  PLAN_REMOTE="$remote"

  if [ ${#specs[@]} -eq 0 ]; then
    if [ "$all" = 1 ]; then
      while IFS= read -r b; do specs+=("$b"); done < <(git -C "$dir" for-each-ref --format='%(refname:short)' refs/heads/)
    elif [ -n "$cur" ]; then
      if up="$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name "$cur@{push}" 2>/dev/null)"; then
        specs=("$cur:${up#*/}")
      else
        specs=("$cur")
      fi
    fi
  fi

  for spec in ${specs[@]+"${specs[@]}"}; do
    spec="${spec#+}"
    case "$spec" in *'$'* | *'`'* | *'*'*) return 1 ;; esac
    if [ "$del" = 1 ]; then
      src=""
      dst="$spec"
    elif [[ $spec == *:* ]]; then
      src="${spec%%:*}"
      dst="${spec#*:}"
    else
      src="$spec"
      dst="$spec"
      if [ "$src" = HEAD ]; then
        [ -n "$cur" ] || return 1
        dst="$cur"
      fi
    fi
    case "$dst" in
      refs/heads/*) dst="${dst#refs/heads/}" ;;
      refs/* | '') continue ;;
    esac
    # A tag pushed by name is not a branch.
    if [ "$src" = "$dst" ] &&
      ! git -C "$dir" show-ref --verify --quiet "refs/heads/$src" &&
      git -C "$dir" show-ref --verify --quiet "refs/tags/$src"; then
      continue
    fi
    rsha="$(git -C "$dir" rev-parse --verify --quiet "refs/remotes/$remote/$dst")" || rsha="$LW_ZERO"
    if [ -z "$src" ]; then
      lines+=("(delete) $LW_ZERO refs/heads/$dst $rsha")
      continue
    fi
    lsha="$(git -C "$dir" rev-parse --verify --quiet "$src^{commit}")" || return 1
    if [ "$src" = HEAD ]; then
      lref="refs/heads/$cur"
      [ -n "$cur" ] || lref=HEAD
    elif git -C "$dir" show-ref --verify --quiet "refs/heads/$src"; then
      lref="refs/heads/$src"
    else
      lref="$src"
    fi
    lines+=("$lref $lsha refs/heads/$dst $rsha")
  done
  PLAN_LINES="$(printf '%s\n' ${lines[@]+"${lines[@]}"})"
}

on_push() {
  local i="$1" dir="${LW_ACTION_DIR[$1]}"
  if [ -z "$dir" ] || lw_moved_before "$i"; then
    lw_want_ask "Cannot tell what this git push sends without running it; confirm it follows dev -> stg -> main."
    return 0
  fi
  lw_args "$i"
  if ! push_plan "$dir" ${LW_ARGV[@]+"${LW_ARGV[@]}"}; then
    lw_want_ask "Cannot tell which refs this git push sends without running it; confirm it follows dev -> stg -> main."
    return 0
  fi
  [ -n "$PLAN_LINES" ] || return 0
  lw_require_hooks "git push"
  lw_run "$dir" 0 guard_push_chain.sh "$PLAN_REMOTE" <<<"$PLAN_LINES"
  lw_verdict $? "git push"
}

pushes=0
for i in "${!LW_ACTION_KIND[@]}"; do
  kind="${LW_ACTION_KIND[i]}"
  dir="${LW_ACTION_DIR[i]}"
  [ "$kind" != push ] || pushes=1
  if [ -n "$dir" ] && excluded "$dir"; then continue; fi
  lw_args "$i"
  set -- ${LW_ARGV[@]+"${LW_ARGV[@]}"}
  case "$kind" in
    stash)
      case "${1:-push}" in
        list | show) ;;
        *) lw_want_ask "git stash ${1:-push}: moves the working tree. Confirm you are on THIS task's branch and not on another task's. If two tasks block each other, stop and ask instead of untangling it." ;;
      esac
      ;;
    checkout | switch) on_switch "$i" "$kind" "$@" ;;
    reset)
      for a in "$@"; do
        case "$a" in
          --hard | --merge | --keep)
            lw_want_ask "git reset $a: discards uncommitted changes from the tree. Uncommitted work is not in the reflog: once lost, it is gone."
            break
            ;;
        esac
      done
      ;;
    branch) on_branch "$i" "$@" ;;
    worktree) on_worktree "$i" "$@" ;;
    commit) on_commit "$i" ;;
    push) on_push "$i" ;;
  esac
done

if [ "$pushes" = 0 ] && lw_mentions "$LW_NET_PUSH"; then
  lw_want_ask "The command mentions git push but could not be parsed; confirm it follows dev -> stg -> main."
fi
lw_finish
