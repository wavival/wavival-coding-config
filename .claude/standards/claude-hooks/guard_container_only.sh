#!/usr/bin/env bash
# Claude Code PreToolUse/Bash guard for the "Develop inside the container"
# rule of the agent standard: the project's toolchain (package managers, test
# runners, linters, language runtimes of the project) never runs on the host.
# It runs in the repo's Docker environment, through `docker compose run` or
# `docker compose exec`.
#
#   - Repo with a Compose file at its root: deny, and give the command to use.
#   - Repo without one: ask, because the standard says the missing Docker
#     environment is its own task, never worked around on the host.
#   - Already inside a container (the dev container, a CI job container): allow.
#   - Remote or CI sessions with no Docker at all: allow, since the session
#     itself is a throwaway machine and nothing else could run the tests.
#
# Segments run by docker or podman are never checked: what they run is inside
# the container. A `bash -c` / `sh -c` script is checked like a command line.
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

# Commands of a project toolchain. Python itself stays allowed for one-off
# scripts; its project uses are caught below (`-m pytest`, `manage.py`).
HOST_TOOLS=' npm npx pnpm pnpx yarn bun bunx corepack node deno tsx ts-node
  vitest jest tsc eslint prettier stylelint playwright storybook vite turbo next
  astro nx pip pip3 uv uvx poetry pipenv pytest ruff mypy tox nox django-admin '
PYTHON_MODULES='pytest pip uv venv django mypy ruff coverage'
WRAPPERS=' sudo env time nohup exec command nice ionice stdbuf timeout '

in_container() {
  [ -f /.dockerenv ] || [ -f /run/.containerenv ] ||
    [ -n "${REMOTE_CONTAINERS:-}" ] || [ -n "${CODESPACES:-}" ] ||
    [ -n "${DEVCONTAINER:-}" ]
}

compose_file() {
  local f
  for f in compose.yml compose.yaml docker-compose.yml docker-compose.yaml; do
    [ -f "$1/$f" ] && { echo "$f"; return 0; }
  done
  return 1
}

# tokens_of <command>: one token per line, ";" between commands.
tokens_of() {
  jq -nr --arg c "$1" '{tool_input: {command: $c}}' |
    jq -r -f "$LW_SELF_DIR/lib/tokenize.jq"
}

HIT=""

# check_line <command> <depth>: sets HIT to the first host tool found.
check_line() {
  local line="$1" depth="$2" tok
  local -a seg=()
  while IFS= read -r tok || [ -n "$tok" ]; do
    if [ "$tok" = ";" ]; then
      check_segment "$depth" "${seg[@]+"${seg[@]}"}"
      [ -z "$HIT" ] || return 0
      seg=()
      continue
    fi
    case "$tok" in $'\x1f'R*) continue ;; esac
    seg+=("$tok")
  done < <(tokens_of "$line")
  check_segment "$depth" "${seg[@]+"${seg[@]}"}"
}

check_segment() {
  local depth="$1"
  shift
  local -a w=("$@")
  local i=0 n=${#w[@]} cmd base
  # Skip assignments (FOO=bar) and wrappers (sudo, env, timeout 5, ...).
  while [ "$i" -lt "$n" ]; do
    cmd="${w[i]}"
    if [[ $cmd =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
      i=$((i + 1))
    elif [[ $WRAPPERS == *" $cmd "* ]]; then
      i=$((i + 1))
      while [ "$i" -lt "$n" ] && [[ ${w[i]} == -* || ${w[i]} =~ ^[0-9.]+[smhd]?$ ]]; do
        i=$((i + 1))
      done
    else
      break
    fi
  done
  [ "$i" -lt "$n" ] || return 0
  cmd="${w[i]}"
  base="${cmd##*/}"
  case "$base" in
    docker | podman | docker-compose | podman-compose) return 0 ;;
    bash | sh | zsh | dash)
      if [ "$depth" -lt 3 ]; then
        local j
        for ((j = i + 1; j < n - 1; j++)); do
          if [[ ${w[j]} == -*c* && ${w[j]} != --* ]]; then
            check_line "${w[j + 1]}" $((depth + 1))
            return 0
          fi
        done
      fi
      return 0
      ;;
    python | python3 | python3.*)
      local j
      for ((j = i + 1; j < n; j++)); do
        if [ "${w[j]}" = -m ] && [ $((j + 1)) -lt "$n" ] &&
          [[ " $PYTHON_MODULES " == *" ${w[j + 1]%%.*} "* ]]; then
          HIT="$base -m ${w[j + 1]}"
          return 0
        fi
        case "${w[j]}" in */manage.py | manage.py) HIT="$base manage.py"; return 0 ;; esac
      done
      return 0
      ;;
  esac
  if [[ $HOST_TOOLS == *[[:space:]]"$base"[[:space:]]* ]]; then
    HIT="$base"
  fi
}

lw_read_input
case "$LW_CWD" in "$EXCLUDED_DIR" | "$EXCLUDED_DIR"/*) exit 0 ;; esac
command -v jq >/dev/null 2>&1 || exit 0
in_container && exit 0
if [ -n "${CLAUDE_CODE_REMOTE:-}${CI:-}${GITHUB_ACTIONS:-}" ] &&
  ! command -v docker >/dev/null 2>&1; then
  exit 0
fi

root="$(git -C "$LW_CWD" rev-parse --show-toplevel 2>/dev/null)" || exit 0

check_line "$LW_CMD" 0
[ -n "$HIT" ] || exit 0

if compose="$(compose_file "$root")"; then
  env_flag=""
  [ -f "$root/.env.local" ] && env_flag=" --env-file .env.local"
  [ -f "$root/.env.local" ] || [ ! -f "$root/.env.example" ] ||
    env_flag=" --env-file .env.local (create .env.local from .env.example first)"
  lw_decide deny "Agent standard, 'Develop inside the container': '$HIT' must not run on the host. This repo has $compose: run it in the dev service instead, for example 'docker compose$env_flag run --rm <service> $HIT ...' or 'docker compose exec <service> $HIT ...'. Start the environment with 'docker compose$env_flag up --build -d' if it is not running."
fi
lw_decide ask "Agent standard, 'Develop inside the container': '$HIT' would run on the host, and this repo has no Compose file. The standard does not allow working around a missing Docker environment on the host: adding it is its own task. Confirm only if this is that task, or a repo the standard does not cover."
