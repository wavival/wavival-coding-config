#!/usr/bin/env bash
# Test harness for guard_branch_scoped_git.sh (the copy next to this tests/
# folder), push, PR and merge rules.
# Each case feeds a payload; nothing is pushed or merged.
set -uo pipefail

HOOK="$(cd "$(dirname "$0")/.." && pwd)/guard_branch_scoped_git.sh"
pass=0
fail=0

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
git config --global user.name Test
git config --global user.email t@example.com
git config --global init.defaultBranch main

R="$T/repo"
git init -q "$R"
git -C "$R" commit -q --allow-empty -m init
git -C "$R" checkout -q -b docs/topic

decision() { # command cwd -> none|ask|deny|BAD
  local out
  out=$(jq -nc --arg c "$1" --arg d "$2" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOK" 2>/dev/null) || { echo BAD; return; }
  [ -z "$out" ] && { echo none; return; }
  jq -r '.hookSpecificOutput.permissionDecision // "BAD"' <<<"$out" 2>/dev/null || echo BAD
}

run() { # expect command
  local got
  got=$(decision "$2" "$R")
  if [ "$1" = "$got" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL expected=%s got=%s: %s\n' "$1" "$got" "$2"
  fi
}

# Push to a protected ref stays a hard block.
run deny "git push origin main"
run deny "git push origin HEAD:stg"
run deny "git push --all origin"

# A topic push followed by other commands mentioning main is not a push to main.
run none "git push -u origin docs/topic && gh pr create --base main --fill"
run none "git push -u origin docs/topic; echo main"
run none "git push origin docs/topic | tail -1 main"

# But a protected target before the separator is still caught.
run deny "git push origin main && echo done"

# Merge while on a protected branch is blocked; on a topic branch it is not,
# even if a later chained command names main.
run none "git merge origin/dev && echo main"

# PR creation in a main-only repo (no dev, no stg): any head into main is fine.
run none "gh pr create --base main --fill"

# Flow repo: add dev and stg, PRs into main only from stg, into stg only from dev.
git -C "$R" branch dev
git -C "$R" branch stg
run deny "gh pr create --base main --fill"
run deny "gh pr create -B stg --fill"
run none "gh pr create --base dev --fill"
run none "gh pr create --base main --head stg --fill"
run none "gh pr create --base=stg --head=dev --fill"
run deny "gh pr create --base main --head lumina-w:docs/topic"

# The flow is the target repo's: a `cd` into a main-only repo before the
# command makes it the repo, whatever the session folder is.
M="$T/main-only"
git init -q "$M"
git -C "$M" commit -q --allow-empty -m init
run none "cd $M && gh pr create --base main --head docs/topic --fill"
run deny "cd $R && gh pr create --base main --head docs/topic --fill"

# gh pr merge with no way to reach GitHub: ask, never let it through silently.
got=$(jq -nc --arg c "gh pr merge 1 --merge" --arg d "$R" '{tool_input:{command:$c},cwd:$d}' |
  PATH="/usr/bin:/bin" GH_HOST=invalid.example GH_TOKEN=x bash -c 'gh() { return 1; }; export -f gh; bash "$0"' "$HOOK" |
  jq -r '.hookSpecificOutput.permissionDecision // "none"')
if [ "$got" = ask ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL expected=ask got=$got: gh pr merge without GitHub"; fi

# Every merge path, against a stub gh. FAKE_BASE is the PR base it reports;
# FAKE_FLOW=1 makes repos/<nwo>/branches/dev exist; FAKE_FAIL=1 fails every call.
mkdir -p "$T/bin"
cat > "$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ "${FAKE_FAIL:-}" = 1 ] && exit 1
case "$*" in
  *"pr view"*) echo "$FAKE_BASE https://github.com/o/r/pull/5" ;;
  *"api repos/"*"/pulls/"*) echo "$FAKE_BASE" ;;
  *"/branches/dev"*|*"/branches/stg"*) [ "${FAKE_FLOW:-}" = 1 ] || exit 1 ;;
  *"api repos/"*) exit 0 ;;
esac
exit 0
STUB
chmod +x "$T/bin/gh"

stub() { # expect base flow fail command
  local got
  got=$(jq -nc --arg c "$5" --arg d "$R" '{tool_input:{command:$c},cwd:$d}' |
    PATH="$T/bin:$PATH" FAKE_BASE="$2" FAKE_FLOW="$3" FAKE_FAIL="$4" bash "$HOOK" 2>/dev/null |
    jq -r '.hookSpecificOutput.permissionDecision // "none"')
  [ -z "$got" ] && got=none
  if [ "$1" = "$got" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL expected=%s got=%s: %s\n' "$1" "$got" "$5"; fi
}

stub deny main 1 "" "gh pr merge 5 --merge"
stub deny stg 1 "" "gh pr merge 5 --merge -R o/r"
stub deny main 1 "" "cd /tmp && gh pr merge 5 --merge"
stub deny main 1 "" "git fetch; gh pr merge 5 --merge 2>&1 | tail -1"
stub deny main 1 "" "gh api -X PUT repos/o/r/pulls/5/merge -f merge_method=merge"
stub none main "" "" "gh pr merge 5 --merge"
stub none dev 1 "" "gh pr merge 5 --merge --auto"
stub ask main 1 "" "for p in 1 2; do gh pr merge \$p --merge; done"
stub ask main 1 "" "for r in a b; do gh pr merge 5 -R o/\$r --merge; done"
stub ask main 1 1 "gh api -X PUT repos/o/r/pulls/5/merge"
stub ask main 1 "" "gh api graphql -f query='mutation { mergePullRequest(input: {pullRequestId: \"x\"}) { clientMutationId } }'"
stub ask main 1 "" "gh api graphql -f query='mutation { enablePullRequestAutoMerge(input: {pullRequestId: \"x\"}) { clientMutationId } }'"
stub none main 1 "" "gh pr view 5 --json state"
stub none main 1 "" "echo merge requests are fine"

# gh pr create -R: the flow is checked on GitHub, not in the session folder.
stub none main "" "" "gh pr create -R o/r --base main --head docs/topic --fill"
stub deny main 1 "" "gh pr create -R o/r --base main --head docs/topic --fill"
stub none main 1 "" "gh pr create -R o/r --base dev --head docs/topic --fill"
stub ask main "" 1 "gh pr create -R o/r -B main -H docs/topic --fill"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
