#!/usr/bin/env bash
# Test harness for ~/.claude/hooks/guard_no_emdash.sh.
# The em-dash is built from its UTF-8 bytes: this file never contains it.
set -uo pipefail

HOOK="$(cd "$(dirname "$0")/.." && pwd)/guard_no_emdash.sh"
EM=$(printf '\xe2\x80\x94')
pass=0
fail=0

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
R="$T/repo"

check() { # expect label got
  if [ "$1" = "$3" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL [%s] expected=%s got=%s\n' "$2" "$1" "$3"
  fi
}

decision() { # payload -> none|ask|deny|BAD
  local out
  out=$(printf '%s' "$1" | bash "$HOOK" 2>/dev/null) || { echo BAD; return; }
  [ -z "$out" ] && { echo none; return; }
  jq -r '.hookSpecificOutput.permissionDecision // "BAD"' <<<"$out" 2>/dev/null || echo BAD
}

payload() { jq -nc --arg c "$1" --arg d "${2:-$R}" '{tool_input:{command:$c},cwd:$d}'; }

run() { # expect command [cwd]
  check "$1" "$2" "$(decision "$(payload "$2" "${3:-$R}")")"
}

reason() { printf '%s' "$(payload "$1" "${2:-$R}")" | bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""'; }

expect_reason() { # command needle [cwd]
  local r
  r=$(reason "$1" "${3:-$R}")
  if [[ $r == *"$2"* ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL [reason %s] missing "%s": %s\n' "$1" "$2" "$r"; fi
}

g() { git -c user.name=t -c user.email=t@example.com -C "$R" "$@" >/dev/null 2>&1; }

fresh() { # restore the repo to its committed state
  g reset -q --hard
  g clean -fdq
}

lines() { printf '%s\n' "$@"; }

# ---- fixture repo -----------------------------------------------------------
mkdir "$R"
g init -b feature/x
lines 'clean one' 'clean two' 'clean three' >"$R/a.txt"
lines 'other one' 'other two' >"$R/other.txt"
lines "legacy line ${EM} kept" 'plain' 'plain again' 'tail' >"$R/legacy.txt"
g add -A
g commit -m "chore(core): seed"

echo "== pass: clean commits =="
fresh
run none 'git commit -m "fix(ui): x"'
lines 'clean one' 'clean two' 'clean three' 'clean four' >"$R/a.txt"
g add a.txt
run none 'git commit -m "fix(ui): x"'
run none 'git commit -m "fix(ui): x" -m "a longer body, with punctuation: fine (really)."'
run none 'git commit --amend -m "fix(ui): reword"'
run none 'git commit'
run none 'git status'
run none 'git log --grep=commit'
run none 'git commit-tree HEAD^{tree}'
run none 'ls -la'
run none "echo hello ${EM} world"
run none "grep -rn '${EM}' ."

echo "== deny: em-dash in an added line (staged) =="
fresh
lines 'clean one' "bad ${EM} line" 'clean three' >"$R/a.txt"
g add a.txt
run deny 'git commit -m "fix(ui): x"'
expect_reason 'git commit -m "fix(ui): x"' 'a.txt:2'
lines 'clean one' 'clean two' 'clean three' 'x' "y ${EM} z" >"$R/a.txt"
g add a.txt
expect_reason 'git commit -m "fix(ui): x"' 'a.txt:5'
fresh
printf 'first\nsecond\n%s starts the line\n' "$EM" >"$R/newfile.txt"
g add newfile.txt
run deny 'git commit -m "feat(ui): add file"'
expect_reason 'git commit -m "feat(ui): add file"' 'newfile.txt:3'
mkdir -p "$R/sub dir"
printf "%s\n" "spaced ${EM} name" >"$R/sub dir/my file.txt"
g add -A
expect_reason 'git commit -m "feat(ui): add file"' 'my file.txt:1'
fresh

echo "== pass: em-dash only in removed or context lines =="
# legacy.txt line 1 has an em-dash. Removing it, or editing near it, is fine.
lines 'gone' 'plain' 'plain again' 'tail' >"$R/legacy.txt"
g add legacy.txt
run none 'git commit -m "fix(ui): drop the dash"'
fresh
lines "legacy line ${EM} kept" 'plain' 'plain again' 'tail' 'added after context' >"$R/legacy.txt"
g add legacy.txt
run none 'git commit -m "fix(ui): append a line"'
fresh
lines 'inserted before' "legacy line ${EM} kept" 'plain' 'plain again' 'tail' >"$R/legacy.txt"
g add legacy.txt
run none 'git commit -m "fix(ui): prepend a line"'
fresh
git -C "$R" rm -q legacy.txt 2>/dev/null
run none 'git commit -m "chore(core): delete legacy file"'
fresh

echo "== deny: rewriting a line that keeps the em-dash =="
lines "legacy line ${EM} rewritten" 'plain' 'plain again' 'tail' >"$R/legacy.txt"
g add legacy.txt
run deny 'git commit -m "fix(ui): reword"'
fresh

echo "== deny: em-dash in the message =="
run deny "git commit -m \"fix(ui): a ${EM} b\""
run deny "git commit -m 'fix(ui): a ${EM} b'"
run deny "git commit -m \"fix(ui): ok\" -m \"body ${EM} dash\""
run deny "git commit --message=\"fix(ui): a ${EM} b\""
run deny "git commit -am \"fix(ui): a ${EM} b\""
run deny "git commit --amend -m \"fix(ui): a ${EM} b\""
run deny "git add . && git commit -m \"fix(ui): a ${EM} b\""
run deny "git -C $R commit -m \"fix(ui): a ${EM} b\"" /tmp
run deny "cd $R && git commit -m \"fix(ui): a ${EM} b\"" /tmp
run deny "bash -c 'git commit -m \"fix(ui): a ${EM} b\"'"
run deny "git commit -m \"fix(ui): x\" && git commit -m \"fix(ui): y ${EM} z\""
run deny "git commit -m \"\$(date) ${EM}\""
run deny $'git commit -m "$(cat <<\'EOF\'\nfix(ui): subject\n\nBody line one.\nBody '"${EM}"$' line two.\nEOF\n)"'
run deny $'git commit -F - <<\'EOF\'\nfix(ui): subject\n\nbody '"${EM}"$' here\nEOF'
run deny $'git commit -m $(cat <<\'EOF\'\nfix(ui): subject '"${EM}"$'\nEOF\n)'
expect_reason "git commit -m \"fix(ui): a ${EM} b\"" 'commit message:1'
expect_reason "git commit -m \"fix(ui): ok\" -m \"body ${EM} dash\"" 'commit message:1'
expect_reason $'git commit -m "$(cat <<\'EOF\'\nfix(ui): subject\n\nBody line one.\nBody '"${EM}"$' line two.\nEOF\n)"' 'commit message:4'

echo "== message from a file =="
lines 'fix(ui): from file' '' "body ${EM} here" >"$T/msg-bad.txt"
lines 'fix(ui): from file' '' 'clean body' >"$T/msg-ok.txt"
run deny "git commit -F $T/msg-bad.txt"
run deny "git commit --file=$T/msg-bad.txt"
run deny "git commit --file $T/msg-bad.txt"
run none "git commit -F $T/msg-ok.txt"
run none 'git commit -F does-not-exist.txt'
cp "$T/msg-bad.txt" "$R/rel-msg.txt"
run deny 'git commit -F rel-msg.txt'
rm -f "$R/rel-msg.txt"
expect_reason "git commit -F $T/msg-bad.txt" 'commit message:3'

echo "== -a: tracked but unstaged changes count =="
fresh
lines 'clean one' "unstaged ${EM} change" 'clean three' >"$R/a.txt"
run none 'git commit -m "fix(ui): x"'
run deny 'git commit -a -m "fix(ui): x"'
run deny 'git commit -am "fix(ui): x"'
run deny 'git commit --all -m "fix(ui): x"'
run deny 'git commit -a --amend --no-edit'
expect_reason 'git commit -am "fix(ui): x"' 'a.txt:2'
fresh

echo "== an earlier git add in the same command =="
lines 'clean one' "wt ${EM} change" 'clean three' >"$R/a.txt"
run deny 'git add -A && git commit -m "fix(ui): x"'
run deny 'git add . && git commit -m "fix(ui): x"'
run deny 'git add a.txt && git commit -m "fix(ui): x"'
run deny 'git add -u && git commit -m "fix(ui): x"'
run deny 'git add --all && git commit -m "fix(ui): x"'
run deny 'git add a.txt other.txt && git commit -m "fix(ui): x"'
run deny 'git add -A; git commit -m "fix(ui): x"'
run deny "git -C $R add -A && git -C $R commit -m \"fix(ui): x\"" /tmp
run none 'git add other.txt && git commit -m "fix(ui): x"'
run none 'git add -n a.txt && git commit -m "fix(ui): x"'
run none 'git commit -m "fix(ui): x"'
fresh
printf 'brand new %s file\n' "$EM" >"$R/untracked.txt"
run deny 'git add -A && git commit -m "feat(ui): x"'
run deny 'git add . && git commit -m "feat(ui): x"'
run deny 'git add untracked.txt && git commit -m "feat(ui): x"'
run none 'git add -u && git commit -m "feat(ui): x"'
run none 'git add other.txt && git commit -m "feat(ui): x"'
run none 'git commit -m "feat(ui): x"'
expect_reason 'git add -A && git commit -m "feat(ui): x"' 'untracked.txt:1'
fresh

echo "== git commit <paths> =="
lines 'clean one' "wt ${EM} change" 'clean three' >"$R/a.txt"
run deny 'git commit -m "fix(ui): x" a.txt'
run deny 'git commit -m "fix(ui): x" -- a.txt'
run none 'git commit -m "fix(ui): x" other.txt'
fresh

echo "== several hits are summarised =="
for i in 1 2 3 4 5 6 7 8 9 10; do printf 'line %s\n' "$i"; done >"$R/many.txt"
g add many.txt
g commit -m "chore(core): many"
for i in 1 2 3 4 5 6 7 8 9 10; do printf 'line %s %s\n' "$i" "$EM"; done >"$R/many.txt"
g add many.txt
expect_reason 'git commit -m "fix(ui): x"' 'and 2 more'
fresh

echo "== directory resolution =="
lines 'clean one' "bad ${EM} line" 'clean three' >"$R/a.txt"
g add a.txt
run deny "git -C $R commit -m \"fix(ui): x\"" /tmp
run deny "cd $R && git commit -m \"fix(ui): x\"" /tmp
run deny "pushd $R && git commit -m \"fix(ui): x\"" /tmp
run deny "(cd $R && git commit -m \"fix(ui): x\")" /tmp
run deny "bash -c 'cd $R && git commit -m \"fix(ui): x\"'" /tmp
run deny "git -C sub/.. -C $R commit -m \"fix(ui): x\"" /tmp
run deny "git -c user.name=a -c core.quotepath=off commit -m \"fix(ui): x\""
run deny '/usr/bin/git commit -m "fix(ui): x"'
mkdir -p "$R/deep/er"
run deny 'git commit -m "fix(ui): x"' "$R/deep/er"
run none 'git commit -m "fix(ui): x"' "$T"
run none 'git -C "'"$T"'" commit -m "fix(ui): x"' /tmp
run ask 'cd "$WORKTREE" && git commit -m "fix(ui): x"' /tmp
run ask 'git -C "$WORKTREE" commit -m "fix(ui): x"' /tmp
run ask 'GIT_DIR=/x git commit -m "fix(ui): x"' /tmp
run ask 'git --git-dir=/x commit -m "fix(ui): x"' /tmp
run ask 'cd - && git commit -m "fix(ui): x"' /tmp
run ask "git commit -m 'unbalanced"
fresh

echo "== a repo with no commits yet =="
E="$T/empty"
mkdir "$E"
git -C "$E" init -q -b feature/y
printf 'first %s file\n' "$EM" >"$E/f.txt"
git -C "$E" add f.txt
run deny 'git commit -m "feat(core): init"' "$E"
printf 'clean\n' >"$E/f.txt"
git -C "$E" add f.txt
run none 'git commit -m "feat(core): init"' "$E"

echo "== concluding a merge: only lines new against both parents count =="
M="$T/merge"
mkdir "$M"
gm() { git -c user.name=t -c user.email=t@example.com -C "$M" "$@" >/dev/null 2>&1; }
gm init -b dev
lines 'base' >"$M/shared.txt"
lines 'one' >"$M/conflict.txt"
gm add -A
gm commit -m "chore(core): seed"
gm checkout -b feature/m
lines 'one' 'feature side' >"$M/conflict.txt"
gm commit -am "feat(core): feature side"
gm checkout dev
lines 'base' "from dev ${EM} legacy" >"$M/shared.txt"
lines 'one' 'dev side' >"$M/conflict.txt"
gm commit -am "chore(core): dev side"
gm checkout feature/m
gm merge dev
lines 'one' 'feature side' 'dev side' >"$M/conflict.txt"
gm add conflict.txt
run none 'git commit --no-edit' "$M"
lines 'one' 'feature side' "resolved ${EM} badly" >"$M/conflict.txt"
gm add conflict.txt
run deny 'git commit --no-edit' "$M"
expect_reason 'git commit --no-edit' 'conflict.txt:3' "$M"
gm merge --abort

echo "== heredocs, comments and quoted text that merely mention it =="
fresh
run none $'cat > notes.md <<\'EOF\'\ncommit this: git commit -m "x '"${EM}"$' y"\nEOF\necho done'
run none $'# git commit -m "x '"${EM}"$' y"\nls'
run none "echo 'git commit -m \"x ${EM} y\"'"

echo "== the reason never prints the character =="
fresh
lines 'clean one' "bad ${EM} line" 'clean three' >"$R/a.txt"
g add a.txt
r=$(reason "git commit -m \"fix(ui): a ${EM} b\"")
if [[ $r != *"$EM"* && $r == *"U+2014"* ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL reason contains the raw character or omits U+2014: $r"; fi
fresh

echo "== payload edge cases =="
check none 'empty stdin' "$(decision '')"
check none 'no command field' "$(decision '{"tool_input":{}}')"
check none 'no cwd field, not a repo' "$(cd "$T" && decision '{"tool_input":{"command":"git commit -m \"fix(ui): x\""}}')"
check ask 'raw fallback with unbalanced quote' "$(decision "not json git commit -m 'oops")"

out=$(printf '%s' "$(payload 'git commit -m "x"' "$R")" | bash "$HOOK" 2>/dev/null)
check none 'clean payload prints nothing' "$([ -z "$out" ] && echo none || echo "$out")"

printf '\nno em-dash: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
