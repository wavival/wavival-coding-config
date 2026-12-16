#!/usr/bin/env bash
# Test harness for restore.sh: a throwaway repo laid out like this one, and a
# throwaway HOME, so the real ~/.claude is never touched.
set -uo pipefail

TESTS="$(cd "$(dirname "$0")" && pwd)"
SRC="${TESTS%/claude/hooks/tests}/restore.sh"
pass=0
fail=0

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
git config --global user.name Test
git config --global user.email t@example.com
git config --global init.defaultBranch main

R="$T/repo"
mkdir -p "$R/claude/hooks/lib" "$R/claude/skills/demo"
cp "$SRC" "$R/restore.sh"
echo "instructions v1" >"$R/claude/CLAUDE.md"
printf '#!/usr/bin/env bash\necho hook\n' >"$R/claude/hooks/demo.sh"
chmod +x "$R/claude/hooks/demo.sh"
echo "lib" >"$R/claude/hooks/lib/common.sh"
echo '{"a": 1}' >"$R/claude/settings.json"
echo "skill" >"$R/claude/skills/demo/SKILL.md"
git -C "$R" init -q
git -C "$R" add -A
git -C "$R" commit -q -m "chore(config): v1"

export HOME="$T/home"
mkdir -p "$HOME"
C="$HOME/.claude"
backups() { find "$HOME/.claude-dotfiles-backup" -mindepth 2 -maxdepth 2 2>/dev/null | wc -l; }
check() { # name expected actual
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (expected $2, got $3)"; fi
}
is() { [ "$@" ] && echo 1 || echo 0; }

bash "$R/restore.sh" --dry-run >/dev/null
check "dry run touches nothing" 0 "$(is -e "$C")"

bash "$R/restore.sh" >/dev/null
check "CLAUDE.md is a regular file" 1 "$(is -f "$C/CLAUDE.md" -a ! -L "$C/CLAUDE.md")"
check "hooks is a regular directory" 1 "$(is -d "$C/hooks" -a ! -L "$C/hooks")"
check "hook keeps its exec bit" 1 "$(is -x "$C/hooks/demo.sh")"
check "marker records the clone" 1 "$(grep -cx "repo=$R" "$C/.wavival-coding-config")"
check "skills stay symlinks" 1 "$(is -L "$C/skills/demo")"
check "settings.json copied when missing" 1 "$(is -f "$C/settings.json")"

mkdir -p "$C/hooks/lib/__pycache__"
echo x >"$C/hooks/lib/__pycache__/common.cpython-313.pyc"
out=$(bash "$R/restore.sh")
check "re-run leaves CLAUDE.md, hooks and settings alone" 3 "$(grep -c 'identical copy' <<<"$out")"
check "bytecode is not a local change" 0 "$(backups)"

echo "instructions v2" >"$R/claude/CLAUDE.md"
git -C "$R" commit -q -am "chore(config): v2"
out=$(bash "$R/restore.sh")
check "new commit replaces an untouched copy" 1 "$(grep -c 'unmodified copy' <<<"$out")"
check "untouched copy needs no backup" 0 "$(backups)"
check "copy follows the commit" "instructions v2" "$(cat "$C/CLAUDE.md")"

echo "local edit" >>"$C/CLAUDE.md"
echo "instructions v3" >"$R/claude/CLAUDE.md"
git -C "$R" commit -q -am "chore(config): v3"
bash "$R/restore.sh" >/dev/null
check "local edit is backed up" 1 "$(backups)"
check "local edit is replaced" "instructions v3" "$(cat "$C/CLAUDE.md")"

rm -rf "$C/CLAUDE.md" "$C/hooks"
ln -s "$R/claude/CLAUDE.md" "$C/CLAUDE.md"
ln -s "$R/claude/hooks" "$C/hooks"
before=$(backups)
bash "$R/restore.sh" >/dev/null
check "old symlink layout becomes copies" 1 "$(is -f "$C/CLAUDE.md" -a ! -L "$C/CLAUDE.md" -a ! -L "$C/hooks")"
check "old symlinks need no backup" "$before" "$(backups)"

echo '{"a": 2}' >"$C/settings.json"
out=$(bash "$R/restore.sh")
check "differing settings.json is kept" '{"a": 2}' "$(cat "$C/settings.json")"
check "differing settings.json is reported" 1 "$(grep -c '^keep' <<<"$out")"
bash "$R/restore.sh" --settings >/dev/null
check "--settings replaces it" '{"a": 1}' "$(cat "$C/settings.json")"

# A hook that fires while restore.sh runs must still find ~/.claude/hooks:
# a cp shim records whether it exists while the new copy is being written.
mkdir -p "$T/bin"
cat >"$T/bin/cp" <<SHIM
#!/usr/bin/env bash
[ -e "$C/hooks/demo.sh" ] && echo present >>"$T/during-copy" || echo missing >>"$T/during-copy"
exec /bin/cp "\$@"
SHIM
chmod +x "$T/bin/cp"
printf '#!/usr/bin/env bash\necho hook v2\n' >"$R/claude/hooks/demo.sh"
git -C "$R" commit -q -am "chore(config): hooks v2"
PATH="$T/bin:$PATH" bash "$R/restore.sh" >/dev/null
check "hooks stay in place while the new copy is written" 0 "$(grep -c missing "$T/during-copy")"
check "hooks are replaced" 1 "$(grep -c 'hook v2' "$C/hooks/demo.sh")"
check "no staged or retired copy is left" 0 "$(find "$C" -maxdepth 1 -name 'hooks.*' | wc -l)"

echo "restore: $pass passed, $fail failed"
[ "$fail" = 0 ]
