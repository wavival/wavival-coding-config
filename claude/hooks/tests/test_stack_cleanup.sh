#!/usr/bin/env bash
# Test harness for ~/.claude/hooks/stack_cleanup.py. A fake `docker` on PATH
# logs its argv and directory; nothing touches a real engine.
set -uo pipefail

HOOK="$(cd "$(dirname "$0")/.." && pwd)/stack_cleanup.py"
pass=0
fail=0

base=$(mktemp -d)
trap 'rm -rf "$base"' EXIT
export CLAUDE_STACK_STATE="$base/state"
unset CLAUDE_KEEP_STACKS
mkdir -p "$base/bin" "$base/app/sub" "$base/other"
calls="$base/calls.log"
cat >"$base/bin/docker" <<EOF
#!/usr/bin/env bash
echo "\$PWD|\${DOCKER_CONTEXT:-}|\$*" >>"$calls"
EOF
chmod +x "$base/bin/docker"
export PATH="$base/bin:$PATH"

record() { # session command cwd [stdout]
  jq -nc --arg s "$1" --arg c "$2" --arg d "$3" --arg o "${4:-}" \
    '{session_id:$s,cwd:$d,tool_input:{command:$c},tool_response:{stdout:$o}}' |
    python3 "$HOOK" --record
}

teardown() { # session
  : >"$calls"
  jq -nc --arg s "$1" '{session_id:$s,reason:"other"}' | python3 "$HOOK" --teardown 2>/dev/null
  sleep 0.5
}

expect() { # label expected-calls (newline separated, sorted)
  local got
  got=$(sort "$calls" 2>/dev/null)
  if [ "$got" = "$(printf '%s' "$2" | sort)" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL [%s]\n expected:\n%s\n got:\n%s\n' "$1" "$2" "$got"
  fi
}

echo "== compose up is brought down with the same options =="
record s1 "docker compose -f compose.yml -f compose.dev.yml -p tc up -d --build" "$base/app"
teardown s1
expect "plain up" "$base/app||compose -f compose.yml -f compose.dev.yml -p tc down --remove-orphans"

echo "== cd, context flag and env prefix are followed =="
record s2 "cd sub && docker --context rootless compose up -d" "$base/app"
record s2 "DOCKER_CONTEXT=rootless docker compose --profile web up" "$base/other"
teardown s2
expect "cd and context" "$base/app/sub||--context rootless compose down --remove-orphans
$base/other|rootless|--context rootless compose --profile web down --remove-orphans"

echo "== docker-compose and run -d =="
cid=$(printf 'a%.0s' $(seq 1 64))
record s3 "docker-compose up -d" "$base/app"
record s3 "docker run -d --name x redis" "$base/app" "$cid"
teardown s3
expect "legacy and run" "$base/app||compose down --remove-orphans
/||rm -f $cid"

echo "== a matching down drops the record =="
record s4 "docker compose -p tc up -d" "$base/app"
record s4 "docker compose -p tc down" "$base/app"
teardown s4
expect "down already done" ""

echo "== a down with other options keeps the record =="
record s5 "docker compose -p tc up -d" "$base/app"
record s5 "docker compose -p other down" "$base/app"
teardown s5
expect "different project" "$base/app||compose -p tc down --remove-orphans"

echo "== keep marker and env var leave stacks up =="
record s6 "docker compose up -d" "$base/app"
record s6 "python3 ~/.claude/hooks/stack_cleanup.py --keep" "$base/app"
teardown s6
expect "keep marker" ""
record s7 "docker compose up -d" "$base/app"
: >"$calls"
jq -nc '{session_id:"s7"}' | CLAUDE_KEEP_STACKS=1 python3 "$HOOK" --teardown
sleep 0.5
expect "keep env" ""

echo "== nothing recorded for other commands or other sessions =="
record s8 "docker compose ps; docker ps; echo docker compose up" "$base/app"
record s8 "cat <<EOF
docker compose up
EOF" "$base/app"
teardown s8
teardown s1
expect "no-ops" ""

echo "== removed directory is skipped, state file is deleted =="
mkdir "$base/gone"
record s9 "docker compose up -d" "$base/gone"
rmdir "$base/gone"
teardown s9
expect "dir gone" ""
if ls "$CLAUDE_STACK_STATE"/*.json >/dev/null 2>&1; then
  fail=$((fail + 1)); echo "FAIL state files left: $(ls "$CLAUDE_STACK_STATE")"
else
  pass=$((pass + 1))
fi

echo "== bad input never fails =="
if echo 'not json' | python3 "$HOOK" --record && echo '{}' | python3 "$HOOK" --teardown; then
  pass=$((pass + 1))
else
  fail=$((fail + 1)); echo "FAIL bad input exited non-zero"
fi

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
