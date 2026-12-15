#!/usr/bin/env bash
# PreToolUse/Bash guard: nothing that gets committed may contain the em-dash
# (U+2014). A `git commit` is denied when
#   - a line the commit adds contains it (removed and context lines do not count),
#   - or the commit message contains it (every -m, -F <file>, -F - <<EOF).
# The reason names the file and line (`commit message` for the message).
#
# "Lines the commit adds" is what the commit would record, worked out before it
# runs: the staged diff; plus tracked changes for `-a`; plus what an earlier
# `git add` in the same command would stage (whole tree for -A/-u/., only the
# named paths otherwise, untracked files included unless -u); plus the named
# paths of `git commit <paths>`. Concluding a merge (MERGE_HEAD exists), a
# staged line counts only when it is new against both parents. Content that the same command creates before
# committing is not on disk yet and cannot be seen: that is a gap of this hook.
#
# Ask when the directory of a commit cannot be resolved statically (the diff
# cannot be read), or the command cannot be tokenized. The native commit-msg
# hook repeats the message check for commits made outside Claude Code.
#
# Independent from guard_commit_format.sh (message format) and
# guard_protected_commit.sh (branch). Any deny wins over ask. No escape hatch.
set -uo pipefail

# shellcheck source=lib/hook_common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/hook_common.sh"
emdash_py="$HOOK_LIB/emdash.py"

MAX_HITS=8

hook_read_input
[ -z "$cmd" ] && exit 0
[[ $cmd == *git* && $cmd == *commit* ]] || exit 0

if ! json=$(hook_calls) || [ "$(jq -r '.ok' <<<"$json" 2>/dev/null)" != true ]; then
  hook_decide ask "Could not parse this command (python3 missing, or unbalanced quotes) and it mentions a git commit. Confirm nothing committed contains an em-dash (U+2014)."
  exit 0
fi

hits=()
asks=()

# GOPTS holds the `-c key=value` words of the git call being judged, so a diff
# runs with the same configuration the commit would.
GOPTS=()

# Diff of $1 (a directory), limited to whatever pathspecs follow.
scan_diff() {
  local dir=$1
  shift
  git "${GOPTS[@]}" -c core.quotepath=off -C "$dir" diff --no-color --no-ext-diff --no-textconv \
    -U0 --src-prefix=a/ --dst-prefix=b/ "$@" 2>/dev/null | python3 "$emdash_py" diff
}

# Untracked files of $1 that would be added, limited to whatever pathspecs follow.
scan_untracked() {
  local dir=$1
  shift
  git "${GOPTS[@]}" -C "$dir" ls-files -z --others --exclude-standard "$@" 2>/dev/null \
    | python3 "$emdash_py" files "$dir"
}

collect() { # append every output line to hits
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && hits+=("$line")
  done
}

while IFS= read -r call; do
  dir=$(jq -r '.dir // ""' <<<"$call")
  if [ -z "$dir" ]; then
    asks+=("a git commit runs in a directory that cannot be resolved statically, so its staged diff cannot be checked for em-dashes (U+2014)")
    continue
  fi
  git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || continue

  mapfile -t GOPTS < <(jq -r '.gopts[]?' <<<"$call")

  # 1. The message. `-m` values can span lines, so read them by index.
  count=$(jq -r '.messages | length' <<<"$call")
  for ((m = 0; m < count; m++)); do
    collect < <(jq -j ".messages[$m]" <<<"$call" | python3 "$emdash_py" text "commit message")
  done

  file=$(jq -r '.message_file // ""' <<<"$call")
  if [ "$file" = "-" ]; then
    hd_count=$(jq -r '.heredocs | length' <<<"$call")
    for ((m = 0; m < hd_count; m++)); do
      collect < <(jq -j ".heredocs[$m]" <<<"$call" | python3 "$emdash_py" text "commit message")
    done
  elif [ -n "$file" ]; then
    case $file in
      /*) path=$file ;;
      *) path=$dir/$file ;;
    esac
    [ -r "$path" ] && collect < <(python3 "$emdash_py" text "commit message" <"$path")
  fi
  # `-m $(cat <<EOF ...)` unquoted: the text lives in a heredoc body.
  if jq -e '.messages | any(test("[$`]"))' <<<"$call" >/dev/null 2>&1; then
    hd_count=$(jq -r '.heredocs | length' <<<"$call")
    for ((m = 0; m < hd_count; m++)); do
      collect < <(jq -j ".heredocs[$m]" <<<"$call" | python3 "$emdash_py" text "commit message")
    done
  fi

  # 2. What the commit adds. Concluding a merge, a line counts only when it
  # is new against both parents; otherwise every line the merged branch
  # brings in would look added.
  merge_head=$(git -C "$dir" rev-parse -q --verify MERGE_HEAD 2>/dev/null || true)
  if [ -n "$merge_head" ]; then
    collect < <(comm -12 <(scan_diff "$dir" --cached | sort) <(scan_diff "$dir" --cached "$merge_head" | sort))
  else
    collect < <(scan_diff "$dir" --cached)
  fi
  if [ "$(jq -r '.all' <<<"$call")" = true ]; then
    collect < <(scan_diff "$dir")
  fi
  mapfile -t cpaths < <(jq -r '.paths[]?' <<<"$call")
  if [ "${#cpaths[@]}" -gt 0 ]; then
    collect < <(scan_diff "$dir" --cached -- "${cpaths[@]}")
    collect < <(scan_diff "$dir" -- "${cpaths[@]}")
  fi

  # 3. What an earlier `git add` in the same command would stage.
  while IFS= read -r add; do
    [ "$(jq -r '.dry' <<<"$add")" = true ] && continue
    adir=$(jq -r '.dir // ""' <<<"$add")
    if [ -z "$adir" ]; then
      asks+=("a git add in this command runs in a directory that cannot be resolved statically, so what it stages cannot be checked for em-dashes (U+2014)")
      continue
    fi
    mapfile -t GOPTS < <(jq -r '.gopts[]?' <<<"$add")
    mapfile -t apaths < <(jq -r '.paths[]?' <<<"$add")
    tracked_only=$(jq -r '.tracked_only' <<<"$add")
    if [ "${#apaths[@]}" -gt 0 ]; then
      collect < <(scan_diff "$adir" -- "${apaths[@]}")
      [ "$tracked_only" = true ] || collect < <(scan_untracked "$adir" -- "${apaths[@]}")
    elif [ "$(jq -r '.whole' <<<"$add")" = true ]; then
      collect < <(scan_diff "$adir")
      [ "$tracked_only" = true ] || collect < <(scan_untracked "$adir")
    fi
  done < <(jq -c '.prior_adds[]?' <<<"$call")
done < <(jq -c '.calls[] | select(.tool == "git" and .sub == "commit")' <<<"$json")

if [ "${#hits[@]}" -gt 0 ]; then
  mapfile -t unique < <(printf '%s\n' "${hits[@]}" | awk '!seen[$0]++')
  shown=$(printf '%s\n' "${unique[@]:0:$MAX_HITS}" | paste -sd ';' | sed 's/;/; /g')
  extra=""
  [ "${#unique[@]}" -gt "$MAX_HITS" ] && extra=" (and $((${#unique[@]} - MAX_HITS)) more)"
  hook_decide deny "The em-dash (U+2014) is banned in everything that gets committed, and this commit contains it at: ${shown}${extra}. Replace it with a comma, colon, period or parentheses."
  exit 0
fi

if [ "${#asks[@]}" -gt 0 ]; then
  hook_decide ask "${asks[0]}. Confirm nothing committed contains an em-dash (U+2014)."
fi
exit 0
