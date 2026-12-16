#!/usr/bin/env bash
# Restore the Claude Code global config from this repo into ~/.claude/.
#
#   ./restore.sh --dry-run    print what would happen, touch nothing
#   ./restore.sh              apply
#   ./restore.sh --settings   apply, and also replace a settings.json that differs
#
# CLAUDE.md and hooks/ are copied from the committed tree (HEAD), not linked:
# the Claude Code sandbox removes symlinks into its protected paths when a
# sandboxed command ends. skills/<name>/ stay symlinks into this repo.
# ~/.claude/.wavival-coding-config records the clone and the commit copied,
# so hooks/update_config.sh can find the clone and refresh the copies.
#
# settings.json is copied only when missing; one that differs is left alone
# (compare with ./sync-settings.sh) unless --settings is given.
#
# Anything replaced that is not an unmodified earlier copy is moved to
# ~/.claude-dotfiles-backup/<timestamp>/ first, so re-running is safe.
set -euo pipefail

DRY_RUN=0
SETTINGS=0
case "${1:-}" in
  "") ;;
  -n | --dry-run) DRY_RUN=1 ;;
  --settings) SETTINGS=1 ;;
  -h | --help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "unknown argument: $1 (try --dry-run)" >&2; exit 2 ;;
esac

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$REPO/claude"
DEST="$HOME/.claude"
MARKER="$DEST/.wavival-coding-config"
BACKUP="$HOME/.claude-dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

say() { printf '%-7s %s\n' "$1" "$2"; }

act() {
  if ((DRY_RUN)); then return 0; fi
  "$@"
}

backup_existing() {
  local target="$1" rel="${1#"$DEST"/}"
  say backup "$target -> $BACKUP/$rel"
  act mkdir -p "$(dirname "$BACKUP/$rel")"
  act mv "$target" "$BACKUP/$rel"
}

link_item() {
  local src="$1" dest="$2"
  if [[ ! -e "$src" ]]; then
    echo "missing source: $src" >&2
    exit 1
  fi
  if [[ -L "$dest" && "$(readlink -f "$dest")" == "$(readlink -f "$src")" ]]; then
    say ok "$dest"
    return
  fi
  if [[ -e "$dest" || -L "$dest" ]]; then
    backup_existing "$dest"
  fi
  say link "$dest -> $src"
  act mkdir -p "$(dirname "$dest")"
  act ln -s "$src" "$dest"
}

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

HEAD_COMMIT="$(git -C "$REPO" rev-parse HEAD)"
mkdir -p "$STAGE/new"
git -C "$REPO" archive "$HEAD_COMMIT" claude/CLAUDE.md claude/hooks | tar -x -C "$STAGE/new"

# The commit of the previous copy, so an untouched earlier copy is replaced
# without a backup.
PREV_COMMIT=""
if [[ -f "$MARKER" ]]; then
  PREV_COMMIT="$(sed -n 's/^commit=//p' "$MARKER")"
  if [[ -n "$PREV_COMMIT" ]] && git -C "$REPO" cat-file -e "$PREV_COMMIT" 2>/dev/null; then
    mkdir -p "$STAGE/prev"
    git -C "$REPO" archive "$PREV_COMMIT" claude/CLAUDE.md claude/hooks 2>/dev/null | tar -x -C "$STAGE/prev" || PREV_COMMIT=""
  else
    PREV_COMMIT=""
  fi
fi

# Python leaves bytecode next to the hooks it runs; it is not a local change.
same() { diff -rq -x __pycache__ -x '*.pyc' "$1" "$2" >/dev/null 2>&1; }

copy_item() {
  local rel="$1" dest="$2" src="$STAGE/new/claude/$1"
  if [[ -e "$dest" && ! -L "$dest" ]] && same "$src" "$dest"; then
    say ok "$dest (identical copy)"
    return
  fi
  # Staged next to the destination first, so the old copy is only moved aside
  # once the new one is complete: hooks that fire while this runs (the other
  # SessionStart hooks, the first PreToolUse guards) find a directory in
  # place except between the two renames below.
  local staged="$dest.new.$$" old="$dest.old.$$"
  say copy "$src -> $dest"
  act cp -a "$src" "$staged"
  if [[ -L "$dest" ]]; then
    # A link from the old layout: nothing of its own to keep.
    say replace "$dest"
    act rm -f "$dest"
  elif [[ -e "$dest" && -n "$PREV_COMMIT" ]] && same "$STAGE/prev/claude/$rel" "$dest"; then
    say replace "$dest (unmodified copy of ${PREV_COMMIT:0:7})"
    act mv "$dest" "$old"
  elif [[ -e "$dest" ]]; then
    backup_existing "$dest"
  fi
  act mv "$staged" "$dest"
  act rm -rf "$old"
}

# A byte-for-byte copy: the hook commands use a literal $HOME (expanded by the
# shell that runs them) and the permission rules use ~/, so nothing needs to
# be rewritten for this machine.
copy_settings() {
  local src="$SRC/settings.json" dest="$DEST/settings.json"
  if [[ -f "$dest" && ! -L "$dest" ]] && cmp -s "$src" "$dest"; then
    say ok "$dest (identical copy)"
    return
  fi
  if [[ -e "$dest" || -L "$dest" ]]; then
    if ((!SETTINGS)); then
      say keep "$dest (differs from the repo copy; compare with ./sync-settings.sh, apply with --settings)"
      return
    fi
    backup_existing "$dest"
  fi
  say copy "$src -> $dest"
  act install -m 600 "$src" "$dest"
}

if ((DRY_RUN)); then echo "dry-run: nothing will be modified"; fi

act mkdir -p "$DEST" "$DEST/skills"

copy_item CLAUDE.md "$DEST/CLAUDE.md"
copy_item hooks "$DEST/hooks"
say mark "$MARKER (commit ${HEAD_COMMIT:0:7})"
if ((!DRY_RUN)); then
  printf 'repo=%s\ncommit=%s\n' "$REPO" "$HEAD_COMMIT" >"$MARKER"
fi

# Skills are linked one by one: ~/.claude/skills/synced is managed by Claude.
for skill in "$SRC"/skills/*/; do
  link_item "${skill%/}" "$DEST/skills/$(basename "$skill")"
done

copy_settings

if ((DRY_RUN)); then
  echo "dry-run finished"
else
  echo "done. Restart Claude Code. Credentials, history and settings.local.json are not part of this repo."
fi
