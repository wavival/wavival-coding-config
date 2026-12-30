#!/usr/bin/env bash
# Claude Code SessionStart hook: puts the whole agent standard into the
# session's context at every start, resume, clear and, above all, after every
# compaction, when a summary would otherwise replace the rules that were read.
# It adds the state of the repo's Docker environment, so the session starts by
# bringing it up instead of reaching for the host toolchain.
#
# The text comes from the repo's copy (.agents/agent-standard.md), or from the
# package when the repo has none yet.
set -uo pipefail

p="${BASH_SOURCE[0]}"
while [ -L "$p" ]; do
  t="$(readlink "$p")"
  case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
done
LW_SELF_DIR="$(cd "$(dirname "$p")" && pwd -P)"

EXCLUDED_DIR="${HOME:-}/Projects/fluidattacks"

command -v jq >/dev/null 2>&1 || exit 0
input="$(cat)"
cwd="$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)"
[ -n "$cwd" ] || cwd="${CLAUDE_PROJECT_DIR:-$PWD}"
source="$(jq -r '.source // "startup"' <<<"$input" 2>/dev/null)"
case "$cwd" in "$EXCLUDED_DIR" | "$EXCLUDED_DIR"/*) exit 0 ;; esac
root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || exit 0

standard=""
for f in "$root/.agents/agent-standard.md" "${LW_SELF_DIR%/*}/docs/agent-standard.md" \
  "$root/node_modules/@lumina-w/dev-standards/docs/agent-standard.md"; do
  [ -f "$f" ] && { standard="$f"; break; }
done
[ -n "$standard" ] || exit 0

status=""
compose=""
for f in compose.yml compose.yaml docker-compose.yml docker-compose.yaml; do
  [ -f "$root/$f" ] && { compose="$f"; break; }
done
if [ -f /.dockerenv ] || [ -f /run/.containerenv ]; then
  status="This session runs inside a container: the project toolchain is available here."
elif [ -n "$compose" ]; then
  env_flag=""
  if [ -f "$root/.env.local" ]; then
    env_flag=" --env-file .env.local"
  elif [ -f "$root/.env.example" ]; then
    status=".env.local is missing: create it from .env.example before starting Compose. "
    env_flag=" --env-file .env.local"
  fi
  running=""
  if command -v docker >/dev/null 2>&1; then
    running="$(cd "$root" && docker compose ps --services --status running 2>/dev/null | tr '\n' ' ')"
  fi
  if [ -n "$running" ]; then
    status="${status}Compose services running: ${running}. Run tests, linters and scripts in them (docker compose exec <service> ... or docker compose$env_flag run --rm <service> ...), never on the host."
  else
    status="${status}No Compose service of this repo is running. Before any install, test, lint or script, start the environment: docker compose$env_flag up --build -d (the guard_container_only hook denies the project toolchain on the host)."
  fi
else
  status="This repo has no Compose file. The standard does not allow working around that on the host: say so to the person, and add the Docker environment as its own task."
fi

context="$(printf 'MANDATORY: the agent standard of this repository follows. Apply every rule in it for the whole session; it overrides habits and anything a conversation summary left out (session event: %s).\n\nEnvironment: %s\n\n%s' \
  "$source" "$status" "$(cat "$standard")")"

jq -n --arg c "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}'
